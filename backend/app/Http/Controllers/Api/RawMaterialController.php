<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\RawMaterial;
use App\Models\ProductIngredient;
use App\Models\StockLog;
use App\Models\Branch;
use App\Models\RolePermission;
use App\Services\SupabaseStorageService;
use Illuminate\Http\Request;
use Illuminate\Support\Str;

class RawMaterialController extends Controller
{
    public function index(Request $request)
    {
        $branchId = Branch::currentId($request);
        return response()->json(
            RawMaterial::select([
                'id', 'branch_id', 'name', 'brand', 'stock', 'unit',
                'unit_large', 'unit_small', 'conversion_value',
                'price_per_large_unit', 'price_per_small_unit',
                'min_stock', 'is_active', 'image',
            ])
                ->where('branch_id', $branchId)
                ->where('is_active', true)
                ->get()
        );
    }

    public function store(Request $request)
    {
        /** @var \App\Models\User|null $user */
        $user = $request->user();
        if (!$user || !RolePermission::isAllowed('manage_stock', $user->role)) {
            return response()->json(['message' => 'Akses ditolak. Anda tidak memiliki izin untuk mengelola bahan baku.'], 403);
        }

        $validated = $request->validate([
            'name'                 => 'required|string|max:255',
            'brand'                => 'nullable|string|max:255',
            'is_active'            => 'nullable|boolean',
            'image'                => 'nullable|image|mimes:jpeg,png,jpg,webp,gif|max:5120',
            'image_base64'         => 'nullable|string',
            'unit_large'           => 'nullable|string|max:100',
            'large_unit'           => 'nullable|string|max:100',
            'unit_small'           => 'nullable|string|max:100',
            'small_unit'           => 'nullable|string|max:100',
            'conversion_value'     => 'nullable|numeric|min:0.01',
            'conversion_rate'      => 'nullable|numeric|min:0.01',
            'unit'                 => 'required|string|max:100',
            'price_per_large_unit' => 'nullable|numeric|min:0',
            'large_unit_price'     => 'nullable|numeric|min:0',
            'price_per_small_unit' => 'nullable|numeric|min:0',
            'small_unit_price'     => 'nullable|numeric|min:0',
            'stock'                => 'nullable|numeric',
            'min_stock'            => 'nullable|numeric|min:0',
        ]);

        $unitLarge = $validated['unit_large'] ?? $validated['large_unit'] ?? null;
        $unitSmall = $validated['unit_small'] ?? $validated['small_unit'] ?? null;
        $conversion = (float) ($validated['conversion_value'] ?? $validated['conversion_rate'] ?? 1000);
        $priceLarge = $validated['price_per_large_unit'] ?? $validated['large_unit_price'] ?? null;
        $priceSmall = $validated['price_per_small_unit'] ?? $validated['small_unit_price'] ?? null;

        if (!$unitLarge || !$unitSmall || $priceLarge === null) {
            return response()->json([
                'message' => 'Satuan besar, satuan kecil, dan harga per satuan besar wajib diisi.',
            ], 422);
        }

        if ($priceSmall === null && $conversion > 0) {
            $priceSmall = round((float) $priceLarge / $conversion, 4);
        }

        try {
            $imageUrl = SupabaseStorageService::uploadFromRequest(
                $request,
                'image',
                'image_base64',
                'raw-materials',
                'raw_material_' . Str::ulid()
            );
        } catch (\Throwable $e) {
            return response()->json([
                'message' => 'Gagal upload gambar bahan baku ke Supabase: ' . $e->getMessage(),
            ], 500);
        }

        $material = RawMaterial::create([
            'branch_id'            => Branch::currentId($request),
            'name'                 => $validated['name'],
            'brand'                => $validated['brand'] ?? null,
            'is_active'            => $validated['is_active'] ?? true,
            'image'                => $imageUrl,
            'unit_large'           => $unitLarge,
            'unit_small'           => $unitSmall,
            'conversion_value'     => $conversion,
            'unit'                 => $validated['unit'],
            'price_per_large_unit' => (float) $priceLarge,
            'price_per_small_unit' => (float) ($priceSmall ?? 0),
            'stock'                => (float) ($validated['stock'] ?? 0),
            'min_stock'            => (float) ($validated['min_stock'] ?? 0),
        ]);

        return response()->json($material, 201);
    }

