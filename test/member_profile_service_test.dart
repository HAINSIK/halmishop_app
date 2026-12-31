import 'dart:convert';
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:halmishop_app/services/auth_service.dart';
import 'package:halmishop_app/services/api_config.dart';

// ==========================================
// 153-15-6-4-4-10-4-3단계:
// 내 정보 조회 AuthService 자동화 테스트
//
// 실제 서버 통신 없음
// 가상 HTTP Client 사용
// 가상 SharedPreferences 사용
// 기존 인증정보 변경 방지
// ==========================================

const customerMemberId = '6';
const adminMemberId = '5';

// 테스트 전용 JWT 생성
String createTestToken(
  String memberId, {
  String role = 'CUSTOMER',
  String sessionId = 'session-1',
}) {
  final header = base64Url
      .encode(utf8.encode(jsonEncode({'alg': 'HS256', 'typ': 'JWT'})))
      .replaceAll('=', '');

  final payload = base64Url
      .encode(
        utf8.encode(
          jsonEncode({'sub': memberId, 'role': role, 'jti': sessionId}),
        ),
      )
      .replaceAll('=', '');

  return '$header.$payload.test-signature';
}

final customerToken = createTestToken(customerMemberId);

final adminToken = createTestToken(adminMemberId, role: 'ADMIN');

// 테스트용 로그인 정보 저장
void setSavedSession({
  String memberId = customerMemberId,
  String? token,
  String role = 'CUSTOMER',
  String name = '테스트손님',
}) {
  SharedPreferences.setMockInitialValues({
    'member_id': memberId,
    'jwt_token': token ?? customerToken,
    'member_role': role,
    'member_name': name,
  });
}

// 정상 고객 회원정보 JSON
Map<String, dynamic> customerProfileJson() {
  return {'memberId': 6, 'name': '테스트손님', 'phoneNumber': '01000000002'};
}

// 정상 관리자 회원정보 JSON
Map<String, dynamic> adminProfileJson() {
  return {'memberId': 5, 'name': '테스트관리자', 'phoneNumber': '01000000001'};
}

// UTF-8 JSON 응답 생성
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

// ==========================================
// 153-15-6-4-4-10-4-4단계:
// 회원정보 조회 예외 유형 검증
// ==========================================
Matcher profileError(MemberProfileErrorType type) {
  return isA<MemberProfileException>().having(
    (error) => error.type,
    'type',
    type,
  );
}

// ==========================================
// 153-15-6-4-4-10-4-5단계:
// 지정된 HTTP 응답을 이용한 회원정보 조회
// ==========================================
Future<void> expectProfileResponseError({
  required http.Response response,
  required MemberProfileErrorType errorType,
}) async {
  int requestCount = 0;

  await expectLater(
    http.runWithClient(
      () => AuthService().fetchMemberProfile(
        expectedMemberId: customerMemberId,
        expectedToken: customerToken,
      ),
      () => MockClient((request) async {
        requestCount++;

        return response;
      }),
    ),
    throwsA(profileError(errorType)),
  );

  expect(requestCount, 1);
}

