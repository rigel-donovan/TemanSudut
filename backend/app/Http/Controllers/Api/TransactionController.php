<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use Illuminate\Http\Request;
use App\Models\Transaction;
use App\Models\TransactionItem;
use App\Models\Product;
use App\Models\Branch;
use App\Models\ActivityLog;
use App\Models\RawMaterial;
use App\Models\StockLog;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\File;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Facades\Http;

class TransactionController extends Controller
{
    /**
     * Batch adjust raw material stocks and bulk-insert StockLog records
     * to minimize round-trip queries to Turso.
     *
     * @param array<int, array{qty: float, reasons: string[]}> $adjustments [raw_material_id => ['qty' => delta (+/-), 'reasons' => [...]]]
     */
    private function batchAdjustRawMaterials(array $adjustments, string $type, ?int $userId = null): void
    {
        if (empty($adjustments)) {
            return;
        }

        $materials = RawMaterial::whereIn('id', array_keys($adjustments))->get()->keyBy('id');
        $stockLogs = [];
        $now = now();
        $actorId = $userId ?? Auth::id();

        foreach ($adjustments as $materialId => $data) {
            $material = $materials[$materialId] ?? null;
            if (!$material || (float) $data['qty'] === 0.0) {
                continue;
            }

            $stockBefore = (float) $material->stock;
            $stockAfter = $stockBefore + (float) $data['qty'];

            $material->updateQuietly(['stock' => $stockAfter]);

            $stockLogs[] = [
                'branch_id'       => $material->branch_id,
                'raw_material_id' => $materialId,
                'user_id'         => $actorId,
                'type'            => $type,
                'quantity'        => $data['qty'],
                'stock_before'    => $stockBefore,
                'stock_after'     => $stockAfter,
                'reason'          => implode('; ', $data['reasons']),
                'notes'           => null,
                'created_at'      => $now,
                'updated_at'      => $now,
            ];
        }

        if (!empty($stockLogs)) {
            StockLog::insert($stockLogs);
        }
    }

    /**
     * Send an AWS Signature V4 signed request to Supabase Storage (S3-compatible)
     * without requiring the heavy aws/aws-sdk-php package.
     */
    private function s3Request(string $method, string $objectPath, string $body = '', string $contentType = 'application/octet-stream'): bool
    {
        $cfg = config('filesystems.disks.s3');
        $endpoint = rtrim((string) ($cfg['endpoint'] ?? ''), '/');
        $bucket   = (string) ($cfg['bucket'] ?? '');
        $key      = (string) ($cfg['key'] ?? '');
        $secret   = (string) ($cfg['secret'] ?? '');
        $region   = (string) ($cfg['region'] ?? 'us-east-1');

        if (!$endpoint || !$bucket || !$key || !$secret) {
            return false;
        }

        $objectPath = ltrim($objectPath, '/');
        $url = "{$endpoint}/{$bucket}/{$objectPath}";
        $parsed = parse_url($url);
        $host = $parsed['host'] . (isset($parsed['port']) ? ':' . $parsed['port'] : '');
        $canonicalUri = '/' . implode('/', array_map('rawurlencode', explode('/', ltrim($parsed['path'] ?? '/', '/'))));

        $amzDate = gmdate('Ymd\THis\Z');
        $dateShort = gmdate('Ymd');
        $payloadHash = hash('sha256', $body);

        $canonicalHeaders = "host:{$host}\nx-amz-content-sha256:{$payloadHash}\nx-amz-date:{$amzDate}\n";
        $signedHeaders = 'host;x-amz-content-sha256;x-amz-date';
        $canonicalRequest = "{$method}\n{$canonicalUri}\n\n{$canonicalHeaders}\n{$signedHeaders}\n{$payloadHash}";

        $credentialScope = "{$dateShort}/{$region}/s3/aws4_request";
        $stringToSign = "AWS4-HMAC-SHA256\n{$amzDate}\n{$credentialScope}\n" . hash('sha256', $canonicalRequest);

        $kDate = hash_hmac('sha256', $dateShort, 'AWS4' . $secret, true);
        $kRegion = hash_hmac('sha256', $region, $kDate, true);
        $kService = hash_hmac('sha256', 's3', $kRegion, true);
        $kSigning = hash_hmac('sha256', 'aws4_request', $kService, true);
        $signature = hash_hmac('sha256', $stringToSign, $kSigning);

        $headers = [
            'Host'                 => $host,
            'x-amz-date'           => $amzDate,
            'x-amz-content-sha256' => $payloadHash,
            'Authorization'        => "AWS4-HMAC-SHA256 Credential={$key}/{$credentialScope}, SignedHeaders={$signedHeaders}, Signature={$signature}",
        ];

        $req = Http::withHeaders($headers)->timeout(15);
        if ($method === 'PUT') {
            $resp = $req->withBody($body, $contentType)->put($url);
        } elseif ($method === 'DELETE') {
            $resp = $req->delete($url);
        } else {
            return false;
        }

        if (!$resp->successful()) {
            Log::warning('S3 request failed', ['method' => $method, 'url' => $url, 'status' => $resp->status(), 'body' => $resp->body()]);
        }

        return $resp->successful();
    }

