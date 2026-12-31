import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:halmishop_app/screens/member_profile_screen.dart';
import 'package:halmishop_app/services/auth_service.dart';

// 기존 회원정보 서비스 테스트 도우미 재사용
import 'member_profile_service_test.dart' as profile_test;

// ==========================================
// 153-15-6-4-4-11-5-3단계:
// 내 정보 화면 자동화 테스트
//
// 실제 서버 통신 없음
// 실제 AuthService 사용
// 가상 HTTP Client 사용
// 가상 SharedPreferences 사용
// 앱 생명주기 및 타이머 보호
// ==========================================

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // ==========================================
  // 공통 테스트 환경
  // ==========================================

  late int requestCount;

  late List<http.Request> capturedRequests;

  setUp(() {
    // 테스트 간 인증 작업 대기열 분리
    AuthService.resetAuthOperationQueueForTesting();

    // 기본 고객 로그인 상태 구성
    profile_test.setSavedSession();

    // HTTP 요청 기록 초기화
    requestCount = 0;
    capturedRequests = [];
  });

  tearDown(() {
    // 테스트용 로컬 저장정보 초기화
    SharedPreferences.setMockInitialValues({});

    // 인증 작업 대기열 초기화
    AuthService.resetAuthOperationQueueForTesting();
  });

  // ==========================================
  // 내 정보 화면 공통 테스트 실행 함수
  //
  // 화면 진입부터 종료까지 동일 MockClient 사용
  // 실제 서버 요청 방지
  // ==========================================

  Future<void> runProfileScreenTest(
    WidgetTester tester, {
    required Future<http.Response> Function(http.Request request) onRequest,
    required Future<void> Function() verify,
  }) async {
    final originalLifecycleState = tester.binding.lifecycleState;

    try {
      await http.runWithClient(
        () async {
          try {
            // 앱 활성화 상태 구성
            tester.binding.handleAppLifecycleStateChanged(
              AppLifecycleState.resumed,
            );

            // 내 정보 화면 연결
            await tester.pumpWidget(
              const MaterialApp(home: MemberProfileScreen()),
            );

            // 개별 테스트 실행
            await verify();
          } finally {
            // 화면 제거 및 dispose 실행
            await tester.pumpWidget(const SizedBox.shrink());

            // 남아 있는 프레임 및 비동기 작업 처리
            await tester.pump();
          }
        },
        () => MockClient((request) async {
          requestCount++;

          capturedRequests.add(request);

          return onRequest(request);
        }),
      );
    } finally {
      // 기존 앱 생명주기 상태 복원
      if (originalLifecycleState != null) {
        tester.binding.handleAppLifecycleStateChanged(originalLifecycleState);
      }
    }
  }

  // ==========================================
  // 153-15-6-4-4-11-5-3-3단계:
  // 실제 비동기 작업 및 가상 프레임 처리
  // ==========================================
  Future<void> pumpProfileAsync(
    WidgetTester tester, {
    Duration duration = const Duration(milliseconds: 100),
  }) async {
    // 실제 비동기 작업 처리 기회 제공
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });

    // Flutter 가상 시간 및 프레임 처리
    await tester.pump(duration);
  }

  // ==========================================
  // 지정된 화면 또는 상태가 나타날 때까지 대기
  //
  // 무한 pumpAndSettle 방지
  // 테스트 시간 제어
  // ==========================================

  Future<void> pumpUntilFound(
    WidgetTester tester,
    Finder finder, {
    int maxPumps = 50,
    Duration interval = const Duration(milliseconds: 100),
  }) async {
    for (int i = 0; i < maxPumps; i++) {
      if (finder.evaluate().isNotEmpty) {
        return;
      }

      // 실제 비동기 작업 및 가상 프레임 처리
      await pumpProfileAsync(tester, duration: interval);
    }

    expect(finder, findsWidgets);
  }

  // ==========================================
  // 153-15-6-4-4-11-5-5-1단계:
  // 회원정보 조회 오류 화면 공통 검증
  // ==========================================
  Future<void> expectProfileErrorScreen(
    WidgetTester tester, {
    required Future<http.Response> Function(http.Request request) onRequest,
    required String expectedMessage,
  }) async {
    // 기존 로컬 저장정보 보관
    final before = await profile_test.capturePreferencesSnapshot();

    await runProfileScreenTest(
      tester,
      onRequest: onRequest,
      verify: () async {
        // 오류 화면 표시 대기
        await pumpUntilFound(tester, find.text('회원정보를 불러오지 못했어요.'));

        // 내 정보 화면 유지
        expect(find.text('내 정보'), findsOneWidget);

        // 오류 안내 정상 표시
        expect(find.text(expectedMessage), findsOneWidget);

        // 다시 시도 버튼 정상 표시
        expect(find.text('다시 시도'), findsOneWidget);

        // 이전 화면 복귀 버튼 정상 표시
        expect(find.text('이전 화면으로 돌아가기'), findsOneWidget);

        // 로딩 화면 종료
        expect(find.byType(CircularProgressIndicator), findsNothing);

        // 조회 실패 시 개인정보 미표시
        expect(find.text('테스트손님'), findsNothing);

        expect(find.text('테스트손님 님'), findsNothing);

        expect(find.text('010-0000-0002'), findsNothing);

        expect(find.text('테스트관리자'), findsNothing);

        expect(find.text('010-0000-0001'), findsNothing);

        // 정상 회원정보 영역 미표시
        expect(find.text('기본 회원정보'), findsNothing);

        // 자동 중복 요청 방지
        expect(requestCount, 1);

        // 기존 로컬 저장정보 유지
        final after = await profile_test.capturePreferencesSnapshot();

        expect(after, equals(before));

        // 오류 화면에서 추가 시간 경과
        await pumpProfileAsync(tester, duration: const Duration(seconds: 5));

        // 사용자 재시도 전 자동 요청 방지
        expect(requestCount, 1);

        // 오류 화면 유지
        expect(find.text(expectedMessage), findsOneWidget);

        // 화면 예외 발생 여부 확인
        expect(tester.takeException(), isNull);
      },
    );

    // 화면 종료 후에도 기존 저장정보 유지
    final afterDispose = await profile_test.capturePreferencesSnapshot();

    expect(afterDispose, equals(before));
  }

  // ==========================================
  // 153-15-6-4-4-11-5-6-1단계:
  // 인증정보 및 세션 보호 화면 공통 검증
  // ==========================================
  Future<void> expectSessionProtectionContent(WidgetTester tester) async {
    // 세션 보호 화면 표시 대기
    await pumpUntilFound(tester, find.text('로그인 정보를 확인해주세요.'));

    // 내 정보 화면 유지
    expect(find.text('내 정보'), findsOneWidget);

    // 개인정보 보호 안내 정상 표시
    expect(
      find.textContaining('개인정보 보호를 위해 현재 회원정보 조회를 중단했습니다.'),
      findsOneWidget,
    );

    // 이전 화면 복귀 안내
    expect(find.text('이전 화면으로 돌아가기'), findsOneWidget);

    // 잘못된 세션에서 재시도 차단
    expect(find.text('다시 시도'), findsNothing);

    // 정상 회원정보 영역 미표시
    expect(find.text('기본 회원정보'), findsNothing);

    // 고객 개인정보 미표시
    expect(find.text('테스트손님'), findsNothing);

    expect(find.text('테스트손님 님'), findsNothing);

    expect(find.text('010-0000-0002'), findsNothing);

    // 관리자 개인정보 미표시
    expect(find.text('테스트관리자'), findsNothing);

    expect(find.text('테스트관리자 님'), findsNothing);

    expect(find.text('010-0000-0001'), findsNothing);

    // 알 수 없는 다른 회원의 개인정보 미표시
    expect(find.text('다른회원테스트'), findsNothing);

    expect(find.text('다른회원테스트 님'), findsNothing);

    expect(find.text('010-9876-5432'), findsNothing);

    expect(find.text('01098765432'), findsNothing);

    expect(find.text('999999'), findsNothing);

    // 정상 확인 버튼 미표시
    expect(find.text('확인'), findsNothing);

    // 로딩 종료
    expect(find.byType(CircularProgressIndicator), findsNothing);

    // 화면 예외 없음
    expect(tester.takeException(), isNull);
  }

  // ==========================================
  // 잘못된 초기 인증정보 공통 검증
  //
  // HTTP 요청 사전 차단
  // 기존 저장정보 임의 변경 방지
  // ==========================================
  Future<void> expectInvalidInitialSession(WidgetTester tester) async {
    final before = await profile_test.capturePreferencesSnapshot();

    await runProfileScreenTest(
      tester,
      onRequest: (request) async {
        // 잘못된 인증정보에서는
        // 이 응답이 호출되면 안 됨
        return profile_test.jsonResponse(profile_test.customerProfileJson());
      },
      verify: () async {
        await expectSessionProtectionContent(tester);

        // HTTP 요청 자체가 차단되어야 함
        expect(requestCount, 0);

        expect(capturedRequests, isEmpty);

        // 기존 저장정보 임의 변경 방지
        final after = await profile_test.capturePreferencesSnapshot();

        expect(after, equals(before));

        // 추가 시간 경과
        await pumpProfileAsync(tester, duration: const Duration(seconds: 5));

        // 자동 재조회 방지
        expect(requestCount, 0);

        // 세션 보호 화면 유지
        await expectSessionProtectionContent(tester);
      },
    );

    // 화면 종료 이후에도 저장정보 유지
    final afterDispose = await profile_test.capturePreferencesSnapshot();

    expect(afterDispose, equals(before));

    // 화면 종료 후 추가 요청 없음
    expect(requestCount, 0);

    expect(tester.takeException(), isNull);
  }

  // ==========================================
  // 153-15-6-4-4-11-5-6-2단계:
  // 서버 인증 오류 및 회원정보 불일치 보호
  //
  // HTTP 요청 이후 개인정보 표시 차단
  // 재시도 차단
  // 기존 인증정보 및 저장정보 유지
  // ==========================================
  Future<void> expectServerSessionProtection(
    WidgetTester tester, {
    required Future<http.Response> Function(http.Request request) onRequest,
    required String expectedToken,
  }) async {
    // 기존 저장정보 보관
    final before = await profile_test.capturePreferencesSnapshot();

    await runProfileScreenTest(
      tester,
      onRequest: onRequest,
      verify: () async {
        // 개인정보 보호 화면 표시
        await expectSessionProtectionContent(tester);

        // 서버 요청은 정확히 1회 발생
        expect(requestCount, 1);

        expect(capturedRequests.length, 1);

        // 정상 인증정보로 요청했는지 확인
        expect(
          capturedRequests.single.headers['authorization'],
          'Bearer $expectedToken',
        );

        // 회원정보 조회 API 확인
        expect(capturedRequests.single.method, 'GET');

        expect(capturedRequests.single.url.path, '/api/members/me');

        // 다른 회원번호를 요청 조건으로 전달하지 않음
        expect(capturedRequests.single.url.queryParameters, isEmpty);

        // 기존 인증정보 및 저장정보 유지
        final after = await profile_test.capturePreferencesSnapshot();

        expect(after, equals(before));

        // 개인정보 보호 화면에서 추가 시간 경과
        await pumpProfileAsync(tester, duration: const Duration(seconds: 5));

        // 자동 재조회 방지
        expect(requestCount, 1);

        // 개인정보 보호 화면 유지
        await expectSessionProtectionContent(tester);

        // 추가 시간 경과 후에도 저장정보 유지
        final afterWait = await profile_test.capturePreferencesSnapshot();

        expect(afterWait, equals(before));

        expect(tester.takeException(), isNull);
      },
    );

    // 화면 종료 후 저장정보 유지
    final afterDispose = await profile_test.capturePreferencesSnapshot();

    expect(afterDispose, equals(before));

    // 화면 종료 후 추가 시간 경과
    await tester.pump(const Duration(seconds: 5));

    // 화면 종료 후 추가 HTTP 요청 방지
    expect(requestCount, 1);

    expect(tester.takeException(), isNull);
  }

  // ==========================================
  // 153-15-6-4-4-11-5-6-3단계:
  // 회원정보 조회 도중 세션 변경 보호
  //
  // 이전 회원정보 응답 표시 차단
  // 변경된 로그인 정보 보호
  // 자동 재조회 및 중복 요청 방지
  // ==========================================
  Future<void> expectPendingProfileSessionProtection(
    WidgetTester tester, {
    required Future<void> Function(SharedPreferences prefs) changeSession,
    int responseStatusCode = 200,
  }) async {
    final pendingResponse = Completer<http.Response>();

    // 기존 고객 로그인 정보 보관
    final before = await profile_test.capturePreferencesSnapshot();

    // 세션 변경 직후 저장정보 보관
    Map<String, Object?>? changedSnapshot;

    await runProfileScreenTest(
      tester,
      onRequest: (request) {
        // 서버 응답을 의도적으로 지연
        return pendingResponse.future;
      },
      verify: () async {
        try {
          // 최초 HTTP 요청 시작 대기
          for (int i = 0; i < 50 && requestCount == 0; i++) {
            await pumpProfileAsync(tester);
          }

          // 기존 고객의 HTTP 요청 확인
          expect(requestCount, 1);

          expect(
            capturedRequests.single.headers['authorization'],
            'Bearer ${profile_test.customerToken}',
          );

          // 서버 응답 대기 중 로딩 표시
          expect(find.byType(CircularProgressIndicator), findsOneWidget);

          // 응답 전 개인정보 미표시
          expect(find.text('테스트손님'), findsNothing);

          expect(find.text('010-0000-0002'), findsNothing);

          // HTTP 요청 시작만으로 저장정보 변경 금지
          final beforeChange = await profile_test.capturePreferencesSnapshot();

          expect(beforeChange, equals(before));

          // ==========================================
          // 서버 응답 대기 중 로그인 정보 변경
          // ==========================================
          final prefs = await SharedPreferences.getInstance();

          await changeSession(prefs);

          changedSnapshot = await profile_test.capturePreferencesSnapshot();

          // 실제 세션 변경 여부 확인
          expect(changedSnapshot, isNot(equals(before)));

          // 변경된 세션에서 이전 고객 응답 반환
          pendingResponse.complete(
            profile_test.jsonResponse(
              profile_test.customerProfileJson(),
              statusCode: responseStatusCode,
            ),
          );

          // 개인정보 보호 화면 표시
          await expectSessionProtectionContent(tester);

          // 이전 세션 응답으로 개인정보 표시 금지
          expect(find.text('테스트손님'), findsNothing);

          expect(find.text('010-0000-0002'), findsNothing);

          // 새로운 계정의 개인정보도
          // 기존 화면에서 자동 조회하지 않음
          expect(find.text('테스트관리자'), findsNothing);

          expect(find.text('010-0000-0001'), findsNothing);

          // 변경된 로그인 정보 및 앱 데이터 보호
          final afterResponse = await profile_test.capturePreferencesSnapshot();

          expect(afterResponse, equals(changedSnapshot));

          // 최초 요청 외 추가 요청 금지
          expect(requestCount, 1);

          // 추가 시간 경과
          await pumpProfileAsync(tester, duration: const Duration(seconds: 5));

          // 세션 보호 화면 유지
          await expectSessionProtectionContent(tester);

          // 자동 재조회 방지
          expect(requestCount, 1);

          // 추가 시간 경과 후 저장정보 보호
          final afterWait = await profile_test.capturePreferencesSnapshot();

          expect(afterWait, equals(changedSnapshot));

          expect(tester.takeException(), isNull);
        } finally {
          // 테스트 실패 시에도 지연 응답 정리
          if (!pendingResponse.isCompleted) {
            pendingResponse.complete(
              profile_test.jsonResponse(profile_test.customerProfileJson()),
            );
          }

          await tester.pump();
        }
      },
    );

    // 화면 종료 이후에도 변경된 세션 유지
    expect(changedSnapshot, isNotNull);

    final afterDispose = await profile_test.capturePreferencesSnapshot();

    expect(afterDispose, equals(changedSnapshot));

    // 화면 종료 이후 추가 시간 경과
    await tester.pump(const Duration(seconds: 5));

    // 추가 HTTP 요청 및 비동기 예외 방지
    expect(requestCount, 1);

    expect(tester.takeException(), isNull);
  }

  // ==========================================
  // 153-15-6-4-4-11-5-6-4단계:
  // 재시도 전 세션 변경 보호
  //
  // 이전 화면에서 추가 HTTP 요청 차단
  // 변경된 로그인 정보 및 앱 데이터 보호
  // ==========================================
  Future<void> expectRetrySessionProtection(
    WidgetTester tester, {
    required Future<void> Function(SharedPreferences prefs) changeSession,
  }) async {
    final before = await profile_test.capturePreferencesSnapshot();

    Map<String, Object?>? changedSnapshot;

    await runProfileScreenTest(
      tester,
      onRequest: (request) async {
        // 최초 요청은 서버 오류
        if (requestCount == 1) {
          return profile_test.jsonResponse({
            'message': '서버 오류',
          }, statusCode: 500);
        }

        // 추가 요청이 발생하면 테스트 실패 처리
        fail('세션 변경 후 추가 HTTP 요청이 발생했습니다.');
      },
      verify: () async {
        // 최초 조회 오류 화면 대기
        await pumpUntilFound(tester, find.text('다시 시도'));

        expect(requestCount, 1);

        expect(find.text('회원정보를 불러오지 못했어요.'), findsOneWidget);

        expect(find.text('010-0000-0002'), findsNothing);

        // 최초 오류 발생 후 저장정보 유지
        final beforeChange = await profile_test.capturePreferencesSnapshot();

        expect(beforeChange, equals(before));

        // ==========================================
        // 다시 시도 버튼 클릭 전 세션 변경
        // ==========================================
        final prefs = await SharedPreferences.getInstance();

        await changeSession(prefs);

        changedSnapshot = await profile_test.capturePreferencesSnapshot();

        expect(changedSnapshot, isNot(equals(before)));

        // 기존 오류 화면의 다시 시도 버튼 클릭
        await tester.ensureVisible(find.text('다시 시도'));

        await tester.tap(find.text('다시 시도'));

        // 개인정보 보호 화면 표시 대기
        await expectSessionProtectionContent(tester);

        // 최초 HTTP 요청 외 추가 요청 금지
        expect(requestCount, 1);
        expect(capturedRequests.length, 1);

        // 기존 고객 JWT 요청만 존재
        expect(
          capturedRequests.single.headers['authorization'],
          'Bearer ${profile_test.customerToken}',
        );

        // 변경된 로그인 정보 및 앱 데이터 유지
        final afterRetry = await profile_test.capturePreferencesSnapshot();

        expect(afterRetry, equals(changedSnapshot));

        // 추가 시간 경과
        await pumpProfileAsync(tester, duration: const Duration(seconds: 5));

        // 개인정보 보호 화면 유지
        await expectSessionProtectionContent(tester);

        // 자동 재조회 방지
        expect(requestCount, 1);

        // 추가 시간 경과 후 저장정보 보호
        final afterWait = await profile_test.capturePreferencesSnapshot();

        expect(afterWait, equals(changedSnapshot));

        expect(tester.takeException(), isNull);
      },
    );

    // 화면 종료 후 변경된 로그인 정보 유지
    expect(changedSnapshot, isNotNull);

    final afterDispose = await profile_test.capturePreferencesSnapshot();

    expect(afterDispose, equals(changedSnapshot));

    // 화면 종료 후 추가 시간 경과
    await tester.pump(const Duration(seconds: 5));

    // 추가 요청 및 비동기 예외 방지
    expect(requestCount, 1);

    expect(tester.takeException(), isNull);
  }

  // ==========================================
  // 153-15-6-4-4-11-5-7-2단계:
  // 회원정보 표시 중 세션 변경 보호
  //
  // 주기적 로컬 세션 확인
  // 이전 개인정보 자동 표시 차단
  // 변경된 로그인 정보 보호
  // 추가 HTTP 요청 방지
  // ==========================================
  Future<void> expectDisplayedProfileSessionProtection(
    WidgetTester tester, {
    required Future<void> Function(SharedPreferences prefs) changeSession,
  }) async {
    final before = await profile_test.capturePreferencesSnapshot();

    Map<String, Object?>? changedSnapshot;

    await runProfileScreenTest(
      tester,
      onRequest: (request) async {
        return profile_test.jsonResponse(profile_test.customerProfileJson());
      },
      verify: () async {
        // 최초 회원정보 정상 표시 대기
        await pumpUntilFound(tester, find.text('010-0000-0002'));

        // 최초 HTTP 요청 확인
        expect(requestCount, 1);

        expect(
          capturedRequests.single.headers['authorization'],
          'Bearer ${profile_test.customerToken}',
        );

        // 정상 고객 개인정보 표시 확인
        expect(find.text('테스트손님'), findsOneWidget);

        expect(find.text('테스트손님 님'), findsOneWidget);

        expect(find.text('010-0000-0002'), findsOneWidget);

        expect(find.text('기본 회원정보'), findsOneWidget);

        // 최초 조회 후 저장정보 유지
        final beforeChange = await profile_test.capturePreferencesSnapshot();

        expect(beforeChange, equals(before));

        // 정상 세션 확인 주기 한 번 경과
        await pumpProfileAsync(tester, duration: const Duration(seconds: 2));

        await pumpProfileAsync(tester);

        // 정상 세션에서는 회원정보 유지
        expect(find.text('010-0000-0002'), findsOneWidget);

        expect(requestCount, 1);

        // ==========================================
        // 회원정보가 표시된 상태에서 세션 변경
        // ==========================================
        final prefs = await SharedPreferences.getInstance();

        await changeSession(prefs);

        changedSnapshot = await profile_test.capturePreferencesSnapshot();

        expect(changedSnapshot, isNot(equals(before)));

        // ==========================================
        // 주기적 세션 확인 타이머 실행 대기
        //
        // 버튼 클릭이나 화면 이동 없이
        // 변경된 세션을 감지해야 함
        // ==========================================
        await pumpProfileAsync(tester, duration: const Duration(seconds: 2));

        // 비동기 세션 확인 완료 및 화면 전환
        await expectSessionProtectionContent(tester);

        // 이전 고객 개인정보 표시 차단
        expect(find.text('테스트손님'), findsNothing);

        expect(find.text('테스트손님 님'), findsNothing);

        expect(find.text('010-0000-0002'), findsNothing);

        // 새로운 계정 정보 자동 표시 방지
        expect(find.text('테스트관리자'), findsNothing);

        expect(find.text('010-0000-0001'), findsNothing);

        // 타이머 확인으로 추가 HTTP 요청 금지
        expect(requestCount, 1);
        expect(capturedRequests.length, 1);

        // 변경된 인증정보 및 앱 데이터 보호
        final afterDetection = await profile_test.capturePreferencesSnapshot();

        expect(afterDetection, equals(changedSnapshot));

        // ==========================================
        // 개인정보 보호 화면 전환 후
        // 추가 시간 경과
        // ==========================================
        for (int i = 0; i < 3; i++) {
          await pumpProfileAsync(tester, duration: const Duration(seconds: 2));

          await pumpProfileAsync(tester);

          // 개인정보 보호 화면 유지
          await expectSessionProtectionContent(tester);

          // 자동 재조회 방지
          expect(requestCount, 1);

          // 변경된 저장정보 유지
          final current = await profile_test.capturePreferencesSnapshot();

          expect(current, equals(changedSnapshot));

          expect(tester.takeException(), isNull);
        }
      },
    );

    // 화면 종료 후 변경된 세션 유지
    expect(changedSnapshot, isNotNull);

    final afterDispose = await profile_test.capturePreferencesSnapshot();

    expect(afterDispose, equals(changedSnapshot));

    // 화면 종료 후 추가 시간 경과
    await tester.pump(const Duration(seconds: 10));

    // 추가 HTTP 요청 및 비동기 예외 방지
    expect(requestCount, 1);

    expect(tester.takeException(), isNull);
  }

  // ==========================================
  // 153-15-6-4-4-11-5-7-3단계:
  // 앱 비활성화 개인정보 보호 화면 검증
  // ==========================================
  void expectProfileVisibilityBlocked(WidgetTester tester) {
    // 내 정보 화면 유지
    expect(find.text('내 정보'), findsOneWidget);

    // 일시적인 개인정보 보호 안내 표시
    expect(find.text('개인정보를 보호하고 있어요.'), findsOneWidget);

    expect(find.text('로그인 정보를 확인한 후 회원정보를 표시합니다.'), findsOneWidget);

    // 고객 개인정보 미표시
    expect(find.text('테스트손님'), findsNothing);

    expect(find.text('테스트손님 님'), findsNothing);

    expect(find.text('010-0000-0002'), findsNothing);

    // 관리자 개인정보 미표시
    expect(find.text('테스트관리자'), findsNothing);

    expect(find.text('테스트관리자 님'), findsNothing);

    expect(find.text('010-0000-0001'), findsNothing);

    // 회원정보 영역 미표시
    expect(find.text('기본 회원정보'), findsNothing);

    expect(find.text('확인'), findsNothing);

    // 일반 조회 오류 화면 미표시
    expect(find.text('다시 시도'), findsNothing);

    expect(find.text('회원정보를 불러오지 못했어요.'), findsNothing);

    // 세션 변경 확정 화면과 구분
    expect(find.text('로그인 정보를 확인해주세요.'), findsNothing);

    expect(tester.takeException(), isNull);
  }

  // ==========================================
  // 앱 생명주기 변경 공통 검증
  //
  // 개인정보 즉시 숨김
  // 기존 저장정보 유지
  // 추가 HTTP 요청 방지
  // ==========================================
  Future<void> expectInactiveProfileProtection(
    WidgetTester tester, {
    required List<AppLifecycleState> lifecycleStates,
    bool isAdmin = false,
  }) async {
    final before = await profile_test.capturePreferencesSnapshot();

    final expectedPhone = isAdmin ? '010-0000-0001' : '010-0000-0002';

    final expectedToken = isAdmin
        ? profile_test.adminToken
        : profile_test.customerToken;

    await runProfileScreenTest(
      tester,
      onRequest: (request) async {
        return profile_test.jsonResponse(
          isAdmin
              ? profile_test.adminProfileJson()
              : profile_test.customerProfileJson(),
        );
      },
      verify: () async {
        // 최초 정상 회원정보 표시
        await pumpUntilFound(tester, find.text(expectedPhone));

        expect(requestCount, 1);

        expect(
          capturedRequests.single.headers['authorization'],
          'Bearer $expectedToken',
        );

        expect(find.text('기본 회원정보'), findsOneWidget);

        // ==========================================
        // 앱 생명주기 상태 순차 변경
        // ==========================================
        for (final state in lifecycleStates) {
          tester.binding.handleAppLifecycleStateChanged(state);

          // 생명주기 변경 직후 화면 갱신
          // 2초 타이머 경과를 기다리지 않음
          await tester.pump();

          expect(tester.binding.lifecycleState, state);

          // 개인정보 즉시 숨김 확인
          expectProfileVisibilityBlocked(tester);

          // 추가 HTTP 요청 금지
          expect(requestCount, 1);

          // 기존 로그인 정보 및 앱 데이터 유지
          final current = await profile_test.capturePreferencesSnapshot();

          expect(current, equals(before));
        }

        // ==========================================
        // 비활성화 상태에서 추가 시간 경과
        // ==========================================
        for (int i = 0; i < 3; i++) {
          await pumpProfileAsync(tester, duration: const Duration(seconds: 2));

          await pumpProfileAsync(tester);

          // 비활성화 상태에서 개인정보 숨김 유지
          expectProfileVisibilityBlocked(tester);

          // 자동 회원정보 재조회 방지
          expect(requestCount, 1);

          final current = await profile_test.capturePreferencesSnapshot();

          expect(current, equals(before));
        }
      },
    );

    // 화면 종료 이후 저장정보 유지
    final afterDispose = await profile_test.capturePreferencesSnapshot();

    expect(afterDispose, equals(before));

    // 화면 종료 이후 추가 시간 경과
    await tester.pump(const Duration(seconds: 10));

    // 추가 HTTP 요청 및 예외 방지
    expect(requestCount, 1);

    expect(tester.takeException(), isNull);
  }

  // ==========================================
  // 153-15-6-4-4-11-5-7-4단계:
  // 앱 복귀 시 정상 세션 재확인
  //
  // 비활성화 중 개인정보 숨김
  // 정상 세션 확인 후 회원정보 복원
  // 추가 HTTP 요청 방지
  // 주기적 세션 확인 재개
  // ==========================================
  Future<void> expectResumedProfileProtection(
    WidgetTester tester, {
    required List<AppLifecycleState> lifecycleStates,
    bool isAdmin = false,
  }) async {
    final before = await profile_test.capturePreferencesSnapshot();

    final expectedName = isAdmin ? '테스트관리자' : '테스트손님';

    final expectedPhone = isAdmin ? '010-0000-0001' : '010-0000-0002';

    final expectedToken = isAdmin
        ? profile_test.adminToken
        : profile_test.customerToken;

    await runProfileScreenTest(
      tester,
      onRequest: (request) async {
        return profile_test.jsonResponse(
          isAdmin
              ? profile_test.adminProfileJson()
              : profile_test.customerProfileJson(),
        );
      },
      verify: () async {
        // 최초 정상 회원정보 표시
        await pumpUntilFound(tester, find.text(expectedPhone));

        expect(requestCount, 1);

        expect(
          capturedRequests.single.headers['authorization'],
          'Bearer $expectedToken',
        );

        expect(find.text(expectedName), findsOneWidget);

        expect(find.text('$expectedName 님'), findsOneWidget);

        expect(find.text('기본 회원정보'), findsOneWidget);

        // ==========================================
        // 앱 비활성화 및 백그라운드 전환
        // ==========================================
        for (final state in lifecycleStates) {
          tester.binding.handleAppLifecycleStateChanged(state);

          await tester.pump();

          expectProfileVisibilityBlocked(tester);

          expect(requestCount, 1);
        }

        // 백그라운드 상태에서 시간 경과
        await pumpProfileAsync(tester, duration: const Duration(seconds: 6));

        await pumpProfileAsync(tester);

        // 개인정보 숨김 유지
        expectProfileVisibilityBlocked(tester);

        expect(requestCount, 1);

        // 비활성화 상태에서도 저장정보 유지
        final beforeResume = await profile_test.capturePreferencesSnapshot();

        expect(beforeResume, equals(before));

        // ==========================================
        // 앱 활성화 상태로 복귀
        // ==========================================
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );

        await tester.pump();

        expect(tester.binding.lifecycleState, AppLifecycleState.resumed);

        // 정상 세션 재확인 후 회원정보 복원
        await pumpUntilFound(tester, find.text(expectedPhone));

        expect(find.text(expectedName), findsOneWidget);

        expect(find.text('$expectedName 님'), findsOneWidget);

        expect(find.text(expectedPhone), findsOneWidget);

        expect(find.text('기본 회원정보'), findsOneWidget);

        expect(find.text('확인'), findsOneWidget);

        // 일시적인 개인정보 보호 화면 해제
        expect(find.text('개인정보를 보호하고 있어요.'), findsNothing);

        // 정상 세션에서는 로그인 오류 미표시
        expect(find.text('로그인 정보를 확인해주세요.'), findsNothing);

        expect(find.text('다시 시도'), findsNothing);

        expect(find.byType(CircularProgressIndicator), findsNothing);

        // 다른 계정 개인정보 미표시
        expect(find.text(isAdmin ? '테스트손님' : '테스트관리자'), findsNothing);

        expect(
          find.text(isAdmin ? '010-0000-0002' : '010-0000-0001'),
          findsNothing,
        );

        // 앱 복귀 시 추가 서버 요청 금지
        expect(requestCount, 1);
        expect(capturedRequests.length, 1);

        // 기존 인증정보 및 앱 데이터 유지
        final afterResume = await profile_test.capturePreferencesSnapshot();

        expect(afterResume, equals(before));

        // ==========================================
        // 앱 복귀 이후 정상 세션 유지
        // ==========================================
        for (int i = 0; i < 3; i++) {
          await pumpProfileAsync(tester, duration: const Duration(seconds: 2));

          await pumpProfileAsync(tester);

          expect(find.text(expectedPhone), findsOneWidget);

          expect(find.text(expectedName), findsOneWidget);

          expect(find.text('개인정보를 보호하고 있어요.'), findsNothing);

          expect(find.text('로그인 정보를 확인해주세요.'), findsNothing);

          // 정상 세션 유지 중 추가 HTTP 요청 금지
          expect(requestCount, 1);

          final current = await profile_test.capturePreferencesSnapshot();

          expect(current, equals(before));

          expect(tester.takeException(), isNull);
        }
      },
    );

    // 화면 종료 후 저장정보 유지
    final afterDispose = await profile_test.capturePreferencesSnapshot();

    expect(afterDispose, equals(before));

    // 화면 종료 이후 추가 시간 경과
    await tester.pump(const Duration(seconds: 10));

    expect(requestCount, 1);

    expect(tester.takeException(), isNull);
  }

  // ==========================================
  // 153-15-6-4-4-11-5-7-5단계:
  // 백그라운드 상태에서 세션 변경 보호
  //
  // 비활성화 중 개인정보 숨김 유지
  // 앱 복귀 시 이전 개인정보 복원 차단
  // 변경된 로그인 정보 및 앱 데이터 보호
  // 추가 HTTP 요청 방지
  // ==========================================
  Future<void> expectBackgroundSessionProtection(
    WidgetTester tester, {
    required Future<void> Function(SharedPreferences prefs) changeSession,
    bool isAdmin = false,
  }) async {
    final before = await profile_test.capturePreferencesSnapshot();

    Map<String, Object?>? changedSnapshot;

    final expectedName = isAdmin ? '테스트관리자' : '테스트손님';

    final expectedPhone = isAdmin ? '010-0000-0001' : '010-0000-0002';

    final expectedToken = isAdmin
        ? profile_test.adminToken
        : profile_test.customerToken;

    // 이전 계정 및 새로운 계정의 개인정보
    // 모두 표시되지 않는지 확인
    void expectNoPersonalInformation() {
      expect(find.text('테스트손님'), findsNothing);

      expect(find.text('테스트손님 님'), findsNothing);

      expect(find.text('010-0000-0002'), findsNothing);

      expect(find.text('테스트관리자'), findsNothing);

      expect(find.text('테스트관리자 님'), findsNothing);

      expect(find.text('010-0000-0001'), findsNothing);

      expect(find.text('기본 회원정보'), findsNothing);
    }

    await runProfileScreenTest(
      tester,
      onRequest: (request) async {
        return profile_test.jsonResponse(
          isAdmin
              ? profile_test.adminProfileJson()
              : profile_test.customerProfileJson(),
        );
      },
      verify: () async {
        // 최초 정상 회원정보 표시
        await pumpUntilFound(tester, find.text(expectedPhone));

        expect(requestCount, 1);

        expect(
          capturedRequests.single.headers['authorization'],
          'Bearer $expectedToken',
        );

        expect(find.text(expectedName), findsOneWidget);

        expect(find.text(expectedPhone), findsOneWidget);

        // ==========================================
        // 앱 백그라운드 전환
        // ==========================================
        for (final state in const [
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
        ]) {
          tester.binding.handleAppLifecycleStateChanged(state);

          await tester.pump();

          expectProfileVisibilityBlocked(tester);

          expect(requestCount, 1);
        }

        // 세션 변경 전 저장정보 유지
        final beforeChange = await profile_test.capturePreferencesSnapshot();

        expect(beforeChange, equals(before));

        // ==========================================
        // 백그라운드 상태에서 로그인 정보 변경
        // ==========================================
        final prefs = await SharedPreferences.getInstance();

        await changeSession(prefs);

        changedSnapshot = await profile_test.capturePreferencesSnapshot();

        expect(changedSnapshot, isNot(equals(before)));

        // 백그라운드 상태에서 추가 시간 경과
        for (int i = 0; i < 3; i++) {
          await pumpProfileAsync(tester, duration: const Duration(seconds: 2));

          await pumpProfileAsync(tester);

          // 비활성화 상태에서는 개인정보 숨김 유지
          expectProfileVisibilityBlocked(tester);

          expect(requestCount, 1);

          final current = await profile_test.capturePreferencesSnapshot();

          expect(current, equals(changedSnapshot));
        }

        // ==========================================
        // 앱 활성화 상태로 복귀
        // ==========================================
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );

        await tester.pump();

        expect(tester.binding.lifecycleState, AppLifecycleState.resumed);

        // 복귀 직후 이전 개인정보 표시 금지
        expectNoPersonalInformation();

        // ==========================================
        // 세션 재확인 과정에서도 개인정보 표시 금지
        // ==========================================
        for (int i = 0; i < 50; i++) {
          expectNoPersonalInformation();

          if (find.text('로그인 정보를 확인해주세요.').evaluate().isNotEmpty) {
            break;
          }

          await pumpProfileAsync(tester);

          expectNoPersonalInformation();

          expect(requestCount, 1);
        }

        // 세션 변경 확정 및 개인정보 보호 화면
        await expectSessionProtectionContent(tester);

        expectNoPersonalInformation();

        // 최초 요청 외 추가 HTTP 요청 금지
        expect(requestCount, 1);
        expect(capturedRequests.length, 1);

        // 변경된 로그인 정보 및 앱 데이터 보호
        final afterResume = await profile_test.capturePreferencesSnapshot();

        expect(afterResume, equals(changedSnapshot));

        // ==========================================
        // 앱 복귀 후 추가 시간 경과
        // ==========================================
        for (int i = 0; i < 3; i++) {
          await pumpProfileAsync(tester, duration: const Duration(seconds: 2));

          await pumpProfileAsync(tester);

          // 세션 변경 보호 화면 유지
          await expectSessionProtectionContent(tester);

          expectNoPersonalInformation();

          // 자동 재조회 방지
          expect(requestCount, 1);

          final current = await profile_test.capturePreferencesSnapshot();

          expect(current, equals(changedSnapshot));

          expect(tester.takeException(), isNull);
        }
      },
    );

    // 화면 종료 이후에도 변경된 세션 유지
    expect(changedSnapshot, isNotNull);

    final afterDispose = await profile_test.capturePreferencesSnapshot();

    expect(afterDispose, equals(changedSnapshot));

    // 화면 종료 이후 추가 시간 경과
    await tester.pump(const Duration(seconds: 10));

    // 추가 요청 및 비동기 예외 방지
    expect(requestCount, 1);

    expect(tester.takeException(), isNull);
  }

  // ==========================================
  // 153-15-6-4-4-11-5-7-6단계:
  // 반복 생명주기 전환 및 타이머 정리
  //
  // 반복적인 비활성화 및 복귀
  // 정상 회원정보 복원
  // 복귀 후 타이머 세션 변경 감지
  // 화면 종료 후 비동기 예외 방지
  // ==========================================
  Future<void> expectRepeatedLifecycleProtection(
    WidgetTester tester, {
    bool isAdmin = false,
    bool changeSessionAfterResume = false,
  }) async {
    final before = await profile_test.capturePreferencesSnapshot();

    var expectedSnapshot = before;

    final expectedName = isAdmin ? '테스트관리자' : '테스트손님';

    final expectedPhone = isAdmin ? '010-0000-0001' : '010-0000-0002';

    final expectedToken = isAdmin
        ? profile_test.adminToken
        : profile_test.customerToken;

    await runProfileScreenTest(
      tester,
      onRequest: (request) async {
        return profile_test.jsonResponse(
          isAdmin
              ? profile_test.adminProfileJson()
              : profile_test.customerProfileJson(),
        );
      },
      verify: () async {
        // 최초 정상 회원정보 표시
        await pumpUntilFound(tester, find.text(expectedPhone));

        expect(requestCount, 1);

        expect(
          capturedRequests.single.headers['authorization'],
          'Bearer $expectedToken',
        );

        // ==========================================
        // 백그라운드 전환 및 복귀 3회 반복
        // ==========================================
        for (int cycle = 0; cycle < 3; cycle++) {
          // 앱 백그라운드 전환
          for (final state in const [
            AppLifecycleState.inactive,
            AppLifecycleState.hidden,
            AppLifecycleState.paused,
          ]) {
            tester.binding.handleAppLifecycleStateChanged(state);

            await tester.pump();

            expectProfileVisibilityBlocked(tester);

            expect(requestCount, 1);
          }

          // 백그라운드 상태에서 시간 경과
          await pumpProfileAsync(tester, duration: const Duration(seconds: 4));

          await pumpProfileAsync(tester);

          // 개인정보 숨김 유지
          expectProfileVisibilityBlocked(tester);

          expect(requestCount, 1);

          // 앱 활성화 상태로 복귀
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );

          await tester.pump();

          // 정상 세션 확인 후 회원정보 복원
          await pumpUntilFound(tester, find.text(expectedPhone));

          expect(find.text(expectedName), findsOneWidget);

          expect(find.text('$expectedName 님'), findsOneWidget);

          expect(find.text(expectedPhone), findsOneWidget);

          expect(find.text('기본 회원정보'), findsOneWidget);

          expect(find.text('개인정보를 보호하고 있어요.'), findsNothing);

          expect(find.text('로그인 정보를 확인해주세요.'), findsNothing);

          // 복귀 후 주기적 확인 시간 경과
          await pumpProfileAsync(tester, duration: const Duration(seconds: 2));

          await pumpProfileAsync(tester);

          // 정상 회원정보 유지
          expect(find.text(expectedPhone), findsOneWidget);

          expect(requestCount, 1);

          // 반복 전환에도 기존 저장정보 유지
          final current = await profile_test.capturePreferencesSnapshot();

          expect(current, equals(before));

          expect(tester.takeException(), isNull);
        }

        // ==========================================
        // 반복 복귀 후 타이머 세션 변경 감지
        // ==========================================
        if (changeSessionAfterResume) {
          final prefs = await SharedPreferences.getInstance();

          // 기존 JWT payload 유지
          // 테스트용 서명 부분만 변경
          final tokenParts = expectedToken.split('.');

          expect(tokenParts.length, 3);

          final newToken =
              '${tokenParts[0]}.${tokenParts[1]}.bmV3LWx pZmVjeWNsZS1zZXNzaW9u'
                  .replaceAll(' ', '');

          expect(newToken, isNot(expectedToken));

          // 앱이 활성화된 상태에서 JWT 변경
          await prefs.setString('jwt_token', newToken);

          expectedSnapshot = await profile_test.capturePreferencesSnapshot();

          expect(expectedSnapshot, isNot(equals(before)));

          // 추가 생명주기 전환 없이
          // 주기적 타이머로 세션 변경 감지
          await pumpProfileAsync(tester, duration: const Duration(seconds: 2));

          await expectSessionProtectionContent(tester);

          // 이전 개인정보 표시 차단
          expect(find.text(expectedName), findsNothing);

          expect(find.text(expectedPhone), findsNothing);

          // 추가 HTTP 요청 방지
          expect(requestCount, 1);

          // 새로운 JWT 유지
          expect(prefs.getString('jwt_token'), newToken);

          // 세션 변경 보호 화면에서 추가 시간 경과
          await pumpProfileAsync(tester, duration: const Duration(seconds: 6));

          await expectSessionProtectionContent(tester);
        } else {
          // 정상 세션 상태에서 추가 시간 경과
          await pumpProfileAsync(tester, duration: const Duration(seconds: 6));

          await pumpProfileAsync(tester);

          expect(find.text(expectedPhone), findsOneWidget);
        }

        // 화면 종료 전 최종 검증
        expect(requestCount, 1);
        expect(capturedRequests.length, 1);

        final beforeDispose = await profile_test.capturePreferencesSnapshot();

        expect(beforeDispose, equals(expectedSnapshot));

        expect(tester.takeException(), isNull);
      },
    );

    // ==========================================
    // 화면 종료 이후 타이머 및 비동기 보호
    // ==========================================
    expect(find.byType(MemberProfileScreen), findsNothing);

    // 화면 종료 후 생명주기 전환
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);

    await tester.pump();

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);

    await tester.pump();

    // 화면 종료 후 충분한 시간 경과
    for (int i = 0; i < 5; i++) {
      await pumpProfileAsync(tester, duration: const Duration(seconds: 2));
    }

    // 종료된 화면의 추가 요청 방지
    expect(requestCount, 1);

    expect(find.byType(MemberProfileScreen), findsNothing);

    final afterDispose = await profile_test.capturePreferencesSnapshot();

    expect(afterDispose, equals(expectedSnapshot));

    expect(tester.takeException(), isNull);
  }

  // ==========================================
  // 153-15-6-4-4-11-5-8-1단계:
  // 최초 조회 중 화면 종료 보호
  //
  // 서버 응답 대기 중 화면 종료
  // 종료된 화면의 비동기 응답 처리 차단
  // setState after dispose 오류 방지
  // 기존 인증정보 및 앱 데이터 보호
  // ==========================================
  Future<void> expectDisposedProfileResponseProtection(
    WidgetTester tester, {
    required void Function(Completer<http.Response> pendingResponse)
    completeResponse,
    bool isAdmin = false,
  }) async {
    final before = await profile_test.capturePreferencesSnapshot();

    final pendingResponse = Completer<http.Response>();

    final expectedToken = isAdmin
        ? profile_test.adminToken
        : profile_test.customerToken;

    await runProfileScreenTest(
      tester,
      onRequest: (request) {
        return pendingResponse.future;
      },
      verify: () async {
        try {
          // ==========================================
          // 최초 HTTP 요청 시작 대기
          // ==========================================
          for (int i = 0; i < 50 && requestCount == 0; i++) {
            await pumpProfileAsync(tester);
          }

          expect(requestCount, 1);
          expect(capturedRequests.length, 1);

          expect(capturedRequests.single.method, 'GET');

          expect(capturedRequests.single.url.path, '/api/members/me');

          expect(
            capturedRequests.single.headers['authorization'],
            'Bearer $expectedToken',
          );

          // 서버 응답 대기 중인지 확인
          expect(find.byType(MemberProfileScreen), findsOneWidget);

          expect(find.byType(CircularProgressIndicator), findsOneWidget);

          expect(pendingResponse.isCompleted, isFalse);

          // 서버 응답 이전 개인정보 미표시
          expect(find.text('010-0000-0002'), findsNothing);

          expect(find.text('010-0000-0001'), findsNothing);

          final beforeDispose = await profile_test.capturePreferencesSnapshot();

          expect(beforeDispose, equals(before));

          // ==========================================
          // 서버 응답 이전 내 정보 화면 종료
          // ==========================================
          await tester.pumpWidget(
            const MaterialApp(
              home: Scaffold(body: Center(child: Text('이전 화면'))),
            ),
          );

          await tester.pump();

          // 내 정보 화면이 제거되었는지 확인
          expect(find.byType(MemberProfileScreen), findsNothing);

          expect(find.text('이전 화면'), findsOneWidget);

          // 아직 서버 응답은 완료되지 않은 상태
          expect(pendingResponse.isCompleted, isFalse);

          expect(tester.takeException(), isNull);

          // ==========================================
          // 화면 종료 이후 서버 응답 도착
          // ==========================================
          completeResponse(pendingResponse);

          expect(pendingResponse.isCompleted, isTrue);

          // 비동기 응답 처리 시간 확보
          for (int i = 0; i < 10; i++) {
            await pumpProfileAsync(tester);

            // 종료된 화면이 다시 표시되지 않아야 함
            expect(find.byType(MemberProfileScreen), findsNothing);

            // 현재 화면 유지
            expect(find.text('이전 화면'), findsOneWidget);

            // 고객 개인정보 미표시
            expect(find.text('테스트손님'), findsNothing);

            expect(find.text('테스트손님 님'), findsNothing);

            expect(find.text('010-0000-0002'), findsNothing);

            // 관리자 개인정보 미표시
            expect(find.text('테스트관리자'), findsNothing);

            expect(find.text('테스트관리자 님'), findsNothing);

            expect(find.text('010-0000-0001'), findsNothing);

            // 오류 및 재시도 화면 미표시
            expect(find.text('다시 시도'), findsNothing);

            expect(find.text('회원정보를 불러오지 못했어요.'), findsNothing);

            expect(find.text('로그인 정보를 확인해주세요.'), findsNothing);

            // 추가 HTTP 요청 방지
            expect(requestCount, 1);

            // setState after dispose 등 예외 방지
            expect(tester.takeException(), isNull);
          }

          // ==========================================
          // 화면 종료 이후 추가 시간 경과
          // ==========================================
          await pumpProfileAsync(tester, duration: const Duration(seconds: 10));

          await pumpProfileAsync(tester);

          expect(find.text('이전 화면'), findsOneWidget);

          expect(find.byType(MemberProfileScreen), findsNothing);

          expect(requestCount, 1);

          // 기존 인증정보 및 앱 데이터 유지
          final afterResponse = await profile_test.capturePreferencesSnapshot();

          expect(afterResponse, equals(before));

          expect(tester.takeException(), isNull);
        } finally {
          // 테스트 실패 시에도 미완료 응답 정리
          if (!pendingResponse.isCompleted) {
            pendingResponse.complete(
              profile_test.jsonResponse(
                isAdmin
                    ? profile_test.adminProfileJson()
                    : profile_test.customerProfileJson(),
              ),
            );
          }

          await pumpProfileAsync(tester);
        }
      },
    );

    // ==========================================
    // 전체 화면 종료 이후 최종 검증
    // ==========================================
    final afterDispose = await profile_test.capturePreferencesSnapshot();

    expect(afterDispose, equals(before));

    expect(requestCount, 1);

    expect(tester.takeException(), isNull);
  }

  // ==========================================
  // 153-15-6-4-4-11-5-8-2단계:
  // 재시도 요청 중 화면 종료 보호
  //
  // 최초 조회 실패
  // 재시도 요청 중 화면 종료
  // 종료된 화면의 비동기 응답 처리 차단
  // 기존 인증정보 및 앱 데이터 보호
  // ==========================================
  Future<void> expectDisposedRetryResponseProtection(
    WidgetTester tester, {
    required void Function(Completer<http.Response> pendingResponse)
    completeResponse,
    bool isAdmin = false,
  }) async {
    final before = await profile_test.capturePreferencesSnapshot();

    final pendingResponse = Completer<http.Response>();

    final expectedToken = isAdmin
        ? profile_test.adminToken
        : profile_test.customerToken;

    await runProfileScreenTest(
      tester,
      onRequest: (request) async {
        // 최초 조회는 서버 오류 발생
        if (requestCount == 1) {
          return profile_test.jsonResponse({
            'message': '테스트 서버 오류',
          }, statusCode: 500);
        }

        // 재시도 요청은 응답 대기
        if (requestCount == 2) {
          return pendingResponse.future;
        }

        fail('허용되지 않은 추가 HTTP 요청 발생');
      },
      verify: () async {
        try {
          // ==========================================
          // 최초 조회 실패 및 오류 화면 확인
          // ==========================================
          await pumpUntilFound(tester, find.text('다시 시도'));

          expect(requestCount, 1);

          expect(find.text('회원정보를 불러오지 못했어요.'), findsOneWidget);

          expect(find.text('010-0000-0002'), findsNothing);

          expect(find.text('010-0000-0001'), findsNothing);

          final afterFirstFailure = await profile_test
              .capturePreferencesSnapshot();

          expect(afterFirstFailure, equals(before));

          // ==========================================
          // 다시 시도 버튼 클릭
          // ==========================================
          await tester.ensureVisible(find.text('다시 시도'));

          await tester.tap(find.text('다시 시도'));

          // 두 번째 HTTP 요청 시작 대기
          for (int i = 0; i < 50 && requestCount < 2; i++) {
            await pumpProfileAsync(tester);
          }

          expect(requestCount, 2);
          expect(capturedRequests.length, 2);

          // 최초 조회 및 재시도 요청 검증
          for (final request in capturedRequests) {
            expect(request.method, 'GET');

            expect(request.url.path, '/api/members/me');

            expect(request.headers['authorization'], 'Bearer $expectedToken');
          }

          // 재시도 응답 대기 상태 확인
          expect(find.byType(MemberProfileScreen), findsOneWidget);

          expect(find.byType(CircularProgressIndicator), findsOneWidget);

          expect(find.text('다시 시도'), findsNothing);

          expect(pendingResponse.isCompleted, isFalse);

          // 재시도 중에도 개인정보 미표시
          expect(find.text('010-0000-0002'), findsNothing);

          expect(find.text('010-0000-0001'), findsNothing);

          final beforeDispose = await profile_test.capturePreferencesSnapshot();

          expect(beforeDispose, equals(before));

          // ==========================================
          // 재시도 응답 이전 화면 종료
          // ==========================================
          await tester.pumpWidget(
            const MaterialApp(
              home: Scaffold(body: Center(child: Text('이전 화면'))),
            ),
          );

          await tester.pump();

          expect(find.byType(MemberProfileScreen), findsNothing);

          expect(find.text('이전 화면'), findsOneWidget);

          expect(pendingResponse.isCompleted, isFalse);

          expect(tester.takeException(), isNull);

          // ==========================================
          // 화면 종료 이후 재시도 응답 도착
          // ==========================================
          completeResponse(pendingResponse);

          expect(pendingResponse.isCompleted, isTrue);

          // 비동기 응답 처리 시간 확보
          for (int i = 0; i < 10; i++) {
            await pumpProfileAsync(tester);

            // 종료된 내 정보 화면 재표시 방지
            expect(find.byType(MemberProfileScreen), findsNothing);

            // 현재 화면 유지
            expect(find.text('이전 화면'), findsOneWidget);

            // 고객 및 관리자 개인정보 미표시
            for (final personalText in const [
              '테스트손님',
              '테스트손님 님',
              '010-0000-0002',
              '테스트관리자',
              '테스트관리자 님',
              '010-0000-0001',
              '기본 회원정보',
            ]) {
              expect(find.text(personalText), findsNothing);
            }

            // 종료된 화면의 오류 안내 표시 방지
            expect(find.text('다시 시도'), findsNothing);

            expect(find.text('회원정보를 불러오지 못했어요.'), findsNothing);

            expect(find.text('로그인 정보를 확인해주세요.'), findsNothing);

            expect(find.byType(CircularProgressIndicator), findsNothing);

            // 최초 조회 및 재시도 외 추가 요청 금지
            expect(requestCount, 2);

            // setState after dispose 등 예외 방지
            expect(tester.takeException(), isNull);
          }

          // ==========================================
          // 화면 종료 이후 추가 시간 경과
          // ==========================================
          await pumpProfileAsync(tester, duration: const Duration(seconds: 10));

          await pumpProfileAsync(tester);

          expect(find.text('이전 화면'), findsOneWidget);

          expect(find.byType(MemberProfileScreen), findsNothing);

          expect(requestCount, 2);
          expect(capturedRequests.length, 2);

          // 기존 로그인 정보 및 앱 데이터 보호
          final afterResponse = await profile_test.capturePreferencesSnapshot();

          expect(afterResponse, equals(before));

          expect(tester.takeException(), isNull);
        } finally {
          // 테스트 실패 시에도 미완료 응답 정리
          if (!pendingResponse.isCompleted) {
            pendingResponse.complete(
              profile_test.jsonResponse(
                isAdmin
                    ? profile_test.adminProfileJson()
                    : profile_test.customerProfileJson(),
              ),
            );
          }

          await pumpProfileAsync(tester);
        }
      },
    );

    // ==========================================
    // 전체 화면 종료 이후 최종 검증
    // ==========================================
    final afterDispose = await profile_test.capturePreferencesSnapshot();

    expect(afterDispose, equals(before));

    expect(requestCount, 2);

    expect(tester.takeException(), isNull);
  }

  // ==========================================
  // 153-15-6-4-4-11-5-8-3단계:
  // 비활성화 중 서버 응답 도착 보호
  //
  // 회원정보 조회 중 백그라운드 전환
  // 백그라운드 중 정상 응답 도착
  // 개인정보 표시 차단
  // 앱 복귀 시 세션 재확인
  // ==========================================
  Future<void> expectInactiveResponseProtection(
    WidgetTester tester, {
    bool isAdmin = false,
    bool isRetry = false,
    bool changeSessionBeforeResponse = false,
    bool changeSessionAfterResponse = false,
  }) async {
    final before = await profile_test.capturePreferencesSnapshot();

    var expectedSnapshot = before;

    final pendingResponse = Completer<http.Response>();

    final expectedName = isAdmin ? '테스트관리자' : '테스트손님';

    final expectedPhone = isAdmin ? '010-0000-0001' : '010-0000-0002';

    final expectedToken = isAdmin
        ? profile_test.adminToken
        : profile_test.customerToken;

    final expectedRequestCount = isRetry ? 2 : 1;

    final profileJson = isAdmin
        ? profile_test.adminProfileJson()
        : profile_test.customerProfileJson();

    // ==========================================
    // 개인정보 미표시 공통 확인
    // ==========================================
    void expectNoPersonalInformation() {
      for (final personalText in const [
        '테스트손님',
        '테스트손님 님',
        '010-0000-0002',
        '테스트관리자',
        '테스트관리자 님',
        '010-0000-0001',
        '기본 회원정보',
        '확인',
      ]) {
        expect(find.text(personalText), findsNothing);
      }
    }

    // ==========================================
    // 테스트용 세션 변경
    // ==========================================
    Future<void> changeSavedSession() async {
      final prefs = await SharedPreferences.getInstance();

      final tokenParts = expectedToken.split('.');

      expect(tokenParts.length, 3);

      final newToken =
          '${tokenParts[0]}.${tokenParts[1]}.bmV3LWluYWN0aXZlLXJlc3BvbnNl';

      expect(newToken, isNot(expectedToken));

      await prefs.setString('jwt_token', newToken);

      expectedSnapshot = await profile_test.capturePreferencesSnapshot();

      expect(expectedSnapshot, isNot(equals(before)));
    }

    await runProfileScreenTest(
      tester,
      onRequest: (request) async {
        // 재시도 테스트에서는 최초 조회 실패
        if (isRetry && requestCount == 1) {
          return profile_test.jsonResponse({
            'message': '테스트 서버 오류',
          }, statusCode: 500);
        }

        // 정상 조회 또는 재시도 응답 대기
        if (requestCount == expectedRequestCount) {
          return pendingResponse.future;
        }

        fail('허용되지 않은 추가 HTTP 요청 발생');
      },
      verify: () async {
        try {
          // ==========================================
          // 재시도 테스트인 경우 최초 오류 확인
          // ==========================================
          if (isRetry) {
            await pumpUntilFound(tester, find.text('다시 시도'));

            expect(requestCount, 1);

            await tester.ensureVisible(find.text('다시 시도'));

            await tester.tap(find.text('다시 시도'));
          }

          // ==========================================
          // HTTP 요청 시작 대기
          // ==========================================
          for (int i = 0; i < 50 && requestCount < expectedRequestCount; i++) {
            await pumpProfileAsync(tester);
          }

          expect(requestCount, expectedRequestCount);

          expect(capturedRequests.length, expectedRequestCount);

          for (final request in capturedRequests) {
            expect(request.method, 'GET');

            expect(request.url.path, '/api/members/me');

            expect(request.headers['authorization'], 'Bearer $expectedToken');
          }

          // 서버 응답 대기 상태 확인
          expect(find.byType(MemberProfileScreen), findsOneWidget);

          expect(find.byType(CircularProgressIndicator), findsOneWidget);

          expect(pendingResponse.isCompleted, isFalse);

          expectNoPersonalInformation();

          // ==========================================
          // 서버 응답 이전 백그라운드 전환
          // ==========================================
          for (final state in const [
            AppLifecycleState.inactive,
            AppLifecycleState.hidden,
            AppLifecycleState.paused,
          ]) {
            tester.binding.handleAppLifecycleStateChanged(state);

            await tester.pump();

            // 아직 응답 대기 중이므로
            // 개인정보 미표시 여부만 확인
            expectNoPersonalInformation();

            expect(pendingResponse.isCompleted, isFalse);
          }

          expect(tester.binding.lifecycleState, AppLifecycleState.paused);

          // 응답 도착 전 세션 변경
          if (changeSessionBeforeResponse) {
            await changeSavedSession();
          }

          // ==========================================
          // 백그라운드 상태에서 서버 응답 도착
          // ==========================================
          pendingResponse.complete(profile_test.jsonResponse(profileJson));

          expect(pendingResponse.isCompleted, isTrue);

          // ==========================================
          // 153-15-6-4-4-11-5-8-3-1단계:
          // 비활성화 상태 프레임 갱신 검증
          //
          // paused 상태에서는 일반 프레임 갱신이
          // 제한될 수 있으므로 테스트에서 강제 갱신
          // 실제 앱 생명주기 상태는 변경하지 않음
          // ==========================================
          for (int i = 0; i < 10; i++) {
            await pumpProfileAsync(tester);

            // 테스트 전용 강제 프레임 갱신
            tester.binding.scheduleForcedFrame();

            await tester.pump();

            // 앱은 여전히 paused 상태여야 함
            expect(tester.binding.lifecycleState, AppLifecycleState.paused);

            // 강제 갱신 이후에도 개인정보 미표시
            expectNoPersonalInformation();

            expect(requestCount, expectedRequestCount);

            expect(tester.takeException(), isNull);
          }

          if (changeSessionBeforeResponse) {
            // 응답 도착 전 세션이 변경된 경우
            // 세션 변경 보호 화면 표시
            await expectSessionProtectionContent(tester);
          } else {
            // 정상 응답이지만 앱 비활성화 상태
            await pumpUntilFound(tester, find.text('개인정보를 보호하고 있어요.'));

            expectProfileVisibilityBlocked(tester);
          }

          // 정상 응답 처리 이후 세션 변경
          if (changeSessionAfterResponse) {
            await changeSavedSession();
          }

          // ==========================================
          // 백그라운드 상태에서 추가 시간 경과
          // ==========================================
          for (int i = 0; i < 3; i++) {
            await pumpProfileAsync(
              tester,
              duration: const Duration(seconds: 2),
            );

            await pumpProfileAsync(tester);

            expectNoPersonalInformation();

            expect(requestCount, expectedRequestCount);

            final current = await profile_test.capturePreferencesSnapshot();

            expect(current, equals(expectedSnapshot));
          }

          // ==========================================
          // 앱 활성화 상태로 복귀
          // ==========================================
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );

          await tester.pump();

          expect(tester.binding.lifecycleState, AppLifecycleState.resumed);

          if (changeSessionBeforeResponse || changeSessionAfterResponse) {
            // 변경된 세션에서는 복귀 직후에도
            // 이전 개인정보 표시 금지
            expectNoPersonalInformation();

            for (int i = 0; i < 50; i++) {
              expectNoPersonalInformation();

              if (find.text('로그인 정보를 확인해주세요.').evaluate().isNotEmpty) {
                break;
              }

              await pumpProfileAsync(tester);

              expectNoPersonalInformation();
            }

            await expectSessionProtectionContent(tester);

            expectNoPersonalInformation();
          } else {
            // 정상 세션 재확인 후 회원정보 표시
            await pumpUntilFound(tester, find.text(expectedPhone));

            expect(find.text(expectedName), findsOneWidget);

            expect(find.text('$expectedName 님'), findsOneWidget);

            expect(find.text(expectedPhone), findsOneWidget);

            expect(find.text('기본 회원정보'), findsOneWidget);

            expect(find.text('확인'), findsOneWidget);

            expect(find.text('개인정보를 보호하고 있어요.'), findsNothing);

            expect(find.text('로그인 정보를 확인해주세요.'), findsNothing);

            expect(
              find.text(isAdmin ? '010-0000-0002' : '010-0000-0001'),
              findsNothing,
            );
          }

          // ==========================================
          // 앱 복귀 이후 추가 시간 경과
          // ==========================================
          await pumpProfileAsync(tester, duration: const Duration(seconds: 6));

          await pumpProfileAsync(tester);

          if (changeSessionBeforeResponse || changeSessionAfterResponse) {
            await expectSessionProtectionContent(tester);

            expectNoPersonalInformation();
          } else {
            expect(find.text(expectedPhone), findsOneWidget);
          }

          // 추가 HTTP 요청 방지
          expect(requestCount, expectedRequestCount);

          expect(capturedRequests.length, expectedRequestCount);

          // 기존 또는 변경된 세션 정보 보호
          final afterResume = await profile_test.capturePreferencesSnapshot();

          expect(afterResume, equals(expectedSnapshot));

          expect(tester.takeException(), isNull);
        } finally {
          // 테스트 실패 시에도 미완료 응답 정리
          if (!pendingResponse.isCompleted) {
            pendingResponse.complete(profile_test.jsonResponse(profileJson));
          }

          await pumpProfileAsync(tester);
        }
      },
    );

    // ==========================================
    // 화면 종료 이후 최종 검증
    // ==========================================
    expect(find.byType(MemberProfileScreen), findsNothing);

    await tester.pump(const Duration(seconds: 10));

    expect(requestCount, expectedRequestCount);

    final afterDispose = await profile_test.capturePreferencesSnapshot();

    expect(afterDispose, equals(expectedSnapshot));

    expect(tester.takeException(), isNull);
  }

  // ==========================================
  // 153-15-6-4-4-11-5-8-4단계:
  // 화면 재진입 및 이전 응답 간섭 방지
  //
  // 첫 번째 화면 조회 중 종료
  // 두 번째 화면 재진입 및 정상 조회
  // 이전 화면의 지연 응답 처리 차단
  // 최신 회원정보 및 인증정보 보호
  // ==========================================
  Future<void> expectReopenedProfileProtection(
    WidgetTester tester, {
    required void Function(Completer<http.Response> pendingResponse)
    completeOldResponse,
    bool switchToAdmin = false,
    bool oldResponseFirst = false,
  }) async {
    final before = await profile_test.capturePreferencesSnapshot();

    var expectedSnapshot = before;

    final oldPendingResponse = Completer<http.Response>();

    final newPendingResponse = Completer<http.Response>();

    final expectedName = switchToAdmin ? '테스트관리자' : '최신테스트손님';

    final expectedPhone = switchToAdmin ? '010-0000-0001' : '010-1234-5678';

    final expectedToken = switchToAdmin
        ? profile_test.adminToken
        : profile_test.customerToken;

    // 동일 회원 재진입 테스트에서는
    // 이전 응답과 최신 응답을 구분하기 위해
    // 테스트용 이름 및 전화번호를 다르게 설정
    final newProfileJson = switchToAdmin
        ? profile_test.adminProfileJson()
        : {'memberId': 6, 'name': '최신테스트손님', 'phoneNumber': '01012345678'};

    // ==========================================
    // 이전 회원정보 미표시 확인
    // ==========================================
    void expectOldProfileHidden() {
      expect(find.text('테스트손님'), findsNothing);

      expect(find.text('테스트손님 님'), findsNothing);

      expect(find.text('010-0000-0002'), findsNothing);
    }

    // ==========================================
    // 최신 회원정보 정상 표시 확인
    // ==========================================
    void expectLatestProfile() {
      expect(find.byType(MemberProfileScreen), findsOneWidget);

      expect(find.text(expectedName), findsOneWidget);

      expect(find.text('$expectedName 님'), findsOneWidget);

      expect(find.text(expectedPhone), findsOneWidget);

      expect(find.text('기본 회원정보'), findsOneWidget);

      expect(find.text('확인'), findsOneWidget);

      expect(find.text('다시 시도'), findsNothing);

      expect(find.text('회원정보를 불러오지 못했어요.'), findsNothing);

      expect(find.text('로그인 정보를 확인해주세요.'), findsNothing);

      expect(find.text('개인정보를 보호하고 있어요.'), findsNothing);

      expect(find.byType(CircularProgressIndicator), findsNothing);

      expectOldProfileHidden();

      expect(requestCount, 2);

      expect(tester.takeException(), isNull);
    }

    await runProfileScreenTest(
      tester,
      onRequest: (request) async {
        // 첫 번째 화면의 조회 요청
        if (requestCount == 1) {
          return oldPendingResponse.future;
        }

        // 두 번째 화면의 조회 요청
        if (requestCount == 2) {
          return newPendingResponse.future;
        }

        fail('허용되지 않은 추가 HTTP 요청 발생');
      },
      verify: () async {
        try {
          // ==========================================
          // 첫 번째 화면 HTTP 요청 시작 대기
          // ==========================================
          for (int i = 0; i < 50 && requestCount == 0; i++) {
            await pumpProfileAsync(tester);
          }

          expect(requestCount, 1);

          expect(capturedRequests.single.method, 'GET');

          expect(capturedRequests.single.url.path, '/api/members/me');

          expect(
            capturedRequests.single.headers['authorization'],
            'Bearer ${profile_test.customerToken}',
          );

          expect(find.byType(CircularProgressIndicator), findsOneWidget);

          expect(oldPendingResponse.isCompleted, isFalse);

          expectOldProfileHidden();

          // ==========================================
          // 첫 번째 화면 종료
          // ==========================================
          await tester.pumpWidget(
            const MaterialApp(
              home: Scaffold(body: Center(child: Text('이전 화면'))),
            ),
          );

          await tester.pump();

          expect(find.byType(MemberProfileScreen), findsNothing);

          expect(find.text('이전 화면'), findsOneWidget);

          expect(oldPendingResponse.isCompleted, isFalse);

          expect(tester.takeException(), isNull);

          // ==========================================
          // 계정 변경 테스트인 경우 관리자 전환
          // ==========================================
          if (switchToAdmin) {
            final prefs = await SharedPreferences.getInstance();

            await prefs.setString('member_id', profile_test.adminMemberId);

            await prefs.setString('jwt_token', profile_test.adminToken);

            await prefs.setString('member_role', 'ADMIN');

            await prefs.setString('member_name', '테스트관리자');

            expectedSnapshot = await profile_test.capturePreferencesSnapshot();

            expect(expectedSnapshot, isNot(equals(before)));
          }

          // ==========================================
          // 두 번째 내 정보 화면 진입
          // ==========================================
          await tester.pumpWidget(
            const MaterialApp(home: MemberProfileScreen()),
          );

          await tester.pump();

          for (int i = 0; i < 50 && requestCount < 2; i++) {
            await pumpProfileAsync(tester);
          }

          expect(requestCount, 2);
          expect(capturedRequests.length, 2);

          expect(capturedRequests[1].method, 'GET');

          expect(capturedRequests[1].url.path, '/api/members/me');

          expect(
            capturedRequests[1].headers['authorization'],
            'Bearer $expectedToken',
          );

          expect(find.byType(MemberProfileScreen), findsOneWidget);

          expect(find.byType(CircularProgressIndicator), findsOneWidget);

          expect(oldPendingResponse.isCompleted, isFalse);

          expect(newPendingResponse.isCompleted, isFalse);

          expectOldProfileHidden();

          // ==========================================
          // 이전 응답이 먼저 도착하는 경우
          // ==========================================
          if (oldResponseFirst) {
            completeOldResponse(oldPendingResponse);

            expect(oldPendingResponse.isCompleted, isTrue);

            for (int i = 0; i < 10; i++) {
              await pumpProfileAsync(tester);

              // 두 번째 화면은 계속 응답 대기
              expect(find.byType(CircularProgressIndicator), findsOneWidget);

              expectOldProfileHidden();

              expect(find.text(expectedPhone), findsNothing);

              expect(find.text('다시 시도'), findsNothing);

              expect(find.text('로그인 정보를 확인해주세요.'), findsNothing);

              expect(requestCount, 2);

              expect(tester.takeException(), isNull);
            }

            expect(newPendingResponse.isCompleted, isFalse);
          }

          // ==========================================
          // 두 번째 화면 정상 응답 도착
          // ==========================================
          newPendingResponse.complete(
            profile_test.jsonResponse(newProfileJson),
          );

          await pumpUntilFound(tester, find.text(expectedPhone));

          expectLatestProfile();

          // ==========================================
          // 최신 회원정보 표시 이후 이전 응답 도착
          // ==========================================
          if (!oldResponseFirst) {
            expect(oldPendingResponse.isCompleted, isFalse);

            completeOldResponse(oldPendingResponse);
          }

          expect(oldPendingResponse.isCompleted, isTrue);

          expect(newPendingResponse.isCompleted, isTrue);

          // 이전 응답 처리 이후에도
          // 두 번째 화면의 최신 회원정보 유지
          for (int i = 0; i < 10; i++) {
            await pumpProfileAsync(tester);

            expectLatestProfile();
          }

          // ==========================================
          // 세션 확인 타이머 동작 이후에도 정상 유지
          // ==========================================
          for (int i = 0; i < 3; i++) {
            await pumpProfileAsync(
              tester,
              duration: const Duration(seconds: 2),
            );

            await pumpProfileAsync(tester);

            expectLatestProfile();

            final current = await profile_test.capturePreferencesSnapshot();

            expect(current, equals(expectedSnapshot));
          }

          expect(requestCount, 2);
          expect(capturedRequests.length, 2);

          final beforeDispose = await profile_test.capturePreferencesSnapshot();

          expect(beforeDispose, equals(expectedSnapshot));

          expect(tester.takeException(), isNull);
        } finally {
          // 테스트 실패 시 미완료 응답 정리
          if (!oldPendingResponse.isCompleted) {
            oldPendingResponse.complete(
              profile_test.jsonResponse(profile_test.customerProfileJson()),
            );
          }

          if (!newPendingResponse.isCompleted) {
            newPendingResponse.complete(
              profile_test.jsonResponse(newProfileJson),
            );
          }

          await pumpProfileAsync(tester);
        }
      },
    );

    // ==========================================
    // 두 번째 화면 종료 이후 최종 검증
    // ==========================================
    expect(find.byType(MemberProfileScreen), findsNothing);

    await tester.pump(const Duration(seconds: 10));

    expect(requestCount, 2);

    final afterDispose = await profile_test.capturePreferencesSnapshot();

    expect(afterDispose, equals(expectedSnapshot));

    expect(tester.takeException(), isNull);
  }

  // ==========================================
  // 153-15-6-4-4-11-5-9-1단계:
  // 다양한 화면 크기에서 회원정보 표시 검증
  //
  // 화면 크기별 레이아웃 보호
  // RenderFlex overflow 방지
  // 스크롤 및 확인 버튼 접근성
  // 기존 인증정보 및 앱 데이터 보호
  // ==========================================
  Future<void> expectProfileResponsiveLayout(
    WidgetTester tester, {
    required Size screenSize,
    bool isAdmin = false,

    // 153-15-6-4-4-11-5-9-2단계:
    // 긴 이름 및 큰 글자 크기 검증
    String? customName,
    double textScaleFactor = 1.0,
  }) async {
    final before = await profile_test.capturePreferencesSnapshot();

    // 153-15-6-4-4-11-5-9-2단계:
    // 테스트용 긴 이름 지원
    final expectedName = customName ?? (isAdmin ? '테스트관리자' : '테스트손님');

    final expectedPhone = isAdmin ? '010-0000-0001' : '010-0000-0002';

    final expectedToken = isAdmin
        ? profile_test.adminToken
        : profile_test.customerToken;

    // ==========================================
    // 테스트용 화면 크기 설정
    // ==========================================
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = screenSize;

    // 153-15-6-4-4-11-5-9-2단계:
    // 사용자 글자 크기 설정 재현
    tester.platformDispatcher.textScaleFactorTestValue = textScaleFactor;

    // 테스트 종료 후 기본 화면 크기 및
    // 글자 크기 설정 복원
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();

      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });

    await runProfileScreenTest(
      tester,
      onRequest: (request) async {
        // 153-15-6-4-4-11-5-9-2단계:
        // 테스트용 회원정보 생성
        final profileJson = <String, dynamic>{
          ...(isAdmin
              ? profile_test.adminProfileJson()
              : profile_test.customerProfileJson()),
          'name': expectedName,
        };

        return profile_test.jsonResponse(profileJson);
      },
      verify: () async {
        // ==========================================
        // 회원정보 정상 조회 대기
        // ==========================================
        await pumpUntilFound(tester, find.text(expectedPhone));

        expect(find.byType(MemberProfileScreen), findsOneWidget);

        expect(find.text('내 정보'), findsOneWidget);

        expect(requestCount, 1);

        expect(capturedRequests.single.method, 'GET');

        expect(capturedRequests.single.url.path, '/api/members/me');

        expect(
          capturedRequests.single.headers['authorization'],
          'Bearer $expectedToken',
        );

        // ==========================================
        // 실제 적용된 논리적 화면 크기 확인
        // ==========================================
        final screenContext = tester.element(find.byType(MemberProfileScreen));

        expect(MediaQuery.sizeOf(screenContext), equals(screenSize));

        // ==========================================
        // 153-15-6-4-4-11-5-9-2단계:
        // 실제 적용된 글자 크기 확인
        // ==========================================
        final textScaler = MediaQuery.textScalerOf(screenContext);

        expect(textScaler.scale(16.0), closeTo(16.0 * textScaleFactor, 0.01));

        expect(tester.takeException(), isNull);

        // ==========================================
        // 회원정보 및 주요 UI 요소 확인
        // ==========================================
        expect(find.text('$expectedName 님'), findsOneWidget);

        expect(find.text('기본 회원정보'), findsOneWidget);

        expect(find.text('이름'), findsOneWidget);

        expect(find.text(expectedName), findsOneWidget);

        expect(find.text('휴대폰 번호'), findsOneWidget);

        expect(find.text(expectedPhone), findsOneWidget);

        expect(find.text('확인'), findsOneWidget);

        expect(find.byType(SingleChildScrollView), findsOneWidget);

        // 오류 및 보호 화면 미표시
        expect(find.text('다시 시도'), findsNothing);

        expect(find.text('로그인 정보를 확인해주세요.'), findsNothing);

        expect(find.text('개인정보를 보호하고 있어요.'), findsNothing);

        expect(find.byType(CircularProgressIndicator), findsNothing);

        // 다른 계정의 개인정보 미표시
        expect(
          find.text(isAdmin ? '010-0000-0002' : '010-0000-0001'),
          findsNothing,
        );

        // 레이아웃 오류 확인
        expect(tester.takeException(), isNull);

        // ==========================================
        // 휴대폰 번호 표시 위치 접근 가능 여부
        // ==========================================
        await tester.ensureVisible(find.text(expectedPhone));

        await tester.pump();

        expect(find.text(expectedPhone).hitTestable(), findsOneWidget);

        expect(tester.takeException(), isNull);

        // ==========================================
        // 확인 버튼 스크롤 접근성 확인
        // ==========================================
        await tester.ensureVisible(find.text('확인'));

        await tester.pump();

        expect(find.text('확인').hitTestable(), findsOneWidget);

        // 확인 버튼의 표시 영역 확인
        final confirmRect = tester.getRect(find.text('확인'));

        expect(confirmRect.left, greaterThanOrEqualTo(0));

        expect(confirmRect.right, lessThanOrEqualTo(screenSize.width));

        expect(confirmRect.top, greaterThanOrEqualTo(0));

        expect(confirmRect.bottom, lessThanOrEqualTo(screenSize.height));

        expect(tester.takeException(), isNull);

        // ==========================================
        // 다시 상단 회원정보 접근
        // ==========================================
        await tester.ensureVisible(find.text('$expectedName 님'));

        await tester.pump();

        expect(find.text('$expectedName 님').hitTestable(), findsOneWidget);

        expect(tester.takeException(), isNull);

        // ==========================================
        // 세션 확인 이후에도 화면 정상 유지
        // ==========================================
        await pumpProfileAsync(tester, duration: const Duration(seconds: 2));

        await pumpProfileAsync(tester);

        expect(find.text(expectedName), findsOneWidget);

        expect(find.text(expectedPhone), findsOneWidget);

        expect(requestCount, 1);

        final current = await profile_test.capturePreferencesSnapshot();

        expect(current, equals(before));

        expect(tester.takeException(), isNull);
      },
    );

    // ==========================================
    // 화면 종료 이후 최종 확인
    // ==========================================
    expect(find.byType(MemberProfileScreen), findsNothing);

    expect(requestCount, 1);

    final afterDispose = await profile_test.capturePreferencesSnapshot();

    expect(afterDispose, equals(before));

    expect(tester.takeException(), isNull);
  }

  // ==========================================
  // 153-15-6-4-4-11-5-9-3단계:
  // 작은 화면 오류 및 개인정보 보호 UI 검증
  //
  // 화면 크기 및 글자 확대 대응
  // 오류 안내 문구 접근성
  // 재시도 및 이전 화면 버튼 접근성
  // 개인정보 미표시 및 기존 데이터 보호
  // ==========================================
  Future<void> expectProfileErrorResponsiveLayout(
    WidgetTester tester, {
    required Size screenSize,
    required Future<http.Response> Function(http.Request request) onRequest,
    double textScaleFactor = 1.0,
    bool expectSessionProtection = false,
    String? expectedErrorMessage,
  }) async {
    final before = await profile_test.capturePreferencesSnapshot();

    // ==========================================
    // 테스트용 화면 크기 및 글자 배율 설정
    // ==========================================
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = screenSize;

    tester.platformDispatcher.textScaleFactorTestValue = textScaleFactor;

    // 테스트 종료 후 기존 환경 복원
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();

      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });

    // ==========================================
    // 개인정보 미표시 공통 검증
    // ==========================================
    void expectPersonalInformationHidden() {
      expect(find.text('테스트손님'), findsNothing);

      expect(find.text('테스트손님 님'), findsNothing);

      expect(find.text('테스트관리자'), findsNothing);

      expect(find.text('테스트관리자 님'), findsNothing);

      expect(find.text('010-0000-0002'), findsNothing);

      expect(find.text('010-0000-0001'), findsNothing);

      expect(find.text('기본 회원정보'), findsNothing);

      expect(find.text('확인'), findsNothing);
    }

    // ==========================================
    // 스크롤 및 화면 내 접근 가능 여부 확인
    // ==========================================
    Future<void> expectContentAccessible(Finder finder) async {
      expect(finder, findsOneWidget);

      await tester.ensureVisible(finder);
      await tester.pump();

      expect(finder.hitTestable(), findsOneWidget);

      expect(tester.takeException(), isNull);
    }

    // ==========================================
    // 버튼 표시 영역 검증
    // ==========================================
    Future<void> expectButtonAccessible(Finder finder) async {
      await expectContentAccessible(finder);

      final buttonRect = tester.getRect(finder);

      expect(buttonRect.left, greaterThanOrEqualTo(0));

      expect(buttonRect.right, lessThanOrEqualTo(screenSize.width));

      expect(buttonRect.top, greaterThanOrEqualTo(0));

      expect(buttonRect.bottom, lessThanOrEqualTo(screenSize.height));

      expect(tester.takeException(), isNull);
    }

    await runProfileScreenTest(
      tester,
      onRequest: onRequest,
      verify: () async {
        // ==========================================
        // 오류 또는 인증 보호 화면 표시 대기
        // ==========================================
        final titleFinder = find.text(
          expectSessionProtection ? '로그인 정보를 확인해주세요.' : '회원정보를 불러오지 못했어요.',
        );

        await pumpUntilFound(tester, titleFinder);

        expect(find.byType(MemberProfileScreen), findsOneWidget);

        expect(find.text('내 정보'), findsOneWidget);

        expect(requestCount, 1);
        expect(capturedRequests.length, 1);

        expect(capturedRequests.single.method, 'GET');

        expect(capturedRequests.single.url.path, '/api/members/me');

        expect(
          capturedRequests.single.headers['authorization'],
          'Bearer ${profile_test.customerToken}',
        );

        // ==========================================
        // 실제 화면 크기 및 글자 배율 확인
        // ==========================================
        final screenContext = tester.element(find.byType(MemberProfileScreen));

        expect(MediaQuery.sizeOf(screenContext), equals(screenSize));

        expect(
          MediaQuery.textScalerOf(screenContext).scale(16.0),
          closeTo(16.0 * textScaleFactor, 0.01),
        );

        expect(find.byType(SingleChildScrollView), findsOneWidget);

        expect(find.byType(CircularProgressIndicator), findsNothing);

        expectPersonalInformationHidden();

        expect(tester.takeException(), isNull);

        // ==========================================
        // 상단 오류 안내 제목 접근성 확인
        // ==========================================
        await expectContentAccessible(titleFinder);

        // ==========================================
        // 인증정보 보호 화면 검증
        // ==========================================
        if (expectSessionProtection) {
          expect(find.text('다시 시도'), findsNothing);

          expect(find.text('회원정보를 불러오지 못했어요.'), findsNothing);

          final protectionMessageFinder = find.textContaining(
            '개인정보 보호를 위해 현재 회원정보 조회를 중단했습니다.',
          );

          await expectContentAccessible(protectionMessageFinder);

          expect(
            find.text('이전 화면으로 돌아가 로그인 상태를 확인한 후 다시 이용해주세요.'),
            findsOneWidget,
          );
        } else {
          // ==========================================
          // 일반 오류 화면 검증
          // ==========================================
          expect(find.text('로그인 정보를 확인해주세요.'), findsNothing);

          if (expectedErrorMessage != null) {
            await expectContentAccessible(find.text(expectedErrorMessage));
          }

          final retryButtonFinder = find.widgetWithText(
            ElevatedButton,
            '다시 시도',
          );

          await expectButtonAccessible(retryButtonFinder);

          final retryButton = tester.widget<ElevatedButton>(retryButtonFinder);

          expect(retryButton.onPressed, isNotNull);
        }

        // ==========================================
        // 이전 화면으로 돌아가기 버튼 검증
        // ==========================================
        final backButtonFinder = expectSessionProtection
            ? find.widgetWithText(ElevatedButton, '이전 화면으로 돌아가기')
            : find.widgetWithText(OutlinedButton, '이전 화면으로 돌아가기');

        await expectButtonAccessible(backButtonFinder);

        if (expectSessionProtection) {
          final backButton = tester.widget<ElevatedButton>(backButtonFinder);

          expect(backButton.onPressed, isNotNull);
        } else {
          final backButton = tester.widget<OutlinedButton>(backButtonFinder);

          expect(backButton.onPressed, isNotNull);
        }

        // ==========================================
        // 다시 상단 안내 문구 접근
        // ==========================================
        await expectContentAccessible(titleFinder);

        expectPersonalInformationHidden();

        // ==========================================
        // 시간 경과 후에도 오류 상태 유지
        // 불필요한 자동 재조회 방지
        // ==========================================
        for (int i = 0; i < 3; i++) {
          await pumpProfileAsync(tester, duration: const Duration(seconds: 2));

          expect(titleFinder, findsOneWidget);

          expectPersonalInformationHidden();

          expect(requestCount, 1);

          expect(tester.takeException(), isNull);
        }

        final current = await profile_test.capturePreferencesSnapshot();

        expect(current, equals(before));

        expect(requestCount, 1);
        expect(tester.takeException(), isNull);
      },
    );

    // ==========================================
    // 화면 종료 이후 최종 보호 확인
    // ==========================================
    expect(find.byType(MemberProfileScreen), findsNothing);

    await tester.pump(const Duration(seconds: 10));

    expect(requestCount, 1);

    final afterDispose = await profile_test.capturePreferencesSnapshot();

    expect(afterDispose, equals(before));

    expect(tester.takeException(), isNull);
  }

  // ==========================================
  // 153-15-6-4-4-11-5-9-4단계:
  // 직접 스크롤 및 버튼 조작 검증
  //
  // 실제 드래그 동작 재현
  // 작은 화면 하단 버튼 접근
  // 오류 화면 재시도 버튼 직접 클릭
  // 정상 회원정보 복원 및 기존 데이터 보호
  // ==========================================
  Future<void> expectProfileScrollInteraction(
    WidgetTester tester, {
    required Size screenSize,
    double textScaleFactor = 1.0,
    bool retryAfterError = false,
  }) async {
    final before = await profile_test.capturePreferencesSnapshot();

    final expectedRequestCount = retryAfterError ? 2 : 1;

    // ==========================================
    // 테스트용 화면 환경 설정
    // ==========================================
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = screenSize;

    tester.platformDispatcher.textScaleFactorTestValue = textScaleFactor;

    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();

      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });

    // ==========================================
    // 직접 드래그하여 대상 위젯 접근
    // ==========================================
    Future<void> dragUntilAccessible(
      Finder target, {
      required bool scrollDown,
    }) async {
      final scrollViewFinder = find.byType(SingleChildScrollView);

      expect(scrollViewFinder, findsOneWidget);

      expect(target, findsOneWidget);

      final scrollRect = tester.getRect(scrollViewFinder);

      final dragDistance = scrollRect.height * 0.45;

      for (int i = 0; i < 30; i++) {
        if (target.hitTestable().evaluate().isNotEmpty) {
          break;
        }

        await tester.drag(
          scrollViewFinder,
          Offset(0, scrollDown ? -dragDistance : dragDistance),
        );

        await tester.pump(const Duration(milliseconds: 200));

        expect(tester.takeException(), isNull);
      }

      expect(target.hitTestable(), findsOneWidget);

      expect(tester.takeException(), isNull);
    }

    await runProfileScreenTest(
      tester,
      onRequest: (request) async {
        // 재시도 검증인 경우 최초 요청 실패
        if (retryAfterError && requestCount == 1) {
          return profile_test.jsonResponse({
            'message': '테스트 서버 오류',
          }, statusCode: 500);
        }

        if (requestCount == expectedRequestCount) {
          return profile_test.jsonResponse(profile_test.customerProfileJson());
        }

        fail('허용되지 않은 추가 HTTP 요청 발생');
      },
      verify: () async {
        // ==========================================
        // 오류 화면 재시도 버튼 직접 조작
        // ==========================================
        if (retryAfterError) {
          await pumpUntilFound(tester, find.text('회원정보를 불러오지 못했어요.'));

          expect(requestCount, 1);

          expect(find.text('010-0000-0002'), findsNothing);

          final retryButtonFinder = find.widgetWithText(
            ElevatedButton,
            '다시 시도',
          );

          await dragUntilAccessible(retryButtonFinder, scrollDown: true);

          final retryButton = tester.widget<ElevatedButton>(retryButtonFinder);

          expect(retryButton.onPressed, isNotNull);

          // 실제 재시도 버튼 클릭
          await tester.tap(retryButtonFinder);

          await pumpProfileAsync(tester);

          expect(tester.takeException(), isNull);
        }

        // ==========================================
        // 정상 회원정보 표시 확인
        // ==========================================
        await pumpUntilFound(tester, find.text('010-0000-0002'));

        expect(find.text('테스트손님'), findsOneWidget);

        expect(find.text('테스트손님 님'), findsOneWidget);

        expect(find.text('기본 회원정보'), findsOneWidget);

        expect(find.text('다시 시도'), findsNothing);

        expect(find.text('회원정보를 불러오지 못했어요.'), findsNothing);

        expect(find.text('010-0000-0001'), findsNothing);

        expect(requestCount, expectedRequestCount);

        // ==========================================
        // 실제 스크롤 위치 확인
        // ==========================================
        final scrollableFinder = find.descendant(
          of: find.byType(SingleChildScrollView),
          matching: find.byType(Scrollable),
        );

        expect(scrollableFinder, findsOneWidget);

        final scrollableState = tester.state<ScrollableState>(scrollableFinder);

        final position = scrollableState.position;

        expect(position.maxScrollExtent, greaterThan(0));

        // ==========================================
        // 상단 회원정보 직접 스크롤 접근
        // ==========================================
        final greetingFinder = find.text('테스트손님 님');

        await dragUntilAccessible(greetingFinder, scrollDown: false);

        // 실제 스크롤 이동을 확인하기 위해
        // 드래그 동작으로 최상단까지 이동
        for (
          int i = 0;
          i < 30 && position.pixels > position.minScrollExtent + 1;
          i++
        ) {
          await tester.drag(
            find.byType(SingleChildScrollView),
            Offset(0, screenSize.height * 0.4),
          );

          await tester.pump(const Duration(milliseconds: 200));
        }

        expect(position.pixels, closeTo(position.minScrollExtent, 1.0));

        final initialOffset = position.pixels;

        // ==========================================
        // 하단 확인 버튼 직접 스크롤 접근
        // ==========================================
        final confirmButtonFinder = find.widgetWithText(ElevatedButton, '확인');

        await dragUntilAccessible(confirmButtonFinder, scrollDown: true);

        expect(position.pixels, greaterThan(initialOffset));

        final confirmButton = tester.widget<ElevatedButton>(
          confirmButtonFinder,
        );

        expect(confirmButton.onPressed, isNotNull);

        final lowerOffset = position.pixels;

        expect(tester.takeException(), isNull);

        // ==========================================
        // 다시 상단 회원정보로 직접 스크롤
        // ==========================================
        await dragUntilAccessible(greetingFinder, scrollDown: false);

        expect(position.pixels, lessThan(lowerOffset));

        expect(greetingFinder.hitTestable(), findsOneWidget);

        // ==========================================
        // 세션 확인 이후에도 정상 화면 유지
        // ==========================================
        await pumpProfileAsync(tester, duration: const Duration(seconds: 2));

        await pumpProfileAsync(tester);

        expect(find.text('테스트손님'), findsOneWidget);

        expect(find.text('010-0000-0002'), findsOneWidget);

        expect(requestCount, expectedRequestCount);

        expect(capturedRequests.length, expectedRequestCount);

        // 모든 요청의 인증정보 확인
        for (final request in capturedRequests) {
          expect(request.method, 'GET');

          expect(request.url.path, '/api/members/me');

          expect(
            request.headers['authorization'],
            'Bearer ${profile_test.customerToken}',
          );
        }

        final current = await profile_test.capturePreferencesSnapshot();

        expect(current, equals(before));

        expect(tester.takeException(), isNull);
      },
    );

    // ==========================================
    // 화면 종료 이후 최종 검증
    // ==========================================
    expect(find.byType(MemberProfileScreen), findsNothing);

    await tester.pump(const Duration(seconds: 10));

    expect(requestCount, expectedRequestCount);

    final afterDispose = await profile_test.capturePreferencesSnapshot();

    expect(afterDispose, equals(before));

    expect(tester.takeException(), isNull);
  }

  // ==========================================
  // 153-15-6-4-4-11-5-9-5단계:
  // 실제 Navigator 화면 이동 검증
  //
  // Navigator.push 실제 화면 진입
  // 확인 및 이전 화면 버튼 동작
  // AppBar 및 시스템 뒤로가기
  // 이전 화면 입력값 유지
  // 화면 종료 후 지연 응답 보호
  // ==========================================
  Future<void> expectProfileNavigatorProtection(
    WidgetTester tester, {
    bool isAdmin = false,
    int responseStatus = 200,
    String exitMethod = 'confirm',
    bool pendingRequest = false,
  }) async {
    final before = await profile_test.capturePreferencesSnapshot();

    final expectedToken = isAdmin
        ? profile_test.adminToken
        : profile_test.customerToken;

    final expectedName = isAdmin ? '테스트관리자' : '테스트손님';

    final expectedPhone = isAdmin ? '010-0000-0001' : '010-0000-0002';

    final pendingResponse = Completer<http.Response>();

    final inputController = TextEditingController();

    final originalLifecycleState = tester.binding.lifecycleState;

    const savedInput = '기존 화면에서 작성 중인 입력값';

    // ==========================================
    // 테스트용 이전 화면 구성
    // ==========================================
    try {
      await http.runWithClient(
        () async {
          try {
            tester.binding.handleAppLifecycleStateChanged(
              AppLifecycleState.resumed,
            );

            await tester.pumpWidget(
              MaterialApp(
                home: Scaffold(
                  appBar: AppBar(title: const Text('이전 화면')),
                  body: Builder(
                    builder: (context) {
                      return Column(
                        children: [
                          TextField(
                            key: const ValueKey('previous_screen_input'),
                            controller: inputController,
                          ),
                          ElevatedButton(
                            onPressed: () {
                              Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => const MemberProfileScreen(),
                                ),
                              );
                            },
                            child: const Text('내 정보 열기'),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            );

            // ==========================================
            // 이전 화면에 입력값 작성
            // ==========================================
            final inputFinder = find.byKey(
              const ValueKey('previous_screen_input'),
            );

            await tester.enterText(inputFinder, savedInput);

            await tester.pump();

            expect(inputController.text, savedInput);

            expect(requestCount, 0);

            // ==========================================
            // 153-15-6-4-4-11-5-9-5-1단계:
            // 실제 Navigator.push 및 화면 전환 검증
            // ==========================================
            await tester.tap(find.text('내 정보 열기'));

            await tester.pump();

            await pumpUntilFound(tester, find.byType(MemberProfileScreen));

            // ==========================================
            // 내 정보 화면의 실제 Route 확인
            // ==========================================
            final profileContext = tester.element(
              find.byType(MemberProfileScreen),
            );

            final profileRoute = ModalRoute.of(profileContext);

            expect(profileRoute, isNotNull);

            // ==========================================
            // 153-15-6-4-4-11-5-9-5-2단계:
            // 화면 전환 애니메이션 및 프레임 갱신
            // ==========================================
            for (int i = 0; i < 30; i++) {
              await pumpProfileAsync(tester);

              if (profileRoute?.animation?.status ==
                  AnimationStatus.completed) {
                break;
              }
            }

            // 애니메이션 완료 이후 위젯 트리 갱신
            await tester.pump();

            expect(profileRoute?.animation?.status, AnimationStatus.completed);

            expect(profileRoute?.isCurrent, isTrue);

            expect(profileRoute?.isActive, isTrue);

            expect(Navigator.of(profileContext).canPop(), isTrue);

            expect(find.text('내 정보').hitTestable(), findsOneWidget);

            // ==========================================
            // 이전 화면 상태 유지 및 조작 차단 확인
            // ==========================================
            expect(
              find.byKey(
                const ValueKey('previous_screen_input'),
                skipOffstage: false,
              ),
              findsOneWidget,
            );

            expect(find.text('내 정보 열기').hitTestable(), findsNothing);

            expect(inputController.text, savedInput);

            expect(tester.takeException(), isNull);

            // ==========================================
            // HTTP 요청 시작 대기
            // ==========================================
            for (int i = 0; i < 50 && requestCount == 0; i++) {
              await pumpProfileAsync(tester);
            }

            expect(requestCount, 1);

            expect(capturedRequests.single.method, 'GET');

            expect(capturedRequests.single.url.path, '/api/members/me');

            expect(
              capturedRequests.single.headers['authorization'],
              'Bearer $expectedToken',
            );

            // ==========================================
            // 응답 상태별 화면 검증
            // ==========================================
            if (pendingRequest) {
              expect(find.byType(CircularProgressIndicator), findsOneWidget);

              expect(find.text(expectedPhone), findsNothing);

              expect(pendingResponse.isCompleted, isFalse);
            } else if (responseStatus == 200) {
              await pumpUntilFound(tester, find.text(expectedPhone));

              expect(find.text(expectedName), findsOneWidget);

              expect(find.text('$expectedName 님'), findsOneWidget);

              expect(find.text('기본 회원정보'), findsOneWidget);
            } else if (responseStatus == 401) {
              await expectSessionProtectionContent(tester);
            } else {
              await pumpUntilFound(tester, find.text('회원정보를 불러오지 못했어요.'));

              expect(find.text('다시 시도'), findsOneWidget);

              expect(find.text(expectedPhone), findsNothing);
            }

            expect(tester.takeException(), isNull);

            // ==========================================
            // 실제 화면 종료 동작
            // ==========================================
            switch (exitMethod) {
              case 'confirm':
                final confirmFinder = find.widgetWithText(ElevatedButton, '확인');

                await tester.ensureVisible(confirmFinder);

                await tester.pump();

                expect(confirmFinder.hitTestable(), findsOneWidget);

                await tester.tap(confirmFinder);
                break;

              case 'appBar':
                final backFinder = find.byType(BackButton);

                expect(backFinder, findsOneWidget);

                await tester.tap(backFinder);
                break;

              case 'returnButton':
                final returnFinder = find.text('이전 화면으로 돌아가기');

                await tester.ensureVisible(returnFinder);

                await tester.pump();

                expect(returnFinder.hitTestable(), findsOneWidget);

                await tester.tap(returnFinder);
                break;

              case 'systemBack':
                await tester.binding.handlePopRoute();
                break;

              default:
                fail('지원하지 않는 화면 종료 방식');
            }

            // ==========================================
            // 153-15-6-4-4-11-5-9-5-2단계:
            // Navigator.pop 및 실제 화면 제거 검증
            // ==========================================

            final remainingProfileFinder = find.byType(
              MemberProfileScreen,
              skipOffstage: false,
            );

            // 화면 종료 애니메이션 및 dispose 대기
            for (int i = 0; i < 50; i++) {
              await pumpProfileAsync(tester);

              if (remainingProfileFinder.evaluate().isEmpty &&
                  find.text('내 정보 열기').hitTestable().evaluate().isNotEmpty) {
                break;
              }
            }

            await tester.pump();

            // 내 정보 화면이 위젯 트리에서 완전히 제거
            expect(remainingProfileFinder, findsNothing);

            // 이전 화면 정상 복귀
            expect(find.text('이전 화면'), findsOneWidget);

            expect(find.text('내 정보 열기').hitTestable(), findsOneWidget);

            // 이전 화면이 현재 최상위 Route인지 확인
            final previousContext = tester.element(find.text('내 정보 열기'));

            final previousRoute = ModalRoute.of(previousContext);

            expect(previousRoute, isNotNull);

            expect(previousRoute?.isCurrent, isTrue);

            expect(previousRoute?.isActive, isTrue);

            expect(tester.takeException(), isNull);

            // ==========================================
            // 이전 화면 입력값 보존 확인
            // ==========================================
            expect(inputFinder, findsOneWidget);

            expect(inputController.text, savedInput);

            final restoredInput = tester.widget<TextField>(inputFinder);

            expect(restoredInput.controller, same(inputController));

            expect(restoredInput.controller?.text, savedInput);

            expect(find.text(savedInput), findsOneWidget);

            // ==========================================
            // 화면 종료 후 이전 HTTP 응답 도착
            // ==========================================
            if (pendingRequest) {
              expect(pendingResponse.isCompleted, isFalse);

              pendingResponse.complete(
                profile_test.jsonResponse(
                  isAdmin
                      ? profile_test.adminProfileJson()
                      : profile_test.customerProfileJson(),
                ),
              );
            }

            // ==========================================
            // 화면 종료 이후 안정성 확인
            // ==========================================
            for (int i = 0; i < 10; i++) {
              await pumpProfileAsync(tester);

              expect(find.text('이전 화면'), findsOneWidget);

              expect(find.byType(MemberProfileScreen), findsNothing);

              expect(find.text(expectedPhone), findsNothing);

              expect(find.text('$expectedName 님'), findsNothing);

              expect(inputController.text, savedInput);

              expect(requestCount, 1);

              expect(tester.takeException(), isNull);
            }

            // ==========================================
            // 화면 종료 후 타이머 및 추가 요청 보호
            // ==========================================
            await tester.pump(const Duration(seconds: 10));

            await pumpProfileAsync(tester);

            expect(requestCount, 1);

            expect(find.text('이전 화면'), findsOneWidget);

            expect(inputController.text, savedInput);

            final current = await profile_test.capturePreferencesSnapshot();

            expect(current, equals(before));

            expect(tester.takeException(), isNull);
          } finally {
            // 미완료 응답 및 화면 자원 정리
            if (pendingRequest && !pendingResponse.isCompleted) {
              pendingResponse.complete(
                profile_test.jsonResponse(
                  isAdmin
                      ? profile_test.adminProfileJson()
                      : profile_test.customerProfileJson(),
                ),
              );
            }

            await tester.pumpWidget(const SizedBox.shrink());

            await pumpProfileAsync(tester);
          }
        },
        () => MockClient((request) async {
          requestCount++;
          capturedRequests.add(request);

          if (requestCount != 1) {
            fail('허용되지 않은 추가 HTTP 요청 발생');
          }

          if (pendingRequest) {
            return pendingResponse.future;
          }

          if (responseStatus == 200) {
            return profile_test.jsonResponse(
              isAdmin
                  ? profile_test.adminProfileJson()
                  : profile_test.customerProfileJson(),
            );
          }

          return profile_test.jsonResponse({
            'message': '테스트 오류 응답',
          }, statusCode: responseStatus);
        }),
      );
    } finally {
      inputController.dispose();

      if (originalLifecycleState != null) {
        tester.binding.handleAppLifecycleStateChanged(originalLifecycleState);
      }
    }

    // ==========================================
    // 모든 화면 종료 이후 최종 확인
    // ==========================================
    final afterDispose = await profile_test.capturePreferencesSnapshot();

    expect(afterDispose, equals(before));

    expect(requestCount, 1);

    expect(tester.takeException(), isNull);
  }

  // ==========================================
  // 그룹 A: 내 정보 화면 기본 연결
  // ==========================================

  testWidgets('01. 내 정보 화면 및 MockClient 기본 연결', (tester) async {
    final pendingResponse = Completer<http.Response>();

    await runProfileScreenTest(
      tester,
      onRequest: (request) {
        return pendingResponse.future;
      },
      verify: () async {
        try {
          // 내 정보 화면 정상 연결
          expect(find.byType(MemberProfileScreen), findsOneWidget);

          expect(find.text('내 정보'), findsOneWidget);

          // 회원정보 조회 중 로딩 화면 표시
          expect(find.byType(CircularProgressIndicator), findsOneWidget);

          // ==========================================
          // 153-15-6-4-4-11-5-3-3단계:
          // 가상 HTTP 요청 시작 대기
          // ==========================================
          for (int i = 0; i < 50 && requestCount == 0; i++) {
            await pumpProfileAsync(tester);
          }

          // 최초 API 요청 1회 확인
          expect(requestCount, 1);

          expect(capturedRequests.length, 1);

          // 회원정보 조회 API 확인
          expect(capturedRequests.single.method, 'GET');

          expect(capturedRequests.single.url.path, '/api/members/me');

          // 고객 JWT 정상 전달 확인
          expect(
            capturedRequests.single.headers['authorization'],
            'Bearer ${profile_test.customerToken}',
          );

          // 서버 응답 전 개인정보 미표시
          expect(find.text('테스트손님'), findsNothing);

          expect(find.text('010-0000-0002'), findsNothing);

          // 정상 고객 회원정보 응답 반환
          pendingResponse.complete(
            profile_test.jsonResponse(profile_test.customerProfileJson()),
          );

          // 정상 회원정보 표시 대기
          await pumpUntilFound(tester, find.text('010-0000-0002'));

          // 고객 회원정보 정상 표시
          expect(find.text('테스트손님'), findsWidgets);

          expect(find.text('010-0000-0002'), findsOneWidget);

          // 로딩 화면 종료
          expect(find.byType(CircularProgressIndicator), findsNothing);

          // 중복 HTTP 요청 방지
          expect(requestCount, 1);

          // 화면 예외 발생 여부 확인
          expect(tester.takeException(), isNull);
        } finally {
          // 테스트 실패 시에도 지연 응답 정리
          if (!pendingResponse.isCompleted) {
            pendingResponse.complete(
              profile_test.jsonResponse(profile_test.customerProfileJson()),
            );
          }

          await tester.pump();
        }
      },
    );

    // 화면 종료 이후 추가 시간 경과
    await tester.pump(const Duration(seconds: 5));

    // 화면 정상 제거
    expect(find.byType(MemberProfileScreen), findsNothing);

    // 화면 종료 후 추가 HTTP 요청 없음
    expect(requestCount, 1);

    // 화면 종료 후 비동기 예외 없음
    expect(tester.takeException(), isNull);
  });

  // ==========================================
  // 153-15-6-4-4-11-5-4단계:
  // 그룹 B: 고객 및 관리자 정상 조회
  // ==========================================

  group('내 정보 화면 정상 회원정보 표시', () {
    // ==========================================
    // 테스트 02: 일반 고객 정상 조회
    // ==========================================
    testWidgets('02. 일반 고객 회원정보 정상 표시', (tester) async {
      await runProfileScreenTest(
        tester,
        onRequest: (request) async {
          return profile_test.jsonResponse(profile_test.customerProfileJson());
        },
        verify: () async {
          await pumpUntilFound(tester, find.text('010-0000-0002'));

          // 화면 제목 정상 표시
          expect(find.text('내 정보'), findsOneWidget);

          // 고객 환영 문구
          expect(find.text('테스트손님 님'), findsOneWidget);

          // 기본 회원정보 항목
          expect(find.text('기본 회원정보'), findsOneWidget);

          expect(find.text('이름'), findsOneWidget);

          expect(find.text('휴대폰 번호'), findsOneWidget);

          // 고객 이름 및 휴대폰 번호
          expect(find.text('테스트손님'), findsOneWidget);

          expect(find.text('010-0000-0002'), findsOneWidget);

          // 다른 관리자 정보 미표시
          expect(find.text('테스트관리자'), findsNothing);

          expect(find.text('010-0000-0001'), findsNothing);

          // 내부 회원번호 미표시
          expect(find.text('6'), findsNothing);

          // 확인 버튼 정상 표시
          expect(find.text('확인'), findsOneWidget);

          // 로딩 종료
          expect(find.byType(CircularProgressIndicator), findsNothing);

          // API 요청 정확히 1회
          expect(requestCount, 1);

          // 고객 인증정보 전달
          expect(
            capturedRequests.single.headers['authorization'],
            'Bearer ${profile_test.customerToken}',
          );

          expect(tester.takeException(), isNull);
        },
      );
    });

    // ==========================================
    // 테스트 03: 관리자 정상 조회
    // ==========================================
    testWidgets('03. 관리자 회원정보 정상 표시', (tester) async {
      // 관리자 로그인 상태 구성
      profile_test.setSavedSession(
        memberId: profile_test.adminMemberId,
        token: profile_test.adminToken,
        role: 'ADMIN',
        name: '테스트관리자',
      );

      await runProfileScreenTest(
        tester,
        onRequest: (request) async {
          return profile_test.jsonResponse(profile_test.adminProfileJson());
        },
        verify: () async {
          await pumpUntilFound(tester, find.text('010-0000-0001'));

          // 관리자도 동일한 내 정보 화면 사용
          expect(find.text('내 정보'), findsOneWidget);

          expect(find.text('테스트관리자 님'), findsOneWidget);

          expect(find.text('기본 회원정보'), findsOneWidget);

          expect(find.text('테스트관리자'), findsOneWidget);

          expect(find.text('010-0000-0001'), findsOneWidget);

          // 다른 고객 정보 미표시
          expect(find.text('테스트손님'), findsNothing);

          expect(find.text('010-0000-0002'), findsNothing);

          // 내부 회원번호 및 권한 미표시
          expect(find.text('5'), findsNothing);
          expect(find.text('ADMIN'), findsNothing);

          // 확인 버튼 정상 표시
          expect(find.text('확인'), findsOneWidget);

          // 로딩 종료
          expect(find.byType(CircularProgressIndicator), findsNothing);

          // API 요청 정확히 1회
          expect(requestCount, 1);

          // 관리자 인증정보 전달
          expect(
            capturedRequests.single.headers['authorization'],
            'Bearer ${profile_test.adminToken}',
          );

          expect(tester.takeException(), isNull);
        },
      );
    });

    // ==========================================
    // 테스트 04: 서버 최신 회원정보 표시
    // 기존 로컬 저장정보 보호
    // ==========================================
    testWidgets('04. 서버 최신 회원정보 표시 및 로컬 저장정보 보호', (tester) async {
      // 기존 저장된 회원정보와 앱 데이터 구성
      SharedPreferences.setMockInitialValues({
        'member_id': profile_test.customerMemberId,
        'jwt_token': profile_test.customerToken,
        'member_role': 'CUSTOMER',
        'member_name': '기존 저장 회원이름',
        'test_cart_data': '[{"productId":116,"quantity":2}]',
        'test_app_setting': true,
      });

      final before = await profile_test.capturePreferencesSnapshot();

      await runProfileScreenTest(
        tester,
        onRequest: (request) async {
          return profile_test.jsonResponse({
            'memberId': 6,
            'name': '서버 최신 회원이름',
            'phoneNumber': '01012345678',
          });
        },
        verify: () async {
          await pumpUntilFound(tester, find.text('010-1234-5678'));

          // 서버에서 조회한 최신 이름 표시
          expect(find.text('서버 최신 회원이름 님'), findsOneWidget);

          expect(find.text('서버 최신 회원이름'), findsOneWidget);

          // 최신 휴대폰 번호 표시
          expect(find.text('010-1234-5678'), findsOneWidget);

          // 이전 로컬 회원이름 미표시
          expect(find.text('기존 저장 회원이름'), findsNothing);

          // 기존 로컬 저장정보 유지
          final after = await profile_test.capturePreferencesSnapshot();

          expect(after, equals(before));

          // 기존 장바구니 저장정보 유지
          expect(after['test_cart_data'], before['test_cart_data']);

          // 기존 로그인 이름 임의 변경 방지
          expect(after['member_name'], '기존 저장 회원이름');

          // API 요청 정확히 1회
          expect(requestCount, 1);

          expect(tester.takeException(), isNull);
        },
      );

      // 화면 종료 이후에도 저장정보 유지
      final afterDispose = await profile_test.capturePreferencesSnapshot();

      expect(afterDispose, equals(before));
    });
  });

  // ==========================================
  // 153-15-6-4-4-11-5-5-1단계:
  // 그룹 C: 회원정보 조회 오류 화면 보호
  // ==========================================

  group('내 정보 화면 조회 오류 보호', () {
    setUp(() {
      // 기존 인증정보 및 앱 저장정보 보호 검증
      SharedPreferences.setMockInitialValues({
        'member_id': profile_test.customerMemberId,
        'jwt_token': profile_test.customerToken,
        'member_role': 'CUSTOMER',
        'member_name': '테스트손님',
        'test_cart_data': '[{"productId":116,"quantity":2}]',
        'test_app_setting': true,
        'test_saved_items': ['item1', 'item2'],
      });
    });

    // ==========================================
    // 테스트 05: HTTP 500 서버 오류
    // ==========================================
    testWidgets('05. 서버 오류 안내 및 기존 저장정보 보호', (tester) async {
      await expectProfileErrorScreen(
        tester,
        onRequest: (request) async {
          return profile_test.jsonResponse({
            'message': '서버 오류',
          }, statusCode: 500);
        },
        expectedMessage: '회원정보를 불러오지 못했습니다. 잠시 후 다시 시도해주세요.',
      );
    });

    // ==========================================
    // 테스트 06: HTTP 403 접근 권한 오류
    // ==========================================
    testWidgets('06. 접근 권한 오류 안내 및 기존 저장정보 보호', (tester) async {
      await expectProfileErrorScreen(
        tester,
        onRequest: (request) async {
          return profile_test.jsonResponse({
            'message': '접근 권한이 없습니다.',
          }, statusCode: 403);
        },
        expectedMessage: '회원정보에 접근할 권한이 없습니다.',
      );
    });

    // ==========================================
    // 테스트 07: 네트워크 연결 실패
    // ==========================================
    testWidgets('07. 네트워크 오류 안내 및 기존 저장정보 보호', (tester) async {
      await expectProfileErrorScreen(
        tester,
        onRequest: (request) async {
          throw http.ClientException(
            'Simulated network connection failure',
            request.url,
          );
        },
        expectedMessage: '네트워크 연결을 확인한 후 다시 시도해주세요.',
      );
    });

    // ==========================================
    // 테스트 08: 잘못된 JSON 응답
    // ==========================================
    testWidgets('08. 잘못된 서버 응답 안내 및 개인정보 보호', (tester) async {
      await expectProfileErrorScreen(
        tester,
        onRequest: (request) async {
          return http.Response('{INVALID_JSON', 200);
        },
        expectedMessage: '회원정보를 확인할 수 없습니다.',
      );
    });

    // ==========================================
    // 테스트 09: 필수 회원정보 누락
    // ==========================================
    testWidgets('09. 필수 회원정보 누락 시 화면 표시 차단', (tester) async {
      await expectProfileErrorScreen(
        tester,
        onRequest: (request) async {
          return profile_test.jsonResponse({
            'memberId': 6,
            'name': '테스트손님',
            // 휴대폰 번호 누락
          });
        },
        expectedMessage: '회원정보를 확인할 수 없습니다.',
      );
    });
  });

  // ==========================================
  // 153-15-6-4-4-11-5-5-2단계:
  // 그룹 D: 회원정보 조회 재시도 보호
  // ==========================================

  group('내 정보 화면 재시도 보호', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({
        'member_id': profile_test.customerMemberId,
        'jwt_token': profile_test.customerToken,
        'member_role': 'CUSTOMER',
        'member_name': '테스트손님',
        'test_cart_data': '[{"productId":116,"quantity":2}]',
        'test_app_setting': true,
      });
    });

    // ==========================================
    // 테스트 10: 서버 오류 후 재시도 성공
    // ==========================================
    testWidgets('10. 서버 오류 후 다시 시도 정상 복구', (tester) async {
      final before = await profile_test.capturePreferencesSnapshot();

      await runProfileScreenTest(
        tester,
        onRequest: (request) async {
          // 최초 요청은 서버 오류
          if (requestCount == 1) {
            return profile_test.jsonResponse({
              'message': '서버 오류',
            }, statusCode: 500);
          }

          // 두 번째 요청은 정상 응답
          return profile_test.jsonResponse(profile_test.customerProfileJson());
        },
        verify: () async {
          await pumpUntilFound(tester, find.text('다시 시도'));

          expect(requestCount, 1);

          // 최초 오류 화면 확인
          expect(find.text('회원정보를 불러오지 못했어요.'), findsOneWidget);

          expect(find.text('010-0000-0002'), findsNothing);

          // 다시 시도 버튼 클릭
          await tester.ensureVisible(find.text('다시 시도'));

          await tester.tap(find.text('다시 시도'));

          // 정상 회원정보 표시 대기
          await pumpUntilFound(tester, find.text('010-0000-0002'));

          // 정상 화면 복구
          expect(find.text('테스트손님'), findsOneWidget);

          expect(find.text('기본 회원정보'), findsOneWidget);

          // 기존 오류 화면 제거
          expect(find.text('회원정보를 불러오지 못했어요.'), findsNothing);

          expect(find.text('다시 시도'), findsNothing);

          expect(find.byType(CircularProgressIndicator), findsNothing);

          // 최초 요청 + 재시도 요청
          expect(requestCount, 2);

          // 모든 요청에서 동일한 인증정보 사용
          for (final request in capturedRequests) {
            expect(
              request.headers['authorization'],
              'Bearer ${profile_test.customerToken}',
            );
          }

          // 기존 저장정보 유지
          final after = await profile_test.capturePreferencesSnapshot();

          expect(after, equals(before));

          expect(tester.takeException(), isNull);
        },
      );
    });

    // ==========================================
    // 테스트 11: 반복 오류 후 정상 복구
    // ==========================================
    testWidgets('11. 반복 조회 실패 후 다시 시도 정상 복구', (tester) async {
      final before = await profile_test.capturePreferencesSnapshot();

      await runProfileScreenTest(
        tester,
        onRequest: (request) async {
          // 최초 요청: 서버 오류
          if (requestCount == 1) {
            return profile_test.jsonResponse({
              'message': '서버 오류',
            }, statusCode: 500);
          }

          // 두 번째 요청: 네트워크 오류
          if (requestCount == 2) {
            throw http.ClientException(
              'Simulated network failure',
              request.url,
            );
          }

          // 세 번째 요청: 정상 응답
          return profile_test.jsonResponse(profile_test.customerProfileJson());
        },
        verify: () async {
          await pumpUntilFound(tester, find.text('다시 시도'));

          expect(requestCount, 1);

          // 첫 번째 재시도
          await tester.ensureVisible(find.text('다시 시도'));

          await tester.tap(find.text('다시 시도'));

          // 두 번째 오류 안내 확인
          await pumpUntilFound(tester, find.text('네트워크 연결을 확인한 후 다시 시도해주세요.'));

          expect(requestCount, 2);

          // 이전 서버 오류 문구 제거
          expect(find.text('회원정보를 불러오지 못했습니다. 잠시 후 다시 시도해주세요.'), findsNothing);

          // 조회 실패 중 개인정보 미표시
          expect(find.text('010-0000-0002'), findsNothing);

          // 재시도 버튼 유지
          expect(find.text('다시 시도'), findsOneWidget);

          // 두 번째 재시도
          await tester.ensureVisible(find.text('다시 시도'));

          await tester.tap(find.text('다시 시도'));

          await pumpUntilFound(tester, find.text('010-0000-0002'));

          // 정상 회원정보 복구
          expect(find.text('테스트손님'), findsOneWidget);

          expect(find.text('다시 시도'), findsNothing);

          expect(find.byType(CircularProgressIndicator), findsNothing);

          // 최초 요청 1회 + 재시도 2회
          expect(requestCount, 3);

          // 기존 저장정보 유지
          final after = await profile_test.capturePreferencesSnapshot();

          expect(after, equals(before));

          expect(tester.takeException(), isNull);
        },
      );
    });

    // ==========================================
    // 테스트 12: 타임아웃 오류 후 정상 복구
    // ==========================================
    testWidgets('12. 타임아웃 안내 및 다시 시도 정상 복구', (tester) async {
      final before = await profile_test.capturePreferencesSnapshot();

      await runProfileScreenTest(
        tester,
        onRequest: (request) async {
          if (requestCount == 1) {
            throw TimeoutException('Simulated request timeout');
          }

          return profile_test.jsonResponse(profile_test.customerProfileJson());
        },
        verify: () async {
          await pumpUntilFound(tester, find.text('응답 시간이 초과되었습니다. 다시 시도해주세요.'));

          // 타임아웃 오류 안내
          expect(find.text('회원정보를 불러오지 못했어요.'), findsOneWidget);

          expect(find.text('다시 시도'), findsOneWidget);

          expect(find.text('010-0000-0002'), findsNothing);

          expect(find.byType(CircularProgressIndicator), findsNothing);

          expect(requestCount, 1);

          // 타임아웃 발생 후 재시도
          await tester.ensureVisible(find.text('다시 시도'));

          await tester.tap(find.text('다시 시도'));

          await pumpUntilFound(tester, find.text('010-0000-0002'));

          expect(find.text('테스트손님'), findsOneWidget);

          // 타임아웃 오류 문구 제거
          expect(find.text('응답 시간이 초과되었습니다. 다시 시도해주세요.'), findsNothing);

          expect(find.text('다시 시도'), findsNothing);

          expect(requestCount, 2);

          final after = await profile_test.capturePreferencesSnapshot();

          expect(after, equals(before));

          expect(tester.takeException(), isNull);
        },
      );
    });

    // ==========================================
    // 테스트 13: 다시 시도 연속 클릭 보호
    // ==========================================
    testWidgets('13. 다시 시도 연속 클릭 및 중복 요청 방지', (tester) async {
      final pendingResponse = Completer<http.Response>();

      final before = await profile_test.capturePreferencesSnapshot();

      await runProfileScreenTest(
        tester,
        onRequest: (request) {
          // 최초 요청은 서버 오류
          if (requestCount == 1) {
            return Future.value(
              profile_test.jsonResponse({'message': '서버 오류'}, statusCode: 500),
            );
          }

          // 재시도 응답은 의도적으로 대기
          return pendingResponse.future;
        },
        verify: () async {
          try {
            await pumpUntilFound(tester, find.text('다시 시도'));

            expect(requestCount, 1);

            final retryButton = find.text('다시 시도');

            await tester.ensureVisible(retryButton);

            // 버튼 위치 보관
            final retryPosition = tester.getCenter(retryButton);

            // 화면 갱신 전 연속 클릭
            await tester.tapAt(retryPosition);
            await tester.tapAt(retryPosition);
            await tester.tapAt(retryPosition);

            // 재시도 HTTP 요청 시작 대기
            for (int i = 0; i < 50 && requestCount < 2; i++) {
              await pumpProfileAsync(tester);
            }

            // 최초 요청 + 재시도 1회만 허용
            expect(requestCount, 2);

            await tester.pump();

            // 재시도 중 로딩 화면 표시
            expect(find.byType(CircularProgressIndicator), findsOneWidget);

            // 재시도 중 다시 시도 버튼 제거
            expect(find.text('다시 시도'), findsNothing);

            // 재시도 응답 전 개인정보 미표시
            expect(find.text('010-0000-0002'), findsNothing);

            // 로딩 중 기존 버튼 위치 추가 클릭
            await tester.tapAt(retryPosition);
            await tester.tapAt(retryPosition);

            // 추가 시간 경과
            await pumpProfileAsync(
              tester,
              duration: const Duration(seconds: 3),
            );

            // 추가 HTTP 요청 발생 방지
            expect(requestCount, 2);

            // 정상 회원정보 응답 반환
            pendingResponse.complete(
              profile_test.jsonResponse(profile_test.customerProfileJson()),
            );

            await pumpUntilFound(tester, find.text('010-0000-0002'));

            expect(find.text('테스트손님'), findsOneWidget);

            expect(find.byType(CircularProgressIndicator), findsNothing);

            // 정상 복구 후에도 중복 요청 없음
            expect(requestCount, 2);

            final after = await profile_test.capturePreferencesSnapshot();

            expect(after, equals(before));

            expect(tester.takeException(), isNull);
          } finally {
            // 테스트 실패 시에도 대기 응답 정리
            if (!pendingResponse.isCompleted) {
              pendingResponse.complete(
                profile_test.jsonResponse(profile_test.customerProfileJson()),
              );
            }

            await tester.pump();
          }
        },
      );

      // 화면 종료 후 추가 요청 방지
      await tester.pump(const Duration(seconds: 5));

      expect(requestCount, 2);

      expect(tester.takeException(), isNull);
    });
  });

  // ==========================================
  // 153-15-6-4-4-11-5-6-1단계:
  // 그룹 E: 화면 진입 시 인증정보 보호
  // ==========================================

  group('내 정보 화면 초기 인증정보 보호', () {
    // ==========================================
    // 테스트 14: 로그아웃 상태
    // ==========================================
    testWidgets('14. 로그아웃 상태에서 회원정보 조회 차단', (tester) async {
      SharedPreferences.setMockInitialValues({});

      await expectInvalidInitialSession(tester);
    });

    // ==========================================
    // 테스트 15: 회원번호 누락
    // ==========================================
    testWidgets('15. 저장된 회원번호 누락 시 조회 차단', (tester) async {
      final prefs = await SharedPreferences.getInstance();

      await prefs.remove('member_id');

      await expectInvalidInitialSession(tester);
    });

    // ==========================================
    // 테스트 16: JWT 누락
    // ==========================================
    testWidgets('16. 저장된 JWT 누락 시 조회 차단', (tester) async {
      final prefs = await SharedPreferences.getInstance();

      await prefs.remove('jwt_token');

      await expectInvalidInitialSession(tester);
    });

    // ==========================================
    // 테스트 17: 빈 JWT
    // ==========================================
    testWidgets('17. 빈 JWT 사용 시 회원정보 조회 차단', (tester) async {
      profile_test.setSavedSession(token: '');

      await expectInvalidInitialSession(tester);
    });

    // ==========================================
    // 테스트 18: 공백 JWT
    // ==========================================
    testWidgets('18. 공백 JWT 사용 시 회원정보 조회 차단', (tester) async {
      profile_test.setSavedSession(token: '   ');

      await expectInvalidInitialSession(tester);
    });

    // ==========================================
    // 테스트 19: 잘못된 JWT 구조
    // ==========================================
    testWidgets('19. 잘못된 JWT 구조 사용 시 조회 차단', (tester) async {
      profile_test.setSavedSession(token: 'INVALID_TOKEN');

      await expectInvalidInitialSession(tester);
    });

    // ==========================================
    // 테스트 20: 잘못된 회원번호
    // ==========================================
    testWidgets('20. 잘못된 회원번호 사용 시 조회 차단', (tester) async {
      profile_test.setSavedSession(
        memberId: '0',
        token: profile_test.createTestToken('0'),
      );

      await expectInvalidInitialSession(tester);
    });

    // ==========================================
    // 테스트 21: 고객 회원번호와 관리자 JWT
    // ==========================================
    testWidgets('21. 고객 회원번호와 관리자 JWT 불일치 차단', (tester) async {
      profile_test.setSavedSession(
        memberId: profile_test.customerMemberId,
        token: profile_test.adminToken,
        role: 'CUSTOMER',
        name: '테스트손님',
      );

      await expectInvalidInitialSession(tester);
    });

    // ==========================================
    // 테스트 22: 관리자 회원번호와 고객 JWT
    // ==========================================
    testWidgets('22. 관리자 회원번호와 고객 JWT 불일치 차단', (tester) async {
      profile_test.setSavedSession(
        memberId: profile_test.adminMemberId,
        token: profile_test.customerToken,
        role: 'ADMIN',
        name: '테스트관리자',
      );

      await expectInvalidInitialSession(tester);
    });
  });

  // ==========================================
  // 153-15-6-4-4-11-5-6-2단계:
  // 그룹 F: 서버 인증 오류 및 회원정보 불일치
  // ==========================================

  group('내 정보 화면 서버 인증 및 회원정보 보호', () {
    setUp(() {
      // 기존 로그인 및 앱 저장정보 구성
      SharedPreferences.setMockInitialValues({
        'member_id': profile_test.customerMemberId,
        'jwt_token': profile_test.customerToken,
        'member_role': 'CUSTOMER',
        'member_name': '테스트손님',
        'test_cart_data': '[{"productId":116,"quantity":2}]',
        'test_app_setting': true,
        'test_saved_items': ['item1', 'item2'],
      });
    });

    // ==========================================
    // 테스트 23: 고객 HTTP 401 인증 오류
    // ==========================================
    testWidgets('23. 고객 서버 인증 오류 시 개인정보 표시 차단', (tester) async {
      await expectServerSessionProtection(
        tester,
        onRequest: (request) async {
          return profile_test.jsonResponse({
            'message': '로그인이 필요합니다.',
          }, statusCode: 401);
        },
        expectedToken: profile_test.customerToken,
      );
    });

    // ==========================================
    // 테스트 24: 관리자 HTTP 401 인증 오류
    // ==========================================
    testWidgets('24. 관리자 서버 인증 오류 시 개인정보 표시 차단', (tester) async {
      final prefs = await SharedPreferences.getInstance();

      await prefs.setString('member_id', profile_test.adminMemberId);

      await prefs.setString('jwt_token', profile_test.adminToken);

      await prefs.setString('member_role', 'ADMIN');

      await prefs.setString('member_name', '테스트관리자');

      await expectServerSessionProtection(
        tester,
        onRequest: (request) async {
          return profile_test.jsonResponse({
            'message': '로그인이 필요합니다.',
          }, statusCode: 401);
        },
        expectedToken: profile_test.adminToken,
      );
    });

    // ==========================================
    // 테스트 25: 고객에게 관리자 정보 반환
    // ==========================================
    testWidgets('25. 고객 조회 시 관리자 회원정보 응답 차단', (tester) async {
      await expectServerSessionProtection(
        tester,
        onRequest: (request) async {
          // 고객 요청에 다른 관리자 정보 반환
          return profile_test.jsonResponse(profile_test.adminProfileJson());
        },
        expectedToken: profile_test.customerToken,
      );
    });

    // ==========================================
    // 테스트 26: 관리자에게 고객 정보 반환
    // ==========================================
    testWidgets('26. 관리자 조회 시 고객 회원정보 응답 차단', (tester) async {
      final prefs = await SharedPreferences.getInstance();

      await prefs.setString('member_id', profile_test.adminMemberId);

      await prefs.setString('jwt_token', profile_test.adminToken);

      await prefs.setString('member_role', 'ADMIN');

      await prefs.setString('member_name', '테스트관리자');

      await expectServerSessionProtection(
        tester,
        onRequest: (request) async {
          // 관리자 요청에 다른 고객 정보 반환
          return profile_test.jsonResponse(profile_test.customerProfileJson());
        },
        expectedToken: profile_test.adminToken,
      );
    });

    // ==========================================
    // 테스트 27: 알 수 없는 다른 회원번호 반환
    // ==========================================
    testWidgets('27. 다른 회원번호의 정상 형식 응답 차단', (tester) async {
      await expectServerSessionProtection(
        tester,
        onRequest: (request) async {
          return profile_test.jsonResponse({
            'memberId': 999999,
            'name': '다른회원테스트',
            'phoneNumber': '01098765432',
          });
        },
        expectedToken: profile_test.customerToken,
      );

      // 화면 종료 후 추가 요청 없음
      expect(requestCount, 1);
    });
  });

  // ==========================================
  // 153-15-6-4-4-11-5-6-3단계:
  // 그룹 G: 회원정보 조회 중 세션 변경 보호
  // ==========================================

  group('내 정보 화면 조회 중 세션 변경 보호', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({
        'member_id': profile_test.customerMemberId,
        'jwt_token': profile_test.customerToken,
        'member_role': 'CUSTOMER',
        'member_name': '테스트손님',
        'test_cart_data': '[{"productId":116,"quantity":2}]',
        'test_app_setting': true,
        'test_saved_items': ['item1', 'item2'],
      });
    });

    // ==========================================
    // 테스트 28: 조회 중 로그아웃
    // ==========================================
    testWidgets('28. 회원정보 조회 중 로그아웃 시 이전 응답 차단', (tester) async {
      await expectPendingProfileSessionProtection(
        tester,
        changeSession: (prefs) async {
          // 로그아웃된 저장 상태 구성
          await prefs.remove('jwt_token');
          await prefs.remove('member_id');
          await prefs.remove('member_role');
          await prefs.remove('member_name');
        },
      );

      final prefs = await SharedPreferences.getInstance();

      // 이전 응답으로 로그인 정보 복원 금지
      expect(prefs.getString('jwt_token'), isNull);
      expect(prefs.getString('member_id'), isNull);
      expect(prefs.getString('member_role'), isNull);
      expect(prefs.getString('member_name'), isNull);

      // 기타 저장정보 보호
      expect(
        prefs.getString('test_cart_data'),
        '[{"productId":116,"quantity":2}]',
      );

      expect(prefs.getBool('test_app_setting'), isTrue);
    });

    // ==========================================
    // 테스트 29: 조회 중 관리자 계정으로 변경
    // ==========================================
    testWidgets('29. 조회 중 관리자 계정 변경 시 이전 고객 응답 차단', (tester) async {
      await expectPendingProfileSessionProtection(
        tester,
        changeSession: (prefs) async {
          await prefs.setString('member_id', profile_test.adminMemberId);

          await prefs.setString('jwt_token', profile_test.adminToken);

          await prefs.setString('member_role', 'ADMIN');

          await prefs.setString('member_name', '테스트관리자');
        },
      );

      final prefs = await SharedPreferences.getInstance();

      // 새로운 관리자 로그인 정보 보호
      expect(prefs.getString('member_id'), profile_test.adminMemberId);

      expect(prefs.getString('jwt_token'), profile_test.adminToken);

      expect(prefs.getString('member_role'), 'ADMIN');

      expect(prefs.getString('member_name'), '테스트관리자');
    });

    // ==========================================
    // 테스트 30: 동일 계정의 JWT 변경
    // ==========================================
    testWidgets('30. 동일 회원의 JWT 변경 시 이전 세션 응답 차단', (tester) async {
      // 기존 JWT와 다른 가상 JWT 구성
      // 회원번호와 payload는 유지하고
      // 테스트용 서명 부분만 변경
      final tokenParts = profile_test.customerToken.split('.');

      expect(tokenParts.length, 3);

      final newToken = '${tokenParts[0]}.${tokenParts[1]}.bmV3LXNlc3Npb24';

      expect(newToken, isNot(profile_test.customerToken));

      await expectPendingProfileSessionProtection(
        tester,
        changeSession: (prefs) async {
          // 회원번호는 유지하고 JWT만 변경
          await prefs.setString('jwt_token', newToken);
        },
      );

      final prefs = await SharedPreferences.getInstance();

      // 새 세션 인증정보 유지
      expect(prefs.getString('member_id'), profile_test.customerMemberId);

      expect(prefs.getString('jwt_token'), newToken);
    });

    // ==========================================
    // 테스트 31: 조회 중 회원번호만 변경
    // ==========================================
    testWidgets('31. 조회 중 회원번호 변경 시 이전 응답 차단', (tester) async {
      await expectPendingProfileSessionProtection(
        tester,
        changeSession: (prefs) async {
          // 회원번호만 변경된 불일치 상태
          await prefs.setString('member_id', profile_test.adminMemberId);
        },
      );

      final prefs = await SharedPreferences.getInstance();

      // 화면에서 저장된 인증정보 임의 수정 금지
      expect(prefs.getString('member_id'), profile_test.adminMemberId);

      expect(prefs.getString('jwt_token'), profile_test.customerToken);
    });

    // ==========================================
    // 테스트 32: 계정 변경 후 이전 HTTP 401 도착
    // ==========================================
    testWidgets('32. 계정 변경 후 이전 인증 오류가 새 세션에 영향 없음', (tester) async {
      await expectPendingProfileSessionProtection(
        tester,
        responseStatusCode: 401,
        changeSession: (prefs) async {
          await prefs.setString('member_id', profile_test.adminMemberId);

          await prefs.setString('jwt_token', profile_test.adminToken);

          await prefs.setString('member_role', 'ADMIN');

          await prefs.setString('member_name', '테스트관리자');
        },
      );

      final prefs = await SharedPreferences.getInstance();

      // 이전 계정의 401 응답으로
      // 새로운 관리자 계정 로그아웃 금지
      expect(prefs.getString('member_id'), profile_test.adminMemberId);

      expect(prefs.getString('jwt_token'), profile_test.adminToken);

      expect(prefs.getString('member_role'), 'ADMIN');

      expect(prefs.getString('member_name'), '테스트관리자');
    });

    // ==========================================
    // 테스트 33: 계정 변경 후 이전 HTTP 500 도착
    // ==========================================
    testWidgets('33. 계정 변경 후 이전 서버 오류 및 재시도 차단', (tester) async {
      await expectPendingProfileSessionProtection(
        tester,
        responseStatusCode: 500,
        changeSession: (prefs) async {
          await prefs.setString('member_id', profile_test.adminMemberId);

          await prefs.setString('jwt_token', profile_test.adminToken);

          await prefs.setString('member_role', 'ADMIN');

          await prefs.setString('member_name', '테스트관리자');
        },
      );

      final prefs = await SharedPreferences.getInstance();

      // 이전 서버 오류로 새 계정 정보 변경 금지
      expect(prefs.getString('member_id'), profile_test.adminMemberId);

      expect(prefs.getString('jwt_token'), profile_test.adminToken);
    });
  });

  // ==========================================
  // 153-15-6-4-4-11-5-6-4단계:
  // 그룹 H: 재시도 전 세션 변경 보호
  // ==========================================

  group('내 정보 화면 재시도 전 세션 변경 보호', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({
        'member_id': profile_test.customerMemberId,
        'jwt_token': profile_test.customerToken,
        'member_role': 'CUSTOMER',
        'member_name': '테스트손님',
        'test_cart_data': '[{"productId":116,"quantity":2}]',
        'test_app_setting': true,
        'test_saved_items': ['item1', 'item2'],
      });
    });

    // ==========================================
    // 테스트 34: 재시도 전 로그아웃
    // ==========================================
    testWidgets('34. 재시도 전 로그아웃 시 추가 조회 차단', (tester) async {
      await expectRetrySessionProtection(
        tester,
        changeSession: (prefs) async {
          await prefs.remove('jwt_token');
          await prefs.remove('member_id');
          await prefs.remove('member_role');
          await prefs.remove('member_name');
        },
      );

      final prefs = await SharedPreferences.getInstance();

      // 이전 화면에서 인증정보 복원 금지
      expect(prefs.getString('jwt_token'), isNull);
      expect(prefs.getString('member_id'), isNull);
      expect(prefs.getString('member_role'), isNull);
      expect(prefs.getString('member_name'), isNull);

      // 기타 앱 저장정보 유지
      expect(
        prefs.getString('test_cart_data'),
        '[{"productId":116,"quantity":2}]',
      );

      expect(prefs.getBool('test_app_setting'), isTrue);
    });

    // ==========================================
    // 테스트 35: 재시도 전 관리자 계정 변경
    // ==========================================
    testWidgets('35. 재시도 전 관리자 계정 변경 시 조회 차단', (tester) async {
      await expectRetrySessionProtection(
        tester,
        changeSession: (prefs) async {
          await prefs.setString('member_id', profile_test.adminMemberId);

          await prefs.setString('jwt_token', profile_test.adminToken);

          await prefs.setString('member_role', 'ADMIN');

          await prefs.setString('member_name', '테스트관리자');
        },
      );

      final prefs = await SharedPreferences.getInstance();

      // 새로운 관리자 로그인 정보 보호
      expect(prefs.getString('member_id'), profile_test.adminMemberId);

      expect(prefs.getString('jwt_token'), profile_test.adminToken);

      expect(prefs.getString('member_role'), 'ADMIN');

      expect(prefs.getString('member_name'), '테스트관리자');
    });

    // ==========================================
    // 테스트 36: 재시도 전 동일 회원 JWT 변경
    // ==========================================
    testWidgets('36. 재시도 전 동일 회원 JWT 변경 시 조회 차단', (tester) async {
      // 기존 테스트 JWT의 회원번호 및 payload 유지
      // 가상 서명 부분만 변경
      final tokenParts = profile_test.customerToken.split('.');

      expect(tokenParts.length, 3);

      final newToken =
          '${tokenParts[0]}.${tokenParts[1]}.bmV3LXJldHJ5LXNlc3Npb24';

      expect(newToken, isNot(profile_test.customerToken));

      await expectRetrySessionProtection(
        tester,
        changeSession: (prefs) async {
          await prefs.setString('jwt_token', newToken);
        },
      );

      final prefs = await SharedPreferences.getInstance();

      // 동일 회원의 새로운 세션 보호
      expect(prefs.getString('member_id'), profile_test.customerMemberId);

      expect(prefs.getString('jwt_token'), newToken);
    });

    // ==========================================
    // 테스트 37: 재시도 전 회원번호만 변경
    // ==========================================
    testWidgets('37. 재시도 전 회원번호 불일치 시 조회 차단', (tester) async {
      await expectRetrySessionProtection(
        tester,
        changeSession: (prefs) async {
          await prefs.setString('member_id', profile_test.adminMemberId);
        },
      );

      final prefs = await SharedPreferences.getInstance();

      // 저장된 인증정보 임의 수정 방지
      expect(prefs.getString('member_id'), profile_test.adminMemberId);

      expect(prefs.getString('jwt_token'), profile_test.customerToken);
    });
  });

  // ==========================================
  // 153-15-6-4-4-11-5-7-1단계:
  // 그룹 I: 정상 세션 및 주기적 확인 보호
  // ==========================================

  group('내 정보 화면 정상 세션 타이머 보호', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({
        'member_id': profile_test.customerMemberId,
        'jwt_token': profile_test.customerToken,
        'member_role': 'CUSTOMER',
        'member_name': '테스트손님',
        'test_cart_data': '[{"productId":116,"quantity":2}]',
        'test_app_setting': true,
        'test_saved_items': ['item1', 'item2'],
      });
    });

    // ==========================================
    // 테스트 38: 고객 정상 세션 반복 확인
    // ==========================================
    testWidgets('38. 고객 정상 세션 반복 확인 및 회원정보 유지', (tester) async {
      final before = await profile_test.capturePreferencesSnapshot();

      await runProfileScreenTest(
        tester,
        onRequest: (request) async {
          return profile_test.jsonResponse(profile_test.customerProfileJson());
        },
        verify: () async {
          // 최초 회원정보 표시 대기
          await pumpUntilFound(tester, find.text('010-0000-0002'));

          expect(requestCount, 1);

          // 2초 주기 세션 확인 시간 반복 경과
          for (int i = 0; i < 5; i++) {
            await pumpProfileAsync(
              tester,
              duration: const Duration(seconds: 2),
            );

            // 비동기 세션 확인 완료 시간 확보
            await pumpProfileAsync(tester);

            // 정상 고객 회원정보 유지
            expect(find.text('테스트손님'), findsOneWidget);

            expect(find.text('테스트손님 님'), findsOneWidget);

            expect(find.text('010-0000-0002'), findsOneWidget);

            expect(find.text('기본 회원정보'), findsOneWidget);

            // 정상 세션에서 보호 화면 전환 금지
            expect(find.text('로그인 정보를 확인해주세요.'), findsNothing);

            expect(find.text('개인정보를 보호하고 있어요.'), findsNothing);

            // 불필요한 로딩 화면 방지
            expect(find.byType(CircularProgressIndicator), findsNothing);

            // 서버 추가 요청 금지
            expect(requestCount, 1);

            // 기존 저장정보 유지
            final current = await profile_test.capturePreferencesSnapshot();

            expect(current, equals(before));

            expect(tester.takeException(), isNull);
          }
        },
      );

      // 화면 종료 이후 추가 시간 경과
      await tester.pump(const Duration(seconds: 10));

      // 화면 종료 후 추가 요청 및 예외 방지
      expect(requestCount, 1);

      final afterDispose = await profile_test.capturePreferencesSnapshot();

      expect(afterDispose, equals(before));

      expect(tester.takeException(), isNull);
    });

    // ==========================================
    // 테스트 39: 관리자 정상 세션 반복 확인
    // ==========================================
    testWidgets('39. 관리자 정상 세션 반복 확인 및 회원정보 유지', (tester) async {
      final prefs = await SharedPreferences.getInstance();

      await prefs.setString('member_id', profile_test.adminMemberId);

      await prefs.setString('jwt_token', profile_test.adminToken);

      await prefs.setString('member_role', 'ADMIN');

      await prefs.setString('member_name', '테스트관리자');

      final before = await profile_test.capturePreferencesSnapshot();

      await runProfileScreenTest(
        tester,
        onRequest: (request) async {
          return profile_test.jsonResponse(profile_test.adminProfileJson());
        },
        verify: () async {
          // 최초 관리자 회원정보 표시
          await pumpUntilFound(tester, find.text('010-0000-0001'));

          expect(requestCount, 1);

          expect(
            capturedRequests.single.headers['authorization'],
            'Bearer ${profile_test.adminToken}',
          );

          // 2초 주기 세션 확인 시간 반복 경과
          for (int i = 0; i < 5; i++) {
            await pumpProfileAsync(
              tester,
              duration: const Duration(seconds: 2),
            );

            await pumpProfileAsync(tester);

            // 정상 관리자 회원정보 유지
            expect(find.text('테스트관리자'), findsOneWidget);

            expect(find.text('테스트관리자 님'), findsOneWidget);

            expect(find.text('010-0000-0001'), findsOneWidget);

            // 다른 고객 정보 미표시
            expect(find.text('테스트손님'), findsNothing);

            expect(find.text('010-0000-0002'), findsNothing);

            // 정상 세션에서 보호 화면 미표시
            expect(find.text('로그인 정보를 확인해주세요.'), findsNothing);

            expect(find.text('개인정보를 보호하고 있어요.'), findsNothing);

            expect(find.byType(CircularProgressIndicator), findsNothing);

            // 관리자도 추가 서버 요청 없음
            expect(requestCount, 1);

            // 관리자 인증정보 및 앱 데이터 유지
            final current = await profile_test.capturePreferencesSnapshot();

            expect(current, equals(before));

            expect(tester.takeException(), isNull);
          }
        },
      );

      // 화면 종료 이후 추가 시간 경과
      await tester.pump(const Duration(seconds: 10));

      expect(requestCount, 1);

      final afterDispose = await profile_test.capturePreferencesSnapshot();

      expect(afterDispose, equals(before));

      expect(tester.takeException(), isNull);
    });
  });

  // ==========================================
  // 153-15-6-4-4-11-5-7-2단계:
  // 그룹 J: 회원정보 표시 중 세션 변경 보호
  // ==========================================

  group('내 정보 화면 표시 중 세션 변경 보호', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({
        'member_id': profile_test.customerMemberId,
        'jwt_token': profile_test.customerToken,
        'member_role': 'CUSTOMER',
        'member_name': '테스트손님',
        'test_cart_data': '[{"productId":116,"quantity":2}]',
        'test_app_setting': true,
        'test_saved_items': ['item1', 'item2'],
      });
    });

    // ==========================================
    // 테스트 40: 회원정보 표시 중 로그아웃
    // ==========================================
    testWidgets('40. 회원정보 표시 중 로그아웃 시 자동 표시 차단', (tester) async {
      await expectDisplayedProfileSessionProtection(
        tester,
        changeSession: (prefs) async {
          await prefs.remove('jwt_token');
          await prefs.remove('member_id');
          await prefs.remove('member_role');
          await prefs.remove('member_name');
        },
      );

      final prefs = await SharedPreferences.getInstance();

      // 로그아웃 상태 유지
      expect(prefs.getString('jwt_token'), isNull);
      expect(prefs.getString('member_id'), isNull);
      expect(prefs.getString('member_role'), isNull);
      expect(prefs.getString('member_name'), isNull);

      // 기타 앱 저장정보 보호
      expect(
        prefs.getString('test_cart_data'),
        '[{"productId":116,"quantity":2}]',
      );

      expect(prefs.getBool('test_app_setting'), isTrue);
    });

    // ==========================================
    // 테스트 41: 회원정보 표시 중 계정 변경
    // ==========================================
    testWidgets('41. 회원정보 표시 중 관리자 계정 변경 시 이전 정보 차단', (tester) async {
      await expectDisplayedProfileSessionProtection(
        tester,
        changeSession: (prefs) async {
          await prefs.setString('member_id', profile_test.adminMemberId);

          await prefs.setString('jwt_token', profile_test.adminToken);

          await prefs.setString('member_role', 'ADMIN');

          await prefs.setString('member_name', '테스트관리자');
        },
      );

      final prefs = await SharedPreferences.getInstance();

      // 새로운 관리자 로그인 정보 보호
      expect(prefs.getString('member_id'), profile_test.adminMemberId);

      expect(prefs.getString('jwt_token'), profile_test.adminToken);

      expect(prefs.getString('member_role'), 'ADMIN');

      expect(prefs.getString('member_name'), '테스트관리자');
    });

    // ==========================================
    // 테스트 42: 회원정보 표시 중 JWT 변경
    // ==========================================
    testWidgets('42. 회원정보 표시 중 동일 회원 JWT 변경 시 정보 차단', (tester) async {
      // 기존 가상 JWT의 payload 유지
      // 테스트용 서명 부분만 변경
      final tokenParts = profile_test.customerToken.split('.');

      expect(tokenParts.length, 3);

      final newToken =
          '${tokenParts[0]}.${tokenParts[1]}.bmV3LWRpc3BsYXktc2Vzc2lvbg';

      expect(newToken, isNot(profile_test.customerToken));

      await expectDisplayedProfileSessionProtection(
        tester,
        changeSession: (prefs) async {
          await prefs.setString('jwt_token', newToken);
        },
      );

      final prefs = await SharedPreferences.getInstance();

      // 동일 회원의 새로운 JWT 유지
      expect(prefs.getString('member_id'), profile_test.customerMemberId);

      expect(prefs.getString('jwt_token'), newToken);
    });

    // ==========================================
    // 테스트 43: 회원정보 표시 중 회원번호 변경
    // ==========================================
    testWidgets('43. 회원정보 표시 중 회원번호 불일치 시 정보 차단', (tester) async {
      await expectDisplayedProfileSessionProtection(
        tester,
        changeSession: (prefs) async {
          await prefs.setString('member_id', profile_test.adminMemberId);
        },
      );

      final prefs = await SharedPreferences.getInstance();

      // 화면에서 인증정보 임의 수정 금지
      expect(prefs.getString('member_id'), profile_test.adminMemberId);

      expect(prefs.getString('jwt_token'), profile_test.customerToken);
    });
  });

  // ==========================================
  // 153-15-6-4-4-11-5-7-3단계:
  // 그룹 K: 앱 비활성화 개인정보 보호
  // ==========================================

  group('내 정보 화면 앱 비활성화 보호', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({
        'member_id': profile_test.customerMemberId,
        'jwt_token': profile_test.customerToken,
        'member_role': 'CUSTOMER',
        'member_name': '테스트손님',
        'test_cart_data': '[{"productId":116,"quantity":2}]',
        'test_app_setting': true,
        'test_saved_items': ['item1', 'item2'],
      });
    });

    // ==========================================
    // 테스트 44: inactive 상태 전환
    // ==========================================
    testWidgets('44. 앱 inactive 전환 시 고객 개인정보 즉시 숨김', (tester) async {
      await expectInactiveProfileProtection(
        tester,
        lifecycleStates: const [AppLifecycleState.inactive],
      );
    });

    // ==========================================
    // 테스트 45: hidden 상태 전환
    // ==========================================
    testWidgets('45. 앱 hidden 전환 시 고객 개인정보 숨김 유지', (tester) async {
      await expectInactiveProfileProtection(
        tester,
        lifecycleStates: const [
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
        ],
      );
    });

    // ==========================================
    // 테스트 46: paused 상태 전환
    // ==========================================
    testWidgets('46. 앱 paused 전환 시 고객 개인정보 숨김 유지', (tester) async {
      await expectInactiveProfileProtection(
        tester,
        lifecycleStates: const [
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
        ],
      );
    });

    // ==========================================
    // 테스트 47: detached 상태 전환
    // ==========================================
    testWidgets('47. 앱 detached 전환 시 고객 개인정보 숨김 유지', (tester) async {
      await expectInactiveProfileProtection(
        tester,
        lifecycleStates: const [
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
          AppLifecycleState.detached,
        ],
      );
    });

    // ==========================================
    // 테스트 48: 관리자 백그라운드 전환
    // ==========================================
    testWidgets('48. 관리자 앱 백그라운드 전환 시 개인정보 보호', (tester) async {
      final prefs = await SharedPreferences.getInstance();

      await prefs.setString('member_id', profile_test.adminMemberId);

      await prefs.setString('jwt_token', profile_test.adminToken);

      await prefs.setString('member_role', 'ADMIN');

      await prefs.setString('member_name', '테스트관리자');

      await expectInactiveProfileProtection(
        tester,
        isAdmin: true,
        lifecycleStates: const [
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
        ],
      );
    });
  });

  // ==========================================
  // 153-15-6-4-4-11-5-7-4단계:
  // 그룹 L: 앱 복귀 시 정상 세션 보호
  // ==========================================

  group('내 정보 화면 앱 복귀 정상 세션 보호', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({
        'member_id': profile_test.customerMemberId,
        'jwt_token': profile_test.customerToken,
        'member_role': 'CUSTOMER',
        'member_name': '테스트손님',
        'test_cart_data': '[{"productId":116,"quantity":2}]',
        'test_app_setting': true,
        'test_saved_items': ['item1', 'item2'],
      });
    });

    // ==========================================
    // 테스트 49: inactive 상태에서 복귀
    // ==========================================
    testWidgets('49. inactive 상태에서 복귀 시 정상 고객정보 복원', (tester) async {
      await expectResumedProfileProtection(
        tester,
        lifecycleStates: const [AppLifecycleState.inactive],
      );
    });

    // ==========================================
    // 테스트 50: hidden 상태에서 복귀
    // ==========================================
    testWidgets('50. hidden 상태에서 복귀 시 정상 고객정보 복원', (tester) async {
      await expectResumedProfileProtection(
        tester,
        lifecycleStates: const [
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
        ],
      );
    });

    // ==========================================
    // 테스트 51: paused 상태에서 복귀
    // ==========================================
    testWidgets('51. paused 상태에서 복귀 시 정상 고객정보 복원', (tester) async {
      await expectResumedProfileProtection(
        tester,
        lifecycleStates: const [
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
        ],
      );
    });

    // ==========================================
    // 테스트 52: 관리자 백그라운드 복귀
    // ==========================================
    testWidgets('52. 관리자 백그라운드 복귀 시 정상 회원정보 복원', (tester) async {
      final prefs = await SharedPreferences.getInstance();

      await prefs.setString('member_id', profile_test.adminMemberId);

      await prefs.setString('jwt_token', profile_test.adminToken);

      await prefs.setString('member_role', 'ADMIN');

      await prefs.setString('member_name', '테스트관리자');

      await expectResumedProfileProtection(
        tester,
        isAdmin: true,
        lifecycleStates: const [
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
        ],
      );
    });
  });

  // ==========================================
  // 153-15-6-4-4-11-5-7-5단계:
  // 그룹 M: 백그라운드 세션 변경 보호
  // ==========================================

  group('내 정보 화면 백그라운드 세션 변경 보호', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({
        'member_id': profile_test.customerMemberId,
        'jwt_token': profile_test.customerToken,
        'member_role': 'CUSTOMER',
        'member_name': '테스트손님',
        'test_cart_data': '[{"productId":116,"quantity":2}]',
        'test_app_setting': true,
        'test_saved_items': ['item1', 'item2'],
      });
    });

    // ==========================================
    // 테스트 53: 백그라운드 중 로그아웃
    // ==========================================
    testWidgets('53. 백그라운드 중 로그아웃 후 복귀 시 개인정보 차단', (tester) async {
      await expectBackgroundSessionProtection(
        tester,
        changeSession: (prefs) async {
          await prefs.remove('jwt_token');
          await prefs.remove('member_id');
          await prefs.remove('member_role');
          await prefs.remove('member_name');
        },
      );

      final prefs = await SharedPreferences.getInstance();

      // 로그아웃 상태 유지
      expect(prefs.getString('jwt_token'), isNull);
      expect(prefs.getString('member_id'), isNull);
      expect(prefs.getString('member_role'), isNull);
      expect(prefs.getString('member_name'), isNull);

      // 기타 앱 저장정보 보호
      expect(
        prefs.getString('test_cart_data'),
        '[{"productId":116,"quantity":2}]',
      );

      expect(prefs.getBool('test_app_setting'), isTrue);
    });

    // ==========================================
    // 테스트 54: 고객에서 관리자 계정으로 변경
    // ==========================================
    testWidgets('54. 백그라운드 중 관리자 계정 변경 후 고객정보 차단', (tester) async {
      await expectBackgroundSessionProtection(
        tester,
        changeSession: (prefs) async {
          await prefs.setString('member_id', profile_test.adminMemberId);

          await prefs.setString('jwt_token', profile_test.adminToken);

          await prefs.setString('member_role', 'ADMIN');

          await prefs.setString('member_name', '테스트관리자');
        },
      );

      final prefs = await SharedPreferences.getInstance();

      // 새로운 관리자 로그인 정보 유지
      expect(prefs.getString('member_id'), profile_test.adminMemberId);

      expect(prefs.getString('jwt_token'), profile_test.adminToken);

      expect(prefs.getString('member_role'), 'ADMIN');

      expect(prefs.getString('member_name'), '테스트관리자');
    });

    // ==========================================
    // 테스트 55: 동일 회원 JWT 변경
    // ==========================================
    testWidgets('55. 백그라운드 중 동일 회원 JWT 변경 후 이전 정보 차단', (tester) async {
      // 기존 가상 JWT payload 유지
      // 테스트용 서명 부분만 변경
      final tokenParts = profile_test.customerToken.split('.');

      expect(tokenParts.length, 3);

      final newToken =
          '${tokenParts[0]}.${tokenParts[1]}.bmV3LWJhY2tncm91bmQtc2Vzc2lvbg';

      expect(newToken, isNot(profile_test.customerToken));

      await expectBackgroundSessionProtection(
        tester,
        changeSession: (prefs) async {
          await prefs.setString('jwt_token', newToken);
        },
      );

      final prefs = await SharedPreferences.getInstance();

      // 동일 회원의 새로운 JWT 유지
      expect(prefs.getString('member_id'), profile_test.customerMemberId);

      expect(prefs.getString('jwt_token'), newToken);
    });

    // ==========================================
    // 테스트 56: 회원번호만 변경
    // ==========================================
    testWidgets('56. 백그라운드 중 회원번호 불일치 후 개인정보 차단', (tester) async {
      await expectBackgroundSessionProtection(
        tester,
        changeSession: (prefs) async {
          await prefs.setString('member_id', profile_test.adminMemberId);
        },
      );

      final prefs = await SharedPreferences.getInstance();

      // 화면에서 인증정보 임의 수정 금지
      expect(prefs.getString('member_id'), profile_test.adminMemberId);

      expect(prefs.getString('jwt_token'), profile_test.customerToken);
    });

    // ==========================================
    // 테스트 57: 관리자에서 고객 계정으로 변경
    // ==========================================
    testWidgets('57. 백그라운드 중 고객 계정 변경 후 관리자정보 차단', (tester) async {
      final prefs = await SharedPreferences.getInstance();

      // 최초 관리자 로그인 상태 구성
      await prefs.setString('member_id', profile_test.adminMemberId);

      await prefs.setString('jwt_token', profile_test.adminToken);

      await prefs.setString('member_role', 'ADMIN');

      await prefs.setString('member_name', '테스트관리자');

      await expectBackgroundSessionProtection(
        tester,
        isAdmin: true,
        changeSession: (prefs) async {
          // 백그라운드 중 고객 계정으로 변경
          await prefs.setString('member_id', profile_test.customerMemberId);

          await prefs.setString('jwt_token', profile_test.customerToken);

          await prefs.setString('member_role', 'CUSTOMER');

          await prefs.setString('member_name', '테스트손님');
        },
      );

      // 새로운 고객 로그인 정보 유지
      expect(prefs.getString('member_id'), profile_test.customerMemberId);

      expect(prefs.getString('jwt_token'), profile_test.customerToken);

      expect(prefs.getString('member_role'), 'CUSTOMER');

      expect(prefs.getString('member_name'), '테스트손님');
    });
  });

  // ==========================================
  // 153-15-6-4-4-11-5-7-6단계:
  // 그룹 N: 반복 생명주기 및 타이머 정리
  // ==========================================

  group('내 정보 화면 반복 생명주기 및 타이머 보호', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({
        'member_id': profile_test.customerMemberId,
        'jwt_token': profile_test.customerToken,
        'member_role': 'CUSTOMER',
        'member_name': '테스트손님',
        'test_cart_data': '[{"productId":116,"quantity":2}]',
        'test_app_setting': true,
        'test_saved_items': ['item1', 'item2'],
      });
    });

    // ==========================================
    // 테스트 58: 고객 반복 생명주기 전환
    // ==========================================
    testWidgets('58. 고객 반복 백그라운드 전환 및 정상 복귀', (tester) async {
      await expectRepeatedLifecycleProtection(tester);
    });

    // ==========================================
    // 테스트 59: 관리자 반복 생명주기 전환
    // ==========================================
    testWidgets('59. 관리자 반복 백그라운드 전환 및 정상 복귀', (tester) async {
      final prefs = await SharedPreferences.getInstance();

      await prefs.setString('member_id', profile_test.adminMemberId);

      await prefs.setString('jwt_token', profile_test.adminToken);

      await prefs.setString('member_role', 'ADMIN');

      await prefs.setString('member_name', '테스트관리자');

      await expectRepeatedLifecycleProtection(tester, isAdmin: true);
    });

    // ==========================================
    // 테스트 60: 고객 복귀 후 타이머 재개
    // ==========================================
    testWidgets('60. 고객 반복 복귀 후 타이머 세션 변경 감지', (tester) async {
      await expectRepeatedLifecycleProtection(
        tester,
        changeSessionAfterResume: true,
      );
    });

    // ==========================================
    // 테스트 61: 관리자 복귀 후 타이머 재개
    // ==========================================
    testWidgets('61. 관리자 반복 복귀 후 타이머 세션 변경 감지', (tester) async {
      final prefs = await SharedPreferences.getInstance();

      await prefs.setString('member_id', profile_test.adminMemberId);

      await prefs.setString('jwt_token', profile_test.adminToken);

      await prefs.setString('member_role', 'ADMIN');

      await prefs.setString('member_name', '테스트관리자');

      await expectRepeatedLifecycleProtection(
        tester,
        isAdmin: true,
        changeSessionAfterResume: true,
      );
    });
  });

  // ==========================================
  // 153-15-6-4-4-11-5-8-1단계:
  // 그룹 O: 최초 조회 중 화면 종료 보호
  // ==========================================

  group('내 정보 화면 최초 조회 중 종료 보호', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({
        'member_id': profile_test.customerMemberId,
        'jwt_token': profile_test.customerToken,
        'member_role': 'CUSTOMER',
        'member_name': '테스트손님',
        'test_cart_data': '[{"productId":116,"quantity":2}]',
        'test_app_setting': true,
        'test_saved_items': ['item1', 'item2'],
      });
    });

    // ==========================================
    // 테스트 62: 화면 종료 후 정상 응답
    // ==========================================
    testWidgets('62. 최초 조회 중 화면 종료 후 HTTP 200 응답 보호', (tester) async {
      await expectDisposedProfileResponseProtection(
        tester,
        completeResponse: (pendingResponse) {
          pendingResponse.complete(
            profile_test.jsonResponse(profile_test.customerProfileJson()),
          );
        },
      );
    });

    // ==========================================
    // 테스트 63: 화면 종료 후 인증 오류
    // ==========================================
    testWidgets('63. 최초 조회 중 화면 종료 후 HTTP 401 응답 보호', (tester) async {
      await expectDisposedProfileResponseProtection(
        tester,
        completeResponse: (pendingResponse) {
          pendingResponse.complete(
            profile_test.jsonResponse({
              'message': '인증정보가 만료되었습니다.',
            }, statusCode: 401),
          );
        },
      );
    });

    // ==========================================
    // 테스트 64: 화면 종료 후 서버 오류
    // ==========================================
    testWidgets('64. 최초 조회 중 화면 종료 후 HTTP 500 응답 보호', (tester) async {
      await expectDisposedProfileResponseProtection(
        tester,
        completeResponse: (pendingResponse) {
          pendingResponse.complete(
            profile_test.jsonResponse({'message': '서버 오류'}, statusCode: 500),
          );
        },
      );
    });

    // ==========================================
    // 테스트 65: 화면 종료 후 네트워크 오류
    // ==========================================
    testWidgets('65. 최초 조회 중 화면 종료 후 네트워크 오류 보호', (tester) async {
      await expectDisposedProfileResponseProtection(
        tester,
        completeResponse: (pendingResponse) {
          pendingResponse.completeError(http.ClientException('테스트 네트워크 연결 오류'));
        },
      );
    });

    // ==========================================
    // 테스트 66: 화면 종료 후 응답 시간 초과
    // ==========================================
    testWidgets('66. 최초 조회 중 화면 종료 후 응답 시간 초과 보호', (tester) async {
      await expectDisposedProfileResponseProtection(
        tester,
        completeResponse: (pendingResponse) {
          pendingResponse.completeError(TimeoutException('테스트 응답 시간 초과'));
        },
      );
    });

    // ==========================================
    // 테스트 67: 관리자 화면 종료 후 정상 응답
    // ==========================================
    testWidgets('67. 관리자 최초 조회 중 화면 종료 후 정상 응답 보호', (tester) async {
      final prefs = await SharedPreferences.getInstance();

      await prefs.setString('member_id', profile_test.adminMemberId);

      await prefs.setString('jwt_token', profile_test.adminToken);

      await prefs.setString('member_role', 'ADMIN');

      await prefs.setString('member_name', '테스트관리자');

      await expectDisposedProfileResponseProtection(
        tester,
        isAdmin: true,
        completeResponse: (pendingResponse) {
          pendingResponse.complete(
            profile_test.jsonResponse(profile_test.adminProfileJson()),
          );
        },
      );
    });
  });

  // ==========================================
  // 153-15-6-4-4-11-5-8-2단계:
  // 그룹 P: 재시도 요청 중 화면 종료 보호
  // ==========================================

  group('내 정보 화면 재시도 중 종료 보호', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({
        'member_id': profile_test.customerMemberId,
        'jwt_token': profile_test.customerToken,
        'member_role': 'CUSTOMER',
        'member_name': '테스트손님',
        'test_cart_data': '[{"productId":116,"quantity":2}]',
        'test_app_setting': true,
        'test_saved_items': ['item1', 'item2'],
      });
    });

    // ==========================================
    // 테스트 68: 재시도 중 종료 후 정상 응답
    // ==========================================
    testWidgets('68. 재시도 중 화면 종료 후 HTTP 200 응답 보호', (tester) async {
      await expectDisposedRetryResponseProtection(
        tester,
        completeResponse: (pendingResponse) {
          pendingResponse.complete(
            profile_test.jsonResponse(profile_test.customerProfileJson()),
          );
        },
      );
    });

    // ==========================================
    // 테스트 69: 재시도 중 종료 후 인증 오류
    // ==========================================
    testWidgets('69. 재시도 중 화면 종료 후 HTTP 401 응답 보호', (tester) async {
      await expectDisposedRetryResponseProtection(
        tester,
        completeResponse: (pendingResponse) {
          pendingResponse.complete(
            profile_test.jsonResponse({
              'message': '인증정보가 만료되었습니다.',
            }, statusCode: 401),
          );
        },
      );
    });

    // ==========================================
    // 테스트 70: 재시도 중 종료 후 서버 오류
    // ==========================================
    testWidgets('70. 재시도 중 화면 종료 후 HTTP 500 응답 보호', (tester) async {
      await expectDisposedRetryResponseProtection(
        tester,
        completeResponse: (pendingResponse) {
          pendingResponse.complete(
            profile_test.jsonResponse({
              'message': '재시도 서버 오류',
            }, statusCode: 500),
          );
        },
      );
    });

    // ==========================================
    // 테스트 71: 재시도 중 종료 후 네트워크 오류
    // ==========================================
    testWidgets('71. 재시도 중 화면 종료 후 네트워크 오류 보호', (tester) async {
      await expectDisposedRetryResponseProtection(
        tester,
        completeResponse: (pendingResponse) {
          pendingResponse.completeError(
            http.ClientException('테스트 재시도 네트워크 오류'),
          );
        },
      );
    });

    // ==========================================
    // 테스트 72: 재시도 중 종료 후 시간 초과
    // ==========================================
    testWidgets('72. 재시도 중 화면 종료 후 응답 시간 초과 보호', (tester) async {
      await expectDisposedRetryResponseProtection(
        tester,
        completeResponse: (pendingResponse) {
          pendingResponse.completeError(TimeoutException('테스트 재시도 응답 시간 초과'));
        },
      );
    });

    // ==========================================
    // 테스트 73: 관리자 재시도 중 종료
    // ==========================================
    testWidgets('73. 관리자 재시도 중 화면 종료 후 정상 응답 보호', (tester) async {
      final prefs = await SharedPreferences.getInstance();

      await prefs.setString('member_id', profile_test.adminMemberId);

      await prefs.setString('jwt_token', profile_test.adminToken);

      await prefs.setString('member_role', 'ADMIN');

      await prefs.setString('member_name', '테스트관리자');

      await expectDisposedRetryResponseProtection(
        tester,
        isAdmin: true,
        completeResponse: (pendingResponse) {
          pendingResponse.complete(
            profile_test.jsonResponse(profile_test.adminProfileJson()),
          );
        },
      );
    });
  });

  // ==========================================
  // 153-15-6-4-4-11-5-8-3단계:
  // 그룹 Q: 비활성화 중 서버 응답 도착 보호
  // ==========================================

  group('내 정보 화면 비활성화 중 응답 보호', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({
        'member_id': profile_test.customerMemberId,
        'jwt_token': profile_test.customerToken,
        'member_role': 'CUSTOMER',
        'member_name': '테스트손님',
        'test_cart_data': '[{"productId":116,"quantity":2}]',
        'test_app_setting': true,
        'test_saved_items': ['item1', 'item2'],
      });
    });

    // ==========================================
    // 테스트 74: 고객 최초 조회 중 비활성화
    // ==========================================
    testWidgets('74. 고객 비활성화 중 정상 응답 도착 및 복귀 보호', (tester) async {
      await expectInactiveResponseProtection(tester);
    });

    // ==========================================
    // 테스트 75: 관리자 최초 조회 중 비활성화
    // ==========================================
    testWidgets('75. 관리자 비활성화 중 정상 응답 도착 및 복귀 보호', (tester) async {
      final prefs = await SharedPreferences.getInstance();

      await prefs.setString('member_id', profile_test.adminMemberId);

      await prefs.setString('jwt_token', profile_test.adminToken);

      await prefs.setString('member_role', 'ADMIN');

      await prefs.setString('member_name', '테스트관리자');

      await expectInactiveResponseProtection(tester, isAdmin: true);
    });

    // ==========================================
    // 테스트 76: 재시도 중 비활성화
    // ==========================================
    testWidgets('76. 재시도 중 비활성화 및 정상 응답 도착 보호', (tester) async {
      await expectInactiveResponseProtection(tester, isRetry: true);
    });

    // ==========================================
    // 테스트 77: 응답 도착 전 세션 변경
    // ==========================================
    testWidgets('77. 비활성화 중 응답 도착 전 세션 변경 보호', (tester) async {
      await expectInactiveResponseProtection(
        tester,
        changeSessionBeforeResponse: true,
      );
    });

    // ==========================================
    // 테스트 78: 응답 도착 후 세션 변경
    // ==========================================
    testWidgets('78. 비활성화 중 응답 도착 후 세션 변경 보호', (tester) async {
      await expectInactiveResponseProtection(
        tester,
        changeSessionAfterResponse: true,
      );
    });

    // ==========================================
    // 테스트 79: 재시도 응답 도착 후 세션 변경
    // ==========================================
    testWidgets('79. 비활성화 중 재시도 응답 도착 후 세션 변경 보호', (tester) async {
      await expectInactiveResponseProtection(
        tester,
        isRetry: true,
        changeSessionAfterResponse: true,
      );
    });
  });

  // ==========================================
  // 153-15-6-4-4-11-5-8-4단계:
  // 그룹 R: 화면 재진입 및 이전 응답 간섭 방지
  // ==========================================

  group('내 정보 화면 재진입 및 이전 응답 보호', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({
        'member_id': profile_test.customerMemberId,
        'jwt_token': profile_test.customerToken,
        'member_role': 'CUSTOMER',
        'member_name': '테스트손님',
        'test_cart_data': '[{"productId":116,"quantity":2}]',
        'test_app_setting': true,
        'test_saved_items': ['item1', 'item2'],
      });
    });

    // ==========================================
    // 테스트 80: 이전 정상 응답 간섭 방지
    // ==========================================
    testWidgets('80. 동일 회원 재진입 후 이전 HTTP 200 응답 보호', (tester) async {
      await expectReopenedProfileProtection(
        tester,
        completeOldResponse: (pendingResponse) {
          pendingResponse.complete(
            profile_test.jsonResponse(profile_test.customerProfileJson()),
          );
        },
      );
    });

    // ==========================================
    // 테스트 81: 이전 인증 오류 간섭 방지
    // ==========================================
    testWidgets('81. 동일 회원 재진입 후 이전 HTTP 401 응답 보호', (tester) async {
      await expectReopenedProfileProtection(
        tester,
        completeOldResponse: (pendingResponse) {
          pendingResponse.complete(
            profile_test.jsonResponse({
              'message': '이전 요청 인증 오류',
            }, statusCode: 401),
          );
        },
      );
    });

    // ==========================================
    // 테스트 82: 이전 서버 오류 간섭 방지
    // ==========================================
    testWidgets('82. 동일 회원 재진입 후 이전 HTTP 500 응답 보호', (tester) async {
      await expectReopenedProfileProtection(
        tester,
        completeOldResponse: (pendingResponse) {
          pendingResponse.complete(
            profile_test.jsonResponse({
              'message': '이전 요청 서버 오류',
            }, statusCode: 500),
          );
        },
      );
    });

    // ==========================================
    // 테스트 83: 이전 네트워크 오류 간섭 방지
    // ==========================================
    testWidgets('83. 동일 회원 재진입 후 이전 네트워크 오류 보호', (tester) async {
      await expectReopenedProfileProtection(
        tester,
        completeOldResponse: (pendingResponse) {
          pendingResponse.completeError(http.ClientException('이전 요청 네트워크 오류'));
        },
      );
    });

    // ==========================================
    // 테스트 84: 이전 시간 초과 간섭 방지
    // ==========================================
    testWidgets('84. 동일 회원 재진입 후 이전 응답 시간 초과 보호', (tester) async {
      await expectReopenedProfileProtection(
        tester,
        completeOldResponse: (pendingResponse) {
          pendingResponse.completeError(TimeoutException('이전 요청 응답 시간 초과'));
        },
      );
    });

    // ==========================================
    // 테스트 85: 관리자 계정 전환 후 재진입
    // ==========================================
    testWidgets('85. 관리자 재진입 후 이전 고객 정상 응답 보호', (tester) async {
      await expectReopenedProfileProtection(
        tester,
        switchToAdmin: true,
        completeOldResponse: (pendingResponse) {
          pendingResponse.complete(
            profile_test.jsonResponse(profile_test.customerProfileJson()),
          );
        },
      );
    });

    // ==========================================
    // 테스트 86: 관리자 계정 전환 후 이전 인증 오류
    // ==========================================
    testWidgets('86. 관리자 재진입 후 이전 고객 HTTP 401 보호', (tester) async {
      await expectReopenedProfileProtection(
        tester,
        switchToAdmin: true,
        completeOldResponse: (pendingResponse) {
          pendingResponse.complete(
            profile_test.jsonResponse({
              'message': '이전 고객 인증 오류',
            }, statusCode: 401),
          );
        },
      );
    });

    // ==========================================
    // 테스트 87: 이전 응답이 최신 응답보다 먼저 도착
    // ==========================================
    testWidgets('87. 재진입 조회 중 이전 정상 응답 먼저 도착 보호', (tester) async {
      await expectReopenedProfileProtection(
        tester,
        oldResponseFirst: true,
        completeOldResponse: (pendingResponse) {
          pendingResponse.complete(
            profile_test.jsonResponse(profile_test.customerProfileJson()),
          );
        },
      );
    });

    // ==========================================
    // 테스트 88: 관리자 조회 중 이전 고객 응답 도착
    // ==========================================
    testWidgets('88. 관리자 재진입 조회 중 이전 고객 응답 보호', (tester) async {
      await expectReopenedProfileProtection(
        tester,
        switchToAdmin: true,
        oldResponseFirst: true,
        completeOldResponse: (pendingResponse) {
          pendingResponse.complete(
            profile_test.jsonResponse(profile_test.customerProfileJson()),
          );
        },
      );
    });
  });

  // ==========================================
  // 153-15-6-4-4-11-5-9-1단계:
  // 그룹 S: 다양한 화면 크기 UI 검증
  // ==========================================

  group('내 정보 화면 크기별 UI 보호', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({
        'member_id': profile_test.customerMemberId,
        'jwt_token': profile_test.customerToken,
        'member_role': 'CUSTOMER',
        'member_name': '테스트손님',
        'test_cart_data': '[{"productId":116,"quantity":2}]',
        'test_app_setting': true,
        'test_saved_items': ['item1', 'item2'],
      });
    });

    // ==========================================
    // 테스트 89: 좁은 스마트폰
    // ==========================================
    testWidgets('89. 좁은 스마트폰 320x640 UI 보호', (tester) async {
      await expectProfileResponsiveLayout(
        tester,
        screenSize: const Size(320, 640),
      );
    });

    // ==========================================
    // 테스트 90: 일반 스마트폰
    // ==========================================
    testWidgets('90. 일반 스마트폰 360x800 UI 보호', (tester) async {
      await expectProfileResponsiveLayout(
        tester,
        screenSize: const Size(360, 800),
      );
    });

    // ==========================================
    // 테스트 91: 대형 스마트폰
    // ==========================================
    testWidgets('91. 대형 스마트폰 412x915 UI 보호', (tester) async {
      await expectProfileResponsiveLayout(
        tester,
        screenSize: const Size(412, 915),
      );
    });

    // ==========================================
    // 테스트 92: 폴드 접힌 화면
    // ==========================================
    testWidgets('92. 폴드 접힌 화면 344x882 UI 보호', (tester) async {
      await expectProfileResponsiveLayout(
        tester,
        screenSize: const Size(344, 882),
      );
    });

    // ==========================================
    // 테스트 93: 폴드 펼친 화면
    // ==========================================
    testWidgets('93. 폴드 펼친 화면 690x829 UI 보호', (tester) async {
      await expectProfileResponsiveLayout(
        tester,
        screenSize: const Size(690, 829),
      );
    });

    // ==========================================
    // 테스트 94: 태블릿 세로 화면
    // ==========================================
    testWidgets('94. 태블릿 세로 800x1280 UI 보호', (tester) async {
      await expectProfileResponsiveLayout(
        tester,
        screenSize: const Size(800, 1280),
      );
    });

    // ==========================================
    // 테스트 95: 태블릿 가로 화면
    // ==========================================
    testWidgets('95. 태블릿 가로 1280x800 UI 보호', (tester) async {
      await expectProfileResponsiveLayout(
        tester,
        screenSize: const Size(1280, 800),
      );
    });

    // ==========================================
    // 테스트 96: 크롬 일반 화면
    // ==========================================
    testWidgets('96. 크롬 일반 화면 1366x768 UI 보호', (tester) async {
      await expectProfileResponsiveLayout(
        tester,
        screenSize: const Size(1366, 768),
      );
    });

    // ==========================================
    // 테스트 97: 크롬 대형 화면 및 관리자
    // ==========================================
    testWidgets('97. 관리자 크롬 대형 화면 1920x1080 UI 보호', (tester) async {
      final prefs = await SharedPreferences.getInstance();

      await prefs.setString('member_id', profile_test.adminMemberId);

      await prefs.setString('jwt_token', profile_test.adminToken);

      await prefs.setString('member_role', 'ADMIN');

      await prefs.setString('member_name', '테스트관리자');

      await expectProfileResponsiveLayout(
        tester,
        screenSize: const Size(1920, 1080),
        isAdmin: true,
      );
    });

    // ==========================================
    // 테스트 98: 스마트폰 가로 화면
    // ==========================================
    testWidgets('98. 스마트폰 가로 800x360 UI 보호', (tester) async {
      await expectProfileResponsiveLayout(
        tester,
        screenSize: const Size(800, 360),
      );
    });
  });

  // ==========================================
  // 153-15-6-4-4-11-5-9-2단계:
  // 그룹 T: 긴 이름 및 큰 글자 크기 보호
  // ==========================================

  group('내 정보 화면 긴 이름 및 글자 크기 보호', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({
        'member_id': profile_test.customerMemberId,
        'jwt_token': profile_test.customerToken,
        'member_role': 'CUSTOMER',
        'member_name': '테스트손님',
        'test_cart_data': '[{"productId":116,"quantity":2}]',
        'test_app_setting': true,
        'test_saved_items': ['item1', 'item2'],
      });
    });

    const longKoreanName = '아름다운우리동네젊은할미단골테스트손님';

    const longEnglishName = 'AlexanderChristopherBenjaminWilliams';

    // ==========================================
    // 테스트 99: 좁은 화면 긴 한글 이름
    // ==========================================
    testWidgets('99. 좁은 스마트폰 긴 한글 이름 UI 보호', (tester) async {
      await expectProfileResponsiveLayout(
        tester,
        screenSize: const Size(320, 640),
        customName: longKoreanName,
      );
    });

    // ==========================================
    // 테스트 100: 좁은 화면 긴 영문 이름
    // ==========================================
    testWidgets('100. 좁은 스마트폰 긴 영문 이름 UI 보호', (tester) async {
      await expectProfileResponsiveLayout(
        tester,
        screenSize: const Size(320, 640),
        customName: longEnglishName,
      );
    });

    // ==========================================
    // 테스트 101: 일반 화면 글자 크기 1.5배
    // ==========================================
    testWidgets('101. 일반 스마트폰 글자 크기 1.5배 보호', (tester) async {
      await expectProfileResponsiveLayout(
        tester,
        screenSize: const Size(360, 800),
        textScaleFactor: 1.5,
      );
    });

    // ==========================================
    // 테스트 102: 좁은 화면 글자 크기 2배
    // ==========================================
    testWidgets('102. 좁은 스마트폰 글자 크기 2배 보호', (tester) async {
      await expectProfileResponsiveLayout(
        tester,
        screenSize: const Size(320, 640),
        textScaleFactor: 2.0,
      );
    });

    // ==========================================
    // 테스트 103: 폴드 접힘 긴 이름 및 큰 글자
    // ==========================================
    testWidgets('103. 폴드 접힘 긴 한글 이름 및 글자 1.5배 보호', (tester) async {
      await expectProfileResponsiveLayout(
        tester,
        screenSize: const Size(344, 882),
        customName: longKoreanName,
        textScaleFactor: 1.5,
      );
    });

    // ==========================================
    // 테스트 104: 좁은 화면 긴 이름 및 글자 2배
    // ==========================================
    testWidgets('104. 좁은 스마트폰 긴 한글 이름 및 글자 2배 보호', (tester) async {
      await expectProfileResponsiveLayout(
        tester,
        screenSize: const Size(320, 640),
        customName: longKoreanName,
        textScaleFactor: 2.0,
      );
    });

    // ==========================================
    // 테스트 105: 폴드 펼침 글자 크기 2배
    // ==========================================
    testWidgets('105. 폴드 펼침 긴 이름 및 글자 2배 보호', (tester) async {
      await expectProfileResponsiveLayout(
        tester,
        screenSize: const Size(690, 829),
        customName: longKoreanName,
        textScaleFactor: 2.0,
      );
    });

    // ==========================================
    // 테스트 106: 가로 화면 글자 크기 2배
    // ==========================================
    testWidgets('106. 스마트폰 가로 글자 크기 2배 보호', (tester) async {
      await expectProfileResponsiveLayout(
        tester,
        screenSize: const Size(800, 360),
        textScaleFactor: 2.0,
      );
    });
  });

  // ==========================================
  // 153-15-6-4-4-11-5-9-3단계:
  // 그룹 U: 오류 및 개인정보 보호 화면 UI 검증
  // ==========================================

  group('내 정보 화면 오류 및 보호 UI 접근성', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({
        'member_id': profile_test.customerMemberId,
        'jwt_token': profile_test.customerToken,
        'member_role': 'CUSTOMER',
        'member_name': '테스트손님',
        'test_cart_data': '[{"productId":116,"quantity":2}]',
        'test_app_setting': true,
        'test_saved_items': ['item1', 'item2'],
      });
    });

    // ==========================================
    // 테스트 107: 좁은 화면 서버 오류
    // ==========================================
    testWidgets('107. 좁은 스마트폰 HTTP 500 오류 UI 보호', (tester) async {
      await expectProfileErrorResponsiveLayout(
        tester,
        screenSize: const Size(320, 640),
        expectedErrorMessage: '회원정보를 불러오지 못했습니다. 잠시 후 다시 시도해주세요.',
        onRequest: (request) async {
          return profile_test.jsonResponse({
            'message': '테스트 서버 오류',
          }, statusCode: 500);
        },
      );
    });

    // ==========================================
    // 테스트 108: 좁은 화면 서버 오류 및 큰 글자
    // ==========================================
    testWidgets('108. 좁은 스마트폰 HTTP 500 및 글자 2배 보호', (tester) async {
      await expectProfileErrorResponsiveLayout(
        tester,
        screenSize: const Size(320, 640),
        textScaleFactor: 2.0,
        expectedErrorMessage: '회원정보를 불러오지 못했습니다. 잠시 후 다시 시도해주세요.',
        onRequest: (request) async {
          return profile_test.jsonResponse({
            'message': '테스트 서버 오류',
          }, statusCode: 500);
        },
      );
    });

    // ==========================================
    // 테스트 109: 폴드 접힘 네트워크 오류
    // ==========================================
    testWidgets('109. 폴드 접힘 네트워크 오류 및 글자 2배 보호', (tester) async {
      await expectProfileErrorResponsiveLayout(
        tester,
        screenSize: const Size(344, 882),
        textScaleFactor: 2.0,
        expectedErrorMessage: '네트워크 연결을 확인한 후 다시 시도해주세요.',
        onRequest: (request) async {
          throw http.ClientException('테스트 네트워크 오류');
        },
      );
    });

    // ==========================================
    // 테스트 110: 가로 화면 응답 시간 초과
    // ==========================================
    testWidgets('110. 스마트폰 가로 시간 초과 및 글자 2배 보호', (tester) async {
      await expectProfileErrorResponsiveLayout(
        tester,
        screenSize: const Size(800, 360),
        textScaleFactor: 2.0,
        expectedErrorMessage: '응답 시간이 초과되었습니다. 다시 시도해주세요.',
        onRequest: (request) async {
          throw TimeoutException('테스트 응답 시간 초과');
        },
      );
    });

    // ==========================================
    // 테스트 111: 좁은 화면 인증 오류
    // ==========================================
    testWidgets('111. 좁은 스마트폰 HTTP 401 보호 UI', (tester) async {
      await expectProfileErrorResponsiveLayout(
        tester,
        screenSize: const Size(320, 640),
        expectSessionProtection: true,
        onRequest: (request) async {
          return profile_test.jsonResponse({
            'message': '테스트 인증 오류',
          }, statusCode: 401);
        },
      );
    });

    // ==========================================
    // 테스트 112: 좁은 화면 인증 오류 및 큰 글자
    // ==========================================
    testWidgets('112. 좁은 스마트폰 HTTP 401 및 글자 2배 보호', (tester) async {
      await expectProfileErrorResponsiveLayout(
        tester,
        screenSize: const Size(320, 640),
        textScaleFactor: 2.0,
        expectSessionProtection: true,
        onRequest: (request) async {
          return profile_test.jsonResponse({
            'message': '테스트 인증 오류',
          }, statusCode: 401);
        },
      );
    });

    // ==========================================
    // 테스트 113: 회원번호 불일치
    // ==========================================
    testWidgets('113. 폴드 접힘 회원번호 불일치 및 글자 2배 보호', (tester) async {
      await expectProfileErrorResponsiveLayout(
        tester,
        screenSize: const Size(344, 882),
        textScaleFactor: 2.0,
        expectSessionProtection: true,
        onRequest: (request) async {
          // 고객 JWT로 요청했지만
          // 다른 회원의 정보가 응답된 상황
          return profile_test.jsonResponse(profile_test.adminProfileJson());
        },
      );
    });

    // ==========================================
    // 테스트 114: 가로 화면 인증 오류
    // ==========================================
    testWidgets('114. 스마트폰 가로 HTTP 401 및 글자 2배 보호', (tester) async {
      await expectProfileErrorResponsiveLayout(
        tester,
        screenSize: const Size(800, 360),
        textScaleFactor: 2.0,
        expectSessionProtection: true,
        onRequest: (request) async {
          return profile_test.jsonResponse({
            'message': '테스트 인증 오류',
          }, statusCode: 401);
        },
      );
    });
  });

  // ==========================================
  // 153-15-6-4-4-11-5-9-4단계:
  // 그룹 V: 직접 스크롤 및 버튼 조작
  // ==========================================

  group('내 정보 화면 직접 스크롤 및 버튼 조작', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({
        'member_id': profile_test.customerMemberId,
        'jwt_token': profile_test.customerToken,
        'member_role': 'CUSTOMER',
        'member_name': '테스트손님',
        'test_cart_data': '[{"productId":116,"quantity":2}]',
        'test_app_setting': true,
        'test_saved_items': ['item1', 'item2'],
      });
    });

    // ==========================================
    // 테스트 115: 좁은 스마트폰 직접 스크롤
    // ==========================================
    testWidgets('115. 좁은 스마트폰 직접 스크롤 보호', (tester) async {
      await expectProfileScrollInteraction(
        tester,
        screenSize: const Size(320, 480),
      );
    });

    // ==========================================
    // 테스트 116: 폴드 접힘 및 큰 글자
    // ==========================================
    testWidgets('116. 폴드 접힘 글자 2배 직접 스크롤 보호', (tester) async {
      await expectProfileScrollInteraction(
        tester,
        screenSize: const Size(344, 882),
        textScaleFactor: 2.0,
      );
    });

    // ==========================================
    // 테스트 117: 스마트폰 가로 및 큰 글자
    // ==========================================
    testWidgets('117. 스마트폰 가로 글자 2배 직접 스크롤 보호', (tester) async {
      await expectProfileScrollInteraction(
        tester,
        screenSize: const Size(800, 360),
        textScaleFactor: 2.0,
      );
    });

    // ==========================================
    // 테스트 118: 작은 화면 재시도 버튼 클릭
    // ==========================================
    testWidgets('118. 좁은 스마트폰 재시도 버튼 직접 클릭', (tester) async {
      await expectProfileScrollInteraction(
        tester,
        screenSize: const Size(320, 480),
        textScaleFactor: 2.0,
        retryAfterError: true,
      );
    });

    // ==========================================
    // 테스트 119: 가로 화면 재시도 버튼 클릭
    // ==========================================
    testWidgets('119. 스마트폰 가로 재시도 버튼 직접 클릭', (tester) async {
      await expectProfileScrollInteraction(
        tester,
        screenSize: const Size(800, 360),
        textScaleFactor: 2.0,
        retryAfterError: true,
      );
    });
  });

  // ==========================================
  // 153-15-6-4-4-11-5-9-5단계:
  // 그룹 W: 실제 Navigator 화면 이동 보호
  // ==========================================

  group('내 정보 화면 Navigator 이동 보호', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({
        'member_id': profile_test.customerMemberId,
        'jwt_token': profile_test.customerToken,
        'member_role': 'CUSTOMER',
        'member_name': '테스트손님',
        'test_cart_data': '[{"productId":116,"quantity":2}]',
        'test_app_setting': true,
        'test_saved_items': ['item1', 'item2'],
      });
    });

    // ==========================================
    // 테스트 120: 고객 확인 버튼
    // ==========================================
    testWidgets('120. 고객 확인 버튼 이전 화면 복귀 보호', (tester) async {
      await expectProfileNavigatorProtection(tester);
    });

    // ==========================================
    // 테스트 121: 관리자 확인 버튼
    // ==========================================
    testWidgets('121. 관리자 확인 버튼 이전 화면 복귀 보호', (tester) async {
      final prefs = await SharedPreferences.getInstance();

      await prefs.setString('member_id', profile_test.adminMemberId);

      await prefs.setString('jwt_token', profile_test.adminToken);

      await prefs.setString('member_role', 'ADMIN');

      await prefs.setString('member_name', '테스트관리자');

      await expectProfileNavigatorProtection(tester, isAdmin: true);
    });

    // ==========================================
    // 테스트 122: AppBar 뒤로가기
    // ==========================================
    testWidgets('122. AppBar 뒤로가기 이전 화면 복귀 보호', (tester) async {
      await expectProfileNavigatorProtection(tester, exitMethod: 'appBar');
    });

    // ==========================================
    // 테스트 123: 서버 오류 후 이전 화면
    // ==========================================
    testWidgets('123. HTTP 500 오류 이전 화면 복귀 보호', (tester) async {
      await expectProfileNavigatorProtection(
        tester,
        responseStatus: 500,
        exitMethod: 'returnButton',
      );
    });

    // ==========================================
    // 테스트 124: 인증 오류 후 이전 화면
    // ==========================================
    testWidgets('124. HTTP 401 보호 화면 이전 화면 복귀', (tester) async {
      await expectProfileNavigatorProtection(
        tester,
        responseStatus: 401,
        exitMethod: 'returnButton',
      );
    });

    // ==========================================
    // 테스트 125: 시스템 뒤로가기
    // ==========================================
    testWidgets('125. 시스템 뒤로가기 이전 화면 복귀 보호', (tester) async {
      await expectProfileNavigatorProtection(tester, exitMethod: 'systemBack');
    });

    // ==========================================
    // 테스트 126: 조회 중 뒤로가기
    // ==========================================
    testWidgets('126. 조회 진행 중 뒤로가기 및 지연 응답 보호', (tester) async {
      await expectProfileNavigatorProtection(
        tester,
        pendingRequest: true,
        exitMethod: 'appBar',
      );
    });
  });
}