// ==========================================
// 153-15-6-4-4-10-4-8단계:
// 기존 로컬 저장정보 스냅샷
// ==========================================
Future<Map<String, Object?>> capturePreferencesSnapshot() async {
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
// 153-15-6-4-4-10-5-1단계:
// 회원정보 조회 중 세션 변경 보호 공통 검증
// ==========================================
Future<void> expectProfileSessionChangeDuringRequest({
  required Future<void> Function() changeSession,
}) async {
  int requestCount = 0;

  final requestStarted = Completer<void>();

  final pendingResponse = Completer<http.Response>();

  final profileFuture = http.runWithClient(
    () => AuthService().fetchMemberProfile(
      expectedMemberId: customerMemberId,
      expectedToken: customerToken,
    ),
    () => MockClient((request) {
      requestCount++;

      if (!requestStarted.isCompleted) {
        requestStarted.complete();
      }

      return pendingResponse.future;
    }),
  );

  // 비동기 예외를 미리 검증하도록 등록
  final verification = expectLater(
    profileFuture,
    throwsA(profileError(MemberProfileErrorType.sessionChanged)),
  );

  try {
    // 실제 가상 HTTP 요청이 시작될 때까지 대기
    await requestStarted.future.timeout(const Duration(seconds: 5));

    expect(requestCount, 1);

    // 서버 응답 대기 중 로그인 정보 변경
    await changeSession();

    // 변경된 로그인 정보 보존 확인용
    final afterSessionChange = await capturePreferencesSnapshot();

    // 이전 고객의 정상 회원정보 응답 반환
    pendingResponse.complete(jsonResponse(customerProfileJson()));

    // 이전 회원정보가 반환되지 않아야 함
    await verification;

    final afterResponse = await capturePreferencesSnapshot();

    // 변경된 로그인 정보가 유지되어야 함
    expect(afterResponse, equals(afterSessionChange));

    expect(requestCount, 1);
  } finally {
    if (!pendingResponse.isCompleted) {
      pendingResponse.complete(jsonResponse(customerProfileJson()));
    }

    await verification;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    // 테스트 간 인증 작업 대기열 분리
    AuthService.resetAuthOperationQueueForTesting();

    // 기본 고객 로그인 상태 구성
    setSavedSession();
  });

  tearDown(() {
    SharedPreferences.setMockInitialValues({});

    AuthService.resetAuthOperationQueueForTesting();
  });

  // ==========================================
  // 1. 정상 회원정보 조회
  // ==========================================

  group('내 정보 조회 정상 API 요청', () {
    // 테스트 01: 일반 고객 회원정보 조회
    test('01 일반 고객 회원정보 정상 조회', () async {
      int requestCount = 0;

      final profile = await http.runWithClient(
        () => AuthService().fetchMemberProfile(
          expectedMemberId: customerMemberId,
          expectedToken: customerToken,
        ),
        () => MockClient((request) async {
          requestCount++;

          return jsonResponse(customerProfileJson());
        }),
      );

      expect(requestCount, 1);
      expect(profile.memberId, 6);
      expect(profile.name, '테스트손님');
      expect(profile.phoneNumber, '01000000002');
    });

    // 테스트 02: 관리자 회원정보 조회
    test('02 관리자 회원정보 정상 조회', () async {
      setSavedSession(
        memberId: adminMemberId,
        token: adminToken,
        role: 'ADMIN',
        name: '테스트관리자',
      );

      int requestCount = 0;

      final profile = await http.runWithClient(
        () => AuthService().fetchMemberProfile(
          expectedMemberId: adminMemberId,
          expectedToken: adminToken,
        ),
        () => MockClient((request) async {
          requestCount++;

          return jsonResponse(adminProfileJson());
        }),
      );

      expect(requestCount, 1);
      expect(profile.memberId, 5);
      expect(profile.name, '테스트관리자');
      expect(profile.phoneNumber, '01000000001');
    });

    // 테스트 03: HTTP 요청 주소 및 인증 헤더
    test('03 GET 요청 주소 및 JWT 헤더 검증', () async {
      http.Request? capturedRequest;

      final profile = await http.runWithClient(
        () => AuthService().fetchMemberProfile(
          expectedMemberId: customerMemberId,
          expectedToken: customerToken,
        ),
        () => MockClient((request) async {
          capturedRequest = request;

          return jsonResponse(customerProfileJson());
        }),
      );

      expect(profile.memberId, 6);
      expect(capturedRequest, isNotNull);

      final request = capturedRequest!;

      expect(request.method, 'GET');

      expect(request.url.toString(), '${ApiConfig.baseUrl}/api/members/me');

      expect(request.headers['authorization'], 'Bearer $customerToken');

      expect(request.headers['accept'], 'application/json');

      // 다른 회원번호를 요청 조건으로 전달하지 않음
      expect(request.url.queryParameters, isEmpty);

      // GET 요청에 개인정보 Body를 전달하지 않음
      expect(request.body, isEmpty);
    });
  });

  // ==========================================
  // 2. 잘못된 인증정보 사전 차단
  // 153-15-6-4-4-10-4-4단계
  // ==========================================

  group('내 정보 조회 인증정보 사전 차단', () {
    late int requestCount;

    setUp(() {
      requestCount = 0;
    });

    // 서버 요청 차단 및 예외 유형 공통 검증
    Future<void> expectBlockedRequest({
      required String memberId,
      required String token,
      required MemberProfileErrorType errorType,
    }) async {
      await expectLater(
        http.runWithClient(
          () => AuthService().fetchMemberProfile(
            expectedMemberId: memberId,
            expectedToken: token,
          ),
          () => MockClient((request) async {
            requestCount++;

            return jsonResponse(customerProfileJson());
          }),
        ),
        throwsA(profileError(errorType)),
      );

      // 잘못된 인증정보로 서버 요청하지 않아야 함
      expect(requestCount, 0);
    }

    test('04 빈 회원번호 요청 차단', () async {
      await expectBlockedRequest(
        memberId: '',
        token: customerToken,
        errorType: MemberProfileErrorType.authenticationRequired,
      );
    });

    test('05 잘못된 회원번호 형식 차단', () async {
      for (final memberId in ['0', '-1', '06', 'abc', '6.5', ' 6', '6 ']) {
        await expectBlockedRequest(
          memberId: memberId,
          token: createTestToken(memberId),
          errorType: MemberProfileErrorType.authenticationRequired,
        );
      }
    });

    test('06 빈 JWT 요청 차단', () async {
      await expectBlockedRequest(
        memberId: customerMemberId,
        token: '',
        errorType: MemberProfileErrorType.authenticationRequired,
      );
    });

    test('07 공백 JWT 요청 차단', () async {
      await expectBlockedRequest(
        memberId: customerMemberId,
        token: '   ',
        errorType: MemberProfileErrorType.authenticationRequired,
      );
    });

    test('08 잘못된 JWT 구조 차단', () async {
      for (final token in [
        'INVALID_TOKEN',
        'header.payload',
        'header.%%%.signature',
      ]) {
        await expectBlockedRequest(
          memberId: customerMemberId,
          token: token,
          errorType: MemberProfileErrorType.authenticationRequired,
        );
      }
    });

    test('09 JWT 내부 회원번호 불일치 차단', () async {
      await expectBlockedRequest(
        memberId: customerMemberId,
        token: adminToken,
        errorType: MemberProfileErrorType.authenticationRequired,
      );
    });

    test('10 저장된 회원번호 불일치 차단', () async {
      setSavedSession(memberId: adminMemberId, token: customerToken);

      await expectBlockedRequest(
        memberId: customerMemberId,
        token: customerToken,
        errorType: MemberProfileErrorType.sessionChanged,
      );
    });

    test('11 저장된 JWT 불일치 차단', () async {
      final refreshedToken = createTestToken(
        customerMemberId,
        sessionId: 'session-2',
      );

      setSavedSession(token: refreshedToken);

      await expectBlockedRequest(
        memberId: customerMemberId,
        token: customerToken,
        errorType: MemberProfileErrorType.sessionChanged,
      );
    });

    test('12 요청 전 로그아웃 상태 차단', () async {
      SharedPreferences.setMockInitialValues({});

      await expectBlockedRequest(
        memberId: customerMemberId,
        token: customerToken,
        errorType: MemberProfileErrorType.sessionChanged,
      );
    });

    test('13 저장된 JWT 누락 차단', () async {
      final prefs = await SharedPreferences.getInstance();

      await prefs.remove('jwt_token');

      await expectBlockedRequest(
        memberId: customerMemberId,
        token: customerToken,
        errorType: MemberProfileErrorType.sessionChanged,
      );
    });

    test('14 저장된 회원번호 누락 차단', () async {
      final prefs = await SharedPreferences.getInstance();

      await prefs.remove('member_id');

      await expectBlockedRequest(
        memberId: customerMemberId,
        token: customerToken,
        errorType: MemberProfileErrorType.sessionChanged,
      );
    });
  });

  // ==========================================
  // 3. HTTP 응답 상태별 오류 처리
  // 153-15-6-4-4-10-4-5단계
  // ==========================================

  group('내 정보 조회 HTTP 오류 보호', () {
    test('15 HTTP 401 인증 오류', () async {
      await expectProfileResponseError(
        response: jsonResponse({'message': '로그인이 필요합니다.'}, statusCode: 401),
        errorType: MemberProfileErrorType.authenticationRequired,
      );
    });

    test('16 HTTP 403 접근 권한 오류', () async {
      await expectProfileResponseError(
        response: jsonResponse({'message': '접근 권한이 없습니다.'}, statusCode: 403),
        errorType: MemberProfileErrorType.accessDenied,
      );
    });

    test('17 HTTP 500 서버 오류', () async {
      await expectProfileResponseError(
        response: jsonResponse({
          'message': '회원정보를 확인할 수 없습니다.',
        }, statusCode: 500),
        errorType: MemberProfileErrorType.serverError,
      );
    });

    test('18 기타 비정상 HTTP 상태 보호', () async {
      for (final statusCode in [400, 404, 409, 429, 502, 503]) {
        await expectProfileResponseError(
          response: jsonResponse({'message': '조회 실패'}, statusCode: statusCode),
          errorType: MemberProfileErrorType.serverError,
        );
      }
    });

    test('19 HTTP 200 이외 성공 상태 차단', () async {
      for (final statusCode in [201, 202, 204]) {
        await expectProfileResponseError(
          response: jsonResponse(customerProfileJson(), statusCode: statusCode),
          errorType: MemberProfileErrorType.serverError,
        );
      }
    });
  });

  // ==========================================
  // 4. 잘못된 서버 응답 보호
  // 153-15-6-4-4-10-4-6단계
  // ==========================================

  group('내 정보 조회 서버 응답 보호', () {
    test('20 잘못된 JSON 응답 차단', () async {
      await expectProfileResponseError(
        response: http.Response('{INVALID_JSON', 200),
        errorType: MemberProfileErrorType.invalidResponse,
      );
    });

    test('21 JSON 객체가 아닌 응답 차단', () async {
      for (final body in <Object?>[[], null, 'INVALID_RESPONSE', 123, true]) {
        await expectProfileResponseError(
          response: jsonResponse(body),
          errorType: MemberProfileErrorType.invalidResponse,
        );
      }
    });

    test('22 잘못된 UTF-8 응답 차단', () async {
      await expectProfileResponseError(
        response: http.Response.bytes([0xFF, 0xFE, 0xFF], 200),
        errorType: MemberProfileErrorType.invalidResponse,
      );
    });

    test('23 빈 회원정보 응답 차단', () async {
      await expectProfileResponseError(
        response: jsonResponse({}),
        errorType: MemberProfileErrorType.invalidResponse,
      );
    });

    test('24 필수 회원정보 누락 차단', () async {
      for (final field in ['memberId', 'name', 'phoneNumber']) {
        final body = customerProfileJson();

        body.remove(field);

        await expectProfileResponseError(
          response: jsonResponse(body),
          errorType: MemberProfileErrorType.invalidResponse,
        );
      }
    });

    test('25 잘못된 회원번호 응답 차단', () async {
      for (final memberId in <Object?>[null, 0, -1, '6', 6.5, true]) {
        final body = customerProfileJson();

        body['memberId'] = memberId;

        await expectProfileResponseError(
          response: jsonResponse(body),
          errorType: MemberProfileErrorType.invalidResponse,
        );
      }
    });

    test('26 잘못된 회원 이름 응답 차단', () async {
      for (final name in <Object?>[null, '', '   ', 123, true]) {
        final body = customerProfileJson();

        body['name'] = name;

        await expectProfileResponseError(
          response: jsonResponse(body),
          errorType: MemberProfileErrorType.invalidResponse,
        );
      }
    });

    test('27 잘못된 휴대폰 번호 응답 차단', () async {
      for (final phoneNumber in <Object?>[null, '', '   ', 123, true]) {
        final body = customerProfileJson();

        body['phoneNumber'] = phoneNumber;

        await expectProfileResponseError(
          response: jsonResponse(body),
          errorType: MemberProfileErrorType.invalidResponse,
        );
      }
    });

    test('28 고객 조회 시 다른 관리자 정보 차단', () async {
      await expectProfileResponseError(
        response: jsonResponse(adminProfileJson()),
        errorType: MemberProfileErrorType.memberMismatch,
      );
    });

    test('29 관리자 조회 시 다른 고객 정보 차단', () async {
      setSavedSession(
        memberId: adminMemberId,
        token: adminToken,
        role: 'ADMIN',
        name: '테스트관리자',
      );

      int requestCount = 0;

      await expectLater(
        http.runWithClient(
          () => AuthService().fetchMemberProfile(
            expectedMemberId: adminMemberId,
            expectedToken: adminToken,
          ),
          () => MockClient((request) async {
            requestCount++;

            return jsonResponse(customerProfileJson());
          }),
        ),
        throwsA(profileError(MemberProfileErrorType.memberMismatch)),
      );

      expect(requestCount, 1);
    });
  });

  // ==========================================
  // 5. 네트워크 및 타임아웃 보호
  // 153-15-6-4-4-10-4-7단계
  // ==========================================

  group('내 정보 조회 통신 실패 보호', () {
    test('30 네트워크 연결 실패 보호', () async {
      int requestCount = 0;

      await expectLater(
        http.runWithClient(
          () => AuthService().fetchMemberProfile(
            expectedMemberId: customerMemberId,
            expectedToken: customerToken,
          ),
          () => MockClient((request) async {
            requestCount++;

            throw http.ClientException(
              'Simulated network connection failure',
              request.url,
            );
          }),
        ),
        throwsA(profileError(MemberProfileErrorType.networkError)),
      );

      expect(requestCount, 1);
    });

    test('31 TimeoutException 오류 변환', () async {
      int requestCount = 0;

      await expectLater(
        http.runWithClient(
          () => AuthService().fetchMemberProfile(
            expectedMemberId: customerMemberId,
            expectedToken: customerToken,
          ),
          () => MockClient((request) async {
            requestCount++;

            throw TimeoutException('Simulated request timeout');
          }),
        ),
        throwsA(profileError(MemberProfileErrorType.timeout)),
      );

      expect(requestCount, 1);
    });

    test('32 실제 요청 제한 시간 15초 초과 보호', () async {
      int requestCount = 0;

      final pendingResponse = Completer<http.Response>();

      final stopwatch = Stopwatch();

      try {
        await expectLater(
          http.runWithClient(
            () => AuthService().fetchMemberProfile(
              expectedMemberId: customerMemberId,
              expectedToken: customerToken,
            ),
            () => MockClient((request) {
              requestCount++;

              stopwatch.start();

              return pendingResponse.future;
            }),
          ),
          throwsA(profileError(MemberProfileErrorType.timeout)),
        );

        stopwatch.stop();

        expect(requestCount, 1);

        expect(
          stopwatch.elapsed,
          greaterThanOrEqualTo(const Duration(seconds: 14)),
        );

        expect(stopwatch.elapsed, lessThan(const Duration(seconds: 20)));
      } finally {
        stopwatch.stop();

        if (!pendingResponse.isCompleted) {
          pendingResponse.complete(jsonResponse(customerProfileJson()));
        }
      }
    });

    test('33 예상하지 못한 통신 예외 보호', () async {
      int requestCount = 0;

      await expectLater(
        http.runWithClient(
          () => AuthService().fetchMemberProfile(
            expectedMemberId: customerMemberId,
            expectedToken: customerToken,
          ),
          () => MockClient((request) async {
            requestCount++;

            throw StateError('Simulated unexpected error');
          }),
        ),
        throwsA(profileError(MemberProfileErrorType.serverError)),
      );

      expect(requestCount, 1);
    });
  });

  // ==========================================
  // 6. 기존 인증정보 및 개인정보 저장 보호
  // 153-15-6-4-4-10-4-8단계
  // ==========================================

  group('내 정보 조회 로컬 저장정보 보호', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({
        'member_id': customerMemberId,
        'jwt_token': customerToken,
        'member_role': 'CUSTOMER',
        'member_name': '기존 저장 회원이름',

        // 기존 앱 저장정보 보호 확인용 가상 데이터
        'test_cart_data': '[{"productId":116,"quantity":2}]',
        'test_app_setting': true,
        'test_saved_items': ['item1', 'item2'],
      });
    });

    test('34 정상 조회 후 기존 저장정보 유지', () async {
      final before = await capturePreferencesSnapshot();

      final profile = await http.runWithClient(
        () => AuthService().fetchMemberProfile(
          expectedMemberId: customerMemberId,
          expectedToken: customerToken,
        ),
        () => MockClient((request) async {
          return jsonResponse(customerProfileJson());
        }),
      );

      expect(profile.memberId, 6);
      expect(profile.name, '테스트손님');
      expect(profile.phoneNumber, '01000000002');

      final after = await capturePreferencesSnapshot();

      expect(after, equals(before));
    });

    test('35 조회한 개인정보를 로컬에 저장하지 않음', () async {
      final before = await capturePreferencesSnapshot();

      final body = customerProfileJson();

      body['name'] = '서버에서 변경된 회원이름';
      body['phoneNumber'] = '01012345678';

      final profile = await http.runWithClient(
        () => AuthService().fetchMemberProfile(
          expectedMemberId: customerMemberId,
          expectedToken: customerToken,
        ),
        () => MockClient((request) async {
          return jsonResponse(body);
        }),
      );

      expect(profile.name, '서버에서 변경된 회원이름');
      expect(profile.phoneNumber, '01012345678');

      final after = await capturePreferencesSnapshot();

      // 서버에서 조회한 이름으로 기존 인증정보를
      // 임의 변경하지 않아야 함
      expect(after['member_name'], '기존 저장 회원이름');

      // 신규 개인정보 저장 키가 없어야 함
      expect(after.keys, unorderedEquals(before.keys));

      // 기존 저장정보 전체 유지
      expect(after, equals(before));
    });

    test('36 HTTP 인증 오류 후 기존 로그인 정보 유지', () async {
      final before = await capturePreferencesSnapshot();

      await expectProfileResponseError(
        response: jsonResponse({'message': '로그인이 필요합니다.'}, statusCode: 401),
        errorType: MemberProfileErrorType.authenticationRequired,
      );

      final after = await capturePreferencesSnapshot();

      expect(after, equals(before));
    });

    test('37 HTTP 접근 권한 오류 후 저장정보 유지', () async {
      final before = await capturePreferencesSnapshot();

      await expectProfileResponseError(
        response: jsonResponse({'message': '접근 권한이 없습니다.'}, statusCode: 403),
        errorType: MemberProfileErrorType.accessDenied,
      );

      final after = await capturePreferencesSnapshot();

      expect(after, equals(before));
    });

    test('38 서버 오류 후 기존 저장정보 유지', () async {
      final before = await capturePreferencesSnapshot();

      await expectProfileResponseError(
        response: jsonResponse({'message': '서버 오류'}, statusCode: 500),
        errorType: MemberProfileErrorType.serverError,
      );

      final after = await capturePreferencesSnapshot();

      expect(after, equals(before));
    });

    test('39 잘못된 응답 후 기존 저장정보 유지', () async {
      final before = await capturePreferencesSnapshot();

      await expectProfileResponseError(
        response: http.Response('{INVALID_JSON', 200),
        errorType: MemberProfileErrorType.invalidResponse,
      );

      final after = await capturePreferencesSnapshot();

      expect(after, equals(before));
    });

    test('40 다른 회원정보 응답 후 기존 저장정보 유지', () async {
      final before = await capturePreferencesSnapshot();

      await expectProfileResponseError(
        response: jsonResponse(adminProfileJson()),
        errorType: MemberProfileErrorType.memberMismatch,
      );

      final after = await capturePreferencesSnapshot();

      expect(after, equals(before));
    });

    test('41 네트워크 오류 후 기존 저장정보 유지', () async {
      final before = await capturePreferencesSnapshot();

      await expectLater(
        http.runWithClient(
          () => AuthService().fetchMemberProfile(
            expectedMemberId: customerMemberId,
            expectedToken: customerToken,
          ),
          () => MockClient((request) async {
            throw http.ClientException(
              'Simulated network failure',
              request.url,
            );
          }),
        ),
        throwsA(profileError(MemberProfileErrorType.networkError)),
      );

      final after = await capturePreferencesSnapshot();

      expect(after, equals(before));
    });

    test('42 타임아웃 오류 후 기존 저장정보 유지', () async {
      final before = await capturePreferencesSnapshot();

      await expectLater(
        http.runWithClient(
          () => AuthService().fetchMemberProfile(
            expectedMemberId: customerMemberId,
            expectedToken: customerToken,
          ),
          () => MockClient((request) async {
            throw TimeoutException('Simulated timeout');
          }),
        ),
        throwsA(profileError(MemberProfileErrorType.timeout)),
      );

      final after = await capturePreferencesSnapshot();

      expect(after, equals(before));
    });
  });

  // ==========================================
  // 7. 통신 중 세션 변경 보호
  // 153-15-6-4-4-10-5-1단계
  // ==========================================

  group('내 정보 조회 통신 중 세션 변경 보호', () {
    test('43 통신 중 로그아웃 시 이전 회원정보 차단', () async {
      await expectProfileSessionChangeDuringRequest(
        changeSession: () async {
          final prefs = await SharedPreferences.getInstance();

          await prefs.remove('jwt_token');
          await prefs.remove('member_id');
          await prefs.remove('member_role');
          await prefs.remove('member_name');
        },
      );

      final after = await capturePreferencesSnapshot();

      expect(after.containsKey('jwt_token'), isFalse);
      expect(after.containsKey('member_id'), isFalse);
      expect(after.containsKey('member_role'), isFalse);
      expect(after.containsKey('member_name'), isFalse);
    });

    test('44 통신 중 다른 계정 로그인 시 이전 정보 차단', () async {
      await expectProfileSessionChangeDuringRequest(
        changeSession: () async {
          final prefs = await SharedPreferences.getInstance();

          await prefs.setString('member_id', adminMemberId);

          await prefs.setString('member_role', 'ADMIN');

          await prefs.setString('member_name', '테스트관리자');

          await prefs.setString('jwt_token', adminToken);
        },
      );

      final after = await capturePreferencesSnapshot();

      expect(after['member_id'], adminMemberId);
      expect(after['jwt_token'], adminToken);
      expect(after['member_role'], 'ADMIN');
      expect(after['member_name'], '테스트관리자');
    });

    test('45 통신 중 동일 계정 JWT 변경 시 이전 응답 차단', () async {
      final refreshedToken = createTestToken(
        customerMemberId,
        sessionId: 'session-2',
      );

      await expectProfileSessionChangeDuringRequest(
        changeSession: () async {
          final prefs = await SharedPreferences.getInstance();

          await prefs.setString('jwt_token', refreshedToken);
        },
      );

      final after = await capturePreferencesSnapshot();

      expect(after['member_id'], customerMemberId);
      expect(after['jwt_token'], refreshedToken);
      expect(after['member_role'], 'CUSTOMER');
    });

    test('46 통신 중 저장된 회원번호 변경 시 응답 차단', () async {
      await expectProfileSessionChangeDuringRequest(
        changeSession: () async {
          final prefs = await SharedPreferences.getInstance();

          await prefs.setString('member_id', adminMemberId);
        },
      );

      final after = await capturePreferencesSnapshot();

      expect(after['member_id'], adminMemberId);
      expect(after['jwt_token'], customerToken);
    });
  });

  // ==========================================
  // 8. 실제 로그아웃 및 인증 작업 대기열 보호
  // 153-15-6-4-4-10-5-3단계
  // ==========================================

  group('내 정보 조회 인증 작업 대기열 보호', () {
    test('47 회원정보 조회 중 실제 로그아웃 실행', () async {
      final authService = AuthService();

      final prefs = await SharedPreferences.getInstance();

      // 기존 앱 저장정보 보호 확인용 가상 데이터
      await prefs.setString('test_cart_data', 'saved-cart-data');

      await expectProfileSessionChangeDuringRequest(
        changeSession: () async {
          final loggedOut = await authService
              .logoutIfSessionMatches(
                expectedMemberId: customerMemberId,
                expectedToken: customerToken,
              )
              .timeout(const Duration(seconds: 5));

          expect(loggedOut, isTrue);
        },
      );

      final after = await capturePreferencesSnapshot();

      expect(after.containsKey('jwt_token'), isFalse);
      expect(after.containsKey('member_id'), isFalse);
      expect(after.containsKey('member_role'), isFalse);
      expect(after.containsKey('member_name'), isFalse);

      // 인증정보 이외 기존 저장정보 유지
      expect(after['test_cart_data'], 'saved-cart-data');
    });

    test('48 서버 응답 대기 중 인증 작업 대기열 정상 처리', () async {
      final authService = AuthService();

      final requestStarted = Completer<void>();
      final pendingResponse = Completer<http.Response>();

      int requestCount = 0;
      bool profileFinished = false;

      final profileFuture = http
          .runWithClient(
            () => authService.fetchMemberProfile(
              expectedMemberId: customerMemberId,
              expectedToken: customerToken,
            ),
            () => MockClient((request) {
              requestCount++;

              if (!requestStarted.isCompleted) {
                requestStarted.complete();
              }

              return pendingResponse.future;
            }),
          )
          .whenComplete(() {
            profileFinished = true;
          });

      final verification = expectLater(
        profileFuture,
        throwsA(profileError(MemberProfileErrorType.sessionChanged)),
      );

      try {
        await requestStarted.future.timeout(const Duration(seconds: 5));

        expect(requestCount, 1);
        expect(profileFinished, isFalse);
        expect(pendingResponse.isCompleted, isFalse);

        // HTTP 응답이 오지 않아도 로그아웃이 완료되어야 함
        final loggedOut = await authService
            .logoutIfSessionMatches(
              expectedMemberId: customerMemberId,
              expectedToken: customerToken,
            )
            .timeout(const Duration(seconds: 5));

        expect(loggedOut, isTrue);

        // 로그아웃 완료 시점에도 HTTP 응답은 대기 중
        expect(pendingResponse.isCompleted, isFalse);
        expect(profileFinished, isFalse);

        final afterLogout = await capturePreferencesSnapshot();

        expect(afterLogout.containsKey('jwt_token'), isFalse);
        expect(afterLogout.containsKey('member_id'), isFalse);

        // 로그아웃 완료 후 이전 서버 응답 반환
        pendingResponse.complete(jsonResponse(customerProfileJson()));

        await verification;

        expect(profileFinished, isTrue);
        expect(requestCount, 1);

        final afterResponse = await capturePreferencesSnapshot();

        expect(afterResponse, equals(afterLogout));
      } finally {
        if (!pendingResponse.isCompleted) {
          pendingResponse.complete(jsonResponse(customerProfileJson()));
        }

        await verification;
      }
    });

    test('49 로그아웃 이후 이전 인증정보 재사용 차단', () async {
      final authService = AuthService();

      final loggedOut = await authService.logoutIfSessionMatches(
        expectedMemberId: customerMemberId,
        expectedToken: customerToken,
      );

      expect(loggedOut, isTrue);

      final before = await capturePreferencesSnapshot();

      int requestCount = 0;

      await expectLater(
        http.runWithClient(
          () => authService.fetchMemberProfile(
            expectedMemberId: customerMemberId,
            expectedToken: customerToken,
          ),
          () => MockClient((request) async {
            requestCount++;

            return jsonResponse(customerProfileJson());
          }),
        ),
        throwsA(profileError(MemberProfileErrorType.sessionChanged)),
      );

      // 로그아웃된 인증정보로 서버에 요청하지 않음
      expect(requestCount, 0);

      final after = await capturePreferencesSnapshot();

      expect(after, equals(before));
      expect(after.containsKey('jwt_token'), isFalse);
      expect(after.containsKey('member_id'), isFalse);
    });

    test('50 새로운 로그인 정보에 대한 이전 로그아웃 차단', () async {
      final authService = AuthService();

      // 다른 관리자 계정으로 변경된 상황
      setSavedSession(
        memberId: adminMemberId,
        token: adminToken,
        role: 'ADMIN',
        name: '테스트관리자',
      );

      final before = await capturePreferencesSnapshot();

      // 이전 고객 세션으로 뒤늦게 로그아웃 요청
      final loggedOut = await authService.logoutIfSessionMatches(
        expectedMemberId: customerMemberId,
        expectedToken: customerToken,
      );

      expect(loggedOut, isFalse);

      final after = await capturePreferencesSnapshot();

      // 현재 관리자 로그인 정보가 제거되지 않아야 함
      expect(after, equals(before));

      expect(after['member_id'], adminMemberId);
      expect(after['jwt_token'], adminToken);
      expect(after['member_role'], 'ADMIN');
      expect(after['member_name'], '테스트관리자');
    });
  });
}