    /**
     * Upload completion photo (file or base64) to Supabase Storage (S3-compatible HTTP),
     * falling back to local public disk if S3 env vars are not set.
     */
    private function uploadCompletionPhoto(Request $request, int $transactionId, ?string $oldPhotoUrl = null): ?string
    {
        $publicBaseUrl = rtrim((string) config('filesystems.disks.s3.url', ''), '/');
        $useS3 = !empty(config('filesystems.disks.s3.endpoint')) && !empty(config('filesystems.disks.s3.bucket'));

        // Hapus foto lama di Supabase jika ada
        if ($useS3 && $oldPhotoUrl && $publicBaseUrl && str_starts_with($oldPhotoUrl, $publicBaseUrl)) {
            $oldPath = ltrim(substr($oldPhotoUrl, strlen($publicBaseUrl)), '/');
            $this->s3Request('DELETE', $oldPath);
        }

        $binary = null;
        $ext = 'jpg';
        $mime = 'image/jpeg';

        if ($request->hasFile('completion_photo')) {
            $file = $request->file('completion_photo');
            $ext = strtolower($file->getClientOriginalExtension() ?: 'jpg');
            $mime = $file->getMimeType() ?: 'image/jpeg';
            $binary = file_get_contents($file->getRealPath());
        } elseif ($request->filled('completion_photo_base64')) {
            $imageData = $request->completion_photo_base64;
            if (preg_match('/^data:image\/(\w+);base64,/', $imageData, $type)) {
                $imageData = substr($imageData, strpos($imageData, ',') + 1);
                $ext = strtolower($type[1]);
                $mime = "image/{$ext}";
                $allowedExts = ['jpg', 'jpeg', 'png', 'webp'];
                if (!in_array($ext, $allowedExts)) {
                    return null;
                }
                $binary = base64_decode($imageData);
                if ($binary === false) {
                    return null;
                }
                if (strlen($binary) > 5 * 1024 * 1024) {
                    return null;
                }
                $imgInfo = @getimagesizefromstring($binary);
                if (!$imgInfo) {
                    return null;
                }
            } else {
                // Reject payload without MIME prefix — extension cannot be verified
                return null;
            }
        }

        if ($binary === null || $binary === false) {
            return null;
        }

        $path = 'completion_photos/completion_' . $transactionId . '_' . time() . '.' . $ext;

        if ($useS3) {
            $this->s3Request('PUT', $path, $binary, $mime);
            return $publicBaseUrl ? "{$publicBaseUrl}/{$path}" : $path;
        }

        File::ensureDirectoryExists(storage_path('app/public/completion_photos'));
        Storage::disk('public')->put($path, $binary);
        return url('storage/' . $path);
    }

    /**
     * Get compressed logo as base64 for PDF embedding.
     * Resizes to max 150px and compresses to JPEG quality 60.
     */
    private function getCompressedLogoBase64(int $maxSize = 150, int $quality = 60): string
    {
        $logoPath = public_path('images/logo.png');
        if (!file_exists($logoPath))
            return '';

        $info = getimagesize($logoPath);
        if (!$info)
            return '';

        $src = imagecreatefrompng($logoPath);
        if (!$src)
            return '';

        $origW = imagesx($src);
        $origH = imagesy($src);
        $ratio = min($maxSize / $origW, $maxSize / $origH, 1);
        $newW = (int) round($origW * $ratio);
        $newH = (int) round($origH * $ratio);

        $dst = imagecreatetruecolor($newW, $newH);
        $white = imagecolorallocate($dst, 255, 255, 255);
        imagefill($dst, 0, 0, $white);
        imagecopyresampled($dst, $src, 0, 0, 0, 0, $newW, $newH, $origW, $origH);
        unset($src);

        ob_start();
        imagejpeg($dst, null, $quality);
        $data = ob_get_clean();
        unset($dst);

        return 'data:image/jpeg;base64,' . base64_encode($data);
    }

