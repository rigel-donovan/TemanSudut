<?php

namespace App\Models;

use App\Services\SupabaseStorageService;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Support\Facades\Storage;

class Product extends Model
{
    protected $fillable = ['branch_id', 'category_id', 'name', 'slug', 'description', 'sku', 'price', 'hpp', 'stock', 'image', 'is_active'];

    protected $casts = [
        'price' => 'decimal:2',
        'hpp' => 'decimal:2',
    ];

    protected $appends = ['profit', 'image_url'];

    protected static function booted(): void
    {
        static::saving(function (Product $product) {
            if ($product->isDirty('image') && !empty($product->image) && !str_starts_with($product->image, 'http')) {
                if (SupabaseStorageService::isConfigured() && Storage::disk('public')->exists($product->image)) {
                    $localPath = $product->image;
                    $binary = Storage::disk('public')->get($localPath);
                    $ext = strtolower(pathinfo($localPath, PATHINFO_EXTENSION) ?: 'jpg');
                    $mime = match ($ext) {
                        'png' => 'image/png',
                        'webp' => 'image/webp',
                        'gif' => 'image/gif',
                        default => 'image/jpeg',
                    };

                    SupabaseStorageService::deleteByUrl($product->getOriginal('image'));
                    SupabaseStorageService::put($localPath, $binary, $mime);
                    Storage::disk('public')->delete($localPath);

                    $product->image = SupabaseStorageService::publicUrl($localPath);
                }
            }
        });
    }

    public function branch()
    {
        return $this->belongsTo(Branch::class);
    }

    public function category()
    {
        return $this->belongsTo(Category::class);
    }

    public function ingredients()
    {
        return $this->hasMany(ProductIngredient::class);
    }

    /**
     * Calculate HPP from ingredients and save to the database.
     */
    public function calculateHpp(): float
    {
        $this->load('ingredients.rawMaterial');
        $hpp = 0;

        foreach ($this->ingredients as $ingredient) {
            if ($ingredient->rawMaterial) {
                $hpp += $ingredient->quantity_used * (float) $ingredient->rawMaterial->price_per_small_unit;
            }
        }

        $this->updateQuietly(['hpp' => round($hpp, 2)]);
        return $hpp;
    }

    /**
     * Calculate max possible stock from ingredients and save to database.
     */
    public function syncStock(): int
    {
        $this->load('ingredients.rawMaterial');
        $maxServings = null;

        if ($this->ingredients->isEmpty()) {
            return (int) $this->stock; 
        }

        foreach ($this->ingredients as $ingredient) {
            if (!$ingredient->rawMaterial) continue;

            $available = (float) $ingredient->rawMaterial->stock;
            $needed = (float) $ingredient->quantity_used;

            if ($needed > 0) {
                $servings = floor($available / $needed);
                if ($maxServings === null || $servings < $maxServings) {
                    $maxServings = $servings;
                }
            }
        }

        $newStock = $maxServings === null ? 0 : (int) $maxServings;
        
        if ($this->stock != $newStock) {
            // updateQuietly prevents firing 'saved' again if we had observers
            $this->updateQuietly(['stock' => $newStock]);
        }

        return $newStock;
    }

    /**
     * Profit = selling price - HPP
     */
    public function getProfitAttribute(): float
    {
        return (float) $this->price - (float) $this->hpp;
    }

    public function getImageUrlAttribute(): ?string
    {
        if (empty($this->image)) {
            return null;
        }

        return SupabaseStorageService::publicUrl($this->image);
    }

    public function toArray(): array
    {
        $array = parent::toArray();
        if (!empty($array['image'])) {
            $array['image'] = $this->image_url;
        }
        return $array;
    }
}
