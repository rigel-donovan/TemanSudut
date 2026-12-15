import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../models/category.dart';
import '../models/product.dart';
import '../models/raw_material.dart';
import '../providers/cart_provider.dart';
import '../services/api_service.dart';
import '../services/cache_service.dart';
import '../widgets/popup_notification.dart';
import 'user_management_tab.dart';
import 'printer_settings_screen.dart';
import '../utils/app_format.dart';
import '../providers/auth_provider.dart';

class ManagementTab extends StatefulWidget {
  const ManagementTab({super.key});

  @override
  _ManagementTabState createState() => _ManagementTabState();
}

class _ManagementTabState extends State<ManagementTab>
    with SingleTickerProviderStateMixin {
  TabController? _tabCtrl;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final auth = Provider.of<AuthProvider>(context);

    // Check permissions
    final bool canStock = auth.can('manage_stock');
    final bool canEmployees = auth.can('manage_employees');
    final bool canPrinter = auth.can('manage_printer');
    final bool canRawItems = auth.can('manage_raw_materials');

    int tabCount = 0;
    if (canStock) tabCount++;
    if (canEmployees) tabCount++;
    if (canPrinter) tabCount++;
    if (canRawItems) tabCount++;

    if (_tabCtrl == null || _tabCtrl!.length != tabCount) {
      _tabCtrl?.dispose();
      _tabCtrl = TabController(length: tabCount, vsync: this);
    }
  }

  @override
  void dispose() {
    _tabCtrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_tabCtrl == null) return SizedBox.shrink();

    return Column(
      children: [
        // Tab bar header
        Container(
          color: Colors.white,
          child: SafeArea(
            bottom: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Text(
                    'Management',
                    style: TextStyle(
                      color: Colors.black,
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                TabBar(
                  controller: _tabCtrl,
                  indicatorColor: const Color(0xFF5D4037),
                  labelColor: const Color(0xFF5D4037),
                  unselectedLabelColor: Colors.grey[400],
                  tabs: [
                    if (Provider.of<AuthProvider>(
                      context,
                      listen: false,
                    ).can('manage_stock'))
                      Tab(
                        icon: Icon(Icons.inventory_2_outlined),
                        text: 'Stok Produk',
                      ),
                    if (Provider.of<AuthProvider>(
                      context,
                      listen: false,
                    ).can('manage_employees'))
                      Tab(icon: Icon(Icons.people_outline), text: 'Karyawan'),
                    if (Provider.of<AuthProvider>(
                      context,
                      listen: false,
                    ).can('manage_printer'))
                      Tab(icon: Icon(Icons.print_outlined), text: 'Printer'),
                    if (Provider.of<AuthProvider>(
                      context,
                      listen: false,
                    ).can('manage_raw_materials'))
                      Tab(icon: Icon(Icons.bakery_dining), text: 'Bahan Baku'),
                  ],
                ),
              ],
            ),
          ),
        ),
        // Tab content
        Expanded(
          child: TabBarView(
            controller: _tabCtrl,
            children: [
              if (Provider.of<AuthProvider>(
                context,
                listen: false,
              ).can('manage_stock'))
                _StockManagementView(),
              if (Provider.of<AuthProvider>(
                context,
                listen: false,
              ).can('manage_employees'))
                UserManagementTab(),
              if (Provider.of<AuthProvider>(
                context,
                listen: false,
              ).can('manage_printer'))
                PrinterSettingsScreen(),
              if (Provider.of<AuthProvider>(
                context,
                listen: false,
              ).can('manage_raw_materials'))
                _RawMaterialsView(),
            ],
          ),
        ), 
      ],
    );
  }
}

// ---- Stock Management (Read-Only, synced from raw materials) ----

class _StockManagementView extends StatefulWidget {
  @override
  _StockManagementViewState createState() => _StockManagementViewState();
}

