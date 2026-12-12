<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\FinanceEntry;
use App\Models\Branch;
use Illuminate\Http\Request;
use Carbon\Carbon;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\Log;

class FinanceController extends Controller
{
    /** GET /finance-entries */
    public function index(Request $request)
    {
        $branchId = Branch::currentId($request);
        $query = FinanceEntry::where('branch_id', $branchId)->with('user:id,name')->orderBy('date', 'desc');

        if ($request->has('type')) {
            $query->where('type', $request->type);
        }

        if ($request->has('category') && !empty($request->category)) {
            $query->where('category', $request->category);
        }

        if ($request->has('filter')) {
            $filter = $request->filter;
            if ($filter === 'daily') {
                $query->where('date', now()->toDateString());
            } elseif ($filter === 'weekly') {
                $query->whereBetween('date', [now()->startOfWeek()->toDateString(), now()->endOfWeek()->toDateString()]);
            } elseif ($filter === 'monthly') {
                $query->whereMonth('date', now()->month)->whereYear('date', now()->year);
            } elseif (str_starts_with($filter, 'date:')) {
                // Filter tanggal spesifik: date:YYYY-MM-DD
                $date = substr($filter, 5);
                $query->where('date', $date);
            } elseif (str_starts_with($filter, 'date_range:')) {
                // Filter rentang tanggal: date_range:YYYY-MM-DD,YYYY-MM-DD
                $parts = explode(',', substr($filter, 11));
                if (count($parts) === 2) {
                    $query->whereBetween('date', [trim($parts[0]), trim($parts[1])]);
                }
            }
        }

        if ($request->has('date')) {
            // Query param ?date=YYYY-MM-DD langsung
            $query->where('date', $request->date);
        }

        return response()->json($query->limit(500)->get());
    }

    /** POST /finance-entries */
    public function store(Request $request)
    {
        $validated = $request->validate([
            'type' => 'required|in:income,expense',
            'category' => 'nullable|string|max:100',
            'allocation' => 'nullable|string|max:100',
            'description' => 'required|string|max:255',
            'amount' => 'required|numeric|min:1',
            'date' => 'required|date',
            'notes' => 'nullable|string|max:500',
        ]);

        $branchId = Branch::currentId($request);
        $entry = FinanceEntry::create(array_merge($validated, [
            'user_id' => Auth::id(),
            'branch_id' => $branchId,
        ]));

        return response()->json($entry->load('user:id,name'), 201);
    }

    /** PUT /finance-entries/{id} */
    public function update(Request $request, int $id)
    {
        $entry = FinanceEntry::where('branch_id', Branch::currentId($request))->findOrFail($id);

        $validated = $request->validate([
            'type' => 'sometimes|in:income,expense',
            'category' => 'nullable|string|max:100',
            'allocation' => 'nullable|string|max:100',
            'description' => 'sometimes|string|max:255',
            'amount' => 'sometimes|numeric|min:1',
            'date' => 'sometimes|date',
            'notes' => 'nullable|string|max:500',
        ]);

        $entry->update($validated);

        return response()->json($entry->load('user:id,name'));
    }
    public function destroy(Request $request, int $id)
    {
        $entry = FinanceEntry::where('branch_id', Branch::currentId($request))->findOrFail($id);
        $entry->delete();
        return response()->json(['message' => 'Catatan berhasil dihapus']);
    }

    /** GET /finance-entries/summary — total income, total expense, net */
    public function summary(Request $request)
    {
        $filter = $request->filter ?? 'monthly';
        $branchId = Branch::currentId($request);
        $query = FinanceEntry::where('branch_id', $branchId);

        if ($filter === 'daily') {
            $query->where('date', now()->toDateString());
        } elseif ($filter === 'weekly') {
            $query->whereBetween('date', [now()->startOfWeek()->toDateString(), now()->endOfWeek()->toDateString()]);
        } elseif (str_starts_with($filter, 'date:')) {
            // Filter tanggal spesifik: date:YYYY-MM-DD
            $date = substr($filter, 5);
            $query->where('date', $date);
        } elseif (str_starts_with($filter, 'date_range:')) {
            // Filter rentang tanggal: date_range:YYYY-MM-DD,YYYY-MM-DD
            $parts = explode(',', substr($filter, 11));
            if (count($parts) === 2) {
                $query->whereBetween('date', [trim($parts[0]), trim($parts[1])]);
            }
        } else {
            // monthly (default)
            $query->whereMonth('date', now()->month)->whereYear('date', now()->year);
        }

        $income = (float) (clone $query)->where('type', 'income')->sum('amount');
        $expense = (float) (clone $query)->where('type', 'expense')->sum('amount');

        // Allocation spent breakdown
        $allocationLabels = ['Operasional', 'Gaji Karyawan', 'Dana Darurat', 'Pajak & Perizinan', 'Pengembangan Bisnis', 'Keuntungan Owner'];
        $allocationSpent = [];
        foreach ($allocationLabels as $label) {
            $allocationSpent[$label] = (float) (clone $query)->where('type', 'expense')->where('allocation', $label)->sum('amount');
        }

        return response()->json([
            'income' => $income,
            'expense' => $expense,
            'net' => $income - $expense,
            'filter' => $filter,
            'allocation_spent' => $allocationSpent,
        ]);
    }

    /** GET /finance-entries/chart?period=daily|weekly|monthly — data for line chart */
    public function chart(Request $request)
    {
        $period = $request->period ?? 'daily';
        $branchId = Branch::currentId($request);
        $labels = [];
        $incomes = [];
        $expenses = [];

        if ($period === 'daily') {
            for ($i = 29; $i >= 0; $i--) {
                $date = Carbon::today()->subDays($i);
                $labels[] = $date->format('d/m');
                $incomes[] = (float) FinanceEntry::where('branch_id', $branchId)->where('type', 'income')->where('date', $date->toDateString())->sum('amount');
                $expenses[] = (float) FinanceEntry::where('branch_id', $branchId)->where('type', 'expense')->where('date', $date->toDateString())->sum('amount');
            }
        } elseif ($period === 'weekly') {
            for ($i = 11; $i >= 0; $i--) {
                $start = Carbon::now()->startOfWeek()->subWeeks($i);
                $end = (clone $start)->endOfWeek();
                $labels[] = $start->format('d/m');
                $incomes[] = (float) FinanceEntry::where('branch_id', $branchId)->where('type', 'income')->whereBetween('date', [$start->toDateString(), $end->toDateString()])->sum('amount');
                $expenses[] = (float) FinanceEntry::where('branch_id', $branchId)->where('type', 'expense')->whereBetween('date', [$start->toDateString(), $end->toDateString()])->sum('amount');
            }
        } else {
            for ($i = 11; $i >= 0; $i--) {
                $date = Carbon::now()->startOfMonth()->subMonths($i);
                $labels[] = $date->format('M y');
                $incomes[] = (float) FinanceEntry::where('branch_id', $branchId)->where('type', 'income')->whereYear('date', $date->year)->whereMonth('date', $date->month)->sum('amount');
                $expenses[] = (float) FinanceEntry::where('branch_id', $branchId)->where('type', 'expense')->whereYear('date', $date->year)->whereMonth('date', $date->month)->sum('amount');
            }
        }

        return response()->json(['labels' => $labels, 'incomes' => $incomes, 'expenses' => $expenses]);
    }
}