    public function store(Request $request)
    {
        $validated = $request->validate([
            'payment_method' => 'required|string',
            'order_type' => 'required|in:dine_in,take_away,online',
            'table_id' => 'nullable|integer',
            'customer_name' => 'nullable|string',
            'notes' => 'nullable|string',
            'items' => 'required|array',
            'items.*.product_id' => 'required|integer',
            'items.*.quantity' => 'required|integer|min:1',
            'items.*.notes' => 'nullable|string',
            'items.*.extra_charge' => 'nullable|numeric',
            'items.*.use_cup' => 'nullable|boolean',
            'amount_received' => 'nullable|numeric',
            'change_amount' => 'nullable|numeric',
            'completion_photo' => 'nullable|image|mimes:jpeg,png,jpg,webp|max:5120',
            'completion_photo_base64' => 'nullable|string|max:7000000',
        ]);

        try {
            DB::beginTransaction();

            $productIds = array_column($validated['items'], 'product_id');
            $productMap = Product::with(['ingredients.rawMaterial', 'category'])->whereIn('id', $productIds)->get()->keyBy('id');

            $subtotal = 0;
            $items = [];

            foreach ($validated['items'] as $item) {
                if (!isset($productMap[$item['product_id']])) {
                    throw new \Exception("Produk ID {$item['product_id']} tidak ditemukan.");
                }
                /** @var Product $product */
                $product = $productMap[$item['product_id']];
                $extraCharge = floatval($item['extra_charge'] ?? 0);
                $itemSubtotal = ($product->price + $extraCharge) * $item['quantity'];
                $subtotal += $itemSubtotal;

                $product->decrement('stock', $item['quantity']);

                $items[] = [
                    'product_id' => $product->id,
                    'quantity' => $item['quantity'],
                    'unit_price' => $product->price,
                    'subtotal' => $itemSubtotal,
                    'notes' => $item['notes'] ?? null,
                    'extra_charge' => $extraCharge,
                ];
            }

            $tax = 0;
            $total = $subtotal + $tax;
            $branchId = Branch::currentId($request);

            $transaction = Transaction::create([
                'branch_id' => $branchId,
                'user_id' => Auth::id(),
                'table_id' => $request->input('table_id'),
                'order_type' => $validated['order_type'],
                'customer_name' => $validated['customer_name'] ?? null,
                'subtotal' => $subtotal,
                'tax' => $tax,
                'total' => $total,
                'payment_method' => $validated['payment_method'],
                'payment_status' => 'unpaid',
                'kitchen_status' => 'pending',
                'notes' => $validated['notes'] ?? null,
                'amount_received' => $validated['amount_received'] ?? null,
                'change_amount' => $validated['change_amount'] ?? null,
            ]);

            // Ensure transaction ID is properly populated (fixes Libsql/Turso driver returning 0 for lastInsertId)
            if (empty($transaction->id) || (int) $transaction->id <= 0) {
                try {
                    $row = DB::selectOne('SELECT last_insert_rowid() AS id');
                    $lastId = $row ? (is_object($row) ? ($row->id ?? 0) : ($row['id'] ?? 0)) : 0;
                    if ($lastId > 0) {
                        $transaction->id = (int) $lastId;
                    } else {
                        $transaction->id = (int) DB::table('transactions')->where('user_id', Auth::id())->max('id');
                    }
                } catch (\Throwable $e) {
                    $transaction->id = (int) DB::table('transactions')->where('user_id', Auth::id())->max('id');
                }
            }

            // Handle Photo Saving (Supabase Storage)
            if ($photoUrl = $this->uploadCompletionPhoto($request, $transaction->id)) {
                $transaction->update(['completion_photo' => $photoUrl]);
            }

            $now = now();
            TransactionItem::insert(array_map(fn($item) => array_merge($item, [
                'transaction_id' => $transaction->id,
                'created_at' => $now,
                'updated_at' => $now,
            ]), $items));

            $cupMaterial = RawMaterial::where('branch_id', $branchId)->where('name', 'Cup')->first()
                ?? RawMaterial::where('name', 'Cup')->first();

            // Accumulate all raw material deductions in memory first
            $deductions = [];

            foreach ($validated['items'] as $item) {
                /** @var Product $product */
                $product = $productMap[$item['product_id']];

                $itemUsesCup = isset($item['use_cup']) ? (bool) $item['use_cup'] : true;
                $cupDeducted = false;

                foreach ($product->ingredients as $ingredient) {
                    if (!$ingredient->rawMaterial) continue;

                    // Skip 'Cup' ingredient deduction if useCup is false
                    if (strtolower($ingredient->rawMaterial->name ?? '') === 'cup') {
                        if (!$itemUsesCup) continue;
                        $cupDeducted = true;
                    }

                    $matId = $ingredient->raw_material_id;
                    $totalUsed = $ingredient->quantity_used * $item['quantity'];

                    if (!isset($deductions[$matId])) {
                        $deductions[$matId] = ['qty' => 0.0, 'reasons' => []];
                    }
                    $deductions[$matId]['qty'] -= $totalUsed;
                    $deductions[$matId]['reasons'][] = 'Pesanan #' . $transaction->id . ' - ' . $product->name . ' x' . $item['quantity'];
                }

                // Only deduct cup for drink products if not already deducted via ingredients
                $catName = strtolower($product->category->name ?? '');
                $isDrink = str_contains($catName, 'kopi') || str_contains($catName, 'coffee') || str_contains($catName, 'minum') || str_contains($catName, 'tea') || str_contains($catName, 'milk');

                if ($itemUsesCup && $isDrink && !$cupDeducted && $cupMaterial) {
                    $cupId = $cupMaterial->id;
                    if (!isset($deductions[$cupId])) {
                        $deductions[$cupId] = ['qty' => 0.0, 'reasons' => []];
                    }
                    $deductions[$cupId]['qty'] -= $item['quantity'];
                    $deductions[$cupId]['reasons'][] = 'Cup untuk Pesanan #' . $transaction->id . ' - ' . $product->name . ' x' . $item['quantity'];
                }
            }

            $this->batchAdjustRawMaterials($deductions, 'order_deduction', Auth::id());

            ActivityLog::log('order_created', 'Pesanan #' . $transaction->id . ' dibuat oleh ' . (Auth::user()->name ?? 'System'), [
                'transaction_id' => $transaction->id,
                'total' => $total,
                'customer_name' => $validated['customer_name'] ?? 'Tamu',
                'items_count' => count($items),
               'has_photo' => !empty($transaction->completion_photo),
            ]);

            DB::commit();

            return response()->json([
                'message' => 'Transaction successful',
                'transaction' => $transaction->load('items.product')
            ], 201);

        } catch (\Exception $e) {
            DB::rollBack();
            Log::error('Transaction store failed', ['error' => $e->getMessage(), 'trace' => $e->getTraceAsString()]);
            $message = app()->environment('production') ? 'Transaction failed. Please try again.' : $e->getMessage();
            return response()->json(['message' => $message], 500);
        }
    }