    public function update(Request $request, string $id)
    {
        /** @var \App\Models\User|null $user */
        $user = $request->user();
        if (!$user || !RolePermission::isAllowed('manage_stock', $user->role)) {
            return response()->json(['message' => 'Akses ditolak. Anda tidak memiliki izin untuk mengelola stok.'], 403);
        }

        $branchId = Branch::currentId($request);
        $material = RawMaterial::where('branch_id', $branchId)->find($id);

        if (!$material) {
            return response()->json(['message' => 'Bahan baku tidak ditemukan di cabang ini'], 404);
        }

        $validated = $request->validate([
            'name'                 => 'sometimes|string|max:255',
            'brand'                => 'nullable|string|max:255',
            'is_active'            => 'sometimes|boolean',
            'image'                => 'nullable|image|mimes:jpeg,png,jpg,webp,gif|max:5120',
            'image_base64'         => 'nullable|string',
            'remove_image'         => 'nullable|boolean',
            'unit_large'           => 'sometimes|string|max:100',
            'large_unit'           => 'sometimes|string|max:100',
            'unit_small'           => 'sometimes|string|max:100',
            'small_unit'           => 'sometimes|string|max:100',
            'conversion_value'     => 'sometimes|numeric|min:0.01',
            'conversion_rate'      => 'sometimes|numeric|min:0.01',
            'unit'                 => 'sometimes|string|max:100',
            'price_per_large_unit' => 'sometimes|numeric|min:0',
            'large_unit_price'     => 'sometimes|numeric|min:0',
            'price_per_small_unit' => 'nullable|numeric|min:0',
            'small_unit_price'     => 'nullable|numeric|min:0',
            'stock'                => 'sometimes|numeric',
            'min_stock'            => 'sometimes|numeric|min:0',
        ]);

        $oldStock = (float) $material->stock;

        $updateData = [];
        if (array_key_exists('name', $validated)) $updateData['name'] = $validated['name'];
        if (array_key_exists('brand', $validated)) $updateData['brand'] = $validated['brand'];
        if (array_key_exists('is_active', $validated)) $updateData['is_active'] = $validated['is_active'];
        if (array_key_exists('unit', $validated)) $updateData['unit'] = $validated['unit'];
        if (array_key_exists('stock', $validated)) $updateData['stock'] = (float) $validated['stock'];
        if (array_key_exists('min_stock', $validated)) $updateData['min_stock'] = (float) $validated['min_stock'];

        $unitLarge = $validated['unit_large'] ?? $validated['large_unit'] ?? null;
        if ($unitLarge !== null) $updateData['unit_large'] = $unitLarge;

        $unitSmall = $validated['unit_small'] ?? $validated['small_unit'] ?? null;
        if ($unitSmall !== null) $updateData['unit_small'] = $unitSmall;

        $conversion = $validated['conversion_value'] ?? $validated['conversion_rate'] ?? null;
        if ($conversion !== null) $updateData['conversion_value'] = (float) $conversion;

        $priceLarge = $validated['price_per_large_unit'] ?? $validated['large_unit_price'] ?? null;
        if ($priceLarge !== null) $updateData['price_per_large_unit'] = (float) $priceLarge;

        $priceSmall = $validated['price_per_small_unit'] ?? $validated['small_unit_price'] ?? null;
        if ($priceSmall !== null) {
            $updateData['price_per_small_unit'] = (float) $priceSmall;
        } elseif ($priceLarge !== null || $conversion !== null) {
            $effLarge = (float) ($priceLarge ?? $material->price_per_large_unit);
            $effConv = (float) ($conversion ?? $material->conversion_value);
            if ($effConv > 0) {
                $updateData['price_per_small_unit'] = round($effLarge / $effConv, 4);
            }
        }

        if ($request->boolean('remove_image')) {
            SupabaseStorageService::deleteByUrl($material->image);
            $updateData['image'] = null;
        } else {
            try {
                if ($imageUrl = SupabaseStorageService::uploadFromRequest(
                    $request,
                    'image',
                    'image_base64',
                    'raw-materials',
                    'raw_material_' . $material->id,
                    $material->image
                )) {
                    $updateData['image'] = $imageUrl;
                }
            } catch (\Throwable $e) {
                return response()->json([
                    'message' => 'Gagal upload gambar bahan baku ke Supabase: ' . $e->getMessage(),
                ], 500);
            }
        }

        $material->update($updateData);

        if (isset($updateData['stock']) && abs($updateData['stock'] - $oldStock) > 0.0001) {
            StockLog::create([
                'branch_id'       => $material->branch_id,
                'raw_material_id' => $material->id,
                'user_id'         => $user->id,
                'type'            => 'adjustment',
                'quantity'        => $updateData['stock'] - $oldStock,
                'stock_before'    => $oldStock,
                'stock_after'     => $updateData['stock'],
                'reason'          => 'Update bahan baku via App',
            ]);
        }

        return response()->json($material->fresh());
    }

