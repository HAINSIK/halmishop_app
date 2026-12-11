// 153-12-7-13-11-6-2단계:
// 구매 옵션별 주문 품목 요청 모델
class OrderItemRequest {
  // 상품 ID
  final int id;

  // 고객이 선택한 구매 옵션 ID
  final int optionId;

  // 구매 옵션별 주문 수량
  final int quantity;

  // 고객이 최종 확인한 구매 옵션 1개당 판매가격
  final int expectedPrice;

  // 고객이 최종 확인한 구매 옵션 내용량
  final String expectedNetWeight;

  // 구매 옵션별 개별 요청사항
  final String itemMemo;

  const OrderItemRequest({
    required this.id,
    required this.optionId,
    required this.quantity,
    required this.expectedPrice,
    required this.expectedNetWeight,
    this.itemMemo = '',
  });

  // 상품 및 구매 옵션 복합 식별키
  String get itemKey => '$id:$optionId';

  // 구매 옵션별 주문금액
  int get subtotal => expectedPrice * quantity;

  Map<String, dynamic> toJson() => {
    'id': id,
    'optionId': optionId,
    'quantity': quantity,
    'expectedPrice': expectedPrice,
    'expectedNetWeight': expectedNetWeight,
    'itemMemo': itemMemo.trim(),
  };

  factory OrderItemRequest.fromJson(Map<String, dynamic> json) =>
      OrderItemRequest(
        id: _asInt(json['id']),
        optionId: _asInt(json['optionId']),
        quantity: _asInt(json['quantity']),
        expectedPrice: _asInt(json['expectedPrice']),
        expectedNetWeight: json['expectedNetWeight']?.toString() ?? '',
        itemMemo: json['itemMemo']?.toString() ?? '',
      );
}

// 153-12-7-13-11-6-2단계:
// 배송비 및 최종 결제금액이 포함된 주문 요청 모델
class OrderRequest {
  final String deliveryAddress;
  final String postalCode;
  final String baseAddress;
  final String detailAddress;

  final String depositorName;
  final String recipientName;
  final String recipientPhone;

  // 전체 주문 요청사항
  final String orderMemo;

  // 고객이 최종 확인한 전체 상품금액
  final int expectedProductTotalPrice;

  // 고객이 최종 확인한 배송비
  final int expectedDeliveryFee;

  // 고객이 최종 확인한 결제금액
  final int expectedTotalPrice;

  // 구매 옵션별 주문 품목
  final List<OrderItemRequest> items;

  OrderRequest({
    required this.deliveryAddress,
    required this.postalCode,
    required this.baseAddress,
    required this.detailAddress,
    required this.depositorName,
    required this.recipientName,
    required this.recipientPhone,
    this.orderMemo = '',
    required this.expectedProductTotalPrice,
    required this.expectedDeliveryFee,
    required this.expectedTotalPrice,
    required this.items,
  });

  Map<String, dynamic> toJson() {
    return {
      'deliveryAddress': deliveryAddress,
      'postalCode': postalCode.trim(),
      'baseAddress': baseAddress.trim(),
      'detailAddress': detailAddress.trim(),
      'depositorName': depositorName,
      'recipientName': recipientName,
      'recipientPhone': recipientPhone,
      'orderMemo': orderMemo,
      'expectedProductTotalPrice': expectedProductTotalPrice,
      'expectedDeliveryFee': expectedDeliveryFee,
      'expectedTotalPrice': expectedTotalPrice,
      'items': items.map((item) => item.toJson()).toList(),
    };
  }
}

// 153-12-7-13-11-6-2단계:
// 계좌이체 주문 배송비 공통 계산 정책
class OrderPricing {
  OrderPricing._();

  // 10만원 이상 무료배송
  static const int freeDeliveryThreshold = 100000;

  // 10만원 미만 기본 배송비
  static const int standardDeliveryFee = 5000;

  // 배송비 계산
  static int calculateDeliveryFee(int productTotalPrice) {
    if (productTotalPrice <= 0) {
      return 0;
    }

    return productTotalPrice >= freeDeliveryThreshold ? 0 : standardDeliveryFee;
  }

  // 최종 결제금액 계산
  static int calculateTotalPrice(int productTotalPrice) {
    return productTotalPrice + calculateDeliveryFee(productTotalPrice);
  }
}

int _asInt(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? 0;
}