    private function getFilteredHistoryQuery(?string $filter = null, ?Request $request = null)
    {
        $tz  = config('app.timezone', 'Asia/Makassar');
        $fmt = 'Y-m-d H:i:s';
        $branchId = Branch::currentId($request);

        $query = Transaction::with(['items.product', 'table', 'user'])
            ->where('branch_id', $branchId)
            ->where('kitchen_status', 'completed');

        if (!$filter) {
            return $query->orderBy('created_at', 'desc');
        }

        if ($filter === 'daily') {
            $start = \Carbon\Carbon::now($tz)->startOfDay()->format($fmt);
            $end   = \Carbon\Carbon::now($tz)->endOfDay()->format($fmt);
            $query->whereBetween('created_at', [$start, $end]);

        } elseif ($filter === 'weekly') {
            $start = \Carbon\Carbon::now($tz)->startOfWeek()->startOfDay()->format($fmt);
            $end   = \Carbon\Carbon::now($tz)->endOfWeek()->endOfDay()->format($fmt);
            $query->whereBetween('created_at', [$start, $end]);

        } elseif ($filter === 'monthly') {
            $start = \Carbon\Carbon::now($tz)->startOfMonth()->startOfDay()->format($fmt);
            $end   = \Carbon\Carbon::now($tz)->endOfMonth()->endOfDay()->format($fmt);
            $query->whereBetween('created_at', [$start, $end]);

        } elseif (str_starts_with($filter, 'date:')) {
            $date  = substr($filter, 5);
            $start = \Carbon\Carbon::parse($date, $tz)->startOfDay()->format($fmt);
            $end   = \Carbon\Carbon::parse($date, $tz)->endOfDay()->format($fmt);
            $query->whereBetween('created_at', [$start, $end]);

        } elseif (str_starts_with($filter, 'date_range:')) {
            $parts = explode(',', substr($filter, 11));
            if (count($parts) === 2) {
                $start = \Carbon\Carbon::parse(trim($parts[0]), $tz)->startOfDay()->format($fmt);
                $end   = \Carbon\Carbon::parse(trim($parts[1]), $tz)->endOfDay()->format($fmt);
                $query->whereBetween('created_at', [$start, $end]);
            }

        } elseif (str_starts_with($filter, 'week:')) {
            $parts = explode(',', substr($filter, 5));
            if (count($parts) === 2) {
                $year  = (int) $parts[0];
                $week  = (int) $parts[1];
                $start = \Carbon\Carbon::now($tz)->setISODate($year, $week)->startOfWeek()->startOfDay()->format($fmt);
                $end   = \Carbon\Carbon::now($tz)->setISODate($year, $week)->endOfWeek()->endOfDay()->format($fmt);
                $query->whereBetween('created_at', [$start, $end]);
            }

        } elseif (str_starts_with($filter, 'month:')) {
            $parts = explode(',', substr($filter, 6));
            if (count($parts) === 2) {
                $year  = (int) $parts[0];
                $month = (int) $parts[1];
                $start = \Carbon\Carbon::createFromDate($year, $month, 1, $tz)->startOfMonth()->startOfDay()->format($fmt);
                $end   = \Carbon\Carbon::createFromDate($year, $month, 1, $tz)->endOfMonth()->endOfDay()->format($fmt);
                $query->whereBetween('created_at', [$start, $end]);
            }
        }

        return $query->orderBy('created_at', 'desc');
    }

