<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use Illuminate\Http\Request;
use App\Models\Product;
use App\Models\ProductIngredient;
use App\Models\StockLog;
use App\Models\Branch;
use App\Models\ActivityLog;
use App\Services\SupabaseStorageService;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;

class ProductController extends Controller
{
    public function index(Request $request)
    {
        $branchId = Branch::currentId($request);
        $query = Product::with([
            'category:id,name',
            'ingredients:id,product_id,raw_material_id,quantity_used',
            'ingredients.rawMaterial:id,name,stock,unit,price_per_small_unit',
        ])
            ->where('branch_id', $branchId)
            ->where('is_active', true);
        
        if ($request->has('category_id')) {
            $query->where('category_id', $request->category_id);
        }

        if ($request->has('search')) {
            $query->where('name', 'like', '%' . $request->search . '%');
        }
        
        return response()->json($query->get());
    }

    public function show(Request $request, string $id)
    {
        $branchId = Branch::currentId($request);
        $product = Product::with([
            'category:id,name',
            'ingredients:id,product_id,raw_material_id,quantity_used',
            'ingredients.rawMaterial:id,name,stock,unit,price_per_small_unit',
        ])
            ->where('branch_id', $branchId)
            ->find($id);
        
        if (!$product) {
            return response()->json(['message' => 'Product not found'], 404);
        }
        
        return response()->json($product);
    }

    public function store(Request $request)
    {
        /** @var \App\Models\User|null $user */
        $user = $request->user();
        if (!$user || !\App\Models\RolePermission::isAllowed('manage_stock', $user->role)) {
            return response()->json(['message' => 'Akses ditolak. Anda tidak memiliki izin untuk mengelola produk.'], 403);
        }

        $validated = $request->validate([
            'name'                         => 'required|string|max:255',
            'slug'                         => 'nullable|string|max:255',
            'category_id'                  => 'required|integer|exists:categories,id',
            'description'                  => 'nullable|string',
            'sku'                          => 'nullable|string|max:255',
            'price'                        => 'required|numeric|min:0',
            'is_active'                    => 'nullable|boolean',
            'image'                        => 'nullable|image|mimes:jpeg,png,jpg,webp,gif|max:5120',
            'image_base64'                 => 'nullable|string',
            'ingredients'                  => 'nullable|array',
            'ingredients.*.raw_material_id'=> 'required_with:ingredients|integer|exists:raw_materials,id',
            'ingredients.*.quantity'       => 'nullable|numeric|min:0.01',
            'ingredients.*.quantity_used'  => 'nullable|numeric|min:0.01',
        ]);

        $branchId = Branch::currentId($request);
        $baseSlug = Str::slug($validated['slug'] ?: $validated['name']);
        if ($baseSlug === '') {
            $baseSlug = 'product-' . time();
        }
        $slug = $baseSlug;
        if (Product::where('slug', $slug)->exists()) {
            $slug = $baseSlug . '-' . Str::lower(Str::random(4));
        }

        try {
            $imageUrl = SupabaseStorageService::uploadFromRequest(
                $request,
                'image',
                'image_base64',
                'products',
                'product_' . Str::ulid()
            );
        } catch (\Throwable $e) {
            return response()->json([
                'message' => 'Gagal upload gambar produk ke Supabase: ' . $e->getMessage(),
            ], 500);
        }

        $product = DB::transaction(function () use ($validated, $branchId, $slug, $imageUrl) {
            $product = Product::create([
                'branch_id'   => $branchId,
                'category_id' => $validated['category_id'],
                'name'        => $validated['name'],
                'slug'        => $slug,
                'description' => $validated['description'] ?? null,
                'sku'         => $validated['sku'] ?? null,
                'price'       => $validated['price'],
                'hpp'         => 0,
                'stock'       => 0,
                'image'       => $imageUrl,
                'is_active'   => $validated['is_active'] ?? true,
            ]);

            if (!empty($validated['ingredients'])) {
                foreach ($validated['ingredients'] as $ing) {
                    $qty = $ing['quantity'] ?? $ing['quantity_used'] ?? null;
                    if ($qty !== null && (float) $qty > 0) {
                        ProductIngredient::create([
                            'product_id'      => $product->id,
                            'raw_material_id' => $ing['raw_material_id'],
                            'quantity_used'   => (float) $qty,
                        ]);
                    }
                }
            }

            $product->calculateHpp();
            $product->syncStock();

            return $product;
        });

        ActivityLog::log('product_created', 'Produk "' . $product->name . '" dibuat oleh ' . ($user->name ?? 'Sistem'), [
            'product_id' => $product->id,
            'branch_id'  => $branchId,
            'price'      => $product->price,
        ]);

        return response()->json($product->fresh(['category', 'ingredients.rawMaterial']), 201);
    }

