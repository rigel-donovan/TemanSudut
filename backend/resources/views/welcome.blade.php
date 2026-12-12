<!DOCTYPE html>
<html lang="{{ str_replace('_', '-', app()->getLocale()) }}">
<head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <title>{{ config('app.name', 'TemanSudut') }}</title>
    <meta http-equiv="refresh" content="0;url=/admin">
    <style>
        body { font-family: system-ui, sans-serif; display: flex; align-items: center; justify-content: center; min-height: 100vh; margin: 0; background: #f5f5f5; color: #333; }
        .box { text-align: center; }
        a { color: #e67e22; text-decoration: none; }
        a:hover { text-decoration: underline; }
    </style>
</head>
<body>
    <div class="box">
        <p>Memuat {{ config('app.name', 'TemanSudut') }}… <a href="/admin">Klik di sini</a> jika tidak diarahkan otomatis.</p>
    </div>
</body>
</html>
