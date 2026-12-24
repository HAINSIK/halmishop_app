import 'dart:async';
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:halmishop_app/models/admin_notification_model.dart';
import 'package:halmishop_app/services/admin_notification_service.dart';
import 'package:halmishop_app/services/admin_notification_session.dart';
import 'package:halmishop_app/services/admin_notification_polling_service.dart';

// 153-15-4-1-6-5-3-2: 기본 조회 및 타이머 검증
const memberId = '1';
final token =
    'eyJhbGciOiJIUzI1NiJ9.${base64Url.encode(utf8.encode(jsonEncode({'sub': memberId}))).replaceAll('=', '')}.test-signature';

AdminNotificationEvent event(int id, {bool payment = false}) =>
    AdminNotificationEvent(
      id: id,
      orderId: 100 + id,
      eventType: payment
          ? AdminNotificationEventType.paymentRequest
          : AdminNotificationEventType.newOrder,
      customerName: '테스트 고객',
      totalPrice: 10000,
      createdAt: DateTime(2026, 12, 21),
    );

AdminNotificationEvents page(
  List<AdminNotificationEvent> events,
  int cursor, {
  bool hasMore = false,
}) => AdminNotificationEvents(
  events: events,
  lastEventId: cursor,
  hasMore: hasMore,
);

class FakeApi extends AdminNotificationService {
  Object? baselineError;
  Object? eventsError;
  int baselineCalls = 0;
  int baselineId = 10;
  final cursors = <int>[];
  final tokens = <String>[];
  final pages = <AdminNotificationEvents>[];
  Completer<AdminNotificationEvents>? pending;

  @override
  Future<AdminNotificationBaseline> fetchBaseline({
    required String token,
  }) async {
    baselineCalls++;
    tokens.add(token);
    if (baselineError != null) throw baselineError!;
    return AdminNotificationBaseline(lastEventId: baselineId);
  }

  @override
  Future<AdminNotificationEvents> fetchEvents({
    required String token,
    required int afterId,
    int limit = 50,
  }) async {
    cursors.add(afterId);
    tokens.add(token);
    if (eventsError != null) throw eventsError!;
    if (pending != null) return pending!.future;
    if (pages.isNotEmpty) return pages.removeAt(0);
    return page([], afterId);
  }
}

AdminNotificationPollingService createService(FakeApi api, {bool web = true}) =>
    AdminNotificationPollingService.forTesting(
      apiService: api,
      isWebEnvironment: web,
      captureSession:
          ({required String expectedMemberId, required String expectedToken}) =>
              AdminNotificationSession.captureForTesting(
                expectedMemberId: expectedMemberId,
                expectedToken: expectedToken,
                isWebEnvironment: web,
              ),
    );

