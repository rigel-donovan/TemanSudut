<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\DB;

class RawMaterial extends Model
{
    protected $fillable = [
        'branch_id', 'name', 'brand', 'stock', 'unit',
        'unit_large', 'unit_small', 'conversion_value',
        'price_per_large_unit', 'price_per_small_unit',
        'min_stock', 'is_active', 'image',
    ];

    public function branch()
    {
        return $this->belongsTo(Branch::class);
    }

    protected $casts = [
        'stock' => 'decimal:2',
        'min_stock' => 'decimal:2',
        'conversion_value' => 'decimal:2',
        'price_per_large_unit' => 'decimal:2',
        'price_per_small_unit' => 'decimal:4',
        'is_active' => 'boolean',
    ];

    protected static function booted(): void
    {
        static::saving(function (RawMaterial $material) {
            if (is_null($material->price_per_small_unit) && $material->conversion_value > 0 && $material->price_per_large_unit > 0) {
                $material->price_per_small_unit = round((float) $material->price_per_large_unit / (float) $material->conversion_value, 4);
            }
        });

        static::saved(function (RawMaterial $material) {
            $stockChanged = $material->wasChanged('stock');
            $priceChanged = $material->wasChanged(['price_per_small_unit', 'price_per_large_unit', 'conversion_value']);

            if (!$stockChanged && !$priceChanged) {
                return;
            }

            $products = Product::with('ingredients.rawMaterial')
                ->whereHas('ingredients', fn($q) => $q->where('raw_material_id', $material->id))
                ->get();

            foreach ($products as $product) {
                if ($stockChanged) {
                    $product->syncStock();
                }
                if ($priceChanged) {
                    $product->calculateHpp();
                }
            }
        });
    }

    /**
     * Adjust stock for a raw material and record the log.
     */
    public static function adjustStock(
        int $rawMaterialId,
        float $quantity,
        string $type = 'adjustment',
        ?string $reason = null,
        ?string $notes = null,
        ?int $userId = null
    ): static {
        $material = static::findOrFail($rawMaterialId);
        $stockBefore = (float) $material->stock;
        $stockAfter = $stockBefore + $quantity;

        $material->updateQuietly(['stock' => $stockAfter]);

        StockLog::create([
            'branch_id'       => $material->branch_id,
            'raw_material_id' => $rawMaterialId,
            'user_id'         => $userId ?? Auth::id(),
            'type'            => $type,
            'quantity'        => $quantity,
            'stock_before'    => $stockBefore,
            'stock_after'     => $stockAfter,
            'reason'          => $reason,
            'notes'           => $notes,
        ]);

        return $material;
    }

    /**
     * Add stock (restock) to this raw material.
     * Automatically settles any negative stock first and optionally records a "Belanja Bahan" expense.
     */
    public function restock(
        float $addedQuantity,
        ?string $notes = null,
        ?int $userId = null,
        bool $recordExpense = true,
        ?float $customExpenseAmount = null
    ): array {
        return DB::transaction(function () use ($addedQuantity, $notes, $userId, $recordExpense, $customExpenseAmount) {
            $stockBefore = (float) $this->stock;
            $stockAfter = $stockBefore + $addedQuantity;

            $this->stock = $stockAfter;
            $this->save();

            $unitPrice = (float) $this->price_per_small_unit;
            if ($unitPrice <= 0 && (float) $this->conversion_value > 0 && (float) $this->price_per_large_unit > 0) {
                $unitPrice = round((float) $this->price_per_large_unit / (float) $this->conversion_value, 4);
            }

            $expenseAmount = $customExpenseAmount !== null
                ? round($customExpenseAmount, 2)
                : round($addedQuantity * $unitPrice, 2);

            $reason = $stockBefore < 0
                ? "Restock +{$addedQuantity} {$this->unit} (menutup minus {$stockBefore} {$this->unit})"
                : "Restock +{$addedQuantity} {$this->unit}";

            StockLog::create([
                'branch_id'       => $this->branch_id,
                'raw_material_id' => $this->id,
                'user_id'         => $userId ?? Auth::id(),
                'type'            => 'restock',
                'quantity'        => $addedQuantity,
                'stock_before'    => $stockBefore,
                'stock_after'     => $stockAfter,
                'reason'          => $reason,
                'notes'           => $notes,
            ]);

            $financeEntry = null;
            if ($recordExpense && $expenseAmount >= 1) {
                $desc = "Restock {$this->name} (+{$addedQuantity} {$this->unit})";
                if ($stockBefore < 0) {
                    $desc .= " [Tutup minus {$stockBefore} {$this->unit}]";
                }

                $financeEntry = FinanceEntry::create([
                    'branch_id'   => $this->branch_id,
                    'type'        => 'expense',
                    'category'    => 'Belanja Bahan',
                    'description' => $desc,
                    'amount'      => $expenseAmount,
                    'date'        => now()->toDateString(),
                    'notes'       => $notes ?? ($stockBefore < 0 ? "Menutup stok minus: {$stockBefore} → {$stockAfter} {$this->unit}" : null),
                    'user_id'     => $userId ?? Auth::id(),
                ]);
            }

            return [
                'stock_before'   => $stockBefore,
                'stock_after'    => $stockAfter,
                'added_quantity' => $addedQuantity,
                'expense_amount' => $expenseAmount,
                'finance_entry'  => $financeEntry,
            ];
        });
    }

    public function ingredients()
    {
        return $this->hasMany(ProductIngredient::class);
    }
}
