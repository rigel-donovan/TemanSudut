<?php

use App\Http\Controllers\Admin\ProductImageUploadController;
use App\Http\Controllers\BackupController;
use Illuminate\Support\Facades\Route;

Route::get('/', function () {
    return redirect('/admin');
});

Route::get('/login', function () {
    return redirect('/admin/login');
})->name('login');

Route::middleware(['auth'])->group(function () {
    Route::get('/admin/backup/download', [BackupController::class, 'download'])->name('admin.backup.download');
    Route::post('/admin/upload-product-image', [ProductImageUploadController::class, 'store'])->name('admin.product-image.upload');
});