class _StockManagementViewState extends State<_StockManagementView>
    with AutomaticKeepAliveClientMixin {
  final ApiService _apiService = ApiService();
  List<Product> _products = [];
  List<Category> _categories = [];
  List<RawMaterial> _materials = [];
  bool _isLoading = true;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _fetchProducts();
    _preloadFormOptions();
  }

  Future<void> _preloadFormOptions() async {
    try {
      final results = await Future.wait([
        _apiService.getCategories(),
        _apiService.getRawMaterials(),
      ]);
      if (!mounted) return;
      setState(() {
        _categories = results[0] as List<Category>;
        _materials = results[1] as List<RawMaterial>;
      });
    } catch (_) {}
  }

  Future<void> _fetchProducts({bool forceRefresh = false}) async {
    if (!mounted) return;
    if (!forceRefresh) {
      final cached = await CacheService.getMgmtStock();
      if (cached != null && mounted) {
        setState(() {
          _products = cached.map((e) => Product.fromJson(e)).toList();
          _isLoading = false;
        });
        _fetchProducts(forceRefresh: true);
        return;
      }
    }
    if (_products.isEmpty && mounted) {
      setState(() => _isLoading = true);
    }
    try {
      final products = await _apiService.getProducts();
      await CacheService.saveMgmtStock(
        products.map((p) => p.toJson()).toList(),
      );
      if (!mounted) return;
      setState(() {
        _products = products;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_isLoading) {
      return Center(
        child: CircularProgressIndicator(color: const Color(0xFF5D4037)),
      );
    }

    if (_products.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.inventory_2_outlined, size: 56, color: Colors.grey[400]),
            SizedBox(height: 12),
            Text(
              'Tidak ada produk',
              style: TextStyle(
                fontSize: 16,
                color: Colors.grey[600],
                fontWeight: FontWeight.w500,
              ),
            ),
            SizedBox(height: 4),
            Text(
              'Tambah produk melalui panel admin web',
              style: TextStyle(fontSize: 12, color: Colors.grey[400]),
            ),
            SizedBox(height: 20),
            OutlinedButton.icon(
              onPressed: () => _fetchProducts(forceRefresh: true),
              icon: Icon(Icons.refresh),
              label: Text('Coba Lagi'),
            ),
            SizedBox(height: 12),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF5D4037),
                foregroundColor: Colors.white,
              ),
              onPressed: () => _showProductFormDialog(),
              icon: Icon(Icons.add),
              label: Text('Tambah Produk'),
            ),
          ],
        ),
      );
    }

    final lowStock = _products.where((p) => p.stock <= 5).length;
    final outOfStock = _products.where((p) => p.stock <= 0).length;

    return RefreshIndicator(
      onRefresh: () => _fetchProducts(forceRefresh: true),
      child: ListView(
        padding: EdgeInsets.all(12),
        children: [
          // Summary header
          Container(
            padding: EdgeInsets.all(12),
            margin: EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(
              color: const Color(0xFF5D4037).withOpacity(0.08),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                _summaryChip('Total', '${_products.length}', Colors.blueGrey),
                SizedBox(width: 8),
                if (outOfStock > 0) ...[
                  _summaryChip('Habis', '$outOfStock', Colors.red),
                  SizedBox(width: 8),
                ],
                if (lowStock > 0)
                  _summaryChip('Rendah', '$lowStock', Colors.orange),
                const Spacer(),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF5D4037),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: () => _showProductFormDialog(),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text(
                    'Tambah Produk',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ),
          // Product list
          ..._products.map((product) {
            final stockColor = product.stock <= 0
                ? Colors.red
                : product.stock <= 10
                ? Colors.orange
                : Colors.green;

            return Container(
              margin: EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.04),
                    blurRadius: 8,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => _showProductFormDialog(product: product),
                child: Padding(
                  padding: EdgeInsets.all(12),
                  child: Row(
                    children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: product.image != null
                          ? CachedNetworkImage(
                              imageUrl: _apiService.getImageUrl(product.image),
                              width: 44,
                              height: 44,
                              fit: BoxFit.cover,
                              errorWidget: (c, u, e) => Container(
                                width: 44,
                                height: 44,
                                decoration: BoxDecoration(
                                  color: Colors.grey[200],
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Icon(
                                  Icons.broken_image,
                                  size: 20,
                                  color: Colors.grey,
                                ),
                              ),
                            )
                          : Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: Colors.grey[200],
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(
                                Icons.fastfood,
                                size: 20,
                                color: Colors.grey,
                              ),
                            ),
                    ),
                    SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            product.name,
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 14,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                          SizedBox(height: 2),
                          Text(
                            AppFormat.currency(product.price),
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.grey[600],
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(width: 8),
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: stockColor.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: stockColor.withOpacity(0.3)),
                      ),
                      child: Text(
                        '${product.stock}',
                        style: TextStyle(
                          color: stockColor,
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    SizedBox(width: 4),
                    IconButton(
                      icon: Icon(Icons.edit_outlined, size: 20, color: Color(0xFF5D4037)),
                      tooltip: 'Edit Produk',
                      onPressed: () => _showProductFormDialog(product: product),
                    ),
                    IconButton(
                      icon: Icon(Icons.delete_outline, size: 20, color: Colors.red[600]),
                      tooltip: 'Hapus Produk',
                      onPressed: () => _confirmDeleteProduct(product),
                    ),
                  ],
                ),
              ),
            ),
          );
          }),
        ],
      ),
    );
  }

  Widget _summaryChip(String label, String count, Color color) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withOpacity(0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            count,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 14,
              color: color,
            ),
          ),
          SizedBox(width: 4),
          Text(label, style: TextStyle(fontSize: 11, color: color)),
        ],
      ),
    );
  }

  void _showProductFormDialog({Product? product}) {
    final isEdit = product != null;
    List<Category> categories = List<Category>.from(_categories);
    List<RawMaterial> materials = List<RawMaterial>.from(_materials);
    bool isLoadingOptions = categories.isEmpty || materials.isEmpty;
    bool optionsFetchStarted = false;

    final nameCtrl = TextEditingController(text: product?.name ?? '');
    final slugCtrl = TextEditingController(text: product?.slug ?? '');
    final descCtrl = TextEditingController(text: product?.description ?? '');
    final skuCtrl = TextEditingController(text: product?.sku ?? '');
    final priceCtrl = TextEditingController(
      text: isEdit ? product.price.toStringAsFixed(product.price == product.price.roundToDouble() ? 0 : 2) : '',
    );

    final int? targetCatId = product?.categoryId;
    Category? selectedCategory = categories.isNotEmpty
        ? categories.firstWhere(
            (c) => c.id == targetCatId,
            orElse: () => categories.first,
          )
        : null;
    bool slugEditedManually = isEdit;
    bool isSubmitting = false;
    bool removeExistingImage = false;
    final String? existingImageUrl = product?.image;
    Uint8List? imageBytes;
    String? imageBase64;
    final List<Map<String, dynamic>> ingredientRows = [];

    void populateIngredientsFromProduct() {
      if (!isEdit || ingredientRows.isNotEmpty || materials.isEmpty) return;
      for (final ing in product.ingredients) {
        final rmId = ing['raw_material_id'];
        final qty = ing['quantity_used']?.toString() ?? ing['quantity']?.toString() ?? '';
        final matched = materials.where((m) => m.id == rmId).toList();
        if (matched.isNotEmpty) {
          ingredientRows.add({
            'raw_material': matched.first,
            'qty_ctrl': TextEditingController(text: qty),
          });
        }
      }
    }

    populateIngredientsFromProduct();

    String toSlug(String input) => input
        .toLowerCase()
        .trim()
        .replaceAll(RegExp(r'[^a-z0-9\s-]'), '')
        .replaceAll(RegExp(r'\s+'), '-');

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          if (isLoadingOptions && !optionsFetchStarted) {
            optionsFetchStarted = true;
            Future.wait([
              _apiService.getCategories(),
              _apiService.getRawMaterials(),
            ]).then((results) {
              if (!ctx.mounted) return;
              setDialogState(() {
                categories = results[0] as List<Category>;
                materials = results[1] as List<RawMaterial>;
                _categories = categories;
                _materials = materials;
                if (selectedCategory == null && categories.isNotEmpty) {
                  selectedCategory = categories.firstWhere(
                    (c) => c.id == targetCatId,
                    orElse: () => categories.first,
                  );
                }
                populateIngredientsFromProduct();
                isLoadingOptions = false;
              });
            }).catchError((_) {
              if (!ctx.mounted) return;
              setDialogState(() => isLoadingOptions = false);
            });
          }

          return _buildFormBottomSheetShell(
            ctx: ctx,
            title: isEdit ? 'Edit Produk: ${product.name}' : 'Buat Produk Baru',
            body: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (isLoadingOptions) ...[
                  const LinearProgressIndicator(minHeight: 2, color: Color(0xFF5D4037)),
                  const SizedBox(height: 12),
                ],
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Nama Produk *',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (val) {
                      if (!slugEditedManually) {
                        slugCtrl.text = toSlug(val);
                      }
                    },
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: slugCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Slug (otomatis jika kosong)',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (_) => slugEditedManually = true,
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<Category>(
                    initialValue: selectedCategory,
                    decoration: const InputDecoration(
                      labelText: 'Kategori *',
                      border: OutlineInputBorder(),
                    ),
                    items: categories
                        .map((c) => DropdownMenuItem(value: c, child: Text(c.name)))
                        .toList(),
                    onChanged: (val) => setDialogState(() => selectedCategory = val),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: descCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Deskripsi',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: skuCtrl,
                          decoration: const InputDecoration(
                            labelText: 'SKU',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: priceCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(
                            labelText: 'Harga Jual *',
                            prefixText: 'Rp ',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      OutlinedButton.icon(
                        onPressed: () async {
                          final picked = await ImagePicker().pickImage(
                            source: ImageSource.gallery,
                            maxWidth: 1280,
                            imageQuality: 85,
                          );
                          if (picked != null) {
                            final bytes = await picked.readAsBytes();
                            final ext = picked.name.split('.').last.toLowerCase();
                            final safeExt = ['jpg', 'jpeg', 'png', 'webp'].contains(ext) ? ext : 'jpg';
                            setDialogState(() {
                              imageBytes = bytes;
                              imageBase64 = 'data:image/$safeExt;base64,${base64Encode(bytes)}';
                            });
                          }
                        },
                        icon: const Icon(Icons.image_outlined, size: 18),
                        label: Text(
                          (imageBytes == null && (removeExistingImage || existingImageUrl == null || existingImageUrl!.isEmpty))
                              ? 'Pilih Gambar Produk'
                              : 'Ganti Gambar',
                        ),
                      ),
                      if (imageBytes != null) ...[
                        const SizedBox(width: 12),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.memory(imageBytes!, width: 48, height: 48, fit: BoxFit.cover),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close, color: Colors.red, size: 18),
                          onPressed: () => setDialogState(() {
                            imageBytes = null;
                            imageBase64 = null;
                          }),
                        ),
                      ] else if (!removeExistingImage && existingImageUrl != null && existingImageUrl!.isNotEmpty) ...[
                        const SizedBox(width: 12),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: CachedNetworkImage(
                            imageUrl: _apiService.getImageUrl(existingImageUrl),
                            width: 48,
                            height: 48,
                            fit: BoxFit.cover,
                            errorWidget: (_, _, _) => const Icon(Icons.broken_image_outlined),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete_outline, color: Colors.red, size: 18),
                          tooltip: 'Hapus Gambar',
                          onPressed: () => setDialogState(() {
                            removeExistingImage = true;
                          }),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 22),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Resep Bahan Baku',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                      ),
                      TextButton.icon(
                        onPressed: materials.isEmpty
                            ? null
                            : () {
                                setDialogState(() {
                                  ingredientRows.add({
                                    'raw_material': materials.first,
                                    'qty_ctrl': TextEditingController(),
                                  });
                                });
                              },
                        icon: const Icon(Icons.add, size: 16),
                        label: const Text('+ Tambah Bahan Baku'),
                      ),
                    ],
                  ),
                  ...ingredientRows.asMap().entries.map((entry) {
                    final idx = entry.key;
                    final row = entry.value;
                    final RawMaterial selectedMat = row['raw_material'] as RawMaterial;
                    final TextEditingController qtyCtrl = row['qty_ctrl'] as TextEditingController;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: DropdownButtonFormField<RawMaterial>(
                              initialValue: selectedMat,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Bahan Baku',
                                border: OutlineInputBorder(),
                                contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                              ),
                              items: materials
                                  .map((m) => DropdownMenuItem(
                                        value: m,
                                        child: Text(m.name, overflow: TextOverflow.ellipsis),
                                      ))
                                  .toList(),
                              onChanged: (val) {
                                if (val != null) {
                                  setDialogState(() => row['raw_material'] = val);
                                }
                              },
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            flex: 2,
                            child: TextField(
                              controller: qtyCtrl,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: InputDecoration(
                                labelText: 'Jumlah (${selectedMat.unit})',
                                border: const OutlineInputBorder(),
                                contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                              ),
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete_outline, color: Colors.red),
                            onPressed: () => setDialogState(() => ingredientRows.removeAt(idx)),
                          ),
                        ],
                      ),
                    );
                  }),
                ],
              ),
          footer: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: isSubmitting ? null : () => Navigator.pop(ctx),
                  child: const Text('Batal'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF5D4037),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: isSubmitting
                  ? null
                  : () async {
                      final name = nameCtrl.text.trim();
                      final price = double.tryParse(priceCtrl.text.replaceAll(',', '.'));
                      if (name.isEmpty || selectedCategory == null || price == null || price < 0) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Nama, Kategori, dan Harga Jual wajib diisi dengan benar.'),
                            backgroundColor: Colors.redAccent,
                          ),
                        );
                        return;
                      }

                      final List<Map<String, dynamic>> ingredientsPayload = [];
                      for (final row in ingredientRows) {
                        final RawMaterial mat = row['raw_material'] as RawMaterial;
                        final qty = double.tryParse((row['qty_ctrl'] as TextEditingController).text.replaceAll(',', '.'));
                        if (qty != null && qty > 0) {
                          ingredientsPayload.add({
                            'raw_material_id': mat.id,
                            'quantity': qty,
                          });
                        }
                      }

                      setDialogState(() => isSubmitting = true);
                      final payload = <String, dynamic>{
                        'name': name,
                        if (slugCtrl.text.trim().isNotEmpty) 'slug': slugCtrl.text.trim(),
                        'category_id': selectedCategory!.id,
                        'description': descCtrl.text.trim(),
                        'sku': skuCtrl.text.trim(),
                        'price': price,
                        if (imageBase64 != null) 'image_base64': imageBase64,
                        if (removeExistingImage && imageBase64 == null) 'remove_image': true,
                        'ingredients': ingredientsPayload,
                      };

                      final res = isEdit
                          ? await _apiService.updateProductFull(product.id, payload)
                          : await _apiService.createProduct(payload);

                      if (!mounted) return;
                      if (res['success'] == true) {
                        Navigator.pop(ctx);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(isEdit
                                ? 'Produk "$name" berhasil diperbarui.'
                                : 'Produk "$name" berhasil dibuat.'),
                            backgroundColor: Colors.green,
                          ),
                        );
                        await Future.wait([
                          _fetchProducts(forceRefresh: true),
                          if (mounted)
                            Provider.of<CartProvider>(context, listen: false).refreshProducts(),
                        ]);
                      } else {
                        setDialogState(() => isSubmitting = false);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(res['message']?.toString() ?? 'Gagal menyimpan produk'),
                            backgroundColor: Colors.redAccent,
                          ),
                        );
                      }
                    },
                  child: isSubmitting
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : Text(isEdit ? 'Simpan Perubahan' : 'Simpan Produk', style: const TextStyle(fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ),
        );
        },
      ),
    );
  }

  Future<void> _confirmDeleteProduct(Product product) async {
    final confirmed = await _showDeleteConfirmBottomSheet(
      context: context,
      title: 'Hapus Produk',
      itemName: product.name,
      description: 'Produk yang sudah dihapus tidak dapat dikembalikan.',
    );

    if (confirmed != true || !mounted) return;

    final res = await _apiService.deleteProduct(product.id);
    if (!mounted) return;

    if (res['success'] == true) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(res['message']?.toString() ?? 'Produk "${product.name}" berhasil dihapus.'),
          backgroundColor: Colors.green,
        ),
      );
      await Future.wait([
        _fetchProducts(forceRefresh: true),
        if (mounted)
          Provider.of<CartProvider>(context, listen: false).refreshProducts(),
      ]);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(res['message']?.toString() ?? 'Gagal menghapus produk'),
          backgroundColor: Colors.redAccent,
        ),
      );
    }
  }
}

