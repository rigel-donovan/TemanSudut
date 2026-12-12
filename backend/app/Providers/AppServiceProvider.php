<?php

namespace App\Providers;

use Illuminate\Support\ServiceProvider;

use Illuminate\Support\Facades\URL;

class AppServiceProvider extends ServiceProvider
{
    /**
     * Register any application services.
     */
    public function register(): void
    {
        if (env('DB_CONNECTION') === 'libsql' && class_exists(\Libsql\Laravel\LibsqlServiceProvider::class)) {
            $this->app->register(\Libsql\Laravel\LibsqlServiceProvider::class);
        }
    }

    /**
     * Bootstrap any application services.
     */
    public function boot(): void
    {
        $host = request()->getHost();
        $forwardedHost = request()->server('HTTP_X_FORWARDED_HOST', '');

        $isHttpsContext =
            // Standard reverse-proxy header (nginx, Cloudflare, etc.)
            request()->server('HTTP_X_FORWARDED_PROTO') === 'https' ||
            // Vercel production: APP_ENV is 'production' and host is on vercel.app or custom domain
            app()->environment('production') ||
            // Tunnel / local dev proxies
            str_contains($host, 'trycloudflare.com') ||
            str_contains($forwardedHost, 'trycloudflare.com') ||
            str_contains($host, 'ngrok') ||
            str_contains($forwardedHost, 'ngrok') ||
            str_contains($host, 'loca.lt') ||
            str_contains($forwardedHost, 'loca.lt');

        if ($isHttpsContext) {
            $activeHost = $forwardedHost ?: $host;
            URL::forceScheme('https');
            URL::forceRootUrl('https://' . $activeHost);
            config(['app.url' => 'https://' . $activeHost]);
        }
    }
}
