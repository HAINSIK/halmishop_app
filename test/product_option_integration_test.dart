import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../lib/services/api_config.dart';
import '../lib/services/product_option_service.dart';

// 153-12-4-9-6-3단계: 실제 서버 연동 테스트 실행 설정
const bool runIntegrationTest = bool.fromEnvironment(
  'RUN_INTEGRATION_TEST',
  defaultValue: false,
);

// 테스트 전용 서버 주소
const String expectedTestBaseUrl = 'http://127.0.0.1:8082';

// 153-12-4-9-6-5-3단계: 테스트 계정 환경 변수 조회
String readTestEnvironment(String key) {
  final value = Platform.environment[key];

  if (value == null || value.trim().isEmpty) {
    throw StateError('테스트 환경 변수 $key가 설정되지 않았습니다.');
  }

  return value;
}

// 153-12-4-9-6-5-4단계: 실제 서버 공통 로그인 함수
Future<Map<String, dynamic>> loginToTestServer({
  required String phoneNumber,
  required String password,
}) async {
  // 실제 HTTP 요청 전 테스트 서버 주소 재검증
  if (!runIntegrationTest || ApiConfig.baseUrl != expectedTestBaseUrl) {
    throw StateError('테스트 서버 로그인 요청이 차단되었습니다.');
  }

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

  // 로그인 HTTP 응답 상태 검증
  expect(response.statusCode, 200, reason: '테스트 서버 로그인 실패');

  // 한글 응답 데이터 UTF-8 처리
  final Map<String, dynamic> data = jsonDecode(utf8.decode(response.bodyBytes));

  // JWT 발급 여부 검증
  expect(data['token'], isA<String>());
  expect((data['token'] as String).trim(), isNotEmpty);

  return data;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // 153-12-4-9-6-5-2단계: 실제 HTTP 연결 허용
  if (runIntegrationTest && ApiConfig.baseUrl == expectedTestBaseUrl) {
    HttpOverrides.global = null;
  }

  group('판매 옵션 실제 서버 연동 테스트', () {
    // 실제 API 요청 전 테스트 서버 주소 검증
    setUpAll(() {
      if (ApiConfig.baseUrl != expectedTestBaseUrl) {
        throw StateError(
          '테스트 서버 주소가 올바르지 않습니다. '
          '실제 서버 연동 테스트는 8082 테스트 서버에서만 가능합니다.',
        );
      }

      // 153-12-4-9-6-5-2단계: 테스트용 저장소 초기화
      SharedPreferences.setMockInitialValues({});
    });

    test('테스트 전용 서버 주소 검증', () {
      expect(ApiConfig.baseUrl, expectedTestBaseUrl);

      print('테스트 서버 주소: ${ApiConfig.baseUrl}');
      print('테스트 서버 주소 검증 성공');
    });

    // 153-12-4-9-6-5-5단계: 관리자 실제 로그인 및 JWT 발급
    test('관리자 실제 로그인 및 JWT 발급', () async {
      final loginData = await loginToTestServer(
        phoneNumber: readTestEnvironment('TEST_ADMIN_PHONE'),
        password: readTestEnvironment('TEST_ADMIN_PASSWORD'),
      );

      // 테스트 관리자 회원 정보 검증
      expect(loginData['memberId'], 1);
      expect(loginData['name'], '테스트관리자');
      expect(loginData['role'], 'ADMIN');

      final token = loginData['token'] as String;

      // 테스트용 SharedPreferences에 JWT 저장
      final prefs = await SharedPreferences.getInstance();

      final saved = await prefs.setString('jwt_token', token);

      expect(saved, isTrue);
      expect(prefs.getString('jwt_token'), token);

      print('관리자 실제 로그인 성공');
      print('회원 ID: ${loginData['memberId']}');
      print('회원 이름: ${loginData['name']}');
      print('회원 권한: ${loginData['role']}');
      print('JWT 발급 및 저장 성공');
    });

    // 153-12-4-9-6-5-6단계: 일반 고객 실제 로그인 및 JWT 발급
    test('일반 고객 실제 로그인 및 JWT 발급', () async {
      final loginData = await loginToTestServer(
        phoneNumber: readTestEnvironment('TEST_CUSTOMER_PHONE'),
        password: readTestEnvironment('TEST_CUSTOMER_PASSWORD'),
      );

      // 테스트 일반 고객 회원 정보 검증
      expect(loginData['memberId'], 2);
      expect(loginData['name'], '테스트고객');
      expect(loginData['role'], 'CUSTOMER');

      final token = loginData['token'] as String;

      // 테스트용 SharedPreferences에 JWT 저장
      final prefs = await SharedPreferences.getInstance();

      final saved = await prefs.setString('jwt_token', token);

      expect(saved, isTrue);
      expect(prefs.getString('jwt_token'), token);

      print('일반 고객 실제 로그인 성공');
      print('회원 ID: ${loginData['memberId']}');
      print('회원 이름: ${loginData['name']}');
      print('회원 권한: ${loginData['role']}');
      print('JWT 발급 및 저장 성공');
    });

    // 153-12-4-9-6-6-1단계: 관리자 실제 판매 옵션 조회
    test('관리자 실제 판매 옵션 조회', () async {
      // 관리자 JWT 새로 발급
      final loginData = await loginToTestServer(
        phoneNumber: readTestEnvironment('TEST_ADMIN_PHONE'),
        password: readTestEnvironment('TEST_ADMIN_PASSWORD'),
      );

      expect(loginData['memberId'], 1);
      expect(loginData['role'], 'ADMIN');

      // 관리자 JWT 저장
      final prefs = await SharedPreferences.getInstance();

      final saved = await prefs.setString(
        'jwt_token',
        loginData['token'] as String,
      );

      expect(saved, isTrue);

      // 실제 판매 옵션 서비스 생성
      final service = ProductOptionService();

      // 실제 Spring Boot API 호출
      final options = await service.fetchAllOptions(113);

      // 판매 옵션 개수 검증
      expect(options.length, 1);

      final option = options.first;

      // 실제 DB 판매 옵션 데이터 검증
      expect(option.id, 208);
      expect(option.productId, 113);
      expect(option.regularPrice, 5000);
      expect(option.netWeight, '400g');
      expect(option.isDefault, isTrue);
      expect(option.isSaleEnabled, isTrue);
      expect(option.sortOrder, 0);

      print('관리자 실제 판매 옵션 조회 성공');
      print('판매 옵션 개수: ${options.length}');
      print('상품 ID: ${option.productId}');
      print('판매 옵션 ID: ${option.id}');
      print('정상 판매가격: ${option.regularPrice}원');
      print('내용량: ${option.netWeight}');
      print('기본 옵션: ${option.isDefault}');
      print('판매 가능: ${option.isSaleEnabled}');
      print('정렬 순서: ${option.sortOrder}');
    });

    // 153-12-4-9-6-6-2단계: 일반 고객 실제 판매 옵션 조회
    test('일반 고객 실제 판매 옵션 조회', () async {
      // 일반 고객 JWT 새로 발급
      final loginData = await loginToTestServer(
        phoneNumber: readTestEnvironment('TEST_CUSTOMER_PHONE'),
        password: readTestEnvironment('TEST_CUSTOMER_PASSWORD'),
      );

      expect(loginData['memberId'], 2);
      expect(loginData['role'], 'CUSTOMER');

      // 일반 고객 JWT 저장
      final prefs = await SharedPreferences.getInstance();

      final saved = await prefs.setString(
        'jwt_token',
        loginData['token'] as String,
      );

      expect(saved, isTrue);

      // 실제 판매 옵션 서비스 생성
      final service = ProductOptionService();

      // 고객용 판매 가능 옵션 조회
      final options = await service.fetchAvailableOptions(113);

      // 판매 옵션 개수 검증
      expect(options.length, 1);

      final option = options.first;

      // 실제 판매 옵션 데이터 검증
      expect(option.id, 208);
      expect(option.productId, 113);
      expect(option.regularPrice, 5000);
      expect(option.netWeight, '400g');
      expect(option.isDefault, isTrue);
      expect(option.isSaleEnabled, isTrue);
      expect(option.sortOrder, 0);

      // 모든 조회 옵션이 판매 가능한 상태인지 검증
      expect(options.every((option) => option.isSaleEnabled), isTrue);

      print('일반 고객 실제 판매 옵션 조회 성공');
      print('회원 권한: ${loginData['role']}');
      print('판매 옵션 개수: ${options.length}');
      print('상품 ID: ${option.productId}');
      print('판매 옵션 ID: ${option.id}');
      print('정상 판매가격: ${option.regularPrice}원');
      print('내용량: ${option.netWeight}');
      print('기본 옵션: ${option.isDefault}');
      print('판매 가능: ${option.isSaleEnabled}');
      print('정렬 순서: ${option.sortOrder}');
      print('판매 가능 옵션 검증 성공');
    });

    // 153-12-4-9-6-7-1단계: 일반 고객 관리자 API 접근 차단
    test('일반 고객 관리자 API 접근 차단', () async {
      // 일반 고객 JWT 새로 발급
      final loginData = await loginToTestServer(
        phoneNumber: readTestEnvironment('TEST_CUSTOMER_PHONE'),
        password: readTestEnvironment('TEST_CUSTOMER_PASSWORD'),
      );

      expect(loginData['memberId'], 2);
      expect(loginData['role'], 'CUSTOMER');

      // 일반 고객 JWT 저장
      final prefs = await SharedPreferences.getInstance();

      final saved = await prefs.setString(
        'jwt_token',
        loginData['token'] as String,
      );

      expect(saved, isTrue);

      final service = ProductOptionService();

      // 일반 고객이 관리자 전용 API에 접근
      await expectLater(
        service.fetchAllOptions(113),
        throwsA(
          isA<ProductOptionException>()
              .having((error) => error.statusCode, 'statusCode', 403)
              .having((error) => error.message, 'message', '관리자만 접근할 수 있습니다.'),
        ),
      );

      print('일반 고객 관리자 API 접근 차단 성공');
      print('HTTP 상태 코드: 403 검증 성공');
      print('서버 한글 오류 메시지 검증 성공');
      print('ProductOptionException 처리 성공');
    });

    // 153-12-4-9-6-7-2단계: JWT 없는 판매 옵션 조회 차단
    test('JWT 없는 판매 옵션 조회 차단', () async {
      final prefs = await SharedPreferences.getInstance();

      // 기존 JWT 제거
      await prefs.remove('jwt_token');

      expect(prefs.getString('jwt_token'), isNull);

      final service = ProductOptionService();

      await expectLater(
        service.fetchAvailableOptions(113),
        throwsA(
          isA<ProductOptionException>()
              .having((error) => error.statusCode, 'statusCode', 401)
              .having((error) => error.message, 'message', '로그인이 필요합니다.'),
        ),
      );

      print('JWT 없는 판매 옵션 조회 차단 성공');
      print('Flutter 자체 인증 차단 검증 성공');
    });

    // 153-12-4-9-6-7-2단계: 유효하지 않은 JWT 인증 차단
    test('유효하지 않은 JWT 실제 서버 인증 차단', () async {
      final prefs = await SharedPreferences.getInstance();

      // 테스트 종료 후 잘못된 JWT 제거
      addTearDown(() async {
        await prefs.remove('jwt_token');
      });

      // 의도적으로 잘못된 JWT 저장
      final saved = await prefs.setString(
        'jwt_token',
        'invalid-test-jwt-token',
      );

      expect(saved, isTrue);

      final service = ProductOptionService();

      await expectLater(
        service.fetchAvailableOptions(113),
        throwsA(
          isA<ProductOptionException>()
              .having((error) => error.statusCode, 'statusCode', 401)
              .having(
                (error) => error.message,
                'message',
                '로그인 정보가 만료되었거나 올바르지 않습니다.',
              ),
        ),
      );

      print('유효하지 않은 JWT 실제 서버 인증 차단 성공');
      print('HTTP 상태 코드: 401 검증 성공');
      print('서버 한글 오류 메시지 검증 성공');
      print('ProductOptionException 처리 성공');
    });
  }, skip: !runIntegrationTest);
}