    public function history(Request $request)
    {
        $transactions = $this->getFilteredHistoryQuery($request->query('filter'), $request)->limit(100)->get();
        return response()->json($transactions);
    }

    // ── Saved Transactions (draft / hold) ─────────────────────────────────────

    /**
     * Save current cart items as a "held" transaction (kitchen_status = 'saved').
     * No stock deduction happens — items are only stored for later checkout.
     */
    public function saveTransaction(Request $request)
    {
        Log::info('saveTransaction called', ['input' => $request->all()]);

        try {
            $validated = $request->validate([
                'customer_name' => 'nullable|string|max:255',
                'order_type'    => 'nullable|in:dine_in,take_away,online',
                'table_id'      => 'nullable|integer',
                'notes'         => 'nullable|string',
                'items'         => 'required|array|min:1',
                'items.*.product_id' => 'required|integer',
                'items.*.quantity'   => 'required|integer|min:1',
                'items.*.notes'      => 'nullable|string',
                'items.*.extra_charge' => 'nullable|numeric',
                'items.*.use_cup'    => 'nullable|boolean',
            ]);
        } catch (\Illuminate\Validation\ValidationException $e) {
            Log::error('saveTransaction validation failed', ['errors' => $e->errors()]);
            return response()->json(['success' => false, 'error' => 'Validation failed', 'details' => $e->errors()], 422);
        }

        try {
            DB::beginTransaction();

            $productIds = array_column($validated['items'], 'product_id');
            $productMap = Product::whereIn('id', $productIds)->get()->keyBy('id');

            $total = 0;
            foreach ($validated['items'] as $item) {
                $product = $productMap[$item['product_id']] ?? null;
                if (!$product) continue;
                $extra = floatval($item['extra_charge'] ?? 0);
                $total += ($product->price + $extra) * $item['quantity'];
            }

            $transaction = Transaction::create([
                'branch_id'      => Branch::currentId($request),
                'user_id'        => Auth::id(),
                'table_id'       => $request->input('table_id'),
                'customer_name'  => $validated['customer_name'] ?? 'Tamu',
                'order_type'     => $validated['order_type'] ?? 'dine_in',
                'payment_method' => 'pending',
                'notes'          => $validated['notes'] ?? null,
                'subtotal'       => $total,
                'tax'            => 0,
                'total'          => $total,
                'kitchen_status' => 'saved',
            ]);

            // Ensure transaction ID is properly populated (fixes Libsql/Turso driver returning 0 for lastInsertId)
            if (empty($transaction->id) || (int) $transaction->id <= 0) {
                try {
                    $row = DB::selectOne('SELECT last_insert_rowid() AS id');
                    $lastId = $row ? (is_object($row) ? ($row->id ?? 0) : ($row['id'] ?? 0)) : 0;
                    if ($lastId > 0) {
                        $transaction->id = (int) $lastId;
                    } else {
                        $transaction->id = (int) DB::table('transactions')->where('user_id', Auth::id())->max('id');
                    }
                } catch (\Throwable $e) {
                    $transaction->id = (int) DB::table('transactions')->where('user_id', Auth::id())->max('id');
                }
            }

            $now = now();
            $insertItems = [];
            foreach ($validated['items'] as $item) {
                $product = $productMap[$item['product_id']] ?? null;
                if (!$product) continue;
                $extra = floatval($item['extra_charge'] ?? 0);
                $insertItems[] = [
                    'transaction_id' => $transaction->id,
                    'product_id'     => $item['product_id'],
                    'quantity'       => $item['quantity'],
                    'unit_price'     => $product->price + $extra,
                    'subtotal'       => ($product->price + $extra) * $item['quantity'],
                    'notes'          => $item['notes'] ?? null,
                    'extra_charge'   => $extra,
                    'created_at'     => $now,
                    'updated_at'     => $now,
                ];
            }
            if (!empty($insertItems)) {
                TransactionItem::insert($insertItems);
            }

            DB::commit();
            return response()->json([
                'success' => true,
                'transaction' => $transaction->load('items.product'),
            ]);
        } catch (\Exception $e) {
            DB::rollBack();
            Log::error('Save transaction failed', ['error' => $e->getMessage(), 'trace' => $e->getTraceAsString()]);
            $message = app()->environment('production') ? 'Transaction failed. Please try again.' : $e->getMessage();
            return response()->json(['success' => false, 'error' => $message], 500);
        }
    }

