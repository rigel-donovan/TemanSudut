<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\RawMaterial;
use App\Models\Branch;
use App\Models\RolePermission;
use Illuminate\Http\Request;

class RawMaterialController extends Controller
{
    public function index(Request $request)
    {
        $branchId = Branch::currentId($request);
        return response()->json(RawMaterial::where('branch_id', $branchId)->where('is_active', true)->get());
    }

    public function update(Request $request, string $id)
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
        
        $request->validate([
            'name'  => 'sometimes|string|max:255',
            'unit'  => 'sometimes|string|max:255',
            'stock' => 'sometimes|numeric',
        ]);

        $material->update($request->only(['name', 'unit', 'stock', 'is_active']));

        return response()->json($material);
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