void start(FakeAsync clock, AdminNotificationPollingService service) {
  bool? started;
  unawaited(
    service.start(memberId: memberId, token: token).then((value) {
      started = value;
    }),
  );
  clock.flushMicrotasks();
  expect(started, isTrue);
  clock.elapse(Duration.zero);
  clock.flushMicrotasks();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({
      'member_id': memberId,
      'jwt_token': token,
      'member_role': 'ADMIN',
    });
  });
  tearDown(() => SharedPreferences.setMockInitialValues({}));

  void scenario(
    String name,
    void Function(FakeAsync, FakeApi, AdminNotificationPollingService) body,
  ) {
    test(name, () {
      fakeAsync((clock) {
        final api = FakeApi();
        final service = createService(api);
        try {
          body(clock, api, service);
        } finally {
          service.dispose();
        }
      });
    });
  }

  scenario('01. 최초 기준점 확보 및 과거 이벤트 제외', (clock, api, service) {
    start(clock, service);
    expect(api.baselineCalls, 1);
    expect(api.cursors, [10]);
    expect(service.hasBaseline, isTrue);
    expect(service.lastEventId, 10);
    expect(service.pendingEventCount, 0);
    expect(service.status, AdminNotificationPollingStatus.polling);
  });
  scenario('02. 정상 조회 3초 주기', (clock, api, service) {
    start(clock, service);
    clock.elapse(const Duration(milliseconds: 2999));
    expect(api.cursors.length, 1);
    clock.elapse(const Duration(milliseconds: 1));
    expect(api.cursors.length, 2);
    clock.elapse(const Duration(seconds: 3));
    expect(api.cursors.length, 3);
  });
  scenario('03. 신규 주문 및 입금 요청 순서 유지', (clock, api, service) {
    api.pages.add(page([event(11), event(12, payment: true)], 12));
    start(clock, service);
    expect(service.pendingEvents.map((e) => e.id), [11, 12]);
    expect(service.firstPendingEvent!.isNewOrder, isTrue);
    expect(service.pendingEvents.last.isPaymentRequest, isTrue);
    expect(service.lastEventId, 12);
  });
  scenario('04. 다음 조회에 갱신된 기준점 전달', (clock, api, service) {
    api.pages.add(page([event(11)], 11));
    start(clock, service);
    clock.elapse(const Duration(seconds: 3));
    expect(api.cursors, [10, 11]);
    expect(service.pendingEventCount, 1);
  });
  scenario('05. 추가 페이지 즉시 조회', (clock, api, service) {
    api.pages.addAll([
      page(List.generate(50, (i) => event(11 + i)), 60, hasMore: true),
      page([event(61)], 61),
    ]);
    start(clock, service);
    expect(api.cursors, [10, 60]);
    expect(service.pendingEventCount, 51);
    expect(service.lastEventId, 61);
  });
  scenario('06. 동일 세션 중복 시작 시 기준점 유지', (clock, api, service) {
    api.pages.add(page([event(11)], 11));
    start(clock, service);
    start(clock, service);
    expect(api.baselineCalls, 1);
    expect(service.lastEventId, 11);
    expect(service.pendingEventCount, 1);
  });
  scenario('07. 진행 중 HTTP 요청 중복 방지', (clock, api, service) {
    final pending = Completer<AdminNotificationEvents>();
    api.pending = pending;
    start(clock, service);
    expect(service.isRequestInProgress, isTrue);
    clock.elapse(const Duration(seconds: 15));
    expect(api.cursors.length, 1);
    api.pending = null;
    pending.complete(page([], 10));
    clock.flushMicrotasks();
    expect(service.isRequestInProgress, isFalse);
    clock.elapse(const Duration(seconds: 3));
    expect(api.cursors.length, 2);
  });
  scenario('08. 모든 요청에 고정 로그인 토큰 사용', (clock, api, service) {
    start(clock, service);
    clock.elapse(const Duration(seconds: 6));
    expect(api.tokens, List.filled(4, token));
  });
  scenario('09. 알림 목록 외부 변경 차단', (clock, api, service) {
    api.pages.add(page([event(11)], 11));
    start(clock, service);
    expect(() => service.pendingEvents.clear(), throwsUnsupportedError);
    expect(service.pendingEventCount, 1);
  });
  scenario('10. stop 이후 타이머 및 대기열 정리', (clock, api, service) {
    api.pages.add(page([event(11)], 11));
    start(clock, service);
    service.stop();
    clock.elapse(const Duration(seconds: 30));
    expect(api.cursors.length, 1);
    expect(service.status, AdminNotificationPollingStatus.stopped);
    expect(service.hasBaseline, isFalse);
    expect(service.lastEventId, 0);
    expect(service.pendingEventCount, 0);
  });
  test('11. 가상 비웹 환경에서 조회 시작 차단', () {
    fakeAsync((clock) {
      final api = FakeApi();
      final service = createService(api, web: false);
      try {
        bool? result;
        unawaited(
          service.start(memberId: memberId, token: token).then((v) {
            result = v;
          }),
        );
        clock.flushMicrotasks();
        clock.elapse(const Duration(seconds: 10));
        expect(result, isFalse);
        expect(api.baselineCalls, 0);
        expect(api.cursors, isEmpty);
      } finally {
        service.dispose();
      }
    });
  });
  // 153-15-4-1-6-5-4: 오류 처리 및 자동 재시도
  scenario('12. 기준점 조회 실패 후 복구', (clock, api, service) {
    api.baselineError = const AdminNotificationException(
      type: AdminNotificationErrorType.network,
      message: 'network',
    );
    start(clock, service);
    expect(service.status, AdminNotificationPollingStatus.retrying);
    expect(service.hasBaseline, isFalse);
    expect(api.cursors, isEmpty);
    api.baselineError = null;
    clock.elapse(const Duration(seconds: 3));
    expect(api.baselineCalls, 2);
    expect(api.cursors, [10]);
    expect(service.status, AdminNotificationPollingStatus.polling);
    expect(service.failureCount, 0);
  });
  scenario('13. 연속 실패 재시도 간격 3 6 12 24 30 30초', (clock, api, service) {
    api.eventsError = const AdminNotificationException(
      type: AdminNotificationErrorType.network,
      message: 'network',
    );
    start(clock, service);
    for (final seconds in [3, 6, 12, 24, 30, 30]) {
      final calls = api.cursors.length;
      expect(service.status, AdminNotificationPollingStatus.retrying);
      clock.elapse(Duration(milliseconds: seconds * 1000 - 1));
      expect(api.cursors.length, calls);
      clock.elapse(const Duration(milliseconds: 1));
      expect(api.cursors.length, calls + 1);
    }
    expect(service.failureCount, 7);
    expect(service.lastEventId, 10);
  });
  scenario('14. 통신 복구 후 기준점과 대기열 보존', (clock, api, service) {
    api.pages.add(page([event(11)], 11));
    start(clock, service);
    api.eventsError = const AdminNotificationException(
      type: AdminNotificationErrorType.timeout,
      message: 'timeout',
    );
    clock.elapse(const Duration(seconds: 3));
    expect(service.status, AdminNotificationPollingStatus.retrying);
    expect(service.lastEventId, 11);
    expect(service.pendingEventCount, 0);
    expect(service.canExposePendingEvents, isFalse);
    api.eventsError = null;
    api.pages.add(page([event(12)], 12));
    clock.elapse(const Duration(seconds: 3));
    expect(api.cursors, [10, 11, 11]);
    expect(service.pendingEvents.map((e) => e.id), [11, 12]);
    expect(service.failureCount, 0);
    expect(service.lastError, isNull);
    expect(api.baselineCalls, 1);
  });
  for (final type in [
    AdminNotificationErrorType.timeout,
    AdminNotificationErrorType.network,
    AdminNotificationErrorType.invalidResponse,
    AdminNotificationErrorType.server,
  ]) {
    scenario('15. 일시 오류 재시도: ${type.name}', (clock, api, service) {
      api.eventsError = AdminNotificationException(
        type: type,
        message: 'temporary',
      );
      start(clock, service);
      expect(service.status, AdminNotificationPollingStatus.retrying);
      expect(service.lastError, 'temporary');
      api.eventsError = null;
      clock.elapse(const Duration(seconds: 3));
      expect(service.status, AdminNotificationPollingStatus.polling);
      expect(service.failureCount, 0);
    });
  }
  for (final type in [
    AdminNotificationErrorType.unauthorized,
    AdminNotificationErrorType.forbidden,
    AdminNotificationErrorType.badRequest,
  ]) {
    scenario('16. 중단 오류 처리: ${type.name}', (clock, api, service) {
      api.pages.add(page([event(11)], 11));
      start(clock, service);
      api.eventsError = AdminNotificationException(type: type, message: 'stop');
      clock.elapse(const Duration(seconds: 3));
      final expected = switch (type) {
        AdminNotificationErrorType.unauthorized =>
          AdminNotificationPollingStatus.unauthorized,
        AdminNotificationErrorType.forbidden =>
          AdminNotificationPollingStatus.forbidden,
        _ => AdminNotificationPollingStatus.failed,
      };
      expect(service.status, expected);
      expect(service.pendingEventCount, 0);
      expect(
        service.lastEventId,
        type == AdminNotificationErrorType.badRequest ? 11 : 0,
      );
      expect(
        service.hasBaseline,
        type == AdminNotificationErrorType.badRequest,
      );
      expect(service.lastError, 'stop');
      final calls = api.cursors.length;
      clock.elapse(const Duration(minutes: 2));
      expect(api.cursors.length, calls);
    });
  }
  scenario('17. 예상하지 못한 예외 후 재시도', (clock, api, service) {
    api.eventsError = StateError('unexpected');
    start(clock, service);
    expect(service.status, AdminNotificationPollingStatus.retrying);
    api.eventsError = null;
    clock.elapse(const Duration(seconds: 3));
    expect(service.status, AdminNotificationPollingStatus.polling);
  });
  scenario('18. 복구 이후 다시 실패하면 3초부터 재시도', (clock, api, service) {
    api.eventsError = const AdminNotificationException(
      type: AdminNotificationErrorType.network,
      message: 'network',
    );
    start(clock, service);
    clock.elapse(const Duration(seconds: 3));
    api.eventsError = null;
    clock.elapse(const Duration(seconds: 6));
    expect(service.failureCount, 0);
    api.eventsError = const AdminNotificationException(
      type: AdminNotificationErrorType.network,
      message: 'network',
    );
    clock.elapse(const Duration(seconds: 3));
    expect(service.failureCount, 1);
    final calls = api.cursors.length;
    clock.elapse(const Duration(seconds: 3));
    expect(api.cursors.length, calls + 1);
  });

  // 153-15-4-1-6-5-5: 인증 세션 및 계정 변경 보호
  scenario('19. 일반 고객은 최초 조회 차단', (clock, api, service) {
    SharedPreferences.setMockInitialValues({
      'member_id': memberId,
      'jwt_token': token,
      'member_role': 'CUSTOMER',
    });
    bool? result;
    unawaited(
      service.start(memberId: memberId, token: token).then((v) {
        result = v;
      }),
    );
    clock.flushMicrotasks();
    clock.elapse(const Duration(seconds: 30));
    expect(result, isFalse);
    expect(api.baselineCalls, 0);
    expect(api.cursors, isEmpty);
  });
  scenario('20. 조회 전 회원 변경 감지', (clock, api, service) {
    api.pages.add(page([event(11)], 11));
    start(clock, service);
    SharedPreferences.setMockInitialValues({
      'member_id': '2',
      'jwt_token': token,
      'member_role': 'ADMIN',
    });
    clock.elapse(const Duration(seconds: 3));
    expect(service.status, AdminNotificationPollingStatus.stopped);
    expect(service.pendingEventCount, 0);
    expect(service.lastEventId, 0);
    expect(api.cursors, [10]);
  });
  scenario('21. 동일 회원 JWT 변경 감지', (clock, api, service) {
    start(clock, service);
    SharedPreferences.setMockInitialValues({
      'member_id': memberId,
      'jwt_token': '$token-new',
      'member_role': 'ADMIN',
    });
    clock.elapse(const Duration(seconds: 3));
    expect(service.status, AdminNotificationPollingStatus.stopped);
    expect(api.cursors, [10]);
  });
  scenario('22. 관리자 권한 변경 감지', (clock, api, service) {
    api.pages.add(page([event(11)], 11));
    start(clock, service);
    SharedPreferences.setMockInitialValues({
      'member_id': memberId,
      'jwt_token': token,
      'member_role': 'CUSTOMER',
    });
    clock.elapse(const Duration(seconds: 3));
    expect(service.status, AdminNotificationPollingStatus.forbidden);
    expect(service.pendingEventCount, 0);
    expect(service.hasBaseline, isFalse);
    expect(api.cursors, [10]);
  });
  scenario('23. 저장소 오류 시 숨김 및 정상 복구', (clock, api, service) {
    api.pages.add(page([event(11)], 11));
    start(clock, service);
    SharedPreferences.setMockInitialValues({
      'member_id': 1,
      'jwt_token': token,
      'member_role': 'ADMIN',
    });
    clock.elapse(const Duration(seconds: 3));
    expect(service.status, AdminNotificationPollingStatus.retrying);
    expect(service.pendingEventCount, 0);
    expect(service.lastEventId, 11);
    expect(api.cursors, [10]);
    SharedPreferences.setMockInitialValues({
      'member_id': memberId,
      'jwt_token': token,
      'member_role': 'ADMIN',
    });
    clock.elapse(const Duration(seconds: 3));
    expect(service.status, AdminNotificationPollingStatus.polling);
    expect(service.pendingEvents.map((e) => e.id), [11]);
    expect(api.cursors, [10, 11]);
  });
  scenario('24. 응답 대기 중 로그아웃 정보 삭제', (clock, api, service) {
    final pending = Completer<AdminNotificationEvents>();
    api.pending = pending;
    start(clock, service);
    SharedPreferences.setMockInitialValues({});
    api.pending = null;
    pending.complete(page([event(11)], 11));
    clock.flushMicrotasks();
    expect(service.status, AdminNotificationPollingStatus.stopped);
    expect(service.pendingEventCount, 0);
    expect(service.lastEventId, 0);
    expect(service.isRequestInProgress, isFalse);
  });
  scenario('25. 응답 대기 중 stop 이후 이전 응답 폐기', (clock, api, service) {
    final pending = Completer<AdminNotificationEvents>();
    api.pending = pending;
    start(clock, service);
    service.stop();
    api.pending = null;
    pending.complete(page([event(11)], 11));
    clock.flushMicrotasks();
    clock.elapse(const Duration(seconds: 30));
    expect(service.status, AdminNotificationPollingStatus.stopped);
    expect(service.lastEventId, 0);
    expect(service.pendingEventCount, 0);
    expect(api.cursors, [10]);
  });
  scenario('26. 새 계정 시작 후 이전 계정 응답 폐기', (clock, api, service) {
    final pending = Completer<AdminNotificationEvents>();
    api.pending = pending;
    start(clock, service);
    final newToken =
        'eyJhbGciOiJIUzI1NiJ9.${base64Url.encode(utf8.encode(jsonEncode({'sub': '2'}))).replaceAll('=', '')}.test-signature';
    SharedPreferences.setMockInitialValues({
      'member_id': '2',
      'jwt_token': newToken,
      'member_role': 'ADMIN',
    });
    api.baselineId = 20;
    bool? result;
    unawaited(
      service.start(memberId: '2', token: newToken).then((v) {
        result = v;
      }),
    );
    clock.flushMicrotasks();
    expect(result, isTrue);
    clock.elapse(Duration.zero);
    expect(api.baselineCalls, 1);
    api.pending = null;
    pending.complete(page([event(11)], 11));
    clock.flushMicrotasks();
    clock.elapse(const Duration(seconds: 3));
    expect(api.baselineCalls, 2);
    expect(api.cursors, [10, 20]);
    expect(api.tokens.last, newToken);
    expect(service.lastEventId, 20);
    expect(service.pendingEventCount, 0);
    expect(service.status, AdminNotificationPollingStatus.polling);
  });

  // 153-15-4-1-6-5-6: 로그아웃 일시정지 및 실패 복구
  scenario('27. pause 시 조회 중단 및 알림 숨김', (clock, api, service) {
    api.pages.add(page([event(11)], 11));
    start(clock, service);
    service.pause();
    expect(service.status, AdminNotificationPollingStatus.paused);
    expect(service.lastEventId, 11);
    expect(service.hasBaseline, isTrue);
    expect(service.pendingEventCount, 0);
    expect(service.canAcknowledgeEvents, isFalse);
    clock.elapse(const Duration(seconds: 30));
    expect(api.cursors, [10]);
  });
  scenario('28. pause 중 start 차단', (clock, api, service) {
    start(clock, service);
    service.pause();
    bool? result;
    unawaited(
      service.start(memberId: memberId, token: token).then((v) {
        result = v;
      }),
    );
    clock.flushMicrotasks();
    expect(result, isFalse);
    expect(service.status, AdminNotificationPollingStatus.paused);
    expect(api.baselineCalls, 1);
  });
  scenario('29. 동일 세션 복구 후 기준점 및 대기열 유지', (clock, api, service) {
    api.pages.add(page([event(11)], 11));
    start(clock, service);
    service.pause();
    api.pages.add(page([event(12)], 12));
    bool? result;
    unawaited(
      service.resume(memberId: memberId, token: token).then((v) {
        result = v;
      }),
    );
    clock.flushMicrotasks();
    expect(result, isTrue);
    expect(service.status, AdminNotificationPollingStatus.initializing);
    expect(service.pendingEventCount, 0);
    clock.elapse(Duration.zero);
    expect(service.status, AdminNotificationPollingStatus.polling);
    expect(api.baselineCalls, 1);
    expect(api.cursors, [10, 11]);
    expect(service.pendingEvents.map((e) => e.id), [11, 12]);
  });
  scenario('30. pause 이전 진행 중 응답 폐기 및 재조회', (clock, api, service) {
    api.pages.add(page([event(11)], 11));
    start(clock, service);
    final pending = Completer<AdminNotificationEvents>();
    api.pending = pending;
    clock.elapse(const Duration(seconds: 3));
    service.pause();
    api.pending = null;
    pending.complete(page([event(12)], 12));
    clock.flushMicrotasks();
    expect(service.lastEventId, 11);
    expect(service.status, AdminNotificationPollingStatus.paused);
    api.pages.add(page([event(12)], 12));
    unawaited(service.resume(memberId: memberId, token: token));
    clock.flushMicrotasks();
    clock.elapse(Duration.zero);
    expect(api.cursors, [10, 11, 11]);
    expect(service.pendingEvents.map((e) => e.id), [11, 12]);
  });
  scenario('31. 다른 복구 인증정보 차단', (clock, api, service) {
    start(clock, service);
    service.pause();
    bool? result;
    unawaited(
      service.resume(memberId: '2', token: token).then((v) {
        result = v;
      }),
    );
    clock.flushMicrotasks();
    expect(result, isFalse);
    expect(service.status, AdminNotificationPollingStatus.stopped);
    expect(service.lastEventId, 0);
  });
  scenario('32. 복구 시 관리자 권한 변경 차단', (clock, api, service) {
    start(clock, service);
    service.pause();
    SharedPreferences.setMockInitialValues({
      'member_id': memberId,
      'jwt_token': token,
      'member_role': 'CUSTOMER',
    });
    bool? result;
    unawaited(
      service.resume(memberId: memberId, token: token).then((v) {
        result = v;
      }),
    );
    clock.flushMicrotasks();
    expect(result, isFalse);
    expect(service.status, AdminNotificationPollingStatus.forbidden);
    expect(service.lastEventId, 0);
  });
  scenario('33. 복구 중 저장소 오류 시 일시정지 유지', (clock, api, service) {
    api.pages.add(page([event(11)], 11));
    start(clock, service);
    service.pause();
    SharedPreferences.setMockInitialValues({
      'member_id': 1,
      'jwt_token': token,
      'member_role': 'ADMIN',
    });
    bool? result;
    unawaited(
      service.resume(memberId: memberId, token: token).then((v) {
        result = v;
      }),
    );
    clock.flushMicrotasks();
    expect(result, isFalse);
    expect(service.status, AdminNotificationPollingStatus.paused);
    expect(service.lastEventId, 11);
    expect(service.pendingEventCount, 0);
    SharedPreferences.setMockInitialValues({
      'member_id': memberId,
      'jwt_token': token,
      'member_role': 'ADMIN',
    });
    unawaited(service.resume(memberId: memberId, token: token));
    clock.flushMicrotasks();
    clock.elapse(Duration.zero);
    expect(service.pendingEvents.map((e) => e.id), [11]);
  });
  scenario('34. HTTP 400 중단 상태는 복구 후에도 유지', (clock, api, service) {
    api.eventsError = const AdminNotificationException(
      type: AdminNotificationErrorType.badRequest,
      message: 'bad request',
    );
    start(clock, service);
    service.pause();
    api.eventsError = null;
    bool? result;
    unawaited(
      service.resume(memberId: memberId, token: token).then((v) {
        result = v;
      }),
    );
    clock.flushMicrotasks();
    expect(result, isTrue);
    expect(service.status, AdminNotificationPollingStatus.failed);
    expect(service.lastError, 'bad request');
    clock.elapse(const Duration(seconds: 30));
    expect(api.cursors, [10]);
  });
  scenario('35. 로그아웃 완료 후 복구 차단', (clock, api, service) {
    start(clock, service);
    service.pause();
    service.stop();
    bool? result;
    unawaited(
      service.resume(memberId: memberId, token: token).then((v) {
        result = v;
      }),
    );
    clock.flushMicrotasks();
    expect(result, isFalse);
    expect(service.status, AdminNotificationPollingStatus.stopped);
    expect(service.hasBaseline, isFalse);
    clock.elapse(const Duration(seconds: 30));
    expect(api.cursors, [10]);
  });

  // 알림 순차 확인 및 대기열 보호
  scenario('41. 첫 알림 확인 후 다음 알림 노출', (clock, api, service) {
    api.pages.add(page([event(11), event(12, payment: true)], 12));
    start(clock, service);
    bool? result;
    unawaited(
      service.acknowledgeEvent(11).then((v) {
        result = v;
      }),
    );
    clock.flushMicrotasks();
    expect(result, isTrue);
    expect(service.firstPendingEvent?.id, 12);
    expect(service.lastEventId, 12);
  });
  scenario('42. 순서가 아닌 알림 확인 차단', (clock, api, service) {
    api.pages.add(page([event(11), event(12)], 12));
    start(clock, service);
    bool? result;
    unawaited(
      service.acknowledgeEvent(12).then((v) {
        result = v;
      }),
    );
    clock.flushMicrotasks();
    expect(result, isFalse);
    expect(service.pendingEvents.map((e) => e.id), [11, 12]);
  });
  scenario('43. 동일 알림 동시 확인은 한 번만 성공', (clock, api, service) {
    api.pages.add(page([event(11), event(12)], 12));
    start(clock, service);
    final results = <bool>[];
    unawaited(service.acknowledgeEvent(11).then(results.add));
    unawaited(service.acknowledgeEvent(11).then(results.add));
    clock.flushMicrotasks();
    expect(results, unorderedEquals([true, false]));
    expect(service.pendingEvents.map((e) => e.id), [12]);
  });
  scenario('44. 이미 확인한 이벤트 재등록 방지', (clock, api, service) {
    api.pages.add(page([event(11)], 11));
    start(clock, service);
    unawaited(service.acknowledgeEvent(11));
    clock.flushMicrotasks();
    // 의도적으로 중복 이벤트를 반환하는 가상 API
    api.pages.add(page([event(11), event(12), event(12)], 12));
    clock.elapse(const Duration(seconds: 3));
    expect(service.pendingEvents.map((e) => e.id), [12]);
    expect(service.lastEventId, 12);
  });
  scenario('45. 일시정지 중 알림 확인 차단', (clock, api, service) {
    api.pages.add(page([event(11)], 11));
    start(clock, service);
    service.pause();
    bool? result;
    unawaited(
      service.acknowledgeEvent(11).then((v) {
        result = v;
      }),
    );
    clock.flushMicrotasks();
    expect(result, isFalse);
    expect(service.pendingEventCount, 0);
    unawaited(service.resume(memberId: memberId, token: token));
    clock.flushMicrotasks();
    clock.elapse(Duration.zero);
    expect(service.firstPendingEvent?.id, 11);
  });
  scenario('46. 알림 확인 시 관리자 권한 재검증', (clock, api, service) {
    api.pages.add(page([event(11)], 11));
    start(clock, service);
    SharedPreferences.setMockInitialValues({
      'member_id': memberId,
      'jwt_token': token,
      'member_role': 'CUSTOMER',
    });
    bool? result;
    unawaited(
      service.acknowledgeEvent(11).then((v) {
        result = v;
      }),
    );
    clock.flushMicrotasks();
    expect(result, isFalse);
    expect(service.status, AdminNotificationPollingStatus.forbidden);
    expect(service.pendingEventCount, 0);
    expect(service.lastEventId, 0);
  });
  scenario('47. 알림 확인 중 저장소 오류 후 대기열 복구', (clock, api, service) {
    api.pages.add(page([event(11)], 11));
    start(clock, service);
    SharedPreferences.setMockInitialValues({
      'member_id': 1,
      'jwt_token': token,
      'member_role': 'ADMIN',
    });
    bool? result;
    unawaited(
      service.acknowledgeEvent(11).then((v) {
        result = v;
      }),
    );
    clock.flushMicrotasks();
    expect(result, isFalse);
    expect(service.status, AdminNotificationPollingStatus.retrying);
    expect(service.pendingEventCount, 0);
    expect(service.lastEventId, 11);
    SharedPreferences.setMockInitialValues({
      'member_id': memberId,
      'jwt_token': token,
      'member_role': 'ADMIN',
    });
    clock.elapse(const Duration(seconds: 3));
    expect(service.status, AdminNotificationPollingStatus.polling);
    expect(service.firstPendingEvent?.id, 11);
  });
  scenario('48. 알림 확인 도중 로그아웃 시 응답 무효화', (clock, api, service) {
    api.pages.add(page([event(11)], 11));
    start(clock, service);
    bool? result;
    unawaited(
      service.acknowledgeEvent(11).then((v) {
        result = v;
      }),
    );
    service.stop();
    clock.flushMicrotasks();
    expect(result, isFalse);
    expect(service.status, AdminNotificationPollingStatus.stopped);
    expect(service.pendingEventCount, 0);
    expect(service.lastEventId, 0);
  });
}
