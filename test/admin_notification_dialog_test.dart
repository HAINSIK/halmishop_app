import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'dart:async';

import 'package:halmishop_app/controllers/admin_notification_controller.dart';
import 'package:halmishop_app/services/admin_notification_polling_service.dart';
import 'package:halmishop_app/widgets/admin_notification_dialog.dart';
import 'package:halmishop_app/models/admin_notification_model.dart';
import 'package:halmishop_app/services/admin_notification_session.dart';
import 'package:halmishop_app/services/admin_notification_service.dart';

// 기존 검증 완료된 테스트 도우미 재사용
import 'admin_notification_controller_test.dart' as controller_test;
import 'admin_notification_polling_service_test.dart' as polling_test;

// ==========================================
// 153-15-5-5-9-7-2단계:
// 알림 확인 지연 및 실패 테스트 전용 서비스
// ==========================================

class ControlledAcknowledgePollingService
    extends AdminNotificationPollingService {
  ControlledAcknowledgePollingService(polling_test.FakeApi api)
    : super.forTesting(
        apiService: api,
        isWebEnvironment: true,
        captureSession:
            ({
              required String expectedMemberId,
              required String expectedToken,
            }) => AdminNotificationSession.captureForTesting(
              expectedMemberId: expectedMemberId,
              expectedToken: expectedToken,
              isWebEnvironment: true,
            ),
      );

  // 알림 확인 요청 기록
  final List<int> acknowledgeCalls = [];

  // 확인 처리 지연 제어
  Completer<bool>? pendingAcknowledge;

  // 확인 실패 강제 발생
  bool forceAcknowledgeFailure = false;

  // 확인 예외 강제 발생
  Object? acknowledgeError;

  @override
  Future<bool> acknowledgeEvent(int eventId) async {
    acknowledgeCalls.add(eventId);

    final pending = pendingAcknowledge;

    if (pending != null) {
      final shouldContinue = await pending.future;

      if (!shouldContinue) {
        return false;
      }
    }

    final error = acknowledgeError;

    if (error != null) {
      throw error;
    }

    if (forceAcknowledgeFailure) {
      return false;
    }

    // 정상 확인은 기존 실제 서비스에서 처리
    return super.acknowledgeEvent(eventId);
  }
}

