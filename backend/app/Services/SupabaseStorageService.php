<?php

namespace App\Services;

use Illuminate\Http\Request;
use Illuminate\Support\Facades\File;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Facades\Storage;

class SupabaseStorageService
{
    public static function isConfigured(): bool
    {
        $cfg = config('filesystems.disks.s3');
        return !empty($cfg['endpoint'])
            && !empty($cfg['bucket'])
            && !empty($cfg['key'])
            && !empty($cfg['secret']);
    }

    public static function publicUrl(string $path): string
    {
        if (str_starts_with($path, 'http://') || str_starts_with($path, 'https://')) {
            return $path;
        }

        $publicBaseUrl = rtrim((string) config('filesystems.disks.s3.url', ''), '/');
        $cleanPath = ltrim($path, '/');

        if ($publicBaseUrl !== '') {
            return "{$publicBaseUrl}/{$cleanPath}";
        }

        return url('storage/' . $cleanPath);
    }

    /**
     * Send an AWS Signature V4 signed request to Supabase Storage (S3-compatible)
     * without requiring the heavy aws/aws-sdk-php package.
     *
     * @return array{ok: bool, status: int, body: string, url: string}
     */
    public static function sendRequest(
        string $method,
        string $objectPath,
        string $body = '',
        string $contentType = 'application/octet-stream'
    ): array {
        $cfg = config('filesystems.disks.s3');
        $endpoint = rtrim((string) ($cfg['endpoint'] ?? ''), '/');
        $bucket   = (string) ($cfg['bucket'] ?? '');
        $key      = (string) ($cfg['key'] ?? '');
        $secret   = (string) ($cfg['secret'] ?? '');
        $region   = (string) ($cfg['region'] ?? 'us-east-1');

        if (!$endpoint || !$bucket || !$key || !$secret) {
            return ['ok' => false, 'status' => 0, 'body' => 'Konfigurasi S3/Supabase belum lengkap', 'url' => ''];
        }

        $objectPath = ltrim($objectPath, '/');
        $url = "{$endpoint}/{$bucket}/{$objectPath}";
        $parsed = parse_url($url);
        $host = $parsed['host'] . (isset($parsed['port']) ? ':' . $parsed['port'] : '');
        $canonicalUri = '/' . implode('/', array_map('rawurlencode', explode('/', ltrim($parsed['path'] ?? '/', '/'))));

        $amzDate = gmdate('Ymd\THis\Z');
        $dateShort = gmdate('Ymd');
        $payloadHash = hash('sha256', $body);

        $canonicalHeaders = "host:{$host}\nx-amz-content-sha256:{$payloadHash}\nx-amz-date:{$amzDate}\n";
        $signedHeaders = 'host;x-amz-content-sha256;x-amz-date';
        $canonicalRequest = "{$method}\n{$canonicalUri}\n\n{$canonicalHeaders}\n{$signedHeaders}\n{$payloadHash}";

        $credentialScope = "{$dateShort}/{$region}/s3/aws4_request";
        $stringToSign = "AWS4-HMAC-SHA256\n{$amzDate}\n{$credentialScope}\n" . hash('sha256', $canonicalRequest);

        $kDate = hash_hmac('sha256', $dateShort, 'AWS4' . $secret, true);
        $kRegion = hash_hmac('sha256', $region, $kDate, true);
        $kService = hash_hmac('sha256', 's3', $kRegion, true);
        $kSigning = hash_hmac('sha256', 'aws4_request', $kService, true);
        $signature = hash_hmac('sha256', $stringToSign, $kSigning);

        $headers = [
            'Host'                 => $host,
            'x-amz-date'           => $amzDate,
            'x-amz-content-sha256' => $payloadHash,
            'Authorization'        => "AWS4-HMAC-SHA256 Credential={$key}/{$credentialScope}, SignedHeaders={$signedHeaders}, Signature={$signature}",
        ];

        $req = Http::withHeaders($headers)->timeout(15);
        if ($method === 'PUT') {
            $resp = $req->withBody($body, $contentType)->put($url);
        } elseif ($method === 'DELETE') {
            $resp = $req->delete($url);
        } else {
            return ['ok' => false, 'status' => 0, 'body' => "Unsupported method {$method}", 'url' => $url];
        }

        if (!$resp->successful()) {
            Log::warning('Supabase S3 request failed', [
                'method' => $method,
                'url'    => $url,
                'status' => $resp->status(),
                'body'   => $resp->body(),
            ]);
        }

        return [
            'ok'     => $resp->successful(),
            'status' => $resp->status(),
            'body'   => $resp->body(),
            'url'    => $url,
        ];
    }

