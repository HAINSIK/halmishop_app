import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../lib/services/api_config.dart';
import '../lib/services/product_option_service.dart';

// 153-12-4-9-7-2단계: 실제 DB 변경 테스트 실행 설정
const bool runIntegrationTest = bool.fromEnvironment(
  'RUN_INTEGRATION_TEST',
  defaultValue: false,
);

// 실제 DB 변경 별도 허용 설정
const bool allowMutationTest = bool.fromEnvironment(
  'ALLOW_MUTATION_TEST',
  defaultValue: false,
);

// 테스트 전용 서버 주소
const String expectedTestBaseUrl = 'http://127.0.0.1:8082';

// 테스트 전용 상품 정보
const int testProductId = 113;
const int testDefaultOptionId = 208;
const String testProductName = '판매옵션연동테스트';

// 실제 DB 변경 테스트 실행 조건
bool get canRunMutationTest => runIntegrationTest && allowMutationTest;

// 실제 DB 변경 요청 전 실행 조건 검증
void validateMutationEnvironment() {
  if (!canRunMutationTest) {
    throw StateError('실제 DB 변경 테스트가 허용되지 않았습니다.');
  }

  if (ApiConfig.baseUrl != expectedTestBaseUrl) {
    throw StateError(
      '테스트 서버 주소가 올바르지 않습니다. '
      'DB 변경 테스트는 8082 테스트 서버에서만 가능합니다.',
    );
  }
}

// 153-12-4-9-7-4-2단계: 테스트 계정 환경 변수 조회
String readTestEnvironment(String key) {
  final value = Platform.environment[key];

  if (value == null || value.trim().isEmpty) {
    throw StateError('테스트 환경 변수 $key가 설정되지 않았습니다.');
  }

  return value;
}

// 153-12-4-9-7-4-2단계: DB 변경 테스트용 관리자 인증
Future<void> authenticateTestAdmin() async {
  // 실제 서버 요청 전 실행 조건 재검증
  validateMutationEnvironment();

  final phoneNumber = readTestEnvironment('TEST_ADMIN_PHONE');
  final password = readTestEnvironment('TEST_ADMIN_PASSWORD');

  final uri = Uri.parse('${ApiConfig.baseUrl}/api/members/login');

  final response = await http
      .post(
        uri,
        headers: {
          'Content-Type': 'application/json; charset=UTF-8',
          'Accept': 'application/json',
        },
        body: jsonEncode({'phoneNumber': phoneNumber, 'password': password}),
      )
      .timeout(const Duration(seconds: 15));

  // 실제 로그인 성공 여부 검증
  expect(response.statusCode, 200);

  final Map<String, dynamic> data = jsonDecode(utf8.decode(response.bodyBytes));

  // 테스트 전용 관리자 계정 검증
  expect(data['memberId'], 1);
  expect(data['name'], '테스트관리자');
  expect(data['role'], 'ADMIN');

  // JWT 발급 여부 검증
  expect(data['token'], isA<String>());

  final token = data['token'] as String;

  expect(token.trim(), isNotEmpty);

  // 테스트용 SharedPreferences에 JWT 저장
  final prefs = await SharedPreferences.getInstance();

  final saved = await prefs.setString('jwt_token', token);

  expect(saved, isTrue);
  expect(prefs.getString('jwt_token'), token);

  print('DB 변경 테스트용 관리자 인증 성공');
  print('회원 ID: ${data['memberId']}');
  print('회원 이름: ${data['name']}');
  print('회원 권한: ${data['role']}');
  print('관리자 JWT 발급 및 저장 성공');
}

// 153-12-4-9-7-4-4단계: 실제 테스트 상품 정보 검증
Future<void> validateTestProduct({
  required int expectedPrice,
  required String expectedNetWeight,
}) async {
  // 실제 서버 요청 전 실행 조건 재검증
  validateMutationEnvironment();

  final uri = Uri.parse('${ApiConfig.baseUrl}/api/products');

  final response = await http
      .get(uri, headers: {'Accept': 'application/json'})
      .timeout(const Duration(seconds: 15));

  expect(response.statusCode, 200);

  final List<dynamic> products = jsonDecode(utf8.decode(response.bodyBytes));

  // 테스트 상품 ID와 상품명이 모두 일치하는 상품 검색
  final matchedProducts = products.where((product) {
    return product['id'] == testProductId && product['name'] == testProductName;
  }).toList();

  // 정확히 하나의 테스트 상품만 존재해야 함
  expect(matchedProducts.length, 1, reason: '테스트 전용 상품 정보가 일치하지 않습니다.');

  final product = matchedProducts.single;

  // 테스트 상품 기본 정보 검증
  expect(product['id'], testProductId);
  expect(product['name'], testProductName);
  expect(product['category'], '김치');
  expect(product['saleEnabled'], isTrue);

  // 대표가격 및 내용량 검증
  expect(product['price'], expectedPrice);
  expect(product['netWeight'], expectedNetWeight);

  // 라이브 및 추천 상품 등으로 설정되지 않았는지 검증
  expect(product['liveProduct'], isFalse);
  expect(product['recommended'], isFalse);
  expect(product['todayPrepared'], isFalse);

  print('테스트 전용 상품 정보 검증 성공');
  print('상품 ID: ${product['id']}');
  print('상품명: ${product['name']}');
  print('카테고리: ${product['category']}');
  print('대표가격: ${product['price']}원');
  print('대표 내용량: ${product['netWeight']}');
  print('상품 판매 가능: ${product['saleEnabled']}');
}

