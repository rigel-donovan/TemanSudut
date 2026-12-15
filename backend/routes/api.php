<?php

use Illuminate\Http\Request;
use Illuminate\Support\Facades\Route;
use App\Http\Controllers\Api\CategoryController;
use App\Http\Controllers\Api\ProductController;
use App\Http\Controllers\Api\TableController;
use App\Http\Controllers\Api\TransactionController;
use App\Http\Controllers\Api\AuthController;
use App\Http\Controllers\Api\ShiftController;
use App\Http\Controllers\Api\PermissionController;
use App\Http\Controllers\Api\RawMaterialController;
use App\Http\Controllers\Api\BranchController;
use Illuminate\Support\Facades\Storage;

Route::post('/login', [AuthController::class, 'login'])->middleware('throttle:10,1');

Route::get('/permissions', [PermissionController::class, 'index']);

Route::get('/images/{path}', function ($path) {
    if (Storage::disk('local')->exists($path)) {
        $file = Storage::disk('local')->get($path);
        /** @var \Illuminate\Filesystem\FilesystemAdapter $disk */
        $disk = Storage::disk('local');
        $mime = $disk->mimeType($path);
        return response($file, 200)->header('Content-Type', $mime);
    }

    if (Storage::disk('public')->exists($path)) {
        $file = Storage::disk('public')->get($path);
        /** @var \Illuminate\Filesystem\FilesystemAdapter $diskPublic */
        $diskPublic = Storage::disk('public');
        $mime = $diskPublic->mimeType($path);
        return response($file, 200)->header('Content-Type', $mime);
    }

    abort(404);
})->where('path', '.*');

// Export — GET supported via temporary signed URL (or ?token=) for browser downloads; placed above wildcard {id} routes
Route::get('/transactions/export/excel', [TransactionController::class, 'exportExcel'])->name('api.transactions.export.excel');
Route::get('/transactions/export/pdf', [TransactionController::class, 'exportPdf'])->name('api.transactions.export.pdf');
Route::get('/transactions/{id}/receipt', [TransactionController::class, 'exportReceiptPdf'])->name('api.transactions.receipt');

Route::middleware('auth:sanctum')->group(function () {
    Route::get('/branches', [BranchController::class, 'index']);

    // Categories
    Route::get('/categories', [CategoryController::class, 'index']);

    // Products
    Route::get('/products', [ProductController::class, 'index']);

    // Tables
    Route::get('/tables', [TableController::class, 'index']);
    Route::get('/tables/available', [TableController::class, 'available']);

    Route::post('/logout', [AuthController::class, 'logout']);
    Route::get('/user', [AuthController::class, 'me']);
    Route::put('/profile', [AuthController::class, 'updateProfile']);
    Route::put('/profile/password', [AuthController::class, 'changePassword']);

    // Shifts
    Route::get('/shifts/current', [ShiftController::class, 'current']);
    Route::post('/shifts/open', [ShiftController::class, 'open']);
    Route::post('/shifts/close', [ShiftController::class, 'close']);

    // Transactions
    Route::post('/transactions', [TransactionController::class, 'store']);
    Route::post('/transactions/save', [TransactionController::class, 'saveTransaction']);
    Route::get('/transactions/saved', [TransactionController::class, 'savedList']);
    Route::delete('/transactions/saved/{id}', [TransactionController::class, 'deleteSaved']);
    Route::post('/transactions/saved/{id}/activate', [TransactionController::class, 'activateSaved']);
    Route::get('/transactions/active', [TransactionController::class, 'activeOrders']);
    Route::put('/transactions/{id}/status', [TransactionController::class, 'updateStatus']);
    Route::post('/transactions/{id}/status', [TransactionController::class, 'updateStatus']);
    Route::delete('/transactions/{id}', [TransactionController::class, 'destroy']);
    Route::get('/transactions/history', [TransactionController::class, 'history']);

    // Export — POST with token in Authorization header + signed URL generator for browser GET
    Route::post('/transactions/export/signed-url', [TransactionController::class, 'exportSignedUrl']);
    Route::post('/transactions/export/excel', [TransactionController::class, 'exportExcel']);
    Route::post('/transactions/export/pdf', [TransactionController::class, 'exportPdf']);
    Route::post('/transactions/{id}/receipt', [TransactionController::class, 'exportReceiptPdf']);

    // Products (create/update/delete = manage_stock permission, enforced in controller)
    Route::get('/products/{id}', [ProductController::class, 'show']);
    Route::post('/products', [ProductController::class, 'store']);
    Route::put('/products/{id}', [ProductController::class, 'update']);
    Route::post('/products/{id}', [ProductController::class, 'update']);
    Route::delete('/products/{id}', [ProductController::class, 'destroy']);

    // User Management (owner only, enforced in controller)
    Route::get('/users', [\App\Http\Controllers\Api\UserController::class, 'index']);
    Route::post('/users', [\App\Http\Controllers\Api\UserController::class, 'store']);
    Route::put('/users/{id}', [\App\Http\Controllers\Api\UserController::class, 'update']);
    Route::delete('/users/{id}', [\App\Http\Controllers\Api\UserController::class, 'destroy']);

    // Raw Materials
    Route::get('/raw-materials', [RawMaterialController::class, 'index']);
    Route::post('/raw-materials', [RawMaterialController::class, 'store']);
    Route::put('/raw-materials/{id}', [RawMaterialController::class, 'update']);
    Route::post('/raw-materials/{id}', [RawMaterialController::class, 'update']);
    Route::delete('/raw-materials/{id}', [RawMaterialController::class, 'destroy']);
    Route::post('/raw-materials/{id}/restock', [RawMaterialController::class, 'restock']);

    // Finance Entries
    Route::get('/finance-entries', [\App\Http\Controllers\Api\FinanceController::class, 'index']);
    Route::post('/finance-entries', [\App\Http\Controllers\Api\FinanceController::class, 'store']);
    Route::put('/finance-entries/{id}', [\App\Http\Controllers\Api\FinanceController::class, 'update']);
    Route::delete('/finance-entries/{id}', [\App\Http\Controllers\Api\FinanceController::class, 'destroy']);
    Route::get('/finance-entries/summary', [\App\Http\Controllers\Api\FinanceController::class, 'summary']);
    Route::get('/finance-entries/chart', [\App\Http\Controllers\Api\FinanceController::class, 'chart']);

    // Branches
    Route::post('/branches', [BranchController::class, 'store']);
    Route::get('/branches/{id}/summary', [BranchController::class, 'summary']);
    Route::post('/branches/{id}/clone-catalog', [BranchController::class, 'cloneCatalog']);
    Route::delete('/branches/{id}', [BranchController::class, 'destroy']);
});
