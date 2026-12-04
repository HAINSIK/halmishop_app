// 153-12-3-1단계: 상품별 판매 옵션 모델
class ProductOption {
  final int id;
  final int productId;
  final int regularPrice;
  final String netWeight;
  final bool isDefault;
  final bool isSaleEnabled;
  final int sortOrder;

  const ProductOption({
    required this.id,
    required this.productId,
    required this.regularPrice,
    required this.netWeight,
    required this.isDefault,
    required this.isSaleEnabled,
    required this.sortOrder,
  });

  // 서버 JSON 응답을 판매 옵션 객체로 변환
  factory ProductOption.fromJson(Map<String, dynamic> json) {
    return ProductOption(
      id: json['id'] as int,
      productId: json['productId'] as int,
      regularPrice: json['regularPrice'] as int,
      netWeight: json['netWeight'] as String,
      isDefault: json['isDefault'] as bool,
      isSaleEnabled: json['isSaleEnabled'] as bool,
      sortOrder: json['sortOrder'] as int,
    );
  }
}