// ---- Raw Materials Management ----

class _RawMaterialsView extends StatefulWidget {
  @override
  _RawMaterialsViewState createState() => _RawMaterialsViewState();
}

class _RawMaterialsViewState extends State<_RawMaterialsView>
    with AutomaticKeepAliveClientMixin {
  final ApiService _apiService = ApiService();
  List<RawMaterial> _materials = [];
  bool _isLoading = true;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _fetchMaterials();
  }

  Future<void> _fetchMaterials() async {
    if (!mounted) return;
    if (_materials.isEmpty) {
      setState(() => _isLoading = true);
    }
    try {
      final materials = await _apiService.getRawMaterials();
      if (!mounted) return;
      setState(() {
        _materials = materials;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_isLoading) {
      return Center(
        child: CircularProgressIndicator(color: const Color(0xFF5D4037)),
      );
    }

    if (_materials.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.bakery_dining, size: 56, color: Colors.grey[400]),
            SizedBox(height: 12),
            Text(
              'Tidak ada bahan baku',
              style: TextStyle(
                fontSize: 16,
                color: Colors.grey[600],
                fontWeight: FontWeight.w500,
              ),
            ),
            SizedBox(height: 20),
            OutlinedButton.icon(
              onPressed: _fetchMaterials,
              icon: Icon(Icons.refresh),
              label: Text('Coba Lagi'),
            ),
            SizedBox(height: 12),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF5D4037),
                foregroundColor: Colors.white,
              ),
              onPressed: () => _showMaterialFormDialog(),
              icon: Icon(Icons.add),
              label: Text('Tambah Bahan Baku'),
            ),
          ],
        ),
      );
    }

    final lowStock = _materials
        .where((m) => m.isActive && m.stock <= m.minStock)
        .length;

    return RefreshIndicator(
      onRefresh: _fetchMaterials,
      child: ListView(
        padding: EdgeInsets.all(12),
        children: [
          // Summary header
          Container(
            padding: EdgeInsets.all(12),
            margin: EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(
              color: Colors.amber.withOpacity(0.08),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                _chip('Total', '${_materials.length}', Colors.blueGrey),
                SizedBox(width: 8),
                if (lowStock > 0)
                  _chip('Stok Rendah', '$lowStock', Colors.orange),
                const Spacer(),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF5D4037),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: () => _showMaterialFormDialog(),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text(
                    'Tambah Bahan Baku',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ),
          // Material list
          ..._materials.map((material) {
            final isLow =
                material.isActive && material.stock <= material.minStock;
            final stockColor = material.stock <= 0
                ? Colors.red
                : isLow
                ? Colors.orange
                : Colors.green;

            return Container(
              margin: EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.04),
                    blurRadius: 8,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => _showMaterialFormDialog(material: material),
                child: Padding(
                  padding: EdgeInsets.all(12),
                  child: Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: Colors.amber[50],
                          borderRadius: BorderRadius.circular(10),
                          image:
                              material.image != null &&
                                  material.image!.isNotEmpty
                              ? DecorationImage(
                                  image: NetworkImage(
                                    _apiService.getImageUrl(material.image),
                                  ),
                                  fit: BoxFit.cover,
                                )
                              : null,
                        ),
                        child: material.image == null || material.image!.isEmpty
                            ? Icon(
                                Icons.bakery_dining,
                                size: 22,
                                color: Colors.amber[700],
                              )
                            : null,
                      ),
                      SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              material.name,
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 14,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                            SizedBox(height: 2),
                            Text(
                              '${material.stock.toStringAsFixed(material.stock == material.stock.roundToDouble() ? 0 : 1)} ${material.unit}',
                              style: TextStyle(
                                fontSize: 12,
                                color: material.stock < 0 ? Colors.red[700] : Colors.grey[600],
                                fontWeight: material.stock < 0 ? FontWeight.bold : FontWeight.normal,
                              ),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(width: 8),
                      Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: stockColor.withOpacity(0.1),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: stockColor.withOpacity(0.3),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              isLow
                                  ? Icons.warning_amber_rounded
                                  : Icons.check_circle_outline,
                              size: 14,
                              color: stockColor,
                            ),
                            SizedBox(width: 4),
                            Text(
                              material.stock < 0
                                  ? 'Minus'
                                  : material.stock == 0
                                  ? 'Habis'
                                  : isLow
                                  ? 'Rendah'
                                  : 'OK',
                              style: TextStyle(
                                color: stockColor,
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(width: 6),
                      InkWell(
                        onTap: () => _showRestockDialog(material),
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                          decoration: BoxDecoration(
                            color: Color(0xFF5D4037).withOpacity(0.1),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.add_circle_outline, size: 15, color: Color(0xFF5D4037)),
                              SizedBox(width: 3),
                              Text(
                                'Stok',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF5D4037),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      SizedBox(width: 4),
                      PopupMenuButton<String>(
                        icon: Icon(Icons.more_vert, size: 20, color: Colors.grey[600]),
                        onSelected: (value) {
                          if (value == 'edit') {
                            _showMaterialFormDialog(material: material);
                          } else if (value == 'delete') {
                            _confirmDeleteMaterial(material);
                          }
                        },
                        itemBuilder: (ctx) => [
                          const PopupMenuItem(
                            value: 'edit',
                            child: Row(
                              children: [
                                Icon(Icons.edit_outlined, size: 18, color: Color(0xFF5D4037)),
                                SizedBox(width: 8),
                                Text('Edit Bahan Baku'),
                              ],
                            ),
                          ),
                          const PopupMenuItem(
                            value: 'delete',
                            child: Row(
                              children: [
                                Icon(Icons.delete_outline, size: 18, color: Colors.red),
                                SizedBox(width: 8),
                                Text('Hapus Bahan Baku', style: TextStyle(color: Colors.red)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _chip(String label, String count, Color color) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withOpacity(0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            count,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 14,
              color: color,
            ),
          ),
          SizedBox(width: 4),
          Text(label, style: TextStyle(fontSize: 11, color: color)),
        ],
      ),
    );
  }

  void _showEditDialog(RawMaterial material) {
    final nameCtrl = TextEditingController(text: material.name);
    final stockCtrl = TextEditingController(text: material.stock.toString());
    final unitCtrl = TextEditingController(text: material.unit);

    InputDecoration fieldDeco(String label, IconData icon) => InputDecoration(
      labelText: label,
      prefixIcon: Icon(icon, size: 20, color: Colors.grey[600]),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: Colors.grey[300]!),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: Colors.grey[300]!),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFF5D4037), width: 2),
      ),
      fillColor: Colors.grey[50],
      filled: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    );

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Handle bar
              Center(
                child: Container(
                  margin: const EdgeInsets.only(top: 12, bottom: 20),
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey[300],
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              // Title
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF5D4037).withOpacity(0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.bakery_dining,
                      size: 18,
                      color: Color(0xFF5D4037),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Edit ${material.name}',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 17,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              // Fields
              TextField(
                controller: nameCtrl,
                decoration: fieldDeco(
                  'Nama Bahan',
                  Icons.shopping_bag_outlined,
                ),
                textCapitalization: TextCapitalization.words,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: stockCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                      decoration: fieldDeco('Stok', Icons.inventory_2_outlined),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: unitCtrl,
                      decoration: fieldDeco('Satuan', Icons.straighten),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              // Buttons
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.grey[700],
                        side: BorderSide(color: Colors.grey[300]!),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 13),
                      ),
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Batal'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF5D4037),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 13),
                      ),
                      onPressed: () async {
                        Navigator.pop(ctx);
                        final success = await _apiService
                            .updateRawMaterial(material.id, {
                              'name': nameCtrl.text,
                              'stock':
                                  double.tryParse(stockCtrl.text) ??
                                  material.stock,
                              'unit': unitCtrl.text,
                            });
                        if (success) {
                          PopupNotification.show(
                            context,
                            title: 'Berhasil Diperbarui ✏️',
                            message: '${material.name} telah diupdate.',
                            type: PopupType.success,
                          );
                          _fetchMaterials();
                        } else {
                          PopupNotification.show(
                            context,
                            title: 'Gagal Memperbarui',
                            message: 'Tidak bisa mengupdate ${material.name}.',
                            type: PopupType.error,
                          );
                        }
                      },
                      child: const Text(
                        'Simpan Perubahan',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showRestockDialog(RawMaterial material) {
    final qtyCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    bool recordExpense = true;
    bool isSubmitting = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: Container(
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            ),
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    margin: const EdgeInsets.only(top: 12, bottom: 20),
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.grey[300],
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Text(
                  'Tambah Stok: ${material.name}',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 17,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Stok saat ini: ${material.stock.toStringAsFixed(material.stock == material.stock.roundToDouble() ? 0 : 1)} ${material.unit}',
                  style: TextStyle(
                    fontSize: 13,
                    color: material.stock < 0 ? Colors.red[700] : Colors.grey[700],
                    fontWeight: material.stock < 0 ? FontWeight.bold : FontWeight.normal,
                  ),
                ),
                if (material.stock < 0) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.red[50],
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.red[200]!),
                    ),
                    child: Text(
                      'Stok minus akan otomatis tertutup saat stok baru ditambahkan, dan pengeluaran Belanja Bahan dicatat sesuai harga satuan.',
                      style: TextStyle(fontSize: 12, color: Colors.red[800]),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                TextField(
                  controller: qtyCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: 'Jumlah Tambahan (${material.unit})',
                    prefixIcon: const Icon(Icons.add_box_outlined, size: 20),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: notesCtrl,
                  decoration: InputDecoration(
                    labelText: 'Catatan (opsional)',
                    prefixIcon: const Icon(Icons.note_outlined, size: 20),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'Catat pengeluaran Belanja Bahan',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                  ),
                  value: recordExpense,
                  activeColor: const Color(0xFF5D4037),
                  onChanged: (val) => setModalState(() => recordExpense = val),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: isSubmitting ? null : () => Navigator.pop(ctx),
                        child: const Text('Batal'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF5D4037),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: isSubmitting
                            ? null
                            : () async {
                                final qty = double.tryParse(qtyCtrl.text.replaceAll(',', '.'));
                                if (qty == null || qty <= 0) {
                                  PopupNotification.show(
                                    context,
                                    title: 'Jumlah tidak valid',
                                    message: 'Masukkan jumlah tambahan lebih dari 0.',
                                    type: PopupType.error,
                                  );
                                  return;
                                }
                                setModalState(() => isSubmitting = true);
                                final res = await _apiService.restockRawMaterial(
                                  material.id,
                                  qty,
                                  notes: notesCtrl.text.trim(),
                                  recordExpense: recordExpense,
                                );
                                if (!mounted) return;
                                Navigator.pop(ctx);
                                if (res != null) {
                                  final restock = res['restock'] as Map<String, dynamic>?;
                                  final after = restock?['stock_after'] ?? '';
                                  final exp = (restock?['expense_amount'] as num?)?.toDouble() ?? 0;
                                  final expMsg = recordExpense && exp >= 1
                                      ? ' • Belanja Bahan: ${AppFormat.currency(exp)}'
                                      : '';
                                  PopupNotification.show(
                                    context,
                                    title: 'Stok Ditambahkan',
                                    message: '${material.name}: $after ${material.unit}$expMsg',
                                    type: PopupType.success,
                                  );
                                  _fetchMaterials();
                                } else {
                                  PopupNotification.show(
                                    context,
                                    title: 'Gagal Restock',
                                    message: 'Tidak bisa menambahkan stok ${material.name}.',
                                    type: PopupType.error,
                                  );
                                }
                              },
                        child: isSubmitting
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Text('Tambah Stok', style: TextStyle(fontWeight: FontWeight.bold)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showMaterialFormDialog({RawMaterial? material}) async {
    final isEdit = material != null;
    final nameCtrl = TextEditingController(text: material?.name ?? '');
    final brandCtrl = TextEditingController(text: material?.brand ?? '');
    final unitLargeCtrl = TextEditingController(text: material?.unitLarge ?? '');
    final unitSmallCtrl = TextEditingController(text: material?.unitSmall ?? '');
    final conversionCtrl = TextEditingController(
      text: isEdit
          ? material.conversionValue.toStringAsFixed(
              material.conversionValue == material.conversionValue.roundToDouble() ? 0 : 2,
            )
          : '1000',
    );
    final unitStockCtrl = TextEditingController(text: material?.unit ?? '');
    final priceLargeCtrl = TextEditingController(
      text: isEdit && material.pricePerLargeUnit > 0
          ? material.pricePerLargeUnit.toStringAsFixed(
              material.pricePerLargeUnit == material.pricePerLargeUnit.roundToDouble() ? 0 : 2,
            )
          : '',
    );
    final priceSmallCtrl = TextEditingController(
      text: isEdit && material.pricePerSmallUnit > 0
          ? material.pricePerSmallUnit.toStringAsFixed(4).replaceFirst(RegExp(r'\.?0+$'), '')
          : '',
    );
    final stockCtrl = TextEditingController(
      text: isEdit
          ? material.stock.toStringAsFixed(material.stock == material.stock.roundToDouble() ? 0 : 2)
          : '0',
    );
    final minStockCtrl = TextEditingController(
      text: isEdit
          ? material.minStock.toStringAsFixed(material.minStock == material.minStock.roundToDouble() ? 0 : 2)
          : '0',
    );

    bool isActive = material?.isActive ?? true;
    bool smallPriceEditedManually = isEdit && (material.pricePerSmallUnit > 0);
    bool isSubmitting = false;
    bool removeExistingImage = false;
    String? existingImageUrl = material?.image;
    Uint8List? imageBytes;
    String? imageBase64;

    void recalcSmallPrice() {
      if (smallPriceEditedManually) return;
      final largePrice = double.tryParse(priceLargeCtrl.text.replaceAll(',', '.')) ?? 0;
      final conv = double.tryParse(conversionCtrl.text.replaceAll(',', '.')) ?? 1;
      if (conv > 0 && largePrice > 0) {
        final calc = largePrice / conv;
        priceSmallCtrl.text = calc.toStringAsFixed(4).replaceFirst(RegExp(r'\.?0+$'), '');
      }
    }

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => _buildFormBottomSheetShell(
          ctx: ctx,
          title: isEdit ? 'Edit Bahan Baku: ${material.name}' : 'Buat Bahan Baku Baru',
          body: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
                  const Text(
                    'Informasi Bahan Baku',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: nameCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Nama Bahan *',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: brandCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Merek',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Aktif', style: TextStyle(fontSize: 14)),
                    value: isActive,
                    onChanged: (val) => setDialogState(() => isActive = val),
                  ),
                  Row(
                    children: [
                      OutlinedButton.icon(
                        onPressed: () async {
                          final picked = await ImagePicker().pickImage(
                            source: ImageSource.gallery,
                            maxWidth: 1280,
                            imageQuality: 85,
                          );
                          if (picked != null) {
                            final bytes = await picked.readAsBytes();
                            final ext = picked.name.split('.').last.toLowerCase();
                            final safeExt = ['jpg', 'jpeg', 'png', 'webp'].contains(ext) ? ext : 'jpg';
                            setDialogState(() {
                              imageBytes = bytes;
                              imageBase64 = 'data:image/$safeExt;base64,${base64Encode(bytes)}';
                            });
                          }
                        },
                        icon: const Icon(Icons.image_outlined, size: 18),
                        label: Text(
                          (imageBytes == null && (removeExistingImage || existingImageUrl == null || existingImageUrl!.isEmpty))
                              ? 'Pilih Gambar Bahan'
                              : 'Ganti Gambar',
                        ),
                      ),
                      if (imageBytes != null) ...[
                        const SizedBox(width: 12),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.memory(imageBytes!, width: 48, height: 48, fit: BoxFit.cover),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close, color: Colors.red, size: 18),
                          onPressed: () => setDialogState(() {
                            imageBytes = null;
                            imageBase64 = null;
                          }),
                        ),
                      ] else if (!removeExistingImage && existingImageUrl != null && existingImageUrl!.isNotEmpty) ...[
                        const SizedBox(width: 12),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: CachedNetworkImage(
                            imageUrl: _apiService.getImageUrl(existingImageUrl),
                            width: 48,
                            height: 48,
                            fit: BoxFit.cover,
                            errorWidget: (_, _, _) => const Icon(Icons.broken_image_outlined),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete_outline, color: Colors.red, size: 18),
                          tooltip: 'Hapus Gambar',
                          onPressed: () => setDialogState(() {
                            removeExistingImage = true;
                          }),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 22),
                  const Text(
                    'Satuan & Konversi',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: unitLargeCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Satuan Besar *',
                            hintText: 'kg, liter, item',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: unitSmallCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Satuan Kecil *',
                            hintText: 'gr, ml, pcs',
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (val) {
                            if (unitStockCtrl.text.isEmpty || unitStockCtrl.text == val.substring(0, val.length > 0 ? val.length - 1 : 0)) {
                              unitStockCtrl.text = val;
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: conversionCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(
                            labelText: 'Konversi (1 besar = ? kecil) *',
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (_) => recalcSmallPrice(),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: unitStockCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Satuan Stok *',
                            hintText: 'gr, ml',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 22),
                  const Text(
                    'Harga & Stok',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: priceLargeCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(
                            labelText: 'Harga per Satuan Besar *',
                            prefixText: 'Rp ',
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (_) => recalcSmallPrice(),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: priceSmallCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(
                            labelText: 'Harga per Satuan Kecil (auto)',
                            prefixText: 'Rp ',
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (_) => smallPriceEditedManually = true,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: stockCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                          decoration: const InputDecoration(
                            labelText: 'Stok Saat Ini *',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: minStockCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(
                            labelText: 'Minimal Stok *',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
          footer: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: isSubmitting ? null : () => Navigator.pop(ctx),
                  child: const Text('Batal'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF5D4037),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: isSubmitting
                  ? null
                  : () async {
                      final name = nameCtrl.text.trim();
                      final unitLarge = unitLargeCtrl.text.trim();
                      final unitSmall = unitSmallCtrl.text.trim();
                      final unitStock = unitStockCtrl.text.trim();
                      final conv = double.tryParse(conversionCtrl.text.replaceAll(',', '.'));
                      final priceLarge = double.tryParse(priceLargeCtrl.text.replaceAll(',', '.'));
                      final priceSmall = double.tryParse(priceSmallCtrl.text.replaceAll(',', '.'));
                      final stock = double.tryParse(stockCtrl.text.replaceAll(',', '.')) ?? 0;
                      final minStock = double.tryParse(minStockCtrl.text.replaceAll(',', '.')) ?? 0;

                      if (name.isEmpty ||
                          unitLarge.isEmpty ||
                          unitSmall.isEmpty ||
                          unitStock.isEmpty ||
                          conv == null ||
                          conv <= 0 ||
                          priceLarge == null ||
                          priceLarge < 0) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Harap lengkapi semua field wajib (*).'),
                            backgroundColor: Colors.redAccent,
                          ),
                        );
                        return;
                      }

                      setDialogState(() => isSubmitting = true);
                      final payload = <String, dynamic>{
                        'name': name,
                        'brand': brandCtrl.text.trim(),
                        'is_active': isActive,
                        if (imageBase64 != null) 'image_base64': imageBase64,
                        if (removeExistingImage && imageBase64 == null) 'remove_image': true,
                        'unit_large': unitLarge,
                        'unit_small': unitSmall,
                        'conversion_value': conv,
                        'unit': unitStock,
                        'price_per_large_unit': priceLarge,
                        if (priceSmall != null) 'price_per_small_unit': priceSmall,
                        'stock': stock,
                        'min_stock': minStock,
                      };

                      final res = isEdit
                          ? await _apiService.updateRawMaterialFull(material.id, payload)
                          : await _apiService.createRawMaterial(payload);

                      if (!mounted) return;
                      if (res['success'] == true) {
                        Navigator.pop(ctx);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(isEdit
                                ? 'Bahan baku "$name" berhasil diperbarui.'
                                : 'Bahan baku "$name" berhasil dibuat.'),
                            backgroundColor: Colors.green,
                          ),
                        );
                        await Future.wait([
                          _fetchMaterials(),
                          if (mounted)
                            Provider.of<CartProvider>(context, listen: false).refreshProducts(),
                        ]);
                      } else {
                        setDialogState(() => isSubmitting = false);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(res['message']?.toString() ?? 'Gagal menyimpan bahan baku'),
                            backgroundColor: Colors.redAccent,
                          ),
                        );
                      }
                    },
                  child: isSubmitting
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : Text(isEdit ? 'Simpan Perubahan' : 'Simpan Bahan Baku', style: const TextStyle(fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmDeleteMaterial(RawMaterial material) async {
    final confirmed = await _showDeleteConfirmBottomSheet(
      context: context,
      title: 'Hapus Bahan Baku',
      itemName: material.name,
      description: 'Bahan baku yang masih dipakai di resep produk tidak dapat dihapus.',
    );

    if (confirmed != true || !mounted) return;

    final res = await _apiService.deleteRawMaterial(material.id);
    if (!mounted) return;

    if (res['success'] == true) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(res['message']?.toString() ?? 'Bahan baku "${material.name}" berhasil dihapus.'),
          backgroundColor: Colors.green,
        ),
      );
      await _fetchMaterials();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(res['message']?.toString() ?? 'Gagal menghapus bahan baku'),
          backgroundColor: Colors.redAccent,
        ),
      );
    }
  }
}

Widget _buildFormBottomSheetShell({
  required BuildContext ctx,
  required String title,
  required Widget body,
  required Widget footer,
}) {
  final maxHeight = MediaQuery.of(ctx).size.height * 0.88;
  final bottomInset = MediaQuery.of(ctx).viewInsets.bottom;

  return Padding(
    padding: EdgeInsets.only(bottom: bottomInset),
    child: Align(
      alignment: Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 640, maxHeight: maxHeight),
        child: Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Drag handle
              Container(
                margin: const EdgeInsets.only(top: 12, bottom: 12),
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey[300],
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              // Sticky Header
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, size: 20),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
              ),
              // Scrollable Body
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                  child: body,
                ),
              ),
              // Sticky Footer
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                child: footer,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

Future<bool?> _showDeleteConfirmBottomSheet({
  required BuildContext context,
  required String title,
  required String itemName,
  required String description,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
      child: Align(
        alignment: Alignment.bottomCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Container(
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            ),
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 18),
                  decoration: BoxDecoration(
                    color: Colors.grey[300],
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.red[50],
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.warning_amber_rounded, color: Colors.red[600], size: 32),
                ),
                const SizedBox(height: 14),
                Text(
                  title,
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Text(
                  'Apakah Anda yakin ingin menghapus "$itemName"?',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
                ),
                const SizedBox(height: 4),
                Text(
                  description,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                ),
                const SizedBox(height: 22),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('Batal'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.red[600],
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('Hapus', style: TextStyle(fontWeight: FontWeight.bold)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