    /**
     * List all saved (held) transactions for the authenticated user.
     */
    public function savedList(Request $request)
    {
        $branchId = Branch::currentId($request);
        $transactions = Transaction::with(['items.product.category', 'user'])
            ->where('branch_id', $branchId)
            ->where('kitchen_status', 'saved')
            ->orderBy('created_at', 'desc')
            ->get();

        return response()->json($transactions);
    }

    /**
     * Delete a saved transaction (discard held order).
     */
    public function deleteSaved(int $id)
    {
        $transaction = Transaction::where('id', $id)
            ->where('kitchen_status', 'saved')
            ->firstOrFail();

        $transaction->items()->delete();
        $transaction->delete();

        return response()->json(['success' => true]);
    }

    /**
     * Activate a saved transaction: validate stock, deduct ingredients, set status to 'pending'.
     */
    public function activateSaved(Request $request, int $id)
    {
        $validated = $request->validate([
            'payment_method' => 'required|string',
            'customer_name'  => 'nullable|string',
            'order_type'     => 'nullable|in:dine_in,take_away,online',
            'amount_received' => 'nullable|numeric',
            'change_amount'   => 'nullable|numeric',
            'use_cup'         => 'nullable|boolean',
        ]);

        $transaction = Transaction::with(['items.product.ingredients.rawMaterial', 'items.product.category'])
            ->where('id', $id)
            ->where('kitchen_status', 'saved')
            ->firstOrFail();

        try {
            DB::beginTransaction();

            // ── Stok bahan baku diperbolehkan minus (tidak memblokir pesanan) ──

            // ── Deduct product stock & raw materials ──────────────────────
            $useCup = (bool) $request->input('use_cup', true);
            $cupMaterial = RawMaterial::where('branch_id', $transaction->branch_id)->where('name', 'Cup')->first()
                ?? RawMaterial::where('name', 'Cup')->first();
            $drinkCategories = ['kopi', 'non-kopi', 'coffee', 'non-coffee'];
            $deductions = [];

            foreach ($transaction->items as $txItem) {
                $product = $txItem->product;
                if (!$product) continue;

                $product->decrement('stock', $txItem->quantity);

                $cupDeducted = false;

                foreach ($product->ingredients as $ingredient) {
                    if (!$ingredient->rawMaterial) continue;

                    if (strtolower($ingredient->rawMaterial->name ?? '') === 'cup') {
                        if (!$useCup) continue;
                        $cupDeducted = true;
                    }

                    $matId = $ingredient->raw_material_id;
                    $totalUsed = $ingredient->quantity_used * $txItem->quantity;

                    if (!isset($deductions[$matId])) {
                        $deductions[$matId] = ['qty' => 0.0, 'reasons' => []];
                    }
                    $deductions[$matId]['qty'] -= $totalUsed;
                    $deductions[$matId]['reasons'][] = "Pesanan #{$transaction->id} – {$product->name} x{$txItem->quantity}";
                }

                // Deduct cup for drink categories if use_cup is true and not already deducted via ingredients
                if ($useCup && !$cupDeducted && $cupMaterial) {
                    $catName = strtolower($product->category->name ?? '');
                    if (in_array($catName, $drinkCategories)) {
                        $cupId = $cupMaterial->id;
                        if (!isset($deductions[$cupId])) {
                            $deductions[$cupId] = ['qty' => 0.0, 'reasons' => []];
                        }
                        $deductions[$cupId]['qty'] -= $txItem->quantity;
                        $deductions[$cupId]['reasons'][] = "Cup untuk Pesanan #{$transaction->id} – {$product->name} x{$txItem->quantity}";
                    }
                }
            }

            $this->batchAdjustRawMaterials($deductions, 'order_deduction', Auth::id());

            // ── Update transaction status ─────────────────────────────────
            $transaction->update([
                'kitchen_status' => 'pending',
                'payment_method' => $validated['payment_method'],
                'payment_status' => 'unpaid',
                'customer_name'  => $validated['customer_name'] ?? $transaction->customer_name,
                'order_type'     => $validated['order_type'] ?? $transaction->order_type,
                'amount_received' => $validated['amount_received'] ?? null,
                'change_amount'   => $validated['change_amount'] ?? null,
            ]);

            DB::commit();
            return response()->json(['success' => true, 'transaction' => $transaction->fresh()]);
        } catch (\Exception $e) {
            DB::rollBack();
            Log::error('Activate saved transaction failed', ['error' => $e->getMessage(), 'trace' => $e->getTraceAsString()]);
            $message = app()->environment('production') ? 'Transaction failed. Please try again.' : $e->getMessage();
            return response()->json(['success' => false, 'error' => $message], 500);
        }
    }

