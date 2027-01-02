import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:halmishop_app/models/password_change_model.dart';
import 'package:halmishop_app/models/password_status_model.dart';
import 'package:halmishop_app/models/password_exception.dart';
import 'package:halmishop_app/services/auth_service.dart';
import 'package:halmishop_app/cart_provider.dart';
import 'package:halmishop_app/notification_service.dart';

// ==========================================
// 153-15-6-4-5-7-6-5-2단계:
// 비밀번호 API 자동 테스트 공통 데이터
// ==========================================

const customerMemberId = '6';
const adminMemberId = '5';

// 153-15-6-4-5-7-6-7-1단계:
// 동일 회원의 새로운 JWT 생성 지원
String createTestToken(String memberId, String role, {int tokenVersion = 1}) {
  final header = base64Url
      .encode(utf8.encode(jsonEncode({'alg': 'HS256', 'typ': 'JWT'})))
      .replaceAll('=', '');

  final payload = base64Url
      .encode(
        utf8.encode(
          jsonEncode({
            'sub': memberId,
            'memberId': int.parse(memberId),
            'role': role,
            'tokenVersion': tokenVersion,
            'exp': 4102444800,
          }),
        ),
      )
      .replaceAll('=', '');

  return '$header.$payload.testSignature';
}

final customerToken = createTestToken(customerMemberId, 'CUSTOMER');

final adminToken = createTestToken(adminMemberId, 'ADMIN');

// ==========================================
// 153-15-6-4-5-7-6-7-2단계:
// 동일 회원의 새로운 로그인 세션
// ==========================================

final newCustomerToken = createTestToken(
  customerMemberId,
  'CUSTOMER',
  tokenVersion: 2,
);

final newAdminToken = createTestToken(adminMemberId, 'ADMIN', tokenVersion: 2);

const passwordRequest = PasswordChangeRequest(
  currentPassword: 'OldPassword123!',
  newPassword: 'NewPassword456!',
  confirmPassword: 'NewPassword456!',
);

// ==========================================
// 테스트용 로컬 로그인 상태
// ==========================================

void setSavedSession({
  String memberId = customerMemberId,
  String? token,
  String role = 'CUSTOMER',
}) {
  SharedPreferences.setMockInitialValues({
    'member_id': memberId,
    'jwt_token': token ?? customerToken,
    'member_role': role,
    'member_name': '테스트회원',

    // 기존 앱 데이터 보호 확인용
    'test_cart_data': '[{"productId":116,"quantity":2}]',
    'test_app_setting': true,
  });
}

// ==========================================
// 테스트용 HTTP JSON 응답
// ==========================================

http.Response jsonResponse(Object? body, {int statusCode = 200}) {
  return http.Response.bytes(
    utf8.encode(jsonEncode(body)),
    statusCode,
    headers: {
      'content-type': 'application/json; charset=utf-8',
      'cache-control': 'no-store',
    },
  );
}

Map<String, dynamic> successResponseJson() {
  return {'code': 'SUCCESS', 'message': '비밀번호가 변경되었습니다.'};
}

Map<String, dynamic> passwordStatusJson({int intervalDays = 90}) {
  return {
    'passwordChangedAt': '2026-12-20T14:30:25',
    'policyBaseDate': '2026-12-20',
    'usingPolicyStartDate': false,
    'nextRecommendedChangeDate': intervalDays == 30
        ? '2027-01-19'
        : '2027-03-20',
    'recommendedIntervalDays': intervalDays,
    'remainingDays': intervalDays - 13,
    'status': 'NORMAL',
    'reminderRequired': false,
  };
}

// ==========================================
// 비밀번호 예외 유형 검증
// ==========================================

Matcher passwordError(PasswordErrorType type) {
  return isA<PasswordException>().having((error) => error.type, 'type', type);
}

// ==========================================
// 기존 저장정보 스냅샷
// ==========================================

Future<Map<String, Object?>> capturePreferences() async {
  final prefs = await SharedPreferences.getInstance();

  await prefs.reload();

  final snapshot = <String, Object?>{};

  for (final key in prefs.getKeys()) {
    final value = prefs.get(key);

    snapshot[key] = value is List<String> ? List<String>.from(value) : value;
  }

  return snapshot;
}

// ==========================================
// 비밀번호 변경 API 오류 공통 검증
// ==========================================

Future<void> expectChangeError({
  required http.Response response,
  required PasswordErrorType errorType,
  required bool requiresReLogin,
}) async {
  int requestCount = 0;

  final authService = AuthService();
  final before = await capturePreferences();

  await expectLater(
    http.runWithClient(
      () => authService.changePassword(
        expectedMemberId: customerMemberId,
        expectedToken: customerToken,
        request: passwordRequest,
      ),
      () => MockClient((request) async {
        requestCount++;

        return response;
      }),
    ),
    throwsA(passwordError(errorType)),
  );

  expect(requestCount, 1);

  expect(
    authService.requiresPasswordReLogin(
      expectedMemberId: customerMemberId,
      expectedToken: customerToken,
    ),
    requiresReLogin,
  );

  // Service 단계에서는 인증정보와
  // 장바구니 데이터를 직접 삭제하지 않음
  expect(await capturePreferences(), equals(before));
}

// ==========================================
// 권장 상태 조회 API 오류 공통 검증
// ==========================================

Future<void> expectStatusError({
  required http.Response response,
  required PasswordErrorType errorType,
  bool requiresReLogin = false,
}) async {
  int requestCount = 0;

  final authService = AuthService();
  final before = await capturePreferences();

  await expectLater(
    http.runWithClient(
      () => authService.fetchPasswordStatus(
        expectedMemberId: customerMemberId,
        expectedToken: customerToken,
      ),
      () => MockClient((request) async {
        requestCount++;

        return response;
      }),
    ),
    throwsA(passwordError(errorType)),
  );

  expect(requestCount, 1);

  expect(
    authService.requiresPasswordReLogin(
      expectedMemberId: customerMemberId,
      expectedToken: customerToken,
    ),
    requiresReLogin,
  );

  expect(await capturePreferences(), equals(before));
}

// ==========================================
// 153-15-6-4-5-7-6-7-3단계:
// HTTP 요청 진행 중 로그인 세션 변경
//
// 실제 로그인 API 호출 없음
// 테스트용 SharedPreferences만 변경
// ==========================================

Future<void> changeSavedSession({
  required String memberId,
  required String token,
  required String role,
}) async {
  final prefs = await SharedPreferences.getInstance();

  await prefs.setString('member_id', memberId);
  await prefs.setString('jwt_token', token);
  await prefs.setString('member_role', role);
  await prefs.setString('member_name', '새로운 테스트회원');
}

// ==========================================
// 비밀번호 변경 성공 상태 생성
// ==========================================

