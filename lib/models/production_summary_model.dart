// 153-12-12-4-2단계:
// 관리자 생산 및 포장 집계 데이터 모델

// 전체 생산 집계
class ProductionSummary {
  final String scope;
  final String? date;

  final int totalOrderCount;
  final int totalProductCount;
  final int totalOptionCount;

  final ProductionQuantitySummary quantities;

  final List<ProductionProductSummary> products;
  final List<ProductionPackingOrder> packingOrders;

  const ProductionSummary({
    required this.scope,
    required this.date,
    required this.totalOrderCount,
    required this.totalProductCount,
    required this.totalOptionCount,
    required this.quantities,
    required this.products,
    required this.packingOrders,
  });

  bool get isUnshipped => scope == 'UNSHIPPED';

  bool get isDaily => scope == 'DAILY';

  factory ProductionSummary.fromJson(Map<String, dynamic> json) {
    return ProductionSummary(
      scope: json['scope'] as String,
      date: json['date'] as String?,
      totalOrderCount: json['totalOrderCount'] as int,
      totalProductCount: json['totalProductCount'] as int,
      totalOptionCount: json['totalOptionCount'] as int,
      quantities: ProductionQuantitySummary.fromJson(
        json['quantities'] as Map<String, dynamic>,
      ),
      products: _readProductionList(
        json['products'],
        ProductionProductSummary.fromJson,
      ),
      packingOrders: _readProductionList(
        json['packingOrders'],
        ProductionPackingOrder.fromJson,
      ),
    );
  }
}

// 전체 및 입금상태별 수량
class ProductionQuantitySummary {
  final int totalQuantity;

  final int paidQuantity;
  final int notifiedQuantity;
  final int waitingQuantity;
  final int unknownPaymentQuantity;

  final int normalQuantity;
  final int memoQuantity;

  const ProductionQuantitySummary({
    required this.totalQuantity,
    required this.paidQuantity,
    required this.notifiedQuantity,
    required this.waitingQuantity,
    required this.unknownPaymentQuantity,
    required this.normalQuantity,
    required this.memoQuantity,
  });

  factory ProductionQuantitySummary.fromJson(Map<String, dynamic> json) {
    return ProductionQuantitySummary(
      totalQuantity: json['totalQuantity'] as int,
      paidQuantity: json['paidQuantity'] as int,
      notifiedQuantity: json['notifiedQuantity'] as int,
      waitingQuantity: json['waitingQuantity'] as int,
      unknownPaymentQuantity: json['unknownPaymentQuantity'] as int,
      normalQuantity: json['normalQuantity'] as int,
      memoQuantity: json['memoQuantity'] as int,
    );
  }
}

// 반찬별 생산 집계
class ProductionProductSummary {
  final int? productId;
  final String productName;

  final ProductionQuantitySummary quantities;

  final List<ProductionOptionSummary> options;

  const ProductionProductSummary({
    required this.productId,
    required this.productName,
    required this.quantities,
    required this.options,
  });

  factory ProductionProductSummary.fromJson(Map<String, dynamic> json) {
    return ProductionProductSummary(
      productId: json['productId'] as int?,
      productName: json['productName'] as String,
      quantities: ProductionQuantitySummary.fromJson(
        json['quantities'] as Map<String, dynamic>,
      ),
      options: _readProductionList(
        json['options'],
        ProductionOptionSummary.fromJson,
      ),
    );
  }
}

// 판매 옵션별 생산 집계
class ProductionOptionSummary {
  final int? productOptionId;

  final int price;
  final String? netWeight;

  final bool legacyOption;

  final ProductionQuantitySummary quantities;

  final List<ProductionItemMemoSummary> itemMemos;

  const ProductionOptionSummary({
    required this.productOptionId,
    required this.price,
    required this.netWeight,
    required this.legacyOption,
    required this.quantities,
    required this.itemMemos,
  });

  factory ProductionOptionSummary.fromJson(Map<String, dynamic> json) {
    return ProductionOptionSummary(
      productOptionId: json['productOptionId'] as int?,
      price: json['price'] as int,
      netWeight: json['netWeight'] as String?,
      legacyOption: json['legacyOption'] as bool,
      quantities: ProductionQuantitySummary.fromJson(
        json['quantities'] as Map<String, dynamic>,
      ),
      itemMemos: _readProductionList(
        json['itemMemos'],
        ProductionItemMemoSummary.fromJson,
      ),
    );
  }
}

// 판매 옵션별 개별 요청사항
class ProductionItemMemoSummary {
  final int orderId;

  final int quantity;
  final String itemMemo;

  final String? paymentStatus;
  final String? orderStatus;

  const ProductionItemMemoSummary({
    required this.orderId,
    required this.quantity,
    required this.itemMemo,
    required this.paymentStatus,
    required this.orderStatus,
  });

  factory ProductionItemMemoSummary.fromJson(Map<String, dynamic> json) {
    return ProductionItemMemoSummary(
      orderId: json['orderId'] as int,
      quantity: json['quantity'] as int,
      itemMemo: json['itemMemo'] as String,
      paymentStatus: json['paymentStatus'] as String?,
      orderStatus: json['orderStatus'] as String?,
    );
  }
}

// 고객별 포장 주문
class ProductionPackingOrder {
  final int orderId;

  final String? orderDate;
  final String? memberName;
  final String? recipientName;

  final String? paymentStatus;
  final String? orderStatus;

  final String? orderMemo;

  final List<ProductionPackingItem> items;

  const ProductionPackingOrder({
    required this.orderId,
    required this.orderDate,
    required this.memberName,
    required this.recipientName,
    required this.paymentStatus,
    required this.orderStatus,
    required this.orderMemo,
    required this.items,
  });

  factory ProductionPackingOrder.fromJson(Map<String, dynamic> json) {
    return ProductionPackingOrder(
      orderId: json['orderId'] as int,
      orderDate: json['orderDate'] as String?,
      memberName: json['memberName'] as String?,
      recipientName: json['recipientName'] as String?,
      paymentStatus: json['paymentStatus'] as String?,
      orderStatus: json['orderStatus'] as String?,
      orderMemo: json['orderMemo'] as String?,
      items: _readProductionList(json['items'], ProductionPackingItem.fromJson),
    );
  }
}

// 고객별 포장 품목
class ProductionPackingItem {
  final int? productId;
  final String productName;

  final int? productOptionId;

  final int price;
  final String? netWeight;

  final int quantity;
  final String? itemMemo;

  const ProductionPackingItem({
    required this.productId,
    required this.productName,
    required this.productOptionId,
    required this.price,
    required this.netWeight,
    required this.quantity,
    required this.itemMemo,
  });

  factory ProductionPackingItem.fromJson(Map<String, dynamic> json) {
    return ProductionPackingItem(
      productId: json['productId'] as int?,
      productName: json['productName'] as String,
      productOptionId: json['productOptionId'] as int?,
      price: json['price'] as int,
      netWeight: json['netWeight'] as String?,
      quantity: json['quantity'] as int,
      itemMemo: json['itemMemo'] as String?,
    );
  }
}

// 생산 집계 목록 공통 변환
// 서버 응답 누락 및 잘못된 자료형을 임의로 보정하지 않음
List<T> _readProductionList<T>(
  dynamic value,
  T Function(Map<String, dynamic>) fromJson,
) {
  if (value is! List) {
    throw const FormatException('올바르지 않은 생산 집계 목록입니다.');
  }

  return List<T>.unmodifiable(
    value.map((item) => fromJson(item as Map<String, dynamic>)),
  );
}