    public function destroy(Request $request, string $id)
    {
        /** @var \App\Models\User|null $user */
        $user = $request->user();
        if (!$user || !RolePermission::isAllowed('manage_stock', $user->role)) {
            return response()->json(['message' => 'Akses ditolak. Anda tidak memiliki izin untuk menghapus bahan baku.'], 403);
        }

        $branchId = Branch::currentId($request);
        $material = RawMaterial::where('branch_id', $branchId)->find($id);
        if (!$material) {
            return response()->json(['message' => 'Bahan baku tidak ditemukan di cabang ini'], 404);
        }

        $usages = ProductIngredient::with('product:id,name')
            ->where('raw_material_id', $material->id)
            ->get();

        if ($usages->isNotEmpty()) {
            $productNames = $usages->map(fn ($u) => $u->product?->name)->filter()->unique()->values();
            $count = $productNames->count();
            $list = $productNames->take(3)->implode(', ');
            $more = $count > 3 ? ' dan lainnya' : '';

            return response()->json([
                'message' => "Bahan baku masih dipakai pada {$count} produk ({$list}{$more}) dan tidak bisa dihapus.",
            ], 422);
        }

        SupabaseStorageService::deleteByUrl($material->image);
        StockLog::where('raw_material_id', $material->id)->delete();
        $material->delete();

        return response()->json(['message' => 'Bahan baku berhasil dihapus']);
    }

    public function restock(Request $request, string $id)
    {
        /** @var \App\Models\User|null $user */
        $user = $request->user();
        if (!$user || !RolePermission::isAllowed('manage_stock', $user->role)) {
            return response()->json(['message' => 'Akses ditolak. Anda tidak memiliki izin untuk mengelola stok.'], 403);
        }

        $material = RawMaterial::find($id);
        if (!$material) {
            return response()->json(['message' => 'Bahan baku tidak ditemukan'], 404);
        }

        $validated = $request->validate([
            'quantity'       => 'required|numeric|min:0.01',
            'notes'          => 'nullable|string|max:500',
            'record_expense' => 'nullable|boolean',
            'expense_amount' => 'nullable|numeric|min:0',
        ]);

        $result = $material->restock(
            (float) $validated['quantity'],
            $validated['notes'] ?? null,
            $user->id,
            (bool) ($validated['record_expense'] ?? true),
            isset($validated['expense_amount']) ? (float) $validated['expense_amount'] : null
        );

        return response()->json([
            'message'  => 'Stok berhasil ditambahkan',
            'material' => $material->fresh(),
            'restock'  => [
                'stock_before'   => $result['stock_before'],
                'stock_after'    => $result['stock_after'],
                'added_quantity' => $result['added_quantity'],
                'expense_amount' => $result['expense_amount'],
            ],
        ]);
    }
}
