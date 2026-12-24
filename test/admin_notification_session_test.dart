import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:halmishop_app/services/admin_notification_session.dart';

// ==========================================
// 153-15-4-1-6-4-5-2단계:
// 관리자 인증 세션 VM 자동 테스트
//
// Chrome 자동 테스트 환경 의존성 제거
// 가상 웹 환경에서 공통 세션 로직 검증
// 실제 운영용 웹 전용 보호 조건 검증
// ==========================================

const testMemberId = '1';
const anotherMemberId = '2';

// 테스트 전용 JWT 생성
String createTestToken(String memberId, {String sessionId = 'session-1'}) {
  final header = base64Url
      .encode(utf8.encode(jsonEncode({'alg': 'HS256', 'typ': 'JWT'})))
      .replaceAll('=', '');

  final payload = base64Url
      .encode(
        utf8.encode(
          jsonEncode({'sub': memberId, 'jti': sessionId, 'role': 'ADMIN'}),
        ),
      )
      .replaceAll('=', '');

  return '$header.$payload.test-signature';
}

final testToken = createTestToken(testMemberId);

final anotherToken = createTestToken(anotherMemberId);

final refreshedToken = createTestToken(testMemberId, sessionId: 'session-2');

// 테스트용 로그인 정보 저장
void setSavedSession({
  String memberId = testMemberId,
  String? token,
  String role = 'ADMIN',
}) {
  SharedPreferences.setMockInitialValues({
    'member_id': memberId,
    'jwt_token': token ?? testToken,
    'member_role': role,
  });
}

// 가상 웹 환경에서 관리자 세션 확보
Future<AdminNotificationSession?> captureSession({
  String memberId = testMemberId,
  String? token,
  bool isWebEnvironment = true,
}) {
  return AdminNotificationSession.captureForTesting(
    expectedMemberId: memberId,
    expectedToken: token ?? testToken,
    isWebEnvironment: isWebEnvironment,
  );
}