    private function resolveUser(Request $request)
    {
        return auth('sanctum')->user();

        return $user;
    }

    public function exportExcel(Request $request)
    {
        ini_set('memory_limit', '256M');
        set_time_limit(120);

        $user = $this->resolveUser($request);

        if (!$user) {
            return response()->json(['message' => 'Akses ditolak. Silakan login kembali.'], 401);
        }

        if (!\App\Models\RolePermission::isAllowed('export_history', $user->role)) {
            return response()->json(['message' => 'Akses ditolak. Anda tidak memiliki izin untuk export.'], 403);
        }

        try {
            $transactions = $this->getFilteredHistoryQuery($request->query('filter'))->limit(2000)->get();
            return \Maatwebsite\Excel\Facades\Excel::download(new \App\Exports\HistoryExport($transactions), 'history_transactions.xlsx');
        } catch (\Exception $e) {
            Log::error('Export Excel failed', ['error' => $e->getMessage(), 'trace' => $e->getTraceAsString()]);
            $message = app()->environment('production') ? 'Export failed. Please try again.' : $e->getMessage();
            return response()->json(['message' => $message], 500);
        }
    }

    public function exportPdf(Request $request)
    {
        ini_set('memory_limit', '512M');
        set_time_limit(300);

        $user = $this->resolveUser($request);

        if (!$user) {
            return response()->json(['message' => 'Akses ditolak. Silakan login kembali.'], 401);
        }

        if (!\App\Models\RolePermission::isAllowed('export_history', $user->role)) {
            return response()->json(['message' => 'Akses ditolak. Anda tidak memiliki izin untuk export.'], 403);
        }

        try {
            $filter = $request->query('filter');

            // Aggregate by day — works for any number of rows without memory issues
            $query = $this->getFilteredHistoryQuery($filter);

            $totalProcessed = (clone $query)->sum('total');
            $totalCount = (clone $query)->count();
            $startDate = (clone $query)->min('created_at');
            $endDate = (clone $query)->max('created_at');

            // Group by date (SQLite-compatible: strftime)
            $dailySummary = (clone $query)
                ->selectRaw("strftime('%Y-%m-%d', created_at) as day, COUNT(*) as trx_count, SUM(total) as day_total, SUM(CASE WHEN payment_method='cash' THEN 1 ELSE 0 END) as cash_count, SUM(CASE WHEN payment_method='qris' THEN 1 ELSE 0 END) as qris_count")
                ->groupByRaw("strftime('%Y-%m-%d', created_at)")
                ->orderByRaw("strftime('%Y-%m-%d', created_at) DESC")
                ->get();

            $generatedOn = now();
            $logoBase64 = $this->getCompressedLogoBase64();

            $pdf = \Barryvdh\DomPDF\Facade\Pdf::loadView('exports.history_pdf', [
                'dailySummary' => $dailySummary,
                'totalProcessed' => $totalProcessed,
                'totalCount' => $totalCount,
                'startDate' => $startDate ? \Carbon\Carbon::parse($startDate) : null,
                'endDate' => $endDate ? \Carbon\Carbon::parse($endDate) : null,
                'generatedOn' => $generatedOn,
                'logoBase64' => $logoBase64,
                'filter' => $filter,
            ]);

            $pdf->setPaper('A4', 'portrait');

            return $pdf->download('history_transactions.pdf');
        } catch (\Exception $e) {
            Log::error('Export PDF failed', ['error' => $e->getMessage(), 'trace' => $e->getTraceAsString()]);
            $message = app()->environment('production') ? 'Export failed. Please try again.' : $e->getMessage();
            return response()->json(['message' => $message], 500);
        }
    }

    public function exportReceiptPdf(Request $request, int $id)
    {
        $user = $this->resolveUser($request);

        if (!$user) {
            return response()->json(['message' => 'Akses ditolak. Silakan login kembali.'], 401);
        }

        /** @var Transaction $transaction */
        $transaction = Transaction::with(['items.product', 'user', 'table'])
            ->where('branch_id', Branch::currentId($request))
            ->findOrFail($id);

        $logoBase64 = $this->getCompressedLogoBase64();

        $pdf = \Barryvdh\DomPDF\Facade\Pdf::loadView('exports.receipt_80mm', [
            'transaction' => $transaction,
            'logoBase64' => $logoBase64,
        ]);

        $itemCount = $transaction->items->count();
        $baseHeight = 650;
        $perItemHeight = 120;
        $calculatedHeight = $baseHeight + ($itemCount * $perItemHeight);
        $minHeight = 800;
        $pageHeight = max($minHeight, $calculatedHeight);

        $pdf->setPaper([0, 0, 226.77, $pageHeight], 'portrait');

        return $pdf->stream('receipt-' . $id . '.pdf');
    }