Future<void> markCustomerPasswordReLogin() async {
  final result = await http.runWithClient(
    () => AuthService().changePassword(
      expectedMemberId: customerMemberId,
      expectedToken: customerToken,
      request: passwordRequest,
    ),
    () => MockClient((request) async {
      return jsonResponse(successResponseJson());
    }),
  );

  expect(result.isSuccess, isTrue);

  expect(
    AuthService().requiresPasswordReLogin(
      expectedMemberId: customerMemberId,
      expectedToken: customerToken,
    ),
    isTrue,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    AuthService.resetAuthOperationQueueForTesting();

    setSavedSession();
  });

  tearDown(() {
    SharedPreferences.setMockInitialValues({});

    AuthService.resetAuthOperationQueueForTesting();
  });

  // ==========================================
  // 153-15-6-4-5-7-6-5-3단계:
  // 비밀번호 변경 정상 API 요청
  // ==========================================

  group('비밀번호 변경 정상 API 요청', () {
    test('01 고객 비밀번호 변경 성공', () async {
      int requestCount = 0;

      final authService = AuthService();
      final before = await capturePreferences();

      final result = await http.runWithClient(
        () => authService.changePassword(
          expectedMemberId: customerMemberId,
          expectedToken: customerToken,
          request: passwordRequest,
        ),
        () => MockClient((request) async {
          requestCount++;

          return jsonResponse(successResponseJson());
        }),
      );

      expect(result.isSuccess, isTrue);
      expect(requestCount, 1);

      expect(
        authService.requiresPasswordReLogin(
          expectedMemberId: customerMemberId,
          expectedToken: customerToken,
        ),
        isTrue,
      );

      // 실제 인증정보 삭제는 CartProvider에서 처리
      expect(await capturePreferences(), equals(before));
    });

    test('02 관리자 비밀번호 변경 성공', () async {
      setSavedSession(
        memberId: adminMemberId,
        token: adminToken,
        role: 'ADMIN',
      );

      final authService = AuthService();

      final result = await http.runWithClient(
        () => authService.changePassword(
          expectedMemberId: adminMemberId,
          expectedToken: adminToken,
          request: passwordRequest,
        ),
        () => MockClient((request) async {
          return jsonResponse(successResponseJson());
        }),
      );

      expect(result.isSuccess, isTrue);

      expect(
        authService.requiresPasswordReLogin(
          expectedMemberId: adminMemberId,
          expectedToken: adminToken,
        ),
        isTrue,
      );

      expect(
        authService.requiresPasswordReLogin(
          expectedMemberId: customerMemberId,
          expectedToken: customerToken,
        ),
        isFalse,
      );
    });

    test('03 POST 주소 및 인증 헤더 검증', () async {
      http.Request? capturedRequest;

      await http.runWithClient(
        () => AuthService().changePassword(
          expectedMemberId: customerMemberId,
          expectedToken: customerToken,
          request: passwordRequest,
        ),
        () => MockClient((request) async {
          capturedRequest = request;

          return jsonResponse(successResponseJson());
        }),
      );

      expect(capturedRequest, isNotNull);

      final request = capturedRequest!;

      expect(request.method, 'POST');

      expect(request.url.path, '/api/members/change-password');

      expect(request.headers['authorization'], 'Bearer $customerToken');

      expect(request.headers['content-type'], contains('application/json'));

      expect(request.headers['accept'], 'application/json');
    });

    test('04 POST 요청 JSON 및 민감정보 전송 범위 검증', () async {
      http.Request? capturedRequest;

      await http.runWithClient(
        () => AuthService().changePassword(
          expectedMemberId: customerMemberId,
          expectedToken: customerToken,
          request: passwordRequest,
        ),
        () => MockClient((request) async {
          capturedRequest = request;

          return jsonResponse(successResponseJson());
        }),
      );

      final body = jsonDecode(capturedRequest!.body);

      expect(body, passwordRequest.toJson());

      expect(body.length, 3);
      expect(body.containsKey('memberId'), isFalse);
      expect(body.containsKey('jwtToken'), isFalse);
      expect(body.containsKey('tokenVersion'), isFalse);

      expect(capturedRequest!.url.query, isEmpty);
    });
  });

  // ==========================================
  // 153-15-6-4-5-7-6-5-4단계:
  // 비밀번호 변경 HTTP 400 응답
  // ==========================================

  group('비밀번호 변경 입력 오류 응답', () {
    const errorCodes = {
      'INVALID_PASSWORD_POLICY': PasswordChangeResultCode.invalidPasswordPolicy,
      'CURRENT_PASSWORD_INCORRECT':
          PasswordChangeResultCode.currentPasswordIncorrect,
      'SAME_PASSWORD': PasswordChangeResultCode.samePassword,
    };

    for (final entry in errorCodes.entries) {
      test('${entry.key} 응답 처리', () async {
        int requestCount = 0;

        final authService = AuthService();
        final before = await capturePreferences();

        final result = await http.runWithClient(
          () => authService.changePassword(
            expectedMemberId: customerMemberId,
            expectedToken: customerToken,
            request: passwordRequest,
          ),
          () => MockClient((request) async {
            requestCount++;

            return jsonResponse({
              'code': entry.key,
              'message': '테스트 입력 오류',
            }, statusCode: 400);
          }),
        );

        expect(result.code, entry.value);
        expect(result.isSuccess, isFalse);
        expect(requestCount, 1);

        expect(
          authService.requiresPasswordReLogin(
            expectedMemberId: customerMemberId,
            expectedToken: customerToken,
          ),
          isFalse,
        );

        expect(await capturePreferences(), equals(before));
      });
    }

    test('HTTP 400 일반 문자열 응답 처리', () async {
      await expectChangeError(
        response: http.Response('Invalid request', 400),
        errorType: PasswordErrorType.invalidRequest,
        requiresReLogin: false,
      );
    });

    test('HTTP 400 필수 응답 필드 누락', () async {
      await expectChangeError(
        response: jsonResponse({'message': 'Invalid request'}, statusCode: 400),
        errorType: PasswordErrorType.invalidRequest,
        requiresReLogin: false,
      );
    });

    test('HTTP 400 알 수 없는 응답 코드', () async {
      await expectChangeError(
        response: jsonResponse({
          'code': 'UNKNOWN_ERROR',
          'message': '테스트 오류',
        }, statusCode: 400),
        errorType: PasswordErrorType.invalidResponse,
        requiresReLogin: false,
      );
    });

    test('HTTP 400 SUCCESS 응답 보호', () async {
      await expectChangeError(
        response: jsonResponse(successResponseJson(), statusCode: 400),
        errorType: PasswordErrorType.changeResultUnknown,
        requiresReLogin: true,
      );
    });
  });

  // ==========================================
  // 153-15-6-4-5-7-6-5-5단계:
  // 비밀번호 변경 HTTP 오류 보호
  // ==========================================

  group('비밀번호 변경 HTTP 오류 보호', () {
    const errorTypes = {
      401: PasswordErrorType.authenticationRequired,
      403: PasswordErrorType.accessDenied,
      409: PasswordErrorType.conflict,
      429: PasswordErrorType.tooManyRequests,
      500: PasswordErrorType.changeResultUnknown,
      502: PasswordErrorType.changeResultUnknown,
      503: PasswordErrorType.serviceUnavailable,
      504: PasswordErrorType.changeResultUnknown,
      404: PasswordErrorType.changeResultUnknown,
    };

    const reLoginStatusCodes = {401, 409, 500, 502, 503, 504, 404};

    for (final entry in errorTypes.entries) {
      test('HTTP ${entry.key} 오류 보호', () async {
        await expectChangeError(
          response: http.Response('Test HTTP error', entry.key),
          errorType: entry.value,
          requiresReLogin: reLoginStatusCodes.contains(entry.key),
        );
      });
    }

    test('HTTP 200 잘못된 JSON 응답 보호', () async {
      await expectChangeError(
        response: http.Response('Invalid JSON', 200),
        errorType: PasswordErrorType.changeResultUnknown,
        requiresReLogin: true,
      );
    });

    test('HTTP 200 JSON 배열 응답 보호', () async {
      await expectChangeError(
        response: jsonResponse([]),
        errorType: PasswordErrorType.changeResultUnknown,
        requiresReLogin: true,
      );
    });

    test('HTTP 200 필수 응답 필드 누락 보호', () async {
      await expectChangeError(
        response: jsonResponse({'code': 'SUCCESS'}),
        errorType: PasswordErrorType.changeResultUnknown,
        requiresReLogin: true,
      );
    });

    test('HTTP 200 알 수 없는 응답 코드 보호', () async {
      await expectChangeError(
        response: jsonResponse({'code': 'UNKNOWN_RESULT', 'message': '테스트 응답'}),
        errorType: PasswordErrorType.changeResultUnknown,
        requiresReLogin: true,
      );
    });

    test('HTTP 200 실패 코드 응답 보호', () async {
      await expectChangeError(
        response: jsonResponse({
          'code': 'CURRENT_PASSWORD_INCORRECT',
          'message': '테스트 응답',
        }),
        errorType: PasswordErrorType.changeResultUnknown,
        requiresReLogin: true,
      );
    });
  });

  // ==========================================
  // 153-15-6-4-5-7-6-6-1단계:
  // 비밀번호 권장 상태 정상 조회
  // ==========================================

  group('비밀번호 권장 상태 정상 조회', () {
    test('고객 90일 변경 권장 상태 조회', () async {
      int requestCount = 0;

      final before = await capturePreferences();

      final result = await http.runWithClient(
        () => AuthService().fetchPasswordStatus(
          expectedMemberId: customerMemberId,
          expectedToken: customerToken,
        ),
        () => MockClient((request) async {
          requestCount++;

          return jsonResponse(passwordStatusJson());
        }),
      );

      expect(result.recommendedIntervalDays, 90);
      expect(result.remainingDays, 77);
      expect(result.status, PasswordStatusType.normal);
      expect(requestCount, 1);

      expect(await capturePreferences(), equals(before));
    });

    test('관리자 30일 변경 권장 상태 조회', () async {
      setSavedSession(
        memberId: adminMemberId,
        token: adminToken,
        role: 'ADMIN',
      );

      final result = await http.runWithClient(
        () => AuthService().fetchPasswordStatus(
          expectedMemberId: adminMemberId,
          expectedToken: adminToken,
        ),
        () => MockClient((request) async {
          return jsonResponse(passwordStatusJson(intervalDays: 30));
        }),
      );

      expect(result.recommendedIntervalDays, 30);
      expect(result.remainingDays, 17);
      expect(result.isNormal, isTrue);
    });

    test('GET 주소 및 인증 헤더 검증', () async {
      http.Request? capturedRequest;

      await http.runWithClient(
        () => AuthService().fetchPasswordStatus(
          expectedMemberId: customerMemberId,
          expectedToken: customerToken,
        ),
        () => MockClient((request) async {
          capturedRequest = request;

          return jsonResponse(passwordStatusJson());
        }),
      );

      final request = capturedRequest!;

      expect(request.method, 'GET');

      expect(request.url.path, '/api/members/password-status');

      expect(request.headers['authorization'], 'Bearer $customerToken');

      expect(request.headers['accept'], 'application/json');

      expect(request.body, isEmpty);
      expect(request.url.query, isEmpty);
    });

    test('비밀번호 변경 이력이 없는 기존 회원 조회', () async {
      final json = passwordStatusJson();

      json['passwordChangedAt'] = null;
      json['usingPolicyStartDate'] = true;

      final result = await http.runWithClient(
        () => AuthService().fetchPasswordStatus(
          expectedMemberId: customerMemberId,
          expectedToken: customerToken,
        ),
        () => MockClient((request) async {
          return jsonResponse(json);
        }),
      );

      expect(result.passwordChangedAt, isNull);
      expect(result.usingPolicyStartDate, isTrue);
      expect(result.hasPasswordChangeHistory, isFalse);
    });

    test('변경 권장일 초과 상태 조회', () async {
      final json = passwordStatusJson();

      json['remainingDays'] = -10;
      json['status'] = 'OVERDUE';
      json['reminderRequired'] = true;

      final result = await http.runWithClient(
        () => AuthService().fetchPasswordStatus(
          expectedMemberId: customerMemberId,
          expectedToken: customerToken,
        ),
        () => MockClient((request) async {
          return jsonResponse(json);
        }),
      );

      expect(result.remainingDays, -10);
      expect(result.isOverdue, isTrue);
      expect(result.reminderRequired, isTrue);
    });
  });

  // ==========================================
  // 153-15-6-4-5-7-6-6-2단계:
  // 권장 상태 조회 HTTP 오류 보호
  // ==========================================

  group('비밀번호 권장 상태 HTTP 오류 보호', () {
    const errorTypes = {
      400: PasswordErrorType.invalidRequest,
      401: PasswordErrorType.authenticationRequired,
      403: PasswordErrorType.accessDenied,
      409: PasswordErrorType.conflict,
      429: PasswordErrorType.tooManyRequests,
      500: PasswordErrorType.serverError,
      502: PasswordErrorType.serverError,
      503: PasswordErrorType.serviceUnavailable,
      504: PasswordErrorType.serverError,
      404: PasswordErrorType.serverError,
    };

    for (final entry in errorTypes.entries) {
      test('HTTP ${entry.key} 조회 오류 보호', () async {
        await expectStatusError(
          response: http.Response('Test HTTP error', entry.key),
          errorType: entry.value,
          requiresReLogin: entry.key == 401,
        );
      });
    }
  });

  // ==========================================
  // 153-15-6-4-5-7-6-6-3단계:
  // 권장 상태 조회 비정상 응답 보호
  // ==========================================

  group('비밀번호 권장 상태 비정상 응답 보호', () {
    test('잘못된 JSON 응답 거부', () async {
      await expectStatusError(
        response: http.Response('Invalid JSON', 200),
        errorType: PasswordErrorType.invalidResponse,
      );
    });

    test('JSON 배열 응답 거부', () async {
      await expectStatusError(
        response: jsonResponse([]),
        errorType: PasswordErrorType.invalidResponse,
      );
    });

    test('JSON null 응답 거부', () async {
      await expectStatusError(
        response: jsonResponse(null),
        errorType: PasswordErrorType.invalidResponse,
      );
    });

    test('필수 응답 필드 누락 거부', () async {
      final json = passwordStatusJson();

      json.remove('recommendedIntervalDays');

      await expectStatusError(
        response: jsonResponse(json),
        errorType: PasswordErrorType.invalidResponse,
      );
    });

    test('알 수 없는 권장 상태 거부', () async {
      final json = passwordStatusJson();

      json['status'] = 'UNKNOWN_STATUS';

      await expectStatusError(
        response: jsonResponse(json),
        errorType: PasswordErrorType.invalidResponse,
      );
    });

    test('잘못된 날짜 응답 거부', () async {
      final json = passwordStatusJson();

      json['policyBaseDate'] = '2027-02-30';

      await expectStatusError(
        response: jsonResponse(json),
        errorType: PasswordErrorType.invalidResponse,
      );
    });

    test('잘못된 권장 주기 응답 거부', () async {
      final json = passwordStatusJson();

      json['recommendedIntervalDays'] = 0;

      await expectStatusError(
        response: jsonResponse(json),
        errorType: PasswordErrorType.invalidResponse,
      );
    });
  });

  // ==========================================
  // 153-15-6-4-5-7-6-7-4단계:
  // JWT 및 재로그인 필요 세션 보호
  // ==========================================

  group('비밀번호 변경 후 재로그인 보호', () {
    // 1. 비밀번호 변경 성공 후 중복 변경 차단
    test('재로그인 필요 세션의 비밀번호 재변경 차단', () async {
      await markCustomerPasswordReLogin();

      int requestCount = 0;

      await expectLater(
        http.runWithClient(
          () => AuthService().changePassword(
            expectedMemberId: customerMemberId,
            expectedToken: customerToken,
            request: passwordRequest,
          ),
          () => MockClient((request) async {
            requestCount++;

            return jsonResponse(successResponseJson());
          }),
        ),
        throwsA(passwordError(PasswordErrorType.reLoginRequired)),
      );

      expect(requestCount, 0);
    });

    // 2. 재로그인 필요 세션의 권장 상태 조회 차단
    test('재로그인 필요 세션의 권장 상태 조회 차단', () async {
      await markCustomerPasswordReLogin();

      int requestCount = 0;

      await expectLater(
        http.runWithClient(
          () => AuthService().fetchPasswordStatus(
            expectedMemberId: customerMemberId,
            expectedToken: customerToken,
          ),
          () => MockClient((request) async {
            requestCount++;

            return jsonResponse(passwordStatusJson());
          }),
        ),
        throwsA(passwordError(PasswordErrorType.reLoginRequired)),
      );

      expect(requestCount, 0);
    });

    // 3. 재로그인 필요 세션 확인
    test('현재 회원 및 JWT가 일치하는 재로그인 세션 확인', () async {
      await markCustomerPasswordReLogin();

      final result = await AuthService().isPasswordReLoginSessionCurrent(
        expectedMemberId: customerMemberId,
        expectedToken: customerToken,
      );

      expect(result, isTrue);
    });

    // 4. 정상 로그인 세션은 재로그인 대상이 아님
    test('정상 로그인 세션은 재로그인 대상으로 처리하지 않는다', () async {
      final result = await AuthService().isPasswordReLoginSessionCurrent(
        expectedMemberId: customerMemberId,
        expectedToken: customerToken,
      );

      expect(result, isFalse);
    });

    // 5. 동일 회원의 새로운 JWT 보호
    test('동일 회원의 새로운 JWT는 재로그인 차단 대상이 아니다', () async {
      await markCustomerPasswordReLogin();

      await changeSavedSession(
        memberId: customerMemberId,
        token: newCustomerToken,
        role: 'CUSTOMER',
      );

      expect(
        AuthService().requiresPasswordReLogin(
          expectedMemberId: customerMemberId,
          expectedToken: newCustomerToken,
        ),
        isFalse,
      );

      expect(
        await AuthService().isPasswordReLoginSessionCurrent(
          expectedMemberId: customerMemberId,
          expectedToken: customerToken,
        ),
        isFalse,
      );
    });

    // 6. 동일 회원의 새로운 JWT API 사용 허용
    test('동일 회원의 새로운 JWT로 권장 상태 조회 가능', () async {
      await markCustomerPasswordReLogin();

      await changeSavedSession(
        memberId: customerMemberId,
        token: newCustomerToken,
        role: 'CUSTOMER',
      );

      int requestCount = 0;

      final result = await http.runWithClient(
        () => AuthService().fetchPasswordStatus(
          expectedMemberId: customerMemberId,
          expectedToken: newCustomerToken,
        ),
        () => MockClient((request) async {
          requestCount++;

          expect(request.headers['authorization'], 'Bearer $newCustomerToken');

          return jsonResponse(passwordStatusJson());
        }),
      );

      expect(result.isNormal, isTrue);
      expect(requestCount, 1);
    });

    // 7. 다른 회원의 새로운 세션 보호
    test('다른 회원 로그인 시 기존 재로그인 상태의 영향 차단', () async {
      await markCustomerPasswordReLogin();

      await changeSavedSession(
        memberId: adminMemberId,
        token: newAdminToken,
        role: 'ADMIN',
      );

      expect(
        AuthService().requiresPasswordReLogin(
          expectedMemberId: adminMemberId,
          expectedToken: newAdminToken,
        ),
        isFalse,
      );

      expect(
        await AuthService().isPasswordReLoginSessionCurrent(
          expectedMemberId: customerMemberId,
          expectedToken: customerToken,
        ),
        isFalse,
      );

      final result = await http.runWithClient(
        () => AuthService().fetchPasswordStatus(
          expectedMemberId: adminMemberId,
          expectedToken: newAdminToken,
        ),
        () => MockClient((request) async {
          return jsonResponse(passwordStatusJson(intervalDays: 30));
        }),
      );

      expect(result.recommendedIntervalDays, 30);
    });

    // 8. 기존 JWT 로그아웃 요청으로 새로운 JWT 삭제 방지
    test('이전 JWT 로그아웃 요청으로 새로운 JWT를 삭제하지 않는다', () async {
      await markCustomerPasswordReLogin();

      await changeSavedSession(
        memberId: customerMemberId,
        token: newCustomerToken,
        role: 'CUSTOMER',
      );

      final before = await capturePreferences();

      final result = await AuthService().logoutIfSessionMatches(
        expectedMemberId: customerMemberId,
        expectedToken: customerToken,
      );

      expect(result, isFalse);

      expect(await capturePreferences(), equals(before));
    });

    // 9. 다른 회원의 인증정보 삭제 방지
    test('이전 회원 로그아웃 요청으로 다른 회원을 로그아웃하지 않는다', () async {
      await markCustomerPasswordReLogin();

      await changeSavedSession(
        memberId: adminMemberId,
        token: newAdminToken,
        role: 'ADMIN',
      );

      final before = await capturePreferences();

      final result = await AuthService().logoutIfSessionMatches(
        expectedMemberId: customerMemberId,
        expectedToken: customerToken,
      );

      expect(result, isFalse);

      expect(await capturePreferences(), equals(before));
    });

    // 10. 정상 재로그인 대상 인증정보 삭제
    test('재로그인 대상 로그아웃 후 인증정보 및 차단 상태 정리', () async {
      await markCustomerPasswordReLogin();

      final result = await AuthService().logoutIfSessionMatches(
        expectedMemberId: customerMemberId,
        expectedToken: customerToken,
      );

      expect(result, isTrue);

      final prefs = await SharedPreferences.getInstance();

      await prefs.reload();

      expect(prefs.getString('jwt_token'), isNull);
      expect(prefs.getString('member_id'), isNull);
      expect(prefs.getString('member_role'), isNull);
      expect(prefs.getString('member_name'), isNull);

      expect(
        AuthService().requiresPasswordReLogin(
          expectedMemberId: customerMemberId,
          expectedToken: customerToken,
        ),
        isFalse,
      );

      // 기존 앱 데이터 삭제 방지
      expect(
        prefs.getString('test_cart_data'),
        '[{"productId":116,"quantity":2}]',
      );

      expect(prefs.getBool('test_app_setting'), isTrue);
    });
  });

  // ==========================================
  // 153-15-6-4-5-7-6-7-5단계:
  // 잘못된 인증정보 및 요청값 사전 차단
  // ==========================================

  group('비밀번호 API 요청 전 인증정보 보호', () {
    final invalidSessions = <String, List<String>>{
      '빈 회원번호': ['', customerToken],
      '0 회원번호': ['0', customerToken],
      '음수 회원번호': ['-6', customerToken],
      '문자 회원번호': ['invalid', customerToken],
      '빈 JWT': [customerMemberId, ''],
      '공백 JWT': [customerMemberId, '   '],
      '잘못된 JWT': [customerMemberId, 'invalid-token'],
      '회원번호와 JWT 불일치': [customerMemberId, adminToken],
    };

    for (final entry in invalidSessions.entries) {
      // 비밀번호 변경 API 사전 차단
      test('${entry.key}: 비밀번호 변경 요청 차단', () async {
        int requestCount = 0;

        await expectLater(
          http.runWithClient(
            () => AuthService().changePassword(
              expectedMemberId: entry.value[0],
              expectedToken: entry.value[1],
              request: passwordRequest,
            ),
            () => MockClient((request) async {
              requestCount++;

              return jsonResponse(successResponseJson());
            }),
          ),
          throwsA(passwordError(PasswordErrorType.authenticationRequired)),
        );

        expect(requestCount, 0);
      });

      // 권장 상태 조회 API 사전 차단
      test('${entry.key}: 권장 상태 조회 요청 차단', () async {
        int requestCount = 0;

        await expectLater(
          http.runWithClient(
            () => AuthService().fetchPasswordStatus(
              expectedMemberId: entry.value[0],
              expectedToken: entry.value[1],
            ),
            () => MockClient((request) async {
              requestCount++;

              return jsonResponse(passwordStatusJson());
            }),
          ),
          throwsA(passwordError(PasswordErrorType.authenticationRequired)),
        );

        expect(requestCount, 0);
      });
    }

    // 빈 비밀번호 입력 사전 차단
    const invalidRequests = <String, PasswordChangeRequest>{
      '현재 비밀번호 누락': PasswordChangeRequest(
        currentPassword: '',
        newPassword: 'NewPassword456!',
        confirmPassword: 'NewPassword456!',
      ),

      '새로운 비밀번호 누락': PasswordChangeRequest(
        currentPassword: 'OldPassword123!',
        newPassword: '',
        confirmPassword: 'NewPassword456!',
      ),

      '확인 비밀번호 누락': PasswordChangeRequest(
        currentPassword: 'OldPassword123!',
        newPassword: 'NewPassword456!',
        confirmPassword: '',
      ),

      '현재 비밀번호 공백': PasswordChangeRequest(
        currentPassword: '   ',
        newPassword: 'NewPassword456!',
        confirmPassword: 'NewPassword456!',
      ),

      '새로운 비밀번호 공백': PasswordChangeRequest(
        currentPassword: 'OldPassword123!',
        newPassword: '   ',
        confirmPassword: 'NewPassword456!',
      ),

      '확인 비밀번호 공백': PasswordChangeRequest(
        currentPassword: 'OldPassword123!',
        newPassword: 'NewPassword456!',
        confirmPassword: '   ',
      ),
    };

    for (final entry in invalidRequests.entries) {
      test('${entry.key}: HTTP 요청 사전 차단', () async {
        int requestCount = 0;

        await expectLater(
          http.runWithClient(
            () => AuthService().changePassword(
              expectedMemberId: customerMemberId,
              expectedToken: customerToken,
              request: entry.value,
            ),
            () => MockClient((request) async {
              requestCount++;

              return jsonResponse(successResponseJson());
            }),
          ),
          throwsA(passwordError(PasswordErrorType.invalidRequest)),
        );

        expect(requestCount, 0);

        expect(
          AuthService().requiresPasswordReLogin(
            expectedMemberId: customerMemberId,
            expectedToken: customerToken,
          ),
          isFalse,
        );
      });
    }

    // 저장된 JWT와 요청 JWT 불일치
    test('현재 저장된 JWT와 다른 JWT의 변경 요청 차단', () async {
      int requestCount = 0;

      await expectLater(
        http.runWithClient(
          () => AuthService().changePassword(
            expectedMemberId: customerMemberId,
            expectedToken: newCustomerToken,
            request: passwordRequest,
          ),
          () => MockClient((request) async {
            requestCount++;

            return jsonResponse(successResponseJson());
          }),
        ),
        throwsA(passwordError(PasswordErrorType.sessionChanged)),
      );

      expect(requestCount, 0);
    });

    test('현재 저장된 JWT와 다른 JWT의 조회 요청 차단', () async {
      int requestCount = 0;

      await expectLater(
        http.runWithClient(
          () => AuthService().fetchPasswordStatus(
            expectedMemberId: customerMemberId,
            expectedToken: newCustomerToken,
          ),
          () => MockClient((request) async {
            requestCount++;

            return jsonResponse(passwordStatusJson());
          }),
        ),
        throwsA(passwordError(PasswordErrorType.sessionChanged)),
      );

      expect(requestCount, 0);
    });
  });

  // ==========================================
  // 153-15-6-4-5-7-6-7-6단계:
  // HTTP 요청 진행 중 로그인 세션 변경 보호
  // ==========================================

  group('비밀번호 API 응답 대기 중 세션 변경', () {
    final sessionChanges = <String, Future<void> Function()>{
      '동일 회원 새로운 JWT 로그인': () async {
        await changeSavedSession(
          memberId: customerMemberId,
          token: newCustomerToken,
          role: 'CUSTOMER',
        );
      },

      '다른 회원 로그인': () async {
        await changeSavedSession(
          memberId: adminMemberId,
          token: newAdminToken,
          role: 'ADMIN',
        );
      },

      '기존 인증정보 삭제': () async {
        final prefs = await SharedPreferences.getInstance();

        await prefs.remove('jwt_token');
        await prefs.remove('member_id');
        await prefs.remove('member_role');
        await prefs.remove('member_name');
      },
    };

    for (final entry in sessionChanges.entries) {
      for (final isChangeRequest in [true, false]) {
        final apiName = isChangeRequest ? '비밀번호 변경' : '권장 상태 조회';

        test('$apiName 응답 대기 중 ${entry.key} 보호', () async {
          int requestCount = 0;

          final requestStarted = Completer<void>();
          final pendingResponse = Completer<http.Response>();

          final authService = AuthService();

          final response = isChangeRequest
              ? jsonResponse(successResponseJson())
              : jsonResponse(passwordStatusJson());

          final operation = http.runWithClient(
            () async {
              if (isChangeRequest) {
                return await authService.changePassword(
                  expectedMemberId: customerMemberId,
                  expectedToken: customerToken,
                  request: passwordRequest,
                );
              }

              return await authService.fetchPasswordStatus(
                expectedMemberId: customerMemberId,
                expectedToken: customerToken,
              );
            },
            () => MockClient((request) {
              requestCount++;

              if (!requestStarted.isCompleted) {
                requestStarted.complete();
              }

              return pendingResponse.future;
            }),
          );

          final verification = expectLater(
            operation,
            throwsA(passwordError(PasswordErrorType.sessionChanged)),
          );

          try {
            await requestStarted.future.timeout(const Duration(seconds: 5));

            // 기존 HTTP 요청이 진행 중인 상태에서
            // 로그인 세션 변경
            await entry.value();

            final afterSessionChange = await capturePreferences();

            // 이전 세션의 서버 응답 도착
            pendingResponse.complete(response);

            await verification;

            expect(requestCount, 1);

            // 새로운 로그인 정보 및 앱 데이터 보호
            expect(await capturePreferences(), equals(afterSessionChange));

            expect(
              authService.requiresPasswordReLogin(
                expectedMemberId: customerMemberId,
                expectedToken: newCustomerToken,
              ),
              isFalse,
            );

            expect(
              authService.requiresPasswordReLogin(
                expectedMemberId: adminMemberId,
                expectedToken: newAdminToken,
              ),
              isFalse,
            );
          } finally {
            if (!pendingResponse.isCompleted) {
              pendingResponse.complete(response);
            }

            await verification;
          }
        });
      }
    }
  });

  // ==========================================
  // 153-15-6-4-5-7-6-8-1단계:
  // 비밀번호 변경 중복 요청 및 잠금 해제
  // ==========================================

  group('비밀번호 변경 중복 요청 보호', () {
    // 1. 서로 다른 AuthService 인스턴스에서도
    // 중복 요청 차단
    test('비밀번호 변경 진행 중 두 번째 요청 차단', () async {
      int requestCount = 0;

      final requestStarted = Completer<void>();
      final pendingResponse = Completer<http.Response>();

      final firstService = AuthService();
      final secondService = AuthService();

      final firstRequest = http.runWithClient(
        () => firstService.changePassword(
          expectedMemberId: customerMemberId,
          expectedToken: customerToken,
          request: passwordRequest,
        ),
        () => MockClient((request) {
          requestCount++;

          if (!requestStarted.isCompleted) {
            requestStarted.complete();
          }

          return pendingResponse.future;
        }),
      );

      final firstVerification = expectLater(
        firstRequest,
        completion(
          isA<PasswordChangeResponse>().having(
            (result) => result.isSuccess,
            'isSuccess',
            isTrue,
          ),
        ),
      );

      try {
        await requestStarted.future.timeout(const Duration(seconds: 5));

        await expectLater(
          http.runWithClient(
            () => secondService.changePassword(
              expectedMemberId: customerMemberId,
              expectedToken: customerToken,
              request: passwordRequest,
            ),
            () => MockClient((request) async {
              requestCount++;

              return jsonResponse(successResponseJson());
            }),
          ),
          throwsA(passwordError(PasswordErrorType.requestInProgress)),
        );

        expect(requestCount, 1);

        pendingResponse.complete(jsonResponse(successResponseJson()));

        await firstVerification;

        expect(requestCount, 1);
      } finally {
        if (!pendingResponse.isCompleted) {
          pendingResponse.complete(jsonResponse(successResponseJson()));
        }

        await firstVerification;
      }
    });

    // 2. 정상적인 입력 오류 이후 재시도 허용
    test('현재 비밀번호 불일치 후 수정하여 재시도 가능', () async {
      int requestCount = 0;

      final authService = AuthService();

      final firstResult = await http.runWithClient(
        () => authService.changePassword(
          expectedMemberId: customerMemberId,
          expectedToken: customerToken,
          request: passwordRequest,
        ),
        () => MockClient((request) async {
          requestCount++;

          return jsonResponse({
            'code': 'CURRENT_PASSWORD_INCORRECT',
            'message': '현재 비밀번호가 일치하지 않습니다.',
          }, statusCode: 400);
        }),
      );

      expect(
        firstResult.code,
        PasswordChangeResultCode.currentPasswordIncorrect,
      );

      const correctedRequest = PasswordChangeRequest(
        currentPassword: 'CorrectOldPassword123!',
        newPassword: 'NewPassword456!',
        confirmPassword: 'NewPassword456!',
      );

      final secondResult = await http.runWithClient(
        () => authService.changePassword(
          expectedMemberId: customerMemberId,
          expectedToken: customerToken,
          request: correctedRequest,
        ),
        () => MockClient((request) async {
          requestCount++;

          expect(jsonDecode(request.body), correctedRequest.toJson());

          return jsonResponse(successResponseJson());
        }),
      );

      expect(secondResult.isSuccess, isTrue);
      expect(requestCount, 2);
    });

    // 3. 변경 결과 불명확 이후 반복 요청 차단
    test('서버 오류 이후 기존 JWT의 반복 변경 요청 차단', () async {
      await expectChangeError(
        response: http.Response('Server error', 500),
        errorType: PasswordErrorType.changeResultUnknown,
        requiresReLogin: true,
      );

      int requestCount = 0;

      await expectLater(
        http.runWithClient(
          () => AuthService().changePassword(
            expectedMemberId: customerMemberId,
            expectedToken: customerToken,
            request: passwordRequest,
          ),
          () => MockClient((request) async {
            requestCount++;

            return jsonResponse(successResponseJson());
          }),
        ),
        throwsA(passwordError(PasswordErrorType.reLoginRequired)),
      );

      expect(requestCount, 0);
    });
  });
  // ==========================================
  // 153-15-6-4-5-7-6-8-2단계:
  // 비밀번호 API 통신 장애 보호
  //
  // 변경 API: 결과 불명확 시 재로그인 필요
  // 조회 API: 일반 통신 오류 시 기존 세션 유지
  // ==========================================

  group('비밀번호 API 통신 장애 보호', () {
    final simulatedErrors = <String, Exception Function()>{
      '타임아웃': () => TimeoutException('Simulated timeout'),

      '네트워크 연결 실패': () => http.ClientException('Simulated network error'),

      '예상하지 못한 예외': () => Exception('Simulated unexpected error'),
    };

    for (final entry in simulatedErrors.entries) {
      // 비밀번호 변경 API 통신 장애
      test('비밀번호 변경 중 ${entry.key} 보호', () async {
        int requestCount = 0;

        final authService = AuthService();
        final before = await capturePreferences();

        await expectLater(
          http.runWithClient(
            () => authService.changePassword(
              expectedMemberId: customerMemberId,
              expectedToken: customerToken,
              request: passwordRequest,
            ),
            () => MockClient((request) async {
              requestCount++;

              throw entry.value();
            }),
          ),
          throwsA(passwordError(PasswordErrorType.changeResultUnknown)),
        );

        expect(requestCount, 1);

        expect(
          authService.requiresPasswordReLogin(
            expectedMemberId: customerMemberId,
            expectedToken: customerToken,
          ),
          isTrue,
        );

        expect(await capturePreferences(), equals(before));
      });

      // 비밀번호 권장 상태 조회 API 통신 장애
      test('권장 상태 조회 중 ${entry.key} 보호', () async {
        int requestCount = 0;

        final authService = AuthService();
        final before = await capturePreferences();

        final simulatedError = entry.value();

        final expectedErrorType = simulatedError is TimeoutException
            ? PasswordErrorType.timeout
            : simulatedError is http.ClientException
            ? PasswordErrorType.networkError
            : PasswordErrorType.serverError;

        await expectLater(
          http.runWithClient(
            () => authService.fetchPasswordStatus(
              expectedMemberId: customerMemberId,
              expectedToken: customerToken,
            ),
            () => MockClient((request) async {
              requestCount++;

              throw simulatedError;
            }),
          ),
          throwsA(passwordError(expectedErrorType)),
        );

        expect(requestCount, 1);

        expect(
          authService.requiresPasswordReLogin(
            expectedMemberId: customerMemberId,
            expectedToken: customerToken,
          ),
          isFalse,
        );

        expect(await capturePreferences(), equals(before));
      });
    }

    // 실제 15초 요청 제한 시간 검증
    test('비밀번호 변경 실제 응답 제한 시간 초과 보호', () async {
      int requestCount = 0;

      final pendingResponse = Completer<http.Response>();
      final stopwatch = Stopwatch();

      final authService = AuthService();

      try {
        await expectLater(
          http.runWithClient(
            () => authService.changePassword(
              expectedMemberId: customerMemberId,
              expectedToken: customerToken,
              request: passwordRequest,
            ),
            () => MockClient((request) {
              requestCount++;

              stopwatch.start();

              return pendingResponse.future;
            }),
          ),
          throwsA(passwordError(PasswordErrorType.changeResultUnknown)),
        );

        stopwatch.stop();

        expect(requestCount, 1);

        expect(
          stopwatch.elapsed,
          greaterThanOrEqualTo(const Duration(seconds: 14)),
        );

        expect(
          authService.requiresPasswordReLogin(
            expectedMemberId: customerMemberId,
            expectedToken: customerToken,
          ),
          isTrue,
        );
      } finally {
        stopwatch.stop();

        if (!pendingResponse.isCompleted) {
          pendingResponse.complete(jsonResponse(successResponseJson()));
        }
      }
    });

    // 조회 통신 장애 이후 정상 조회 재시도 허용
    test('권장 상태 조회 통신 장애 이후 정상 재조회 가능', () async {
      final authService = AuthService();

      await expectLater(
        http.runWithClient(
          () => authService.fetchPasswordStatus(
            expectedMemberId: customerMemberId,
            expectedToken: customerToken,
          ),
          () => MockClient((request) async {
            throw http.ClientException('Simulated network error');
          }),
        ),
        throwsA(passwordError(PasswordErrorType.networkError)),
      );

      final result = await http.runWithClient(
        () => authService.fetchPasswordStatus(
          expectedMemberId: customerMemberId,
          expectedToken: customerToken,
        ),
        () => MockClient((request) async {
          return jsonResponse(passwordStatusJson());
        }),
      );

      expect(result.isNormal, isTrue);
    });
  });
  // ==========================================
  // 153-15-6-4-5-7-6-9-1단계:
  // 비밀번호 변경 전용 로그아웃 세션 보호
  //
  // 정상 세션 강제 로그아웃 방지
  // 동일 회원의 새로운 JWT 보호
  // 다른 회원의 로그인 정보 보호
  // ==========================================

  group('비밀번호 변경 전용 로그아웃 사전 보호', () {
    test('정상 로그인 세션의 비밀번호 전용 로그아웃 차단', () async {
      final cartProvider = CartProvider();
      addTearDown(cartProvider.dispose);

      final before = await capturePreferences();

      final result = await cartProvider.logoutForPasswordReLogin(
        expectedMemberId: customerMemberId,
        expectedToken: customerToken,
      );

      expect(result, isFalse);

      expect(await capturePreferences(), equals(before));
    });

    test('이전 JWT로 동일 회원의 새로운 세션 로그아웃 방지', () async {
      await markCustomerPasswordReLogin();

      await changeSavedSession(
        memberId: customerMemberId,
        token: newCustomerToken,
        role: 'CUSTOMER',
      );

      final cartProvider = CartProvider();
      addTearDown(cartProvider.dispose);

      final before = await capturePreferences();

      final result = await cartProvider.logoutForPasswordReLogin(
        expectedMemberId: customerMemberId,
        expectedToken: customerToken,
      );

      expect(result, isFalse);

      expect(await capturePreferences(), equals(before));
    });

    test('이전 회원의 재로그인 요청으로 다른 회원 로그아웃 방지', () async {
      await markCustomerPasswordReLogin();

      await changeSavedSession(
        memberId: adminMemberId,
        token: newAdminToken,
        role: 'ADMIN',
      );

      final cartProvider = CartProvider();
      addTearDown(cartProvider.dispose);

      final before = await capturePreferences();

      final result = await cartProvider.logoutForPasswordReLogin(
        expectedMemberId: customerMemberId,
        expectedToken: customerToken,
      );

      expect(result, isFalse);

      expect(await capturePreferences(), equals(before));
    });

    test('이미 삭제된 인증정보에 대한 재로그인 요청 차단', () async {
      await markCustomerPasswordReLogin();

      final prefs = await SharedPreferences.getInstance();

      await prefs.remove('jwt_token');
      await prefs.remove('member_id');
      await prefs.remove('member_role');
      await prefs.remove('member_name');

      final cartProvider = CartProvider();
      addTearDown(cartProvider.dispose);

      final before = await capturePreferences();

      final result = await cartProvider.logoutForPasswordReLogin(
        expectedMemberId: customerMemberId,
        expectedToken: customerToken,
      );

      expect(result, isFalse);

      expect(await capturePreferences(), equals(before));
    });

    test('회원번호만 지정한 로그아웃 요청 차단', () async {
      final cartProvider = CartProvider();
      addTearDown(cartProvider.dispose);

      final before = await capturePreferences();

      int callbackCount = 0;

      final result = await cartProvider.logoutWithCartSaved(
        expectedMemberId: customerMemberId,
        beforeLogout: (memberId, jwtToken) async {
          callbackCount++;
        },
      );

      expect(result, isFalse);
      expect(callbackCount, 0);

      expect(await capturePreferences(), equals(before));
    });

    test('JWT만 지정한 로그아웃 요청 차단', () async {
      final cartProvider = CartProvider();
      addTearDown(cartProvider.dispose);

      final before = await capturePreferences();

      int callbackCount = 0;

      final result = await cartProvider.logoutWithCartSaved(
        expectedToken: customerToken,
        beforeLogout: (memberId, jwtToken) async {
          callbackCount++;
        },
      );

      expect(result, isFalse);
      expect(callbackCount, 0);

      expect(await capturePreferences(), equals(before));
    });

    test('회원번호와 JWT가 불일치하는 로그아웃 요청 차단', () async {
      final cartProvider = CartProvider();
      addTearDown(cartProvider.dispose);

      final before = await capturePreferences();

      int callbackCount = 0;

      final result = await cartProvider.logoutWithCartSaved(
        expectedMemberId: customerMemberId,
        expectedToken: adminToken,
        beforeLogout: (memberId, jwtToken) async {
          callbackCount++;
        },
      );

      expect(result, isFalse);
      expect(callbackCount, 0);

      expect(await capturePreferences(), equals(before));
    });

    test('현재 저장된 JWT와 다른 로그아웃 대상 JWT 차단', () async {
      final cartProvider = CartProvider();
      addTearDown(cartProvider.dispose);

      final before = await capturePreferences();

      int callbackCount = 0;

      final result = await cartProvider.logoutWithCartSaved(
        expectedMemberId: customerMemberId,
        expectedToken: newCustomerToken,
        beforeLogout: (memberId, jwtToken) async {
          callbackCount++;
        },
      );

      expect(result, isFalse);
      expect(callbackCount, 0);

      expect(await capturePreferences(), equals(before));
    });
  });
  // ==========================================
  // 153-15-6-4-5-7-6-10-2단계:
  // 비밀번호 변경 후 FCM 공통 등록 조건 보호
  // ==========================================

  group('비밀번호 변경 후 FCM 등록 보호', () {
    test('정상 로그인 세션의 FCM 등록 조건 허용', () {
      expect(
        NotificationService.isFcmRegistrationAllowedForTesting(
          expectedMemberId: customerMemberId,
          expectedToken: customerToken,
        ),
        isTrue,
      );
    });

    test('비밀번호 변경 성공 후 기존 JWT의 FCM 등록 차단', () async {
      await markCustomerPasswordReLogin();

      expect(
        NotificationService.isFcmRegistrationAllowedForTesting(
          expectedMemberId: customerMemberId,
          expectedToken: customerToken,
        ),
        isFalse,
      );
    });

    test('동일 회원의 새로운 JWT에 대한 FCM 등록 조건 허용', () async {
      await markCustomerPasswordReLogin();

      await changeSavedSession(
        memberId: customerMemberId,
        token: newCustomerToken,
        role: 'CUSTOMER',
      );

      expect(
        NotificationService.isFcmRegistrationAllowedForTesting(
          expectedMemberId: customerMemberId,
          expectedToken: newCustomerToken,
        ),
        isTrue,
      );

      expect(
        NotificationService.isFcmRegistrationAllowedForTesting(
          expectedMemberId: customerMemberId,
          expectedToken: customerToken,
        ),
        isFalse,
      );
    });

    test('다른 회원의 정상 FCM 등록 조건 보호', () async {
      await markCustomerPasswordReLogin();

      await changeSavedSession(
        memberId: adminMemberId,
        token: newAdminToken,
        role: 'ADMIN',
      );

      expect(
        NotificationService.isFcmRegistrationAllowedForTesting(
          expectedMemberId: adminMemberId,
          expectedToken: newAdminToken,
        ),
        isTrue,
      );
    });

    test('비밀번호 변경 결과 불명확 시 기존 FCM 등록 차단', () async {
      await expectChangeError(
        response: http.Response('Server error', 500),
        errorType: PasswordErrorType.changeResultUnknown,
        requiresReLogin: true,
      );

      expect(
        NotificationService.isFcmRegistrationAllowedForTesting(
          expectedMemberId: customerMemberId,
          expectedToken: customerToken,
        ),
        isFalse,
      );
    });

    test('권장 상태 조회 HTTP 401 이후 기존 FCM 등록 차단', () async {
      await expectStatusError(
        response: http.Response('Unauthorized', 401),
        errorType: PasswordErrorType.authenticationRequired,
        requiresReLogin: true,
      );

      expect(
        NotificationService.isFcmRegistrationAllowedForTesting(
          expectedMemberId: customerMemberId,
          expectedToken: customerToken,
        ),
        isFalse,
      );
    });

    test('현재 비밀번호 불일치 이후 정상 FCM 등록 조건 유지', () async {
      final result = await http.runWithClient(
        () => AuthService().changePassword(
          expectedMemberId: customerMemberId,
          expectedToken: customerToken,
          request: passwordRequest,
        ),
        () => MockClient((request) async {
          return jsonResponse({
            'code': 'CURRENT_PASSWORD_INCORRECT',
            'message': '현재 비밀번호가 일치하지 않습니다.',
          }, statusCode: 400);
        }),
      );

      expect(result.isSuccess, isFalse);

      expect(
        NotificationService.isFcmRegistrationAllowedForTesting(
          expectedMemberId: customerMemberId,
          expectedToken: customerToken,
        ),
        isTrue,
      );
    });

    test('HTTP 429 요청 제한 이후 정상 FCM 등록 조건 유지', () async {
      await expectChangeError(
        response: http.Response('Too many requests', 429),
        errorType: PasswordErrorType.tooManyRequests,
        requiresReLogin: false,
      );

      expect(
        NotificationService.isFcmRegistrationAllowedForTesting(
          expectedMemberId: customerMemberId,
          expectedToken: customerToken,
        ),
        isTrue,
      );
    });
  });
}
