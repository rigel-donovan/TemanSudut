<!DOCTYPE html>
<html>
<head>
    <title>Struk Pembelian</title>
    <style>
        @page {
            margin: 0;
        }
        html, body {
            margin: 0;
            padding: 0;
            font-family: 'Helvetica', 'Arial', sans-serif;
            font-size: 9.5px;
            color: #000;
        }
        .receipt-container {
            width: 70mm;
            margin: 4mm 5mm;
            padding: 0;
        }
        .text-center { text-align: center; }
        .text-right { text-align: right; }
        .bold { font-weight: bold; }
        .dashed-line { border-top: 1px dashed #999; margin: 5px 0; }

        .header { margin-bottom: 5px; }
        .logo { margin-bottom: 4px; }
        .store-name { font-size: 13px; font-weight: 900; letter-spacing: 1px; color: #3E2723; }
        .store-info { font-size: 8.5px; margin-bottom: 1.5px; color: #555; word-wrap: break-word; }

        .meta-table,
        .items-table,
        .totals-table {
            width: 100%;
            border-collapse: collapse;
            table-layout: fixed;
        }

        .meta-table { font-size: 9.5px; }
        .meta-table td { padding: 1.5px 0; word-wrap: break-word; overflow-wrap: break-word; }
        .meta-table td:first-child { width: 38%; }
        .meta-table td:last-child { width: 62%; text-align: right; }

        .items-table { font-size: 9.5px; }
        .items-table td:first-child { width: 58%; word-wrap: break-word; overflow-wrap: break-word; }
        .items-table td:last-child { width: 42%; text-align: right; }
        .item-name { font-weight: bold; font-size: 10px; word-wrap: break-word; }
        .item-qty { font-size: 9px; color: #555; }
        .item-extra { font-size: 8.5px; color: #888; font-style: italic; }
        .item-price { text-align: right; font-weight: bold; font-size: 10px; vertical-align: bottom; white-space: nowrap; }
        .item-row td { padding: 3.5px 0; border-bottom: 1px dotted #ddd; }

        .totals-table { font-size: 10px; margin-top: 3px; }
        .totals-table td { padding: 2px 0; word-wrap: break-word; }
        .totals-table td:first-child { width: 58%; }
        .totals-table td:last-child { width: 42%; text-align: right; white-space: nowrap; }
        .grand-total td {
            font-size: 11.5px;
            font-weight: 900;
            padding-top: 5px;
            border-top: 1.5px solid #000;
        }

        .footer { margin-top: 10px; font-size: 9px; color: #777; }
    </style>
</head>
<body>
    <div class="receipt-container">
        <div class="header text-center">
            @if($logoBase64)
                <div class="logo">
                    <img src="{{ $logoBase64 }}" style="width: 60px; height: 60px;">
                </div>
            @endif
            <div class="store-name">s u d u t  k o p i.</div>
            <div class="store-info">Jl. Keruang, RT.15/RW.No 35, Gn. Bahagia</div>
            <div class="store-info">Kec. Balikpapan Selatan, Kota Balikpapan</div>
            <div class="store-info">Telp: 085245436632</div>
        </div>

        <div class="dashed-line"></div>

        <div>
            <table class="meta-table">
                @php
                    $custName = $transaction->customer_name ?? 'Guest';
                    $tableNum = '-';
                    if (str_contains($custName, ' - Meja ')) {
                        $parts = explode(' - Meja ', $custName);
                        $custName = $parts[0];
                        $tableNum = $parts[1];
                    }
                @endphp
                <tr>
                    <td>No. INV</td>
                    <td class="text-right bold">#{{ $transaction->id }}</td>
                </tr>
                <tr>
                    <td>Tanggal</td>
                    <td class="text-right">{{ $transaction->created_at->format('d/m/Y H:i') }}</td>
                </tr>
                <tr>
                    <td>Kasir</td>
                    <td class="text-right">{{ $transaction->user->name ?? 'Staff' }}</td>
                </tr>
                <tr>
                    <td>Pelanggan</td>
                    <td class="text-right">{{ $custName }}</td>
                </tr>
                @if($tableNum !== '-')
                <tr>
                    <td>Meja</td>
                    <td class="text-right">{{ $tableNum }}</td>
                </tr>
                @endif
            </table>
        </div>

        <div class="dashed-line"></div>

        <table class="items-table">
            @foreach($transaction->items as $index => $item)
            <tr class="item-row">
                <td>
                    <div class="item-name">{{ $item->product->name }}</div>
                    <div class="item-qty">{{ $item->quantity }} x Rp {{ number_format($item->unit_price, 0, ',', '.') }}</div>
                    @if($item->extra_charge > 0)
                    <div class="item-extra">+ Extra Rp {{ number_format($item->extra_charge, 0, ',', '.') }}/item</div>
                    @endif
                </td>
                <td class="item-price">
                    Rp {{ number_format($item->subtotal, 0, ',', '.') }}
                </td>
            </tr>
            @endforeach
        </table>

        <div class="dashed-line"></div>

        <table class="totals-table">
            <tr>
                <td>Sub Total</td>
                <td class="text-right">Rp {{ number_format($transaction->subtotal, 0, ',', '.') }}</td>
            </tr>
            @if($transaction->tax > 0)
            <tr>
                <td>Pajak (PPN)</td>
                <td class="text-right">Rp {{ number_format($transaction->tax, 0, ',', '.') }}</td>
            </tr>
            @endif
            <tr class="grand-total">
                <td>TOTAL</td>
                <td class="text-right">Rp {{ number_format($transaction->total, 0, ',', '.') }}</td>
            </tr>
            <tr>
                <td>Bayar ({{ strtoupper($transaction->payment_method) }})</td>
                <td class="text-right">Rp {{ number_format($transaction->amount_received ?? $transaction->total, 0, ',', '.') }}</td>
            </tr>
            <tr>
                <td>Kembali</td>
                <td class="text-right bold">Rp {{ number_format($transaction->change_amount ?? 0, 0, ',', '.') }}</td>
            </tr>
        </table>

        <div class="dashed-line"></div>

        <div class="footer text-center">
            <div class="bold" style="color: #3E2723; font-size: 13px;">Terima Kasih!</div>
            <div style="margin-top: 5px;">Kritik & Saran: farisatsal@gmail.com</div>
        </div>
    </div>
</body>
</html>