    public function update(Request $request, string $id)
    {
        /** @var \App\Models\User|null $user */
        $user = $request->user();
        if (!$user || !\App\Models\RolePermission::isAllowed('manage_stock', $user->role)) {
            return response()->json(['message' => 'Akses ditolak. Anda tidak memiliki izin untuk mengelola stok.'], 403);
        }

        $branchId = Branch::currentId($request);
        $product = Product::where('branch_id', $branchId)->find($id);
        
        if (!$product) {
            return response()->json(['message' => 'Produk tidak ditemukan di cabang ini'], 404);
        }
        
        $validated = $request->validate([
            'name'                          => 'sometimes|string|max:255',
            'slug'                          => 'nullable|string|max:255',
            'category_id'                   => 'sometimes|integer|exists:categories,id',
            'description'                   => 'nullable|string',
            'sku'                           => 'nullable|string|max:255',
            'stock'                         => 'sometimes|integer',
            'price'                         => 'sometimes|numeric|min:0',
            'is_active'                     => 'sometimes|boolean',
            'image'                         => 'nullable|image|mimes:jpeg,png,jpg,webp,gif|max:5120',
            'image_base64'                  => 'nullable|string',
            'remove_image'                  => 'nullable|boolean',
            'ingredients'                   => 'nullable|array',
            'ingredients.*.raw_material_id' => 'required_with:ingredients|integer|exists:raw_materials,id',
            'ingredients.*.quantity'        => 'nullable|numeric|min:0.01',
            'ingredients.*.quantity_used'   => 'nullable|numeric|min:0.01',
        ]);

        $oldStock = $product->stock;
        $oldPrice = $product->price;

        $updateData = $request->only(['name', 'category_id', 'description', 'sku', 'stock', 'price', 'is_active']);

        if ($request->has('slug') || $request->has('name')) {
            $baseSlug = Str::slug($validated['slug'] ?? ($validated['name'] ?? $product->name));
            if ($baseSlug !== '') {
                $slug = $baseSlug;
                if (Product::where('slug', $slug)->where('id', '!=', $product->id)->exists()) {
                    $slug = $baseSlug . '-' . Str::lower(Str::random(4));
                }
                $updateData['slug'] = $slug;
            }
        }

        if ($request->boolean('remove_image')) {
            SupabaseStorageService::deleteByUrl($product->image);
            $updateData['image'] = null;
        } else {
            try {
                if ($imageUrl = SupabaseStorageService::uploadFromRequest(
                    $request,
                    'image',
                    'image_base64',
                    'products',
                    'product_' . $product->id,
                    $product->image
                )) {
                    $updateData['image'] = $imageUrl;
                }
            } catch (\Throwable $e) {
                return response()->json([
                    'message' => 'Gagal upload gambar produk ke Supabase: ' . $e->getMessage(),
                ], 500);
            }
        }

        DB::transaction(function () use ($product, $updateData, $request, $validated) {
            $product->update($updateData);

            if ($request->has('ingredients')) {
                ProductIngredient::where('product_id', $product->id)->delete();
                foreach ($validated['ingredients'] ?? [] as $ing) {
                    $qty = $ing['quantity'] ?? $ing['quantity_used'] ?? null;
                    if ($qty !== null && (float) $qty > 0) {
                        ProductIngredient::create([
                            'product_id'      => $product->id,
                            'raw_material_id' => $ing['raw_material_id'],
                            'quantity_used'   => (float) $qty,
                        ]);
                    }
                }
                $product->calculateHpp();
                $product->syncStock();
            }
        });

        // Audit Log
        $userName = $user->name ?? 'Sistem';
        ActivityLog::log('product_updated', 'Produk "' . $product->name . '" diubah oleh ' . $userName, [
            'product_id' => $product->id,
            'old_stock' => $oldStock,
            'new_stock' => $product->stock,
            'old_price' => $oldPrice,
            'new_price' => $product->price,
        ]);
        
        return response()->json($product->fresh(['category', 'ingredients.rawMaterial']));
    }

    public function destroy(Request $request, string $id)
    {
        /** @var \App\Models\User|null $user */
        $user = $request->user();
        if (!$user || !\App\Models\RolePermission::isAllowed('manage_stock', $user->role)) {
            return response()->json(['message' => 'Akses ditolak. Anda tidak memiliki izin untuk menghapus produk.'], 403);
        }

        $branchId = Branch::currentId($request);
        $product = Product::where('branch_id', $branchId)->find($id);
        if (!$product) {
            return response()->json(['message' => 'Produk tidak ditemukan di cabang ini'], 404);
        }

        if (DB::table('transaction_items')->where('product_id', $product->id)->exists()) {
            return response()->json([
                'message' => 'Produk sudah memiliki riwayat transaksi dan tidak bisa dihapus.',
            ], 422);
        }

        DB::transaction(function () use ($product) {
            ProductIngredient::where('product_id', $product->id)->delete();
            StockLog::where('product_id', $product->id)->delete();
            SupabaseStorageService::deleteByUrl($product->image);
            $product->delete();
        });

        ActivityLog::log('product_deleted', 'Produk "' . $product->name . '" dihapus oleh ' . ($user->name ?? 'Sistem'), [
            'product_id' => $id,
            'branch_id'  => $branchId,
        ]);

        return response()->json(['message' => 'Produk berhasil dihapus']);
    }
}
