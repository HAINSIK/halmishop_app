// 153-12-7-13-9-6-5-2-6-1-1-6-1단계
// 공통 배송주소 모델

class DeliveryAddress {
  final String postalCode;
  final String baseAddress;
  final String detailAddress;

  const DeliveryAddress({
    required this.postalCode,
    required this.baseAddress,
    this.detailAddress = '',
  });

  // 전체 배송주소 자동 조합
  String get deliveryAddress {
    final base = baseAddress.trim();
    final detail = detailAddress.trim();

    return detail.isEmpty ? base : '$base $detail';
  }

  // 배송주소 기본 유효성 확인
  bool get isValid {
    return RegExp(r'^[0-9]{5}$').hasMatch(postalCode.trim()) &&
        baseAddress.trim().isNotEmpty &&
        baseAddress.trim().length <= 150 &&
        detailAddress.trim().length <= 100;
  }

  // 상세주소 변경 시 사용
  DeliveryAddress copyWith({
    String? postalCode,
    String? baseAddress,
    String? detailAddress,
  }) {
    return DeliveryAddress(
      postalCode: postalCode ?? this.postalCode,
      baseAddress: baseAddress ?? this.baseAddress,
      detailAddress: detailAddress ?? this.detailAddress,
    );
  }

  // 서버 응답 및 저장정보 변환
  factory DeliveryAddress.fromJson(Map<String, dynamic> json) {
    return DeliveryAddress(
      postalCode: (json['postalCode'] ?? '').toString().trim(),
      baseAddress: (json['baseAddress'] ?? '').toString().trim(),
      detailAddress: (json['detailAddress'] ?? '').toString().trim(),
    );
  }

  // 서버 요청 및 배송정보 저장
  Map<String, dynamic> toJson() {
    return {
      'postalCode': postalCode.trim(),
      'baseAddress': baseAddress.trim(),
      'detailAddress': detailAddress.trim(),
      'deliveryAddress': deliveryAddress,
    };
  }
}
