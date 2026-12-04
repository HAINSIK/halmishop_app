import 'package:flutter_test/flutter_test.dart';

import '../lib/models/product_option_model.dart';

// 153-12-3-2-2단계: 판매 옵션 모델 JSON 변환 테스트
void main() {
  // 실제 서버에서 확인한 판매 옵션 JSON 데이터
  Map<String, dynamic> createSampleJson() {
    return {
      'id': 6,
      'productId': 1,
      'regularPrice': 6000,
      'netWeight': '450g',
      'isDefault': true,
      'isSaleEnabled': true,
      'sortOrder': 0,
    };
  }

  group('ProductOption 모델 테스트', () {
    test('1. 실제 서버 JSON 데이터 정상 변환', () {
      final option = ProductOption.fromJson(createSampleJson());

      expect(option.id, 6);
      expect(option.productId, 1);
      expect(option.regularPrice, 6000);
      expect(option.netWeight, '450g');
      expect(option.isDefault, true);
      expect(option.isSaleEnabled, true);
      expect(option.sortOrder, 0);
    });

    test('2. 기본 판매 옵션 정상 변환', () {
      final json = createSampleJson();
      json['isDefault'] = true;

      final option = ProductOption.fromJson(json);

      expect(option.isDefault, true);
    });

    test('3. 일반 판매 옵션 정상 변환', () {
      final json = createSampleJson();
      json['id'] = 7;
      json['regularPrice'] = 10000;
      json['netWeight'] = '800g';
      json['isDefault'] = false;
      json['sortOrder'] = 1;

      final option = ProductOption.fromJson(json);

      expect(option.id, 7);
      expect(option.regularPrice, 10000);
      expect(option.netWeight, '800g');
      expect(option.isDefault, false);
      expect(option.isSaleEnabled, true);
      expect(option.sortOrder, 1);
    });

    test('4. 판매 중지 옵션 정상 변환', () {
      final json = createSampleJson();
      json['isDefault'] = false;
      json['isSaleEnabled'] = false;

      final option = ProductOption.fromJson(json);

      expect(option.isDefault, false);
      expect(option.isSaleEnabled, false);
    });

    test('5. 잘못된 가격 자료형 변환 차단', () {
      final json = createSampleJson();
      json['regularPrice'] = '잘못된 가격';

      expect(() => ProductOption.fromJson(json), throwsA(isA<TypeError>()));
    });

    test('6. 필수 필드 누락 시 변환 차단', () {
      final json = createSampleJson();
      json.remove('netWeight');

      expect(() => ProductOption.fromJson(json), throwsA(isA<TypeError>()));
    });
  });
}
