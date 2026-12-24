import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:halmishop_app/controllers/admin_notification_controller.dart';
import 'package:halmishop_app/models/admin_notification_model.dart';
import 'package:halmishop_app/services/admin_notification_polling_service.dart';
import 'package:halmishop_app/services/admin_notification_sound_service.dart';
import 'package:halmishop_app/services/admin_notification_service.dart';

// 153-15-5-4-9-3-1단계:
// 기존 Polling 테스트 도우미 재사용
import 'admin_notification_polling_service_test.dart' as polling_test;

// ==========================================
// 153-15-5-4-9-3-1단계:
// 관리자 알림 테스트용 소리 서비스
// ==========================================

class FakeSoundService implements AdminNotificationSoundService {
  bool supported = true;
  bool unlocked = false;
  bool unlocking = false;
  bool disposed = false;

  bool unlockResult = true;
  bool playResult = true;

  int unlockCalls = 0;
  int stopCalls = 0;
  int disposeCalls = 0;

  int _requestVersion = 0;

  Object? unlockError;
  Object? playError;

  Completer<bool>? pendingUnlock;
  Completer<bool>? pendingPlay;

  // 요청된 음성 종류 기록
  final playCalls = <AdminNotificationEventType>[];

  @override
  bool get isSupported => supported && !disposed;

  @override
  bool get isUnlocked => !disposed && unlocked;

  @override
  bool get isUnlocking => !disposed && unlocking;

  // ==========================================
  // 소리 활성화 요청
  // ==========================================

  @override
  Future<bool> unlock() async {
    if (!isSupported) return false;

    if (isUnlocked) return true;

    if (isUnlocking) return false;

    unlockCalls++;

    final version = ++_requestVersion;

    unlocking = true;

    try {
      if (unlockError != null) {
        throw unlockError!;
      }

      final result = pendingUnlock != null
          ? await pendingUnlock!.future
          : unlockResult;

      if (disposed || version != _requestVersion) {
        return false;
      }

      unlocked = result;

      return result;
    } finally {
      if (!disposed && version == _requestVersion) {
        unlocking = false;
      }
    }
  }

  // ==========================================
  // 음성 재생 요청
  // ==========================================

  @override
  Future<bool> play(AdminNotificationEventType eventType) async {
    if (!isSupported || !isUnlocked || isUnlocking) {
      return false;
    }

    final version = ++_requestVersion;

    playCalls.add(eventType);

    if (playError != null) {
      throw playError!;
    }

    final result = pendingPlay != null ? await pendingPlay!.future : playResult;

    if (disposed || version != _requestVersion) {
      return false;
    }

    if (!result) {
      unlocked = false;
    }

    return result;
  }

  // ==========================================
  // 음성 중단 및 이전 요청 무효화
  // ==========================================

  @override
  void stop() {
    if (disposed) return;

    stopCalls++;

    _requestVersion++;

    unlocking = false;
  }

  // ==========================================
  // 소리 서비스 종료
  // ==========================================

  @override
  void dispose() {
    if (disposed) return;

    disposeCalls++;

    _requestVersion++;

    disposed = true;
    unlocked = false;
    unlocking = false;
  }
}