// 정상 관리자 세션 확보
Future<AdminNotificationSession> requireSession() async {
  final session = await captureSession();

  expect(session, isNotNull);

  return session!;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    setSavedSession();
  });

  tearDown(() {
    SharedPreferences.setMockInitialValues({});
  });

  // ==========================================
  // 1. 정상 관리자 세션 확보
  // ==========================================

  group('정상 관리자 세션 확보', () {
    test('01. 정상 관리자 세션 생성', () async {
      final session = await requireSession();

      expect(session.memberId, testMemberId);
      expect(session.token, testToken);
    });

    test('02. 동일한 관리자 세션 검증 성공', () async {
      final session = await requireSession();

      expect(await session.validate(), AdminNotificationSessionStatus.valid);
    });

    test('03. 반복 세션 검증 시 동일 정보 유지', () async {
      final session = await requireSession();

      for (int i = 0; i < 3; i++) {
        expect(await session.validate(), AdminNotificationSessionStatus.valid);
      }

      expect(session.memberId, testMemberId);
      expect(session.token, testToken);
    });
  });

  // ==========================================
  // 2. 잘못된 인증정보 차단
  // ==========================================

  group('잘못된 인증정보 차단', () {
    test('04. 빈 회원번호 차단', () async {
      expect(await captureSession(memberId: ''), isNull);
    });

    test('05. 잘못된 회원번호 형식 차단', () async {
      for (final memberId in ['0', '-1', '01', 'abc', '1.5', ' 1', '1 ']) {
        final token = createTestToken(memberId);

        setSavedSession(memberId: memberId, token: token);

        expect(
          await captureSession(memberId: memberId, token: token),
          isNull,
          reason: '잘못된 회원번호: $memberId',
        );
      }
    });

    test('06. 빈 JWT 차단', () async {
      setSavedSession(token: '');

      expect(await captureSession(token: ''), isNull);
    });

    test('07. 공백 JWT 차단', () async {
      setSavedSession(token: '   ');

      expect(await captureSession(token: '   '), isNull);
    });

    test('08. 잘못된 JWT 구조 차단', () async {
      for (final token in [
        'INVALID_TOKEN',
        'header.payload',
        'header.%%%.signature',
      ]) {
        setSavedSession(token: token);

        expect(await captureSession(token: token), isNull);
      }
    });

    test('09. JWT 내부 회원번호 불일치 차단', () async {
      setSavedSession(token: anotherToken);

      expect(
        await captureSession(memberId: testMemberId, token: anotherToken),
        isNull,
      );
    });

    test('10. JWT 내부 회원번호 누락 차단', () async {
      final header = base64Url
          .encode(utf8.encode(jsonEncode({'alg': 'HS256'})))
          .replaceAll('=', '');

      final payload = base64Url
          .encode(utf8.encode(jsonEncode({'role': 'ADMIN'})))
          .replaceAll('=', '');

      final token = '$header.$payload.test-signature';

      setSavedSession(token: token);

      expect(await captureSession(token: token), isNull);
    });
  });

  // ==========================================
  // 3. 저장된 인증정보 불일치
  // ==========================================

  group('저장된 인증정보 불일치', () {
    test('11. 일반 고객의 관리자 세션 생성 차단', () async {
      setSavedSession(role: 'CUSTOMER');

      expect(await captureSession(), isNull);
    });

    test('12. 저장된 회원번호 불일치 차단', () async {
      setSavedSession(memberId: anotherMemberId);

      expect(await captureSession(), isNull);
    });

    test('13. 저장된 JWT 불일치 차단', () async {
      setSavedSession(token: refreshedToken);

      expect(await captureSession(), isNull);
    });

    test('14. 저장된 관리자 역할 누락 차단', () async {
      SharedPreferences.setMockInitialValues({
        'member_id': testMemberId,
        'jwt_token': testToken,
      });

      expect(await captureSession(), isNull);
    });

    test('15. 저장된 로그인 정보 누락 차단', () async {
      SharedPreferences.setMockInitialValues({});

      expect(await captureSession(), isNull);
    });
  });

  // ==========================================
  // 4. 로그인 이후 세션 변경 감지
  // ==========================================

  group('로그인 이후 세션 변경 감지', () {
    test('16. 다른 회원으로 계정 변경 감지', () async {
      final session = await requireSession();

      final prefs = await SharedPreferences.getInstance();

      await prefs.setString('member_id', anotherMemberId);
      await prefs.setString('jwt_token', anotherToken);

      expect(await session.validate(), AdminNotificationSessionStatus.changed);
    });

    test('17. 동일 회원의 새로운 JWT 감지', () async {
      final session = await requireSession();

      final prefs = await SharedPreferences.getInstance();

      await prefs.setString('jwt_token', refreshedToken);

      expect(await session.validate(), AdminNotificationSessionStatus.changed);

      expect(session.token, testToken);
    });

    test('18. 로그아웃 JWT 삭제 감지', () async {
      final session = await requireSession();

      final prefs = await SharedPreferences.getInstance();

      await prefs.remove('jwt_token');

      expect(await session.validate(), AdminNotificationSessionStatus.changed);
    });

    test('19. 로그아웃 회원번호 삭제 감지', () async {
      final session = await requireSession();

      final prefs = await SharedPreferences.getInstance();

      await prefs.remove('member_id');

      expect(await session.validate(), AdminNotificationSessionStatus.changed);
    });

    test('20. 전체 로그인 정보 삭제 감지', () async {
      final session = await requireSession();

      final prefs = await SharedPreferences.getInstance();

      await prefs.remove('jwt_token');
      await prefs.remove('member_id');
      await prefs.remove('member_role');

      expect(await session.validate(), AdminNotificationSessionStatus.changed);
    });

    test('21. 관리자에서 일반 고객으로 권한 변경 감지', () async {
      final session = await requireSession();

      final prefs = await SharedPreferences.getInstance();

      await prefs.setString('member_role', 'CUSTOMER');

      expect(
        await session.validate(),
        AdminNotificationSessionStatus.forbidden,
      );
    });

    test('22. 관리자 역할 삭제 감지', () async {
      final session = await requireSession();

      final prefs = await SharedPreferences.getInstance();

      await prefs.remove('member_role');

      expect(
        await session.validate(),
        AdminNotificationSessionStatus.forbidden,
      );
    });

    test('23. 저장소 변경 후 최신 로그인 정보 재조회', () async {
      final session = await requireSession();

      final previousPrefs = await SharedPreferences.getInstance();

      expect(previousPrefs.getString('jwt_token'), testToken);

      setSavedSession(token: refreshedToken);

      expect(await session.validate(), AdminNotificationSessionStatus.changed);

      final newSession = await captureSession(token: refreshedToken);

      expect(newSession, isNotNull);
      expect(newSession!.token, refreshedToken);

      expect(await newSession.validate(), AdminNotificationSessionStatus.valid);
    });
  });

  // ==========================================
  // 5. 동일 세션 비교
  // ==========================================

  group('동일 관리자 세션 비교', () {
    test('24. 동일 회원번호 및 JWT 일치', () async {
      final session = await requireSession();

      expect(
        session.matches(
          expectedMemberId: testMemberId,
          expectedToken: testToken,
        ),
        isTrue,
      );
    });

    test('25. 다른 회원번호 비교 실패', () async {
      final session = await requireSession();

      expect(
        session.matches(
          expectedMemberId: anotherMemberId,
          expectedToken: testToken,
        ),
        isFalse,
      );
    });

    test('26. 다른 JWT 비교 실패', () async {
      final session = await requireSession();

      expect(
        session.matches(
          expectedMemberId: testMemberId,
          expectedToken: refreshedToken,
        ),
        isFalse,
      );
    });

    test('27. 회원번호 및 JWT 모두 변경 시 비교 실패', () async {
      final session = await requireSession();

      expect(
        session.matches(
          expectedMemberId: anotherMemberId,
          expectedToken: anotherToken,
        ),
        isFalse,
      );
    });
  });

  // ==========================================
  // 6. 저장소 오류 보호
  // ==========================================

  group('관리자 인증 저장소 오류 보호', () {
    test('28. 잘못된 저장소 데이터 타입으로 세션 생성 실패', () async {
      SharedPreferences.setMockInitialValues({
        'member_id': 1,
        'jwt_token': testToken,
        'member_role': 'ADMIN',
      });

      expect(await captureSession(), isNull);
    });

    test('29. 기존 세션 검증 중 저장소 데이터 오류 보호', () async {
      final session = await requireSession();

      SharedPreferences.setMockInitialValues({
        'member_id': testMemberId,
        'jwt_token': 12345,
        'member_role': 'ADMIN',
      });

      expect(
        await session.validate(),
        AdminNotificationSessionStatus.unavailable,
      );
    });
  });

  // ==========================================
  // 7. 웹 전용 실행 보호
  // ==========================================

  group('웹 전용 관리자 세션 보호', () {
    test('30. 가상 비웹 환경에서 관리자 세션 생성 차단', () async {
      final session = await captureSession(isWebEnvironment: false);

      expect(session, isNull);
    });

    test('31. 실제 운영용 함수의 비웹 환경 실행 차단', () async {
      expect(kIsWeb, isFalse);

      // 정상 관리자 로그인 정보가 존재해도
      // 실제 운영용 함수는 비웹 환경에서 실행 불가
      final session = await AdminNotificationSession.capture(
        expectedMemberId: testMemberId,
        expectedToken: testToken,
      );

      expect(session, isNull);
    });
  });
}
