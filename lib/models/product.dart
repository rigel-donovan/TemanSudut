import 'category.dart';

class Product {
  final int id;
  final int categoryId;
  final String name;
  final String? slug;
  final String description;
  final String? sku;
  final double price;
  final int stock;
  final String? image;
  final bool isActive;
  final Category? category;
  final List<Map<String, dynamic>> ingredients;

  Product({
    required this.id,
    required this.categoryId,
    required this.name,
    this.slug,
    required this.description,
    this.sku,
    required this.price,
    required this.stock,
    this.isActive = true,
    this.image,
    this.category,
    this.ingredients = const [],
  });

  factory Product.fromJson(Map<String, dynamic> json) {
    final rawIngredients = json['ingredients'];
    final List<Map<String, dynamic>> parsedIngredients = rawIngredients is List
        ? rawIngredients
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList()
        : const [];

    return Product(
      id: json['id'] is int ? json['id'] : int.tryParse(json['id']?.toString() ?? '0') ?? 0,
      categoryId: json['category_id'] is int ? json['category_id'] : int.tryParse(json['category_id']?.toString() ?? '0') ?? 0,
      name: json['name'] ?? 'Unknown',
      slug: json['slug']?.toString(),
      description: json['description'] ?? '',
      sku: json['sku']?.toString(),
      price: double.tryParse(json['price'].toString()) ?? 0.0,
      stock: int.tryParse(json['stock'].toString()) ?? 0,
      isActive: json['is_active'] == 1 || json['is_active'] == true || json['is_active'] == "1",
      image: json['image_url'] ?? json['image'],
      category: json['category'] != null ? Category.fromJson(json['category']) : null,
      ingredients: parsedIngredients,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'category_id': categoryId,
    'name': name,
    'slug': slug,
    'description': description,
    'sku': sku,
    'price': price,
    'stock': stock,
    'is_active': isActive,
    'image': image,
    'category': category?.toJson(),
    'ingredients': ingredients,
  };
}