    public static function request(
        string $method,
        string $objectPath,
        string $body = '',
        string $contentType = 'application/octet-stream'
    ): bool {
        return self::sendRequest($method, $objectPath, $body, $contentType)['ok'];
    }

    public static function put(string $objectPath, string $binary, string $contentType = 'application/octet-stream'): bool
    {
        return self::sendRequest('PUT', $objectPath, $binary, $contentType)['ok'];
    }

    /**
     * Upload binary to Supabase Storage and return its public URL,
     * or throw RuntimeException with HTTP status & body on failure.
     */
    public static function putOrFail(string $objectPath, string $binary, string $contentType = 'application/octet-stream'): string
    {
        if (!self::isConfigured()) {
            throw new \RuntimeException('Konfigurasi Supabase Storage (AWS_ENDPOINT, AWS_BUCKET, AWS_ACCESS_KEY_ID, AWS_SECRET_ACCESS_KEY) belum lengkap.');
        }

        $res = self::sendRequest('PUT', $objectPath, $binary, $contentType);
        if (!$res['ok']) {
            throw new \RuntimeException("Upload ke Supabase Storage gagal (HTTP {$res['status']}): {$res['body']}");
        }

        return self::publicUrl($objectPath);
    }

    public static function deleteByUrl(?string $oldUrl): void
    {
        if (!$oldUrl || !self::isConfigured()) {
            return;
        }

        $publicBaseUrl = rtrim((string) config('filesystems.disks.s3.url', ''), '/');
        if ($publicBaseUrl && str_starts_with($oldUrl, $publicBaseUrl)) {
            $oldPath = ltrim(substr($oldUrl, strlen($publicBaseUrl)), '/');
            if ($oldPath !== '') {
                self::request('DELETE', $oldPath);
            }
        }
    }

    /**
     * Upload an image (multipart file or base64) to Supabase Storage (or fallback to public disk).
     */
    public static function uploadFromRequest(
        Request $request,
        string $fileField,
        string $base64Field,
        string $folder,
        string $filenamePrefix,
        ?string $oldUrl = null
    ): ?string {
        $binary = null;
        $ext = 'jpg';
        $mime = 'image/jpeg';

        if ($request->hasFile($fileField)) {
            $file = $request->file($fileField);
            $ext = strtolower($file->getClientOriginalExtension() ?: 'jpg');
            $mime = $file->getMimeType() ?: 'image/jpeg';
            $binary = file_get_contents($file->getRealPath());
        } elseif ($request->filled($base64Field)) {
            $imageData = $request->input($base64Field);
            if (preg_match('/^data:image\/(\w+);base64,/', $imageData, $type)) {
                $imageData = substr($imageData, strpos($imageData, ',') + 1);
                $ext = strtolower($type[1]);
                if (!in_array($ext, ['jpg', 'jpeg', 'png', 'webp'])) {
                    return null;
                }
                $mime = "image/{$ext}";
                $binary = base64_decode($imageData);
                if ($binary === false || strlen($binary) > 5 * 1024 * 1024 || !@getimagesizefromstring($binary)) {
                    return null;
                }
            } else {
                return null;
            }
        }

        if ($binary === null || $binary === false) {
            return null;
        }

        $folder = trim($folder, '/');
        $path = "{$folder}/{$filenamePrefix}_" . time() . '.' . $ext;

        if (self::isConfigured()) {
            self::deleteByUrl($oldUrl);
            return self::putOrFail($path, $binary, $mime);
        }

        File::ensureDirectoryExists(storage_path("app/public/{$folder}"));
        Storage::disk('public')->put($path, $binary);
        return url('storage/' . $path);
    }
}