// ==========================================
// 153-15-5-4-9-3-1단계:
// 관리자 알림 컨트롤러 테스트 환경
// ==========================================

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({
      'member_id': polling_test.memberId,
      'jwt_token': polling_test.token,
      'member_role': 'ADMIN',
    });
  });

  tearDown(() {
    SharedPreferences.setMockInitialValues({});
  });

  // 공통 테스트 환경
  void scenario(
    String name,
    void Function(
      FakeAsync,
      polling_test.FakeApi,
      AdminNotificationPollingService,
      FakeSoundService,
      AdminNotificationController,
    )
    body,
  ) {
    test(name, () {
      fakeAsync((clock) {
        final api = polling_test.FakeApi();

        final pollingService = polling_test.createService(api);

        final soundService = FakeSoundService();

        final baseTime = DateTime(2026, 12, 22);

        final controller = AdminNotificationController(
          pollingService: pollingService,
          soundService: soundService,
          now: () => baseTime.add(clock.elapsed),
        );

        try {
          body(clock, api, pollingService, soundService, controller);
        } finally {
          controller.dispose();

          pollingService.dispose();

          clock.flushMicrotasks();
        }
      });
    });
  }

  // ==========================================
  // 테스트 환경 기본 연결 확인
  // ==========================================

  scenario('00. 컨트롤러 테스트 환경 기본 연결', (clock, api, polling, sound, controller) {
    expect(controller.isDisposed, isFalse);

    expect(controller.isSupported, isTrue);

    expect(controller.isSoundUnlocked, isFalse);

    expect(controller.isSoundUnlocking, isFalse);

    expect(controller.currentEvent, isNull);

    expect(controller.pendingEventCount, 0);

    expect(controller.playCount, 0);

    expect(controller.isRepeatTimerActive, isFalse);

    expect(controller.canShowNotification, isFalse);

    expect(controller.canUnlockSound, isFalse);

    expect(sound.playCalls, isEmpty);

    expect(api.baselineCalls, 0);
  });

  // ==========================================
  // 153-15-5-4-9-4-1단계:
  // A. 기본 상태 및 Polling 연동 테스트
  // ==========================================

  scenario('01. 정상 관리자 Polling 연결', (clock, api, polling, sound, controller) {
    polling_test.start(clock, polling);

    expect(controller.pollingStatus, AdminNotificationPollingStatus.polling);

    expect(controller.canUnlockSound, isTrue);
    expect(controller.canShowNotification, isFalse);
    expect(controller.currentEvent, isNull);
    expect(controller.pendingEventCount, 0);
    expect(sound.playCalls, isEmpty);
  });

  scenario('02. 웹 소리 미지원 환경 차단', (clock, api, polling, sound, controller) {
    sound.supported = false;

    api.pages.add(polling_test.page([polling_test.event(11)], 11));

    polling_test.start(clock, polling);

    bool? result;

    unawaited(
      controller.unlockSound().then((value) {
        result = value;
      }),
    );

    clock.flushMicrotasks();

    expect(controller.isSupported, isFalse);
    expect(controller.canUnlockSound, isFalse);
    expect(controller.canShowNotification, isFalse);
    expect(controller.currentEvent, isNull);
    expect(controller.pendingEventCount, 0);
    expect(result, isFalse);
    expect(sound.unlockCalls, 0);
    expect(sound.playCalls, isEmpty);
  });

  scenario('03. 기존 대기 이벤트 연결', (clock, api, polling, sound, controller) {
    api.pages.add(polling_test.page([polling_test.event(11)], 11));

    polling_test.start(clock, polling);

    expect(controller.hasCurrentEvent, isTrue);
    expect(controller.currentEvent?.id, 11);
    expect(controller.trackedEventId, 11);
    expect(controller.canShowNotification, isTrue);
    expect(controller.firstDisplayedAt, isNotNull);
    expect(controller.playCount, 0);
    expect(controller.lastProcessedSlot, -1);
  });

  scenario('04. 현재 이벤트 상세 정보 일치', (clock, api, polling, sound, controller) {
    final event = polling_test.event(11, payment: true);

    api.pages.add(polling_test.page([event], 11));

    polling_test.start(clock, polling);

    final current = controller.currentEvent!;

    expect(current.id, event.id);
    expect(current.orderId, event.orderId);
    expect(current.customerName, event.customerName);
    expect(current.totalPrice, event.totalPrice);
    expect(current.createdAt, event.createdAt);

    expect(current.eventType, AdminNotificationEventType.paymentRequest);

    expect(current.isPaymentRequest, isTrue);
    expect(current.isNewOrder, isFalse);
  });

  scenario('05. 전체 및 추가 대기 건수 일치', (clock, api, polling, sound, controller) {
    api.pages.add(
      polling_test.page([
        polling_test.event(11),
        polling_test.event(12, payment: true),
        polling_test.event(13),
      ], 13),
    );

    polling_test.start(clock, polling);

    expect(controller.currentEvent?.id, 11);
    expect(controller.pendingEventCount, 3);
    expect(controller.remainingEventCount, 2);

    expect(polling.pendingEvents.map((event) => event.id), [11, 12, 13]);

    expect(sound.playCalls, isEmpty);
  });

  scenario('06. 동일 Polling 반복 통지 보호', (clock, api, polling, sound, controller) {
    api.pages.add(polling_test.page([polling_test.event(11)], 11));

    polling_test.start(clock, polling);

    int notificationCount = 0;

    void listener() {
      notificationCount++;
    }

    controller.addListener(listener);

    try {
      clock.elapse(const Duration(seconds: 15));

      clock.flushMicrotasks();

      // 최초 조회 1회 + 추가 조회 5회
      expect(api.cursors.length, 6);

      // 동일 이벤트의 불필요한 상태 통지 방지
      expect(notificationCount, 0);

      expect(controller.currentEvent?.id, 11);
      expect(controller.pendingEventCount, 1);
      expect(controller.playCount, 0);
      expect(sound.playCalls, isEmpty);
    } finally {
      controller.removeListener(listener);
    }
  });

  scenario('07. 동일 이벤트 최초 표시 시간 유지', (clock, api, polling, sound, controller) {
    api.pages.add(polling_test.page([polling_test.event(11)], 11));

    polling_test.start(clock, polling);

    final firstDisplayedAt = controller.firstDisplayedAt;

    expect(controller.eventElapsedTime, Duration.zero);

    clock.elapse(const Duration(seconds: 15));

    expect(controller.firstDisplayedAt, firstDisplayedAt);

    expect(controller.eventElapsedTime, const Duration(seconds: 15));

    expect(controller.trackedEventId, 11);
    expect(controller.lastProcessedSlot, -1);
    expect(controller.playCount, 0);
  });

  scenario('08. 대기 이벤트 제거 시 상태 초기화', (clock, api, polling, sound, controller) {
    api.pages.add(polling_test.page([polling_test.event(11)], 11));

    polling_test.start(clock, polling);

    expect(controller.currentEvent?.id, 11);

    bool? result;

    unawaited(
      polling.acknowledgeEvent(11).then((value) {
        result = value;
      }),
    );

    clock.flushMicrotasks();

    expect(result, isTrue);
    expect(controller.currentEvent, isNull);
    expect(controller.trackedEventId, isNull);
    expect(controller.firstDisplayedAt, isNull);
    expect(controller.hasCurrentEvent, isFalse);
    expect(controller.canShowNotification, isFalse);
    expect(controller.pendingEventCount, 0);
    expect(controller.remainingEventCount, 0);
    expect(controller.playCount, 0);
    expect(controller.lastProcessedSlot, -1);
    expect(controller.isRepeatTimerActive, isFalse);
    expect(controller.isRepeatScheduleCompleted, isFalse);
    expect(controller.eventElapsedTime, Duration.zero);
    expect(controller.canUnlockSound, isTrue);
  });

  // ==========================================
  // 153-15-5-4-9-4-3단계:
  // B. 소리 활성화 및 최초 음성 재생 테스트
  // ==========================================

  scenario('09. 초기 소리 미활성화', (clock, api, polling, sound, controller) {
    polling_test.start(clock, polling);

    expect(controller.isSupported, isTrue);
    expect(controller.isSoundUnlocked, isFalse);
    expect(controller.isSoundUnlocking, isFalse);
    expect(controller.canUnlockSound, isTrue);

    expect(sound.unlockCalls, 0);
    expect(sound.playCalls, isEmpty);
    expect(controller.isRepeatTimerActive, isFalse);
  });

  scenario('10. 정상 관리자 소리 활성화', (clock, api, polling, sound, controller) {
    polling_test.start(clock, polling);

    bool? result;

    unawaited(
      controller.unlockSound().then((value) {
        result = value;
      }),
    );

    clock.flushMicrotasks();

    expect(result, isTrue);
    expect(controller.isSoundUnlocked, isTrue);
    expect(controller.isSoundUnlocking, isFalse);
    expect(controller.canUnlockSound, isFalse);
    expect(sound.unlockCalls, 1);

    // 이미 활성화된 상태에서 재요청
    bool? secondResult;

    unawaited(
      controller.unlockSound().then((value) {
        secondResult = value;
      }),
    );

    clock.flushMicrotasks();

    expect(secondResult, isTrue);
    expect(sound.unlockCalls, 1);
  });

  scenario('11. 대기 이벤트 없이 소리 활성화', (clock, api, polling, sound, controller) {
    polling_test.start(clock, polling);

    unawaited(controller.unlockSound());

    clock.flushMicrotasks();

    expect(controller.isSoundUnlocked, isTrue);
    expect(controller.currentEvent, isNull);
    expect(controller.pendingEventCount, 0);
    expect(controller.playCount, 0);
    expect(controller.isRepeatTimerActive, isFalse);
    expect(sound.playCalls, isEmpty);

    clock.elapse(const Duration(seconds: 120));

    expect(controller.isSoundUnlocked, isTrue);
    expect(controller.currentEvent, isNull);
    expect(controller.playCount, 0);
    expect(sound.playCalls, isEmpty);
    expect(controller.isRepeatTimerActive, isFalse);
  });

  scenario('12. 미활성화 상태 음성 재생 차단', (clock, api, polling, sound, controller) {
    api.pages.add(polling_test.page([polling_test.event(11)], 11));

    polling_test.start(clock, polling);

    expect(controller.canShowNotification, isTrue);
    expect(controller.isSoundUnlocked, isFalse);

    clock.elapse(const Duration(seconds: 60));

    expect(controller.currentEvent?.id, 11);
    expect(controller.canShowNotification, isTrue);
    expect(controller.playCount, 0);
    expect(controller.isRepeatTimerActive, isFalse);
    expect(sound.playCalls, isEmpty);
  });

  scenario('13. 신규 주문 음성 선택', (clock, api, polling, sound, controller) {
    polling_test.start(clock, polling);

    unawaited(controller.unlockSound());

    clock.flushMicrotasks();

    api.pages.add(polling_test.page([polling_test.event(11)], 11));

    clock.elapse(const Duration(seconds: 3));

    clock.flushMicrotasks();

    expect(controller.currentEvent?.id, 11);
    expect(controller.currentEvent?.isNewOrder, isTrue);

    expect(sound.playCalls, [AdminNotificationEventType.newOrder]);

    expect(controller.playCount, 1);
    expect(controller.lastProcessedSlot, 0);
    expect(controller.isRepeatTimerActive, isTrue);
    expect(controller.isPlayingRequest, isFalse);
  });

  scenario('14. 입금 확인 요청 음성 선택', (clock, api, polling, sound, controller) {
    polling_test.start(clock, polling);

    unawaited(controller.unlockSound());

    clock.flushMicrotasks();

    api.pages.add(
      polling_test.page([polling_test.event(11, payment: true)], 11),
    );

    clock.elapse(const Duration(seconds: 3));

    clock.flushMicrotasks();

    expect(controller.currentEvent?.id, 11);

    expect(controller.currentEvent?.isPaymentRequest, isTrue);

    expect(sound.playCalls, [AdminNotificationEventType.paymentRequest]);

    expect(controller.playCount, 1);
    expect(controller.lastProcessedSlot, 0);
    expect(controller.isRepeatTimerActive, isTrue);
  });

  scenario('15. 소리 활성화 중복 요청 차단', (clock, api, polling, sound, controller) {
    polling_test.start(clock, polling);

    final pending = Completer<bool>();

    sound.pendingUnlock = pending;

    bool? firstResult;
    bool? secondResult;

    unawaited(
      controller.unlockSound().then((value) {
        firstResult = value;
      }),
    );

    expect(controller.isSoundUnlocking, isTrue);
    expect(controller.canUnlockSound, isFalse);

    unawaited(
      controller.unlockSound().then((value) {
        secondResult = value;
      }),
    );

    clock.flushMicrotasks();

    expect(firstResult, isNull);
    expect(secondResult, isFalse);
    expect(sound.unlockCalls, 1);

    sound.pendingUnlock = null;

    pending.complete(true);

    clock.flushMicrotasks();

    expect(firstResult, isTrue);
    expect(controller.isSoundUnlocked, isTrue);
    expect(controller.isSoundUnlocking, isFalse);
    expect(sound.unlockCalls, 1);
  });

  scenario('16. 소리 활성화 실패 및 재시도', (clock, api, polling, sound, controller) {
    polling_test.start(clock, polling);

    sound.unlockResult = false;

    bool? firstResult;

    unawaited(
      controller.unlockSound().then((value) {
        firstResult = value;
      }),
    );

    clock.flushMicrotasks();

    expect(firstResult, isFalse);
    expect(controller.isSoundUnlocked, isFalse);
    expect(controller.isSoundUnlocking, isFalse);
    expect(controller.canUnlockSound, isTrue);
    expect(sound.unlockCalls, 1);
    expect(sound.playCalls, isEmpty);

    // 활성화 실패 후 다시 시도
    sound.unlockResult = true;

    bool? secondResult;

    unawaited(
      controller.unlockSound().then((value) {
        secondResult = value;
      }),
    );

    clock.flushMicrotasks();

    expect(secondResult, isTrue);
    expect(controller.isSoundUnlocked, isTrue);
    expect(controller.canUnlockSound, isFalse);
    expect(sound.unlockCalls, 2);
  });

  scenario('17. 대기 이벤트 소리 활성화 후 최초 재생', (
    clock,
    api,
    polling,
    sound,
    controller,
  ) {
    api.pages.add(polling_test.page([polling_test.event(11)], 11));

    polling_test.start(clock, polling);

    final firstDisplayedAt = controller.firstDisplayedAt;

    clock.elapse(const Duration(seconds: 10));

    expect(controller.playCount, 0);
    expect(sound.playCalls, isEmpty);

    bool? result;

    unawaited(
      controller.unlockSound().then((value) {
        result = value;
      }),
    );

    clock.flushMicrotasks();

    expect(result, isTrue);
    expect(controller.isSoundUnlocked, isTrue);
    expect(controller.currentEvent?.id, 11);

    expect(sound.playCalls, [AdminNotificationEventType.newOrder]);

    expect(controller.playCount, 1);
    expect(controller.lastProcessedSlot, 0);

    // 활성화 시점에 최초 표시 시간 초기화 금지
    expect(controller.firstDisplayedAt, firstDisplayedAt);

    expect(controller.eventElapsedTime, const Duration(seconds: 10));

    expect(controller.getDelayUntilSlot(1), const Duration(seconds: 20));

    expect(controller.isRepeatTimerActive, isTrue);
  });

  scenario('18. 최초 음성 중복 재생 차단', (clock, api, polling, sound, controller) {
    api.pages.add(polling_test.page([polling_test.event(11)], 11));

    polling_test.start(clock, polling);

    unawaited(controller.unlockSound());

    clock.flushMicrotasks();

    final firstDisplayedAt = controller.firstDisplayedAt;

    expect(controller.playCount, 1);
    expect(sound.playCalls.length, 1);

    // 3초 주기 Polling 반복 조회
    clock.elapse(const Duration(seconds: 29));

    clock.flushMicrotasks();

    expect(api.cursors.length, 10);

    expect(controller.currentEvent?.id, 11);
    expect(controller.playCount, 1);
    expect(sound.playCalls.length, 1);
    expect(controller.lastProcessedSlot, 0);
    expect(controller.isRepeatTimerActive, isTrue);

    expect(controller.firstDisplayedAt, firstDisplayedAt);

    // 이미 활성화된 상태에서 다시 활성화 요청
    unawaited(controller.unlockSound());

    clock.flushMicrotasks();

    expect(sound.unlockCalls, 1);
    expect(sound.playCalls.length, 1);
    expect(controller.playCount, 1);
  });

  // ==========================================
  // 153-15-5-4-9-5-1단계:
  // C. 반복 재생 및 시간 경계 테스트
  // ==========================================

  // 153-15-5-4-9-5-3단계:
  // 정상 재생 및 재생 실패 테스트 공통 준비
  void prepareRepeatTest(
    FakeAsync clock,
    polling_test.FakeApi api,
    AdminNotificationPollingService polling,
    AdminNotificationController controller, {
    bool expectedUnlockResult = true,
  }) {
    api.pages.add(polling_test.page([polling_test.event(11)], 11));

    polling_test.start(clock, polling);

    bool? unlocked;

    unawaited(
      controller.unlockSound().then((value) {
        unlocked = value;
      }),
    );

    clock.flushMicrotasks();

    expect(unlocked, expectedUnlockResult);
    expect(controller.currentEvent?.id, 11);
  }

  scenario('19. 0초 최초 재생', (clock, api, polling, sound, controller) {
    prepareRepeatTest(clock, api, polling, controller);

    expect(controller.eventElapsedTime, Duration.zero);

    expect(controller.playCount, 1);
    expect(sound.playCalls.length, 1);
    expect(controller.lastProcessedSlot, 0);
    expect(controller.isRepeatTimerActive, isTrue);

    expect(controller.getDelayUntilSlot(1), const Duration(seconds: 30));

    expect(controller.isRepeatScheduleCompleted, isFalse);
  });

  scenario('20. 29.999초 추가 재생 차단', (clock, api, polling, sound, controller) {
    prepareRepeatTest(clock, api, polling, controller);

    clock.elapse(const Duration(milliseconds: 29999));

    expect(controller.playCount, 1);
    expect(sound.playCalls.length, 1);
    expect(controller.lastProcessedSlot, 0);
    expect(controller.isRepeatTimerActive, isTrue);

    expect(controller.getDelayUntilSlot(1), const Duration(milliseconds: 1));
  });

  scenario('21. 30초 첫 번째 추가 재생', (clock, api, polling, sound, controller) {
    prepareRepeatTest(clock, api, polling, controller);

    clock.elapse(const Duration(milliseconds: 29999));

    expect(controller.playCount, 1);

    clock.elapse(const Duration(milliseconds: 1));

    clock.flushMicrotasks();

    expect(controller.playCount, 2);
    expect(sound.playCalls.length, 2);
    expect(controller.lastProcessedSlot, 1);
    expect(controller.isRepeatTimerActive, isTrue);

    expect(controller.getDelayUntilSlot(2), const Duration(seconds: 30));
  });

  scenario('22. 59.999초 추가 재생 차단', (clock, api, polling, sound, controller) {
    prepareRepeatTest(clock, api, polling, controller);

    clock.elapse(const Duration(milliseconds: 59999));

    expect(controller.playCount, 2);
    expect(sound.playCalls.length, 2);
    expect(controller.lastProcessedSlot, 1);
    expect(controller.isRepeatTimerActive, isTrue);

    expect(controller.getDelayUntilSlot(2), const Duration(milliseconds: 1));
  });

  scenario('23. 60초 두 번째 추가 재생', (clock, api, polling, sound, controller) {
    prepareRepeatTest(clock, api, polling, controller);

    clock.elapse(const Duration(milliseconds: 59999));

    expect(controller.playCount, 2);

    clock.elapse(const Duration(milliseconds: 1));

    clock.flushMicrotasks();

    expect(controller.playCount, 3);
    expect(sound.playCalls.length, 3);
    expect(controller.lastProcessedSlot, 2);
    expect(controller.isRepeatTimerActive, isTrue);

    expect(controller.getDelayUntilSlot(3), const Duration(seconds: 30));
  });

  scenario('24. 89.999초 추가 재생 차단', (clock, api, polling, sound, controller) {
    prepareRepeatTest(clock, api, polling, controller);

    clock.elapse(const Duration(milliseconds: 89999));

    expect(controller.playCount, 3);
    expect(sound.playCalls.length, 3);
    expect(controller.lastProcessedSlot, 2);
    expect(controller.isRepeatTimerActive, isTrue);

    expect(controller.getDelayUntilSlot(3), const Duration(milliseconds: 1));
  });

  scenario('25. 90초 마지막 추가 재생', (clock, api, polling, sound, controller) {
    prepareRepeatTest(clock, api, polling, controller);

    clock.elapse(const Duration(milliseconds: 89999));

    expect(controller.playCount, 3);

    final stopCallsBefore = sound.stopCalls;

    clock.elapse(const Duration(milliseconds: 1));

    clock.flushMicrotasks();

    expect(controller.playCount, 4);
    expect(sound.playCalls.length, 4);
    expect(controller.lastProcessedSlot, 3);

    expect(controller.isRepeatScheduleCompleted, isTrue);

    expect(controller.isRepeatTimerActive, isFalse);
    expect(controller.currentEvent?.id, 11);

    // 마지막 음성 재생 직후 강제 중단 금지
    expect(sound.stopCalls, stopCallsBefore);
  });

  scenario('26. 91초 이후 추가 재생 차단', (clock, api, polling, sound, controller) {
    prepareRepeatTest(clock, api, polling, controller);

    clock.elapse(const Duration(seconds: 91));

    expect(controller.playCount, 4);
    expect(sound.playCalls.length, 4);
    expect(controller.lastProcessedSlot, 3);
    expect(controller.isRepeatTimerActive, isFalse);

    expect(controller.isRepeatScheduleCompleted, isTrue);

    expect(controller.canShowNotification, isTrue);
  });

  scenario('27. 120초 이후 최대 4회 유지', (clock, api, polling, sound, controller) {
    prepareRepeatTest(clock, api, polling, controller);

    clock.elapse(const Duration(seconds: 120));

    expect(controller.playCount, 4);
    expect(sound.playCalls.length, 4);
    expect(controller.lastProcessedSlot, 3);
    expect(controller.isRepeatTimerActive, isFalse);

    // 장시간 미확인 상태에서도 추가 재생 금지
    clock.elapse(const Duration(minutes: 5));

    expect(controller.playCount, 4);
    expect(sound.playCalls.length, 4);
    expect(controller.currentEvent?.id, 11);

    expect(controller.isRepeatScheduleCompleted, isTrue);
  });

  scenario('28. 반복 종료 후 현재 알림 유지', (clock, api, polling, sound, controller) {
    prepareRepeatTest(clock, api, polling, controller);

    final firstDisplayedAt = controller.firstDisplayedAt;

    clock.elapse(const Duration(seconds: 120));

    expect(controller.currentEvent?.id, 11);
    expect(controller.trackedEventId, 11);
    expect(controller.hasCurrentEvent, isTrue);
    expect(controller.canShowNotification, isTrue);

    expect(controller.canAcknowledgeCurrentEvent, isTrue);

    expect(controller.pendingEventCount, 1);
    expect(controller.remainingEventCount, 0);

    expect(controller.firstDisplayedAt, firstDisplayedAt);

    expect(controller.isRepeatTimerActive, isFalse);

    expect(controller.isRepeatScheduleCompleted, isTrue);

    expect(polling.pendingEventCount, 1);
  });

  scenario('29. 동일 이벤트 타이머 중복 예약 방지', (clock, api, polling, sound, controller) {
    prepareRepeatTest(clock, api, polling, controller);

    final firstDisplayedAt = controller.firstDisplayedAt;

    // 3초마다 동일 이벤트 조회
    for (int i = 1; i <= 30; i++) {
      clock.elapse(const Duration(seconds: 3));

      clock.flushMicrotasks();

      final elapsedSeconds = i * 3;

      final expectedPlayCount = 1 + elapsedSeconds ~/ 30;

      expect(controller.playCount, expectedPlayCount);

      expect(sound.playCalls.length, expectedPlayCount);

      expect(controller.firstDisplayedAt, firstDisplayedAt);

      expect(controller.currentEvent?.id, 11);

      expect(controller.isRepeatTimerActive, elapsedSeconds < 90);
    }

    expect(api.cursors.length, 31);
    expect(controller.playCount, 4);

    expect(
      sound.playCalls,
      List.filled(4, AdminNotificationEventType.newOrder),
    );
  });

  scenario('30. 소리 미활성화 상태 일정 종료', (clock, api, polling, sound, controller) {
    api.pages.add(polling_test.page([polling_test.event(11)], 11));

    polling_test.start(clock, polling);

    clock.elapse(const Duration(milliseconds: 90999));

    expect(controller.playCount, 0);
    expect(sound.playCalls, isEmpty);

    expect(controller.isRepeatScheduleCompleted, isFalse);

    clock.elapse(const Duration(milliseconds: 1));

    expect(controller.isRepeatScheduleCompleted, isTrue);

    expect(controller.isRepeatTimerActive, isFalse);
    expect(controller.canShowNotification, isTrue);

    // 91초 이후 소리를 활성화해도
    // 이미 종료된 이벤트는 재생하지 않는다.
    unawaited(controller.unlockSound());

    clock.flushMicrotasks();

    expect(controller.isSoundUnlocked, isTrue);
    expect(controller.playCount, 0);
    expect(sound.playCalls, isEmpty);
    expect(controller.lastProcessedSlot, 3);

    clock.elapse(const Duration(seconds: 60));

    expect(sound.playCalls, isEmpty);
    expect(controller.currentEvent?.id, 11);
  });

  scenario('31. 지나간 재생 일정 건너뛰기', (clock, api, polling, sound, controller) {
    api.pages.add(polling_test.page([polling_test.event(11)], 11));

    polling_test.start(clock, polling);

    final firstDisplayedAt = controller.firstDisplayedAt;

    // 0초와 30초 일정이 이미 지난 상태
    clock.elapse(const Duration(seconds: 45));

    unawaited(controller.unlockSound());

    clock.flushMicrotasks();

    expect(controller.isSoundUnlocked, isTrue);
    expect(controller.playCount, 0);
    expect(sound.playCalls, isEmpty);
    expect(controller.lastProcessedSlot, 1);

    expect(controller.getDelayUntilSlot(2), const Duration(seconds: 15));

    expect(controller.isRepeatTimerActive, isTrue);

    clock.elapse(const Duration(seconds: 15));

    expect(controller.playCount, 1);
    expect(sound.playCalls.length, 1);
    expect(controller.lastProcessedSlot, 2);

    clock.elapse(const Duration(seconds: 30));

    expect(controller.playCount, 2);
    expect(sound.playCalls.length, 2);
    expect(controller.lastProcessedSlot, 3);
    expect(controller.isRepeatTimerActive, isFalse);

    expect(controller.isRepeatScheduleCompleted, isTrue);

    expect(controller.firstDisplayedAt, firstDisplayedAt);
  });

  scenario('32. 재생 실패 시 횟수 보호', (clock, api, polling, sound, controller) {
    sound.playResult = false;

    // 153-15-5-4-9-5-3단계:
    // 최초 재생 실패로 소리 활성화 상태 해제 검증
    prepareRepeatTest(
      clock,
      api,
      polling,
      controller,
      expectedUnlockResult: false,
    );

    // 최초 재생 요청은 있었으나 실패
    expect(sound.playCalls.length, 1);
    expect(controller.playCount, 0);
    expect(controller.lastProcessedSlot, 0);
    expect(controller.isSoundUnlocked, isFalse);
    expect(controller.isRepeatTimerActive, isFalse);
    expect(controller.canShowNotification, isTrue);

    clock.elapse(const Duration(seconds: 10));

    // 소리 활성화 복구
    sound.playResult = true;

    unawaited(controller.unlockSound());

    clock.flushMicrotasks();

    expect(controller.isSoundUnlocked, isTrue);

    // 실패했던 최초 재생 슬롯 중복 실행 금지
    expect(sound.playCalls.length, 1);
    expect(controller.playCount, 0);

    expect(controller.isRepeatTimerActive, isTrue);

    clock.elapse(const Duration(seconds: 20));

    expect(controller.playCount, 1);
    expect(sound.playCalls.length, 2);

    clock.elapse(const Duration(seconds: 60));

    expect(controller.playCount, 3);
    expect(sound.playCalls.length, 4);
    expect(controller.lastProcessedSlot, 3);
    expect(controller.isRepeatTimerActive, isFalse);

    expect(controller.isRepeatScheduleCompleted, isTrue);

    clock.elapse(const Duration(seconds: 30));

    expect(controller.playCount, 3);
    expect(sound.playCalls.length, 4);
    expect(controller.currentEvent?.id, 11);
  });

  // ==========================================
  // 153-15-5-4-9-6-1단계:
  // D. 관리자 알림 확인 및 대기열 테스트
  // ==========================================

  // 관리자 알림 확인 공통 함수
  bool acknowledgeForTest(
    FakeAsync clock,
    AdminNotificationController controller,
    int eventId,
  ) {
    bool? result;

    unawaited(
      controller.acknowledgeCurrentEvent(eventId).then((value) {
        result = value;
      }),
    );

    clock.flushMicrotasks();

    expect(result, isNotNull);

    return result!;
  }

  // 여러 대기 이벤트 테스트 공통 준비
  void prepareQueueTest(
    FakeAsync clock,
    polling_test.FakeApi api,
    AdminNotificationPollingService polling,
    AdminNotificationController controller,
  ) {
    api.pages.add(
      polling_test.page([
        polling_test.event(11),
        polling_test.event(12, payment: true),
        polling_test.event(13),
      ], 13),
    );

    polling_test.start(clock, polling);

    unawaited(controller.unlockSound());

    clock.flushMicrotasks();

    expect(controller.isSoundUnlocked, isTrue);
    expect(controller.currentEvent?.id, 11);
    expect(controller.pendingEventCount, 3);
    expect(controller.remainingEventCount, 2);
    expect(controller.playCount, 1);
  }

  scenario('33. 현재 알림 확인 가능 상태', (clock, api, polling, sound, controller) {
    prepareRepeatTest(clock, api, polling, controller);

    expect(controller.currentEvent?.id, 11);
    expect(controller.canShowNotification, isTrue);

    expect(controller.canAcknowledgeCurrentEvent, isTrue);

    expect(controller.isAcknowledging, isFalse);
    expect(controller.lastAcknowledgeError, isNull);
    expect(controller.pendingEventCount, 1);
  });

  scenario('34. 대기 알림 없는 상태 확인 차단', (clock, api, polling, sound, controller) {
    polling_test.start(clock, polling);

    final stopCallsBefore = sound.stopCalls;

    expect(controller.canAcknowledgeCurrentEvent, isFalse);

    final result = acknowledgeForTest(clock, controller, 11);

    expect(result, isFalse);
    expect(controller.currentEvent, isNull);
    expect(controller.pendingEventCount, 0);
    expect(controller.isAcknowledging, isFalse);
    expect(controller.lastAcknowledgeError, isNull);
    expect(sound.stopCalls, stopCallsBefore);
    expect(sound.playCalls, isEmpty);
  });

  scenario('35. 잘못된 이벤트 ID 확인 차단', (clock, api, polling, sound, controller) {
    prepareRepeatTest(clock, api, polling, controller);

    final stopCallsBefore = sound.stopCalls;
    final firstDisplayedAt = controller.firstDisplayedAt;

    final result = acknowledgeForTest(clock, controller, 999);

    expect(result, isFalse);
    expect(controller.currentEvent?.id, 11);
    expect(controller.trackedEventId, 11);
    expect(controller.pendingEventCount, 1);
    expect(controller.playCount, 1);
    expect(controller.isRepeatTimerActive, isTrue);
    expect(sound.stopCalls, stopCallsBefore);

    expect(controller.firstDisplayedAt, firstDisplayedAt);

    expect(controller.canAcknowledgeCurrentEvent, isTrue);
  });

  scenario('36. 현재 알림 확인 성공', (clock, api, polling, sound, controller) {
    prepareRepeatTest(clock, api, polling, controller);

    final result = acknowledgeForTest(clock, controller, 11);

    expect(result, isTrue);
    expect(controller.currentEvent, isNull);
    expect(controller.trackedEventId, isNull);
    expect(controller.firstDisplayedAt, isNull);
    expect(controller.pendingEventCount, 0);
    expect(controller.remainingEventCount, 0);
    expect(controller.hasCurrentEvent, isFalse);
    expect(controller.canShowNotification, isFalse);

    expect(controller.canAcknowledgeCurrentEvent, isFalse);

    expect(controller.isAcknowledging, isFalse);
    expect(controller.lastAcknowledgeError, isNull);
    expect(controller.playCount, 0);
    expect(controller.lastProcessedSlot, -1);
    expect(controller.isRepeatTimerActive, isFalse);

    expect(polling.pendingEventCount, 0);

    // 관리자 세션의 소리 활성화는 유지
    expect(controller.isSoundUnlocked, isTrue);
  });

  scenario('37. 확인 즉시 음성 중단', (clock, api, polling, sound, controller) {
    prepareRepeatTest(clock, api, polling, controller);

    clock.elapse(const Duration(seconds: 5));

    final stopCallsBefore = sound.stopCalls;

    bool? result;

    unawaited(
      controller.acknowledgeCurrentEvent(11).then((value) {
        result = value;
      }),
    );

    // 비동기 확인 완료를 기다리기 전에
    // 음성 중단 요청이 먼저 실행되어야 한다.
    expect(sound.stopCalls, greaterThan(stopCallsBefore));

    expect(controller.isAcknowledging, isTrue);
    expect(controller.isRepeatTimerActive, isFalse);

    expect(controller.canAcknowledgeCurrentEvent, isFalse);

    clock.flushMicrotasks();

    expect(result, isTrue);
    expect(controller.currentEvent, isNull);
    expect(controller.isAcknowledging, isFalse);
    expect(sound.playCalls.length, 1);
  });

  scenario('38. 확인 후 반복 타이머 중단', (clock, api, polling, sound, controller) {
    prepareRepeatTest(clock, api, polling, controller);

    clock.elapse(const Duration(seconds: 29));

    expect(sound.playCalls.length, 1);
    expect(controller.isRepeatTimerActive, isTrue);

    expect(acknowledgeForTest(clock, controller, 11), isTrue);

    expect(controller.isRepeatTimerActive, isFalse);

    clock.elapse(const Duration(seconds: 120));

    expect(sound.playCalls.length, 1);
    expect(controller.currentEvent, isNull);
    expect(controller.pendingEventCount, 0);
    expect(controller.isRepeatTimerActive, isFalse);
    expect(controller.isSoundUnlocked, isTrue);
  });

  scenario('39. 동일 알림 중복 확인 차단', (clock, api, polling, sound, controller) {
    prepareRepeatTest(clock, api, polling, controller);

    bool? firstResult;
    bool? secondResult;

    unawaited(
      controller.acknowledgeCurrentEvent(11).then((value) {
        firstResult = value;
      }),
    );

    expect(controller.isAcknowledging, isTrue);

    unawaited(
      controller.acknowledgeCurrentEvent(11).then((value) {
        secondResult = value;
      }),
    );

    clock.flushMicrotasks();

    expect(firstResult, isTrue);
    expect(secondResult, isFalse);
    expect(controller.currentEvent, isNull);
    expect(controller.pendingEventCount, 0);
    expect(controller.isAcknowledging, isFalse);

    // 이미 확인된 이벤트의 재확인도 차단
    expect(acknowledgeForTest(clock, controller, 11), isFalse);

    expect(sound.playCalls.length, 1);
  });

  scenario('40. 확인 후 다음 이벤트 전환', (clock, api, polling, sound, controller) {
    prepareQueueTest(clock, api, polling, controller);

    expect(acknowledgeForTest(clock, controller, 11), isTrue);

    expect(controller.currentEvent?.id, 12);
    expect(controller.trackedEventId, 12);
    expect(controller.pendingEventCount, 2);
    expect(controller.remainingEventCount, 1);
    expect(controller.canShowNotification, isTrue);
    expect(controller.isAcknowledging, isFalse);
    expect(controller.playCount, 1);
    expect(controller.lastProcessedSlot, 0);
    expect(controller.isRepeatTimerActive, isTrue);

    expect(polling.pendingEvents.map((event) => event.id), [12, 13]);
  });

  scenario('41. 다음 이벤트 음성 종류 구분', (clock, api, polling, sound, controller) {
    prepareQueueTest(clock, api, polling, controller);

    expect(sound.playCalls, [AdminNotificationEventType.newOrder]);

    expect(acknowledgeForTest(clock, controller, 11), isTrue);

    expect(controller.currentEvent?.id, 12);

    expect(sound.playCalls, [
      AdminNotificationEventType.newOrder,
      AdminNotificationEventType.paymentRequest,
    ]);

    expect(acknowledgeForTest(clock, controller, 12), isTrue);

    expect(controller.currentEvent?.id, 13);

    expect(sound.playCalls, [
      AdminNotificationEventType.newOrder,
      AdminNotificationEventType.paymentRequest,
      AdminNotificationEventType.newOrder,
    ]);

    expect(controller.playCount, 1);
  });

  scenario('42. 다음 이벤트 반복 일정 초기화', (clock, api, polling, sound, controller) {
    prepareQueueTest(clock, api, polling, controller);

    final firstDisplayedAt = controller.firstDisplayedAt!;

    clock.elapse(const Duration(seconds: 40));

    expect(controller.currentEvent?.id, 11);
    expect(controller.playCount, 2);
    expect(sound.playCalls.length, 2);

    expect(acknowledgeForTest(clock, controller, 11), isTrue);

    expect(controller.currentEvent?.id, 12);
    expect(controller.playCount, 1);
    expect(controller.lastProcessedSlot, 0);

    expect(
      controller.firstDisplayedAt,
      firstDisplayedAt.add(const Duration(seconds: 40)),
    );

    expect(controller.eventElapsedTime, Duration.zero);

    expect(controller.getDelayUntilSlot(1), const Duration(seconds: 30));

    // 기존 이벤트의 60초 슬롯에서는
    // 다음 이벤트가 재생되면 안 된다.
    clock.elapse(const Duration(seconds: 20));

    expect(controller.playCount, 1);
    expect(sound.playCalls.length, 3);

    // 새 이벤트 기준 30초 도달
    clock.elapse(const Duration(seconds: 10));

    expect(controller.playCount, 2);
    expect(sound.playCalls.length, 4);

    expect(sound.playCalls.last, AdminNotificationEventType.paymentRequest);

    expect(controller.lastProcessedSlot, 1);
  });

  scenario('43. 여러 이벤트 순차 확인', (clock, api, polling, sound, controller) {
    prepareQueueTest(clock, api, polling, controller);

    for (final eventId in [11, 12, 13]) {
      expect(controller.currentEvent?.id, eventId);

      expect(controller.canAcknowledgeCurrentEvent, isTrue);

      expect(acknowledgeForTest(clock, controller, eventId), isTrue);

      expect(controller.pendingEventCount, 13 - eventId);
    }

    expect(controller.currentEvent, isNull);
    expect(controller.trackedEventId, isNull);
    expect(controller.pendingEventCount, 0);
    expect(controller.remainingEventCount, 0);
    expect(polling.pendingEvents, isEmpty);
    expect(controller.isRepeatTimerActive, isFalse);
    expect(controller.isAcknowledging, isFalse);
    expect(controller.isSoundUnlocked, isTrue);

    expect(sound.playCalls, [
      AdminNotificationEventType.newOrder,
      AdminNotificationEventType.paymentRequest,
      AdminNotificationEventType.newOrder,
    ]);

    clock.elapse(const Duration(seconds: 120));

    expect(sound.playCalls.length, 3);
  });

  scenario('44. 대기 중인 후순위 이벤트 확인 차단', (clock, api, polling, sound, controller) {
    prepareQueueTest(clock, api, polling, controller);

    final stopCallsBefore = sound.stopCalls;

    expect(acknowledgeForTest(clock, controller, 12), isFalse);

    expect(acknowledgeForTest(clock, controller, 13), isFalse);

    expect(controller.currentEvent?.id, 11);
    expect(controller.pendingEventCount, 3);
    expect(controller.remainingEventCount, 2);
    expect(controller.playCount, 1);
    expect(sound.playCalls.length, 1);
    expect(sound.stopCalls, stopCallsBefore);
    expect(controller.isRepeatTimerActive, isTrue);

    expect(polling.pendingEvents.map((event) => event.id), [11, 12, 13]);

    expect(acknowledgeForTest(clock, controller, 11), isTrue);

    expect(controller.currentEvent?.id, 12);

    // 11번의 오래된 확인 요청으로
    // 12번 알림이 제거되지 않아야 한다.
    expect(acknowledgeForTest(clock, controller, 11), isFalse);

    expect(controller.currentEvent?.id, 12);
    expect(controller.pendingEventCount, 2);
  });

  scenario('45. 반복 종료 후 알림 확인', (clock, api, polling, sound, controller) {
    prepareRepeatTest(clock, api, polling, controller);

    clock.elapse(const Duration(seconds: 120));

    expect(controller.playCount, 4);
    expect(sound.playCalls.length, 4);
    expect(controller.isRepeatTimerActive, isFalse);

    expect(controller.isRepeatScheduleCompleted, isTrue);

    expect(controller.canAcknowledgeCurrentEvent, isTrue);

    expect(acknowledgeForTest(clock, controller, 11), isTrue);

    expect(controller.currentEvent, isNull);
    expect(controller.trackedEventId, isNull);
    expect(controller.pendingEventCount, 0);
    expect(controller.playCount, 0);
    expect(controller.isRepeatTimerActive, isFalse);

    clock.elapse(const Duration(seconds: 120));

    expect(sound.playCalls.length, 4);
  });

  scenario('46. 소리 미활성화 상태 알림 확인', (clock, api, polling, sound, controller) {
    api.pages.add(
      polling_test.page([
        polling_test.event(11),
        polling_test.event(12, payment: true),
      ], 12),
    );

    polling_test.start(clock, polling);

    expect(controller.isSoundUnlocked, isFalse);
    expect(controller.currentEvent?.id, 11);

    expect(controller.canAcknowledgeCurrentEvent, isTrue);

    expect(acknowledgeForTest(clock, controller, 11), isTrue);

    expect(controller.currentEvent?.id, 12);
    expect(controller.pendingEventCount, 1);
    expect(controller.isSoundUnlocked, isFalse);
    expect(controller.playCount, 0);
    expect(controller.isRepeatTimerActive, isFalse);
    expect(sound.playCalls, isEmpty);

    expect(acknowledgeForTest(clock, controller, 12), isTrue);

    expect(controller.currentEvent, isNull);
    expect(controller.pendingEventCount, 0);
    expect(controller.canUnlockSound, isTrue);
    expect(controller.isSoundUnlocked, isFalse);
    expect(sound.unlockCalls, 0);
    expect(sound.playCalls, isEmpty);
  });

  // ==========================================
  // 153-15-5-4-9-7-1단계:
  // E. 통신 장애 및 세션 보호 테스트
  // ==========================================

  // 네트워크 장애 발생 공통 함수
  void failNetworkForTest(polling_test.FakeApi api) {
    api.eventsError = const AdminNotificationException(
      type: AdminNotificationErrorType.network,
      message: '테스트 네트워크 연결 실패',
    );
  }

  // 세션 종료 후 초기화 상태 공통 검증
  void expectSessionCleared(
    AdminNotificationController controller,
    AdminNotificationPollingService polling,
  ) {
    expect(controller.currentEvent, isNull);
    expect(controller.trackedEventId, isNull);
    expect(controller.firstDisplayedAt, isNull);
    expect(controller.pendingEventCount, 0);
    expect(controller.remainingEventCount, 0);
    expect(controller.playCount, 0);
    expect(controller.lastProcessedSlot, -1);
    expect(controller.isSoundUnlocked, isFalse);
    expect(controller.isSoundUnlocking, isFalse);
    expect(controller.isPlayingRequest, isFalse);
    expect(controller.isAcknowledging, isFalse);
    expect(controller.isRepeatTimerActive, isFalse);
    expect(controller.canShowNotification, isFalse);
    expect(controller.canUnlockSound, isFalse);

    expect(controller.canAcknowledgeCurrentEvent, isFalse);

    expect(polling.pendingEventCount, 0);
    expect(polling.lastEventId, 0);
    expect(polling.hasBaseline, isFalse);
  }

  scenario('47. 네트워크 장애 시 알림 숨김', (clock, api, polling, sound, controller) {
    prepareRepeatTest(clock, api, polling, controller);

    final firstDisplayedAt = controller.firstDisplayedAt;

    failNetworkForTest(api);

    clock.elapse(const Duration(seconds: 3));

    expect(controller.pollingStatus, AdminNotificationPollingStatus.retrying);

    expect(controller.currentEvent, isNull);
    expect(controller.hasCurrentEvent, isFalse);
    expect(controller.canShowNotification, isFalse);
    expect(controller.pendingEventCount, 0);

    // 장애 중 기존 이벤트 추적 정보 보존
    expect(controller.trackedEventId, 11);

    expect(controller.firstDisplayedAt, firstDisplayedAt);

    expect(controller.playCount, 1);
    expect(controller.lastProcessedSlot, 0);
    expect(polling.lastEventId, 11);
    expect(polling.hasBaseline, isTrue);
  });

  scenario('48. 네트워크 장애 시 음성 및 타이머 중단', (
    clock,
    api,
    polling,
    sound,
    controller,
  ) {
    prepareRepeatTest(clock, api, polling, controller);

    final stopCallsBefore = sound.stopCalls;

    failNetworkForTest(api);

    clock.elapse(const Duration(seconds: 3));

    expect(sound.stopCalls, greaterThan(stopCallsBefore));

    expect(controller.isRepeatTimerActive, isFalse);
    expect(controller.isPlayingRequest, isFalse);
    expect(controller.canShowNotification, isFalse);

    clock.elapse(const Duration(seconds: 120));

    expect(sound.playCalls.length, 1);
    expect(controller.playCount, 1);
    expect(controller.isRepeatTimerActive, isFalse);
    expect(controller.currentEvent, isNull);
    expect(controller.trackedEventId, 11);
  });

  scenario('49. 네트워크 장애 중 알림 확인 차단', (clock, api, polling, sound, controller) {
    prepareQueueTest(clock, api, polling, controller);

    failNetworkForTest(api);

    clock.elapse(const Duration(seconds: 3));

    expect(controller.canAcknowledgeCurrentEvent, isFalse);

    expect(controller.canUnlockSound, isFalse);

    expect(acknowledgeForTest(clock, controller, 11), isFalse);

    expect(acknowledgeForTest(clock, controller, 12), isFalse);

    expect(controller.trackedEventId, 11);
    expect(controller.isAcknowledging, isFalse);

    // 연결 복구 후 기존 대기열 확인
    api.eventsError = null;

    clock.elapse(const Duration(seconds: 3));

    expect(controller.currentEvent?.id, 11);
    expect(controller.pendingEventCount, 3);

    expect(polling.pendingEvents.map((event) => event.id), [11, 12, 13]);
  });

  scenario('50. 네트워크 복구 후 기존 이벤트 복원', (clock, api, polling, sound, controller) {
    prepareQueueTest(clock, api, polling, controller);

    failNetworkForTest(api);

    clock.elapse(const Duration(seconds: 3));

    expect(controller.currentEvent, isNull);
    expect(controller.pendingEventCount, 0);

    api.eventsError = null;

    clock.elapse(const Duration(seconds: 3));

    expect(controller.pollingStatus, AdminNotificationPollingStatus.polling);

    expect(controller.currentEvent?.id, 11);
    expect(controller.trackedEventId, 11);
    expect(controller.pendingEventCount, 3);
    expect(controller.remainingEventCount, 2);
    expect(controller.canShowNotification, isTrue);
    expect(controller.isSoundUnlocked, isTrue);

    expect(controller.canAcknowledgeCurrentEvent, isTrue);

    // 복구 시 최초 음성 중복 재생 금지
    expect(controller.playCount, 1);
    expect(sound.playCalls.length, 1);
    expect(controller.isRepeatTimerActive, isTrue);
  });

  scenario('51. 복구 후 최초 표시 시간 유지', (clock, api, polling, sound, controller) {
    prepareRepeatTest(clock, api, polling, controller);

    final firstDisplayedAt = controller.firstDisplayedAt;

    failNetworkForTest(api);

    clock.elapse(const Duration(seconds: 3));

    api.eventsError = null;

    clock.elapse(const Duration(seconds: 3));

    expect(controller.firstDisplayedAt, firstDisplayedAt);

    expect(controller.eventElapsedTime, const Duration(seconds: 6));

    expect(controller.getDelayUntilSlot(1), const Duration(seconds: 24));

    clock.elapse(const Duration(seconds: 23));

    expect(controller.playCount, 1);

    clock.elapse(const Duration(seconds: 1));

    expect(controller.playCount, 2);
    expect(sound.playCalls.length, 2);
    expect(controller.lastProcessedSlot, 1);
  });

  scenario('52. 장애 중 지나간 재생 일정 건너뛰기', (clock, api, polling, sound, controller) {
    prepareRepeatTest(clock, api, polling, controller);

    final firstDisplayedAt = controller.firstDisplayedAt;

    failNetworkForTest(api);

    // 재시도 시점: 3, 6, 12, 24, 48초
    clock.elapse(const Duration(seconds: 45));

    expect(controller.pollingStatus, AdminNotificationPollingStatus.retrying);

    expect(sound.playCalls.length, 1);
    expect(controller.isRepeatTimerActive, isFalse);

    api.eventsError = null;

    clock.elapse(const Duration(seconds: 3));

    // 48초 시점 복구
    expect(controller.pollingStatus, AdminNotificationPollingStatus.polling);

    expect(controller.currentEvent?.id, 11);
    expect(controller.playCount, 1);
    expect(controller.lastProcessedSlot, 1);
    expect(sound.playCalls.length, 1);

    expect(controller.firstDisplayedAt, firstDisplayedAt);

    expect(controller.getDelayUntilSlot(2), const Duration(seconds: 12));

    // 60초 재생
    clock.elapse(const Duration(seconds: 12));

    expect(controller.playCount, 2);
    expect(sound.playCalls.length, 2);
    expect(controller.lastProcessedSlot, 2);

    // 90초 마지막 재생
    clock.elapse(const Duration(seconds: 30));

    expect(controller.playCount, 3);
    expect(sound.playCalls.length, 3);
    expect(controller.lastProcessedSlot, 3);
    expect(controller.isRepeatTimerActive, isFalse);

    expect(controller.isRepeatScheduleCompleted, isTrue);
  });

  scenario('53. 반복 일정 종료 후 연결 복구', (clock, api, polling, sound, controller) {
    prepareRepeatTest(clock, api, polling, controller);

    failNetworkForTest(api);

    clock.elapse(const Duration(seconds: 120));

    expect(sound.playCalls.length, 1);
    expect(controller.currentEvent, isNull);
    expect(controller.trackedEventId, 11);

    api.eventsError = null;

    // 다음 재시도까지 충분한 시간 확보
    clock.elapse(const Duration(seconds: 30));

    expect(controller.pollingStatus, AdminNotificationPollingStatus.polling);

    expect(controller.currentEvent?.id, 11);
    expect(controller.canShowNotification, isTrue);
    expect(controller.playCount, 1);
    expect(controller.lastProcessedSlot, 3);
    expect(controller.isRepeatTimerActive, isFalse);

    expect(controller.isRepeatScheduleCompleted, isTrue);

    clock.elapse(const Duration(seconds: 120));

    expect(sound.playCalls.length, 1);
    expect(controller.currentEvent?.id, 11);
  });

  scenario('54. 로그아웃 일시 중단 보호', (clock, api, polling, sound, controller) {
    prepareQueueTest(clock, api, polling, controller);

    final firstDisplayedAt = controller.firstDisplayedAt;

    final stopCallsBefore = sound.stopCalls;

    polling.pause();

    expect(controller.pollingStatus, AdminNotificationPollingStatus.paused);

    expect(controller.currentEvent, isNull);
    expect(controller.canShowNotification, isFalse);
    expect(controller.pendingEventCount, 0);
    expect(controller.isRepeatTimerActive, isFalse);
    expect(controller.canUnlockSound, isFalse);

    expect(controller.canAcknowledgeCurrentEvent, isFalse);

    expect(sound.stopCalls, greaterThan(stopCallsBefore));

    expect(controller.trackedEventId, 11);
    expect(controller.playCount, 1);

    expect(controller.firstDisplayedAt, firstDisplayedAt);

    expect(polling.lastEventId, 13);

    final callsBefore = api.cursors.length;

    clock.elapse(const Duration(seconds: 60));

    expect(api.cursors.length, callsBefore);
    expect(sound.playCalls.length, 1);
    expect(controller.currentEvent, isNull);
  });

  scenario('55. 로그아웃 실패 후 동일 세션 복구', (clock, api, polling, sound, controller) {
    prepareQueueTest(clock, api, polling, controller);

    final firstDisplayedAt = controller.firstDisplayedAt;

    clock.elapse(const Duration(seconds: 10));

    polling.pause();

    clock.elapse(const Duration(seconds: 10));

    bool? resumed;

    unawaited(
      polling
          .resume(memberId: polling_test.memberId, token: polling_test.token)
          .then((value) {
            resumed = value;
          }),
    );

    clock.flushMicrotasks();

    clock.elapse(Duration.zero);

    clock.flushMicrotasks();

    expect(resumed, isTrue);

    expect(controller.pollingStatus, AdminNotificationPollingStatus.polling);

    expect(controller.currentEvent?.id, 11);
    expect(controller.pendingEventCount, 3);
    expect(controller.isSoundUnlocked, isTrue);
    expect(controller.playCount, 1);
    expect(sound.playCalls.length, 1);

    expect(controller.firstDisplayedAt, firstDisplayedAt);

    expect(controller.getDelayUntilSlot(1), const Duration(seconds: 10));

    clock.elapse(const Duration(seconds: 10));

    expect(controller.playCount, 2);
    expect(sound.playCalls.length, 2);
    expect(controller.lastProcessedSlot, 1);
  });

  scenario('56. 로그아웃 완료 후 전체 초기화', (clock, api, polling, sound, controller) {
    prepareQueueTest(clock, api, polling, controller);

    polling.pause();
    polling.stop();

    expect(controller.pollingStatus, AdminNotificationPollingStatus.stopped);

    expectSessionCleared(controller, polling);

    final callsBefore = api.cursors.length;

    clock.elapse(const Duration(seconds: 120));

    expect(api.cursors.length, callsBefore);
    expect(sound.playCalls.length, 1);

    expect(acknowledgeForTest(clock, controller, 11), isFalse);

    bool? unlocked;

    unawaited(
      controller.unlockSound().then((value) {
        unlocked = value;
      }),
    );

    clock.flushMicrotasks();

    expect(unlocked, isFalse);
  });

  scenario('57. 서버 401 인증 오류 보호', (clock, api, polling, sound, controller) {
    prepareQueueTest(clock, api, polling, controller);

    api.eventsError = const AdminNotificationException(
      type: AdminNotificationErrorType.unauthorized,
      message: '테스트 인증 만료',
    );

    clock.elapse(const Duration(seconds: 3));

    expect(
      controller.pollingStatus,
      AdminNotificationPollingStatus.unauthorized,
    );

    expectSessionCleared(controller, polling);

    final callsBefore = api.cursors.length;

    clock.elapse(const Duration(seconds: 120));

    expect(api.cursors.length, callsBefore);
    expect(sound.playCalls.length, 1);
  });

  scenario('58. 서버 403 권한 오류 보호', (clock, api, polling, sound, controller) {
    prepareQueueTest(clock, api, polling, controller);

    api.eventsError = const AdminNotificationException(
      type: AdminNotificationErrorType.forbidden,
      message: '테스트 관리자 권한 없음',
    );

    clock.elapse(const Duration(seconds: 3));

    expect(controller.pollingStatus, AdminNotificationPollingStatus.forbidden);

    expectSessionCleared(controller, polling);

    final callsBefore = api.cursors.length;

    clock.elapse(const Duration(seconds: 120));

    expect(api.cursors.length, callsBefore);
    expect(sound.playCalls.length, 1);
  });

  scenario('59. 관리자에서 일반 고객으로 권한 변경', (clock, api, polling, sound, controller) {
    prepareQueueTest(clock, api, polling, controller);

    final callsBefore = api.cursors.length;

    SharedPreferences.setMockInitialValues({
      'member_id': polling_test.memberId,
      'jwt_token': polling_test.token,
      'member_role': 'CUSTOMER',
    });

    clock.elapse(const Duration(seconds: 3));

    expect(controller.pollingStatus, AdminNotificationPollingStatus.forbidden);

    expectSessionCleared(controller, polling);

    // 권한 검증 실패 시 추가 API 호출 차단
    expect(api.cursors.length, callsBefore);

    clock.elapse(const Duration(seconds: 120));

    expect(api.cursors.length, callsBefore);
    expect(sound.playCalls.length, 1);
  });

  scenario('60. 다른 회원 및 JWT 변경 감지', (clock, api, polling, sound, controller) {
    prepareQueueTest(clock, api, polling, controller);

    final callsBefore = api.cursors.length;

    SharedPreferences.setMockInitialValues({
      'member_id': '2',
      'jwt_token': '${polling_test.token}-changed',
      'member_role': 'ADMIN',
    });

    clock.elapse(const Duration(seconds: 3));

    expect(controller.pollingStatus, AdminNotificationPollingStatus.stopped);

    expectSessionCleared(controller, polling);

    expect(api.cursors.length, callsBefore);

    clock.elapse(const Duration(seconds: 120));

    expect(api.cursors.length, callsBefore);
    expect(sound.playCalls.length, 1);

    expect(acknowledgeForTest(clock, controller, 11), isFalse);
  });

  // ==========================================
  // 153-15-5-4-9-8-1단계:
  // F. 비동기 충돌 보호 테스트
  // ==========================================

  scenario('61. 음성 재생 응답 대기 중 중복 재생 차단', (
    clock,
    api,
    polling,
    sound,
    controller,
  ) {
    final pending = Completer<bool>();

    sound.pendingPlay = pending;

    prepareRepeatTest(clock, api, polling, controller);

    expect(controller.isPlayingRequest, isTrue);
    expect(controller.playCount, 0);
    expect(controller.lastProcessedSlot, 0);
    expect(sound.playCalls.length, 1);
    expect(controller.isRepeatTimerActive, isFalse);

    // 비동기 재생 응답 대기 중 Polling 반복
    clock.elapse(const Duration(seconds: 12));

    expect(controller.isPlayingRequest, isTrue);
    expect(sound.playCalls.length, 1);
    expect(controller.playCount, 0);

    sound.pendingPlay = null;
    pending.complete(true);

    clock.flushMicrotasks();

    expect(controller.isPlayingRequest, isFalse);
    expect(controller.playCount, 1);
    expect(sound.playCalls.length, 1);
    expect(controller.isRepeatTimerActive, isTrue);

    expect(controller.getDelayUntilSlot(1), const Duration(seconds: 18));

    clock.elapse(const Duration(seconds: 18));

    expect(controller.playCount, 2);
    expect(sound.playCalls.length, 2);
    expect(controller.lastProcessedSlot, 1);
  });

  scenario('62. 음성 재생 대기 중 알림 확인', (clock, api, polling, sound, controller) {
    final pending = Completer<bool>();

    sound.pendingPlay = pending;

    prepareRepeatTest(clock, api, polling, controller);

    expect(controller.isPlayingRequest, isTrue);
    expect(controller.playCount, 0);

    final stopCallsBefore = sound.stopCalls;

    expect(acknowledgeForTest(clock, controller, 11), isTrue);

    expect(sound.stopCalls, greaterThan(stopCallsBefore));

    expect(controller.currentEvent, isNull);
    expect(controller.isPlayingRequest, isFalse);
    expect(controller.isRepeatTimerActive, isFalse);
    expect(controller.pendingEventCount, 0);

    // 이전 재생 응답이 뒤늦게 도착
    sound.pendingPlay = null;
    pending.complete(true);

    clock.flushMicrotasks();

    expect(controller.currentEvent, isNull);
    expect(controller.trackedEventId, isNull);
    expect(controller.playCount, 0);
    expect(controller.lastProcessedSlot, -1);
    expect(controller.isPlayingRequest, isFalse);
    expect(controller.isRepeatTimerActive, isFalse);

    clock.elapse(const Duration(seconds: 120));

    expect(sound.playCalls.length, 1);
  });

  scenario('63. 이전 음성 응답으로부터 다음 이벤트 보호', (
    clock,
    api,
    polling,
    sound,
    controller,
  ) {
    final pending = Completer<bool>();

    sound.pendingPlay = pending;

    api.pages.add(
      polling_test.page([
        polling_test.event(11),
        polling_test.event(12, payment: true),
      ], 12),
    );

    polling_test.start(clock, polling);

    unawaited(controller.unlockSound());

    clock.flushMicrotasks();

    expect(controller.currentEvent?.id, 11);
    expect(controller.isPlayingRequest, isTrue);
    expect(controller.playCount, 0);
    expect(sound.playCalls.length, 1);

    // 다음 이벤트의 재생 요청은 정상 응답
    sound.pendingPlay = null;

    expect(acknowledgeForTest(clock, controller, 11), isTrue);

    expect(controller.currentEvent?.id, 12);
    expect(controller.trackedEventId, 12);
    expect(controller.playCount, 1);
    expect(controller.lastProcessedSlot, 0);
    expect(controller.isRepeatTimerActive, isTrue);

    final firstDisplayedAt = controller.firstDisplayedAt;

    // 이전 이벤트의 재생 응답 도착
    pending.complete(true);

    clock.flushMicrotasks();

    expect(controller.currentEvent?.id, 12);
    expect(controller.playCount, 1);
    expect(controller.lastProcessedSlot, 0);
    expect(controller.isPlayingRequest, isFalse);
    expect(controller.isRepeatTimerActive, isTrue);

    expect(controller.firstDisplayedAt, firstDisplayedAt);

    expect(sound.playCalls, [
      AdminNotificationEventType.newOrder,
      AdminNotificationEventType.paymentRequest,
    ]);

    clock.elapse(const Duration(seconds: 30));

    expect(controller.playCount, 2);

    expect(sound.playCalls.last, AdminNotificationEventType.paymentRequest);
  });

  scenario('64. 음성 재생 대기 중 네트워크 장애', (clock, api, polling, sound, controller) {
    final pending = Completer<bool>();

    sound.pendingPlay = pending;

    prepareRepeatTest(clock, api, polling, controller);

    expect(controller.isPlayingRequest, isTrue);
    expect(controller.playCount, 0);

    failNetworkForTest(api);

    clock.elapse(const Duration(seconds: 3));

    expect(controller.pollingStatus, AdminNotificationPollingStatus.retrying);

    expect(controller.currentEvent, isNull);
    expect(controller.trackedEventId, 11);
    expect(controller.isPlayingRequest, isFalse);
    expect(controller.isRepeatTimerActive, isFalse);

    sound.pendingPlay = null;
    pending.complete(true);

    clock.flushMicrotasks();

    // 중단된 재생의 성공 응답 무시
    expect(controller.playCount, 0);
    expect(controller.isPlayingRequest, isFalse);
    expect(controller.isRepeatTimerActive, isFalse);

    api.eventsError = null;

    clock.elapse(const Duration(seconds: 3));

    expect(controller.currentEvent?.id, 11);
    expect(controller.playCount, 0);
    expect(controller.lastProcessedSlot, 0);
    expect(sound.playCalls.length, 1);
    expect(controller.isRepeatTimerActive, isTrue);

    // 기존 30초 일정부터 재개
    clock.elapse(const Duration(seconds: 24));

    expect(controller.playCount, 1);
    expect(sound.playCalls.length, 2);
    expect(controller.lastProcessedSlot, 1);
  });

  scenario('65. 음성 재생 대기 중 로그아웃', (clock, api, polling, sound, controller) {
    final pending = Completer<bool>();

    sound.pendingPlay = pending;

    prepareRepeatTest(clock, api, polling, controller);

    expect(controller.isPlayingRequest, isTrue);

    polling.pause();
    polling.stop();

    expectSessionCleared(controller, polling);

    sound.pendingPlay = null;
    pending.complete(true);

    clock.flushMicrotasks();

    // 이전 재생 응답이 로그아웃 상태를
    // 변경하지 않아야 한다.
    expectSessionCleared(controller, polling);

    clock.elapse(const Duration(seconds: 120));

    expect(sound.playCalls.length, 1);
  });

  scenario('66. 소리 활성화 대기 중 로그아웃', (clock, api, polling, sound, controller) {
    api.pages.add(polling_test.page([polling_test.event(11)], 11));

    polling_test.start(clock, polling);

    final pending = Completer<bool>();

    sound.pendingUnlock = pending;

    bool? result;

    unawaited(
      controller.unlockSound().then((value) {
        result = value;
      }),
    );

    expect(controller.isSoundUnlocking, isTrue);
    expect(controller.isSoundUnlocked, isFalse);
    expect(sound.unlockCalls, 1);

    polling.pause();
    polling.stop();

    expectSessionCleared(controller, polling);

    sound.pendingUnlock = null;
    pending.complete(true);

    clock.flushMicrotasks();

    expect(result, isFalse);
    expect(sound.playCalls, isEmpty);

    expectSessionCleared(controller, polling);
  });

  scenario('67. 소리 활성화 대기 중 알림 확인', (clock, api, polling, sound, controller) {
    api.pages.add(
      polling_test.page([
        polling_test.event(11),
        polling_test.event(12, payment: true),
      ], 12),
    );

    polling_test.start(clock, polling);

    final pending = Completer<bool>();

    sound.pendingUnlock = pending;

    bool? result;

    unawaited(
      controller.unlockSound().then((value) {
        result = value;
      }),
    );

    expect(controller.isSoundUnlocking, isTrue);
    expect(controller.currentEvent?.id, 11);

    expect(acknowledgeForTest(clock, controller, 11), isTrue);

    expect(controller.currentEvent?.id, 12);
    expect(controller.isSoundUnlocking, isFalse);
    expect(controller.isSoundUnlocked, isFalse);
    expect(controller.playCount, 0);

    sound.pendingUnlock = null;
    pending.complete(true);

    clock.flushMicrotasks();

    expect(result, isFalse);
    expect(controller.currentEvent?.id, 12);
    expect(controller.isSoundUnlocked, isFalse);
    expect(sound.playCalls, isEmpty);

    // 새로운 활성화 요청만 허용
    unawaited(controller.unlockSound());

    clock.flushMicrotasks();

    expect(controller.isSoundUnlocked, isTrue);
    expect(sound.unlockCalls, 2);
    expect(controller.playCount, 1);

    expect(sound.playCalls, [AdminNotificationEventType.paymentRequest]);
  });

  scenario('68. 소리 활성화 예외 발생 및 복구', (clock, api, polling, sound, controller) {
    api.pages.add(polling_test.page([polling_test.event(11)], 11));

    polling_test.start(clock, polling);

    sound.unlockError = StateError('테스트 소리 활성화 예외');

    bool? result;

    unawaited(
      controller.unlockSound().then((value) {
        result = value;
      }),
    );

    clock.flushMicrotasks();

    expect(result, isFalse);
    expect(controller.isSoundUnlocked, isFalse);
    expect(controller.isSoundUnlocking, isFalse);
    expect(controller.canUnlockSound, isTrue);
    expect(controller.currentEvent?.id, 11);
    expect(controller.canShowNotification, isTrue);
    expect(sound.playCalls, isEmpty);

    sound.unlockError = null;

    unawaited(controller.unlockSound());

    clock.flushMicrotasks();

    expect(controller.isSoundUnlocked, isTrue);
    expect(sound.unlockCalls, 2);
    expect(controller.playCount, 1);
    expect(sound.playCalls.length, 1);
    expect(controller.isRepeatTimerActive, isTrue);
  });

  scenario('69. 음성 재생 예외 발생 및 반복 일정 보호', (
    clock,
    api,
    polling,
    sound,
    controller,
  ) {
    sound.playError = StateError('테스트 음성 재생 예외');

    prepareRepeatTest(clock, api, polling, controller);

    expect(controller.currentEvent?.id, 11);
    expect(controller.canShowNotification, isTrue);
    expect(controller.playCount, 0);
    expect(controller.lastProcessedSlot, 0);
    expect(controller.isPlayingRequest, isFalse);
    expect(sound.playCalls.length, 1);
    expect(controller.isRepeatTimerActive, isTrue);

    // 다음 반복 재생부터 정상 복구
    sound.playError = null;

    clock.elapse(const Duration(seconds: 30));

    expect(controller.playCount, 1);
    expect(sound.playCalls.length, 2);
    expect(controller.lastProcessedSlot, 1);

    clock.elapse(const Duration(seconds: 60));

    expect(controller.playCount, 3);
    expect(sound.playCalls.length, 4);
    expect(controller.lastProcessedSlot, 3);
    expect(controller.isRepeatTimerActive, isFalse);

    expect(controller.isRepeatScheduleCompleted, isTrue);

    clock.elapse(const Duration(seconds: 120));

    expect(sound.playCalls.length, 4);
    expect(controller.currentEvent?.id, 11);
  });

  scenario('70. 알림 확인 요청 중 로그아웃', (clock, api, polling, sound, controller) {
    prepareQueueTest(clock, api, polling, controller);

    bool? result;

    unawaited(
      controller.acknowledgeCurrentEvent(11).then((value) {
        result = value;
      }),
    );

    // 확인 요청의 비동기 처리 완료 전
    expect(controller.isAcknowledging, isTrue);
    expect(controller.isRepeatTimerActive, isFalse);

    polling.pause();
    polling.stop();

    expectSessionCleared(controller, polling);

    // 이전 확인 요청의 비동기 응답 처리
    clock.flushMicrotasks();

    expect(result, isFalse);

    expectSessionCleared(controller, polling);

    expect(sound.playCalls.length, 1);

    clock.elapse(const Duration(seconds: 120));

    expect(sound.playCalls.length, 1);
    expect(controller.currentEvent, isNull);
    expect(controller.isAcknowledging, isFalse);
  });

  // ==========================================
  // 153-15-5-4-9-9-1단계:
  // G. 생명주기 및 자원 정리 테스트
  // ==========================================

  scenario('71. 컨트롤러 종료 후 기본 상태 초기화', (clock, api, polling, sound, controller) {
    prepareQueueTest(clock, api, polling, controller);

    expect(controller.isDisposed, isFalse);
    expect(controller.currentEvent?.id, 11);
    expect(controller.pendingEventCount, 3);
    expect(controller.isSoundUnlocked, isTrue);
    expect(controller.isRepeatTimerActive, isTrue);

    controller.dispose();

    expect(controller.isDisposed, isTrue);
    expect(controller.isSupported, isFalse);
    expect(controller.isSoundUnlocked, isFalse);
    expect(controller.isSoundUnlocking, isFalse);
    expect(controller.currentEvent, isNull);
    expect(controller.hasCurrentEvent, isFalse);
    expect(controller.trackedEventId, isNull);
    expect(controller.firstDisplayedAt, isNull);
    expect(controller.pendingEventCount, 0);
    expect(controller.remainingEventCount, 0);
    expect(controller.playCount, 0);
    expect(controller.lastProcessedSlot, -1);
    expect(controller.isPlayingRequest, isFalse);
    expect(controller.isAcknowledging, isFalse);
    expect(controller.lastAcknowledgeError, isNull);
    expect(controller.isRepeatTimerActive, isFalse);

    expect(controller.isRepeatScheduleCompleted, isFalse);

    expect(controller.eventElapsedTime, Duration.zero);

    expect(controller.getDelayUntilSlot(1), isNull);

    expect(controller.canShowNotification, isFalse);
    expect(controller.canUnlockSound, isFalse);

    expect(controller.canAcknowledgeCurrentEvent, isFalse);

    expect(sound.disposed, isTrue);
    expect(sound.disposeCalls, 1);
  });

  scenario('72. 컨트롤러 종료 후 반복 타이머 제거', (clock, api, polling, sound, controller) {
    prepareRepeatTest(clock, api, polling, controller);

    clock.elapse(const Duration(seconds: 29));

    expect(controller.playCount, 1);
    expect(controller.isRepeatTimerActive, isTrue);
    expect(sound.playCalls.length, 1);

    final stopCallsBefore = sound.stopCalls;

    controller.dispose();

    expect(controller.isRepeatTimerActive, isFalse);

    expect(sound.stopCalls, greaterThan(stopCallsBefore));

    // 기존 30초 재생 일정 통과
    clock.elapse(const Duration(seconds: 1));

    expect(sound.playCalls.length, 1);

    // 기존 60초 및 90초 재생 일정 통과
    clock.elapse(const Duration(seconds: 90));

    expect(sound.playCalls.length, 1);
    expect(controller.isRepeatTimerActive, isFalse);
    expect(controller.isPlayingRequest, isFalse);

    // Polling 서비스까지 종료한 후
    // 남아 있는 타이머가 없는지 확인
    polling.stop();

    clock.flushMicrotasks();

    expect(clock.nonPeriodicTimerCount, 0);
    expect(clock.periodicTimerCount, 0);
  });

  scenario('73. 컨트롤러 종료 후 Polling 리스너 해제', (
    clock,
    api,
    polling,
    sound,
    controller,
  ) {
    prepareRepeatTest(clock, api, polling, controller);

    int notificationCount = 0;

    controller.addListener(() {
      notificationCount++;
    });

    // 153-15-5-4-10-1-1단계:
    // 컨트롤러 종료 및 후속 상태 변경 차단 검증
    // ChangeNotifier의 보호된 멤버 직접 접근 제거

    controller.dispose();

    expect(controller.isDisposed, isTrue);
    expect(controller.isRepeatTimerActive, isFalse);
    expect(controller.currentEvent, isNull);

    final countAfterDispose = notificationCount;
    final stopCallsAfterDispose = sound.stopCalls;

    // 컨트롤러 종료 이후 신규 이벤트 도착
    api.pages.add(
      polling_test.page([polling_test.event(12, payment: true)], 12),
    );

    clock.elapse(const Duration(seconds: 3));

    expect(polling.pendingEventCount, 2);
    expect(polling.lastEventId, 12);

    expect(notificationCount, countAfterDispose);

    expect(sound.stopCalls, stopCallsAfterDispose);

    expect(controller.currentEvent, isNull);
    expect(controller.pendingEventCount, 0);
    expect(sound.playCalls.length, 1);

    // Polling 상태 변경에도 종료된
    // 컨트롤러가 반응하지 않아야 한다.
    failNetworkForTest(api);

    clock.elapse(const Duration(seconds: 3));

    expect(polling.status, AdminNotificationPollingStatus.retrying);

    expect(notificationCount, countAfterDispose);

    expect(sound.stopCalls, stopCallsAfterDispose);
  });

  scenario('74. 컨트롤러 종료 후 기존 Polling 서비스 유지', (
    clock,
    api,
    polling,
    sound,
    controller,
  ) {
    prepareQueueTest(clock, api, polling, controller);

    final baselineCallsBefore = api.baselineCalls;
    final cursorCallsBefore = api.cursors.length;

    controller.dispose();

    // 컨트롤러 종료는 공유 Polling 서비스의
    // 종료 또는 대기열 초기화를 의미하지 않는다.
    expect(polling.status, AdminNotificationPollingStatus.polling);

    expect(polling.isActive, isTrue);
    expect(polling.hasBaseline, isTrue);
    expect(polling.lastEventId, 13);
    expect(polling.pendingEventCount, 3);

    expect(polling.pendingEvents.map((event) => event.id), [11, 12, 13]);

    api.pages.add(
      polling_test.page([polling_test.event(14, payment: true)], 14),
    );

    clock.elapse(const Duration(seconds: 3));

    expect(api.baselineCalls, baselineCallsBefore);

    expect(api.cursors.length, cursorCallsBefore + 1);

    expect(api.cursors.last, 13);
    expect(polling.lastEventId, 14);
    expect(polling.pendingEventCount, 4);

    expect(polling.pendingEvents.map((event) => event.id), [11, 12, 13, 14]);

    expect(controller.currentEvent, isNull);
    expect(sound.playCalls.length, 1);
    expect(sound.disposeCalls, 1);
  });

  scenario('75. 컨트롤러 중복 종료 보호', (clock, api, polling, sound, controller) {
    prepareRepeatTest(clock, api, polling, controller);

    controller.dispose();

    final stopCallsAfterDispose = sound.stopCalls;

    expect(controller.isDisposed, isTrue);
    expect(sound.disposeCalls, 1);

    // 중복 종료 호출은 안전하게 무시
    expect(() => controller.dispose(), returnsNormally);

    expect(() => controller.dispose(), returnsNormally);

    expect(controller.isDisposed, isTrue);
    expect(sound.disposeCalls, 1);

    expect(sound.stopCalls, stopCallsAfterDispose);

    expect(controller.isRepeatTimerActive, isFalse);

    clock.elapse(const Duration(seconds: 120));

    expect(sound.playCalls.length, 1);
    expect(sound.disposeCalls, 1);
  });

  scenario('76. 컨트롤러 종료 후 기능 호출 차단', (clock, api, polling, sound, controller) {
    prepareQueueTest(clock, api, polling, controller);

    controller.dispose();

    final unlockCallsBefore = sound.unlockCalls;
    final stopCallsBefore = sound.stopCalls;

    bool? unlocked;

    unawaited(
      controller.unlockSound().then((value) {
        unlocked = value;
      }),
    );

    clock.flushMicrotasks();

    expect(unlocked, isFalse);

    expect(acknowledgeForTest(clock, controller, 11), isFalse);

    expect(acknowledgeForTest(clock, controller, 12), isFalse);

    expect(sound.unlockCalls, unlockCallsBefore);

    expect(sound.stopCalls, stopCallsBefore);

    // 종료된 컨트롤러의 요청으로
    // 공유 Polling 대기열 변경 금지
    expect(polling.pendingEventCount, 3);
    expect(polling.firstPendingEvent?.id, 11);

    expect(controller.currentEvent, isNull);
    expect(controller.canUnlockSound, isFalse);

    expect(controller.canAcknowledgeCurrentEvent, isFalse);

    expect(sound.playCalls.length, 1);
  });

  scenario('77. 음성 재생 대기 중 컨트롤러 종료', (clock, api, polling, sound, controller) {
    final pending = Completer<bool>();

    sound.pendingPlay = pending;

    prepareRepeatTest(clock, api, polling, controller);

    expect(controller.isPlayingRequest, isTrue);
    expect(controller.playCount, 0);
    expect(sound.playCalls.length, 1);

    int notificationCount = 0;

    controller.addListener(() {
      notificationCount++;
    });

    controller.dispose();

    final countAfterDispose = notificationCount;

    expect(controller.isDisposed, isTrue);
    expect(controller.isPlayingRequest, isFalse);
    expect(controller.isRepeatTimerActive, isFalse);
    expect(sound.disposeCalls, 1);

    // 종료 이후 이전 재생 응답 도착
    sound.pendingPlay = null;
    pending.complete(true);

    clock.flushMicrotasks();

    expect(controller.currentEvent, isNull);
    expect(controller.trackedEventId, isNull);
    expect(controller.playCount, 0);
    expect(controller.isPlayingRequest, isFalse);
    expect(controller.isRepeatTimerActive, isFalse);

    expect(notificationCount, countAfterDispose);

    clock.elapse(const Duration(seconds: 120));

    expect(sound.playCalls.length, 1);
    expect(sound.disposeCalls, 1);

    expect(notificationCount, countAfterDispose);
  });

  scenario('78. 소리 활성화 대기 중 컨트롤러 종료', (clock, api, polling, sound, controller) {
    api.pages.add(polling_test.page([polling_test.event(11)], 11));

    polling_test.start(clock, polling);

    final pending = Completer<bool>();

    sound.pendingUnlock = pending;

    bool? result;

    unawaited(
      controller.unlockSound().then((value) {
        result = value;
      }),
    );

    expect(controller.isSoundUnlocking, isTrue);
    expect(controller.isSoundUnlocked, isFalse);
    expect(sound.unlockCalls, 1);

    int notificationCount = 0;

    controller.addListener(() {
      notificationCount++;
    });

    controller.dispose();

    final countAfterDispose = notificationCount;

    expect(controller.isDisposed, isTrue);
    expect(controller.isSoundUnlocking, isFalse);
    expect(controller.isSoundUnlocked, isFalse);
    expect(sound.disposeCalls, 1);

    // 종료 이후 이전 활성화 응답 도착
    sound.pendingUnlock = null;
    pending.complete(true);

    clock.flushMicrotasks();

    expect(result, isFalse);
    expect(controller.isSoundUnlocked, isFalse);
    expect(controller.isSoundUnlocking, isFalse);
    expect(controller.currentEvent, isNull);
    expect(controller.isRepeatTimerActive, isFalse);
    expect(sound.playCalls, isEmpty);

    expect(notificationCount, countAfterDispose);

    clock.elapse(const Duration(seconds: 120));

    expect(sound.playCalls, isEmpty);
    expect(sound.unlockCalls, 1);
    expect(sound.disposeCalls, 1);

    expect(notificationCount, countAfterDispose);
  });
}
