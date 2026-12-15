class RawMaterial {
  final int id;
  final String name;
  final String? brand;
  final double stock;
  final String unit;
  final String? unitLarge;
  final String? unitSmall;
  final double conversionValue;
  final double pricePerLargeUnit;
  final double pricePerSmallUnit;
  final double minStock;
  final String? image;
  final bool isActive;

  RawMaterial({
    required this.id,
    required this.name,
    this.brand,
    required this.stock,
    required this.unit,
    this.unitLarge,
    this.unitSmall,
    this.conversionValue = 1000,
    this.pricePerLargeUnit = 0,
    this.pricePerSmallUnit = 0,
    required this.minStock,
    this.image,
    this.isActive = true,
  });

  factory RawMaterial.fromJson(Map<String, dynamic> json) {
    return RawMaterial(
      id: json['id'],
      name: json['name'],
      brand: json['brand']?.toString(),
      stock: double.tryParse(json['stock'].toString()) ?? 0.0,
      unit: json['unit'] ?? 'unit',
      unitLarge: json['unit_large']?.toString(),
      unitSmall: json['unit_small']?.toString(),
      conversionValue: double.tryParse(json['conversion_value']?.toString() ?? '') ?? 1000.0,
      pricePerLargeUnit: double.tryParse(json['price_per_large_unit']?.toString() ?? '') ?? 0.0,
      pricePerSmallUnit: double.tryParse(json['price_per_small_unit']?.toString() ?? '') ?? 0.0,
      minStock: double.tryParse(json['min_stock'].toString()) ?? 0.0,
      image: json['image'],
      isActive: json['is_active'] == 1 || json['is_active'] == true,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'brand': brand,
      'stock': stock,
      'unit': unit,
      'unit_large': unitLarge,
      'unit_small': unitSmall,
      'conversion_value': conversionValue,
      'price_per_large_unit': pricePerLargeUnit,
      'price_per_small_unit': pricePerSmallUnit,
      'min_stock': minStock,
      'image': image,
      'is_active': isActive,
    };
  }
}