    public function activeOrders(Request $request)
    {
        $branchId = Branch::currentId($request);
        $transactions = Transaction::with(['items.product:id,name,price', 'table:id,name', 'user:id,name'])
            ->where('branch_id', $branchId)
            ->whereIn('kitchen_status', ['pending', 'processing'])
            ->orderBy('created_at', 'asc')
            ->limit(200)
            ->get();

        return response()->json($transactions);
    }

    public function updateStatus(Request $request, int $id)
    {
        $transaction = Transaction::where('branch_id', Branch::currentId($request))->findOrFail($id);

        $rules = [
            'kitchen_status' => 'required|in:pending,processing,completed',
            'order_type' => 'nullable|in:dine_in,take_away,online',
            'amount_received' => 'nullable|numeric',
            'change_amount' => 'nullable|numeric',
        ];

        // If status is completed, either completion_photo or completion_photo_base64 must be present
        if ($request->kitchen_status === 'completed') {
            $rules['completion_photo'] = 'required_without:completion_photo_base64|nullable|image|mimes:jpeg,png,jpg,webp|max:5120';
            $rules['completion_photo_base64'] = 'required_without:completion_photo|nullable|string|max:7000000';
        }

        $validated = $request->validate($rules);

        $oldStatus = $transaction->kitchen_status;
        $updateData = [
            'kitchen_status' => $validated['kitchen_status'],
            'amount_received' => $validated['amount_received'] ?? $transaction->amount_received,
            'change_amount' => $validated['change_amount'] ?? $transaction->change_amount,
        ];

        // Save order_type if provided 
        if ($request->filled('order_type')) {
            $updateData['order_type'] = $request->input('order_type');
        }

        if ($validated['kitchen_status'] === 'completed') {
            $updateData['payment_status'] = 'paid';
        }

        // Handle Photo Upload (Supabase Storage)
        if ($photoUrl = $this->uploadCompletionPhoto($request, $id, $transaction->completion_photo)) {
            $updateData['completion_photo'] = $photoUrl;
        }

        $transaction->update($updateData);

        // Audit Log
        ActivityLog::log('order_status_updated', 'Status pesanan #' . $transaction->id . ' diubah dari ' . $oldStatus . ' ke ' . $validated['kitchen_status'], [
            'transaction_id' => $transaction->id,
            'old_status' => $oldStatus,
            'new_status' => $validated['kitchen_status'],
            'has_photo' => !empty($transaction->completion_photo),
        ]);

        return response()->json([
            'message' => 'Status updated',
            'transaction' => $transaction->load('items.product')
        ]);
    }

    public function destroy(Request $request, int $id)
    {
        $transaction = Transaction::with(['items.product.ingredients.rawMaterial'])
            ->where('branch_id', Branch::currentId($request))
            ->findOrFail($id);

        if ($transaction->payment_status === 'paid') {
            return response()->json(['message' => 'Pesanan yang sudah dibayar tidak dapat dihapus'], 400);
        }

        try {
            DB::beginTransaction();

            $restorations = [];

            foreach ($transaction->items as $item) {
                // Restore product stock
                $product = $item->product;
                if ($product) {
                    $product->increment('stock', $item->quantity);

                    foreach ($product->ingredients as $ingredient) {
                        if (!$ingredient->rawMaterial) continue;

                        $matId = $ingredient->raw_material_id;
                        $totalToRestore = $ingredient->quantity_used * $item->quantity;

                        if (!isset($restorations[$matId])) {
                            $restorations[$matId] = ['qty' => 0.0, 'reasons' => []];
                        }
                        $restorations[$matId]['qty'] += $totalToRestore;
                        $restorations[$matId]['reasons'][] = 'Pembatalan Pesanan #' . $transaction->id . ' - ' . $product->name . ' x' . $item->quantity;
                    }
                }
            }

            $this->batchAdjustRawMaterials($restorations, 'order_cancelled', Auth::id());

            ActivityLog::log('order_deleted', 'Pesanan #' . $transaction->id . ' dihapus oleh ' . (Auth::user()->name ?? 'System'));

            $transaction->delete();
            DB::commit();

            return response()->json(['message' => 'Pesanan berhasil dihapus']);
        } catch (\Exception $e) {
            DB::rollBack();
            Log::error('Delete transaction failed', ['error' => $e->getMessage(), 'trace' => $e->getTraceAsString()]);
            $message = app()->environment('production') ? 'Transaction failed. Please try again.' : $e->getMessage();
            return response()->json(['message' => $message], 500);
        }
    }
}