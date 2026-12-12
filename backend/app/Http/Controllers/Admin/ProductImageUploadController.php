<?php

namespace App\Http\Controllers\Admin;

use App\Http\Controllers\Controller;
use App\Services\SupabaseStorageService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Str;

class ProductImageUploadController extends Controller
{
    public function store(Request $request): JsonResponse
    {
        $request->validate([
            'image'   => 'required|image|mimes:jpeg,png,jpg,webp,gif|max:5120',
            'old_url' => 'nullable|string|max:1000',
        ]);

        $file = $request->file('image');
        $ext = strtolower($file->getClientOriginalExtension() ?: 'jpg');
        $mime = $file->getMimeType() ?: 'image/jpeg';
        $binary = file_get_contents($file->getRealPath());

        if ($binary === false) {
            return response()->json(['message' => 'Gagal membaca file gambar yang diunggah.'], 422);
        }

        $objectPath = 'products/' . Str::ulid() . '.' . $ext;

        try {
            if ($request->filled('old_url')) {
                SupabaseStorageService::deleteByUrl($request->input('old_url'));
            }

            $url = SupabaseStorageService::putOrFail($objectPath, $binary, $mime);

            return response()->json([
                'url' => $url,
            ]);
        } catch (\Throwable $e) {
            return response()->json([
                'message' => $e->getMessage(),
            ], 500);
        }
    }
}