// ==========================================
// 153-15-5-5-9-2-2단계:
// 관리자 알림 팝업 UI 테스트 기본 환경
// ==========================================

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late polling_test.FakeApi api;

  late AdminNotificationPollingService pollingService;

  late controller_test.FakeSoundService soundService;

  late AdminNotificationController controller;

  // ==========================================
  // 테스트별 관리자 인증 환경 초기화
  // ==========================================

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

  // ==========================================
  // 팝업 Widget 테스트 공통 환경 생성
  // ==========================================

  // 153-15-5-5-9-7-3단계:
  // 확인 지연 및 실패 테스트 환경 선택 지원
  Future<void> prepareDialogTest(
    WidgetTester tester, {
    bool useControlledAcknowledge = false,
  }) async {
    api = polling_test.FakeApi();

    // 153-15-5-5-9-7-3단계:
    // 테스트 목적에 따른 Polling 서비스 선택
    pollingService = useControlledAcknowledge
        ? ControlledAcknowledgePollingService(api)
        : polling_test.createService(api);

    soundService = controller_test.FakeSoundService();

    controller = AdminNotificationController(
      pollingService: pollingService,
      soundService: soundService,
      now: () => tester.binding.clock.now(),
    );

    // 테스트 종료 시 위젯 및 서비스 정리
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());

      controller.dispose();

      pollingService.dispose();

      await tester.pump();
    });

    // 실제 앱과 분리된 독립 테스트 화면
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: AdminNotificationDialog(controller: controller)),
      ),
    );

    await tester.pump();
  }

  // ==========================================
  // 153-15-5-5-9-3-1단계:
  // Widget 테스트용 관리자 Polling 시작
  // ==========================================

  // ==========================================
  // 153-15-5-5-9-3-3단계:
  // Widget 테스트 Polling 초기화 대기 보완
  // ==========================================

  Future<void> startPollingForTest(WidgetTester tester) async {
    final startFuture = pollingService.start(
      memberId: polling_test.memberId,
      token: polling_test.token,
    );

    await tester.pump();

    await startFuture;

    // 최초 Polling 타이머 및 비동기 처리 대기
    for (int i = 0; i < 50; i++) {
      if (controller.pollingStatus !=
          AdminNotificationPollingStatus.initializing) {
        break;
      }

      await tester.pump(const Duration(milliseconds: 100));
    }

    // 컨트롤러 변경 사항을 실제 화면에 반영
    await tester.pump();

    expect(
      controller.pollingStatus,
      AdminNotificationPollingStatus.polling,
      reason: '관리자 Polling 초기화가 완료되어야 합니다.',
    );
  }

  // ==========================================
  // 테스트 00:
  // 팝업 UI 테스트 환경 기본 연결 확인
  // ==========================================

  testWidgets('00. 관리자 알림 팝업 테스트 환경 기본 연결', (tester) async {
    await prepareDialogTest(tester);

    expect(controller.isDisposed, isFalse);

    expect(controller.isSupported, isTrue);

    expect(controller.isSoundUnlocked, isFalse);

    expect(controller.currentEvent, isNull);

    expect(controller.pendingEventCount, 0);

    expect(controller.canShowNotification, isFalse);

    expect(controller.isRepeatTimerActive, isFalse);

    expect(soundService.playCalls, isEmpty);

    expect(api.baselineCalls, 0);

    expect(find.byType(AdminNotificationDialog), findsOneWidget);

    expect(find.byType(Dialog), findsNothing);

    expect(find.text('알림 확인'), findsNothing);

    expect(tester.takeException(), isNull);
  });

  // ==========================================
  // 153-15-5-5-9-3-1단계:
  // A. 팝업 기본 표시 및 숨김 테스트
  // ==========================================

  testWidgets('01. 정상 Polling 연결 후 대기 알림이 없으면 팝업 숨김', (tester) async {
    await prepareDialogTest(tester);

    try {
      await startPollingForTest(tester);

      expect(controller.currentEvent, isNull);

      expect(controller.pendingEventCount, 0);

      expect(controller.canShowNotification, isFalse);

      expect(find.byType(Dialog), findsNothing);

      expect(find.text('알림 확인'), findsNothing);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();
      await tester.pump();
    }
  });

  testWidgets('02. 신규 주문 이벤트 수신 시 팝업 표시', (tester) async {
    await prepareDialogTest(tester);

    try {
      api.pages.add(polling_test.page([polling_test.event(11)], 11));

      await startPollingForTest(tester);

      expect(controller.currentEvent?.id, 11);

      expect(controller.canShowNotification, isTrue);

      expect(controller.pendingEventCount, 1);

      expect(find.byType(Dialog), findsOneWidget);

      expect(find.text('새로운 주문이 들어왔습니다!'), findsOneWidget);

      expect(find.text('알림 확인'), findsOneWidget);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();
      await tester.pump();
    }
  });

  testWidgets('03. 입금 확인 요청 이벤트 수신 시 팝업 표시', (tester) async {
    await prepareDialogTest(tester);

    try {
      api.pages.add(
        polling_test.page([polling_test.event(11, payment: true)], 11),
      );

      await startPollingForTest(tester);

      expect(controller.currentEvent?.id, 11);

      expect(controller.currentEvent?.isPaymentRequest, isTrue);

      expect(controller.canShowNotification, isTrue);

      expect(find.byType(Dialog), findsOneWidget);

      expect(find.text('입금 확인 요청이 들어왔습니다!'), findsOneWidget);

      expect(find.text('알림 확인'), findsOneWidget);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();
      await tester.pump();
    }
  });

  testWidgets('04. Polling 종료 시 표시 중인 팝업 숨김', (tester) async {
    await prepareDialogTest(tester);

    try {
      api.pages.add(polling_test.page([polling_test.event(11)], 11));

      await startPollingForTest(tester);

      expect(find.byType(Dialog), findsOneWidget);

      pollingService.stop();

      await tester.pump();

      expect(controller.currentEvent, isNull);

      expect(controller.canShowNotification, isFalse);

      expect(controller.pendingEventCount, 0);

      expect(find.byType(Dialog), findsNothing);

      expect(find.text('알림 확인'), findsNothing);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();
      await tester.pump();
    }
  });

  // ==========================================
  // 153-15-5-5-9-4-1단계:
  // B. 알림 유형별 디자인 및 주문 정보 테스트
  // ==========================================

  testWidgets('05. 신규 주문 팝업 진녹색 디자인 확인', (tester) async {
    await prepareDialogTest(tester);

    try {
      api.pages.add(polling_test.page([polling_test.event(11)], 11));

      await startPollingForTest(tester);

      expect(find.text('젊은할미 실시간 알림'), findsOneWidget);

      expect(find.text('새로운 주문이 들어왔습니다!'), findsOneWidget);

      expect(find.text('신규 주문 내역을 확인해주세요.'), findsOneWidget);

      expect(find.byIcon(Icons.shopping_bag_outlined), findsOneWidget);

      final button = tester.widget<ElevatedButton>(find.byType(ElevatedButton));

      expect(
        button.style?.backgroundColor?.resolve({}),
        const Color(0xFF244C3A),
      );

      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is Container && widget.color == const Color(0xFF244C3A),
        ),
        findsOneWidget,
      );

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();
      await tester.pump();
    }
  });

  testWidgets('06. 입금 확인 요청 팝업 주황색 디자인 확인', (tester) async {
    await prepareDialogTest(tester);

    try {
      api.pages.add(
        polling_test.page([polling_test.event(11, payment: true)], 11),
      );

      await startPollingForTest(tester);

      expect(find.text('입금 확인 요청이 들어왔습니다!'), findsOneWidget);

      expect(find.text('고객의 입금 확인 요청을 확인해주세요.'), findsOneWidget);

      expect(
        find.byIcon(Icons.account_balance_wallet_outlined),
        findsOneWidget,
      );

      final button = tester.widget<ElevatedButton>(find.byType(ElevatedButton));

      expect(
        button.style?.backgroundColor?.resolve({}),
        const Color(0xFFF47B08),
      );

      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is Container && widget.color == const Color(0xFFF47B08),
        ),
        findsOneWidget,
      );

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();
      await tester.pump();
    }
  });

  testWidgets('07. 주문번호 및 고객명 정상 표시', (tester) async {
    await prepareDialogTest(tester);

    try {
      final event = polling_test.event(11);

      api.pages.add(polling_test.page([event], 11));

      await startPollingForTest(tester);

      expect(find.text('주문번호'), findsOneWidget);

      expect(find.text('#${event.orderId}'), findsOneWidget);

      expect(find.text('고객명'), findsOneWidget);

      expect(find.text(event.customerName), findsOneWidget);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();
      await tester.pump();
    }
  });

  testWidgets('08. 주문금액 천 단위 쉼표 및 원 단위 표시', (tester) async {
    await prepareDialogTest(tester);

    try {
      final event = AdminNotificationEvent(
        id: 11,
        orderId: 214,
        eventType: AdminNotificationEventType.newOrder,
        customerName: '젊은할미 테스트 고객',
        totalPrice: 1234567,
        createdAt: DateTime(2026, 12, 22, 10, 35, 8),
      );

      api.pages.add(polling_test.page([event], 11));

      await startPollingForTest(tester);

      expect(find.text('주문금액'), findsOneWidget);

      expect(find.text('1,234,567원'), findsOneWidget);

      expect(find.text('#214'), findsOneWidget);

      expect(find.text('젊은할미 테스트 고객'), findsOneWidget);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();
      await tester.pump();
    }
  });

  testWidgets('09. 신규 주문 시간 표시 및 입금 주의사항 미표시', (tester) async {
    await prepareDialogTest(tester);

    try {
      final event = AdminNotificationEvent(
        id: 11,
        orderId: 214,
        eventType: AdminNotificationEventType.newOrder,
        customerName: '테스트 고객',
        totalPrice: 85000,
        createdAt: DateTime(2026, 12, 22, 10, 5, 8),
      );

      api.pages.add(polling_test.page([event], 11));

      await startPollingForTest(tester);

      expect(find.text('주문시간'), findsOneWidget);

      expect(find.text('2026.12.22 10:05:08'), findsOneWidget);

      expect(find.text('85,000원'), findsOneWidget);

      expect(find.text('요청시간'), findsNothing);

      expect(find.text('실제 입금 내역을 확인해주세요.'), findsNothing);

      expect(find.text('알림 확인은 입금확정 처리가 아닙니다.'), findsNothing);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();
      await tester.pump();
    }
  });

  testWidgets('10. 입금 확인 요청 시간 및 주의사항 정상 표시', (tester) async {
    await prepareDialogTest(tester);

    try {
      final event = AdminNotificationEvent(
        id: 11,
        orderId: 214,
        eventType: AdminNotificationEventType.paymentRequest,
        customerName: '테스트 고객',
        totalPrice: 85000,
        createdAt: DateTime(2026, 12, 22, 11, 9, 3),
      );

      api.pages.add(polling_test.page([event], 11));

      await startPollingForTest(tester);

      expect(find.text('요청시간'), findsOneWidget);

      expect(find.text('2026.12.22 11:09:03'), findsOneWidget);

      expect(find.text('주문시간'), findsNothing);

      expect(find.text('주문금액'), findsOneWidget);

      expect(find.text('85,000원'), findsOneWidget);

      expect(find.text('실제 입금 내역을 확인해주세요.'), findsOneWidget);

      expect(find.text('알림 확인은 입금확정 처리가 아닙니다.'), findsOneWidget);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();
      await tester.pump();
    }
  });

  // ==========================================
  // 153-15-5-5-9-5-1단계:
  // C. 음성 재생 상태 및 추가 대기 건수 테스트
  // ==========================================

  testWidgets('11. 음성 미활성화 상태 안내 표시', (tester) async {
    await prepareDialogTest(tester);

    try {
      api.pages.add(polling_test.page([polling_test.event(11)], 11));

      await startPollingForTest(tester);

      expect(controller.isSoundUnlocked, isFalse);

      expect(find.text('알림 소리를 활성화해주세요.'), findsOneWidget);

      expect(find.byIcon(Icons.volume_off_outlined), findsOneWidget);

      expect(soundService.playCalls, isEmpty);

      expect(find.byType(Dialog), findsOneWidget);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();
      await tester.pump();
    }
  });

  testWidgets('12. 음성 활성화 진행 중 상태 표시', (tester) async {
    await prepareDialogTest(tester);

    final pendingUnlock = Completer<bool>();

    try {
      api.pages.add(polling_test.page([polling_test.event(11)], 11));

      await startPollingForTest(tester);

      soundService.pendingUnlock = pendingUnlock;

      final unlockFuture = controller.unlockSound();

      await tester.pump();

      expect(controller.isSoundUnlocking, isTrue);

      expect(find.text('알림 소리 활성화 중...'), findsOneWidget);

      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      soundService.pendingUnlock = null;

      pendingUnlock.complete(true);

      await tester.pump();

      expect(await unlockFuture, isTrue);

      await tester.pump();

      expect(controller.isSoundUnlocked, isTrue);

      expect(find.text('알림 소리 활성화 중...'), findsNothing);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();

      if (!pendingUnlock.isCompleted) {
        pendingUnlock.complete(false);
      }

      await tester.pump();
    }
  });

  testWidgets('13. 음성 재생 요청 진행 중 상태 표시', (tester) async {
    await prepareDialogTest(tester);

    final pendingPlay = Completer<bool>();

    try {
      api.pages.add(polling_test.page([polling_test.event(11)], 11));

      await startPollingForTest(tester);

      soundService.pendingPlay = pendingPlay;

      final unlockFuture = controller.unlockSound();

      await tester.pump();

      expect(controller.isPlayingRequest, isTrue);

      expect(find.text('음성 알림 재생 요청 중...'), findsOneWidget);

      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      soundService.pendingPlay = null;

      pendingPlay.complete(true);

      await tester.pump();

      expect(await unlockFuture, isTrue);

      await tester.pump();

      expect(controller.isPlayingRequest, isFalse);

      expect(controller.playCount, 1);

      expect(find.text('음성 알림 활성화 · 1/4회 재생'), findsOneWidget);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();

      if (!pendingPlay.isCompleted) {
        pendingPlay.complete(false);
      }

      await tester.pump();
    }
  });

  testWidgets('14. 음성 활성화 및 최초 재생 횟수 표시', (tester) async {
    await prepareDialogTest(tester);

    try {
      api.pages.add(polling_test.page([polling_test.event(11)], 11));

      await startPollingForTest(tester);

      final unlockFuture = controller.unlockSound();

      await tester.pump();

      expect(await unlockFuture, isTrue);

      await tester.pump();

      expect(controller.isSoundUnlocked, isTrue);

      expect(controller.playCount, 1);

      expect(find.text('음성 알림 활성화 · 1/4회 재생'), findsOneWidget);

      expect(find.text('알림 소리를 활성화해주세요.'), findsNothing);

      expect(find.byType(CircularProgressIndicator), findsNothing);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();
      await tester.pump();
    }
  });

  testWidgets('15. 30초 및 60초 반복 재생 횟수 갱신', (tester) async {
    await prepareDialogTest(tester);

    try {
      api.pages.add(polling_test.page([polling_test.event(11)], 11));

      await startPollingForTest(tester);

      final unlockFuture = controller.unlockSound();

      await tester.pump();

      expect(await unlockFuture, isTrue);

      await tester.pump();

      expect(find.text('음성 알림 활성화 · 1/4회 재생'), findsOneWidget);

      final firstDelay = controller.getDelayUntilSlot(1);

      expect(firstDelay, isNotNull);

      await tester.pump(firstDelay!);

      await tester.pump();

      expect(controller.playCount, 2);

      expect(find.text('음성 알림 활성화 · 2/4회 재생'), findsOneWidget);

      final secondDelay = controller.getDelayUntilSlot(2);

      expect(secondDelay, isNotNull);

      await tester.pump(secondDelay!);

      await tester.pump();

      expect(controller.playCount, 3);

      expect(find.text('음성 알림 활성화 · 3/4회 재생'), findsOneWidget);

      expect(soundService.playCalls.length, 3);

      expect(find.byType(Dialog), findsOneWidget);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();
      await tester.pump();
    }
  });

  testWidgets('16. 90초 반복 종료 후 팝업 및 확인 버튼 유지', (tester) async {
    await prepareDialogTest(tester);

    try {
      api.pages.add(polling_test.page([polling_test.event(11)], 11));

      await startPollingForTest(tester);

      final unlockFuture = controller.unlockSound();

      await tester.pump();

      expect(await unlockFuture, isTrue);

      await tester.pump();

      for (int slot = 1; slot <= 3; slot++) {
        final delay = controller.getDelayUntilSlot(slot);

        expect(delay, isNotNull);

        await tester.pump(delay!);

        await tester.pump();
      }

      expect(controller.playCount, 4);

      expect(soundService.playCalls.length, 4);

      expect(controller.isRepeatScheduleCompleted, isTrue);

      expect(controller.isRepeatTimerActive, isFalse);

      expect(find.text('음성 알림 반복 종료'), findsOneWidget);

      expect(find.byType(Dialog), findsOneWidget);

      expect(find.text('알림 확인'), findsOneWidget);

      final button = tester.widget<ElevatedButton>(find.byType(ElevatedButton));

      expect(button.onPressed, isNotNull);

      await tester.pump(const Duration(seconds: 30));

      expect(soundService.playCalls.length, 4);

      expect(find.text('음성 알림 반복 종료'), findsOneWidget);

      expect(find.byType(Dialog), findsOneWidget);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();
      await tester.pump();
    }
  });

  testWidgets('17. 현재 알림만 존재하면 추가 대기 0건 표시', (tester) async {
    await prepareDialogTest(tester);

    try {
      api.pages.add(polling_test.page([polling_test.event(11)], 11));

      await startPollingForTest(tester);

      expect(controller.pendingEventCount, 1);

      expect(controller.remainingEventCount, 0);

      expect(find.text('추가 대기 중인 알림 0건', findRichText: true), findsOneWidget);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();
      await tester.pump();
    }
  });

  testWidgets('18. 전체 알림 3건 중 추가 대기 2건 표시', (tester) async {
    await prepareDialogTest(tester);

    try {
      api.pages.add(
        polling_test.page([
          polling_test.event(11),
          polling_test.event(12, payment: true),
          polling_test.event(13),
        ], 13),
      );

      await startPollingForTest(tester);

      expect(controller.currentEvent?.id, 11);

      expect(controller.pendingEventCount, 3);

      expect(controller.remainingEventCount, 2);

      expect(find.text('추가 대기 중인 알림 2건', findRichText: true), findsOneWidget);

      expect(find.text('추가 대기 중인 알림 3건', findRichText: true), findsNothing);

      expect(find.byType(Dialog), findsOneWidget);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();
      await tester.pump();
    }
  });

  // ==========================================
  // 153-15-5-5-9-6-1단계:
  // D. 알림 확인 버튼 및 순차 전환 테스트
  // ==========================================

  testWidgets('19. 알림 확인 버튼 활성화 및 안내 표시', (tester) async {
    await prepareDialogTest(tester);

    try {
      api.pages.add(polling_test.page([polling_test.event(11)], 11));

      await startPollingForTest(tester);

      expect(controller.canAcknowledgeCurrentEvent, isTrue);

      final button = tester.widget<ElevatedButton>(find.byType(ElevatedButton));

      expect(button.onPressed, isNotNull);

      expect(find.text('알림 확인'), findsOneWidget);

      expect(find.text('알림 확인 후 다음 대기 알림이 표시됩니다.'), findsOneWidget);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();
      await tester.pump();
    }
  });

  testWidgets('20. 알림 확인 버튼 클릭 후 팝업 숨김', (tester) async {
    await prepareDialogTest(tester);

    try {
      api.pages.add(polling_test.page([polling_test.event(11)], 11));

      await startPollingForTest(tester);

      final buttonFinder = find.byType(ElevatedButton);

      await tester.ensureVisible(buttonFinder);

      await tester.pump();

      await tester.tap(buttonFinder);

      await tester.pump();

      await tester.pump();

      expect(controller.currentEvent, isNull);

      expect(controller.pendingEventCount, 0);

      expect(controller.canShowNotification, isFalse);

      expect(pollingService.pendingEvents, isEmpty);

      expect(find.byType(Dialog), findsNothing);

      expect(find.text('알림 확인'), findsNothing);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();
      await tester.pump();
    }
  });

  testWidgets('21. 알림 확인 버튼 클릭 시 음성 및 반복 타이머 중단', (tester) async {
    await prepareDialogTest(tester);

    try {
      api.pages.add(polling_test.page([polling_test.event(11)], 11));

      await startPollingForTest(tester);

      final unlockFuture = controller.unlockSound();

      await tester.pump();

      expect(await unlockFuture, isTrue);

      await tester.pump();

      expect(controller.playCount, 1);

      expect(controller.isRepeatTimerActive, isTrue);

      final stopCallsBefore = soundService.stopCalls;

      final buttonFinder = find.byType(ElevatedButton);

      await tester.ensureVisible(buttonFinder);

      await tester.pump();

      await tester.tap(buttonFinder);

      await tester.pump();

      await tester.pump();

      expect(soundService.stopCalls, greaterThan(stopCallsBefore));

      expect(controller.isRepeatTimerActive, isFalse);

      expect(controller.currentEvent, isNull);

      expect(controller.isSoundUnlocked, isTrue);

      await tester.pump(const Duration(seconds: 120));

      expect(soundService.playCalls.length, 1);

      expect(find.byType(Dialog), findsNothing);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();
      await tester.pump();
    }
  });

  testWidgets('22. 신규 주문 확인 후 입금 확인 요청 팝업 전환', (tester) async {
    await prepareDialogTest(tester);

    try {
      api.pages.add(
        polling_test.page([
          polling_test.event(11),
          polling_test.event(12, payment: true),
        ], 12),
      );

      await startPollingForTest(tester);

      expect(controller.currentEvent?.id, 11);

      expect(find.text('새로운 주문이 들어왔습니다!'), findsOneWidget);

      expect(find.text('추가 대기 중인 알림 1건', findRichText: true), findsOneWidget);

      final buttonFinder = find.byType(ElevatedButton);

      await tester.ensureVisible(buttonFinder);

      await tester.pump();

      await tester.tap(buttonFinder);

      await tester.pump();

      await tester.pump();

      expect(controller.currentEvent?.id, 12);

      expect(controller.pendingEventCount, 1);

      expect(controller.remainingEventCount, 0);

      expect(find.text('새로운 주문이 들어왔습니다!'), findsNothing);

      expect(find.text('입금 확인 요청이 들어왔습니다!'), findsOneWidget);

      expect(find.text('추가 대기 중인 알림 0건', findRichText: true), findsOneWidget);

      expect(find.text('실제 입금 내역을 확인해주세요.'), findsOneWidget);

      expect(find.byType(Dialog), findsOneWidget);

      final button = tester.widget<ElevatedButton>(find.byType(ElevatedButton));

      expect(
        button.style?.backgroundColor?.resolve({}),
        const Color(0xFFF47B08),
      );

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();
      await tester.pump();
    }
  });

  testWidgets('23. 대기 알림 3건 순차 확인 및 건수 갱신', (tester) async {
    await prepareDialogTest(tester);

    try {
      api.pages.add(
        polling_test.page([
          polling_test.event(11),
          polling_test.event(12, payment: true),
          polling_test.event(13),
        ], 13),
      );

      await startPollingForTest(tester);

      for (final eventId in [11, 12, 13]) {
        expect(controller.currentEvent?.id, eventId);

        expect(controller.pendingEventCount, 14 - eventId);

        expect(controller.remainingEventCount, 13 - eventId);

        expect(
          find.text('추가 대기 중인 알림 ${13 - eventId}건', findRichText: true),
          findsOneWidget,
        );

        expect(find.byType(Dialog), findsOneWidget);

        final buttonFinder = find.byType(ElevatedButton);

        await tester.ensureVisible(buttonFinder);

        await tester.pump();

        await tester.tap(buttonFinder);

        await tester.pump();

        await tester.pump();
      }

      expect(controller.currentEvent, isNull);

      expect(controller.pendingEventCount, 0);

      expect(controller.remainingEventCount, 0);

      expect(pollingService.pendingEvents, isEmpty);

      expect(controller.isRepeatTimerActive, isFalse);

      expect(find.byType(Dialog), findsNothing);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();
      await tester.pump();
    }
  });

  testWidgets('24. 다음 알림 전환 시 음성 종류 및 재생 횟수 갱신', (tester) async {
    await prepareDialogTest(tester);

    try {
      api.pages.add(
        polling_test.page([
          polling_test.event(11),
          polling_test.event(12, payment: true),
        ], 12),
      );

      await startPollingForTest(tester);

      final unlockFuture = controller.unlockSound();

      await tester.pump();

      expect(await unlockFuture, isTrue);

      await tester.pump();

      expect(soundService.playCalls, [AdminNotificationEventType.newOrder]);

      final delay = controller.getDelayUntilSlot(1);

      expect(delay, isNotNull);

      await tester.pump(delay!);

      await tester.pump();

      expect(controller.playCount, 2);

      expect(find.text('음성 알림 활성화 · 2/4회 재생'), findsOneWidget);

      final buttonFinder = find.byType(ElevatedButton);

      await tester.ensureVisible(buttonFinder);

      await tester.pump();

      await tester.tap(buttonFinder);

      await tester.pump();

      await tester.pump();

      expect(controller.currentEvent?.id, 12);

      expect(controller.playCount, 1);

      expect(soundService.playCalls, [
        AdminNotificationEventType.newOrder,
        AdminNotificationEventType.newOrder,
        AdminNotificationEventType.paymentRequest,
      ]);

      expect(find.text('음성 알림 활성화 · 1/4회 재생'), findsOneWidget);

      expect(find.text('음성 알림 활성화 · 2/4회 재생'), findsNothing);

      expect(controller.isRepeatTimerActive, isTrue);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();
      await tester.pump();
    }
  });

  testWidgets('25. 음성 반복 종료 후 알림 확인 버튼 정상 작동', (tester) async {
    await prepareDialogTest(tester);

    try {
      api.pages.add(polling_test.page([polling_test.event(11)], 11));

      await startPollingForTest(tester);

      final unlockFuture = controller.unlockSound();

      await tester.pump();

      expect(await unlockFuture, isTrue);

      await tester.pump();

      for (int slot = 1; slot <= 3; slot++) {
        final delay = controller.getDelayUntilSlot(slot);

        expect(delay, isNotNull);

        await tester.pump(delay!);

        await tester.pump();
      }

      expect(controller.playCount, 4);

      expect(controller.isRepeatScheduleCompleted, isTrue);

      expect(find.text('음성 알림 반복 종료'), findsOneWidget);

      final buttonFinder = find.byType(ElevatedButton);

      await tester.ensureVisible(buttonFinder);

      await tester.pump();

      await tester.tap(buttonFinder);

      await tester.pump();

      await tester.pump();

      expect(controller.currentEvent, isNull);

      expect(controller.pendingEventCount, 0);

      expect(controller.isRepeatTimerActive, isFalse);

      expect(find.byType(Dialog), findsNothing);

      await tester.pump(const Duration(seconds: 120));

      expect(soundService.playCalls.length, 4);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();
      await tester.pump();
    }
  });

  // ==========================================
  // 153-15-5-5-9-7-4단계:
  // E. 확인 처리 중 상태 및 중복 클릭 보호
  // ==========================================

  testWidgets('26. 알림 확인 처리 중 상태 문구 및 로딩 표시', (tester) async {
    await prepareDialogTest(tester, useControlledAcknowledge: true);

    final controlledService =
        pollingService as ControlledAcknowledgePollingService;

    final pending = Completer<bool>();

    try {
      api.pages.add(polling_test.page([polling_test.event(11)], 11));

      await startPollingForTest(tester);

      controlledService.pendingAcknowledge = pending;

      final buttonFinder = find.byType(ElevatedButton);

      await tester.ensureVisible(buttonFinder);

      await tester.pump();

      await tester.tap(buttonFinder);

      await tester.pump();

      expect(controller.isAcknowledging, isTrue);

      expect(controller.currentEvent?.id, 11);

      expect(controller.pendingEventCount, 1);

      expect(find.text('알림 확인 중입니다...'), findsOneWidget);

      expect(find.text('확인 처리 중...'), findsOneWidget);

      expect(find.byType(CircularProgressIndicator), findsNWidgets(2));

      expect(find.byType(Dialog), findsOneWidget);

      expect(controlledService.acknowledgeCalls, [11]);

      controlledService.pendingAcknowledge = null;

      pending.complete(true);

      await tester.pump();

      await tester.pump();

      expect(controller.isAcknowledging, isFalse);

      expect(controller.currentEvent, isNull);

      expect(find.byType(Dialog), findsNothing);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();

      if (!pending.isCompleted) {
        pending.complete(false);
      }

      await tester.pump();
    }
  });

  testWidgets('27. 알림 확인 처리 중 버튼 비활성화', (tester) async {
    await prepareDialogTest(tester, useControlledAcknowledge: true);

    final controlledService =
        pollingService as ControlledAcknowledgePollingService;

    final pending = Completer<bool>();

    try {
      api.pages.add(polling_test.page([polling_test.event(11)], 11));

      await startPollingForTest(tester);

      controlledService.pendingAcknowledge = pending;

      final buttonFinder = find.byType(ElevatedButton);

      await tester.ensureVisible(buttonFinder);

      await tester.pump();

      final enabledButton = tester.widget<ElevatedButton>(buttonFinder);

      expect(enabledButton.onPressed, isNotNull);

      await tester.tap(buttonFinder);

      await tester.pump();

      expect(controller.isAcknowledging, isTrue);

      expect(controller.canAcknowledgeCurrentEvent, isFalse);

      final disabledButton = tester.widget<ElevatedButton>(buttonFinder);

      expect(disabledButton.onPressed, isNull);

      expect(
        disabledButton.style?.backgroundColor?.resolve({WidgetState.disabled}),
        const Color(0xFFD5D5D5),
      );

      expect(
        disabledButton.style?.foregroundColor?.resolve({WidgetState.disabled}),
        const Color(0xFF777777),
      );

      expect(find.text('확인 처리 중...'), findsOneWidget);

      expect(controlledService.acknowledgeCalls, [11]);

      controlledService.pendingAcknowledge = null;

      pending.complete(true);

      await tester.pump();

      await tester.pump();

      expect(controller.isAcknowledging, isFalse);

      expect(find.byType(Dialog), findsNothing);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();

      if (!pending.isCompleted) {
        pending.complete(false);
      }

      await tester.pump();
    }
  });

  testWidgets('28. 확인 버튼 연속 클릭 시 중복 처리 및 다음 알림 제거 방지', (tester) async {
    await prepareDialogTest(tester, useControlledAcknowledge: true);

    final controlledService =
        pollingService as ControlledAcknowledgePollingService;

    final pending = Completer<bool>();

    try {
      api.pages.add(
        polling_test.page([
          polling_test.event(11),
          polling_test.event(12, payment: true),
        ], 12),
      );

      await startPollingForTest(tester);

      controlledService.pendingAcknowledge = pending;

      final buttonFinder = find.byType(ElevatedButton);

      await tester.ensureVisible(buttonFinder);

      await tester.pump();

      // 화면 갱신 전 빠른 연속 클릭
      await tester.tap(buttonFinder);
      await tester.tap(buttonFinder);
      await tester.tap(buttonFinder);

      await tester.pump();

      expect(controller.isAcknowledging, isTrue);

      expect(controlledService.acknowledgeCalls, [11]);

      expect(controller.currentEvent?.id, 11);

      expect(controller.pendingEventCount, 2);

      expect(controller.remainingEventCount, 1);

      expect(pollingService.pendingEvents.map((e) => e.id), [11, 12]);

      final disabledButton = tester.widget<ElevatedButton>(buttonFinder);

      expect(disabledButton.onPressed, isNull);

      // 화면 갱신 후 비활성화 버튼 연속 클릭
      await tester.ensureVisible(buttonFinder);

      await tester.pump();

      await tester.tap(buttonFinder);
      await tester.tap(buttonFinder);

      await tester.pump();

      expect(controlledService.acknowledgeCalls, [11]);

      expect(controller.pendingEventCount, 2);

      controlledService.pendingAcknowledge = null;

      pending.complete(true);

      await tester.pump();

      await tester.pump();

      // 첫 번째 알림만 제거되어야 함
      expect(controller.isAcknowledging, isFalse);

      expect(controller.currentEvent?.id, 12);

      expect(controller.pendingEventCount, 1);

      expect(controller.remainingEventCount, 0);

      expect(pollingService.pendingEvents.map((e) => e.id), [12]);

      expect(controlledService.acknowledgeCalls, [11]);

      expect(find.text('입금 확인 요청이 들어왔습니다!'), findsOneWidget);

      expect(find.text('알림 확인'), findsOneWidget);

      final nextButton = tester.widget<ElevatedButton>(buttonFinder);

      expect(nextButton.onPressed, isNotNull);

      expect(find.byType(Dialog), findsOneWidget);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();

      if (!pending.isCompleted) {
        pending.complete(false);
      }

      await tester.pump();
    }
  });

  // ==========================================
  // 153-15-5-5-9-7-6단계:
  // F. 확인 실패 및 오류 표시·재시도 검증
  // ==========================================

  testWidgets('29. 알림 확인 실패 시 오류 메시지 표시', (tester) async {
    await prepareDialogTest(tester, useControlledAcknowledge: true);

    final controlledService =
        pollingService as ControlledAcknowledgePollingService;

    try {
      api.pages.add(polling_test.page([polling_test.event(11)], 11));

      await startPollingForTest(tester);

      controlledService.forceAcknowledgeFailure = true;

      final buttonFinder = find.byType(ElevatedButton);

      await tester.ensureVisible(buttonFinder);
      await tester.pump();

      await tester.tap(buttonFinder);
      await tester.pump();
      await tester.pump();

      expect(controller.isAcknowledging, isFalse);

      expect(controller.lastAcknowledgeError, '알림 확인에 실패했습니다. 다시 시도해주세요.');

      expect(find.text('알림 확인에 실패했습니다. 다시 시도해주세요.'), findsOneWidget);

      expect(find.byIcon(Icons.error_outline), findsOneWidget);

      expect(find.text('확인 처리 중...'), findsNothing);

      expect(find.byType(CircularProgressIndicator), findsNothing);

      expect(controlledService.acknowledgeCalls, [11]);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();
      await tester.pump();
    }
  });

  testWidgets('30. 알림 확인 실패 시 현재 알림 및 주문 정보 유지', (tester) async {
    await prepareDialogTest(tester, useControlledAcknowledge: true);

    final controlledService =
        pollingService as ControlledAcknowledgePollingService;

    try {
      api.pages.add(
        polling_test.page([
          polling_test.event(11),
          polling_test.event(12, payment: true),
        ], 12),
      );

      await startPollingForTest(tester);

      final firstDisplayedAt = controller.firstDisplayedAt;

      controlledService.forceAcknowledgeFailure = true;

      final buttonFinder = find.byType(ElevatedButton);

      await tester.ensureVisible(buttonFinder);
      await tester.pump();

      await tester.tap(buttonFinder);
      await tester.pump();
      await tester.pump();

      expect(controller.currentEvent?.id, 11);

      expect(controller.trackedEventId, 11);

      expect(controller.firstDisplayedAt, firstDisplayedAt);

      expect(controller.pendingEventCount, 2);

      expect(controller.remainingEventCount, 1);

      expect(pollingService.pendingEvents.map((e) => e.id), [11, 12]);

      expect(controller.canShowNotification, isTrue);

      expect(find.byType(Dialog), findsOneWidget);

      expect(find.text('새로운 주문이 들어왔습니다!'), findsOneWidget);

      expect(find.text('#111'), findsOneWidget);

      expect(find.text('테스트 고객'), findsOneWidget);

      expect(find.text('10,000원'), findsOneWidget);

      expect(find.text('추가 대기 중인 알림 1건', findRichText: true), findsOneWidget);

      expect(find.text('입금 확인 요청이 들어왔습니다!'), findsNothing);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();
      await tester.pump();
    }
  });

  testWidgets('31. 확인 처리 예외 발생 후 오류 표시 및 버튼 재활성화', (tester) async {
    await prepareDialogTest(tester, useControlledAcknowledge: true);

    final controlledService =
        pollingService as ControlledAcknowledgePollingService;

    try {
      api.pages.add(polling_test.page([polling_test.event(11)], 11));

      await startPollingForTest(tester);

      controlledService.acknowledgeError = StateError('테스트용 확인 처리 예외');

      final buttonFinder = find.byType(ElevatedButton);

      await tester.ensureVisible(buttonFinder);
      await tester.pump();

      await tester.tap(buttonFinder);
      await tester.pump();
      await tester.pump();

      expect(controller.isAcknowledging, isFalse);

      expect(controller.canAcknowledgeCurrentEvent, isTrue);

      expect(controller.currentEvent?.id, 11);

      expect(controller.pendingEventCount, 1);

      expect(controller.lastAcknowledgeError, '알림 확인 중 오류가 발생했습니다. 다시 시도해주세요.');

      expect(find.text('알림 확인 중 오류가 발생했습니다. 다시 시도해주세요.'), findsOneWidget);

      expect(find.text('테스트용 확인 처리 예외'), findsNothing);

      expect(find.text('알림 확인'), findsOneWidget);

      final button = tester.widget<ElevatedButton>(buttonFinder);

      expect(button.onPressed, isNotNull);

      expect(
        button.style?.backgroundColor?.resolve({}),
        const Color(0xFF244C3A),
      );

      expect(controlledService.acknowledgeCalls, [11]);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();
      await tester.pump();
    }
  });

  testWidgets('32. 확인 실패 후 재시도 성공 및 오류 메시지 제거', (tester) async {
    await prepareDialogTest(tester, useControlledAcknowledge: true);

    final controlledService =
        pollingService as ControlledAcknowledgePollingService;

    final pending = Completer<bool>();

    try {
      api.pages.add(polling_test.page([polling_test.event(11)], 11));

      await startPollingForTest(tester);

      controlledService.forceAcknowledgeFailure = true;

      final buttonFinder = find.byType(ElevatedButton);

      await tester.ensureVisible(buttonFinder);
      await tester.pump();

      await tester.tap(buttonFinder);
      await tester.pump();
      await tester.pump();

      expect(controller.lastAcknowledgeError, isNotNull);

      expect(controller.currentEvent?.id, 11);

      expect(controller.canAcknowledgeCurrentEvent, isTrue);

      // 재시도 시 정상 처리 허용
      controlledService.forceAcknowledgeFailure = false;

      // 재시도 진행 상태 확인을 위해 완료 지연
      controlledService.pendingAcknowledge = pending;

      await tester.ensureVisible(buttonFinder);
      await tester.pump();

      await tester.tap(buttonFinder);
      await tester.pump();

      expect(controller.isAcknowledging, isTrue);

      expect(controller.lastAcknowledgeError, isNull);

      expect(find.text('알림 확인에 실패했습니다. 다시 시도해주세요.'), findsNothing);

      expect(find.text('확인 처리 중...'), findsOneWidget);

      expect(controlledService.acknowledgeCalls, [11, 11]);

      controlledService.pendingAcknowledge = null;

      pending.complete(true);

      await tester.pump();
      await tester.pump();

      expect(controller.isAcknowledging, isFalse);

      expect(controller.lastAcknowledgeError, isNull);

      expect(controller.currentEvent, isNull);

      expect(controller.pendingEventCount, 0);

      expect(pollingService.pendingEvents, isEmpty);

      expect(find.byType(Dialog), findsNothing);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();

      if (!pending.isCompleted) {
        pending.complete(false);
      }

      await tester.pump();
    }
  });

  testWidgets('33. 반복 확인 실패 및 재시도 과정에서 다음 알림 보호', (tester) async {
    await prepareDialogTest(tester, useControlledAcknowledge: true);

    final controlledService =
        pollingService as ControlledAcknowledgePollingService;

    try {
      api.pages.add(
        polling_test.page([
          polling_test.event(11),
          polling_test.event(12, payment: true),
          polling_test.event(13),
        ], 13),
      );

      await startPollingForTest(tester);

      controlledService.forceAcknowledgeFailure = true;

      final buttonFinder = find.byType(ElevatedButton);

      // 첫 번째 알림 확인을 3회 실패시킴
      for (int attempt = 1; attempt <= 3; attempt++) {
        await tester.ensureVisible(buttonFinder);
        await tester.pump();

        await tester.tap(buttonFinder);
        await tester.pump();
        await tester.pump();

        expect(controller.currentEvent?.id, 11);

        expect(controller.pendingEventCount, 3);

        expect(controller.remainingEventCount, 2);

        expect(controller.isAcknowledging, isFalse);

        expect(controller.canAcknowledgeCurrentEvent, isTrue);

        expect(pollingService.pendingEvents.map((e) => e.id), [11, 12, 13]);

        expect(
          controlledService.acknowledgeCalls,
          List<int>.filled(attempt, 11),
        );

        expect(find.text('알림 확인에 실패했습니다. 다시 시도해주세요.'), findsOneWidget);
      }

      // 네 번째 확인 요청은 정상 처리
      controlledService.forceAcknowledgeFailure = false;

      await tester.ensureVisible(buttonFinder);
      await tester.pump();

      await tester.tap(buttonFinder);
      await tester.pump();
      await tester.pump();

      expect(controller.currentEvent?.id, 12);

      expect(controller.pendingEventCount, 2);

      expect(controller.remainingEventCount, 1);

      expect(pollingService.pendingEvents.map((e) => e.id), [12, 13]);

      expect(controlledService.acknowledgeCalls, [11, 11, 11, 11]);

      expect(controller.lastAcknowledgeError, isNull);

      expect(find.byIcon(Icons.error_outline), findsNothing);

      expect(find.text('입금 확인 요청이 들어왔습니다!'), findsOneWidget);

      expect(find.text('알림 확인'), findsOneWidget);

      final nextButton = tester.widget<ElevatedButton>(buttonFinder);

      expect(nextButton.onPressed, isNotNull);

      expect(find.byType(Dialog), findsOneWidget);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();
      await tester.pump();
    }
  });

  // ==========================================
  // 153-15-5-5-9-8-1단계:
  // G. 반응형 화면 및 스크롤 보호 검증
  // ==========================================

  testWidgets('34. 일반 PC 화면에서 팝업 최대 너비 제한', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));

    addTearDown(() async {
      await tester.binding.setSurfaceSize(null);
    });

    await prepareDialogTest(tester);

    try {
      api.pages.add(polling_test.page([polling_test.event(11)], 11));

      await startPollingForTest(tester);

      expect(find.byType(Dialog), findsOneWidget);

      final scrollSize = tester.getSize(find.byType(SingleChildScrollView));

      expect(scrollSize.width, lessThanOrEqualTo(440.0));

      expect(scrollSize.width, greaterThan(0));

      final scrollRect = tester.getRect(find.byType(SingleChildScrollView));

      expect(scrollRect.center.dx, closeTo(720.0, 1.0));

      expect(find.text('새로운 주문이 들어왔습니다!'), findsOneWidget);

      expect(find.text('알림 확인'), findsOneWidget);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();
      await tester.pump();
    }
  });

  testWidgets('35. 좁은 웹 화면에서 신규 주문 팝업 정상 표시', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 640));

    addTearDown(() async {
      await tester.binding.setSurfaceSize(null);
    });

    await prepareDialogTest(tester);

    try {
      api.pages.add(polling_test.page([polling_test.event(11)], 11));

      await startPollingForTest(tester);

      expect(find.byType(Dialog), findsOneWidget);

      final scrollFinder = find.byType(SingleChildScrollView);

      final scrollRect = tester.getRect(scrollFinder);

      // 좌우 여백 12px씩 유지
      expect(scrollRect.width, lessThanOrEqualTo(336.0));

      expect(scrollRect.left, greaterThanOrEqualTo(12.0));

      expect(scrollRect.right, lessThanOrEqualTo(348.0));

      expect(find.text('새로운 주문이 들어왔습니다!'), findsOneWidget);

      expect(find.text('#111'), findsOneWidget);

      expect(find.text('10,000원'), findsOneWidget);

      final buttonFinder = find.byType(ElevatedButton);

      await tester.ensureVisible(buttonFinder);
      await tester.pump();

      expect(buttonFinder.hitTestable(), findsOneWidget);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();
      await tester.pump();
    }
  });

  testWidgets('36. 낮은 화면에서 입금 요청 팝업 스크롤 및 확인', (tester) async {
    await tester.binding.setSurfaceSize(const Size(640, 480));

    addTearDown(() async {
      await tester.binding.setSurfaceSize(null);
    });

    await prepareDialogTest(tester);

    try {
      api.pages.add(
        polling_test.page([polling_test.event(11, payment: true)], 11),
      );

      await startPollingForTest(tester);

      expect(find.byType(Dialog), findsOneWidget);

      final scrollFinder = find.byType(SingleChildScrollView);

      final scrollRect = tester.getRect(scrollFinder);

      // 상하 여백 12px씩 유지
      expect(scrollRect.height, lessThanOrEqualTo(456.0));

      final scrollableFinder = find.descendant(
        of: scrollFinder,
        matching: find.byType(Scrollable),
      );

      final scrollableState = tester.state<ScrollableState>(scrollableFinder);

      expect(scrollableState.position.maxScrollExtent, greaterThan(0));

      expect(find.text('실제 입금 내역을 확인해주세요.'), findsOneWidget);

      final buttonFinder = find.byType(ElevatedButton);

      await tester.ensureVisible(buttonFinder);
      await tester.pump();

      expect(scrollableState.position.pixels, greaterThan(0));

      expect(buttonFinder.hitTestable(), findsOneWidget);

      await tester.tap(buttonFinder);
      await tester.pump();
      await tester.pump();

      expect(controller.currentEvent, isNull);

      expect(controller.pendingEventCount, 0);

      expect(find.byType(Dialog), findsNothing);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();
      await tester.pump();
    }
  });

  testWidgets('37. 좁고 낮은 화면에서 긴 고객명 및 큰 주문금액 보호', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 480));

    addTearDown(() async {
      await tester.binding.setSurfaceSize(null);
    });

    await prepareDialogTest(tester);

    try {
      const longCustomerName = '젊은할미반찬가게테스트용긴고객이름입니다';

      api.pages.add(
        polling_test.page([
          AdminNotificationEvent(
            id: 11,
            orderId: 123456789,
            eventType: AdminNotificationEventType.paymentRequest,
            customerName: longCustomerName,
            totalPrice: 123456789,
            createdAt: DateTime(2026, 12, 22, 10, 30),
          ),
        ], 11),
      );

      await startPollingForTest(tester);

      expect(find.byType(Dialog), findsOneWidget);

      expect(find.text(longCustomerName), findsOneWidget);

      expect(find.text('#123456789'), findsOneWidget);

      expect(find.text('123,456,789원'), findsOneWidget);

      expect(find.text('2026.12.22 10:30:00'), findsOneWidget);

      final buttonFinder = find.byType(ElevatedButton);

      await tester.ensureVisible(buttonFinder);
      await tester.pump();

      expect(buttonFinder.hitTestable(), findsOneWidget);

      expect(tester.takeException(), isNull);

      await tester.tap(buttonFinder);
      await tester.pump();
      await tester.pump();

      expect(controller.currentEvent, isNull);

      expect(find.byType(Dialog), findsNothing);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();
      await tester.pump();
    }
  });

  testWidgets('38. 팝업 표시 중 화면 크기 변경 시 알림 및 대기열 유지', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));

    addTearDown(() async {
      await tester.binding.setSurfaceSize(null);
    });

    await prepareDialogTest(tester);

    try {
      api.pages.add(
        polling_test.page([
          polling_test.event(11),
          polling_test.event(12, payment: true),
        ], 12),
      );

      await startPollingForTest(tester);

      final firstDisplayedAt = controller.firstDisplayedAt;

      final unlockFuture = controller.unlockSound();

      await tester.pump();

      expect(await unlockFuture, isTrue);

      await tester.pump();

      expect(controller.playCount, 1);

      final screenSizes = [
        const Size(640, 480),
        const Size(360, 640),
        const Size(320, 480),
        const Size(1440, 900),
      ];

      for (final size in screenSizes) {
        await tester.binding.setSurfaceSize(size);
        await tester.pump();

        expect(controller.currentEvent?.id, 11);

        expect(controller.trackedEventId, 11);

        expect(controller.firstDisplayedAt, firstDisplayedAt);

        expect(controller.pendingEventCount, 2);

        expect(controller.remainingEventCount, 1);

        expect(controller.playCount, 1);

        expect(soundService.playCalls.length, 1);

        expect(pollingService.pendingEvents.map((e) => e.id), [11, 12]);

        expect(find.byType(Dialog), findsOneWidget);

        expect(find.text('추가 대기 중인 알림 1건', findRichText: true), findsOneWidget);

        expect(tester.takeException(), isNull);
      }

      final buttonFinder = find.byType(ElevatedButton);

      await tester.ensureVisible(buttonFinder);
      await tester.pump();

      await tester.tap(buttonFinder);
      await tester.pump();
      await tester.pump();

      expect(controller.currentEvent?.id, 12);

      expect(controller.pendingEventCount, 1);

      expect(find.text('입금 확인 요청이 들어왔습니다!'), findsOneWidget);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();
      await tester.pump();
    }
  });

  // ==========================================
  // 153-15-5-5-9-9-1단계:
  // H. 통신 장애 및 로그아웃 세션 보호
  // ==========================================

  testWidgets('39. 통신 장애 발생 시 팝업 숨김 및 음성 중단', (tester) async {
    await prepareDialogTest(tester);

    try {
      api.pages.add(
        polling_test.page([
          polling_test.event(11),
          polling_test.event(12, payment: true),
        ], 12),
      );

      await startPollingForTest(tester);

      final unlockFuture = controller.unlockSound();

      await tester.pump();

      expect(await unlockFuture, isTrue);

      await tester.pump();

      expect(controller.currentEvent?.id, 11);
      expect(controller.playCount, 1);
      expect(controller.isRepeatTimerActive, isTrue);
      expect(find.byType(Dialog), findsOneWidget);

      final firstDisplayedAt = controller.firstDisplayedAt;

      final stopCallsBefore = soundService.stopCalls;

      // 일시적인 네트워크 장애 발생
      api.eventsError = const AdminNotificationException(
        type: AdminNotificationErrorType.network,
        message: '테스트용 네트워크 장애',
      );

      await tester.pump(const Duration(seconds: 3));

      await tester.pump();

      expect(controller.pollingStatus, AdminNotificationPollingStatus.retrying);

      expect(controller.currentEvent, isNull);
      expect(controller.canShowNotification, isFalse);
      expect(controller.pendingEventCount, 0);

      expect(controller.trackedEventId, 11);

      expect(controller.firstDisplayedAt, firstDisplayedAt);

      expect(controller.playCount, 1);

      expect(controller.isRepeatTimerActive, isFalse);

      expect(soundService.stopCalls, greaterThan(stopCallsBefore));

      expect(pollingService.lastEventId, 12);

      expect(find.byType(Dialog), findsNothing);

      expect(find.text('테스트 고객'), findsNothing);

      expect(find.byType(ElevatedButton), findsNothing);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();
      await tester.pump();
    }
  });

  testWidgets('40. 통신 복구 후 동일 알림 및 대기열 복원', (tester) async {
    await prepareDialogTest(tester);

    try {
      api.pages.add(
        polling_test.page([
          polling_test.event(11),
          polling_test.event(12, payment: true),
        ], 12),
      );

      await startPollingForTest(tester);

      final unlockFuture = controller.unlockSound();

      await tester.pump();

      expect(await unlockFuture, isTrue);

      await tester.pump();

      final firstDisplayedAt = controller.firstDisplayedAt;

      expect(controller.playCount, 1);

      api.eventsError = const AdminNotificationException(
        type: AdminNotificationErrorType.timeout,
        message: '테스트용 응답 시간 초과',
      );

      await tester.pump(const Duration(seconds: 3));

      await tester.pump();

      expect(controller.pollingStatus, AdminNotificationPollingStatus.retrying);

      expect(find.byType(Dialog), findsNothing);

      // 통신 정상 복구
      api.eventsError = null;

      await tester.pump(const Duration(seconds: 3));

      await tester.pump();

      expect(controller.pollingStatus, AdminNotificationPollingStatus.polling);

      expect(controller.currentEvent?.id, 11);
      expect(controller.trackedEventId, 11);

      expect(controller.firstDisplayedAt, firstDisplayedAt);

      expect(controller.pendingEventCount, 2);
      expect(controller.remainingEventCount, 1);

      expect(pollingService.pendingEvents.map((e) => e.id), [11, 12]);

      expect(controller.playCount, 1);
      expect(soundService.playCalls.length, 1);

      expect(controller.isRepeatTimerActive, isTrue);

      expect(find.byType(Dialog), findsOneWidget);

      expect(find.text('새로운 주문이 들어왔습니다!'), findsOneWidget);

      expect(find.text('추가 대기 중인 알림 1건', findRichText: true), findsOneWidget);

      // 복구 후 최초 기준 시간의 30초 슬롯 유지
      final delay = controller.getDelayUntilSlot(1);

      expect(delay, isNotNull);

      await tester.pump(delay!);
      await tester.pump();

      expect(controller.playCount, 2);

      expect(find.text('음성 알림 활성화 · 2/4회 재생'), findsOneWidget);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();
      await tester.pump();
    }
  });

  testWidgets('41. 로그아웃 일시정지 시 팝업 숨김 및 음성 보호', (tester) async {
    await prepareDialogTest(tester);

    try {
      api.pages.add(
        polling_test.page([
          polling_test.event(11),
          polling_test.event(12, payment: true),
        ], 12),
      );

      await startPollingForTest(tester);

      final unlockFuture = controller.unlockSound();

      await tester.pump();

      expect(await unlockFuture, isTrue);

      await tester.pump();

      final firstDisplayedAt = controller.firstDisplayedAt;

      final stopCallsBefore = soundService.stopCalls;

      expect(controller.playCount, 1);
      expect(find.byType(Dialog), findsOneWidget);

      // 로그아웃 처리 시작
      pollingService.pause();

      await tester.pump();

      expect(controller.pollingStatus, AdminNotificationPollingStatus.paused);

      expect(controller.currentEvent, isNull);
      expect(controller.canShowNotification, isFalse);
      expect(controller.pendingEventCount, 0);

      expect(controller.canAcknowledgeCurrentEvent, isFalse);

      expect(controller.trackedEventId, 11);

      expect(controller.firstDisplayedAt, firstDisplayedAt);

      expect(controller.playCount, 1);

      expect(controller.isRepeatTimerActive, isFalse);

      expect(soundService.stopCalls, greaterThan(stopCallsBefore));

      expect(pollingService.lastEventId, 12);
      expect(pollingService.hasBaseline, isTrue);

      expect(find.byType(Dialog), findsNothing);

      await tester.pump(const Duration(seconds: 30));

      expect(soundService.playCalls.length, 1);

      expect(find.byType(Dialog), findsNothing);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();
      await tester.pump();
    }
  });

  testWidgets('42. 로그아웃 실패 후 동일 세션 및 팝업 복구', (tester) async {
    await prepareDialogTest(tester);

    try {
      api.pages.add(
        polling_test.page([
          polling_test.event(11),
          polling_test.event(12, payment: true),
        ], 12),
      );

      await startPollingForTest(tester);

      final unlockFuture = controller.unlockSound();

      await tester.pump();

      expect(await unlockFuture, isTrue);

      await tester.pump();

      final firstDisplayedAt = controller.firstDisplayedAt;

      expect(controller.playCount, 1);

      pollingService.pause();

      await tester.pump();

      expect(find.byType(Dialog), findsNothing);

      await tester.pump(const Duration(seconds: 5));

      // 로그아웃 실패 후 기존 관리자 세션 복구
      final resumeFuture = pollingService.resume(
        memberId: polling_test.memberId,
        token: polling_test.token,
      );

      await tester.pump();

      expect(await resumeFuture, isTrue);

      // 정상 Polling 상태까지 제한적으로 대기
      for (int i = 0; i < 50; i++) {
        if (controller.pollingStatus !=
            AdminNotificationPollingStatus.initializing) {
          break;
        }

        await tester.pump(const Duration(milliseconds: 100));
      }

      await tester.pump();

      expect(controller.pollingStatus, AdminNotificationPollingStatus.polling);

      expect(controller.currentEvent?.id, 11);
      expect(controller.trackedEventId, 11);

      expect(controller.firstDisplayedAt, firstDisplayedAt);

      expect(controller.pendingEventCount, 2);
      expect(controller.remainingEventCount, 1);

      expect(pollingService.pendingEvents.map((e) => e.id), [11, 12]);

      expect(api.baselineCalls, 1);

      expect(controller.playCount, 1);
      expect(soundService.playCalls.length, 1);
      expect(controller.isSoundUnlocked, isTrue);

      expect(controller.isRepeatTimerActive, isTrue);

      expect(find.byType(Dialog), findsOneWidget);

      expect(find.text('새로운 주문이 들어왔습니다!'), findsOneWidget);

      final buttonFinder = find.byType(ElevatedButton);

      await tester.ensureVisible(buttonFinder);
      await tester.pump();

      await tester.tap(buttonFinder);
      await tester.pump();
      await tester.pump();

      expect(controller.currentEvent?.id, 12);
      expect(controller.pendingEventCount, 1);

      expect(find.text('입금 확인 요청이 들어왔습니다!'), findsOneWidget);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();
      await tester.pump();
    }
  });

  // ==========================================
  // 153-15-5-5-9-9-3단계:
  // I. 인증 종료 및 관리자 권한 보호
  // ==========================================

  testWidgets('43. 로그아웃 완료 시 팝업 및 알림 상태 초기화', (tester) async {
    await prepareDialogTest(tester);

    try {
      api.pages.add(
        polling_test.page([
          polling_test.event(11),
          polling_test.event(12, payment: true),
        ], 12),
      );

      await startPollingForTest(tester);

      final unlockFuture = controller.unlockSound();

      await tester.pump();

      expect(await unlockFuture, isTrue);

      await tester.pump();

      expect(controller.currentEvent?.id, 11);
      expect(controller.pendingEventCount, 2);
      expect(controller.playCount, 1);
      expect(controller.isSoundUnlocked, isTrue);

      expect(find.byType(Dialog), findsOneWidget);

      // 로그아웃 처리 시작
      pollingService.pause();

      await tester.pump();

      expect(find.byType(Dialog), findsNothing);

      // 로그아웃 완료
      pollingService.stop();

      await tester.pump();

      expect(controller.pollingStatus, AdminNotificationPollingStatus.stopped);

      expect(controller.currentEvent, isNull);
      expect(controller.trackedEventId, isNull);
      expect(controller.firstDisplayedAt, isNull);

      expect(controller.pendingEventCount, 0);
      expect(controller.remainingEventCount, 0);
      expect(controller.playCount, 0);

      expect(controller.isSoundUnlocked, isFalse);
      expect(controller.isRepeatTimerActive, isFalse);
      expect(controller.canShowNotification, isFalse);

      expect(controller.canAcknowledgeCurrentEvent, isFalse);

      expect(pollingService.pendingEvents, isEmpty);
      expect(pollingService.hasBaseline, isFalse);

      expect(find.byType(Dialog), findsNothing);
      expect(find.text('테스트 고객'), findsNothing);
      expect(find.byType(ElevatedButton), findsNothing);

      // 기존 알림의 예약 음성이 재생되지 않아야 함
      await tester.pump(const Duration(seconds: 120));

      expect(soundService.playCalls.length, 1);
      expect(find.byType(Dialog), findsNothing);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();
      await tester.pump();
    }
  });

  testWidgets('44. 서버 인증 만료 응답 시 기존 알림 제거', (tester) async {
    await prepareDialogTest(tester);

    try {
      api.pages.add(
        polling_test.page([
          polling_test.event(11),
          polling_test.event(12, payment: true),
        ], 12),
      );

      await startPollingForTest(tester);

      final unlockFuture = controller.unlockSound();

      await tester.pump();

      expect(await unlockFuture, isTrue);

      await tester.pump();

      expect(controller.playCount, 1);
      expect(find.byType(Dialog), findsOneWidget);

      final stopCallsBefore = soundService.stopCalls;

      // 서버 인증 만료 응답 재현
      api.eventsError = const AdminNotificationException(
        type: AdminNotificationErrorType.unauthorized,
        message: '테스트용 인증 만료',
      );

      await tester.pump(const Duration(seconds: 3));

      await tester.pump();

      expect(
        controller.pollingStatus,
        AdminNotificationPollingStatus.unauthorized,
      );

      expect(controller.currentEvent, isNull);
      expect(controller.trackedEventId, isNull);
      expect(controller.firstDisplayedAt, isNull);

      expect(controller.pendingEventCount, 0);
      expect(controller.playCount, 0);

      expect(controller.isSoundUnlocked, isFalse);
      expect(controller.isRepeatTimerActive, isFalse);
      expect(controller.canShowNotification, isFalse);
      expect(controller.canUnlockSound, isFalse);

      expect(pollingService.pendingEvents, isEmpty);
      expect(pollingService.hasBaseline, isFalse);

      expect(soundService.stopCalls, greaterThan(stopCallsBefore));

      expect(find.byType(Dialog), findsNothing);
      expect(find.text('테스트 고객'), findsNothing);

      await tester.pump(const Duration(seconds: 120));

      expect(soundService.playCalls.length, 1);
      expect(find.byType(Dialog), findsNothing);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();
      await tester.pump();
    }
  });

  testWidgets('45. 서버 관리자 권한 거부 응답 시 알림 제거', (tester) async {
    await prepareDialogTest(tester);

    try {
      api.pages.add(
        polling_test.page([
          polling_test.event(11, payment: true),
          polling_test.event(12),
        ], 12),
      );

      await startPollingForTest(tester);

      final unlockFuture = controller.unlockSound();

      await tester.pump();

      expect(await unlockFuture, isTrue);

      await tester.pump();

      expect(controller.currentEvent?.id, 11);
      expect(controller.playCount, 1);

      expect(find.text('입금 확인 요청이 들어왔습니다!'), findsOneWidget);

      final stopCallsBefore = soundService.stopCalls;

      // 서버 관리자 권한 거부 응답 재현
      api.eventsError = const AdminNotificationException(
        type: AdminNotificationErrorType.forbidden,
        message: '테스트용 관리자 권한 거부',
      );

      await tester.pump(const Duration(seconds: 3));

      await tester.pump();

      expect(
        controller.pollingStatus,
        AdminNotificationPollingStatus.forbidden,
      );

      expect(controller.currentEvent, isNull);
      expect(controller.trackedEventId, isNull);
      expect(controller.firstDisplayedAt, isNull);

      expect(controller.pendingEventCount, 0);
      expect(controller.playCount, 0);

      expect(controller.isSoundUnlocked, isFalse);
      expect(controller.isRepeatTimerActive, isFalse);
      expect(controller.canShowNotification, isFalse);

      expect(controller.canAcknowledgeCurrentEvent, isFalse);

      expect(soundService.stopCalls, greaterThan(stopCallsBefore));

      expect(pollingService.pendingEvents, isEmpty);
      expect(pollingService.hasBaseline, isFalse);

      expect(find.byType(Dialog), findsNothing);

      expect(find.text('실제 입금 내역을 확인해주세요.'), findsNothing);

      await tester.pump(const Duration(seconds: 120));

      expect(soundService.playCalls.length, 1);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();
      await tester.pump();
    }
  });

  testWidgets('46. 저장된 관리자 역할 변경 시 기존 팝업 제거', (tester) async {
    await prepareDialogTest(tester);

    try {
      api.pages.add(
        polling_test.page([
          polling_test.event(11),
          polling_test.event(12, payment: true),
        ], 12),
      );

      await startPollingForTest(tester);

      final unlockFuture = controller.unlockSound();

      await tester.pump();

      expect(await unlockFuture, isTrue);

      await tester.pump();

      expect(controller.currentEvent?.id, 11);
      expect(controller.pendingEventCount, 2);
      expect(controller.playCount, 1);

      expect(find.byType(Dialog), findsOneWidget);

      // 저장된 관리자 역할을 일반 고객으로 변경
      final prefs = await SharedPreferences.getInstance();

      await prefs.setString('member_role', 'USER');

      await tester.pump(const Duration(seconds: 3));

      await tester.pump();

      expect(controller.currentEvent, isNull);
      expect(controller.trackedEventId, isNull);
      expect(controller.firstDisplayedAt, isNull);

      expect(controller.pendingEventCount, 0);
      expect(controller.playCount, 0);

      expect(controller.isSoundUnlocked, isFalse);
      expect(controller.isRepeatTimerActive, isFalse);
      expect(controller.canShowNotification, isFalse);
      expect(controller.canUnlockSound, isFalse);

      expect(controller.canAcknowledgeCurrentEvent, isFalse);

      expect(pollingService.pendingEvents, isEmpty);
      expect(pollingService.hasBaseline, isFalse);

      expect(find.byType(Dialog), findsNothing);
      expect(find.text('테스트 고객'), findsNothing);
      expect(find.byType(ElevatedButton), findsNothing);

      await tester.pump(const Duration(seconds: 120));

      expect(soundService.playCalls.length, 1);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();
      await tester.pump();
    }
  });

  testWidgets('47. 저장된 계정 변경 시 이전 관리자 알림 제거', (tester) async {
    await prepareDialogTest(tester);

    try {
      api.pages.add(
        polling_test.page([
          polling_test.event(11),
          polling_test.event(12, payment: true),
        ], 12),
      );

      await startPollingForTest(tester);

      final unlockFuture = controller.unlockSound();

      await tester.pump();

      expect(await unlockFuture, isTrue);

      await tester.pump();

      expect(controller.currentEvent?.id, 11);
      expect(controller.pendingEventCount, 2);
      expect(controller.playCount, 1);

      expect(find.byType(Dialog), findsOneWidget);

      // 다른 계정으로 저장 정보가 변경된 상황
      final prefs = await SharedPreferences.getInstance();

      await prefs.setString('member_id', '999');

      await tester.pump(const Duration(seconds: 3));

      await tester.pump();

      expect(controller.currentEvent, isNull);
      expect(controller.trackedEventId, isNull);
      expect(controller.firstDisplayedAt, isNull);

      expect(controller.pendingEventCount, 0);
      expect(controller.remainingEventCount, 0);
      expect(controller.playCount, 0);

      expect(controller.isSoundUnlocked, isFalse);
      expect(controller.isRepeatTimerActive, isFalse);
      expect(controller.canShowNotification, isFalse);

      expect(controller.canAcknowledgeCurrentEvent, isFalse);

      expect(pollingService.pendingEvents, isEmpty);
      expect(pollingService.hasBaseline, isFalse);

      expect(find.byType(Dialog), findsNothing);
      expect(find.text('테스트 고객'), findsNothing);
      expect(find.byType(ElevatedButton), findsNothing);

      await tester.pump(const Duration(seconds: 120));

      expect(soundService.playCalls.length, 1);

      expect(find.byType(Dialog), findsNothing);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();
      await tester.pump();
    }
  });
}
