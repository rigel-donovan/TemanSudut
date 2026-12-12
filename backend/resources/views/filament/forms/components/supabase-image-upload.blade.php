@php
    $statePath = $getStatePath();
    $uploadUrl = route('admin.product-image.upload');
@endphp

<x-dynamic-component :component="$getFieldWrapperView()" :field="$field">
    <div
        x-data="{
            state: $wire.$entangle('{{ $statePath }}'),
            uploading: false,
            error: null,
            previewUrl() {
                if (!this.state) return null;
                if (this.state.startsWith('http://') || this.state.startsWith('https://')) {
                    return this.state;
                }
                return '/storage/' + this.state.replace(/^\/+/, '');
            },
            async uploadFile(event) {
                const file = event.target.files[0];
                if (!file) return;

                this.uploading = true;
                this.error = null;

                const formData = new FormData();
                formData.append('image', file);
                if (this.state && this.state.startsWith('http')) {
                    formData.append('old_url', this.state);
                }

                try {
                    const csrf = document.querySelector('meta[name=\'csrf-token\']')?.getAttribute('content') || '{{ csrf_token() }}';
                    const response = await fetch('{{ $uploadUrl }}', {
                        method: 'POST',
                        headers: {
                            'X-CSRF-TOKEN': csrf,
                            'Accept': 'application/json',
                        },
                        body: formData,
                        credentials: 'same-origin',
                    });

                    const data = await response.json().catch(() => ({}));

                    if (!response.ok || !data.url) {
                        const msg = data.message || (data.errors ? Object.values(data.errors).flat().join(', ') : null) || ('Upload gagal (HTTP ' + response.status + ')');
                        this.error = msg;
                    } else {
                        this.state = data.url;
                    }
                } catch (e) {
                    this.error = e?.message || 'Terjadi kesalahan jaringan saat mengunggah gambar.';
                } finally {
                    this.uploading = false;
                    event.target.value = '';
                }
            },
            removeImage() {
                this.state = null;
                this.error = null;
            }
        }"
        class="space-y-3"
    >
        <!-- Preview gambar -->
        <template x-if="previewUrl()">
            <div class="flex items-center gap-4 p-3 rounded-lg border border-gray-200 dark:border-white/10 bg-gray-50 dark:bg-white/5">
                <img
                    :src="previewUrl()"
                    alt="Preview Produk"
                    class="w-20 h-20 object-cover rounded-lg border border-gray-200 dark:border-white/10"
                />
                <div class="flex-1 min-w-0">
                    <p class="text-xs font-medium text-gray-700 dark:text-gray-200 truncate" x-text="state"></p>
                    <button
                        type="button"
                        @click="removeImage()"
                        class="mt-2 inline-flex items-center px-2.5 py-1 text-xs font-medium text-red-600 dark:text-red-400 bg-red-50 dark:bg-red-500/10 rounded-md hover:bg-red-100 dark:hover:bg-red-500/20"
                    >
                        Hapus Gambar
                    </button>
                </div>
            </div>
        </template>

        <!-- File input -->
        <div class="flex items-center gap-3">
            <label
                class="inline-flex items-center gap-2 px-4 py-2 text-sm font-medium rounded-lg border border-gray-300 dark:border-white/15 bg-white dark:bg-white/5 text-gray-700 dark:text-gray-200 hover:bg-gray-50 dark:hover:bg-white/10 cursor-pointer"
                :class="{ 'opacity-60 pointer-events-none': uploading }"
            >
                <span x-text="uploading ? 'Mengunggah ke Supabase...' : (state ? 'Ganti Gambar' : 'Pilih Gambar')"></span>
                <input
                    type="file"
                    accept="image/jpeg,image/png,image/webp,image/gif"
                    class="hidden"
                    @change="uploadFile($event)"
                    :disabled="uploading"
                />
            </label>

            <span x-show="uploading" class="text-xs text-amber-600 dark:text-amber-400">
                Sedang mengunggah...
            </span>
        </div>

        <!-- Error message -->
        <template x-if="error">
            <div class="p-3 rounded-lg border border-red-300 dark:border-red-500/40 bg-red-50 dark:bg-red-500/10 text-xs text-red-700 dark:text-red-300 break-words">
                <strong class="font-semibold">Gagal upload ke Supabase:</strong>
                <span x-text="error"></span>
            </div>
        </template>
    </div>
</x-dynamic-component>