// 153-12-4-9-7-4-6단계: 최초 판매 옵션 상태 검증
Future<void> validateInitialTestOptions() async {
  // 실제 서버 요청 전 실행 조건 재검증
  validateMutationEnvironment();

  final service = ProductOptionService();

  // 관리자 전용 API로 전체 판매 옵션 조회
  final options = await service.fetchAllOptions(testProductId);

  // 중복 등록 및 이전 테스트 실행 여부 확인
  expect(
    options.length,
    1,
    reason:
        '최초 판매 옵션 상태가 아닙니다. '
        '중복 등록 방지를 위해 테스트를 중단합니다.',
  );

  final option = options.single;

  // 기존 기본 옵션 정보 검증
  expect(option.id, testDefaultOptionId);
  expect(option.productId, testProductId);
  expect(option.regularPrice, 5000);
  expect(option.netWeight, '400g');
  expect(option.isDefault, isTrue);
  expect(option.isSaleEnabled, isTrue);
  expect(option.sortOrder, 0);

  print('최초 판매 옵션 상태 검증 성공');
  print('판매 옵션 개수: ${options.length}');
  print('판매 옵션 ID: ${option.id}');
  print('상품 ID: ${option.productId}');
  print('정상 판매가격: ${option.regularPrice}원');
  print('내용량: ${option.netWeight}');
  print('기본 옵션: ${option.isDefault}');
  print('판매 가능: ${option.isSaleEnabled}');
  print('정렬 순서: ${option.sortOrder}');
  print('중복 등록 방지 조건 검증 성공');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // 153-12-4-9-7-4-1단계: 실제 HTTP 연결 허용
  if (canRunMutationTest && ApiConfig.baseUrl == expectedTestBaseUrl) {
    HttpOverrides.global = null;
  }

  group('판매 옵션 실제 DB 변경 테스트', () {
    setUpAll(() {
      validateMutationEnvironment();

      // 153-12-4-9-7-4-1단계: 테스트용 저장소 초기화
      SharedPreferences.setMockInitialValues({});
    });

    test('DB 변경 테스트 실행 보호 장치 검증', () {
      expect(runIntegrationTest, isTrue);
      expect(allowMutationTest, isTrue);
      expect(ApiConfig.baseUrl, expectedTestBaseUrl);

      print('실제 DB 변경 테스트 실행 허용 확인');
      print('테스트 서버 주소: ${ApiConfig.baseUrl}');
      print('테스트 상품 ID: $testProductId');
      print('테스트 상품명: $testProductName');
      print('기본 판매 옵션 ID: $testDefaultOptionId');
      print('DB 변경 테스트 실행 보호 장치 검증 성공');
    });

    // 153-12-4-9-7-4-3단계: 테스트 관리자 실제 인증 검증
    test('DB 변경 테스트용 관리자 실제 인증', () async {
      await authenticateTestAdmin();

      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('jwt_token');

      expect(token, isNotNull);
      expect(token!.trim(), isNotEmpty);

      // 판매 옵션 서비스의 인증 헤더 검증
      final service = ProductOptionService();
      final headers = await service.buildAuthHeaders();

      expect(headers['Authorization'], 'Bearer $token');
      expect(headers['Content-Type'], 'application/json; charset=UTF-8');
      expect(headers['Accept'], 'application/json');

      print('판매 옵션 서비스 JWT 연동 성공');
      print('Authorization 헤더 검증 성공');
      print('DB 변경 테스트용 관리자 인증 검증 완료');
    });

    // 153-12-4-9-7-4-5단계: 테스트 상품 실제 조회 검증
    test('DB 변경 대상 테스트 상품 실제 조회 검증', () async {
      // 실행 보호 조건 재검증
      validateMutationEnvironment();

      // 테스트 관리자 인증
      await authenticateTestAdmin();

      // 테스트 상품의 최초 상태 검증
      await validateTestProduct(expectedPrice: 5000, expectedNetWeight: '400g');

      print('DB 변경 대상 테스트 상품 일치 확인');
      print('상품 최초 대표가격 검증 성공');
      print('상품 최초 대표 내용량 검증 성공');
      print('테스트 상품 실제 조회 검증 완료');
    });

    // 153-12-4-9-7-4-7단계: 기존 판매 옵션 실제 조회 검증
    test('DB 변경 전 기존 판매 옵션 상태 검증', () async {
      // 실행 보호 조건 재검증
      validateMutationEnvironment();

      // 테스트 관리자 인증
      await authenticateTestAdmin();

      // 테스트 상품 최초 상태 검증
      await validateTestProduct(expectedPrice: 5000, expectedNetWeight: '400g');

      // 기존 기본 옵션 및 중복 등록 방지 조건 검증
      await validateInitialTestOptions();

      print('DB 변경 전 테스트 상품 검증 완료');
      print('DB 변경 전 기존 판매 옵션 검증 완료');
      print('판매 옵션 추가 전 데이터 상태 검증 성공');
    });

    // 153-12-4-9-7-6단계: 높은 가격 판매 옵션 실제 추가
    test('10000원 판매 옵션 실제 추가', () async {
      // 1. 실행 보호 조건 재검증
      validateMutationEnvironment();

      // 2. 테스트 관리자 인증
      await authenticateTestAdmin();

      // 3. 테스트 상품 최초 상태 검증
      await validateTestProduct(expectedPrice: 5000, expectedNetWeight: '400g');

      // 4. 기존 기본 옵션 및 중복 등록 방지 검증
      await validateInitialTestOptions();

      final service = ProductOptionService();

      // 5. 실제 판매 옵션 추가 요청
      final createdOption = await service.createOption(
        productId: testProductId,
        regularPrice: 10000,
        netWeight: '800g',
        isSaleEnabled: true,
        sortOrder: 1,
      );

      // 6. 신규 판매 옵션 응답 검증
      expect(createdOption.id, greaterThan(0));
      expect(createdOption.id, isNot(testDefaultOptionId));
      expect(createdOption.productId, testProductId);
      expect(createdOption.regularPrice, 10000);
      expect(createdOption.netWeight, '800g');
      expect(createdOption.isDefault, isFalse);
      expect(createdOption.isSaleEnabled, isTrue);
      expect(createdOption.sortOrder, 1);

      print('신규 판매 옵션 실제 추가 성공');
      print('신규 판매 옵션 ID: ${createdOption.id}');
      print('상품 ID: ${createdOption.productId}');
      print('정상 판매가격: ${createdOption.regularPrice}원');
      print('내용량: ${createdOption.netWeight}');
      print('기본 옵션: ${createdOption.isDefault}');
      print('판매 가능: ${createdOption.isSaleEnabled}');
      print('정렬 순서: ${createdOption.sortOrder}');

      // 7. 실제 서버에서 전체 판매 옵션 재조회
      final options = await service.fetchAllOptions(testProductId);

      expect(options.length, 2);

      final existingOption = options.singleWhere(
        (option) => option.id == testDefaultOptionId,
      );

      final newOption = options.singleWhere(
        (option) => option.id == createdOption.id,
      );

      // 8. 기존 기본 옵션 유지 검증
      expect(existingOption.regularPrice, 5000);
      expect(existingOption.netWeight, '400g');
      expect(existingOption.isDefault, isTrue);
      expect(existingOption.isSaleEnabled, isTrue);
      expect(existingOption.sortOrder, 0);

      // 9. 신규 옵션 저장 상태 검증
      expect(newOption.productId, testProductId);
      expect(newOption.regularPrice, 10000);
      expect(newOption.netWeight, '800g');
      expect(newOption.isDefault, isFalse);
      expect(newOption.isSaleEnabled, isTrue);
      expect(newOption.sortOrder, 1);

      // 기본 옵션은 반드시 하나만 존재
      expect(options.where((option) => option.isDefault).length, 1);

      print('전체 판매 옵션 개수: ${options.length}');
      print('기존 5000원 기본 옵션 유지 성공');
      print('신규 10000원 옵션 저장 검증 성공');
      print('기본 옵션 단일 유지 검증 성공');

      // 10. 상품 대표가격 및 내용량 유지 검증
      await validateTestProduct(expectedPrice: 5000, expectedNetWeight: '400g');

      print('상품 대표가격 5000원 유지 성공');
      print('상품 대표 내용량 400g 유지 성공');
      print('10000원 판매 옵션 실제 추가 테스트 완료');
    });

    // 153-12-4-9-7-9단계: 낮은 가격 판매 옵션 실제 추가
    test('3000원 판매 옵션 실제 추가', () async {
      // 1. 실행 보호 조건 재검증
      validateMutationEnvironment();

      // 2. 테스트 관리자 인증
      await authenticateTestAdmin();

      // 3. 기존 상품 대표정보 검증
      await validateTestProduct(expectedPrice: 5000, expectedNetWeight: '400g');

      final service = ProductOptionService();

      // 4. 기존 판매 옵션 상태 검증
      final beforeOptions = await service.fetchAllOptions(testProductId);

      expect(
        beforeOptions.length,
        2,
        reason:
            '판매 옵션이 정확히 2개여야 합니다. '
            '중복 등록 방지를 위해 테스트를 중단합니다.',
      );

      final beforeDefault = beforeOptions.singleWhere(
        (option) => option.id == testDefaultOptionId,
      );

      final beforeHigh = beforeOptions.singleWhere(
        (option) => option.id == 209,
      );

      // 기존 5000원 기본 옵션 검증
      expect(beforeDefault.productId, testProductId);
      expect(beforeDefault.regularPrice, 5000);
      expect(beforeDefault.netWeight, '400g');
      expect(beforeDefault.isDefault, isTrue);
      expect(beforeDefault.isSaleEnabled, isTrue);
      expect(beforeDefault.sortOrder, 0);

      // 기존 10000원 일반 옵션 검증
      expect(beforeHigh.productId, testProductId);
      expect(beforeHigh.regularPrice, 10000);
      expect(beforeHigh.netWeight, '800g');
      expect(beforeHigh.isDefault, isFalse);
      expect(beforeHigh.isSaleEnabled, isTrue);
      expect(beforeHigh.sortOrder, 1);

      print('기존 판매 옵션 2개 상태 검증 성공');
      print('중복 등록 방지 조건 검증 성공');

      // 5. 기존 기본 옵션보다 낮은 가격의 옵션 추가
      final createdOption = await service.createOption(
        productId: testProductId,
        regularPrice: 3000,
        netWeight: '240g',
        isSaleEnabled: true,
        sortOrder: 2,
      );

      // 6. 신규 옵션 응답 검증
      expect(createdOption.id, greaterThan(0));
      expect(createdOption.id, isNot(testDefaultOptionId));
      expect(createdOption.id, isNot(209));
      expect(createdOption.productId, testProductId);
      expect(createdOption.regularPrice, 3000);
      expect(createdOption.netWeight, '240g');
      expect(createdOption.isDefault, isTrue);
      expect(createdOption.isSaleEnabled, isTrue);
      expect(createdOption.sortOrder, 2);

      print('3000원 신규 판매 옵션 실제 추가 성공');
      print('신규 판매 옵션 ID: ${createdOption.id}');
      print('정상 판매가격: ${createdOption.regularPrice}원');
      print('내용량: ${createdOption.netWeight}');
      print('기본 옵션: ${createdOption.isDefault}');
      print('판매 가능: ${createdOption.isSaleEnabled}');
      print('정렬 순서: ${createdOption.sortOrder}');

      // 7. 실제 서버에서 전체 판매 옵션 재조회
      final afterOptions = await service.fetchAllOptions(testProductId);

      expect(afterOptions.length, 3);

      final oldDefault = afterOptions.singleWhere(
        (option) => option.id == testDefaultOptionId,
      );

      final highOption = afterOptions.singleWhere((option) => option.id == 209);

      final newDefault = afterOptions.singleWhere(
        (option) => option.id == createdOption.id,
      );

      // 8. 기존 5000원 기본 옵션 해제 검증
      expect(oldDefault.regularPrice, 5000);
      expect(oldDefault.netWeight, '400g');
      expect(oldDefault.isDefault, isFalse);
      expect(oldDefault.isSaleEnabled, isTrue);
      expect(oldDefault.sortOrder, 0);

      // 9. 기존 10000원 옵션 유지 검증
      expect(highOption.regularPrice, 10000);
      expect(highOption.netWeight, '800g');
      expect(highOption.isDefault, isFalse);
      expect(highOption.isSaleEnabled, isTrue);
      expect(highOption.sortOrder, 1);

      // 10. 신규 3000원 기본 옵션 자동 지정 검증
      expect(newDefault.productId, testProductId);
      expect(newDefault.regularPrice, 3000);
      expect(newDefault.netWeight, '240g');
      expect(newDefault.isDefault, isTrue);
      expect(newDefault.isSaleEnabled, isTrue);
      expect(newDefault.sortOrder, 2);

      // 기본 옵션은 반드시 하나만 존재
      expect(afterOptions.where((option) => option.isDefault).length, 1);

      print('전체 판매 옵션 개수: ${afterOptions.length}');
      print('기존 5000원 기본 옵션 자동 해제 성공');
      print('기존 10000원 일반 옵션 유지 성공');
      print('신규 3000원 기본 옵션 자동 지정 성공');
      print('기본 옵션 단일 유지 검증 성공');

      // 11. 상품 대표가격 및 내용량 자동 동기화 검증
      await validateTestProduct(expectedPrice: 3000, expectedNetWeight: '240g');

      print('상품 대표가격 3000원 자동 동기화 성공');
      print('상품 대표 내용량 240g 자동 동기화 성공');
      print('3000원 판매 옵션 실제 추가 테스트 완료');
    });

    // 153-12-4-9-7-11단계: 기본 판매 옵션 가격 인상
    test('기본 판매 옵션 가격 인상 실제 수정', () async {
      // 1. 실행 보호 조건 재검증
      validateMutationEnvironment();

      // 2. 테스트 관리자 인증
      await authenticateTestAdmin();

      // 3. 수정 전 상품 대표정보 검증
      await validateTestProduct(expectedPrice: 3000, expectedNetWeight: '240g');

      final service = ProductOptionService();

      // 4. 기존 판매 옵션 전체 조회
      final beforeOptions = await service.fetchAllOptions(testProductId);

      expect(beforeOptions.length, 3);

      final beforeOriginal = beforeOptions.singleWhere(
        (option) => option.id == testDefaultOptionId,
      );

      final beforeHigh = beforeOptions.singleWhere(
        (option) => option.id == 209,
      );

      final beforeDefault = beforeOptions.singleWhere(
        (option) => option.id == 210,
      );

      // 기존 5000원 옵션 검증
      expect(beforeOriginal.productId, testProductId);
      expect(beforeOriginal.regularPrice, 5000);
      expect(beforeOriginal.netWeight, '400g');
      expect(beforeOriginal.isDefault, isFalse);
      expect(beforeOriginal.isSaleEnabled, isTrue);
      expect(beforeOriginal.sortOrder, 0);

      // 기존 10000원 옵션 검증
      expect(beforeHigh.productId, testProductId);
      expect(beforeHigh.regularPrice, 10000);
      expect(beforeHigh.netWeight, '800g');
      expect(beforeHigh.isDefault, isFalse);
      expect(beforeHigh.isSaleEnabled, isTrue);
      expect(beforeHigh.sortOrder, 1);

      // 수정 대상 3000원 기본 옵션 검증
      expect(beforeDefault.productId, testProductId);
      expect(beforeDefault.regularPrice, 3000);
      expect(beforeDefault.netWeight, '240g');
      expect(beforeDefault.isDefault, isTrue);
      expect(beforeDefault.isSaleEnabled, isTrue);
      expect(beforeDefault.sortOrder, 2);

      print('수정 전 기존 판매 옵션 3개 검증 성공');
      print('수정 대상 기본 옵션 ID: ${beforeDefault.id}');

      // 5. 기본 옵션 가격 및 내용량 실제 수정
      final updatedOption = await service.updateOption(
        productId: testProductId,
        optionId: beforeDefault.id,
        regularPrice: 7000,
        netWeight: '560g',
        isDefault: beforeDefault.isDefault,
        isSaleEnabled: beforeDefault.isSaleEnabled,
        sortOrder: beforeDefault.sortOrder,
      );

      // 6. 수정 응답 검증
      expect(updatedOption.id, 210);
      expect(updatedOption.productId, testProductId);
      expect(updatedOption.regularPrice, 7000);
      expect(updatedOption.netWeight, '560g');
      expect(updatedOption.isDefault, isFalse);
      expect(updatedOption.isSaleEnabled, isTrue);
      expect(updatedOption.sortOrder, 2);

      print('기본 판매 옵션 실제 수정 성공');
      print('수정 옵션 ID: ${updatedOption.id}');
      print('수정 판매가격: ${updatedOption.regularPrice}원');
      print('수정 내용량: ${updatedOption.netWeight}');
      print('수정 후 기본 옵션: ${updatedOption.isDefault}');
      print('판매 가능: ${updatedOption.isSaleEnabled}');

      // 7. 실제 서버에서 전체 판매 옵션 재조회
      final afterOptions = await service.fetchAllOptions(testProductId);

      expect(afterOptions.length, 3);

      final newDefault = afterOptions.singleWhere(
        (option) => option.id == testDefaultOptionId,
      );

      final highOption = afterOptions.singleWhere((option) => option.id == 209);

      final modifiedOption = afterOptions.singleWhere(
        (option) => option.id == 210,
      );

      // 8. 기존 5000원 옵션 자동 기본 지정 검증
      expect(newDefault.productId, testProductId);
      expect(newDefault.regularPrice, 5000);
      expect(newDefault.netWeight, '400g');
      expect(newDefault.isDefault, isTrue);
      expect(newDefault.isSaleEnabled, isTrue);
      expect(newDefault.sortOrder, 0);

      // 9. 기존 10000원 옵션 유지 검증
      expect(highOption.productId, testProductId);
      expect(highOption.regularPrice, 10000);
      expect(highOption.netWeight, '800g');
      expect(highOption.isDefault, isFalse);
      expect(highOption.isSaleEnabled, isTrue);
      expect(highOption.sortOrder, 1);

      // 10. 수정된 7000원 옵션 검증
      expect(modifiedOption.productId, testProductId);
      expect(modifiedOption.regularPrice, 7000);
      expect(modifiedOption.netWeight, '560g');
      expect(modifiedOption.isDefault, isFalse);
      expect(modifiedOption.isSaleEnabled, isTrue);
      expect(modifiedOption.sortOrder, 2);

      // 기본 옵션 단일 유지 검증
      expect(afterOptions.where((option) => option.isDefault).length, 1);

      print('전체 판매 옵션 개수: ${afterOptions.length}');
      print('기존 3000원 옵션 가격 인상 성공');
      print('7000원 옵션 기본 상태 자동 해제 성공');
      print('5000원 옵션 자동 기본 지정 성공');
      print('10000원 일반 옵션 유지 성공');
      print('기본 옵션 단일 유지 검증 성공');

      // 11. 상품 대표가격 및 내용량 자동 동기화
      await validateTestProduct(expectedPrice: 5000, expectedNetWeight: '400g');

      print('상품 대표가격 5000원 자동 동기화 성공');
      print('상품 대표 내용량 400g 자동 동기화 성공');
      print('기본 판매 옵션 가격 인상 테스트 완료');
    });

    // 153-12-4-9-7-13단계: 일반 판매 옵션 가격 인하
    test('일반 판매 옵션 가격 인하 실제 수정', () async {
      // 1. 실행 보호 조건 재검증
      validateMutationEnvironment();

      // 2. 테스트 관리자 인증
      await authenticateTestAdmin();

      // 3. 수정 전 상품 대표정보 검증
      await validateTestProduct(expectedPrice: 5000, expectedNetWeight: '400g');

      final service = ProductOptionService();

      // 4. 기존 판매 옵션 전체 조회
      final beforeOptions = await service.fetchAllOptions(testProductId);

      expect(beforeOptions.length, 3);

      final beforeDefault = beforeOptions.singleWhere(
        (option) => option.id == testDefaultOptionId,
      );

      final beforeHigh = beforeOptions.singleWhere(
        (option) => option.id == 209,
      );

      final beforeModified = beforeOptions.singleWhere(
        (option) => option.id == 210,
      );

      // 기존 5000원 기본 옵션 검증
      expect(beforeDefault.productId, testProductId);
      expect(beforeDefault.regularPrice, 5000);
      expect(beforeDefault.netWeight, '400g');
      expect(beforeDefault.isDefault, isTrue);
      expect(beforeDefault.isSaleEnabled, isTrue);
      expect(beforeDefault.sortOrder, 0);

      // 수정 대상 10000원 일반 옵션 검증
      expect(beforeHigh.productId, testProductId);
      expect(beforeHigh.regularPrice, 10000);
      expect(beforeHigh.netWeight, '800g');
      expect(beforeHigh.isDefault, isFalse);
      expect(beforeHigh.isSaleEnabled, isTrue);
      expect(beforeHigh.sortOrder, 1);

      // 기존 7000원 일반 옵션 검증
      expect(beforeModified.productId, testProductId);
      expect(beforeModified.regularPrice, 7000);
      expect(beforeModified.netWeight, '560g');
      expect(beforeModified.isDefault, isFalse);
      expect(beforeModified.isSaleEnabled, isTrue);
      expect(beforeModified.sortOrder, 2);

      print('수정 전 기존 판매 옵션 3개 검증 성공');
      print('수정 대상 일반 옵션 ID: ${beforeHigh.id}');

      // 5. 일반 옵션 가격 및 내용량 실제 수정
      final updatedOption = await service.updateOption(
        productId: testProductId,
        optionId: beforeHigh.id,
        regularPrice: 4000,
        netWeight: '320g',
        isDefault: beforeHigh.isDefault,
        isSaleEnabled: beforeHigh.isSaleEnabled,
        sortOrder: beforeHigh.sortOrder,
      );

      // 6. 수정 응답 검증
      expect(updatedOption.id, 209);
      expect(updatedOption.productId, testProductId);
      expect(updatedOption.regularPrice, 4000);
      expect(updatedOption.netWeight, '320g');
      expect(updatedOption.isDefault, isTrue);
      expect(updatedOption.isSaleEnabled, isTrue);
      expect(updatedOption.sortOrder, 1);

      print('일반 판매 옵션 실제 수정 성공');
      print('수정 옵션 ID: ${updatedOption.id}');
      print('수정 판매가격: ${updatedOption.regularPrice}원');
      print('수정 내용량: ${updatedOption.netWeight}');
      print('수정 후 기본 옵션: ${updatedOption.isDefault}');
      print('판매 가능: ${updatedOption.isSaleEnabled}');

      // 7. 실제 서버에서 전체 판매 옵션 재조회
      final afterOptions = await service.fetchAllOptions(testProductId);

      expect(afterOptions.length, 3);

      final oldDefault = afterOptions.singleWhere(
        (option) => option.id == testDefaultOptionId,
      );

      final newDefault = afterOptions.singleWhere((option) => option.id == 209);

      final unchangedOption = afterOptions.singleWhere(
        (option) => option.id == 210,
      );

      // 8. 기존 5000원 기본 옵션 자동 해제 검증
      expect(oldDefault.productId, testProductId);
      expect(oldDefault.regularPrice, 5000);
      expect(oldDefault.netWeight, '400g');
      expect(oldDefault.isDefault, isFalse);
      expect(oldDefault.isSaleEnabled, isTrue);
      expect(oldDefault.sortOrder, 0);

      // 9. 수정된 4000원 옵션 자동 기본 지정 검증
      expect(newDefault.productId, testProductId);
      expect(newDefault.regularPrice, 4000);
      expect(newDefault.netWeight, '320g');
      expect(newDefault.isDefault, isTrue);
      expect(newDefault.isSaleEnabled, isTrue);
      expect(newDefault.sortOrder, 1);

      // 10. 기존 7000원 일반 옵션 유지 검증
      expect(unchangedOption.productId, testProductId);
      expect(unchangedOption.regularPrice, 7000);
      expect(unchangedOption.netWeight, '560g');
      expect(unchangedOption.isDefault, isFalse);
      expect(unchangedOption.isSaleEnabled, isTrue);
      expect(unchangedOption.sortOrder, 2);

      // 기본 옵션 단일 유지 검증
      expect(afterOptions.where((option) => option.isDefault).length, 1);

      print('전체 판매 옵션 개수: ${afterOptions.length}');
      print('기존 10000원 옵션 가격 인하 성공');
      print('기존 5000원 기본 옵션 자동 해제 성공');
      print('4000원 옵션 자동 기본 지정 성공');
      print('7000원 일반 옵션 유지 성공');
      print('기본 옵션 단일 유지 검증 성공');

      // 11. 상품 대표가격 및 내용량 자동 동기화
      await validateTestProduct(expectedPrice: 4000, expectedNetWeight: '320g');

      print('상품 대표가격 4000원 자동 동기화 성공');
      print('상품 대표 내용량 320g 자동 동기화 성공');
      print('일반 판매 옵션 가격 인하 테스트 완료');
    });

    // 153-12-4-9-7-15단계: 기본 판매 옵션 판매 중지
    test('기본 판매 옵션 실제 판매 중지', () async {
      // 1. 실행 보호 조건 재검증
      validateMutationEnvironment();

      // 2. 테스트 관리자 인증
      await authenticateTestAdmin();

      // 3. 판매 중지 전 상품 대표정보 검증
      await validateTestProduct(expectedPrice: 4000, expectedNetWeight: '320g');

      final service = ProductOptionService();

      // 4. 기존 판매 옵션 전체 조회
      final beforeOptions = await service.fetchAllOptions(testProductId);

      expect(beforeOptions.length, 3);

      final beforeOriginal = beforeOptions.singleWhere(
        (option) => option.id == testDefaultOptionId,
      );

      final beforeDefault = beforeOptions.singleWhere(
        (option) => option.id == 209,
      );

      final beforeOther = beforeOptions.singleWhere(
        (option) => option.id == 210,
      );

      // 기존 5000원 일반 옵션 검증
      expect(beforeOriginal.productId, testProductId);
      expect(beforeOriginal.regularPrice, 5000);
      expect(beforeOriginal.netWeight, '400g');
      expect(beforeOriginal.isDefault, isFalse);
      expect(beforeOriginal.isSaleEnabled, isTrue);
      expect(beforeOriginal.sortOrder, 0);

      // 판매 중지 대상 4000원 기본 옵션 검증
      expect(beforeDefault.productId, testProductId);
      expect(beforeDefault.regularPrice, 4000);
      expect(beforeDefault.netWeight, '320g');
      expect(beforeDefault.isDefault, isTrue);
      expect(beforeDefault.isSaleEnabled, isTrue);
      expect(beforeDefault.sortOrder, 1);

      // 기존 7000원 일반 옵션 검증
      expect(beforeOther.productId, testProductId);
      expect(beforeOther.regularPrice, 7000);
      expect(beforeOther.netWeight, '560g');
      expect(beforeOther.isDefault, isFalse);
      expect(beforeOther.isSaleEnabled, isTrue);
      expect(beforeOther.sortOrder, 2);

      print('판매 중지 전 기존 판매 옵션 3개 검증 성공');
      print('판매 중지 대상 기본 옵션 ID: ${beforeDefault.id}');

      // 5. 기본 판매 옵션 실제 판매 중지
      final stoppedOption = await service.updateOptionSaleStatus(
        productId: testProductId,
        optionId: beforeDefault.id,
        isSaleEnabled: false,
      );

      // 6. 판매 중지 응답 검증
      expect(stoppedOption.id, 209);
      expect(stoppedOption.productId, testProductId);
      expect(stoppedOption.regularPrice, 4000);
      expect(stoppedOption.netWeight, '320g');
      expect(stoppedOption.isDefault, isFalse);
      expect(stoppedOption.isSaleEnabled, isFalse);
      expect(stoppedOption.sortOrder, 1);

      print('기본 판매 옵션 실제 판매 중지 성공');
      print('판매 중지 옵션 ID: ${stoppedOption.id}');
      print('기존 판매가격: ${stoppedOption.regularPrice}원');
      print('기존 내용량: ${stoppedOption.netWeight}');
      print('판매 중지 후 기본 옵션: ${stoppedOption.isDefault}');
      print('판매 가능: ${stoppedOption.isSaleEnabled}');

      // 7. 관리자용 전체 판매 옵션 재조회
      final afterOptions = await service.fetchAllOptions(testProductId);

      expect(afterOptions.length, 3);

      final newDefault = afterOptions.singleWhere(
        (option) => option.id == testDefaultOptionId,
      );

      final disabledOption = afterOptions.singleWhere(
        (option) => option.id == 209,
      );

      final unchangedOption = afterOptions.singleWhere(
        (option) => option.id == 210,
      );

      // 8. 기존 5000원 옵션 자동 기본 지정 검증
      expect(newDefault.productId, testProductId);
      expect(newDefault.regularPrice, 5000);
      expect(newDefault.netWeight, '400g');
      expect(newDefault.isDefault, isTrue);
      expect(newDefault.isSaleEnabled, isTrue);
      expect(newDefault.sortOrder, 0);

      // 9. 판매 중지 옵션 데이터 유지 검증
      expect(disabledOption.productId, testProductId);
      expect(disabledOption.regularPrice, 4000);
      expect(disabledOption.netWeight, '320g');
      expect(disabledOption.isDefault, isFalse);
      expect(disabledOption.isSaleEnabled, isFalse);
      expect(disabledOption.sortOrder, 1);

      // 10. 기존 7000원 옵션 유지 검증
      expect(unchangedOption.productId, testProductId);
      expect(unchangedOption.regularPrice, 7000);
      expect(unchangedOption.netWeight, '560g');
      expect(unchangedOption.isDefault, isFalse);
      expect(unchangedOption.isSaleEnabled, isTrue);
      expect(unchangedOption.sortOrder, 2);

      // 기본 옵션은 반드시 하나만 존재
      expect(afterOptions.where((option) => option.isDefault).length, 1);

      // 판매 가능 옵션은 2개
      expect(afterOptions.where((option) => option.isSaleEnabled).length, 2);

      print('관리자 전체 판매 옵션 개수: ${afterOptions.length}');
      print('판매 중지 옵션 데이터 유지 성공');
      print('5000원 옵션 자동 기본 지정 성공');
      print('7000원 일반 옵션 유지 성공');
      print('기본 옵션 단일 유지 검증 성공');
      print('판매 가능 옵션 2개 검증 성공');

      // 11. 고객용 판매 가능 옵션 API 조회
      final availableOptions = await service.fetchAvailableOptions(
        testProductId,
      );

      expect(availableOptions.length, 2);

      expect(
        availableOptions.map((option) => option.id),
        unorderedEquals([208, 210]),
      );

      expect(availableOptions.every((option) => option.isSaleEnabled), isTrue);

      expect(availableOptions.any((option) => option.id == 209), isFalse);

      final availableDefault = availableOptions.singleWhere(
        (option) => option.isDefault,
      );

      expect(availableDefault.id, 208);
      expect(availableDefault.regularPrice, 5000);
      expect(availableDefault.netWeight, '400g');

      print('고객용 판매 가능 옵션 개수: ${availableOptions.length}');
      print('고객용 조회에서 판매 중지 옵션 제외 성공');
      print('고객용 기본 옵션 5000원 검증 성공');

      // 12. 상품 대표정보 및 전체 판매 상태 검증
      await validateTestProduct(expectedPrice: 5000, expectedNetWeight: '400g');

      print('상품 대표가격 5000원 자동 동기화 성공');
      print('상품 대표 내용량 400g 자동 동기화 성공');
      print('상품 전체 판매 가능 상태 유지 성공');
      print('기본 판매 옵션 실제 판매 중지 테스트 완료');
    });

    // 153-12-4-9-7-17단계: 판매 중지 옵션 판매 재개
    test('판매 중지 옵션 실제 판매 재개', () async {
      // 1. 실행 보호 조건 재검증
      validateMutationEnvironment();

      // 2. 테스트 관리자 인증
      await authenticateTestAdmin();

      // 3. 판매 재개 전 상품 대표정보 검증
      await validateTestProduct(expectedPrice: 5000, expectedNetWeight: '400g');

      final service = ProductOptionService();

      // 4. 기존 판매 옵션 전체 조회
      final beforeOptions = await service.fetchAllOptions(testProductId);

      expect(beforeOptions.length, 3);

      final beforeDefault = beforeOptions.singleWhere(
        (option) => option.id == testDefaultOptionId,
      );

      final beforeDisabled = beforeOptions.singleWhere(
        (option) => option.id == 209,
      );

      final beforeOther = beforeOptions.singleWhere(
        (option) => option.id == 210,
      );

      // 기존 5000원 기본 옵션 검증
      expect(beforeDefault.productId, testProductId);
      expect(beforeDefault.regularPrice, 5000);
      expect(beforeDefault.netWeight, '400g');
      expect(beforeDefault.isDefault, isTrue);
      expect(beforeDefault.isSaleEnabled, isTrue);
      expect(beforeDefault.sortOrder, 0);

      // 판매 재개 대상 4000원 옵션 검증
      expect(beforeDisabled.productId, testProductId);
      expect(beforeDisabled.regularPrice, 4000);
      expect(beforeDisabled.netWeight, '320g');
      expect(beforeDisabled.isDefault, isFalse);
      expect(beforeDisabled.isSaleEnabled, isFalse);
      expect(beforeDisabled.sortOrder, 1);

      // 기존 7000원 일반 옵션 검증
      expect(beforeOther.productId, testProductId);
      expect(beforeOther.regularPrice, 7000);
      expect(beforeOther.netWeight, '560g');
      expect(beforeOther.isDefault, isFalse);
      expect(beforeOther.isSaleEnabled, isTrue);
      expect(beforeOther.sortOrder, 2);

      print('판매 재개 전 기존 판매 옵션 3개 검증 성공');
      print('판매 재개 대상 옵션 ID: ${beforeDisabled.id}');

      // 5. 판매 재개 전 고객용 판매 가능 옵션 검증
      final beforeAvailable = await service.fetchAvailableOptions(
        testProductId,
      );

      expect(beforeAvailable.length, 2);

      expect(
        beforeAvailable.map((option) => option.id),
        unorderedEquals([208, 210]),
      );

      print('판매 재개 전 고객용 판매 가능 옵션 2개 확인');

      // 6. 판매 중지 옵션 실제 판매 재개
      final resumedOption = await service.updateOptionSaleStatus(
        productId: testProductId,
        optionId: beforeDisabled.id,
        isSaleEnabled: true,
      );

      // 7. 판매 재개 응답 검증
      expect(resumedOption.id, 209);
      expect(resumedOption.productId, testProductId);
      expect(resumedOption.regularPrice, 4000);
      expect(resumedOption.netWeight, '320g');
      expect(resumedOption.isDefault, isTrue);
      expect(resumedOption.isSaleEnabled, isTrue);
      expect(resumedOption.sortOrder, 1);

      print('판매 중지 옵션 실제 판매 재개 성공');
      print('판매 재개 옵션 ID: ${resumedOption.id}');
      print('기존 판매가격: ${resumedOption.regularPrice}원');
      print('기존 내용량: ${resumedOption.netWeight}');
      print('판매 재개 후 기본 옵션: ${resumedOption.isDefault}');
      print('판매 가능: ${resumedOption.isSaleEnabled}');

      // 8. 관리자용 전체 판매 옵션 재조회
      final afterOptions = await service.fetchAllOptions(testProductId);

      expect(afterOptions.length, 3);

      final oldDefault = afterOptions.singleWhere(
        (option) => option.id == testDefaultOptionId,
      );

      final newDefault = afterOptions.singleWhere((option) => option.id == 209);

      final unchangedOption = afterOptions.singleWhere(
        (option) => option.id == 210,
      );

      // 9. 기존 5000원 기본 옵션 자동 해제 검증
      expect(oldDefault.productId, testProductId);
      expect(oldDefault.regularPrice, 5000);
      expect(oldDefault.netWeight, '400g');
      expect(oldDefault.isDefault, isFalse);
      expect(oldDefault.isSaleEnabled, isTrue);
      expect(oldDefault.sortOrder, 0);

      // 10. 판매 재개된 4000원 옵션 자동 기본 지정
      expect(newDefault.productId, testProductId);
      expect(newDefault.regularPrice, 4000);
      expect(newDefault.netWeight, '320g');
      expect(newDefault.isDefault, isTrue);
      expect(newDefault.isSaleEnabled, isTrue);
      expect(newDefault.sortOrder, 1);

      // 11. 기존 7000원 일반 옵션 유지 검증
      expect(unchangedOption.productId, testProductId);
      expect(unchangedOption.regularPrice, 7000);
      expect(unchangedOption.netWeight, '560g');
      expect(unchangedOption.isDefault, isFalse);
      expect(unchangedOption.isSaleEnabled, isTrue);
      expect(unchangedOption.sortOrder, 2);

      // 기본 옵션 단일 유지 검증
      expect(afterOptions.where((option) => option.isDefault).length, 1);

      // 전체 판매 옵션 판매 가능 검증
      expect(afterOptions.every((option) => option.isSaleEnabled), isTrue);

      print('관리자 전체 판매 옵션 개수: ${afterOptions.length}');
      print('기존 5000원 기본 옵션 자동 해제 성공');
      print('4000원 옵션 자동 기본 복귀 성공');
      print('7000원 일반 옵션 유지 성공');
      print('기본 옵션 단일 유지 검증 성공');
      print('전체 판매 옵션 3개 판매 가능 검증 성공');

      // 12. 고객용 판매 가능 옵션 API 재조회
      final availableOptions = await service.fetchAvailableOptions(
        testProductId,
      );

      expect(availableOptions.length, 3);

      expect(
        availableOptions.map((option) => option.id),
        unorderedEquals([208, 209, 210]),
      );

      expect(availableOptions.every((option) => option.isSaleEnabled), isTrue);

      final availableDefault = availableOptions.singleWhere(
        (option) => option.isDefault,
      );

      expect(availableDefault.id, 209);
      expect(availableDefault.regularPrice, 4000);
      expect(availableDefault.netWeight, '320g');

      print('고객용 판매 가능 옵션 개수: ${availableOptions.length}');
      print('판매 재개 옵션 고객용 조회 재노출 성공');
      print('고객용 기본 옵션 4000원 검증 성공');

      // 13. 상품 대표정보 및 전체 판매 상태 검증
      await validateTestProduct(expectedPrice: 4000, expectedNetWeight: '320g');

      print('상품 대표가격 4000원 자동 동기화 성공');
      print('상품 대표 내용량 320g 자동 동기화 성공');
      print('상품 전체 판매 가능 상태 유지 성공');
      print('판매 중지 옵션 실제 판매 재개 테스트 완료');
    });

    // 153-12-4-9-7-19단계: 마지막 판매 가능 옵션 보호
    test('마지막 판매 가능 옵션 실제 보호', () async {
      // 1. 실행 보호 조건 재검증
      validateMutationEnvironment();

      // 2. 테스트 관리자 인증
      await authenticateTestAdmin();

      // 3. 기존 상품 대표정보 검증
      await validateTestProduct(expectedPrice: 4000, expectedNetWeight: '320g');

      final service = ProductOptionService();

      // 4. 기존 판매 옵션 전체 조회
      final beforeOptions = await service.fetchAllOptions(testProductId);

      expect(beforeOptions.length, 3);

      final beforeOriginal = beforeOptions.singleWhere(
        (option) => option.id == testDefaultOptionId,
      );

      final beforeDefault = beforeOptions.singleWhere(
        (option) => option.id == 209,
      );

      final beforeOther = beforeOptions.singleWhere(
        (option) => option.id == 210,
      );

      // 기존 5000원 일반 옵션 검증
      expect(beforeOriginal.productId, testProductId);
      expect(beforeOriginal.regularPrice, 5000);
      expect(beforeOriginal.netWeight, '400g');
      expect(beforeOriginal.isDefault, isFalse);
      expect(beforeOriginal.isSaleEnabled, isTrue);
      expect(beforeOriginal.sortOrder, 0);

      // 기존 4000원 기본 옵션 검증
      expect(beforeDefault.productId, testProductId);
      expect(beforeDefault.regularPrice, 4000);
      expect(beforeDefault.netWeight, '320g');
      expect(beforeDefault.isDefault, isTrue);
      expect(beforeDefault.isSaleEnabled, isTrue);
      expect(beforeDefault.sortOrder, 1);

      // 기존 7000원 일반 옵션 검증
      expect(beforeOther.productId, testProductId);
      expect(beforeOther.regularPrice, 7000);
      expect(beforeOther.netWeight, '560g');
      expect(beforeOther.isDefault, isFalse);
      expect(beforeOther.isSaleEnabled, isTrue);
      expect(beforeOther.sortOrder, 2);

      print('기존 판매 옵션 3개 검증 성공');

      // 5. 5000원 일반 옵션 판매 중지
      final stoppedOriginal = await service.updateOptionSaleStatus(
        productId: testProductId,
        optionId: beforeOriginal.id,
        isSaleEnabled: false,
      );

      expect(stoppedOriginal.id, 208);
      expect(stoppedOriginal.isSaleEnabled, isFalse);
      expect(stoppedOriginal.isDefault, isFalse);
      expect(stoppedOriginal.regularPrice, 5000);
      expect(stoppedOriginal.netWeight, '400g');

      print('208번 5000원 일반 옵션 판매 중지 성공');

      // 6. 7000원 일반 옵션 판매 중지
      final stoppedOther = await service.updateOptionSaleStatus(
        productId: testProductId,
        optionId: beforeOther.id,
        isSaleEnabled: false,
      );

      expect(stoppedOther.id, 210);
      expect(stoppedOther.isSaleEnabled, isFalse);
      expect(stoppedOther.isDefault, isFalse);
      expect(stoppedOther.regularPrice, 7000);
      expect(stoppedOther.netWeight, '560g');

      print('210번 7000원 일반 옵션 판매 중지 성공');

      // 7. 마지막 판매 가능 옵션 상태 확인
      final remainingOptions = await service.fetchAllOptions(testProductId);

      expect(remainingOptions.length, 3);

      final enabledOptions = remainingOptions
          .where((option) => option.isSaleEnabled)
          .toList();

      expect(enabledOptions.length, 1);

      final lastEnabledOption = enabledOptions.single;

      expect(lastEnabledOption.id, 209);
      expect(lastEnabledOption.regularPrice, 4000);
      expect(lastEnabledOption.netWeight, '320g');
      expect(lastEnabledOption.isDefault, isTrue);
      expect(lastEnabledOption.isSaleEnabled, isTrue);

      expect(remainingOptions.where((option) => option.isDefault).length, 1);

      print('마지막 판매 가능 옵션 1개 검증 성공');
      print('마지막 판매 가능 옵션 ID: ${lastEnabledOption.id}');

      // 8. 마지막 옵션 판매 중지 전 대표정보 확인
      await validateTestProduct(expectedPrice: 4000, expectedNetWeight: '320g');

      // 9. 마지막 판매 가능 옵션 판매 중지 요청
      ProductOptionException? blockedException;

      try {
        await service.updateOptionSaleStatus(
          productId: testProductId,
          optionId: lastEnabledOption.id,
          isSaleEnabled: false,
        );
      } on ProductOptionException catch (e) {
        blockedException = e;
      }

      // 10. 서버 차단 및 오류 메시지 검증
      expect(
        blockedException,
        isNotNull,
        reason: '마지막 판매 가능 옵션 중지가 차단되어야 합니다.',
      );

      expect(blockedException!.statusCode, 400);
      expect(blockedException.message, contains('마지막'));
      expect(blockedException.message, contains('판매'));

      print('마지막 판매 가능 옵션 판매 중지 차단 성공');
      print('HTTP 상태 코드: ${blockedException.statusCode}');
      print('서버 오류 메시지: ${blockedException.message}');

      // 11. 차단 이후 관리자용 전체 옵션 재조회
      final afterOptions = await service.fetchAllOptions(testProductId);

      expect(afterOptions.length, 3);

      final afterOriginal = afterOptions.singleWhere(
        (option) => option.id == 208,
      );

      final afterDefault = afterOptions.singleWhere(
        (option) => option.id == 209,
      );

      final afterOther = afterOptions.singleWhere((option) => option.id == 210);

      // 208번 판매 중지 상태 유지
      expect(afterOriginal.productId, testProductId);
      expect(afterOriginal.regularPrice, 5000);
      expect(afterOriginal.netWeight, '400g');
      expect(afterOriginal.isDefault, isFalse);
      expect(afterOriginal.isSaleEnabled, isFalse);
      expect(afterOriginal.sortOrder, 0);

      // 209번 마지막 기본 옵션 보호
      expect(afterDefault.productId, testProductId);
      expect(afterDefault.regularPrice, 4000);
      expect(afterDefault.netWeight, '320g');
      expect(afterDefault.isDefault, isTrue);
      expect(afterDefault.isSaleEnabled, isTrue);
      expect(afterDefault.sortOrder, 1);

      // 210번 판매 중지 상태 유지
      expect(afterOther.productId, testProductId);
      expect(afterOther.regularPrice, 7000);
      expect(afterOther.netWeight, '560g');
      expect(afterOther.isDefault, isFalse);
      expect(afterOther.isSaleEnabled, isFalse);
      expect(afterOther.sortOrder, 2);

      expect(afterOptions.where((option) => option.isDefault).length, 1);

      expect(afterOptions.where((option) => option.isSaleEnabled).length, 1);

      print('관리자 전체 판매 옵션 3개 유지 성공');
      print('208번 판매 중지 상태 유지 성공');
      print('209번 마지막 판매 가능 옵션 보호 성공');
      print('210번 판매 중지 상태 유지 성공');
      print('기본 옵션 단일 유지 검증 성공');

      // 12. 고객용 판매 가능 옵션 재조회
      final availableOptions = await service.fetchAvailableOptions(
        testProductId,
      );

      expect(availableOptions.length, 1);

      final availableOption = availableOptions.single;

      expect(availableOption.id, 209);
      expect(availableOption.productId, testProductId);
      expect(availableOption.regularPrice, 4000);
      expect(availableOption.netWeight, '320g');
      expect(availableOption.isDefault, isTrue);
      expect(availableOption.isSaleEnabled, isTrue);

      print('고객용 판매 가능 옵션 1개 유지 성공');
      print('고객용 마지막 기본 옵션 보호 성공');

      // 13. 상품 대표정보 및 전체 판매 상태 유지 확인
      await validateTestProduct(expectedPrice: 4000, expectedNetWeight: '320g');

      print('상품 대표가격 4000원 유지 성공');
      print('상품 대표 내용량 320g 유지 성공');
      print('상품 전체 판매 가능 상태 유지 성공');
      print('마지막 판매 가능 옵션 실제 보호 테스트 완료');
    });
  }, skip: !canRunMutationTest);
}
