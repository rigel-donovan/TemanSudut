<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use Illuminate\Http\Request;
use App\Models\Product;
use App\Models\Branch;
use App\Models\ActivityLog;
use App\Services\SupabaseStorageService;

class ProductController extends Controller
{
    public function index(Request $request)
    {
        $branchId = Branch::currentId($request);
        $query = Product::with(['category', 'ingredients.rawMaterial'])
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

    public function show(string $id)
    {
        $product = Product::with(['category', 'ingredients.rawMaterial'])->find($id);
        
        if (!$product) {
            return response()->json(['message' => 'Product not found'], 404);
        }
        
        return response()->json($product);
    }

    public function update(Request $request, string $id)
    {
        /** @var \App\Models\User|null $user */
        $user = $request->user();
        if (!$user || !\App\Models\RolePermission::isAllowed('manage_stock', $user->role)) {
            return response()->json(['message' => 'Akses ditolak. Anda tidak memiliki izin untuk mengelola stok.'], 403);
        }

        $product = Product::find($id);
        
        if (!$product) {
            return response()->json(['message' => 'Product not found'], 404);
        }
        
        $request->validate([
            'name'         => 'sometimes|string|max:255',
            'stock'        => 'sometimes|integer',
            'price'        => 'sometimes|numeric|min:0',
            'image'        => 'nullable|image|mimes:jpeg,png,jpg,webp|max:5120',
            'image_base64' => 'nullable|string',
        ]);

        $oldStock = $product->stock;
        $oldPrice = $product->price;

        $updateData = $request->only(['name', 'stock', 'price', 'is_active']);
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

        $product->update($updateData);

        // Audit Log
        $userName = $user->name ?? 'Sistem';
        ActivityLog::log('product_updated', 'Produk "' . $product->name . '" diubah oleh ' . $userName, [
            'product_id' => $product->id,
            'old_stock' => $oldStock,
            'new_stock' => $product->stock,
            'old_price' => $oldPrice,
            'new_price' => $product->price,
        ]);
        
        return response()->json($product);
    }
}
