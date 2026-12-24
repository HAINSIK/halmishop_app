import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'dart:async';

import 'package:halmishop_app/widgets/admin_notification_host.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:halmishop_app/controllers/admin_notification_controller.dart';
import 'package:halmishop_app/services/admin_notification_polling_service.dart';
import 'package:halmishop_app/widgets/admin_notification_back_guard.dart';
import 'package:halmishop_app/models/admin_notification_model.dart';
import 'package:halmishop_app/services/admin_notification_service.dart';

// 153-15-5-6-4-2-6-1단계:
// 기존 관리자 알림 테스트 도우미 재사용
import 'admin_notification_controller_test.dart' as controller_test;
import 'admin_notification_polling_service_test.dart' as polling_test;

import 'package:flutter/gestures.dart';
import 'package:halmishop_app/widgets/admin_notification_dialog.dart';
import 'package:flutter/services.dart';

// ==========================================
// 153-15-5-6-4-2-5단계:
// 관리자 알림 전역 Host 자동화 테스트
//
// 기존 화면 및 입력값 유지
// 배경 클릭 및 스크롤 보호
// 키보드 및 뒤로가기 보호
// 음성 활성화 및 순차 알림
// 관리자 인증 및 세션 보호
// 플랫폼 및 생명주기 보호
// ==========================================

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // ==========================================
  // 153-15-5-6-4-2-6-1단계:
  // 전역 Host 공통 테스트 환경
  //
  // 기존 FakeApi 재사용
  // 기존 FakeSoundService 재사용
  // 실제 Controller 사용
  // 테스트별 독립 PollingService 사용
  // ==========================================

  late polling_test.FakeApi api;

  late AdminNotificationPollingService pollingService;

  late controller_test.FakeSoundService soundService;

  late AdminNotificationController controller;

  late GlobalKey<AdminNotificationHostState> hostKey;

  int controllerCreateCalls = 0;

  setUp(() {
    SharedPreferences.setMockInitialValues({
      'member_id': polling_test.memberId,
      'jwt_token': polling_test.token,
      'member_role': 'ADMIN',
    });
  });

  // 전역 Host 공통 준비 함수
  Future<void> prepareHostTest(
    WidgetTester tester, {
    required Widget home,
  }) async {
    api = polling_test.FakeApi();

    pollingService = polling_test.createService(api);

    soundService = controller_test.FakeSoundService();

    hostKey = GlobalKey<AdminNotificationHostState>();

    controllerCreateCalls = 0;

    // 테스트 종료 시 자원 정리
    addTearDown(() async {
      // Host 종료 및 Controller 자동 해제
      await tester.pumpWidget(const SizedBox.shrink());

      // 테스트용 PollingService는 별도 종료
      pollingService.dispose();

      await tester.pump();
    });

    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) {
          return AdminNotificationHost.forTesting(
            key: hostKey,
            isWeb: true,
            controllerFactory: () {
              controllerCreateCalls++;

              controller = AdminNotificationController(
                pollingService: pollingService,
                soundService: soundService,
                now: () => tester.binding.clock.now(),
              );

              return controller;
            },
            child: child ?? const SizedBox.shrink(),
          );
        },
        home: home,
      ),
    );

    await tester.pump();
  }

  // ==========================================
  // 153-15-5-6-4-3-1단계:
  // 전역 Host 테스트용 Polling 시작 공통 함수
  //
  // 관리자 인증 세션 연결
  // 최초 Baseline 조회 완료 대기
  // 정상 Polling 상태 확인
  // ==========================================

  Future<void> startPollingForTest(WidgetTester tester) async {
    final startFuture = pollingService.start(
      memberId: polling_test.memberId,
      token: polling_test.token,
    );

    await tester.pump();

    final started = await startFuture;

    expect(started, isTrue);

    // 최초 Baseline 조회 및 Polling 준비 대기
    for (
      int i = 0;
      i < 50 &&
          pollingService.status == AdminNotificationPollingStatus.initializing;
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    await tester.pump();

    // 정상 Polling 상태 확인
    expect(pollingService.status, AdminNotificationPollingStatus.polling);

    // 최초 Baseline 설정 완료 확인
    expect(pollingService.hasBaseline, isTrue);

    // Controller 중복 생성 방지
    expect(controllerCreateCalls, 1);
  }

  // ==========================================
  // 그룹 A: 전역 Host 기본 연결
  // ==========================================

  testWidgets('00. 비웹 환경에서 기존 화면 정상 표시', (tester) async {
    int controllerCreateCalls = 0;

    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) {
          return AdminNotificationHost.forTesting(
            isWeb: false,
            controllerFactory: () {
              controllerCreateCalls++;

              throw StateError('비웹 환경에서는 Controller를 생성하면 안 됩니다.');
            },
            child: child ?? const SizedBox.shrink(),
          );
        },
        home: const Scaffold(body: Center(child: Text('기존 할미샵 화면'))),
      ),
    );

    await tester.pump();

    // 기존 화면 정상 표시
    expect(find.text('기존 할미샵 화면'), findsOneWidget);

    // 비웹 환경 Controller 생성 차단
    expect(controllerCreateCalls, 0);

    // 관리자 웹 전용 음성 버튼 미표시
    expect(find.text('알림 음성 활성화'), findsNothing);
    expect(find.text('알림 음성 ON'), findsNothing);

    // ==========================================
    // 153-15-5-6-4-2-5-1단계:
    // 관리자 알림 전용 배경 차단막 미표시 검증
    //
    // Navigator 내부의 기본 ModalBarrier는 제외하고
    // 관리자 알림 Host의 전용 차단막만 검사
    // ==========================================

    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is ModalBarrier &&
            widget.color == const Color(0x66000000) &&
            !widget.dismissible,
      ),
      findsNothing,
    );

    // 예외 발생 여부 확인
    expect(tester.takeException(), isNull);

    // Host 종료
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();

    expect(tester.takeException(), isNull);
  });
  // ==========================================
  // 153-15-5-6-4-2-6-2단계:
  // 웹 Host 기본 연결 및 생명주기 검증
  // ==========================================

  testWidgets('01. 웹 환경 Host Controller 생성 및 종료 보호', (tester) async {
    await prepareHostTest(
      tester,
      home: const Scaffold(body: Center(child: Text('기존 관리자 작업 화면'))),
    );

    // 기존 화면 정상 표시
    expect(find.text('기존 관리자 작업 화면'), findsOneWidget);

    // 전역 Host 정상 연결
    expect(hostKey.currentState, isNotNull);

    // Controller 최초 1회 생성
    expect(controllerCreateCalls, 1);

    // Controller 정상 활성 상태
    expect(controller.isDisposed, isFalse);

    // Polling 자동 시작 방지
    expect(pollingService.status, AdminNotificationPollingStatus.stopped);

    // 관리자 알림 미표시
    expect(hostKey.currentState!.isNotificationVisible, isFalse);

    // 인증 및 Polling 시작 전 음성 버튼 미표시
    expect(find.text('알림 음성 활성화'), findsNothing);

    expect(find.text('알림 음성 ON'), findsNothing);

    // 관리자 알림 전용 배경 차단막 미표시
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is ModalBarrier &&
            widget.color == const Color(0x66000000) &&
            !widget.dismissible,
      ),
      findsNothing,
    );

    // 추가 프레임 처리 시 Controller 중복 생성 방지
    await tester.pump();
    await tester.pump();

    expect(controllerCreateCalls, 1);

    // Host 종료 전 예외 없음
    expect(tester.takeException(), isNull);

    // Host 종료
    await tester.pumpWidget(const SizedBox.shrink());

    await tester.pump();

    // Controller 정상 해제
    expect(controller.isDisposed, isTrue);

    // SoundService 정상 해제
    expect(soundService.disposed, isTrue);

    // SoundService 중복 해제 방지
    expect(soundService.disposeCalls, 1);

    // Host 정상 제거
    expect(hostKey.currentState, isNull);

    // 종료 후 예외 없음
    expect(tester.takeException(), isNull);
  });
  // ==========================================
  // 153-15-5-6-4-3-2단계:
  // 알림 발생 전 기존 관리자 입력값 유지 검증
  //
  // 기존 관리자 작업 화면 표시
  // 상품명 및 판매가격 입력
  // Polling 시작 및 Baseline 설정
  // 음성 활성화 버튼 표시
  // 기존 화면 및 입력값 유지
  // ==========================================

  testWidgets('02. Polling 시작 후 기존 관리자 입력값 유지', (tester) async {
    const productNameKey = ValueKey('product_name');
    const productPriceKey = ValueKey('product_price');

    await prepareHostTest(
      tester,
      home: Scaffold(
        appBar: AppBar(title: const Text('상품 수정 테스트')),
        body: const Padding(
          padding: EdgeInsets.all(16),
          child: Column(
            children: [
              TextField(
                key: productNameKey,
                decoration: InputDecoration(labelText: '상품명'),
              ),
              SizedBox(height: 16),
              TextField(
                key: productPriceKey,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: '판매가격'),
              ),
            ],
          ),
        ),
      ),
    );

    try {
      // 기존 관리자 작업 화면 확인
      expect(find.text('상품 수정 테스트'), findsOneWidget);

      // 기존 작업 내용 입력
      await tester.enterText(find.byKey(productNameKey), '젊은할미 고기장조림');

      await tester.enterText(find.byKey(productPriceKey), '10000');

      await tester.pump();

      // Polling 시작 전 입력값 확인
      expect(find.text('젊은할미 고기장조림'), findsOneWidget);

      expect(find.text('10000'), findsOneWidget);

      // 기존 입력 필드의 State 보관
      final productNameState = tester.state(find.byKey(productNameKey));

      final productPriceState = tester.state(find.byKey(productPriceKey));

      // 관리자 Polling 시작
      await startPollingForTest(tester);

      // 음성 활성화 버튼 정상 표시
      expect(find.text('알림 음성 활성화'), findsOneWidget);

      // 신규 알림이 없는 상태 확인
      expect(hostKey.currentState!.isNotificationVisible, isFalse);

      // 기존 작업 화면 유지
      expect(find.text('상품 수정 테스트'), findsOneWidget);

      // 기존 상품명 유지
      expect(find.text('젊은할미 고기장조림'), findsOneWidget);

      // 기존 판매가격 유지
      expect(find.text('10000'), findsOneWidget);

      // 기존 입력 필드 State 유지
      expect(tester.state(find.byKey(productNameKey)), same(productNameState));

      expect(
        tester.state(find.byKey(productPriceKey)),
        same(productPriceState),
      );

      // Controller 중복 생성 방지
      expect(controllerCreateCalls, 1);

      // 예외 발생 여부 확인
      expect(tester.takeException(), isNull);
    } finally {
      // 테스트 종료 시 Polling 타이머 정리
      pollingService.stop();

      await tester.pump();
    }
  });
  // ==========================================
  // 153-15-5-6-4-3-3단계:
  // 신규 주문 팝업 표시 중 기존 입력값 유지
  //
  // 관리자 상품 수정 작업
  // 신규 주문 이벤트 수신
  // 전역 알림 팝업 표시
  // 기존 입력값 및 State 유지
  // Controller 중복 생성 방지
  // ==========================================

  testWidgets('03. 신규 주문 팝업 표시 중 기존 관리자 입력값 유지', (tester) async {
    const productNameKey = ValueKey('product_name');
    const productPriceKey = ValueKey('product_price');

    await prepareHostTest(
      tester,
      home: Scaffold(
        appBar: AppBar(title: const Text('상품 수정 테스트')),
        body: const Padding(
          padding: EdgeInsets.all(16),
          child: Column(
            children: [
              TextField(
                key: productNameKey,
                decoration: InputDecoration(labelText: '상품명'),
              ),
              SizedBox(height: 16),
              TextField(
                key: productPriceKey,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: '판매가격'),
              ),
            ],
          ),
        ),
      ),
    );

    try {
      // 관리자 Polling 시작
      await startPollingForTest(tester);

      // 관리자 상품 수정 작업
      await tester.enterText(find.byKey(productNameKey), '젊은할미 돼지고기김치찜');

      await tester.enterText(find.byKey(productPriceKey), '15000');

      await tester.pump();

      // 기존 입력 필드 State 보관
      final productNameState = tester.state(find.byKey(productNameKey));

      final productPriceState = tester.state(find.byKey(productPriceKey));

      // 알림 발생 전 입력값 확인
      expect(find.text('젊은할미 돼지고기김치찜'), findsOneWidget);

      expect(find.text('15000'), findsOneWidget);

      expect(hostKey.currentState!.isNotificationVisible, isFalse);

      // ==========================================
      // 신규 주문 이벤트 수신
      // Baseline 이후 eventId 11 발생
      // ==========================================

      api.pages.add(polling_test.page([polling_test.event(11)], 11));

      // 다음 Polling 실행
      await tester.pump(const Duration(seconds: 3));

      await tester.pump();

      // 신규 주문 이벤트 정상 수신
      expect(controller.currentEvent?.id, 11);

      // 전역 관리자 알림 표시
      expect(hostKey.currentState!.isNotificationVisible, isTrue);

      expect(find.byType(AdminNotificationDialog), findsOneWidget);

      // 관리자 알림 전용 배경 차단막 표시
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is ModalBarrier &&
              widget.color == const Color(0x66000000) &&
              !widget.dismissible,
        ),
        findsOneWidget,
      );

      // 기존 관리자 작업 화면 유지
      expect(find.text('상품 수정 테스트'), findsOneWidget);

      // 기존 상품명 유지
      expect(find.text('젊은할미 돼지고기김치찜'), findsOneWidget);

      // 기존 판매가격 유지
      expect(find.text('15000'), findsOneWidget);

      // 기존 입력 필드 State 유지
      expect(tester.state(find.byKey(productNameKey)), same(productNameState));

      expect(
        tester.state(find.byKey(productPriceKey)),
        same(productPriceState),
      );

      // Controller 중복 생성 방지
      expect(controllerCreateCalls, 1);

      // 예외 발생 여부 확인
      expect(tester.takeException(), isNull);
    } finally {
      // 테스트 종료 시 Polling 타이머 정리
      pollingService.stop();

      await tester.pump();
    }
  });
  // ==========================================
  // 153-15-5-6-4-3-4단계:
  // 알림 확인 후 기존 입력값 및 작업 상태 유지
  //
  // 신규 주문 팝업 표시
  // 알림 확인 버튼 클릭
  // 팝업 및 배경 차단막 제거
  // 기존 입력값 및 State 유지
  // 기존 작업 이어서 수정 가능
  // ==========================================

  testWidgets('04. 알림 확인 후 기존 관리자 작업 정상 복귀', (tester) async {
    const productNameKey = ValueKey('product_name');
    const productPriceKey = ValueKey('product_price');

    await prepareHostTest(
      tester,
      home: Scaffold(
        appBar: AppBar(title: const Text('상품 수정 테스트')),
        body: const Padding(
          padding: EdgeInsets.all(16),
          child: Column(
            children: [
              TextField(
                key: productNameKey,
                decoration: InputDecoration(labelText: '상품명'),
              ),
              SizedBox(height: 16),
              TextField(
                key: productPriceKey,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: '판매가격'),
              ),
            ],
          ),
        ),
      ),
    );

    try {
      // 관리자 Polling 시작
      await startPollingForTest(tester);

      // 기존 관리자 작업 내용 입력
      await tester.enterText(find.byKey(productNameKey), '젊은할미 등뼈찜');

      await tester.enterText(find.byKey(productPriceKey), '20000');

      await tester.pump();

      // 기존 입력 필드 State 보관
      final productNameState = tester.state(find.byKey(productNameKey));

      final productPriceState = tester.state(find.byKey(productPriceKey));

      // 신규 주문 이벤트 발생
      api.pages.add(polling_test.page([polling_test.event(11)], 11));

      await tester.pump(const Duration(seconds: 3));

      await tester.pump();

      // 신규 주문 팝업 표시 확인
      expect(controller.currentEvent?.id, 11);

      expect(hostKey.currentState!.isNotificationVisible, isTrue);

      expect(find.byType(AdminNotificationDialog), findsOneWidget);

      // 알림 확인 버튼 검색
      final acknowledgeButton = find.widgetWithText(ElevatedButton, '알림 확인');

      expect(acknowledgeButton, findsOneWidget);

      // 알림 확인 버튼 클릭
      await tester.ensureVisible(acknowledgeButton);
      await tester.tap(acknowledgeButton);

      await tester.pump();
      await tester.pump();

      // 알림 정상 확인 및 대기 목록 제거
      expect(controller.currentEvent, isNull);
      expect(pollingService.pendingEventCount, 0);

      // 전역 알림 팝업 제거
      expect(hostKey.currentState!.isNotificationVisible, isFalse);

      expect(find.byType(AdminNotificationDialog), findsNothing);

      // 관리자 알림 전용 배경 차단막 제거
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is ModalBarrier &&
              widget.color == const Color(0x66000000) &&
              !widget.dismissible,
        ),
        findsNothing,
      );

      // 기존 작업 화면 유지
      expect(find.text('상품 수정 테스트'), findsOneWidget);

      // 기존 입력값 유지
      expect(find.text('젊은할미 등뼈찜'), findsOneWidget);

      expect(find.text('20000'), findsOneWidget);

      // 기존 입력 필드 State 유지
      expect(tester.state(find.byKey(productNameKey)), same(productNameState));

      expect(
        tester.state(find.byKey(productPriceKey)),
        same(productPriceState),
      );

      // ==========================================
      // 알림 확인 후 기존 작업 이어서 진행
      // ==========================================

      await tester.tap(find.byKey(productNameKey));
      await tester.pump();

      await tester.enterText(find.byKey(productNameKey), '젊은할미 매콤 등뼈찜');

      await tester.tap(find.byKey(productPriceKey));
      await tester.pump();

      await tester.enterText(find.byKey(productPriceKey), '25000');

      await tester.pump();

      // 변경된 입력값 정상 반영
      expect(find.text('젊은할미 매콤 등뼈찜'), findsOneWidget);

      expect(find.text('25000'), findsOneWidget);

      // 작업 재개 후에도 기존 State 유지
      expect(tester.state(find.byKey(productNameKey)), same(productNameState));

      expect(
        tester.state(find.byKey(productPriceKey)),
        same(productPriceState),
      );

      // 전역 음성 활성화 버튼 복원
      expect(find.text('알림 음성 활성화'), findsOneWidget);

      // Polling 정상 유지
      expect(pollingService.status, AdminNotificationPollingStatus.polling);

      // Controller 중복 생성 방지
      expect(controllerCreateCalls, 1);

      // 예외 발생 여부 확인
      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();

      await tester.pump();
    }
  });
  // ==========================================
  // 153-15-5-6-4-3-5단계:
  // 기존 Navigator 및 작업 화면 유지 검증
  //
  // 메인 화면 → 관리자센터 → 상품 수정
  // 신규 주문 알림 발생
  // 기존 Navigator 및 Route 유지
  // 알림 확인 후 기존 작업 화면 유지
  // 기존 뒤로가기 경로 정상 복귀
  // ==========================================

  testWidgets('05. 전역 알림 발생 시 기존 Navigator 및 작업 화면 유지', (tester) async {
    const productNameKey = ValueKey('product_name');

    await prepareHostTest(
      tester,
      home: Scaffold(
        appBar: AppBar(title: const Text('할미샵 메인 테스트')),
        body: Builder(
          builder: (context) {
            return Center(
              child: ElevatedButton(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (adminContext) {
                        return Scaffold(
                          appBar: AppBar(title: const Text('관리자센터 테스트')),
                          body: Center(
                            child: ElevatedButton(
                              onPressed: () {
                                Navigator.of(adminContext).push(
                                  MaterialPageRoute<void>(
                                    builder: (context) {
                                      return Scaffold(
                                        appBar: AppBar(
                                          title: const Text('상품 수정 테스트'),
                                        ),
                                        body: const Padding(
                                          padding: EdgeInsets.all(16),
                                          child: TextField(
                                            key: productNameKey,
                                            decoration: InputDecoration(
                                              labelText: '상품명',
                                            ),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                );
                              },
                              child: const Text('상품 수정 이동'),
                            ),
                          ),
                        );
                      },
                    ),
                  );
                },
                child: const Text('관리자센터 이동'),
              ),
            );
          },
        ),
      ),
    );

    try {
      // 관리자 Polling 시작
      await startPollingForTest(tester);

      // 메인 화면 확인
      expect(find.text('할미샵 메인 테스트'), findsOneWidget);

      // 기존 Navigator State 보관
      final navigatorState = tester.state<NavigatorState>(
        find.byType(Navigator),
      );

      // 관리자센터 이동
      await tester.tap(find.text('관리자센터 이동'));

      await tester.pumpAndSettle();

      expect(find.text('관리자센터 테스트'), findsOneWidget);

      // 상품 수정 화면 이동
      await tester.tap(find.text('상품 수정 이동'));

      await tester.pumpAndSettle();

      expect(find.text('상품 수정 테스트'), findsOneWidget);

      // 기존 상품명 입력
      await tester.enterText(find.byKey(productNameKey), '젊은할미 뼈해장국');

      await tester.pump();

      // 기존 입력 필드 State 보관
      final productNameState = tester.state(find.byKey(productNameKey));

      // 기존 상품 수정 Route 보관
      final productEditRoute = ModalRoute.of(
        tester.element(find.byKey(productNameKey)),
      );

      expect(productEditRoute, isNotNull);
      expect(productEditRoute!.isCurrent, isTrue);

      // ==========================================
      // 신규 주문 이벤트 발생
      // ==========================================

      api.pages.add(polling_test.page([polling_test.event(11)], 11));

      await tester.pump(const Duration(seconds: 3));

      await tester.pump();

      // 신규 주문 팝업 정상 표시
      expect(controller.currentEvent?.id, 11);

      expect(hostKey.currentState!.isNotificationVisible, isTrue);

      expect(find.byType(AdminNotificationDialog), findsOneWidget);

      // 기존 Navigator State 유지
      expect(
        tester.state<NavigatorState>(find.byType(Navigator)),
        same(navigatorState),
      );

      // 기존 상품 수정 Route 유지
      expect(
        ModalRoute.of(tester.element(find.byKey(productNameKey))),
        same(productEditRoute),
      );

      expect(productEditRoute.isCurrent, isTrue);

      // 기존 상품명 및 입력 필드 State 유지
      expect(find.text('젊은할미 뼈해장국'), findsOneWidget);

      expect(tester.state(find.byKey(productNameKey)), same(productNameState));

      // ==========================================
      // 알림 확인
      // ==========================================

      final acknowledgeButton = find.widgetWithText(ElevatedButton, '알림 확인');

      expect(acknowledgeButton, findsOneWidget);

      await tester.ensureVisible(acknowledgeButton);
      await tester.tap(acknowledgeButton);

      await tester.pump();
      await tester.pump();

      // 팝업 정상 제거
      expect(controller.currentEvent, isNull);

      expect(hostKey.currentState!.isNotificationVisible, isFalse);

      expect(find.byType(AdminNotificationDialog), findsNothing);

      // 기존 상품 수정 화면 유지
      expect(find.text('상품 수정 테스트'), findsOneWidget);

      expect(find.text('젊은할미 뼈해장국'), findsOneWidget);

      // 기존 Navigator 및 Route 유지
      expect(
        tester.state<NavigatorState>(find.byType(Navigator)),
        same(navigatorState),
      );

      expect(
        ModalRoute.of(tester.element(find.byKey(productNameKey))),
        same(productEditRoute),
      );

      expect(tester.state(find.byKey(productNameKey)), same(productNameState));

      // ==========================================
      // 기존 뒤로가기 경로 정상 복귀
      // ==========================================

      // 상품 수정 → 관리자센터
      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(find.text('관리자센터 테스트'), findsOneWidget);

      expect(find.text('상품 수정 테스트'), findsNothing);

      // 관리자센터 → 할미샵 메인
      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(find.text('할미샵 메인 테스트'), findsOneWidget);

      expect(find.text('관리자센터 테스트'), findsNothing);

      // 기존 Navigator 유지
      expect(
        tester.state<NavigatorState>(find.byType(Navigator)),
        same(navigatorState),
      );

      // 메인 화면 복귀 후 추가 Route 없음
      expect(navigatorState.canPop(), isFalse);

      // Controller 중복 생성 방지
      expect(controllerCreateCalls, 1);

      // Polling 정상 유지
      expect(pollingService.status, AdminNotificationPollingStatus.polling);

      // 예외 발생 여부 확인
      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();

      await tester.pump();
    }
  });
  // ==========================================
  // 153-15-5-6-4-3-6단계:
  // 다중 알림 발생 시 기존 작업 상태 유지
  //
  // 관리자 상품 수정 작업
  // 신규 주문 및 입금확인 요청 3건 수신
  // 알림 순차 표시 및 확인
  // 모든 알림 처리 중 기존 입력값 유지
  // 기존 Navigator 및 Route 유지
  // 모든 알림 확인 후 기존 작업 재개
  // ==========================================

  testWidgets('06. 다중 알림 순차 확인 중 기존 관리자 작업 상태 유지', (tester) async {
    const productNameKey = ValueKey('product_name');
    const productPriceKey = ValueKey('product_price');

    await prepareHostTest(
      tester,
      home: Scaffold(
        appBar: AppBar(title: const Text('상품 수정 테스트')),
        body: const Padding(
          padding: EdgeInsets.all(16),
          child: Column(
            children: [
              TextField(
                key: productNameKey,
                decoration: InputDecoration(labelText: '상품명'),
              ),
              SizedBox(height: 16),
              TextField(
                key: productPriceKey,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: '판매가격'),
              ),
            ],
          ),
        ),
      ),
    );

    try {
      // 관리자 Polling 시작
      await startPollingForTest(tester);

      // 기존 관리자 작업 내용 입력
      await tester.enterText(find.byKey(productNameKey), '젊은할미 소고기장조림');

      await tester.enterText(find.byKey(productPriceKey), '10000');

      await tester.pump();

      // 기존 입력 필드 State 보관
      final productNameState = tester.state(find.byKey(productNameKey));

      final productPriceState = tester.state(find.byKey(productPriceKey));

      // 기존 Navigator State 보관
      final navigatorState = tester.state<NavigatorState>(
        find.byType(Navigator),
      );

      // 기존 작업 Route 보관
      final productEditRoute = ModalRoute.of(
        tester.element(find.byKey(productNameKey)),
      );

      expect(productEditRoute, isNotNull);

      // ==========================================
      // 기존 작업 상태 공통 검증 함수
      // ==========================================

      void verifyOriginalWorkState() {
        expect(find.text('상품 수정 테스트'), findsOneWidget);

        expect(find.text('젊은할미 소고기장조림'), findsOneWidget);

        expect(find.text('10000'), findsOneWidget);

        expect(
          tester.state(find.byKey(productNameKey)),
          same(productNameState),
        );

        expect(
          tester.state(find.byKey(productPriceKey)),
          same(productPriceState),
        );

        expect(
          tester.state<NavigatorState>(find.byType(Navigator)),
          same(navigatorState),
        );

        expect(
          ModalRoute.of(tester.element(find.byKey(productNameKey))),
          same(productEditRoute),
        );

        expect(productEditRoute!.isCurrent, isTrue);

        expect(controllerCreateCalls, 1);
      }

      // 알림 발생 전 기존 작업 상태 확인
      verifyOriginalWorkState();

      // ==========================================
      // 다중 알림 3건 발생
      //
      // 11: 신규 주문
      // 12: 입금확인 요청
      // 13: 신규 주문
      // ==========================================

      api.pages.add(
        polling_test.page([
          polling_test.event(11),
          polling_test.event(12, payment: true),
          polling_test.event(13),
        ], 13),
      );

      await tester.pump(const Duration(seconds: 3));

      await tester.pump();

      // 전체 알림 3건 정상 수신
      expect(pollingService.pendingEventCount, 3);

      // ==========================================
      // 알림 순차 표시 및 확인
      // ==========================================

      for (int eventId = 11; eventId <= 13; eventId++) {
        // 현재 알림 순서 확인
        expect(controller.currentEvent?.id, eventId);

        // 현재 알림을 포함한 대기 건수
        expect(pollingService.pendingEventCount, 14 - eventId);

        // 현재 알림을 제외한 남은 건수
        expect(controller.remainingEventCount, 13 - eventId);

        // 전역 알림 팝업 1개만 표시
        expect(hostKey.currentState!.isNotificationVisible, isTrue);

        expect(find.byType(AdminNotificationDialog), findsOneWidget);

        // 관리자 알림 전용 배경 차단막 유지
        expect(
          find.byWidgetPredicate(
            (widget) =>
                widget is ModalBarrier &&
                widget.color == const Color(0x66000000) &&
                !widget.dismissible,
          ),
          findsOneWidget,
        );

        // 각 알림 표시 중 기존 작업 상태 유지
        verifyOriginalWorkState();

        // 현재 알림 확인
        final acknowledgeButton = find.widgetWithText(ElevatedButton, '알림 확인');

        expect(acknowledgeButton, findsOneWidget);

        await tester.ensureVisible(acknowledgeButton);
        await tester.tap(acknowledgeButton);

        await tester.pump();
        await tester.pump();

        // 알림 확인 후 대기 건수 감소
        expect(pollingService.pendingEventCount, 13 - eventId);

        // 각 알림 확인 후에도 기존 작업 상태 유지
        verifyOriginalWorkState();
      }

      // ==========================================
      // 전체 알림 확인 완료
      // ==========================================

      expect(controller.currentEvent, isNull);
      expect(pollingService.pendingEventCount, 0);
      expect(controller.remainingEventCount, 0);

      // 전역 알림 팝업 정상 제거
      expect(hostKey.currentState!.isNotificationVisible, isFalse);

      expect(find.byType(AdminNotificationDialog), findsNothing);

      // 관리자 알림 전용 배경 차단막 제거
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is ModalBarrier &&
              widget.color == const Color(0x66000000) &&
              !widget.dismissible,
        ),
        findsNothing,
      );

      // 전체 알림 확인 후 기존 작업 상태 유지
      verifyOriginalWorkState();

      // ==========================================
      // 기존 관리자 작업 재개
      // ==========================================

      await tester.tap(find.byKey(productNameKey));
      await tester.pump();

      await tester.enterText(find.byKey(productNameKey), '젊은할미 프리미엄 소고기장조림');

      await tester.tap(find.byKey(productPriceKey));
      await tester.pump();

      await tester.enterText(find.byKey(productPriceKey), '15000');

      await tester.pump();

      // 작업 재개 후 입력값 정상 반영
      expect(find.text('젊은할미 프리미엄 소고기장조림'), findsOneWidget);

      expect(find.text('15000'), findsOneWidget);

      // 작업 재개 후에도 기존 State 유지
      expect(tester.state(find.byKey(productNameKey)), same(productNameState));

      expect(
        tester.state(find.byKey(productPriceKey)),
        same(productPriceState),
      );

      // Polling 정상 유지
      expect(pollingService.status, AdminNotificationPollingStatus.polling);

      // 전역 음성 활성화 버튼 복원
      expect(find.text('알림 음성 활성화'), findsOneWidget);

      // Controller 중복 생성 방지
      expect(controllerCreateCalls, 1);

      // 예외 발생 여부 확인
      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();

      await tester.pump();
    }
  });
  // ==========================================
  // 153-15-5-6-4-4-1단계:
  // 관리자 알림 표시 중 배경 버튼 클릭 차단
  //
  // 알림 발생 전 버튼 정상 작동
  // 신규 주문 팝업 표시
  // 배경 저장 및 삭제 버튼 클릭 차단
  // 팝업 외부 클릭으로 알림 닫힘 방지
  // 알림 확인 후 버튼 정상 작동 복원
  // ==========================================

  testWidgets('07. 관리자 알림 표시 중 배경 버튼 클릭 차단', (tester) async {
    const saveButtonKey = ValueKey('save_button');
    const deleteButtonKey = ValueKey('delete_button');

    int saveCalls = 0;
    int deleteCalls = 0;

    await prepareHostTest(
      tester,
      home: Scaffold(
        appBar: AppBar(title: const Text('상품 관리 테스트')),
        body: Align(
          alignment: Alignment.topLeft,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ElevatedButton(
                  key: saveButtonKey,
                  onPressed: () {
                    saveCalls++;
                  },
                  child: const Text('상품 저장'),
                ),
                const SizedBox(height: 16),
                ElevatedButton(
                  key: deleteButtonKey,
                  onPressed: () {
                    deleteCalls++;
                  },
                  child: const Text('상품 삭제'),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    try {
      // 관리자 Polling 시작
      await startPollingForTest(tester);

      // ==========================================
      // 알림 발생 전 배경 버튼 정상 작동 확인
      // ==========================================

      await tester.tap(find.byKey(saveButtonKey));
      await tester.pump();

      await tester.tap(find.byKey(deleteButtonKey));
      await tester.pump();

      expect(saveCalls, 1);
      expect(deleteCalls, 1);

      // 기존 버튼 화면 좌표 보관
      final saveButtonPosition = tester.getCenter(find.byKey(saveButtonKey));

      final deleteButtonPosition = tester.getCenter(
        find.byKey(deleteButtonKey),
      );

      // ==========================================
      // 신규 주문 이벤트 발생
      // ==========================================

      api.pages.add(polling_test.page([polling_test.event(11)], 11));

      await tester.pump(const Duration(seconds: 3));

      await tester.pump();

      // 신규 주문 팝업 정상 표시
      expect(controller.currentEvent?.id, 11);

      expect(hostKey.currentState!.isNotificationVisible, isTrue);

      expect(find.byType(AdminNotificationDialog), findsOneWidget);

      // 기존 배경 버튼은 화면에 유지
      expect(find.byKey(saveButtonKey), findsOneWidget);

      expect(find.byKey(deleteButtonKey), findsOneWidget);

      // 배경 버튼이 실제 클릭 가능한 상태인지 검사
      expect(find.byKey(saveButtonKey).hitTestable(), findsNothing);

      expect(find.byKey(deleteButtonKey).hitTestable(), findsNothing);

      // ==========================================
      // 팝업 뒤의 기존 버튼 위치 직접 클릭
      // ==========================================

      for (int i = 0; i < 3; i++) {
        await tester.tapAt(saveButtonPosition);
        await tester.pump();

        await tester.tapAt(deleteButtonPosition);
        await tester.pump();
      }

      // 배경 버튼 콜백 실행 차단 확인
      expect(saveCalls, 1);
      expect(deleteCalls, 1);

      // 팝업 외부 클릭으로 알림 닫힘 방지
      expect(controller.currentEvent?.id, 11);

      expect(pollingService.pendingEventCount, 1);

      expect(hostKey.currentState!.isNotificationVisible, isTrue);

      expect(find.byType(AdminNotificationDialog), findsOneWidget);

      // ==========================================
      // 관리자 알림 확인
      // ==========================================

      final acknowledgeButton = find.widgetWithText(ElevatedButton, '알림 확인');

      expect(acknowledgeButton, findsOneWidget);

      await tester.ensureVisible(acknowledgeButton);
      await tester.tap(acknowledgeButton);

      await tester.pump();
      await tester.pump();

      // 팝업 정상 제거
      expect(controller.currentEvent, isNull);

      expect(pollingService.pendingEventCount, 0);

      expect(hostKey.currentState!.isNotificationVisible, isFalse);

      expect(find.byType(AdminNotificationDialog), findsNothing);

      // ==========================================
      // 알림 확인 후 기존 버튼 조작 정상 복원
      // ==========================================

      expect(find.byKey(saveButtonKey).hitTestable(), findsOneWidget);

      expect(find.byKey(deleteButtonKey).hitTestable(), findsOneWidget);

      await tester.tap(find.byKey(saveButtonKey));
      await tester.pump();

      await tester.tap(find.byKey(deleteButtonKey));
      await tester.pump();

      // 기존 버튼 정상 작동 확인
      expect(saveCalls, 2);
      expect(deleteCalls, 2);

      // 기존 관리자 작업 화면 유지
      expect(find.text('상품 관리 테스트'), findsOneWidget);

      // Controller 중복 생성 방지
      expect(controllerCreateCalls, 1);

      // Polling 정상 유지
      expect(pollingService.status, AdminNotificationPollingStatus.polling);

      // 예외 발생 여부 확인
      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();

      await tester.pump();
    }
  });
  // ==========================================
  // 153-15-5-6-4-4-2단계:
  // 배경 입력 필드 클릭 및 포커스 차단
  //
  // 알림 발생 전 입력 필드 포커스 확인
  // 신규 주문 알림 발생 시 포커스 해제
  // 배경 입력 필드 클릭 차단
  // 기존 입력값 유지
  // 알림 확인 후 포커스 및 입력 정상 복원
  // ==========================================

  testWidgets('08. 관리자 알림 표시 중 배경 입력 필드 포커스 차단', (tester) async {
    const productNameKey = ValueKey('product_name');
    const productPriceKey = ValueKey('product_price');

    final productNameFocus = FocusNode();
    final productPriceFocus = FocusNode();

    final productNameController = TextEditingController();
    final productPriceController = TextEditingController();

    // 테스트 종료 시 입력 필드 자원 정리
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());

      productNameFocus.dispose();
      productPriceFocus.dispose();

      productNameController.dispose();
      productPriceController.dispose();
    });

    await prepareHostTest(
      tester,
      home: Scaffold(
        appBar: AppBar(title: const Text('상품 수정 테스트')),
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 160,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    key: productNameKey,
                    focusNode: productNameFocus,
                    controller: productNameController,
                    decoration: const InputDecoration(labelText: '상품명'),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    key: productPriceKey,
                    focusNode: productPriceFocus,
                    controller: productPriceController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: '판매가격'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    try {
      // 관리자 Polling 시작
      await startPollingForTest(tester);

      // ==========================================
      // 알림 발생 전 입력 및 포커스 확인
      // ==========================================

      await tester.enterText(find.byKey(productNameKey), '젊은할미 카레');

      await tester.pump();

      expect(productNameFocus.hasFocus, isTrue);
      expect(productPriceFocus.hasFocus, isFalse);

      await tester.enterText(find.byKey(productPriceKey), '5000');

      await tester.pump();

      expect(productNameFocus.hasFocus, isFalse);
      expect(productPriceFocus.hasFocus, isTrue);

      // 기존 입력값 확인
      expect(productNameController.text, '젊은할미 카레');

      expect(productPriceController.text, '5000');

      // 기존 입력 필드 화면 좌표 보관
      final productNamePosition = tester.getCenter(find.byKey(productNameKey));

      final productPricePosition = tester.getCenter(
        find.byKey(productPriceKey),
      );

      // ==========================================
      // 신규 주문 이벤트 발생
      // ==========================================

      api.pages.add(polling_test.page([polling_test.event(11)], 11));

      await tester.pump(const Duration(seconds: 3));

      await tester.pump();

      // 관리자 알림 정상 표시
      expect(controller.currentEvent?.id, 11);

      expect(hostKey.currentState!.isNotificationVisible, isTrue);

      expect(find.byType(AdminNotificationDialog), findsOneWidget);

      // 기존 입력 필드 포커스 해제 확인
      expect(productNameFocus.hasFocus, isFalse);
      expect(productPriceFocus.hasFocus, isFalse);

      // 기존 입력 필드 포커스 접근 차단
      expect(productNameFocus.canRequestFocus, isFalse);
      expect(productPriceFocus.canRequestFocus, isFalse);

      // 기존 입력 필드 클릭 접근 차단
      expect(find.byKey(productNameKey).hitTestable(), findsNothing);

      expect(find.byKey(productPriceKey).hitTestable(), findsNothing);

      // ==========================================
      // 팝업 뒤의 입력 필드 직접 클릭
      // ==========================================

      for (int i = 0; i < 3; i++) {
        await tester.tapAt(productNamePosition);
        await tester.pump();

        expect(productNameFocus.hasFocus, isFalse);
        expect(productPriceFocus.hasFocus, isFalse);

        await tester.tapAt(productPricePosition);
        await tester.pump();

        expect(productNameFocus.hasFocus, isFalse);
        expect(productPriceFocus.hasFocus, isFalse);
      }

      // 기존 입력값 변경 방지
      expect(productNameController.text, '젊은할미 카레');

      expect(productPriceController.text, '5000');

      // 외부 클릭으로 알림 닫힘 방지
      expect(controller.currentEvent?.id, 11);

      expect(pollingService.pendingEventCount, 1);

      expect(hostKey.currentState!.isNotificationVisible, isTrue);

      // ==========================================
      // 관리자 알림 확인
      // ==========================================

      final acknowledgeButton = find.widgetWithText(ElevatedButton, '알림 확인');

      expect(acknowledgeButton, findsOneWidget);

      await tester.ensureVisible(acknowledgeButton);
      await tester.tap(acknowledgeButton);

      await tester.pump();
      await tester.pump();

      // 알림 정상 제거
      expect(controller.currentEvent, isNull);
      expect(pollingService.pendingEventCount, 0);

      expect(hostKey.currentState!.isNotificationVisible, isFalse);

      expect(find.byType(AdminNotificationDialog), findsNothing);

      // ==========================================
      // 알림 확인 후 입력 필드 접근 정상 복원
      // ==========================================

      expect(productNameFocus.canRequestFocus, isTrue);
      expect(productPriceFocus.canRequestFocus, isTrue);

      expect(find.byKey(productNameKey).hitTestable(), findsOneWidget);

      expect(find.byKey(productPriceKey).hitTestable(), findsOneWidget);

      // 기존 상품명 입력 필드 다시 클릭
      await tester.tap(find.byKey(productNameKey));
      await tester.pump();

      expect(productNameFocus.hasFocus, isTrue);

      // 기존 상품명 수정
      await tester.enterText(find.byKey(productNameKey), '젊은할미 소고기카레');

      await tester.pump();

      // 기존 판매가격 입력 필드 다시 클릭
      await tester.tap(find.byKey(productPriceKey));
      await tester.pump();

      expect(productPriceFocus.hasFocus, isTrue);
      expect(productNameFocus.hasFocus, isFalse);

      // 기존 판매가격 수정
      await tester.enterText(find.byKey(productPriceKey), '10000');

      await tester.pump();

      // 기존 작업 정상 재개 확인
      expect(productNameController.text, '젊은할미 소고기카레');

      expect(productPriceController.text, '10000');

      // Controller 중복 생성 방지
      expect(controllerCreateCalls, 1);

      // Polling 정상 유지
      expect(pollingService.status, AdminNotificationPollingStatus.polling);

      // 예외 발생 여부 확인
      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();

      await tester.pump();
    }
  });
  // ==========================================
  // 153-15-5-6-4-4-3단계:
  // 관리자 알림 표시 중 배경 스크롤 차단
  //
  // 알림 발생 전 스크롤 정상 작동
  // 기존 스크롤 위치 보관
  // 신규 주문 팝업 표시
  // 배경 터치 드래그 차단
  // 배경 마우스 휠 차단
  // 알림 확인 후 기존 스크롤 위치 유지
  // 스크롤 정상 작동 복원
  // ==========================================

  testWidgets('09. 관리자 알림 표시 중 배경 스크롤 차단', (tester) async {
    const productListKey = ValueKey('product_list');

    final scrollController = ScrollController();

    // 테스트 종료 시 스크롤 자원 정리
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());

      scrollController.dispose();
    });

    await prepareHostTest(
      tester,
      home: Scaffold(
        appBar: AppBar(title: const Text('상품 목록 테스트')),
        body: ListView.builder(
          key: productListKey,
          controller: scrollController,
          itemCount: 100,
          itemExtent: 64,
          itemBuilder: (context, index) {
            return ListTile(title: Text('젊은할미 반찬 ${index + 1}'));
          },
        ),
      ),
    );

    try {
      // 관리자 Polling 시작
      await startPollingForTest(tester);

      // 기존 스크롤 정상 연결 확인
      expect(scrollController.hasClients, isTrue);

      expect(scrollController.offset, 0.0);

      // 팝업과 겹치지 않는 왼쪽 스크롤 위치
      final listRect = tester.getRect(find.byKey(productListKey));

      final scrollPosition = Offset(listRect.left + 40, listRect.center.dy);

      // ==========================================
      // 알림 발생 전 터치 스크롤 정상 작동
      // ==========================================

      await tester.dragFrom(scrollPosition, const Offset(0, -200));

      await tester.pumpAndSettle();

      expect(scrollController.offset, greaterThan(0));

      // 알림 발생 전 마우스 휠 정상 작동
      final beforeWheelOffset = scrollController.offset;

      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: scrollPosition,
          scrollDelta: const Offset(0, 150),
        ),
      );

      await tester.pumpAndSettle();

      expect(scrollController.offset, greaterThan(beforeWheelOffset));

      // 기존 스크롤 위치 보관
      final originalOffset = scrollController.offset;

      final originalScrollState = scrollController.position;

      // ==========================================
      // 신규 주문 이벤트 발생
      // ==========================================

      api.pages.add(polling_test.page([polling_test.event(11)], 11));

      await tester.pump(const Duration(seconds: 3));

      await tester.pump();

      // 관리자 알림 정상 표시
      expect(controller.currentEvent?.id, 11);

      expect(hostKey.currentState!.isNotificationVisible, isTrue);

      expect(find.byType(AdminNotificationDialog), findsOneWidget);

      // 알림 발생 직후 기존 스크롤 위치 유지
      expect(scrollController.offset, closeTo(originalOffset, 0.01));

      expect(scrollController.position, same(originalScrollState));

      // ==========================================
      // 알림 표시 중 배경 터치 드래그 시도
      // ==========================================

      await tester.dragFrom(scrollPosition, const Offset(0, -200));

      await tester.pumpAndSettle();

      expect(scrollController.offset, closeTo(originalOffset, 0.01));

      await tester.dragFrom(scrollPosition, const Offset(0, 200));

      await tester.pumpAndSettle();

      expect(scrollController.offset, closeTo(originalOffset, 0.01));

      // ==========================================
      // 알림 표시 중 배경 마우스 휠 시도
      // ==========================================

      for (int i = 0; i < 3; i++) {
        // 아래 방향 마우스 휠
        await tester.sendEventToBinding(
          PointerScrollEvent(
            position: scrollPosition,
            scrollDelta: const Offset(0, 150),
          ),
        );

        await tester.pump();

        expect(scrollController.offset, closeTo(originalOffset, 0.01));

        // 위 방향 마우스 휠
        await tester.sendEventToBinding(
          PointerScrollEvent(
            position: scrollPosition,
            scrollDelta: const Offset(0, -150),
          ),
        );

        await tester.pump();

        expect(scrollController.offset, closeTo(originalOffset, 0.01));
      }

      // 기존 스크롤 State 유지
      expect(scrollController.position, same(originalScrollState));

      // 스크롤 시도로 알림이 닫히지 않음
      expect(controller.currentEvent?.id, 11);

      expect(pollingService.pendingEventCount, 1);

      expect(hostKey.currentState!.isNotificationVisible, isTrue);

      // ==========================================
      // 관리자 알림 확인
      // ==========================================

      final acknowledgeButton = find.widgetWithText(ElevatedButton, '알림 확인');

      expect(acknowledgeButton, findsOneWidget);

      await tester.ensureVisible(acknowledgeButton);
      await tester.tap(acknowledgeButton);

      await tester.pump();
      await tester.pump();

      // 팝업 정상 제거
      expect(controller.currentEvent, isNull);
      expect(pollingService.pendingEventCount, 0);

      expect(hostKey.currentState!.isNotificationVisible, isFalse);

      expect(find.byType(AdminNotificationDialog), findsNothing);

      // 알림 확인 후 기존 스크롤 위치 유지
      expect(scrollController.offset, closeTo(originalOffset, 0.01));

      expect(scrollController.position, same(originalScrollState));

      // ==========================================
      // 알림 확인 후 스크롤 정상 작동 복원
      // ==========================================

      await tester.dragFrom(scrollPosition, const Offset(0, -200));

      await tester.pumpAndSettle();

      expect(scrollController.offset, greaterThan(originalOffset));

      // 마우스 휠 정상 작동 복원
      final restoredOffset = scrollController.offset;

      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: scrollPosition,
          scrollDelta: const Offset(0, 150),
        ),
      );

      await tester.pumpAndSettle();

      expect(scrollController.offset, greaterThan(restoredOffset));

      // 기존 스크롤 State 유지
      expect(scrollController.position, same(originalScrollState));

      // 기존 관리자 작업 화면 유지
      expect(find.text('상품 목록 테스트'), findsOneWidget);

      // Controller 중복 생성 방지
      expect(controllerCreateCalls, 1);

      // Polling 정상 유지
      expect(pollingService.status, AdminNotificationPollingStatus.polling);

      // 예외 발생 여부 확인
      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();

      await tester.pump();
    }
  });
  // ==========================================
  // 153-15-5-6-4-4-4단계:
  // 관리자 알림 표시 중 키보드 입력 차단
  //
  // 기존 입력 필드 정상 입력
  // 신규 주문 알림 발생
  // 기존 입력 필드 포커스 해제
  // 기존 텍스트 입력 연결 해제
  // 키보드 수정 및 삭제 입력 차단
  // 강제 포커스 요청 차단
  // 알림 확인 후 정상 입력 복원
  // ==========================================

  testWidgets('10. 관리자 알림 표시 중 기존 입력 필드 키보드 입력 차단', (tester) async {
    const productNameKey = ValueKey('product_name');

    final productNameFocus = FocusNode();

    final productNameController = TextEditingController();

    int textChangedCalls = 0;

    // 테스트 종료 시 입력 필드 자원 정리
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());

      productNameFocus.dispose();
      productNameController.dispose();
    });

    await prepareHostTest(
      tester,
      home: Scaffold(
        appBar: AppBar(title: const Text('상품 수정 테스트')),
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 160,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: TextField(
                key: productNameKey,
                focusNode: productNameFocus,
                controller: productNameController,
                onChanged: (value) {
                  textChangedCalls++;
                },
                decoration: const InputDecoration(labelText: '상품명'),
              ),
            ),
          ),
        ),
      ),
    );

    try {
      // 관리자 Polling 시작
      await startPollingForTest(tester);

      // ==========================================
      // 알림 발생 전 정상 키보드 입력
      // ==========================================

      await tester.enterText(find.byKey(productNameKey), '젊은할미 멸치볶음');

      await tester.pump();

      expect(productNameFocus.hasFocus, isTrue);

      expect(productNameController.text, '젊은할미 멸치볶음');

      // 텍스트 입력 연결 정상 확인
      expect(tester.testTextInput.hasAnyClients, isTrue);

      // 알림 발생 전 키보드 삭제 정상 작동 확인
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);

      await tester.pump();

      expect(productNameController.text, '젊은할미 멸치볶');

      // 기존 작업 내용 복원
      await tester.enterText(find.byKey(productNameKey), '젊은할미 멸치볶음');

      await tester.pump();

      // 기존 입력값 및 변경 횟수 보관
      final originalText = productNameController.text;

      final originalChangedCalls = textChangedCalls;

      // ==========================================
      // 신규 주문 이벤트 발생
      // ==========================================

      api.pages.add(polling_test.page([polling_test.event(11)], 11));

      await tester.pump(const Duration(seconds: 3));

      await tester.pump();

      // 관리자 알림 정상 표시
      expect(controller.currentEvent?.id, 11);

      expect(hostKey.currentState!.isNotificationVisible, isTrue);

      expect(find.byType(AdminNotificationDialog), findsOneWidget);

      // 기존 입력 필드 포커스 해제
      expect(productNameFocus.hasFocus, isFalse);

      // 기존 입력 필드 포커스 요청 차단
      expect(productNameFocus.canRequestFocus, isFalse);

      // 기존 텍스트 입력 연결 해제 확인
      expect(tester.testTextInput.hasAnyClients, isFalse);

      // ==========================================
      // 알림 표시 중 키보드 입력 시도
      // ==========================================

      final blockedKeys = [
        LogicalKeyboardKey.keyA,
        LogicalKeyboardKey.keyB,
        LogicalKeyboardKey.digit1,
        LogicalKeyboardKey.digit2,
        LogicalKeyboardKey.backspace,
        LogicalKeyboardKey.delete,
        LogicalKeyboardKey.arrowLeft,
        LogicalKeyboardKey.arrowRight,
      ];

      for (final key in blockedKeys) {
        await tester.sendKeyEvent(key);

        await tester.pump();

        // 기존 입력값 변경 방지
        expect(productNameController.text, originalText);

        // 입력 변경 콜백 실행 방지
        expect(textChangedCalls, originalChangedCalls);

        // 기존 입력 필드 포커스 접근 방지
        expect(productNameFocus.hasFocus, isFalse);
      }

      // ==========================================
      // 기존 입력 필드 강제 포커스 요청 시도
      // ==========================================

      productNameFocus.requestFocus();

      await tester.pump();

      expect(productNameFocus.hasFocus, isFalse);

      expect(productNameFocus.canRequestFocus, isFalse);

      expect(tester.testTextInput.hasAnyClients, isFalse);

      // 기존 입력값 유지
      expect(productNameController.text, originalText);

      expect(textChangedCalls, originalChangedCalls);

      // 키보드 입력으로 알림이 닫히지 않음
      expect(controller.currentEvent?.id, 11);

      expect(pollingService.pendingEventCount, 1);

      expect(hostKey.currentState!.isNotificationVisible, isTrue);

      // ==========================================
      // 관리자 알림 확인
      // ==========================================

      final acknowledgeButton = find.widgetWithText(ElevatedButton, '알림 확인');

      expect(acknowledgeButton, findsOneWidget);

      await tester.ensureVisible(acknowledgeButton);
      await tester.tap(acknowledgeButton);

      await tester.pump();
      await tester.pump();

      // 알림 정상 제거
      expect(controller.currentEvent, isNull);
      expect(pollingService.pendingEventCount, 0);

      expect(hostKey.currentState!.isNotificationVisible, isFalse);

      expect(find.byType(AdminNotificationDialog), findsNothing);

      // 기존 입력값 유지
      expect(productNameController.text, originalText);

      // ==========================================
      // 알림 확인 후 키보드 입력 정상 복원
      // ==========================================

      expect(productNameFocus.canRequestFocus, isTrue);

      await tester.tap(find.byKey(productNameKey));

      await tester.pump();

      expect(productNameFocus.hasFocus, isTrue);

      expect(tester.testTextInput.hasAnyClients, isTrue);

      // 기존 상품명 수정
      await tester.enterText(find.byKey(productNameKey), '젊은할미 견과류멸치볶음');

      await tester.pump();

      expect(productNameController.text, '젊은할미 견과류멸치볶음');

      expect(textChangedCalls, greaterThan(originalChangedCalls));

      // 키보드 삭제 기능 정상 복원
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);

      await tester.pump();

      expect(productNameController.text, '젊은할미 견과류멸치볶');

      // Controller 중복 생성 방지
      expect(controllerCreateCalls, 1);

      // Polling 정상 유지
      expect(pollingService.status, AdminNotificationPollingStatus.polling);

      // 예외 발생 여부 확인
      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();

      await tester.pump();
    }
  });
  // ==========================================
  // 153-15-5-6-4-4-5단계:
  // Tab 키를 통한 배경 접근 차단
  //
  // 알림 발생 전 Tab 이동 정상 작동
  // 신규 주문 알림 발생
  // 기존 입력 필드 및 버튼 포커스 차단
  // Tab 반복 입력 차단
  // Shift + Tab 역방향 접근 차단
  // 알림 확인 후 Tab 이동 정상 복원
  // ==========================================

  testWidgets('11. 관리자 알림 표시 중 Tab 키를 통한 배경 접근 차단', (tester) async {
    const productNameKey = ValueKey('product_name');
    const productPriceKey = ValueKey('product_price');
    const saveButtonKey = ValueKey('save_button');

    final productNameFocus = FocusNode();
    final productPriceFocus = FocusNode();
    final saveButtonFocus = FocusNode();

    final productNameController = TextEditingController();
    final productPriceController = TextEditingController();

    int saveCalls = 0;

    // 테스트 종료 시 자원 정리
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());

      productNameFocus.dispose();
      productPriceFocus.dispose();
      saveButtonFocus.dispose();

      productNameController.dispose();
      productPriceController.dispose();
    });

    await prepareHostTest(
      tester,
      home: Scaffold(
        appBar: AppBar(title: const Text('상품 수정 테스트')),
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 160,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    key: productNameKey,
                    focusNode: productNameFocus,
                    controller: productNameController,
                    decoration: const InputDecoration(labelText: '상품명'),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    key: productPriceKey,
                    focusNode: productPriceFocus,
                    controller: productPriceController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: '판매가격'),
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton(
                    key: saveButtonKey,
                    focusNode: saveButtonFocus,
                    onPressed: () {
                      saveCalls++;
                    },
                    child: const Text('상품 저장'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    try {
      // 관리자 Polling 시작
      await startPollingForTest(tester);

      // 기존 관리자 작업 내용 입력
      await tester.enterText(find.byKey(productNameKey), '젊은할미 감자조림');

      await tester.enterText(find.byKey(productPriceKey), '5000');

      await tester.pump();

      // ==========================================
      // 알림 발생 전 Tab 이동 정상 확인
      // ==========================================

      await tester.tap(find.byKey(productNameKey));

      await tester.pump();

      expect(productNameFocus.hasFocus, isTrue);

      // 상품명 → 판매가격
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);

      await tester.pump();

      expect(productNameFocus.hasFocus, isFalse);
      expect(productPriceFocus.hasFocus, isTrue);

      // 판매가격 → 상품 저장 버튼
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);

      await tester.pump();

      expect(productPriceFocus.hasFocus, isFalse);
      expect(saveButtonFocus.hasFocus, isTrue);

      expect(saveCalls, 0);

      // ==========================================
      // 신규 주문 이벤트 발생
      // ==========================================

      api.pages.add(polling_test.page([polling_test.event(11)], 11));

      await tester.pump(const Duration(seconds: 3));

      await tester.pump();

      // 관리자 알림 정상 표시
      expect(controller.currentEvent?.id, 11);

      expect(hostKey.currentState!.isNotificationVisible, isTrue);

      expect(find.byType(AdminNotificationDialog), findsOneWidget);

      // ==========================================
      // 배경 포커스 보호 공통 검증 함수
      // ==========================================

      void verifyBackgroundFocusBlocked() {
        // 기존 입력 필드 및 버튼 포커스 차단
        expect(productNameFocus.hasFocus, isFalse);
        expect(productPriceFocus.hasFocus, isFalse);
        expect(saveButtonFocus.hasFocus, isFalse);

        // 포커스 요청 자체 차단
        expect(productNameFocus.canRequestFocus, isFalse);
        expect(productPriceFocus.canRequestFocus, isFalse);
        expect(saveButtonFocus.canRequestFocus, isFalse);

        // 기존 입력값 유지
        expect(productNameController.text, '젊은할미 감자조림');

        expect(productPriceController.text, '5000');

        // 기존 저장 버튼 실행 방지
        expect(saveCalls, 0);

        // 기존 알림 유지
        expect(controller.currentEvent?.id, 11);

        expect(hostKey.currentState!.isNotificationVisible, isTrue);
      }

      // 알림 발생 직후 배경 포커스 보호 확인
      verifyBackgroundFocusBlocked();

      // ==========================================
      // Tab 키 반복 입력
      // ==========================================

      for (int i = 0; i < 10; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);

        await tester.pump();

        verifyBackgroundFocusBlocked();
      }

      // ==========================================
      // Shift + Tab 역방향 이동 반복
      // ==========================================

      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);

      try {
        for (int i = 0; i < 10; i++) {
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);

          await tester.pump();

          verifyBackgroundFocusBlocked();
        }
      } finally {
        // Shift 키가 눌린 상태로 남지 않도록 정리
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);

        await tester.pump();
      }

      // ==========================================
      // 기존 저장 버튼 강제 포커스 요청
      // ==========================================

      saveButtonFocus.requestFocus();

      await tester.pump();

      verifyBackgroundFocusBlocked();

      // ==========================================
      // 관리자 알림 확인
      // ==========================================

      final acknowledgeButton = find.widgetWithText(ElevatedButton, '알림 확인');

      expect(acknowledgeButton, findsOneWidget);

      await tester.ensureVisible(acknowledgeButton);
      await tester.tap(acknowledgeButton);

      await tester.pump();
      await tester.pump();

      // 알림 정상 제거
      expect(controller.currentEvent, isNull);
      expect(pollingService.pendingEventCount, 0);

      expect(hostKey.currentState!.isNotificationVisible, isFalse);

      expect(find.byType(AdminNotificationDialog), findsNothing);

      // ==========================================
      // 알림 확인 후 Tab 이동 정상 복원
      // ==========================================

      expect(productNameFocus.canRequestFocus, isTrue);
      expect(productPriceFocus.canRequestFocus, isTrue);
      expect(saveButtonFocus.canRequestFocus, isTrue);

      await tester.tap(find.byKey(productNameKey));

      await tester.pump();

      expect(productNameFocus.hasFocus, isTrue);

      // 상품명 → 판매가격
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);

      await tester.pump();

      expect(productPriceFocus.hasFocus, isTrue);

      // 판매가격 → 상품 저장 버튼
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);

      await tester.pump();

      expect(saveButtonFocus.hasFocus, isTrue);

      // ==========================================
      // Shift + Tab 역방향 이동 정상 복원
      // ==========================================

      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);

      try {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);

        await tester.pump();
      } finally {
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);

        await tester.pump();
      }

      expect(productPriceFocus.hasFocus, isTrue);
      expect(saveButtonFocus.hasFocus, isFalse);

      // 기존 입력값 유지
      expect(productNameController.text, '젊은할미 감자조림');

      expect(productPriceController.text, '5000');

      // 저장 버튼이 의도치 않게 실행되지 않음
      expect(saveCalls, 0);

      // 기존 저장 버튼 정상 작동 확인
      await tester.tap(find.byKey(saveButtonKey));

      await tester.pump();

      expect(saveCalls, 1);

      // Controller 중복 생성 방지
      expect(controllerCreateCalls, 1);

      // Polling 정상 유지
      expect(pollingService.status, AdminNotificationPollingStatus.polling);

      // 예외 발생 여부 확인
      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();

      await tester.pump();
    }
  });
  // ==========================================
  // 153-15-5-6-4-4-6단계:
  // 알림 확인 후 배경 조작 정상 복원 최종 검증
  //
  // 동일 관리자 작업 화면 유지
  // 알림 발생 및 확인 3회 반복
  // 배경 클릭, 스크롤, 포커스, 키보드 보호
  // 각 알림 확인 후 기존 작업 정상 재개
  // Controller 및 기존 화면 State 유지
  // ==========================================

  testWidgets('12. 반복 알림 발생 및 확인 후 배경 조작 정상 복원', (tester) async {
    const productNameKey = ValueKey('product_name');
    const saveButtonKey = ValueKey('save_button');
    const productListKey = ValueKey('product_list');

    final productNameFocus = FocusNode();
    final productNameController = TextEditingController();
    final scrollController = ScrollController();

    int saveCalls = 0;

    // 테스트 종료 시 자원 정리
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());

      productNameFocus.dispose();
      productNameController.dispose();
      scrollController.dispose();
    });

    await prepareHostTest(
      tester,
      home: Scaffold(
        appBar: AppBar(title: const Text('상품 관리 테스트')),
        body: Row(
          children: [
            SizedBox(
              width: 160,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    TextField(
                      key: productNameKey,
                      focusNode: productNameFocus,
                      controller: productNameController,
                      decoration: const InputDecoration(labelText: '상품명'),
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton(
                      key: saveButtonKey,
                      onPressed: () {
                        saveCalls++;
                      },
                      child: const Text('상품 저장'),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: ListView.builder(
                key: productListKey,
                controller: scrollController,
                itemCount: 100,
                itemExtent: 64,
                itemBuilder: (context, index) {
                  return ListTile(title: Text('젊은할미 반찬 ${index + 1}'));
                },
              ),
            ),
          ],
        ),
      ),
    );

    try {
      // 관리자 Polling 시작
      await startPollingForTest(tester);

      // 최초 관리자 작업 내용 입력
      await tester.enterText(find.byKey(productNameKey), '젊은할미 진미채볶음');

      await tester.pump();

      // 기존 입력 필드 State 보관
      final originalProductNameState = tester.state(find.byKey(productNameKey));

      // 기존 Navigator State 보관
      final originalNavigatorState = tester.state<NavigatorState>(
        find.byType(Navigator),
      );

      // 기존 스크롤 State 보관
      final originalScrollState = scrollController.position;

      // 배경 조작 위치 보관
      final productNamePosition = tester.getCenter(find.byKey(productNameKey));

      final saveButtonPosition = tester.getCenter(find.byKey(saveButtonKey));

      final listRect = tester.getRect(find.byKey(productListKey));

      // 팝업과 겹치지 않는 오른쪽 스크롤 위치
      final scrollPosition = Offset(listRect.right - 40, listRect.center.dy);

      // ==========================================
      // 알림 발생 및 확인 과정 3회 반복
      // ==========================================

      for (int i = 0; i < 3; i++) {
        final eventId = 11 + i;

        // 현재 관리자 작업 상태 보관
        final originalText = productNameController.text;
        final originalOffset = scrollController.offset;
        final originalSaveCalls = saveCalls;

        expect(productNameFocus.hasFocus, isTrue);

        // ==========================================
        // 신규 주문 또는 입금확인 요청 발생
        // ==========================================

        api.pages.add(
          polling_test.page([
            polling_test.event(eventId, payment: i == 1),
          ], eventId),
        );

        await tester.pump(const Duration(seconds: 3));

        await tester.pump();

        // 관리자 알림 정상 표시
        expect(controller.currentEvent?.id, eventId);

        expect(hostKey.currentState!.isNotificationVisible, isTrue);

        expect(find.byType(AdminNotificationDialog), findsOneWidget);

        // ==========================================
        // 배경 보호 기능 종합 검증
        // ==========================================

        // 배경 포커스 해제 및 접근 차단
        expect(productNameFocus.hasFocus, isFalse);
        expect(productNameFocus.canRequestFocus, isFalse);

        // 텍스트 입력 연결 해제
        expect(tester.testTextInput.hasAnyClients, isFalse);

        // 배경 저장 버튼 클릭 시도
        await tester.tapAt(saveButtonPosition);
        await tester.pump();

        expect(saveCalls, originalSaveCalls);

        // 배경 입력 필드 클릭 시도
        await tester.tapAt(productNamePosition);
        await tester.pump();

        expect(productNameFocus.hasFocus, isFalse);

        // 배경 키보드 입력 시도
        await tester.sendKeyEvent(LogicalKeyboardKey.backspace);

        await tester.sendKeyEvent(LogicalKeyboardKey.keyA);

        await tester.sendKeyEvent(LogicalKeyboardKey.tab);

        await tester.pump();

        expect(productNameController.text, originalText);

        expect(productNameFocus.hasFocus, isFalse);

        // 배경 터치 스크롤 시도
        await tester.dragFrom(scrollPosition, const Offset(0, -150));

        await tester.pumpAndSettle();

        expect(scrollController.offset, closeTo(originalOffset, 0.01));

        // 배경 마우스 휠 시도
        await tester.sendEventToBinding(
          PointerScrollEvent(
            position: scrollPosition,
            scrollDelta: const Offset(0, 150),
          ),
        );

        await tester.pump();

        expect(scrollController.offset, closeTo(originalOffset, 0.01));

        // 외부 조작으로 알림이 닫히지 않음
        expect(controller.currentEvent?.id, eventId);

        expect(pollingService.pendingEventCount, 1);

        // ==========================================
        // 관리자 알림 확인
        // ==========================================

        final acknowledgeButton = find.widgetWithText(ElevatedButton, '알림 확인');

        expect(acknowledgeButton, findsOneWidget);

        await tester.ensureVisible(acknowledgeButton);
        await tester.tap(acknowledgeButton);

        await tester.pump();
        await tester.pump();

        // 알림 및 배경 차단막 정상 제거
        expect(controller.currentEvent, isNull);
        expect(pollingService.pendingEventCount, 0);

        expect(hostKey.currentState!.isNotificationVisible, isFalse);

        expect(find.byType(AdminNotificationDialog), findsNothing);

        expect(
          find.byWidgetPredicate(
            (widget) =>
                widget is ModalBarrier &&
                widget.color == const Color(0x66000000) &&
                !widget.dismissible,
          ),
          findsNothing,
        );

        // 기존 입력값 및 스크롤 위치 유지
        expect(productNameController.text, originalText);

        expect(scrollController.offset, closeTo(originalOffset, 0.01));

        // ==========================================
        // 기존 관리자 작업 정상 복원 검증
        // ==========================================

        expect(productNameFocus.canRequestFocus, isTrue);

        // 저장 버튼 정상 작동 복원
        await tester.tap(find.byKey(saveButtonKey));
        await tester.pump();

        expect(saveCalls, originalSaveCalls + 1);

        // 터치 스크롤 정상 복원
        await tester.dragFrom(scrollPosition, const Offset(0, -150));

        await tester.pumpAndSettle();

        expect(scrollController.offset, greaterThan(originalOffset));

        // 마우스 휠 정상 복원
        final restoredOffset = scrollController.offset;

        await tester.sendEventToBinding(
          PointerScrollEvent(
            position: scrollPosition,
            scrollDelta: const Offset(0, 150),
          ),
        );

        await tester.pumpAndSettle();

        expect(scrollController.offset, greaterThan(restoredOffset));

        // 기존 입력 필드 정상 접근
        await tester.tap(find.byKey(productNameKey));
        await tester.pump();

        expect(productNameFocus.hasFocus, isTrue);

        expect(tester.testTextInput.hasAnyClients, isTrue);

        // 키보드 삭제 기능 정상 복원
        await tester.sendKeyEvent(LogicalKeyboardKey.backspace);

        await tester.pump();

        expect(productNameController.text, isNot(originalText));

        // 관리자 작업 내용 수정
        final updatedText = '젊은할미 진미채볶음 수정 ${i + 1}';

        await tester.enterText(find.byKey(productNameKey), updatedText);

        await tester.pump();

        expect(productNameController.text, updatedText);

        // ==========================================
        // 기존 화면 및 State 유지 확인
        // ==========================================

        expect(
          tester.state(find.byKey(productNameKey)),
          same(originalProductNameState),
        );

        expect(
          tester.state<NavigatorState>(find.byType(Navigator)),
          same(originalNavigatorState),
        );

        expect(scrollController.position, same(originalScrollState));

        // Controller 중복 생성 방지
        expect(controllerCreateCalls, 1);

        // Polling 정상 유지
        expect(pollingService.status, AdminNotificationPollingStatus.polling);

        expect(tester.takeException(), isNull);
      }

      // ==========================================
      // 반복 알림 3회 처리 최종 확인
      // ==========================================

      expect(saveCalls, 3);

      expect(productNameController.text, '젊은할미 진미채볶음 수정 3');

      expect(controller.currentEvent, isNull);
      expect(pollingService.pendingEventCount, 0);
      expect(pollingService.lastEventId, 13);

      expect(hostKey.currentState!.isNotificationVisible, isFalse);

      expect(find.text('상품 관리 테스트'), findsOneWidget);

      expect(find.text('알림 음성 활성화'), findsOneWidget);

      expect(controllerCreateCalls, 1);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();

      await tester.pump();
    }
  });
  // ==========================================
  // 153-15-5-6-4-5-1단계:
  // 관리자 알림 표시 중 ESC 키 보호
  //
  // 알림 발생 전 기존 ESC 단축키 정상 작동
  // 관리자 작업 화면에서 신규 주문 알림 발생
  // ESC 키 반복 입력
  // 기존 화면 및 입력값 보호
  // 관리자 알림 닫힘 방지
  // 알림 확인 후 ESC 단축키 정상 복원
  // ==========================================

  testWidgets('13. 관리자 알림 표시 중 ESC 키 보호', (tester) async {
    const productNameKey = ValueKey('product_name');

    final productNameFocus = FocusNode();
    final productNameController = TextEditingController();

    int escapeCalls = 0;

    // 테스트 종료 시 자원 정리
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());

      productNameFocus.dispose();
      productNameController.dispose();
    });

    await prepareHostTest(
      tester,
      home: Scaffold(
        appBar: AppBar(title: const Text('상품 수정 테스트')),
        body: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): () {
              escapeCalls++;
            },
          },
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 160,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: TextField(
                  key: productNameKey,
                  focusNode: productNameFocus,
                  controller: productNameController,
                  decoration: const InputDecoration(labelText: '상품명'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    try {
      // 관리자 Polling 시작
      await startPollingForTest(tester);

      // 기존 관리자 작업 내용 입력
      await tester.enterText(find.byKey(productNameKey), '젊은할미 우엉조림');

      await tester.pump();

      expect(productNameFocus.hasFocus, isTrue);

      // ==========================================
      // 알림 발생 전 ESC 단축키 정상 작동
      // ==========================================

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);

      await tester.pump();

      expect(escapeCalls, 1);

      // 기존 입력 필드 다시 포커스
      await tester.tap(find.byKey(productNameKey));

      await tester.pump();

      expect(productNameFocus.hasFocus, isTrue);

      // 기존 입력값 및 State 보관
      final originalText = productNameController.text;

      final originalProductNameState = tester.state(find.byKey(productNameKey));

      final originalNavigatorState = tester.state<NavigatorState>(
        find.byType(Navigator),
      );

      final originalRoute = ModalRoute.of(
        tester.element(find.byKey(productNameKey)),
      );

      expect(originalRoute, isNotNull);

      // ==========================================
      // 신규 주문 이벤트 발생
      // ==========================================

      api.pages.add(polling_test.page([polling_test.event(11)], 11));

      await tester.pump(const Duration(seconds: 3));

      await tester.pump();

      // 관리자 알림 정상 표시
      expect(controller.currentEvent?.id, 11);

      expect(hostKey.currentState!.isNotificationVisible, isTrue);

      expect(find.byType(AdminNotificationDialog), findsOneWidget);

      expect(productNameFocus.hasFocus, isFalse);

      // ==========================================
      // 알림 표시 중 ESC 키 반복 입력
      // ==========================================

      for (int i = 0; i < 5; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);

        await tester.pump();

        // 기존 ESC 단축키 실행 차단
        expect(escapeCalls, 1);

        // 현재 알림 유지
        expect(controller.currentEvent?.id, 11);

        expect(pollingService.pendingEventCount, 1);

        expect(hostKey.currentState!.isNotificationVisible, isTrue);

        expect(find.byType(AdminNotificationDialog), findsOneWidget);

        // 기존 작업 화면 유지
        expect(find.text('상품 수정 테스트'), findsOneWidget);

        // 기존 입력값 유지
        expect(productNameController.text, originalText);

        // 기존 입력 필드 State 유지
        expect(
          tester.state(find.byKey(productNameKey)),
          same(originalProductNameState),
        );

        // 기존 Navigator 유지
        expect(
          tester.state<NavigatorState>(find.byType(Navigator)),
          same(originalNavigatorState),
        );

        // 기존 Route 유지
        expect(
          ModalRoute.of(tester.element(find.byKey(productNameKey))),
          same(originalRoute),
        );

        expect(originalRoute!.isCurrent, isTrue);

        // 기존 입력 필드 포커스 접근 차단
        expect(productNameFocus.hasFocus, isFalse);

        expect(productNameFocus.canRequestFocus, isFalse);
      }

      // ==========================================
      // 관리자 알림 확인
      // ==========================================

      final acknowledgeButton = find.widgetWithText(ElevatedButton, '알림 확인');

      expect(acknowledgeButton, findsOneWidget);

      await tester.ensureVisible(acknowledgeButton);
      await tester.tap(acknowledgeButton);

      await tester.pump();
      await tester.pump();

      // 관리자 알림 정상 제거
      expect(controller.currentEvent, isNull);
      expect(pollingService.pendingEventCount, 0);

      expect(hostKey.currentState!.isNotificationVisible, isFalse);

      expect(find.byType(AdminNotificationDialog), findsNothing);

      // ==========================================
      // 알림 확인 후 ESC 단축키 정상 복원
      // ==========================================

      expect(productNameFocus.canRequestFocus, isTrue);

      await tester.tap(find.byKey(productNameKey));

      await tester.pump();

      expect(productNameFocus.hasFocus, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);

      await tester.pump();

      // 기존 ESC 단축키 정상 작동
      expect(escapeCalls, 2);

      // 기존 입력값 유지
      expect(productNameController.text, originalText);

      // 기존 입력 필드 State 유지
      expect(
        tester.state(find.byKey(productNameKey)),
        same(originalProductNameState),
      );

      // 기존 Navigator 유지
      expect(
        tester.state<NavigatorState>(find.byType(Navigator)),
        same(originalNavigatorState),
      );

      // 기존 Route 유지
      expect(
        ModalRoute.of(tester.element(find.byKey(productNameKey))),
        same(originalRoute),
      );

      // Controller 중복 생성 방지
      expect(controllerCreateCalls, 1);

      // Polling 정상 유지
      expect(pollingService.status, AdminNotificationPollingStatus.polling);

      // 예외 발생 여부 확인
      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();

      await tester.pump();
    }
  });
  // ==========================================
  // 153-15-5-6-4-5-2단계:
  // BrowserBack 및 GoBack 키 보호 검증
  //
  // 알림 발생 전 기존 뒤로가기 단축키 정상 작동
  // 관리자 알림 표시 중 뒤로가기 키 차단
  // 키 이벤트 처리 여부 확인
  // 기존 입력값 및 Navigator 유지
  // 알림 확인 후 기존 단축키 정상 복원
  // ==========================================

  testWidgets('14. 관리자 알림 표시 중 BrowserBack 및 GoBack 키 보호', (tester) async {
    const productNameKey = ValueKey('product_name');

    final productNameFocus = FocusNode();
    final productNameController = TextEditingController();

    int browserBackCalls = 0;
    int goBackCalls = 0;

    // 테스트 종료 시 자원 정리
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());

      productNameFocus.dispose();
      productNameController.dispose();
    });

    await prepareHostTest(
      tester,
      home: Scaffold(
        appBar: AppBar(title: const Text('상품 수정 테스트')),
        body: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.browserBack): () {
              browserBackCalls++;
            },
            const SingleActivator(LogicalKeyboardKey.goBack): () {
              goBackCalls++;
            },
          },
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 160,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: TextField(
                  key: productNameKey,
                  focusNode: productNameFocus,
                  controller: productNameController,
                  decoration: const InputDecoration(labelText: '상품명'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    try {
      // 관리자 Polling 시작
      await startPollingForTest(tester);

      // 기존 관리자 작업 내용 입력
      await tester.enterText(find.byKey(productNameKey), '젊은할미 연근조림');

      await tester.pump();

      expect(productNameFocus.hasFocus, isTrue);

      // ==========================================
      // 알림 발생 전 뒤로가기 단축키 정상 확인
      // ==========================================

      await tester.sendKeyEvent(
        LogicalKeyboardKey.browserBack,
        platform: 'web',
        physicalKey: PhysicalKeyboardKey.browserBack,
      );

      await tester.pump();

      expect(browserBackCalls, 1);
      expect(goBackCalls, 0);

      await tester.sendKeyEvent(
        LogicalKeyboardKey.goBack,
        platform: 'web',
        physicalKey: PhysicalKeyboardKey.browserBack,
      );

      await tester.pump();

      expect(browserBackCalls, 1);
      expect(goBackCalls, 1);

      // 기존 작업 상태 보관
      final originalText = productNameController.text;

      final originalProductNameState = tester.state(find.byKey(productNameKey));

      final originalNavigatorState = tester.state<NavigatorState>(
        find.byType(Navigator),
      );

      final originalRoute = ModalRoute.of(
        tester.element(find.byKey(productNameKey)),
      );

      expect(originalRoute, isNotNull);

      // ==========================================
      // 신규 주문 이벤트 발생
      // ==========================================

      api.pages.add(polling_test.page([polling_test.event(11)], 11));

      await tester.pump(const Duration(seconds: 3));

      await tester.pump();

      // 관리자 알림 정상 표시
      expect(controller.currentEvent?.id, 11);

      expect(hostKey.currentState!.isNotificationVisible, isTrue);

      expect(find.byType(AdminNotificationDialog), findsOneWidget);

      // ==========================================
      // 기존 작업 상태 보호 공통 검증 함수
      // ==========================================

      void verifyProtectedState() {
        // 기존 단축키 실행 차단
        expect(browserBackCalls, 1);
        expect(goBackCalls, 1);

        // 기존 알림 유지
        expect(controller.currentEvent?.id, 11);
        expect(pollingService.pendingEventCount, 1);

        expect(hostKey.currentState!.isNotificationVisible, isTrue);

        expect(find.byType(AdminNotificationDialog), findsOneWidget);

        // 기존 작업 화면 유지
        expect(find.text('상품 수정 테스트'), findsOneWidget);

        // 기존 입력값 유지
        expect(productNameController.text, originalText);

        // 기존 입력 필드 포커스 차단
        expect(productNameFocus.hasFocus, isFalse);
        expect(productNameFocus.canRequestFocus, isFalse);

        // 기존 입력 필드 State 유지
        expect(
          tester.state(find.byKey(productNameKey)),
          same(originalProductNameState),
        );

        // 기존 Navigator 유지
        expect(
          tester.state<NavigatorState>(find.byType(Navigator)),
          same(originalNavigatorState),
        );

        // 기존 Route 유지
        expect(
          ModalRoute.of(tester.element(find.byKey(productNameKey))),
          same(originalRoute),
        );

        expect(originalRoute!.isCurrent, isTrue);
      }

      verifyProtectedState();

      // ==========================================
      // BrowserBack 및 GoBack 반복 입력
      // ==========================================

      for (int i = 0; i < 5; i++) {
        // BrowserBack 키 입력
        final browserBackHandled = await tester.sendKeyEvent(
          LogicalKeyboardKey.browserBack,
          platform: 'web',
          physicalKey: PhysicalKeyboardKey.browserBack,
        );

        await tester.pump();

        // 키 이벤트 처리 여부 확인
        expect(browserBackHandled, isTrue);

        verifyProtectedState();

        final goBackHandled = await tester.sendKeyEvent(
          LogicalKeyboardKey.goBack,
          platform: 'web',
          physicalKey: PhysicalKeyboardKey.browserBack,
        );

        await tester.pump();

        // 키 이벤트 처리 여부 확인
        expect(goBackHandled, isTrue);

        verifyProtectedState();
      }

      // ==========================================
      // 관리자 알림 확인
      // ==========================================

      final acknowledgeButton = find.widgetWithText(ElevatedButton, '알림 확인');

      expect(acknowledgeButton, findsOneWidget);

      await tester.ensureVisible(acknowledgeButton);
      await tester.tap(acknowledgeButton);

      await tester.pump();
      await tester.pump();

      // 관리자 알림 정상 제거
      expect(controller.currentEvent, isNull);
      expect(pollingService.pendingEventCount, 0);

      expect(hostKey.currentState!.isNotificationVisible, isFalse);

      expect(find.byType(AdminNotificationDialog), findsNothing);

      // ==========================================
      // 알림 확인 후 기존 단축키 정상 복원
      // ==========================================

      expect(productNameFocus.canRequestFocus, isTrue);

      await tester.tap(find.byKey(productNameKey));

      await tester.pump();

      expect(productNameFocus.hasFocus, isTrue);

      await tester.sendKeyEvent(
        LogicalKeyboardKey.browserBack,
        platform: 'web',
        physicalKey: PhysicalKeyboardKey.browserBack,
      );

      await tester.pump();

      expect(browserBackCalls, 2);
      expect(goBackCalls, 1);

      await tester.sendKeyEvent(
        LogicalKeyboardKey.goBack,
        platform: 'web',
        physicalKey: PhysicalKeyboardKey.browserBack,
      );

      await tester.pump();

      expect(browserBackCalls, 2);
      expect(goBackCalls, 2);

      // 기존 입력값 유지
      expect(productNameController.text, originalText);

      // 기존 입력 필드 State 유지
      expect(
        tester.state(find.byKey(productNameKey)),
        same(originalProductNameState),
      );

      // 기존 Navigator 유지
      expect(
        tester.state<NavigatorState>(find.byType(Navigator)),
        same(originalNavigatorState),
      );

      // 기존 Route 유지
      expect(
        ModalRoute.of(tester.element(find.byKey(productNameKey))),
        same(originalRoute),
      );

      // Controller 중복 생성 방지
      expect(controllerCreateCalls, 1);

      // Polling 정상 유지
      expect(pollingService.status, AdminNotificationPollingStatus.polling);

      // 예외 발생 여부 확인
      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();

      await tester.pump();
    }
  });
  // ==========================================
  // 153-15-5-6-4-5-3단계:
  // Alt + 왼쪽 방향키 보호 검증
  //
  // 알림 발생 전 기존 단축키 정상 작동
  // 알림 표시 중 Alt + 왼쪽 방향키 차단
  // 키 이벤트 처리 여부 확인
  // 기존 화면 및 입력값 유지
  // 알림 확인 후 단축키 정상 복원
  // ==========================================

  testWidgets('15. 관리자 알림 표시 중 Alt + 왼쪽 방향키 보호', (tester) async {
    const productNameKey = ValueKey('product_name');

    final productNameFocus = FocusNode();
    final productNameController = TextEditingController();

    int altBackCalls = 0;

    // 테스트 종료 시 자원 정리
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());

      productNameFocus.dispose();
      productNameController.dispose();
    });

    await prepareHostTest(
      tester,
      home: Scaffold(
        appBar: AppBar(title: const Text('상품 수정 테스트')),
        body: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.arrowLeft, alt: true): () {
              altBackCalls++;
            },
          },
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 160,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: TextField(
                  key: productNameKey,
                  focusNode: productNameFocus,
                  controller: productNameController,
                  decoration: const InputDecoration(labelText: '상품명'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    // ==========================================
    // Alt + 왼쪽 방향키 입력 공통 함수
    // ==========================================

    Future<bool> sendAltBack() async {
      await tester.sendKeyDownEvent(
        LogicalKeyboardKey.altLeft,
        platform: 'web',
        physicalKey: PhysicalKeyboardKey.altLeft,
      );

      try {
        final handled = await tester.sendKeyEvent(
          LogicalKeyboardKey.arrowLeft,
          platform: 'web',
          physicalKey: PhysicalKeyboardKey.arrowLeft,
        );

        await tester.pump();

        return handled;
      } finally {
        // Alt 키가 눌린 상태로 남지 않도록 정리
        await tester.sendKeyUpEvent(
          LogicalKeyboardKey.altLeft,
          platform: 'web',
          physicalKey: PhysicalKeyboardKey.altLeft,
        );

        await tester.pump();
      }
    }

    try {
      // 관리자 Polling 시작
      await startPollingForTest(tester);

      // 기존 관리자 작업 내용 입력
      await tester.enterText(find.byKey(productNameKey), '젊은할미 꽈리고추멸치볶음');

      await tester.pump();

      expect(productNameFocus.hasFocus, isTrue);

      // ==========================================
      // 알림 발생 전 단축키 정상 작동
      // ==========================================

      await sendAltBack();

      expect(altBackCalls, 1);

      expect(HardwareKeyboard.instance.isAltPressed, isFalse);

      // 기존 작업 상태 보관
      final originalText = productNameController.text;

      final originalProductNameState = tester.state(find.byKey(productNameKey));

      final originalNavigatorState = tester.state<NavigatorState>(
        find.byType(Navigator),
      );

      final originalRoute = ModalRoute.of(
        tester.element(find.byKey(productNameKey)),
      );

      expect(originalRoute, isNotNull);

      // ==========================================
      // 신규 주문 이벤트 발생
      // ==========================================

      api.pages.add(polling_test.page([polling_test.event(11)], 11));

      await tester.pump(const Duration(seconds: 3));

      await tester.pump();

      expect(controller.currentEvent?.id, 11);

      expect(hostKey.currentState!.isNotificationVisible, isTrue);

      expect(find.byType(AdminNotificationDialog), findsOneWidget);

      // ==========================================
      // 알림 표시 중 Alt + 왼쪽 방향키 반복
      // ==========================================

      for (int i = 0; i < 5; i++) {
        final handled = await sendAltBack();

        // 키 이벤트 처리 여부 확인
        expect(handled, isTrue);

        // 기존 단축키 실행 차단
        expect(altBackCalls, 1);

        // Alt 키 정상 해제
        expect(HardwareKeyboard.instance.isAltPressed, isFalse);

        // 기존 알림 유지
        expect(controller.currentEvent?.id, 11);
        expect(pollingService.pendingEventCount, 1);

        expect(hostKey.currentState!.isNotificationVisible, isTrue);

        expect(find.byType(AdminNotificationDialog), findsOneWidget);

        // 기존 작업 화면 유지
        expect(find.text('상품 수정 테스트'), findsOneWidget);

        // 기존 입력값 유지
        expect(productNameController.text, originalText);

        // 배경 포커스 접근 차단
        expect(productNameFocus.hasFocus, isFalse);
        expect(productNameFocus.canRequestFocus, isFalse);

        // 기존 입력 필드 State 유지
        expect(
          tester.state(find.byKey(productNameKey)),
          same(originalProductNameState),
        );

        // 기존 Navigator 유지
        expect(
          tester.state<NavigatorState>(find.byType(Navigator)),
          same(originalNavigatorState),
        );

        // 기존 Route 유지
        expect(
          ModalRoute.of(tester.element(find.byKey(productNameKey))),
          same(originalRoute),
        );

        expect(originalRoute!.isCurrent, isTrue);
      }

      // ==========================================
      // 관리자 알림 확인
      // ==========================================

      final acknowledgeButton = find.widgetWithText(ElevatedButton, '알림 확인');

      expect(acknowledgeButton, findsOneWidget);

      await tester.ensureVisible(acknowledgeButton);
      await tester.tap(acknowledgeButton);

      await tester.pump();
      await tester.pump();

      // 관리자 알림 정상 제거
      expect(controller.currentEvent, isNull);
      expect(pollingService.pendingEventCount, 0);

      expect(hostKey.currentState!.isNotificationVisible, isFalse);

      expect(find.byType(AdminNotificationDialog), findsNothing);

      // ==========================================
      // 알림 확인 후 단축키 정상 복원
      // ==========================================

      expect(productNameFocus.canRequestFocus, isTrue);

      await tester.tap(find.byKey(productNameKey));

      await tester.pump();

      expect(productNameFocus.hasFocus, isTrue);

      await sendAltBack();

      // 기존 단축키 정상 실행
      expect(altBackCalls, 2);

      // Alt 키 정상 해제
      expect(HardwareKeyboard.instance.isAltPressed, isFalse);

      // 기존 입력값 유지
      expect(productNameController.text, originalText);

      // 기존 입력 필드 State 유지
      expect(
        tester.state(find.byKey(productNameKey)),
        same(originalProductNameState),
      );

      // 기존 Navigator 유지
      expect(
        tester.state<NavigatorState>(find.byType(Navigator)),
        same(originalNavigatorState),
      );

      // 기존 Route 유지
      expect(
        ModalRoute.of(tester.element(find.byKey(productNameKey))),
        same(originalRoute),
      );

      // Controller 중복 생성 방지
      expect(controllerCreateCalls, 1);

      // Polling 정상 유지
      expect(pollingService.status, AdminNotificationPollingStatus.polling);

      // 예외 발생 여부 확인
      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();

      await tester.pump();
    }
  });
  // ==========================================
  // 153-15-5-6-4-5-6단계:
  // 알림 확인 후 뒤로가기 정상 복원
  //
  // 실제 Host 및 BackGuard 연결
  // MaterialApp 이전 BackGuard 등록
  // 기존 관리자 화면 이동
  // 신규 주문 알림 발생
  // Flutter 뒤로가기 차단
  // 실제 알림 확인 버튼 실행
  // 기존 뒤로가기 기능 정상 복원
  // ==========================================

  testWidgets('16. 실제 Host 알림 확인 후 Flutter 뒤로가기 정상 복원', (tester) async {
    const productNameKey = ValueKey('product_name');

    final productNameController = TextEditingController();

    int visibilityCheckCalls = 0;

    // ==========================================
    // MaterialApp 생성 전 BackGuard 등록
    // 기존 main.dart와 동일한 등록 순서
    // ==========================================

    final guard = AdminNotificationBackGuard.forTesting(
      isWeb: true,
      isNotificationVisible: () {
        visibilityCheckCalls++;

        return hostKey.currentState?.isNotificationVisible ?? false;
      },
    );

    guard.register();

    // 테스트 종료 시 자원 정리
    addTearDown(() async {
      guard.dispose();

      await tester.pumpWidget(const SizedBox.shrink());

      productNameController.dispose();
    });

    await prepareHostTest(
      tester,
      home: Scaffold(
        appBar: AppBar(title: const Text('할미샵 메인 테스트')),
        body: Builder(
          builder: (context) {
            return Center(
              child: ElevatedButton(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (context) {
                        return Scaffold(
                          appBar: AppBar(title: const Text('관리자센터 테스트')),
                          body: Center(
                            child: ElevatedButton(
                              onPressed: () {
                                Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (context) {
                                      return Scaffold(
                                        appBar: AppBar(
                                          title: const Text('상품 수정 테스트'),
                                        ),
                                        body: Padding(
                                          padding: const EdgeInsets.all(16),
                                          child: TextField(
                                            key: productNameKey,
                                            controller: productNameController,
                                            decoration: const InputDecoration(
                                              labelText: '상품명',
                                            ),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                );
                              },
                              child: const Text('상품 수정 이동'),
                            ),
                          ),
                        );
                      },
                    ),
                  );
                },
                child: const Text('관리자센터 이동'),
              ),
            );
          },
        ),
      ),
    );

    try {
      // 관리자 Polling 시작
      await startPollingForTest(tester);

      // ==========================================
      // 메인 → 관리자센터 → 상품 수정 화면
      // ==========================================

      await tester.tap(find.text('관리자센터 이동'));

      await tester.pumpAndSettle();

      expect(find.text('관리자센터 테스트'), findsOneWidget);

      await tester.tap(find.text('상품 수정 이동'));

      await tester.pumpAndSettle();

      expect(find.text('상품 수정 테스트'), findsOneWidget);

      // ==========================================
      // 기존 관리자 작업 내용 입력
      // ==========================================

      await tester.enterText(find.byKey(productNameKey), '젊은할미 돼지고기장조림');

      await tester.pump();

      final originalText = productNameController.text;

      final originalNavigator = tester.state<NavigatorState>(
        find.byType(Navigator),
      );

      final originalRoute = ModalRoute.of(
        tester.element(find.byKey(productNameKey)),
      )!;

      final originalProductNameState = tester.state(find.byKey(productNameKey));

      expect(originalNavigator.canPop(), isTrue);
      expect(originalRoute.isCurrent, isTrue);

      expect(hostKey.currentState!.isNotificationVisible, isFalse);

      // ==========================================
      // 신규 주문 이벤트 발생
      // ==========================================

      api.pages.add(polling_test.page([polling_test.event(11)], 11));

      await tester.pump(const Duration(seconds: 3));

      await tester.pump();

      // 실제 Host 알림 표시 확인
      expect(controller.currentEvent?.id, 11);
      expect(pollingService.pendingEventCount, 1);

      expect(hostKey.currentState!.isNotificationVisible, isTrue);

      expect(find.byType(AdminNotificationDialog), findsOneWidget);

      final originalVisibilityCheckCalls = visibilityCheckCalls;

      // ==========================================
      // 실제 Flutter 뒤로가기 이벤트 차단
      // ==========================================

      for (int i = 0; i < 3; i++) {
        final handled = await WidgetsBinding.instance.handlePopRoute();

        await tester.pumpAndSettle();

        expect(handled, isTrue);

        expect(visibilityCheckCalls, originalVisibilityCheckCalls + i + 1);

        // 알림 유지
        expect(controller.currentEvent?.id, 11);
        expect(pollingService.pendingEventCount, 1);

        expect(hostKey.currentState!.isNotificationVisible, isTrue);

        expect(find.byType(AdminNotificationDialog), findsOneWidget);

        // 기존 작업 화면 유지
        expect(find.text('상품 수정 테스트'), findsOneWidget);

        // 기존 입력값 유지
        expect(productNameController.text, originalText);

        // 기존 Navigator 유지
        expect(
          tester.state<NavigatorState>(find.byType(Navigator)),
          same(originalNavigator),
        );

        // 기존 Route 유지
        expect(
          ModalRoute.of(tester.element(find.byKey(productNameKey))),
          same(originalRoute),
        );

        expect(originalRoute.isCurrent, isTrue);

        // 기존 입력 필드 State 유지
        expect(
          tester.state(find.byKey(productNameKey)),
          same(originalProductNameState),
        );

        expect(tester.takeException(), isNull);
      }

      // ==========================================
      // 실제 관리자 알림 확인 버튼 실행
      // ==========================================

      final acknowledgeButton = find.widgetWithText(ElevatedButton, '알림 확인');

      expect(acknowledgeButton, findsOneWidget);

      await tester.ensureVisible(acknowledgeButton);
      await tester.tap(acknowledgeButton);

      await tester.pump();
      await tester.pump();

      // 알림 정상 제거
      expect(controller.currentEvent, isNull);
      expect(pollingService.pendingEventCount, 0);

      expect(hostKey.currentState!.isNotificationVisible, isFalse);

      expect(find.byType(AdminNotificationDialog), findsNothing);

      // 기존 작업 내용 유지
      expect(productNameController.text, originalText);

      expect(originalRoute.isCurrent, isTrue);

      // ==========================================
      // 알림 확인 후 Flutter 뒤로가기 정상 복원
      // 상품 수정 → 관리자센터
      // ==========================================

      final firstBackHandled = await WidgetsBinding.instance.handlePopRoute();

      await tester.pumpAndSettle();

      expect(firstBackHandled, isTrue);

      expect(visibilityCheckCalls, originalVisibilityCheckCalls + 4);

      expect(find.text('상품 수정 테스트'), findsNothing);

      expect(find.text('관리자센터 테스트'), findsOneWidget);

      expect(originalRoute.isCurrent, isFalse);

      expect(
        tester.state<NavigatorState>(find.byType(Navigator)),
        same(originalNavigator),
      );

      expect(originalNavigator.canPop(), isTrue);

      // ==========================================
      // 관리자센터 → 할미샵 메인
      // ==========================================

      final secondBackHandled = await WidgetsBinding.instance.handlePopRoute();

      await tester.pumpAndSettle();

      expect(secondBackHandled, isTrue);

      expect(visibilityCheckCalls, originalVisibilityCheckCalls + 5);

      expect(find.text('관리자센터 테스트'), findsNothing);

      expect(find.text('할미샵 메인 테스트'), findsOneWidget);

      expect(originalNavigator.canPop(), isFalse);

      // ==========================================
      // 최종 상태 검증
      // ==========================================

      expect(
        tester.state<NavigatorState>(find.byType(Navigator)),
        same(originalNavigator),
      );

      expect(controller.currentEvent, isNull);
      expect(pollingService.pendingEventCount, 0);

      expect(hostKey.currentState!.isNotificationVisible, isFalse);

      // Controller 중복 생성 방지
      expect(controllerCreateCalls, 1);

      // Polling 정상 유지
      expect(pollingService.status, AdminNotificationPollingStatus.polling);

      expect(tester.takeException(), isNull);
    } finally {
      guard.dispose();

      pollingService.stop();

      await tester.pump();
    }
  });
  // ==========================================
  // 153-15-5-6-4-6-1단계:
  // 전역 음성 활성화 버튼 표시 조건 검증
  //
  // Polling 시작 전 버튼 미표시
  // Polling 정상 시작 후 버튼 표시
  // 알림 발생 시 팝업 내부 버튼으로 전환
  // 알림 확인 후 전역 버튼 정상 복원
  // Polling 종료 후 버튼 제거
  // ==========================================

  testWidgets('17. 전역 음성 활성화 버튼 표시 조건 검증', (tester) async {
    await prepareHostTest(
      tester,
      home: Scaffold(
        appBar: AppBar(title: const Text('관리자 화면 테스트')),
        body: const Center(child: Text('기존 관리자 작업 화면')),
      ),
    );

    final activationButton = find.widgetWithText(ElevatedButton, '알림 음성 활성화');

    try {
      // ==========================================
      // Polling 시작 전
      // ==========================================

      expect(pollingService.status, AdminNotificationPollingStatus.stopped);

      expect(activationButton, findsNothing);

      expect(controller.isSoundUnlocked, isFalse);

      expect(soundService.unlockCalls, 0);
      expect(soundService.playCalls, isEmpty);

      // ==========================================
      // 관리자 Polling 정상 시작
      // ==========================================

      await startPollingForTest(tester);

      expect(activationButton, findsOneWidget);

      expect(find.byType(AdminNotificationDialog), findsNothing);

      // 활성화 버튼 사용 가능
      expect(
        tester.widget<ElevatedButton>(activationButton).onPressed,
        isNotNull,
      );

      expect(controller.canUnlockSound, isTrue);

      expect(controller.isSoundUnlocked, isFalse);

      // ==========================================
      // 신규 주문 알림 발생
      // ==========================================

      api.pages.add(polling_test.page([polling_test.event(11)], 11));

      await tester.pump(const Duration(seconds: 3));

      await tester.pump();

      expect(controller.currentEvent?.id, 11);

      expect(hostKey.currentState!.isNotificationVisible, isTrue);

      final notificationDialog = find.byType(AdminNotificationDialog);

      expect(notificationDialog, findsOneWidget);

      // 전체 활성화 버튼은 1개만 존재
      expect(activationButton, findsOneWidget);

      // 활성화 버튼이 팝업 내부에 존재
      expect(
        find.descendant(of: notificationDialog, matching: activationButton),
        findsOneWidget,
      );

      // 자동 음성 활성화 및 재생 방지
      expect(soundService.unlockCalls, 0);
      expect(soundService.playCalls, isEmpty);

      // ==========================================
      // 음성 활성화 없이 알림 확인
      // ==========================================

      final acknowledgeButton = find.widgetWithText(ElevatedButton, '알림 확인');

      expect(acknowledgeButton, findsOneWidget);

      await tester.ensureVisible(acknowledgeButton);

      await tester.tap(acknowledgeButton);

      await tester.pump();
      await tester.pump();

      expect(controller.currentEvent, isNull);
      expect(pollingService.pendingEventCount, 0);

      expect(hostKey.currentState!.isNotificationVisible, isFalse);

      expect(notificationDialog, findsNothing);

      // 전역 활성화 버튼 정상 복원
      expect(activationButton, findsOneWidget);

      expect(controller.canUnlockSound, isTrue);

      expect(controller.isSoundUnlocked, isFalse);

      // ==========================================
      // Polling 종료 후 버튼 제거
      // ==========================================

      pollingService.stop();

      await tester.pump();

      expect(pollingService.status, AdminNotificationPollingStatus.stopped);

      expect(activationButton, findsNothing);

      expect(find.text('기존 관리자 작업 화면'), findsOneWidget);

      expect(controllerCreateCalls, 1);

      expect(soundService.unlockCalls, 0);
      expect(soundService.playCalls, isEmpty);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();

      await tester.pump();
    }
  });
  // ==========================================
  // 153-15-5-6-4-6-2단계:
  // 전역 음성 활성화 및 상태 변경 검증
  //
  // 전역 음성 활성화 버튼 클릭
  // SoundService unlock 호출
  // Controller 음성 활성화 상태 변경
  // 활성화 완료 버튼 표시
  // 중복 활성화 방지
  // 기존 작업 화면 및 입력값 유지
  // ==========================================

  testWidgets('18. 전역 음성 활성화 및 상태 변경 검증', (tester) async {
    const productNameKey = ValueKey('product_name');

    final productNameController = TextEditingController();

    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());

      productNameController.dispose();
    });

    await prepareHostTest(
      tester,
      home: Scaffold(
        appBar: AppBar(title: const Text('상품 수정 테스트')),
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: TextField(
            key: productNameKey,
            controller: productNameController,
            decoration: const InputDecoration(labelText: '상품명'),
          ),
        ),
      ),
    );

    final activationButton = find.widgetWithText(ElevatedButton, '알림 음성 활성화');

    final activatedButton = find.widgetWithText(ElevatedButton, '알림 음성 ON');

    try {
      // ==========================================
      // 관리자 Polling 정상 시작
      // ==========================================

      await startPollingForTest(tester);

      // 기존 작업 내용 입력
      await tester.enterText(find.byKey(productNameKey), '젊은할미 연근조림');

      await tester.pump();

      final originalText = productNameController.text;

      final originalProductNameState = tester.state(find.byKey(productNameKey));

      final originalNavigator = tester.state<NavigatorState>(
        find.byType(Navigator),
      );

      // ==========================================
      // 음성 활성화 전 상태 확인
      // ==========================================

      expect(activationButton, findsOneWidget);
      expect(activatedButton, findsNothing);

      expect(controller.isSoundUnlocked, isFalse);
      expect(controller.isSoundUnlocking, isFalse);
      expect(controller.canUnlockSound, isTrue);

      expect(soundService.isUnlocked, isFalse);
      expect(soundService.unlockCalls, 0);
      expect(soundService.playCalls, isEmpty);

      expect(
        tester.widget<ElevatedButton>(activationButton).onPressed,
        isNotNull,
      );

      // ==========================================
      // 전역 음성 활성화 버튼 클릭
      // ==========================================

      await tester.tap(activationButton);

      await tester.pump();
      await tester.pumpAndSettle();

      // ==========================================
      // 음성 활성화 성공 확인
      // ==========================================

      expect(soundService.unlockCalls, 1);

      expect(soundService.isUnlocked, isTrue);
      expect(controller.isSoundUnlocked, isTrue);

      expect(controller.isSoundUnlocking, isFalse);
      expect(controller.canUnlockSound, isFalse);

      // 기존 활성화 버튼 제거
      expect(activationButton, findsNothing);

      // 활성화 완료 버튼 표시
      expect(activatedButton, findsOneWidget);

      // 활성화 완료 버튼 비활성화
      expect(tester.widget<ElevatedButton>(activatedButton).onPressed, isNull);

      // ==========================================
      // 중복 음성 활성화 방지
      // ==========================================

      for (int i = 0; i < 3; i++) {
        await tester.tap(activatedButton);

        await tester.pump();

        expect(soundService.unlockCalls, 1);

        expect(controller.isSoundUnlocked, isTrue);

        expect(controller.canUnlockSound, isFalse);

        expect(activatedButton, findsOneWidget);
      }

      // ==========================================
      // 알림이 없는 상태에서 음성 재생 방지
      // ==========================================

      expect(controller.currentEvent, isNull);
      expect(pollingService.pendingEventCount, 0);

      expect(soundService.playCalls, isEmpty);

      expect(find.byType(AdminNotificationDialog), findsNothing);

      expect(hostKey.currentState!.isNotificationVisible, isFalse);

      // ==========================================
      // 기존 작업 화면 및 입력값 유지
      // ==========================================

      expect(find.text('상품 수정 테스트'), findsOneWidget);

      expect(productNameController.text, originalText);

      expect(
        tester.state(find.byKey(productNameKey)),
        same(originalProductNameState),
      );

      expect(
        tester.state<NavigatorState>(find.byType(Navigator)),
        same(originalNavigator),
      );

      // Controller 중복 생성 방지
      expect(controllerCreateCalls, 1);

      // Polling 정상 유지
      expect(pollingService.status, AdminNotificationPollingStatus.polling);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();

      await tester.pump();
    }
  });
  // ==========================================
  // 153-15-5-6-4-6-3단계:
  // 활성화 이후 신규 주문 음성 재생 검증
  //
  // 전역 음성 활성화
  // 기존 관리자 작업 화면 유지
  // 신규 주문 이벤트 수신
  // 알림 팝업 자동 표시
  // 신규 주문 음성 자동 재생
  // 중복 재생 방지
  // 알림 확인 후 음성 활성화 상태 유지
  // ==========================================

  testWidgets('19. 전역 음성 활성화 이후 신규 주문 음성 자동 재생', (tester) async {
    const productNameKey = ValueKey('product_name');

    final productNameController = TextEditingController();

    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());

      productNameController.dispose();
    });

    await prepareHostTest(
      tester,
      home: Scaffold(
        appBar: AppBar(title: const Text('상품 수정 테스트')),
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: TextField(
            key: productNameKey,
            controller: productNameController,
            decoration: const InputDecoration(labelText: '상품명'),
          ),
        ),
      ),
    );

    final activationButton = find.widgetWithText(ElevatedButton, '알림 음성 활성화');

    final activatedButton = find.widgetWithText(ElevatedButton, '알림 음성 ON');

    try {
      // ==========================================
      // 관리자 Polling 정상 시작
      // ==========================================

      await startPollingForTest(tester);

      // ==========================================
      // 전역 음성 활성화
      // ==========================================

      expect(activationButton, findsOneWidget);

      await tester.tap(activationButton);

      await tester.pump();
      await tester.pumpAndSettle();

      expect(controller.isSoundUnlocked, isTrue);
      expect(soundService.isUnlocked, isTrue);
      expect(soundService.unlockCalls, 1);

      expect(activatedButton, findsOneWidget);

      // 아직 신규 주문이 없으므로 재생하지 않음
      expect(soundService.playCalls, isEmpty);

      // ==========================================
      // 기존 관리자 작업 내용 입력
      // ==========================================

      await tester.enterText(find.byKey(productNameKey), '젊은할미 고추장멸치볶음');

      await tester.pump();

      final originalText = productNameController.text;

      final originalProductNameState = tester.state(find.byKey(productNameKey));

      final originalNavigator = tester.state<NavigatorState>(
        find.byType(Navigator),
      );

      final originalRoute = ModalRoute.of(
        tester.element(find.byKey(productNameKey)),
      );

      expect(originalRoute, isNotNull);

      // ==========================================
      // 신규 주문 이벤트 발생
      // ==========================================

      api.pages.add(polling_test.page([polling_test.event(11)], 11));

      await tester.pump(const Duration(seconds: 3));

      await tester.pump();
      await tester.pump();

      // ==========================================
      // 신규 주문 알림 자동 표시
      // ==========================================

      expect(controller.currentEvent?.id, 11);
      expect(pollingService.pendingEventCount, 1);

      expect(hostKey.currentState!.isNotificationVisible, isTrue);

      expect(find.byType(AdminNotificationDialog), findsOneWidget);

      // 전역 음성 버튼 숨김
      expect(activatedButton, findsNothing);

      // 이미 활성화되어 있으므로
      // 팝업 내부 활성화 버튼도 미표시
      expect(activationButton, findsNothing);

      // ==========================================
      // 신규 주문 음성 자동 재생 확인
      // ==========================================

      expect(controller.isSoundUnlocked, isTrue);
      expect(soundService.unlockCalls, 1);

      expect(soundService.playCalls.length, 1);

      expect(
        soundService.playCalls.single,
        AdminNotificationEventType.newOrder,
      );

      expect(controller.playCount, 1);

      expect(controller.isRepeatTimerActive, isTrue);

      // ==========================================
      // 반복 재생 시간 이전 중복 재생 방지
      // ==========================================

      for (int i = 0; i < 5; i++) {
        await tester.pump(const Duration(seconds: 1));

        expect(soundService.playCalls.length, 1);
        expect(controller.playCount, 1);

        expect(soundService.unlockCalls, 1);

        expect(controller.currentEvent?.id, 11);

        expect(hostKey.currentState!.isNotificationVisible, isTrue);

        expect(productNameController.text, originalText);
      }

      // ==========================================
      // 기존 관리자 작업 화면 유지
      // ==========================================

      expect(find.text('상품 수정 테스트'), findsOneWidget);

      expect(
        tester.state(find.byKey(productNameKey)),
        same(originalProductNameState),
      );

      expect(
        tester.state<NavigatorState>(find.byType(Navigator)),
        same(originalNavigator),
      );

      expect(
        ModalRoute.of(tester.element(find.byKey(productNameKey))),
        same(originalRoute),
      );

      // ==========================================
      // 관리자 알림 확인
      // ==========================================

      final acknowledgeButton = find.widgetWithText(ElevatedButton, '알림 확인');

      expect(acknowledgeButton, findsOneWidget);

      await tester.ensureVisible(acknowledgeButton);
      await tester.tap(acknowledgeButton);

      await tester.pump();
      await tester.pump();

      expect(controller.currentEvent, isNull);
      expect(pollingService.pendingEventCount, 0);

      expect(hostKey.currentState!.isNotificationVisible, isFalse);

      expect(find.byType(AdminNotificationDialog), findsNothing);

      // 반복 재생 타이머 종료
      expect(controller.isRepeatTimerActive, isFalse);

      // ==========================================
      // 알림 확인 후 음성 활성화 상태 유지
      // ==========================================

      expect(controller.isSoundUnlocked, isTrue);
      expect(soundService.isUnlocked, isTrue);

      expect(activatedButton, findsOneWidget);
      expect(activationButton, findsNothing);

      expect(soundService.unlockCalls, 1);

      // 기존 입력값 유지
      expect(productNameController.text, originalText);

      // ==========================================
      // 알림 확인 이후 추가 재생 방지
      // ==========================================

      await tester.pump(const Duration(seconds: 35));

      await tester.pump();

      expect(soundService.playCalls.length, 1);

      expect(controller.currentEvent, isNull);

      expect(controller.isRepeatTimerActive, isFalse);

      expect(controller.isSoundUnlocked, isTrue);
      expect(activatedButton, findsOneWidget);

      expect(controllerCreateCalls, 1);

      expect(pollingService.status, AdminNotificationPollingStatus.polling);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();

      await tester.pump();
    }
  });
  // ==========================================
  // 153-15-5-6-4-6-4단계:
  // 팝업 내부 음성 활성화 검증
  //
  // 음성 미활성화 상태에서 입금확인 요청 수신
  // 알림 팝업 자동 표시
  // 음성 자동 재생 방지
  // 팝업 내부 음성 활성화 버튼 클릭
  // 현재 이벤트 음성 정상 재생
  // 기존 작업 화면 및 입력값 유지
  // 알림 확인 후 전역 음성 ON 유지
  // ==========================================

  testWidgets('20. 팝업 내부 음성 활성화 및 입금확인 음성 재생', (tester) async {
    const productNameKey = ValueKey('product_name');

    final productNameController = TextEditingController();

    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());

      productNameController.dispose();
    });

    await prepareHostTest(
      tester,
      home: Scaffold(
        appBar: AppBar(title: const Text('상품 수정 테스트')),
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: TextField(
            key: productNameKey,
            controller: productNameController,
            decoration: const InputDecoration(labelText: '상품명'),
          ),
        ),
      ),
    );

    final activationButton = find.widgetWithText(ElevatedButton, '알림 음성 활성화');

    final activatedButton = find.widgetWithText(ElevatedButton, '알림 음성 ON');

    final notificationDialog = find.byType(AdminNotificationDialog);

    try {
      // ==========================================
      // 관리자 Polling 정상 시작
      // ==========================================

      await startPollingForTest(tester);

      expect(activationButton, findsOneWidget);

      expect(controller.isSoundUnlocked, isFalse);
      expect(soundService.unlockCalls, 0);
      expect(soundService.playCalls, isEmpty);

      // ==========================================
      // 음성 활성화 없이 기존 관리자 작업 진행
      // ==========================================

      await tester.enterText(find.byKey(productNameKey), '젊은할미 진미채볶음');

      await tester.pump();

      final originalText = productNameController.text;

      final originalProductNameState = tester.state(find.byKey(productNameKey));

      final originalNavigator = tester.state<NavigatorState>(
        find.byType(Navigator),
      );

      final originalRoute = ModalRoute.of(
        tester.element(find.byKey(productNameKey)),
      );

      expect(originalRoute, isNotNull);

      // ==========================================
      // 입금확인 요청 이벤트 발생
      // ==========================================

      final paymentEvent = polling_test.event(11, payment: true);

      api.pages.add(polling_test.page([paymentEvent], 11));

      await tester.pump(const Duration(seconds: 3));

      await tester.pump();

      // ==========================================
      // 음성 미활성화 상태에서 팝업 표시
      // ==========================================

      expect(controller.currentEvent?.id, 11);

      expect(controller.currentEvent?.eventType, paymentEvent.eventType);

      expect(pollingService.pendingEventCount, 1);

      expect(hostKey.currentState!.isNotificationVisible, isTrue);

      expect(notificationDialog, findsOneWidget);

      expect(controller.isSoundUnlocked, isFalse);
      expect(soundService.unlockCalls, 0);
      expect(soundService.playCalls, isEmpty);
      expect(controller.playCount, 0);

      // ==========================================
      // 팝업 내부 음성 활성화 버튼 확인
      // ==========================================

      expect(activationButton, findsOneWidget);
      expect(activatedButton, findsNothing);

      final popupActivationButton = find.descendant(
        of: notificationDialog,
        matching: activationButton,
      );

      expect(popupActivationButton, findsOneWidget);

      expect(
        tester.widget<ElevatedButton>(popupActivationButton).onPressed,
        isNotNull,
      );

      // ==========================================
      // 팝업 내부 음성 활성화 버튼 클릭
      // ==========================================

      await tester.ensureVisible(popupActivationButton);

      await tester.tap(popupActivationButton);

      await tester.pump();
      await tester.pumpAndSettle();

      // ==========================================
      // 음성 활성화 및 현재 이벤트 재생 확인
      // ==========================================

      expect(soundService.unlockCalls, 1);

      expect(soundService.isUnlocked, isTrue);
      expect(controller.isSoundUnlocked, isTrue);

      expect(controller.isSoundUnlocking, isFalse);
      expect(controller.canUnlockSound, isFalse);

      expect(soundService.playCalls.length, 1);

      // 입금확인 요청에 해당하는 음성인지 확인
      expect(soundService.playCalls.single, paymentEvent.eventType);

      expect(controller.playCount, 1);

      expect(controller.isRepeatTimerActive, isTrue);

      // ==========================================
      // 활성화 후 팝업 내부 버튼 제거
      // ==========================================

      expect(activationButton, findsNothing);

      // 팝업 표시 중에는 전역 ON 버튼도 미표시
      expect(activatedButton, findsNothing);

      // 음성 활성화만으로 알림이 닫히면 안 됨
      expect(notificationDialog, findsOneWidget);

      expect(controller.currentEvent?.id, 11);
      expect(pollingService.pendingEventCount, 1);

      expect(hostKey.currentState!.isNotificationVisible, isTrue);

      // ==========================================
      // 기존 작업 화면 및 입력값 유지
      // ==========================================

      expect(find.text('상품 수정 테스트'), findsOneWidget);

      expect(productNameController.text, originalText);

      expect(
        tester.state(find.byKey(productNameKey)),
        same(originalProductNameState),
      );

      expect(
        tester.state<NavigatorState>(find.byType(Navigator)),
        same(originalNavigator),
      );

      expect(
        ModalRoute.of(tester.element(find.byKey(productNameKey))),
        same(originalRoute),
      );

      // ==========================================
      // 관리자 알림 확인
      // ==========================================

      final acknowledgeButton = find.widgetWithText(ElevatedButton, '알림 확인');

      expect(acknowledgeButton, findsOneWidget);

      await tester.ensureVisible(acknowledgeButton);

      await tester.tap(acknowledgeButton);

      await tester.pump();
      await tester.pump();

      expect(controller.currentEvent, isNull);
      expect(pollingService.pendingEventCount, 0);

      expect(notificationDialog, findsNothing);

      expect(hostKey.currentState!.isNotificationVisible, isFalse);

      expect(controller.isRepeatTimerActive, isFalse);

      // ==========================================
      // 전역 음성 활성화 상태 유지
      // ==========================================

      expect(controller.isSoundUnlocked, isTrue);
      expect(soundService.isUnlocked, isTrue);

      expect(activatedButton, findsOneWidget);
      expect(activationButton, findsNothing);

      expect(soundService.unlockCalls, 1);
      expect(soundService.playCalls.length, 1);

      expect(productNameController.text, originalText);

      expect(controllerCreateCalls, 1);

      expect(pollingService.status, AdminNotificationPollingStatus.polling);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();

      await tester.pump();
    }
  });
  // ==========================================
  // 153-15-5-6-4-6-5단계:
  // 음성 활성화 실패 및 재시도 검증
  //
  // 전역 음성 활성화 실패
  // 실패 후 활성화 버튼 유지
  // Polling 정상 유지
  // 신규 주문 알림 정상 표시
  // 팝업 내부 음성 활성화 재시도
  // 음성 활성화 및 재생 성공
  // 기존 작업 화면 및 입력값 유지
  // ==========================================

  testWidgets('21. 음성 활성화 실패 후 팝업 내부 재시도 성공', (tester) async {
    const productNameKey = ValueKey('product_name');

    final productNameController = TextEditingController();

    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());

      productNameController.dispose();
    });

    await prepareHostTest(
      tester,
      home: Scaffold(
        appBar: AppBar(title: const Text('상품 수정 테스트')),
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: TextField(
            key: productNameKey,
            controller: productNameController,
            decoration: const InputDecoration(labelText: '상품명'),
          ),
        ),
      ),
    );

    final activationButton = find.widgetWithText(ElevatedButton, '알림 음성 활성화');

    final activatedButton = find.widgetWithText(ElevatedButton, '알림 음성 ON');

    final notificationDialog = find.byType(AdminNotificationDialog);

    try {
      // ==========================================
      // 관리자 Polling 정상 시작
      // ==========================================

      await startPollingForTest(tester);

      await tester.enterText(find.byKey(productNameKey), '젊은할미 메추리알장조림');

      await tester.pump();

      final originalText = productNameController.text;

      final originalProductNameState = tester.state(find.byKey(productNameKey));

      final originalNavigator = tester.state<NavigatorState>(
        find.byType(Navigator),
      );

      // ==========================================
      // 음성 활성화 실패 환경 설정
      // ==========================================

      soundService.unlockResult = false;

      expect(activationButton, findsOneWidget);

      expect(controller.canUnlockSound, isTrue);
      expect(controller.isSoundUnlocked, isFalse);

      // 전역 음성 활성화 버튼 클릭
      await tester.tap(activationButton);

      await tester.pump();
      await tester.pumpAndSettle();

      // ==========================================
      // 음성 활성화 실패 확인
      // ==========================================

      expect(soundService.unlockCalls, 1);

      expect(soundService.isUnlocked, isFalse);
      expect(controller.isSoundUnlocked, isFalse);

      expect(controller.isSoundUnlocking, isFalse);

      // 실패 후 재시도 가능
      expect(controller.canUnlockSound, isTrue);

      expect(activationButton, findsOneWidget);
      expect(activatedButton, findsNothing);

      expect(
        tester.widget<ElevatedButton>(activationButton).onPressed,
        isNotNull,
      );

      // 음성 재생 없음
      expect(soundService.playCalls, isEmpty);

      // 활성화 실패가 Polling에 영향을 주면 안 됨
      expect(pollingService.status, AdminNotificationPollingStatus.polling);

      expect(productNameController.text, originalText);

      expect(tester.takeException(), isNull);

      // ==========================================
      // 음성 활성화 실패 상태에서 신규 주문 발생
      // ==========================================

      final newOrderEvent = polling_test.event(11);

      api.pages.add(polling_test.page([newOrderEvent], 11));

      await tester.pump(const Duration(seconds: 3));

      await tester.pump();

      // ==========================================
      // 음성 활성화 실패와 관계없이 알림 표시
      // ==========================================

      expect(controller.currentEvent?.id, 11);
      expect(pollingService.pendingEventCount, 1);

      expect(hostKey.currentState!.isNotificationVisible, isTrue);

      expect(notificationDialog, findsOneWidget);

      expect(controller.isSoundUnlocked, isFalse);
      expect(soundService.playCalls, isEmpty);
      expect(controller.playCount, 0);

      // 자동 활성화 재시도 방지
      expect(soundService.unlockCalls, 1);

      // ==========================================
      // 팝업 내부 음성 활성화 버튼 확인
      // ==========================================

      final popupActivationButton = find.descendant(
        of: notificationDialog,
        matching: activationButton,
      );

      expect(activationButton, findsOneWidget);
      expect(popupActivationButton, findsOneWidget);

      expect(
        tester.widget<ElevatedButton>(popupActivationButton).onPressed,
        isNotNull,
      );

      // ==========================================
      // 음성 활성화 성공 환경으로 변경
      // ==========================================

      soundService.unlockResult = true;

      // 팝업 내부 활성화 버튼으로 재시도
      await tester.ensureVisible(popupActivationButton);

      await tester.tap(popupActivationButton);

      await tester.pump();
      await tester.pumpAndSettle();

      // ==========================================
      // 음성 활성화 재시도 성공 확인
      // ==========================================

      expect(soundService.unlockCalls, 2);

      expect(soundService.isUnlocked, isTrue);
      expect(controller.isSoundUnlocked, isTrue);

      expect(controller.isSoundUnlocking, isFalse);
      expect(controller.canUnlockSound, isFalse);

      // 현재 신규 주문 음성 정상 재생
      expect(soundService.playCalls.length, 1);

      expect(soundService.playCalls.single, newOrderEvent.eventType);

      expect(controller.playCount, 1);

      expect(controller.isRepeatTimerActive, isTrue);

      // 활성화 버튼 제거
      expect(activationButton, findsNothing);

      // 활성화만으로 알림이 닫히면 안 됨
      expect(notificationDialog, findsOneWidget);
      expect(controller.currentEvent?.id, 11);
      expect(pollingService.pendingEventCount, 1);

      // ==========================================
      // 기존 관리자 작업 화면 및 입력값 유지
      // ==========================================

      expect(find.text('상품 수정 테스트'), findsOneWidget);

      expect(productNameController.text, originalText);

      expect(
        tester.state(find.byKey(productNameKey)),
        same(originalProductNameState),
      );

      expect(
        tester.state<NavigatorState>(find.byType(Navigator)),
        same(originalNavigator),
      );

      // ==========================================
      // 관리자 알림 확인
      // ==========================================

      final acknowledgeButton = find.widgetWithText(ElevatedButton, '알림 확인');

      expect(acknowledgeButton, findsOneWidget);

      await tester.ensureVisible(acknowledgeButton);
      await tester.tap(acknowledgeButton);

      await tester.pump();
      await tester.pump();

      expect(controller.currentEvent, isNull);
      expect(pollingService.pendingEventCount, 0);

      expect(notificationDialog, findsNothing);

      expect(hostKey.currentState!.isNotificationVisible, isFalse);

      expect(controller.isRepeatTimerActive, isFalse);

      // ==========================================
      // 재시도 성공 이후 전역 음성 ON 유지
      // ==========================================

      expect(controller.isSoundUnlocked, isTrue);
      expect(soundService.isUnlocked, isTrue);

      expect(activatedButton, findsOneWidget);
      expect(activationButton, findsNothing);

      expect(soundService.unlockCalls, 2);
      expect(soundService.playCalls.length, 1);

      expect(productNameController.text, originalText);

      expect(controllerCreateCalls, 1);

      expect(pollingService.status, AdminNotificationPollingStatus.polling);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();

      await tester.pump();
    }
  });
  // ==========================================
  // 153-15-5-6-4-6-6단계:
  // 중복 활성화 및 반복 재생 보호
  //
  // 음성 활성화 처리 중 중복 클릭 방지
  // 활성화 완료 후 신규 주문 수신
  // 30초 간격 최대 4회 재생
  // 최대 재생 횟수 초과 방지
  // 반복 재생 종료 후에도 팝업 유지
  // 알림 확인 후 전역 음성 ON 유지
  // ==========================================

  testWidgets('22. 음성 중복 활성화 및 최대 반복 재생 보호', (tester) async {
    await prepareHostTest(
      tester,
      home: Scaffold(
        appBar: AppBar(title: const Text('관리자 화면 테스트')),
        body: const Center(child: Text('기존 관리자 작업 화면')),
      ),
    );

    final activationButton = find.widgetWithText(ElevatedButton, '알림 음성 활성화');

    final activatingButton = find.widgetWithText(ElevatedButton, '음성 활성화 중...');

    final activatedButton = find.widgetWithText(ElevatedButton, '알림 음성 ON');

    final notificationDialog = find.byType(AdminNotificationDialog);

    final unlockCompleter = Completer<bool>();

    try {
      // ==========================================
      // 관리자 Polling 정상 시작
      // ==========================================

      await startPollingForTest(tester);

      expect(activationButton, findsOneWidget);

      // 음성 활성화 요청 완료 지연
      soundService.pendingUnlock = unlockCompleter;

      // ==========================================
      // 전역 음성 활성화 버튼 클릭
      // ==========================================

      await tester.tap(activationButton);

      await tester.pump();

      expect(soundService.unlockCalls, 1);

      expect(controller.isSoundUnlocking, isTrue);
      expect(controller.isSoundUnlocked, isFalse);
      expect(controller.canUnlockSound, isFalse);

      expect(activationButton, findsNothing);
      expect(activatingButton, findsOneWidget);
      expect(activatedButton, findsNothing);

      // 처리 중 버튼 비활성화 확인
      expect(tester.widget<ElevatedButton>(activatingButton).onPressed, isNull);

      // ==========================================
      // 활성화 처리 중 중복 클릭 방지
      // ==========================================

      for (int i = 0; i < 5; i++) {
        await tester.tap(activatingButton);

        await tester.pump(const Duration(milliseconds: 100));

        expect(soundService.unlockCalls, 1);

        expect(controller.isSoundUnlocking, isTrue);
        expect(controller.isSoundUnlocked, isFalse);
        expect(controller.canUnlockSound, isFalse);

        expect(soundService.playCalls, isEmpty);

        expect(activatingButton, findsOneWidget);
      }

      // ==========================================
      // 음성 활성화 요청 정상 완료
      // ==========================================

      unlockCompleter.complete(true);

      await tester.pump();
      await tester.pumpAndSettle();

      soundService.pendingUnlock = null;

      expect(soundService.unlockCalls, 1);

      expect(controller.isSoundUnlocking, isFalse);
      expect(controller.isSoundUnlocked, isTrue);
      expect(soundService.isUnlocked, isTrue);

      expect(activatingButton, findsNothing);
      expect(activationButton, findsNothing);
      expect(activatedButton, findsOneWidget);

      expect(soundService.playCalls, isEmpty);

      // ==========================================
      // 신규 주문 이벤트 발생
      // ==========================================

      final newOrderEvent = polling_test.event(11);

      api.pages.add(polling_test.page([newOrderEvent], 11));

      await tester.pump(const Duration(seconds: 3));

      await tester.pump();
      await tester.pump();

      expect(controller.currentEvent?.id, 11);
      expect(pollingService.pendingEventCount, 1);

      expect(notificationDialog, findsOneWidget);

      expect(hostKey.currentState!.isNotificationVisible, isTrue);

      // ==========================================
      // 최초 음성 재생 확인
      // ==========================================

      expect(soundService.playCalls.length, 1);
      expect(controller.playCount, 1);

      expect(soundService.playCalls.single, newOrderEvent.eventType);

      expect(controller.isRepeatTimerActive, isTrue);

      // ==========================================
      // 30초 간격 반복 재생 검증
      //
      // slot 1: 30초
      // slot 2: 60초
      // slot 3: 90초
      // ==========================================

      for (int slot = 1; slot <= 3; slot++) {
        final delay = controller.getDelayUntilSlot(slot);

        expect(delay, greaterThan(Duration.zero));

        await tester.pump(delay);

        await tester.pump();
        await tester.pump();

        // 최초 1회 + 반복 재생 횟수
        expect(soundService.playCalls.length, slot + 1);

        expect(controller.playCount, slot + 1);

        // 모든 재생이 신규 주문 음성인지 확인
        expect(
          soundService.playCalls.every(
            (type) => type == newOrderEvent.eventType,
          ),
          isTrue,
        );

        // 중복 음성 활성화 방지
        expect(soundService.unlockCalls, 1);

        // 동일한 알림 유지
        expect(controller.currentEvent?.id, 11);
        expect(pollingService.pendingEventCount, 1);

        expect(notificationDialog, findsOneWidget);

        expect(hostKey.currentState!.isNotificationVisible, isTrue);

        expect(controllerCreateCalls, 1);
      }

      // ==========================================
      // 최대 4회 재생 완료
      // ==========================================

      expect(soundService.playCalls.length, 4);
      expect(controller.playCount, 4);

      expect(controller.isRepeatScheduleCompleted, isTrue);

      expect(controller.isRepeatTimerActive, isFalse);

      // ==========================================
      // 최대 재생 횟수 초과 방지
      // ==========================================

      for (int i = 0; i < 3; i++) {
        await tester.pump(const Duration(seconds: 30));

        await tester.pump();

        expect(soundService.playCalls.length, 4);
        expect(controller.playCount, 4);

        expect(controller.isRepeatTimerActive, isFalse);

        // 반복 재생 종료 후에도 알림 유지
        expect(controller.currentEvent?.id, 11);
        expect(pollingService.pendingEventCount, 1);

        expect(notificationDialog, findsOneWidget);

        expect(hostKey.currentState!.isNotificationVisible, isTrue);
      }

      // ==========================================
      // 관리자 알림 확인
      // ==========================================

      final acknowledgeButton = find.widgetWithText(ElevatedButton, '알림 확인');

      expect(acknowledgeButton, findsOneWidget);

      await tester.ensureVisible(acknowledgeButton);

      await tester.tap(acknowledgeButton);

      await tester.pump();
      await tester.pump();

      expect(controller.currentEvent, isNull);
      expect(pollingService.pendingEventCount, 0);

      expect(notificationDialog, findsNothing);

      expect(hostKey.currentState!.isNotificationVisible, isFalse);

      // ==========================================
      // 알림 확인 후 전역 음성 ON 유지
      // ==========================================

      expect(controller.isSoundUnlocked, isTrue);
      expect(soundService.isUnlocked, isTrue);

      expect(activatedButton, findsOneWidget);

      expect(soundService.unlockCalls, 1);
      expect(soundService.playCalls.length, 4);

      expect(controller.isRepeatTimerActive, isFalse);

      expect(find.text('기존 관리자 작업 화면'), findsOneWidget);

      expect(controllerCreateCalls, 1);

      expect(pollingService.status, AdminNotificationPollingStatus.polling);

      expect(tester.takeException(), isNull);
    } finally {
      if (!unlockCompleter.isCompleted) {
        unlockCompleter.complete(false);
      }

      soundService.pendingUnlock = null;

      pollingService.stop();

      await tester.pump();
    }
  });
  // ==========================================
  // 153-15-5-6-4-6-7단계:
  // 관리자 화면 이동 시 음성 활성화 상태 유지
  //
  // 전역 음성 활성화
  // 관리자센터 화면 이동
  // 상품 수정 화면 이동
  // 기존 화면 이동 중 Controller 유지
  // 음성 활성화 상태 유지
  // 신규 주문 및 입금확인 음성 자동 재생
  // 메인 화면 복귀 후 음성 ON 유지
  // ==========================================

  testWidgets('23. 관리자 화면 이동 시 음성 활성화 상태 유지', (tester) async {
    const productNameKey = ValueKey('product_name');

    final productNameController = TextEditingController();

    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());

      productNameController.dispose();
    });

    await prepareHostTest(
      tester,
      home: Scaffold(
        appBar: AppBar(title: const Text('할미샵 메인 테스트')),
        body: Builder(
          builder: (context) {
            return Center(
              child: ElevatedButton(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (context) {
                        return Scaffold(
                          appBar: AppBar(title: const Text('관리자센터 테스트')),
                          body: Center(
                            child: ElevatedButton(
                              onPressed: () {
                                Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (context) {
                                      return Scaffold(
                                        appBar: AppBar(
                                          title: const Text('상품 수정 테스트'),
                                        ),
                                        body: Padding(
                                          padding: const EdgeInsets.all(16),
                                          child: TextField(
                                            key: productNameKey,
                                            controller: productNameController,
                                            decoration: const InputDecoration(
                                              labelText: '상품명',
                                            ),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                );
                              },
                              child: const Text('상품 수정 이동'),
                            ),
                          ),
                        );
                      },
                    ),
                  );
                },
                child: const Text('관리자센터 이동'),
              ),
            );
          },
        ),
      ),
    );

    final activationButton = find.widgetWithText(ElevatedButton, '알림 음성 활성화');

    final activatedButton = find.widgetWithText(ElevatedButton, '알림 음성 ON');

    final notificationDialog = find.byType(AdminNotificationDialog);

    try {
      // ==========================================
      // 관리자 Polling 정상 시작
      // ==========================================

      await startPollingForTest(tester);

      final originalController = controller;
      final originalHostState = hostKey.currentState;

      final originalNavigator = tester.state<NavigatorState>(
        find.byType(Navigator),
      );

      // ==========================================
      // 메인 화면에서 음성 활성화
      // ==========================================

      expect(activationButton, findsOneWidget);

      await tester.tap(activationButton);

      await tester.pump();
      await tester.pumpAndSettle();

      expect(controller.isSoundUnlocked, isTrue);
      expect(soundService.isUnlocked, isTrue);

      expect(soundService.unlockCalls, 1);
      expect(soundService.playCalls, isEmpty);

      expect(activatedButton, findsOneWidget);

      // ==========================================
      // 공통 음성 활성화 상태 검증 함수
      // ==========================================

      void verifySoundSession() {
        expect(controller, same(originalController));

        expect(hostKey.currentState, same(originalHostState));

        expect(
          tester.state<NavigatorState>(find.byType(Navigator)),
          same(originalNavigator),
        );

        expect(controllerCreateCalls, 1);

        expect(controller.isSoundUnlocked, isTrue);
        expect(soundService.isUnlocked, isTrue);

        expect(controller.isSoundUnlocking, isFalse);
        expect(controller.canUnlockSound, isFalse);

        expect(soundService.unlockCalls, 1);

        expect(pollingService.status, AdminNotificationPollingStatus.polling);
      }

      verifySoundSession();

      // ==========================================
      // 메인 → 관리자센터 이동
      // ==========================================

      await tester.tap(find.text('관리자센터 이동'));

      await tester.pumpAndSettle();

      expect(find.text('관리자센터 테스트'), findsOneWidget);

      expect(activatedButton, findsOneWidget);
      expect(activationButton, findsNothing);

      verifySoundSession();

      // ==========================================
      // 관리자센터 → 상품 수정 화면 이동
      // ==========================================

      await tester.tap(find.text('상품 수정 이동'));

      await tester.pumpAndSettle();

      expect(find.text('상품 수정 테스트'), findsOneWidget);

      expect(activatedButton, findsOneWidget);
      expect(activationButton, findsNothing);

      verifySoundSession();

      // ==========================================
      // 기존 상품 수정 내용 입력
      // ==========================================

      await tester.enterText(find.byKey(productNameKey), '젊은할미 우엉조림');

      await tester.pump();

      final originalText = productNameController.text;

      final originalProductNameState = tester.state(find.byKey(productNameKey));

      // ==========================================
      // 상품 수정 화면에서 신규 주문 발생
      // ==========================================

      final newOrderEvent = polling_test.event(11);

      api.pages.add(polling_test.page([newOrderEvent], 11));

      await tester.pump(const Duration(seconds: 3));

      await tester.pump();
      await tester.pump();

      expect(controller.currentEvent?.id, 11);
      expect(notificationDialog, findsOneWidget);

      expect(hostKey.currentState!.isNotificationVisible, isTrue);

      // 별도 활성화 없이 신규 주문 음성 재생
      expect(soundService.playCalls.length, 1);

      expect(soundService.playCalls.single, newOrderEvent.eventType);

      expect(controller.playCount, 1);

      expect(activationButton, findsNothing);
      expect(activatedButton, findsNothing);

      verifySoundSession();

      // ==========================================
      // 신규 주문 알림 확인
      // ==========================================

      final acknowledgeButton = find.widgetWithText(ElevatedButton, '알림 확인');

      await tester.ensureVisible(acknowledgeButton);
      await tester.tap(acknowledgeButton);

      await tester.pump();
      await tester.pump();

      expect(controller.currentEvent, isNull);
      expect(pollingService.pendingEventCount, 0);

      expect(notificationDialog, findsNothing);
      expect(activatedButton, findsOneWidget);

      expect(controller.isRepeatTimerActive, isFalse);

      // 기존 상품 수정 상태 유지
      expect(productNameController.text, originalText);

      expect(
        tester.state(find.byKey(productNameKey)),
        same(originalProductNameState),
      );

      verifySoundSession();

      // ==========================================
      // 상품 수정 → 관리자센터 복귀
      // ==========================================

      originalNavigator.pop();

      await tester.pumpAndSettle();

      expect(find.text('관리자센터 테스트'), findsOneWidget);

      expect(activatedButton, findsOneWidget);

      verifySoundSession();

      // ==========================================
      // 관리자센터에서 입금확인 요청 발생
      // ==========================================

      final paymentEvent = polling_test.event(12, payment: true);

      api.pages.add(polling_test.page([paymentEvent], 12));

      await tester.pump(const Duration(seconds: 3));

      await tester.pump();
      await tester.pump();

      expect(controller.currentEvent?.id, 12);

      expect(notificationDialog, findsOneWidget);

      expect(hostKey.currentState!.isNotificationVisible, isTrue);

      // 별도 활성화 없이 입금확인 음성 재생
      expect(soundService.playCalls.length, 2);

      expect(soundService.playCalls[0], newOrderEvent.eventType);

      expect(soundService.playCalls[1], paymentEvent.eventType);

      expect(controller.playCount, 1);

      verifySoundSession();

      // ==========================================
      // 입금확인 요청 알림 확인
      // ==========================================

      await tester.ensureVisible(acknowledgeButton);
      await tester.tap(acknowledgeButton);

      await tester.pump();
      await tester.pump();

      expect(controller.currentEvent, isNull);
      expect(pollingService.pendingEventCount, 0);

      expect(notificationDialog, findsNothing);
      expect(activatedButton, findsOneWidget);

      expect(controller.isRepeatTimerActive, isFalse);

      verifySoundSession();

      // ==========================================
      // 관리자센터 → 메인 화면 복귀
      // ==========================================

      originalNavigator.pop();

      await tester.pumpAndSettle();

      expect(find.text('할미샵 메인 테스트'), findsOneWidget);

      expect(activatedButton, findsOneWidget);
      expect(activationButton, findsNothing);

      verifySoundSession();

      // ==========================================
      // 최종 상태 검증
      // ==========================================

      expect(soundService.unlockCalls, 1);
      expect(soundService.playCalls.length, 2);

      expect(controller.currentEvent, isNull);
      expect(pollingService.pendingEventCount, 0);
      expect(pollingService.lastEventId, 12);

      expect(hostKey.currentState!.isNotificationVisible, isFalse);

      expect(controller.isRepeatTimerActive, isFalse);

      expect(controllerCreateCalls, 1);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();

      await tester.pump();
    }
  });
  // ==========================================
  // 153-15-5-6-4-7-1단계:
  // 다중 알림 순차 표시 및 유형별 음성 재생
  //
  // 전역 음성 활성화
  // 신규 주문 및 입금확인 이벤트 4건 수신
  // 단일 팝업 순차 표시
  // 이벤트별 올바른 음성 재생
  // 이전 이벤트 반복 재생 종료
  // 기존 작업 화면 및 입력값 유지
  // 전체 알림 확인 후 정상 복원
  // ==========================================

  testWidgets('24. 다중 알림 순차 표시 및 유형별 음성 재생', (tester) async {
    const productNameKey = ValueKey('product_name');

    final productNameController = TextEditingController();

    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());

      productNameController.dispose();
    });

    await prepareHostTest(
      tester,
      home: Scaffold(
        appBar: AppBar(title: const Text('상품 수정 테스트')),
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: TextField(
            key: productNameKey,
            controller: productNameController,
            decoration: const InputDecoration(labelText: '상품명'),
          ),
        ),
      ),
    );

    final activationButton = find.widgetWithText(ElevatedButton, '알림 음성 활성화');

    final activatedButton = find.widgetWithText(ElevatedButton, '알림 음성 ON');

    final acknowledgeButton = find.widgetWithText(ElevatedButton, '알림 확인');

    final notificationDialog = find.byType(AdminNotificationDialog);

    try {
      // ==========================================
      // 관리자 Polling 정상 시작
      // ==========================================

      await startPollingForTest(tester);

      // ==========================================
      // 전역 음성 활성화
      // ==========================================

      await tester.tap(activationButton);

      await tester.pump();
      await tester.pumpAndSettle();

      expect(controller.isSoundUnlocked, isTrue);
      expect(soundService.isUnlocked, isTrue);

      expect(soundService.unlockCalls, 1);
      expect(soundService.playCalls, isEmpty);

      expect(activatedButton, findsOneWidget);

      // ==========================================
      // 기존 관리자 작업 내용 입력
      // ==========================================

      await tester.enterText(find.byKey(productNameKey), '젊은할미 소고기장조림');

      await tester.pump();

      final originalText = productNameController.text;

      final originalProductNameState = tester.state(find.byKey(productNameKey));

      final originalNavigator = tester.state<NavigatorState>(
        find.byType(Navigator),
      );

      final originalController = controller;
      final originalHostState = hostKey.currentState;

      // ==========================================
      // 다중 알림 이벤트 4건 생성
      // ==========================================

      final events = [
        polling_test.event(11),
        polling_test.event(12, payment: true),
        polling_test.event(13),
        polling_test.event(14, payment: true),
      ];

      api.pages.add(polling_test.page(events, 14));

      await tester.pump(const Duration(seconds: 3));

      await tester.pump();
      await tester.pump();

      // ==========================================
      // 최초 이벤트 및 대기열 확인
      // ==========================================

      expect(controller.currentEvent?.id, 11);

      expect(pollingService.pendingEventCount, 4);
      expect(pollingService.lastEventId, 14);

      expect(notificationDialog, findsOneWidget);

      expect(hostKey.currentState!.isNotificationVisible, isTrue);

      expect(soundService.playCalls.length, 1);

      // ==========================================
      // 다중 알림 순차 처리
      // ==========================================

      for (int i = 0; i < events.length; i++) {
        final expectedEvent = events[i];

        // 현재 이벤트 순서 검증
        expect(controller.currentEvent?.id, expectedEvent.id);

        expect(controller.currentEvent?.eventType, expectedEvent.eventType);

        // 남은 전체 이벤트 수 검증
        expect(pollingService.pendingEventCount, events.length - i);

        expect(controller.remainingEventCount, events.length - i - 1);

        // 단일 팝업만 표시
        expect(notificationDialog, findsOneWidget);
        expect(acknowledgeButton, findsOneWidget);

        expect(hostKey.currentState!.isNotificationVisible, isTrue);

        // ==========================================
        // 이벤트별 음성 재생 검증
        // ==========================================

        expect(soundService.playCalls.length, i + 1);

        expect(soundService.playCalls[i], expectedEvent.eventType);

        // 각 이벤트 최초 재생 횟수는 1회
        expect(controller.playCount, 1);

        expect(controller.isRepeatTimerActive, isTrue);

        // 음성 활성화 상태 유지
        expect(controller.isSoundUnlocked, isTrue);
        expect(soundService.unlockCalls, 1);

        expect(activationButton, findsNothing);
        expect(activatedButton, findsNothing);

        // ==========================================
        // 기존 관리자 작업 화면 유지
        // ==========================================

        expect(productNameController.text, originalText);

        expect(
          tester.state(find.byKey(productNameKey)),
          same(originalProductNameState),
        );

        expect(
          tester.state<NavigatorState>(find.byType(Navigator)),
          same(originalNavigator),
        );

        expect(controller, same(originalController));

        expect(hostKey.currentState, same(originalHostState));

        expect(controllerCreateCalls, 1);

        // ==========================================
        // 현재 이벤트 확인
        // ==========================================

        await tester.ensureVisible(acknowledgeButton);

        await tester.tap(acknowledgeButton);

        await tester.pump();
        await tester.pump();
        await tester.pump();

        expect(pollingService.pendingEventCount, events.length - i - 1);

        // 다음 이벤트가 있으면 자동 전환
        if (i < events.length - 1) {
          expect(controller.currentEvent?.id, events[i + 1].id);

          expect(notificationDialog, findsOneWidget);

          expect(hostKey.currentState!.isNotificationVisible, isTrue);

          expect(soundService.playCalls.length, i + 2);
        }
      }

      // ==========================================
      // 전체 알림 확인 완료
      // ==========================================

      expect(controller.currentEvent, isNull);
      expect(pollingService.pendingEventCount, 0);
      expect(pollingService.lastEventId, 14);

      expect(notificationDialog, findsNothing);
      expect(acknowledgeButton, findsNothing);

      expect(hostKey.currentState!.isNotificationVisible, isFalse);

      expect(controller.isRepeatTimerActive, isFalse);

      // ==========================================
      // 전체 음성 재생 순서 확인
      // ==========================================

      expect(
        soundService.playCalls,
        events.map((event) => event.eventType).toList(),
      );

      expect(soundService.playCalls.length, 4);
      expect(soundService.unlockCalls, 1);

      // ==========================================
      // 전역 음성 활성화 상태 유지
      // ==========================================

      expect(controller.isSoundUnlocked, isTrue);
      expect(soundService.isUnlocked, isTrue);

      expect(activatedButton, findsOneWidget);
      expect(activationButton, findsNothing);

      // ==========================================
      // 기존 관리자 작업 화면 정상 복원
      // ==========================================

      expect(find.text('상품 수정 테스트'), findsOneWidget);

      expect(productNameController.text, originalText);

      expect(
        tester.state(find.byKey(productNameKey)),
        same(originalProductNameState),
      );

      // 기존 입력 작업 정상 재개
      await tester.enterText(find.byKey(productNameKey), '젊은할미 소고기장조림 수정완료');

      await tester.pump();

      expect(productNameController.text, '젊은할미 소고기장조림 수정완료');

      // ==========================================
      // 이전 이벤트 추가 재생 방지
      // ==========================================

      await tester.pump(const Duration(seconds: 95));

      await tester.pump();

      expect(soundService.playCalls.length, 4);

      expect(controller.currentEvent, isNull);
      expect(pollingService.pendingEventCount, 0);

      expect(controller.isRepeatTimerActive, isFalse);

      expect(controller.isSoundUnlocked, isTrue);
      expect(activatedButton, findsOneWidget);

      expect(controllerCreateCalls, 1);

      expect(pollingService.status, AdminNotificationPollingStatus.polling);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();

      await tester.pump();
    }
  });
  // ==========================================
  // 153-15-5-6-4-7-2단계:
  // 기존 알림 표시 중 추가 이벤트 수신 검증
  //
  // 최초 신규 주문 알림 표시
  // 기존 알림 확인 전 추가 이벤트 수신
  // 현재 이벤트 덮어쓰기 방지
  // 음성 중복 재생 및 타이머 초기화 방지
  // 추가 이벤트 대기열 정상 등록
  // 전체 이벤트 순차 처리
  // 기존 관리자 작업 화면 유지
  // ==========================================

  testWidgets('25. 기존 알림 표시 중 추가 이벤트 수신 및 순차 처리', (tester) async {
    const productNameKey = ValueKey('product_name');

    final productNameController = TextEditingController();

    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());

      productNameController.dispose();
    });

    await prepareHostTest(
      tester,
      home: Scaffold(
        appBar: AppBar(title: const Text('상품 수정 테스트')),
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: TextField(
            key: productNameKey,
            controller: productNameController,
            decoration: const InputDecoration(labelText: '상품명'),
          ),
        ),
      ),
    );

    final activationButton = find.widgetWithText(ElevatedButton, '알림 음성 활성화');

    final activatedButton = find.widgetWithText(ElevatedButton, '알림 음성 ON');

    final acknowledgeButton = find.widgetWithText(ElevatedButton, '알림 확인');

    final notificationDialog = find.byType(AdminNotificationDialog);

    try {
      // ==========================================
      // 관리자 Polling 정상 시작
      // ==========================================

      await startPollingForTest(tester);

      // ==========================================
      // 전역 음성 활성화
      // ==========================================

      await tester.tap(activationButton);

      await tester.pump();
      await tester.pumpAndSettle();

      expect(controller.isSoundUnlocked, isTrue);
      expect(soundService.unlockCalls, 1);
      expect(soundService.playCalls, isEmpty);

      // ==========================================
      // 기존 관리자 작업 내용 입력
      // ==========================================

      await tester.enterText(find.byKey(productNameKey), '젊은할미 돼지고기김치찜');

      await tester.pump();

      final originalText = productNameController.text;

      final originalProductNameState = tester.state(find.byKey(productNameKey));

      final originalNavigator = tester.state<NavigatorState>(
        find.byType(Navigator),
      );

      final originalController = controller;
      final originalHostState = hostKey.currentState;

      // ==========================================
      // 테스트 이벤트 생성
      // ==========================================

      final event11 = polling_test.event(11);

      final event12 = polling_test.event(12, payment: true);

      final event13 = polling_test.event(13);

      final event14 = polling_test.event(14, payment: true);

      final events = [event11, event12, event13, event14];

      // ==========================================
      // 최초 신규 주문 이벤트 수신
      // ==========================================

      api.pages.add(polling_test.page([event11], 11));

      await tester.pump(const Duration(seconds: 3));

      await tester.pump();
      await tester.pump();

      expect(controller.currentEvent?.id, 11);
      expect(pollingService.pendingEventCount, 1);
      expect(pollingService.lastEventId, 11);

      expect(notificationDialog, findsOneWidget);

      expect(hostKey.currentState!.isNotificationVisible, isTrue);

      expect(soundService.playCalls.length, 1);
      expect(controller.playCount, 1);

      expect(soundService.playCalls.single, event11.eventType);

      expect(controller.isRepeatTimerActive, isTrue);

      // 최초 알림의 표시 시각 및 반복 재생 상태 저장
      final originalFirstDisplayedAt = controller.firstDisplayedAt;

      final originalProcessedSlot = controller.lastProcessedSlot;

      final originalStopCalls = soundService.stopCalls;

      expect(originalFirstDisplayedAt, isNotNull);

      // ==========================================
      // 기존 알림 표시 상태 검증 공통 함수
      // ==========================================

      void verifyFirstEvent({
        required int pendingCount,
        required int lastEventId,
      }) {
        // 현재 알림 덮어쓰기 방지
        expect(controller.currentEvent?.id, 11);

        expect(controller.currentEvent?.eventType, event11.eventType);

        // 추가 이벤트 대기열 정상 등록
        expect(pollingService.pendingEventCount, pendingCount);

        expect(controller.remainingEventCount, pendingCount - 1);

        expect(pollingService.lastEventId, lastEventId);

        // 단일 팝업 유지
        expect(notificationDialog, findsOneWidget);
        expect(acknowledgeButton, findsOneWidget);

        expect(hostKey.currentState!.isNotificationVisible, isTrue);

        // 음성 중복 재생 방지
        expect(soundService.playCalls.length, 1);
        expect(controller.playCount, 1);

        // 기존 음성 재생 중단 방지
        expect(soundService.stopCalls, originalStopCalls);

        // 기존 반복 재생 기준 시각 유지
        expect(controller.firstDisplayedAt, originalFirstDisplayedAt);

        expect(controller.lastProcessedSlot, originalProcessedSlot);

        expect(controller.isRepeatTimerActive, isTrue);

        // 음성 활성화 상태 유지
        expect(controller.isSoundUnlocked, isTrue);
        expect(soundService.unlockCalls, 1);

        // 기존 관리자 작업 화면 유지
        expect(productNameController.text, originalText);

        expect(
          tester.state(find.byKey(productNameKey)),
          same(originalProductNameState),
        );

        expect(
          tester.state<NavigatorState>(find.byType(Navigator)),
          same(originalNavigator),
        );

        expect(controller, same(originalController));

        expect(hostKey.currentState, same(originalHostState));

        expect(controllerCreateCalls, 1);
      }

      verifyFirstEvent(pendingCount: 1, lastEventId: 11);

      // ==========================================
      // 기존 알림 표시 중 추가 이벤트 2건 수신
      // ==========================================

      api.pages.add(polling_test.page([event12, event13], 13));

      await tester.pump(const Duration(seconds: 3));

      await tester.pump();
      await tester.pump();

      verifyFirstEvent(pendingCount: 3, lastEventId: 13);

      expect(pollingService.pendingEvents.map((event) => event.id).toList(), [
        11,
        12,
        13,
      ]);

      // ==========================================
      // 기존 알림 표시 중 추가 이벤트 1건 수신
      // ==========================================

      api.pages.add(polling_test.page([event14], 14));

      await tester.pump(const Duration(seconds: 3));

      await tester.pump();
      await tester.pump();

      verifyFirstEvent(pendingCount: 4, lastEventId: 14);

      expect(pollingService.pendingEvents.map((event) => event.id).toList(), [
        11,
        12,
        13,
        14,
      ]);

      // ==========================================
      // 기존 알림 확인 전 추가 음성 재생 방지
      // ==========================================

      await tester.pump(const Duration(seconds: 3));

      await tester.pump();

      verifyFirstEvent(pendingCount: 4, lastEventId: 14);

      // ==========================================
      // 전체 알림 순차 처리
      // ==========================================

      for (int i = 0; i < events.length; i++) {
        final expectedEvent = events[i];

        expect(controller.currentEvent?.id, expectedEvent.id);

        expect(controller.currentEvent?.eventType, expectedEvent.eventType);

        expect(pollingService.pendingEventCount, events.length - i);

        expect(notificationDialog, findsOneWidget);
        expect(acknowledgeButton, findsOneWidget);

        expect(soundService.playCalls.length, i + 1);

        expect(soundService.playCalls[i], expectedEvent.eventType);

        expect(controller.playCount, 1);

        expect(productNameController.text, originalText);

        // 현재 이벤트 확인
        await tester.ensureVisible(acknowledgeButton);

        await tester.tap(acknowledgeButton);

        await tester.pump();
        await tester.pump();
        await tester.pump();

        expect(pollingService.pendingEventCount, events.length - i - 1);

        // 다음 이벤트 정상 전환
        if (i < events.length - 1) {
          expect(controller.currentEvent?.id, events[i + 1].id);

          expect(notificationDialog, findsOneWidget);

          expect(hostKey.currentState!.isNotificationVisible, isTrue);
        }
      }

      // ==========================================
      // 전체 알림 확인 완료
      // ==========================================

      expect(controller.currentEvent, isNull);
      expect(pollingService.pendingEventCount, 0);
      expect(pollingService.lastEventId, 14);

      expect(notificationDialog, findsNothing);
      expect(acknowledgeButton, findsNothing);

      expect(hostKey.currentState!.isNotificationVisible, isFalse);

      expect(controller.isRepeatTimerActive, isFalse);

      // ==========================================
      // 전체 음성 재생 순서 검증
      // ==========================================

      expect(
        soundService.playCalls,
        events.map((event) => event.eventType).toList(),
      );

      expect(soundService.playCalls.length, 4);
      expect(soundService.unlockCalls, 1);

      // ==========================================
      // 기존 관리자 작업 화면 정상 복원
      // ==========================================

      expect(find.text('상품 수정 테스트'), findsOneWidget);

      expect(productNameController.text, originalText);

      expect(
        tester.state(find.byKey(productNameKey)),
        same(originalProductNameState),
      );

      expect(
        tester.state<NavigatorState>(find.byType(Navigator)),
        same(originalNavigator),
      );

      expect(controller, same(originalController));

      expect(hostKey.currentState, same(originalHostState));

      expect(controllerCreateCalls, 1);

      // ==========================================
      // 전역 음성 활성화 상태 유지
      // ==========================================

      expect(controller.isSoundUnlocked, isTrue);
      expect(soundService.isUnlocked, isTrue);

      expect(activatedButton, findsOneWidget);
      expect(activationButton, findsNothing);

      expect(pollingService.status, AdminNotificationPollingStatus.polling);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();

      await tester.pump();
    }
  });
  // ==========================================
  // 153-15-5-6-4-7-3단계:
  // 다음 알림 전환 시 반복 재생 타이머 초기화
  //
  // 신규 주문 음성 최초 및 반복 재생
  // 첫 번째 알림 확인
  // 이전 이벤트 반복 타이머 종료
  // 다음 이벤트 재생 횟수 초기화
  // 다음 이벤트 독립적인 30초 반복 재생
  // 이전 이벤트 음성 재생 방지
  // 전체 알림 확인 후 정상 복원
  // ==========================================

  testWidgets('26. 다음 알림 전환 시 반복 재생 타이머 초기화', (tester) async {
    await prepareHostTest(
      tester,
      home: Scaffold(
        appBar: AppBar(title: const Text('관리자 화면 테스트')),
        body: const Center(child: Text('기존 관리자 작업 화면')),
      ),
    );

    final activationButton = find.widgetWithText(ElevatedButton, '알림 음성 활성화');

    final activatedButton = find.widgetWithText(ElevatedButton, '알림 음성 ON');

    final acknowledgeButton = find.widgetWithText(ElevatedButton, '알림 확인');

    final notificationDialog = find.byType(AdminNotificationDialog);

    try {
      // ==========================================
      // 관리자 Polling 정상 시작
      // ==========================================

      await startPollingForTest(tester);

      // ==========================================
      // 전역 음성 활성화
      // ==========================================

      await tester.tap(activationButton);

      await tester.pump();
      await tester.pumpAndSettle();

      expect(controller.isSoundUnlocked, isTrue);
      expect(soundService.unlockCalls, 1);
      expect(soundService.playCalls, isEmpty);

      final originalController = controller;
      final originalHostState = hostKey.currentState;

      final originalNavigator = tester.state<NavigatorState>(
        find.byType(Navigator),
      );

      // ==========================================
      // 신규 주문 및 입금확인 이벤트 수신
      // ==========================================

      final newOrderEvent = polling_test.event(11);

      final paymentEvent = polling_test.event(12, payment: true);

      api.pages.add(polling_test.page([newOrderEvent, paymentEvent], 12));

      await tester.pump(const Duration(seconds: 3));

      await tester.pump();
      await tester.pump();

      // ==========================================
      // 첫 번째 신규 주문 알림 최초 재생
      // ==========================================

      expect(controller.currentEvent?.id, 11);
      expect(pollingService.pendingEventCount, 2);

      expect(notificationDialog, findsOneWidget);

      expect(soundService.playCalls.length, 1);
      expect(controller.playCount, 1);
      expect(controller.lastProcessedSlot, 0);

      expect(soundService.playCalls.single, newOrderEvent.eventType);

      expect(controller.isRepeatTimerActive, isTrue);

      final firstEventDisplayedAt = controller.firstDisplayedAt!;

      // ==========================================
      // 첫 번째 이벤트 30초 반복 재생
      // ==========================================

      await tester.pump(controller.getDelayUntilSlot(1));

      await tester.pump();
      await tester.pump();

      expect(controller.currentEvent?.id, 11);

      expect(soundService.playCalls.length, 2);
      expect(controller.playCount, 2);
      expect(controller.lastProcessedSlot, 1);

      expect(
        soundService.playCalls.every((type) => type == newOrderEvent.eventType),
        isTrue,
      );

      expect(controller.firstDisplayedAt, firstEventDisplayedAt);

      // ==========================================
      // 최초 표시 후 40초 시점까지 진행
      // ==========================================

      await tester.pump(const Duration(seconds: 10));

      await tester.pump();

      expect(controller.currentEvent?.id, 11);
      expect(controller.playCount, 2);

      expect(soundService.playCalls.length, 2);

      expect(controller.isRepeatTimerActive, isTrue);

      final stopCallsBeforeAcknowledge = soundService.stopCalls;

      // ==========================================
      // 첫 번째 신규 주문 알림 확인
      // ==========================================

      await tester.ensureVisible(acknowledgeButton);

      await tester.tap(acknowledgeButton);

      await tester.pump();
      await tester.pump();
      await tester.pump();

      // ==========================================
      // 다음 입금확인 이벤트 정상 전환
      // ==========================================

      expect(controller.currentEvent?.id, 12);
      expect(pollingService.pendingEventCount, 1);

      expect(notificationDialog, findsOneWidget);

      expect(hostKey.currentState!.isNotificationVisible, isTrue);

      // 이전 이벤트 음성 중단 호출 확인
      expect(soundService.stopCalls, greaterThan(stopCallsBeforeAcknowledge));

      // ==========================================
      // 다음 이벤트 재생 횟수 초기화
      // ==========================================

      expect(controller.playCount, 1);
      expect(controller.lastProcessedSlot, 0);

      expect(soundService.playCalls.length, 3);

      expect(soundService.playCalls.last, paymentEvent.eventType);

      expect(controller.isRepeatTimerActive, isTrue);

      expect(controller.isRepeatScheduleCompleted, isFalse);

      final secondEventDisplayedAt = controller.firstDisplayedAt!;

      expect(secondEventDisplayedAt.isAfter(firstEventDisplayedAt), isTrue);

      // ==========================================
      // 이전 이벤트의 60초 재생 시점 검증
      //
      // 첫 번째 이벤트: 최초 표시 후 60초
      // 두 번째 이벤트: 최초 표시 후 약 20초
      //
      // 이전 타이머가 남아 있으면 안 됨
      // ==========================================

      final oldRepeatTime = firstEventDisplayedAt.add(
        const Duration(seconds: 60),
      );

      final delayUntilOldRepeat = oldRepeatTime.difference(
        tester.binding.clock.now(),
      );

      expect(delayUntilOldRepeat, greaterThan(Duration.zero));

      await tester.pump(delayUntilOldRepeat);

      await tester.pump();
      await tester.pump();

      // 이전 이벤트의 추가 재생 없음
      expect(soundService.playCalls.length, 3);

      // 다음 이벤트의 재생 횟수 유지
      expect(controller.playCount, 1);
      expect(controller.lastProcessedSlot, 0);

      expect(controller.currentEvent?.id, 12);

      expect(controller.firstDisplayedAt, secondEventDisplayedAt);

      expect(controller.isRepeatTimerActive, isTrue);

      // ==========================================
      // 두 번째 이벤트 독립적인 반복 재생
      //
      // slot 1: 30초
      // slot 2: 60초
      // slot 3: 90초
      // ==========================================

      for (int slot = 1; slot <= 3; slot++) {
        final delay = controller.getDelayUntilSlot(slot);

        expect(delay, greaterThan(Duration.zero));

        await tester.pump(delay);

        await tester.pump();
        await tester.pump();

        expect(controller.currentEvent?.id, 12);

        expect(controller.playCount, slot + 1);

        expect(controller.lastProcessedSlot, slot);

        // 신규 주문 2회 + 입금확인 재생 횟수
        expect(soundService.playCalls.length, 2 + slot + 1);

        expect(soundService.playCalls.last, paymentEvent.eventType);

        expect(controller.firstDisplayedAt, secondEventDisplayedAt);

        expect(notificationDialog, findsOneWidget);

        expect(pollingService.pendingEventCount, 1);

        expect(controller.isSoundUnlocked, isTrue);
        expect(soundService.unlockCalls, 1);

        expect(controllerCreateCalls, 1);
      }

      // ==========================================
      // 두 번째 이벤트 최대 4회 재생 완료
      // ==========================================

      expect(controller.playCount, 4);
      expect(soundService.playCalls.length, 6);

      expect(controller.isRepeatScheduleCompleted, isTrue);

      expect(controller.isRepeatTimerActive, isFalse);

      // ==========================================
      // 전체 음성 재생 유형 및 순서 검증
      // ==========================================

      expect(soundService.playCalls, [
        newOrderEvent.eventType,
        newOrderEvent.eventType,
        paymentEvent.eventType,
        paymentEvent.eventType,
        paymentEvent.eventType,
        paymentEvent.eventType,
      ]);

      // ==========================================
      // 최대 반복 재생 이후 추가 재생 방지
      // ==========================================

      await tester.pump(const Duration(seconds: 30));

      await tester.pump();

      expect(soundService.playCalls.length, 6);
      expect(controller.playCount, 4);

      expect(controller.currentEvent?.id, 12);

      expect(notificationDialog, findsOneWidget);

      expect(controller.isRepeatTimerActive, isFalse);

      // ==========================================
      // 마지막 입금확인 알림 확인
      // ==========================================

      await tester.ensureVisible(acknowledgeButton);

      await tester.tap(acknowledgeButton);

      await tester.pump();
      await tester.pump();

      expect(controller.currentEvent, isNull);
      expect(pollingService.pendingEventCount, 0);
      expect(pollingService.lastEventId, 12);

      expect(notificationDialog, findsNothing);

      expect(hostKey.currentState!.isNotificationVisible, isFalse);

      expect(controller.isRepeatTimerActive, isFalse);

      // ==========================================
      // 기존 작업 화면 및 음성 활성화 상태 유지
      // ==========================================

      expect(find.text('기존 관리자 작업 화면'), findsOneWidget);

      expect(controller, same(originalController));

      expect(hostKey.currentState, same(originalHostState));

      expect(
        tester.state<NavigatorState>(find.byType(Navigator)),
        same(originalNavigator),
      );

      expect(controllerCreateCalls, 1);

      expect(controller.isSoundUnlocked, isTrue);
      expect(soundService.isUnlocked, isTrue);

      expect(activatedButton, findsOneWidget);

      expect(soundService.unlockCalls, 1);

      // ==========================================
      // 전체 알림 확인 후 잔여 타이머 보호
      // ==========================================

      await tester.pump(const Duration(seconds: 95));

      await tester.pump();

      expect(soundService.playCalls.length, 6);
      expect(controller.currentEvent, isNull);

      expect(controller.isRepeatTimerActive, isFalse);

      expect(pollingService.status, AdminNotificationPollingStatus.polling);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();

      await tester.pump();
    }
  });
  // ==========================================
  // 153-15-5-6-4-8-1단계:
  // 일반 고객 관리자 알림 접근 차단
  //
  // CUSTOMER 권한 설정
  // 관리자 Polling 시작 차단
  // 관리자 알림 팝업 미표시
  // 음성 활성화 버튼 미표시
  // 음성 활성화 및 재생 차단
  // 기존 고객 화면 정상 사용
  // ==========================================

  testWidgets('27. 일반 고객 관리자 알림 접근 차단', (tester) async {
    const customerInputKey = ValueKey('customer_input');

    final customerInputController = TextEditingController();

    int customerButtonCalls = 0;

    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());

      customerInputController.dispose();
    });

    // ==========================================
    // 일반 고객 인증 정보 설정
    // ==========================================

    SharedPreferences.setMockInitialValues({
      'member_id': polling_test.memberId,
      'jwt_token': polling_test.token,
      'member_role': 'CUSTOMER',
    });

    await prepareHostTest(
      tester,
      home: Scaffold(
        appBar: AppBar(title: const Text('할미샵 고객 화면 테스트')),
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              TextField(
                key: customerInputKey,
                controller: customerInputController,
                decoration: const InputDecoration(labelText: '고객 요청사항'),
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: () {
                  customerButtonCalls++;
                },
                child: const Text('고객 기능 실행'),
              ),
            ],
          ),
        ),
      ),
    );

    final activationButton = find.widgetWithText(ElevatedButton, '알림 음성 활성화');

    final activatedButton = find.widgetWithText(ElevatedButton, '알림 음성 ON');

    final notificationDialog = find.byType(AdminNotificationDialog);

    try {
      // ==========================================
      // 일반 고객 권한 확인
      // ==========================================

      final prefs = await SharedPreferences.getInstance();

      expect(prefs.getString('member_role'), 'CUSTOMER');

      // ==========================================
      // 관리자 알림 초기 상태 확인
      // ==========================================

      expect(pollingService.status, AdminNotificationPollingStatus.stopped);

      expect(activationButton, findsNothing);
      expect(activatedButton, findsNothing);
      expect(notificationDialog, findsNothing);

      expect(controller.currentEvent, isNull);
      expect(controller.canUnlockSound, isFalse);
      expect(controller.isSoundUnlocked, isFalse);

      expect(soundService.unlockCalls, 0);
      expect(soundService.playCalls, isEmpty);

      // ==========================================
      // 기존 고객 화면 정상 사용
      // ==========================================

      await tester.enterText(find.byKey(customerInputKey), '맵지 않게 부탁드립니다.');

      await tester.pump();

      final originalText = customerInputController.text;

      final originalInputState = tester.state(find.byKey(customerInputKey));

      final originalNavigator = tester.state<NavigatorState>(
        find.byType(Navigator),
      );

      await tester.tap(find.text('고객 기능 실행'));

      await tester.pump();

      expect(customerButtonCalls, 1);

      // ==========================================
      // 관리자 알림 이벤트 준비
      // ==========================================

      api.pages.add(
        polling_test.page([
          polling_test.event(11),
          polling_test.event(12, payment: true),
        ], 12),
      );

      // ==========================================
      // 일반 고객의 관리자 Polling 시작 시도
      // ==========================================

      final startFuture = pollingService.start(
        memberId: polling_test.memberId,
        token: polling_test.token,
      );

      await tester.pump();

      final started = await startFuture;

      await tester.pump();

      // 관리자 Polling 시작 차단
      expect(started, isFalse);
      expect(pollingService.isActive, isFalse);
      expect(pollingService.hasBaseline, isFalse);

      // ==========================================
      // 관리자 알림 및 음성 기능 차단
      // ==========================================

      expect(controller.currentEvent, isNull);
      expect(pollingService.pendingEventCount, 0);

      expect(hostKey.currentState!.isNotificationVisible, isFalse);

      expect(notificationDialog, findsNothing);

      expect(activationButton, findsNothing);
      expect(activatedButton, findsNothing);

      expect(controller.canUnlockSound, isFalse);
      expect(controller.isSoundUnlocked, isFalse);

      expect(controller.isRepeatTimerActive, isFalse);

      // ==========================================
      // Controller 직접 음성 활성화 시도
      // ==========================================

      await controller.unlockSound();

      await tester.pump();

      // 일반 고객은 SoundService 호출 불가
      expect(soundService.unlockCalls, 0);
      expect(soundService.playCalls, isEmpty);

      expect(controller.isSoundUnlocked, isFalse);

      // ==========================================
      // 일정 시간 경과 후에도 알림 접근 차단
      // ==========================================

      for (int i = 0; i < 5; i++) {
        await tester.pump(const Duration(seconds: 3));

        await tester.pump();

        expect(pollingService.isActive, isFalse);

        expect(pollingService.pendingEventCount, 0);

        expect(controller.currentEvent, isNull);

        expect(notificationDialog, findsNothing);
        expect(activationButton, findsNothing);
        expect(activatedButton, findsNothing);

        expect(soundService.unlockCalls, 0);
        expect(soundService.playCalls, isEmpty);

        expect(hostKey.currentState!.isNotificationVisible, isFalse);
      }

      // ==========================================
      // 기존 고객 화면 및 입력값 유지
      // ==========================================

      expect(find.text('할미샵 고객 화면 테스트'), findsOneWidget);

      expect(customerInputController.text, originalText);

      expect(
        tester.state(find.byKey(customerInputKey)),
        same(originalInputState),
      );

      expect(
        tester.state<NavigatorState>(find.byType(Navigator)),
        same(originalNavigator),
      );

      // ==========================================
      // 고객 기능 정상 사용 가능
      // ==========================================

      await tester.tap(find.text('고객 기능 실행'));

      await tester.pump();

      expect(customerButtonCalls, 2);

      await tester.enterText(
        find.byKey(customerInputKey),
        '맵지 않게 부탁드립니다. 감사합니다.',
      );

      await tester.pump();

      expect(customerInputController.text, '맵지 않게 부탁드립니다. 감사합니다.');

      // ==========================================
      // 최종 상태 확인
      // ==========================================

      expect(controllerCreateCalls, 1);

      expect(pollingService.isActive, isFalse);
      expect(controller.currentEvent, isNull);

      expect(soundService.unlockCalls, 0);
      expect(soundService.playCalls, isEmpty);

      expect(controller.isRepeatTimerActive, isFalse);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();

      await tester.pump();
    }
  });
  // ==========================================
  // 153-15-5-6-4-8-2단계:
  // 로그아웃 진행 중 팝업 및 음성 보호
  //
  // 관리자 음성 활성화
  // 다중 알림 수신
  // 로그아웃 시작에 따른 Polling 일시 중지
  // 관리자 알림 팝업 숨김
  // 음성 활성화 버튼 숨김
  // 현재 음성 및 반복 타이머 중단
  // 알림 확인 및 음성 활성화 차단
  // 기존 관리자 작업 화면 유지
  // ==========================================

  testWidgets('28. 로그아웃 진행 중 관리자 팝업 및 음성 보호', (tester) async {
    const productNameKey = ValueKey('product_name');

    final productNameController = TextEditingController();

    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());

      productNameController.dispose();
    });

    await prepareHostTest(
      tester,
      home: Scaffold(
        appBar: AppBar(title: const Text('상품 수정 테스트')),
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: TextField(
            key: productNameKey,
            controller: productNameController,
            decoration: const InputDecoration(labelText: '상품명'),
          ),
        ),
      ),
    );

    final activationButton = find.widgetWithText(ElevatedButton, '알림 음성 활성화');

    final activatedButton = find.widgetWithText(ElevatedButton, '알림 음성 ON');

    final acknowledgeButton = find.widgetWithText(ElevatedButton, '알림 확인');

    final notificationDialog = find.byType(AdminNotificationDialog);

    try {
      // ==========================================
      // 관리자 Polling 정상 시작
      // ==========================================

      await startPollingForTest(tester);

      // ==========================================
      // 전역 음성 활성화
      // ==========================================

      await tester.tap(activationButton);

      await tester.pump();
      await tester.pumpAndSettle();

      expect(controller.isSoundUnlocked, isTrue);
      expect(soundService.isUnlocked, isTrue);
      expect(soundService.unlockCalls, 1);

      expect(activatedButton, findsOneWidget);

      // ==========================================
      // 기존 관리자 작업 내용 입력
      // ==========================================

      await tester.enterText(find.byKey(productNameKey), '젊은할미 꽈리고추멸치볶음');

      await tester.pump();

      final originalText = productNameController.text;

      final originalProductNameState = tester.state(find.byKey(productNameKey));

      final originalNavigator = tester.state<NavigatorState>(
        find.byType(Navigator),
      );

      final originalController = controller;
      final originalHostState = hostKey.currentState;

      // ==========================================
      // 신규 주문 및 입금확인 이벤트 수신
      // ==========================================

      final newOrderEvent = polling_test.event(11);

      final paymentEvent = polling_test.event(12, payment: true);

      api.pages.add(polling_test.page([newOrderEvent, paymentEvent], 12));

      await tester.pump(const Duration(seconds: 3));

      await tester.pump();
      await tester.pump();

      // ==========================================
      // 로그아웃 시작 전 정상 알림 상태 확인
      // ==========================================

      expect(controller.currentEvent?.id, 11);
      expect(pollingService.pendingEventCount, 2);
      expect(pollingService.lastEventId, 12);

      expect(notificationDialog, findsOneWidget);
      expect(acknowledgeButton, findsOneWidget);

      expect(hostKey.currentState!.isNotificationVisible, isTrue);

      expect(soundService.playCalls.length, 1);
      expect(controller.playCount, 1);

      expect(controller.isRepeatTimerActive, isTrue);

      final originalFirstDisplayedAt = controller.firstDisplayedAt;

      final originalStopCalls = soundService.stopCalls;

      // ==========================================
      // 로그아웃 시작 재현
      //
      // 기존 CartProvider에서 호출하는
      // PollingService.pause() 사용
      // ==========================================

      pollingService.pause();

      await tester.pump();
      await tester.pump();

      // ==========================================
      // Polling 일시 중지 상태 확인
      // ==========================================

      expect(pollingService.status, AdminNotificationPollingStatus.paused);

      expect(pollingService.isActive, isFalse);

      expect(pollingService.canExposePendingEvents, isFalse);

      expect(pollingService.canAcknowledgeEvents, isFalse);

      // ==========================================
      // 관리자 알림 팝업 및 버튼 숨김
      // ==========================================

      expect(controller.currentEvent, isNull);
      expect(controller.canShowNotification, isFalse);

      expect(hostKey.currentState!.isNotificationVisible, isFalse);

      expect(notificationDialog, findsNothing);
      expect(acknowledgeButton, findsNothing);

      expect(activationButton, findsNothing);
      expect(activatedButton, findsNothing);

      // 일시 중지 상태에서는 대기열 외부 노출 차단
      expect(pollingService.pendingEvents, isEmpty);
      expect(pollingService.pendingEventCount, 0);

      // ==========================================
      // 현재 음성 및 반복 재생 중단
      // ==========================================

      expect(soundService.stopCalls, greaterThan(originalStopCalls));

      expect(controller.isRepeatTimerActive, isFalse);

      expect(controller.isPlayingRequest, isFalse);
      expect(controller.canUnlockSound, isFalse);

      expect(controller.canAcknowledgeCurrentEvent, isFalse);

      expect(soundService.playCalls.length, 1);

      // ==========================================
      // 기존 세션 추적 정보 유지
      //
      // 로그아웃 완료 전에는 기존 이벤트의
      // 추적 정보 및 기준 시각을 제거하지 않음
      // ==========================================

      expect(controller.trackedEventId, 11);

      expect(controller.firstDisplayedAt, originalFirstDisplayedAt);

      expect(pollingService.hasBaseline, isTrue);
      expect(pollingService.lastEventId, 12);

      // ==========================================
      // 로그아웃 진행 중 직접 기능 호출 차단
      // ==========================================

      await controller.unlockSound();

      await tester.pump();

      expect(soundService.unlockCalls, 1);

      await controller.acknowledgeCurrentEvent(11);

      await tester.pump();

      expect(controller.currentEvent, isNull);
      expect(controller.trackedEventId, 11);

      expect(pollingService.canAcknowledgeEvents, isFalse);

      // ==========================================
      // 로그아웃 진행 중 시간 경과
      //
      // 기존 반복 재생 예정 시점이 지나도
      // 관리자 음성이 재생되면 안 됨
      // ==========================================

      for (int i = 0; i < 4; i++) {
        await tester.pump(const Duration(seconds: 30));

        await tester.pump();

        expect(pollingService.status, AdminNotificationPollingStatus.paused);

        expect(pollingService.isActive, isFalse);

        expect(controller.currentEvent, isNull);

        expect(notificationDialog, findsNothing);
        expect(activationButton, findsNothing);
        expect(activatedButton, findsNothing);

        expect(hostKey.currentState!.isNotificationVisible, isFalse);

        expect(controller.isRepeatTimerActive, isFalse);

        expect(soundService.playCalls.length, 1);
        expect(soundService.unlockCalls, 1);

        expect(pollingService.lastEventId, 12);
      }

      // ==========================================
      // 기존 관리자 작업 화면 및 입력값 유지
      // ==========================================

      expect(find.text('상품 수정 테스트'), findsOneWidget);

      expect(productNameController.text, originalText);

      expect(
        tester.state(find.byKey(productNameKey)),
        same(originalProductNameState),
      );

      expect(
        tester.state<NavigatorState>(find.byType(Navigator)),
        same(originalNavigator),
      );

      expect(controller, same(originalController));

      expect(hostKey.currentState, same(originalHostState));

      expect(controllerCreateCalls, 1);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();

      await tester.pump();
    }
  });
  // ==========================================
  // 153-15-5-6-4-8-3단계:
  // 로그아웃 실패 후 알림 정상 복원
  //
  // 관리자 음성 활성화 및 다중 알림 수신
  // 로그아웃 시작에 따른 Polling 일시 중지
  // 로그아웃 실패 후 기존 세션 재검증
  // 기존 알림 대기열 복원
  // 음성 활성화 상태 유지
  // 최초 표시 시각 및 반복 재생 기준 유지
  // 최초 음성 중복 재생 방지
  // 기존 관리자 작업 화면 유지
  // ==========================================

  testWidgets('29. 로그아웃 실패 후 기존 관리자 알림 정상 복원', (tester) async {
    const productNameKey = ValueKey('product_name');

    final productNameController = TextEditingController();

    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());

      productNameController.dispose();
    });

    await prepareHostTest(
      tester,
      home: Scaffold(
        appBar: AppBar(title: const Text('상품 수정 테스트')),
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: TextField(
            key: productNameKey,
            controller: productNameController,
            decoration: const InputDecoration(labelText: '상품명'),
          ),
        ),
      ),
    );

    final activationButton = find.widgetWithText(ElevatedButton, '알림 음성 활성화');

    final activatedButton = find.widgetWithText(ElevatedButton, '알림 음성 ON');

    final acknowledgeButton = find.widgetWithText(ElevatedButton, '알림 확인');

    final notificationDialog = find.byType(AdminNotificationDialog);

    try {
      // ==========================================
      // 관리자 Polling 정상 시작
      // ==========================================

      await startPollingForTest(tester);

      // ==========================================
      // 전역 음성 활성화
      // ==========================================

      await tester.tap(activationButton);

      await tester.pump();
      await tester.pumpAndSettle();

      expect(controller.isSoundUnlocked, isTrue);
      expect(soundService.unlockCalls, 1);
      expect(activatedButton, findsOneWidget);

      // ==========================================
      // 기존 관리자 작업 내용 입력
      // ==========================================

      await tester.enterText(find.byKey(productNameKey), '젊은할미 고등어무조림');

      await tester.pump();

      final originalText = productNameController.text;

      final originalProductNameState = tester.state(find.byKey(productNameKey));

      final originalNavigator = tester.state<NavigatorState>(
        find.byType(Navigator),
      );

      final originalController = controller;
      final originalHostState = hostKey.currentState;

      // ==========================================
      // 신규 주문 및 입금확인 이벤트 수신
      // ==========================================

      final newOrderEvent = polling_test.event(11);

      final paymentEvent = polling_test.event(12, payment: true);

      api.pages.add(polling_test.page([newOrderEvent, paymentEvent], 12));

      await tester.pump(const Duration(seconds: 3));

      await tester.pump();
      await tester.pump();

      expect(controller.currentEvent?.id, 11);
      expect(pollingService.pendingEventCount, 2);
      expect(pollingService.lastEventId, 12);

      expect(notificationDialog, findsOneWidget);

      expect(soundService.playCalls.length, 1);
      expect(controller.playCount, 1);
      expect(controller.lastProcessedSlot, 0);

      expect(controller.isRepeatTimerActive, isTrue);

      final originalFirstDisplayedAt = controller.firstDisplayedAt!;

      // ==========================================
      // 최초 알림 표시 후 10초 경과
      // ==========================================

      await tester.pump(const Duration(seconds: 10));

      await tester.pump();

      expect(controller.currentEvent?.id, 11);
      expect(soundService.playCalls.length, 1);

      // ==========================================
      // 로그아웃 시작 재현
      // ==========================================

      pollingService.pause();

      await tester.pump();
      await tester.pump();

      expect(pollingService.status, AdminNotificationPollingStatus.paused);

      expect(controller.currentEvent, isNull);
      expect(notificationDialog, findsNothing);

      expect(activationButton, findsNothing);
      expect(activatedButton, findsNothing);

      expect(controller.isRepeatTimerActive, isFalse);

      expect(pollingService.pendingEvents, isEmpty);

      expect(controller.trackedEventId, 11);

      expect(controller.firstDisplayedAt, originalFirstDisplayedAt);

      // ==========================================
      // 로그아웃 처리 중 5초 경과
      // ==========================================

      await tester.pump(const Duration(seconds: 5));

      await tester.pump();

      expect(pollingService.status, AdminNotificationPollingStatus.paused);

      expect(soundService.playCalls.length, 1);
      expect(notificationDialog, findsNothing);

      // ==========================================
      // 기존 관리자 인증정보 유지 확인
      // ==========================================

      final prefs = await SharedPreferences.getInstance();

      expect(prefs.getString('member_id'), polling_test.memberId);

      expect(prefs.getString('jwt_token'), polling_test.token);

      expect(prefs.getString('member_role'), 'ADMIN');

      // ==========================================
      // 로그아웃 실패 후 Polling 재개
      //
      // 기존 CartProvider의 실패 복원 방식과
      // 동일하게 기존 회원 및 토큰 전달
      // ==========================================

      api.pages.add(polling_test.page([], 12));

      final resumeFuture = pollingService.resume(
        memberId: polling_test.memberId,
        token: polling_test.token,
      );

      await tester.pump();

      await resumeFuture;

      await tester.pump();

      // ==========================================
      // Polling 재검증 완료 대기
      // ==========================================

      for (
        int i = 0;
        i < 50 &&
            pollingService.status ==
                AdminNotificationPollingStatus.initializing;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      await tester.pump();
      await tester.pump();

      expect(pollingService.status, AdminNotificationPollingStatus.polling);

      expect(pollingService.isActive, isTrue);

      expect(pollingService.canExposePendingEvents, isTrue);

      expect(pollingService.canAcknowledgeEvents, isTrue);

      // ==========================================
      // 기존 알림 대기열 정상 복원
      // ==========================================

      expect(pollingService.pendingEventCount, 2);
      expect(pollingService.lastEventId, 12);

      expect(pollingService.pendingEvents.map((event) => event.id).toList(), [
        11,
        12,
      ]);

      expect(controller.currentEvent?.id, 11);
      expect(controller.remainingEventCount, 1);

      expect(notificationDialog, findsOneWidget);
      expect(acknowledgeButton, findsOneWidget);

      expect(hostKey.currentState!.isNotificationVisible, isTrue);

      // ==========================================
      // 기존 음성 활성화 상태 유지
      // ==========================================

      expect(controller.isSoundUnlocked, isTrue);
      expect(soundService.isUnlocked, isTrue);

      expect(soundService.unlockCalls, 1);

      expect(activationButton, findsNothing);
      expect(activatedButton, findsNothing);

      // ==========================================
      // 최초 음성 중복 재생 방지
      // ==========================================

      expect(soundService.playCalls.length, 1);
      expect(controller.playCount, 1);
      expect(controller.lastProcessedSlot, 0);

      // ==========================================
      // 기존 반복 재생 기준 시각 유지
      // ==========================================

      expect(controller.firstDisplayedAt, originalFirstDisplayedAt);

      expect(controller.isRepeatTimerActive, isTrue);

      // ==========================================
      // 기존 관리자 작업 화면 유지
      // ==========================================

      expect(productNameController.text, originalText);

      expect(
        tester.state(find.byKey(productNameKey)),
        same(originalProductNameState),
      );

      expect(
        tester.state<NavigatorState>(find.byType(Navigator)),
        same(originalNavigator),
      );

      expect(controller, same(originalController));

      expect(hostKey.currentState, same(originalHostState));

      expect(controllerCreateCalls, 1);

      // ==========================================
      // 최초 표시 기준 30초 반복 재생 확인
      //
      // 복원 시점이 아닌 기존 최초 표시
      // 시각을 기준으로 반복 재생해야 함
      // ==========================================

      final delayUntilRepeat = controller.getDelayUntilSlot(1);

      expect(delayUntilRepeat, greaterThan(Duration.zero));

      expect(delayUntilRepeat, lessThanOrEqualTo(const Duration(seconds: 15)));

      await tester.pump(delayUntilRepeat);

      await tester.pump();
      await tester.pump();

      expect(controller.currentEvent?.id, 11);

      expect(soundService.playCalls.length, 2);
      expect(controller.playCount, 2);
      expect(controller.lastProcessedSlot, 1);

      expect(soundService.playCalls.last, newOrderEvent.eventType);

      expect(controller.firstDisplayedAt, originalFirstDisplayedAt);

      // ==========================================
      // 복원된 첫 번째 알림 확인
      // ==========================================

      await tester.ensureVisible(acknowledgeButton);

      await tester.tap(acknowledgeButton);

      await tester.pump();
      await tester.pump();
      await tester.pump();

      // ==========================================
      // 보존된 두 번째 알림 정상 전환
      // ==========================================

      expect(controller.currentEvent?.id, 12);
      expect(pollingService.pendingEventCount, 1);

      expect(notificationDialog, findsOneWidget);

      expect(soundService.playCalls.length, 3);

      expect(soundService.playCalls.last, paymentEvent.eventType);

      expect(controller.playCount, 1);
      expect(controller.lastProcessedSlot, 0);

      expect(soundService.unlockCalls, 1);

      // ==========================================
      // 마지막 알림 확인
      // ==========================================

      await tester.ensureVisible(acknowledgeButton);

      await tester.tap(acknowledgeButton);

      await tester.pump();
      await tester.pump();

      expect(controller.currentEvent, isNull);
      expect(pollingService.pendingEventCount, 0);
      expect(pollingService.lastEventId, 12);

      expect(notificationDialog, findsNothing);

      expect(hostKey.currentState!.isNotificationVisible, isFalse);

      expect(controller.isRepeatTimerActive, isFalse);

      // ==========================================
      // 전체 음성 재생 순서 확인
      // ==========================================

      expect(soundService.playCalls, [
        newOrderEvent.eventType,
        newOrderEvent.eventType,
        paymentEvent.eventType,
      ]);

      // ==========================================
      // 기존 관리자 화면 및 입력값 정상 복원
      // ==========================================

      expect(find.text('상품 수정 테스트'), findsOneWidget);

      expect(productNameController.text, originalText);

      expect(
        tester.state(find.byKey(productNameKey)),
        same(originalProductNameState),
      );

      expect(
        tester.state<NavigatorState>(find.byType(Navigator)),
        same(originalNavigator),
      );

      expect(controller, same(originalController));

      expect(hostKey.currentState, same(originalHostState));

      expect(controllerCreateCalls, 1);

      expect(controller.isSoundUnlocked, isTrue);
      expect(activatedButton, findsOneWidget);
      expect(soundService.unlockCalls, 1);

      // ==========================================
      // 잔여 반복 타이머 보호
      // ==========================================

      await tester.pump(const Duration(seconds: 95));

      await tester.pump();

      expect(soundService.playCalls.length, 3);

      expect(controller.isRepeatTimerActive, isFalse);

      expect(pollingService.status, AdminNotificationPollingStatus.polling);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();

      await tester.pump();
    }
  });
  // ==========================================
  // 153-15-5-6-4-8-4단계:
  // 로그아웃 완료 및 이전 세션 제거
  //
  // 관리자 음성 활성화 및 다중 알림 수신
  // 로그아웃 시작에 따른 Polling 일시 중지
  // 인증정보 제거 및 Polling 종료
  // 이전 알림 대기열 및 추적 정보 초기화
  // 음성 활성화 상태 초기화
  // 잔여 반복 재생 타이머 보호
  // 이전 인증정보를 이용한 재개 차단
  // 기존 Host 및 Navigator 유지
  // ==========================================

  testWidgets('30. 로그아웃 완료 및 이전 관리자 세션 제거', (tester) async {
    await prepareHostTest(
      tester,
      home: Scaffold(
        appBar: AppBar(title: const Text('관리자 화면 테스트')),
        body: const Center(child: Text('기존 작업 화면')),
      ),
    );

    final activationButton = find.widgetWithText(ElevatedButton, '알림 음성 활성화');

    final activatedButton = find.widgetWithText(ElevatedButton, '알림 음성 ON');

    final acknowledgeButton = find.widgetWithText(ElevatedButton, '알림 확인');

    final notificationDialog = find.byType(AdminNotificationDialog);

    try {
      // ==========================================
      // 관리자 Polling 정상 시작
      // ==========================================

      await startPollingForTest(tester);

      // ==========================================
      // 전역 음성 활성화
      // ==========================================

      await tester.tap(activationButton);

      await tester.pump();
      await tester.pumpAndSettle();

      expect(controller.isSoundUnlocked, isTrue);
      expect(soundService.unlockCalls, 1);

      expect(activatedButton, findsOneWidget);

      final originalController = controller;
      final originalHostState = hostKey.currentState;

      final originalNavigator = tester.state<NavigatorState>(
        find.byType(Navigator),
      );

      // ==========================================
      // 신규 주문 및 입금확인 이벤트 수신
      // ==========================================

      final newOrderEvent = polling_test.event(11);

      final paymentEvent = polling_test.event(12, payment: true);

      api.pages.add(polling_test.page([newOrderEvent, paymentEvent], 12));

      await tester.pump(const Duration(seconds: 3));

      await tester.pump();
      await tester.pump();

      // ==========================================
      // 로그아웃 시작 전 정상 상태 확인
      // ==========================================

      expect(controller.currentEvent?.id, 11);
      expect(controller.trackedEventId, 11);

      expect(pollingService.pendingEventCount, 2);
      expect(pollingService.lastEventId, 12);
      expect(pollingService.hasBaseline, isTrue);

      expect(notificationDialog, findsOneWidget);
      expect(acknowledgeButton, findsOneWidget);

      expect(soundService.playCalls.length, 1);
      expect(controller.playCount, 1);

      expect(controller.firstDisplayedAt, isNotNull);

      expect(controller.isRepeatTimerActive, isTrue);

      // ==========================================
      // 로그아웃 시작 재현
      // ==========================================

      pollingService.pause();

      await tester.pump();

      expect(pollingService.status, AdminNotificationPollingStatus.paused);

      expect(controller.currentEvent, isNull);

      expect(notificationDialog, findsNothing);
      expect(activationButton, findsNothing);
      expect(activatedButton, findsNothing);

      expect(controller.isRepeatTimerActive, isFalse);

      // 로그아웃 완료 전 기존 추적 정보 유지
      expect(controller.trackedEventId, 11);
      expect(pollingService.lastEventId, 12);

      // ==========================================
      // 로그아웃 성공에 따른 인증정보 제거 재현
      // ==========================================

      final prefs = await SharedPreferences.getInstance();

      await prefs.remove('jwt_token');
      await prefs.remove('member_id');
      await prefs.remove('member_role');
      await prefs.remove('member_name');

      expect(prefs.getString('jwt_token'), isNull);
      expect(prefs.getString('member_id'), isNull);
      expect(prefs.getString('member_role'), isNull);
      expect(prefs.getString('member_name'), isNull);

      // ==========================================
      // 로그아웃 완료에 따른 Polling 종료
      // ==========================================

      pollingService.stop();

      await tester.pump();
      await tester.pump();

      // ==========================================
      // Polling 세션 및 대기열 초기화
      // ==========================================

      expect(pollingService.status, AdminNotificationPollingStatus.stopped);

      expect(pollingService.isActive, isFalse);
      expect(pollingService.hasBaseline, isFalse);

      expect(pollingService.lastEventId, 0);
      expect(pollingService.pendingEventCount, 0);
      expect(pollingService.pendingEvents, isEmpty);

      expect(pollingService.canExposePendingEvents, isFalse);

      expect(pollingService.canAcknowledgeEvents, isFalse);

      // ==========================================
      // Controller 이전 이벤트 추적 정보 제거
      // ==========================================

      expect(controller.currentEvent, isNull);
      expect(controller.trackedEventId, isNull);

      expect(controller.firstDisplayedAt, isNull);
      expect(controller.playCount, 0);

      expect(controller.pendingEventCount, 0);
      expect(controller.remainingEventCount, 0);

      expect(controller.canShowNotification, isFalse);

      expect(controller.canAcknowledgeCurrentEvent, isFalse);

      // ==========================================
      // 이전 세션 음성 활성화 상태 초기화
      // ==========================================

      expect(controller.isSoundUnlocked, isFalse);
      expect(controller.isSoundUnlocking, isFalse);
      expect(controller.canUnlockSound, isFalse);

      expect(controller.isPlayingRequest, isFalse);

      expect(controller.isRepeatTimerActive, isFalse);

      // ==========================================
      // 전역 관리자 알림 UI 완전 숨김
      // ==========================================

      expect(notificationDialog, findsNothing);
      expect(acknowledgeButton, findsNothing);

      expect(activationButton, findsNothing);
      expect(activatedButton, findsNothing);

      expect(hostKey.currentState!.isNotificationVisible, isFalse);

      // ==========================================
      // 로그아웃 후 직접 음성 활성화 및
      // 이전 이벤트 확인 시도 차단
      // ==========================================

      await controller.unlockSound();

      await controller.acknowledgeCurrentEvent(11);

      await tester.pump();

      expect(soundService.unlockCalls, 1);
      expect(soundService.playCalls.length, 1);

      expect(controller.isSoundUnlocked, isFalse);
      expect(controller.currentEvent, isNull);

      // ==========================================
      // 이전 관리자 인증정보를 이용한
      // Polling 재개 시도 차단
      // ==========================================

      final resumeFuture = pollingService.resume(
        memberId: polling_test.memberId,
        token: polling_test.token,
      );

      await tester.pump();
      await resumeFuture;
      await tester.pump();

      expect(pollingService.isActive, isFalse);
      expect(pollingService.hasBaseline, isFalse);

      // ==========================================
      // 이전 관리자 인증정보를 이용한
      // Polling 신규 시작 시도 차단
      // ==========================================

      final startFuture = pollingService.start(
        memberId: polling_test.memberId,
        token: polling_test.token,
      );

      await tester.pump();

      final started = await startFuture;

      await tester.pump();

      expect(started, isFalse);
      expect(pollingService.isActive, isFalse);
      expect(pollingService.hasBaseline, isFalse);

      // ==========================================
      // 로그아웃 이후 추가 이벤트 수신 방지
      // ==========================================

      api.pages.add(polling_test.page([polling_test.event(13)], 13));

      // ==========================================
      // 이전 반복 재생 예정 시간 전체 경과
      // ==========================================

      for (int i = 0; i < 4; i++) {
        await tester.pump(const Duration(seconds: 30));

        await tester.pump();

        expect(pollingService.isActive, isFalse);
        expect(pollingService.pendingEventCount, 0);

        expect(controller.currentEvent, isNull);
        expect(controller.trackedEventId, isNull);

        expect(controller.isSoundUnlocked, isFalse);

        expect(controller.isRepeatTimerActive, isFalse);

        expect(notificationDialog, findsNothing);
        expect(activationButton, findsNothing);
        expect(activatedButton, findsNothing);

        expect(soundService.playCalls.length, 1);
        expect(soundService.unlockCalls, 1);

        expect(hostKey.currentState!.isNotificationVisible, isFalse);
      }

      // ==========================================
      // 기존 전역 Host 및 Navigator 유지
      // ==========================================

      expect(controller, same(originalController));

      expect(hostKey.currentState, same(originalHostState));

      expect(
        tester.state<NavigatorState>(find.byType(Navigator)),
        same(originalNavigator),
      );

      expect(controllerCreateCalls, 1);

      // ==========================================
      // 최종 이전 세션 제거 상태 확인
      // ==========================================

      expect(pollingService.lastEventId, 0);
      expect(pollingService.hasBaseline, isFalse);

      expect(controller.firstDisplayedAt, isNull);
      expect(controller.playCount, 0);

      expect(controller.isSoundUnlocked, isFalse);

      expect(controller.isRepeatTimerActive, isFalse);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();

      await tester.pump();
    }
  });
  // ==========================================
  // 153-15-5-6-4-8-5단계:
  // 401·403 인증 및 권한 오류 보호
  //
  // 31번: 401 인증 오류
  // 32번: 403 권한 오류
  //
  // 관리자 알림 세션 종료
  // 팝업 및 음성 활성화 버튼 숨김
  // 기존 알림 대기열 제거
  // 반복 재생 타이머 종료
  // 자동 Polling 재시도 방지
  // 기존 관리자 작업 화면 유지
  // ==========================================

  for (final unauthorized in [true, false]) {
    final errorCode = unauthorized ? 401 : 403;

    final expectedStatus = unauthorized
        ? AdminNotificationPollingStatus.unauthorized
        : AdminNotificationPollingStatus.forbidden;

    final errorType = unauthorized
        ? AdminNotificationErrorType.unauthorized
        : AdminNotificationErrorType.forbidden;

    final testNumber = unauthorized ? 31 : 32;

    testWidgets('$testNumber. $errorCode 인증 및 권한 오류 보호', (tester) async {
      const productNameKey = ValueKey('product_name');

      final productNameController = TextEditingController();

      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());

        productNameController.dispose();
      });

      await prepareHostTest(
        tester,
        home: Scaffold(
          appBar: AppBar(title: const Text('상품 수정 테스트')),
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              key: productNameKey,
              controller: productNameController,
              decoration: const InputDecoration(labelText: '상품명'),
            ),
          ),
        ),
      );

      final activationButton = find.widgetWithText(ElevatedButton, '알림 음성 활성화');

      final activatedButton = find.widgetWithText(ElevatedButton, '알림 음성 ON');

      final acknowledgeButton = find.widgetWithText(ElevatedButton, '알림 확인');

      final notificationDialog = find.byType(AdminNotificationDialog);

      try {
        // ==========================================
        // 관리자 Polling 정상 시작
        // ==========================================

        await startPollingForTest(tester);

        // ==========================================
        // 전역 음성 활성화
        // ==========================================

        await tester.tap(activationButton);

        await tester.pump();
        await tester.pumpAndSettle();

        expect(controller.isSoundUnlocked, isTrue);
        expect(soundService.unlockCalls, 1);

        expect(activatedButton, findsOneWidget);

        // ==========================================
        // 기존 관리자 작업 내용 입력
        // ==========================================

        await tester.enterText(find.byKey(productNameKey), '젊은할미 소고기미역국');

        await tester.pump();

        final originalText = productNameController.text;

        final originalProductNameState = tester.state(
          find.byKey(productNameKey),
        );

        final originalNavigator = tester.state<NavigatorState>(
          find.byType(Navigator),
        );

        final originalController = controller;
        final originalHostState = hostKey.currentState;

        // ==========================================
        // 신규 주문 및 입금확인 이벤트 수신
        // ==========================================

        api.pages.add(
          polling_test.page([
            polling_test.event(11),
            polling_test.event(12, payment: true),
          ], 12),
        );

        await tester.pump(const Duration(seconds: 3));

        await tester.pump();
        await tester.pump();

        // ==========================================
        // 인증 오류 발생 전 정상 상태 확인
        // ==========================================

        expect(controller.currentEvent?.id, 11);
        expect(controller.trackedEventId, 11);

        expect(pollingService.pendingEventCount, 2);
        expect(pollingService.lastEventId, 12);
        expect(pollingService.hasBaseline, isTrue);

        expect(notificationDialog, findsOneWidget);
        expect(acknowledgeButton, findsOneWidget);

        expect(hostKey.currentState!.isNotificationVisible, isTrue);

        expect(soundService.playCalls.length, 1);
        expect(controller.playCount, 1);

        expect(controller.isRepeatTimerActive, isTrue);

        final originalStopCalls = soundService.stopCalls;

        // ==========================================
        // 서버 401 또는 403 응답 재현
        // ==========================================

        api.eventsError = AdminNotificationException(
          type: errorType,
          message: '테스트용 $errorCode 인증 및 권한 오류',
        );

        await tester.pump(const Duration(seconds: 3));

        await tester.pump();
        await tester.pump();

        // ==========================================
        // 인증 및 권한 오류 상태 확인
        // ==========================================

        expect(pollingService.status, expectedStatus);

        expect(pollingService.isActive, isFalse);

        expect(pollingService.canExposePendingEvents, isFalse);

        expect(pollingService.canAcknowledgeEvents, isFalse);

        expect(pollingService.hasBaseline, isFalse);
        expect(pollingService.lastEventId, 0);

        expect(pollingService.pendingEventCount, 0);
        expect(pollingService.pendingEvents, isEmpty);

        // ==========================================
        // 이전 관리자 알림 추적 정보 제거
        // ==========================================

        expect(controller.currentEvent, isNull);
        expect(controller.trackedEventId, isNull);

        expect(controller.firstDisplayedAt, isNull);
        expect(controller.playCount, 0);

        expect(controller.pendingEventCount, 0);
        expect(controller.remainingEventCount, 0);

        expect(controller.canShowNotification, isFalse);

        expect(controller.canAcknowledgeCurrentEvent, isFalse);

        // ==========================================
        // 관리자 팝업 및 음성 버튼 숨김
        // ==========================================

        expect(notificationDialog, findsNothing);
        expect(acknowledgeButton, findsNothing);

        expect(activationButton, findsNothing);
        expect(activatedButton, findsNothing);

        expect(hostKey.currentState!.isNotificationVisible, isFalse);

        // ==========================================
        // 음성 중단 및 세션별 활성화 초기화
        // ==========================================

        expect(soundService.stopCalls, greaterThan(originalStopCalls));

        expect(controller.isSoundUnlocked, isFalse);
        expect(controller.isSoundUnlocking, isFalse);
        expect(controller.canUnlockSound, isFalse);

        expect(controller.isPlayingRequest, isFalse);

        expect(controller.isRepeatTimerActive, isFalse);

        expect(soundService.playCalls.length, 1);

        // ==========================================
        // 직접 음성 활성화 및 알림 확인 차단
        // ==========================================

        await controller.unlockSound();

        await controller.acknowledgeCurrentEvent(11);

        await tester.pump();

        expect(soundService.unlockCalls, 1);
        expect(soundService.playCalls.length, 1);

        expect(controller.currentEvent, isNull);
        expect(controller.isSoundUnlocked, isFalse);

        // ==========================================
        // 서버 오류 제거
        //
        // 서버가 다시 정상 응답 가능한 상태라도
        // 종료된 관리자 알림 세션이 자동으로
        // 재시작되면 안 됨
        // ==========================================

        api.eventsError = null;

        api.pages.add(polling_test.page([polling_test.event(13)], 13));

        // ==========================================
        // 자동 재시도 및 잔여 반복 재생 방지
        // ==========================================

        for (int i = 0; i < 4; i++) {
          await tester.pump(const Duration(seconds: 30));

          await tester.pump();

          expect(pollingService.status, expectedStatus);

          expect(pollingService.isActive, isFalse);
          expect(pollingService.pendingEventCount, 0);

          expect(controller.currentEvent, isNull);
          expect(controller.trackedEventId, isNull);

          expect(controller.isSoundUnlocked, isFalse);

          expect(controller.isRepeatTimerActive, isFalse);

          expect(notificationDialog, findsNothing);
          expect(activationButton, findsNothing);
          expect(activatedButton, findsNothing);

          expect(soundService.playCalls.length, 1);
          expect(soundService.unlockCalls, 1);

          expect(hostKey.currentState!.isNotificationVisible, isFalse);
        }

        // ==========================================
        // 기존 관리자 작업 화면 및 입력값 유지
        // ==========================================

        expect(find.text('상품 수정 테스트'), findsOneWidget);

        expect(productNameController.text, originalText);

        expect(
          tester.state(find.byKey(productNameKey)),
          same(originalProductNameState),
        );

        expect(
          tester.state<NavigatorState>(find.byType(Navigator)),
          same(originalNavigator),
        );

        expect(controller, same(originalController));

        expect(hostKey.currentState, same(originalHostState));

        expect(controllerCreateCalls, 1);

        // ==========================================
        // 최종 관리자 알림 차단 상태 확인
        // ==========================================

        expect(pollingService.hasBaseline, isFalse);
        expect(pollingService.lastEventId, 0);

        expect(controller.firstDisplayedAt, isNull);
        expect(controller.playCount, 0);

        expect(controller.isSoundUnlocked, isFalse);

        expect(controller.isRepeatTimerActive, isFalse);

        expect(tester.takeException(), isNull);
      } finally {
        api.eventsError = null;

        pollingService.stop();

        await tester.pump();
      }
    });
  }
  // ==========================================
  // 153-15-5-6-4-8-6단계:
  // 계정 변경 및 이전 세션 알림 차단
  //
  // 기존 관리자 음성 활성화
  // 다중 알림 수신
  // 저장된 회원 ID 변경
  // Polling 자체 세션 불일치 감지
  // 이전 관리자 알림 대기열 제거
  // 음성 활성화 및 반복 타이머 초기화
  // 변경된 인증정보 임의 삭제 방지
  // 기존 Host 및 Navigator 유지
  // ==========================================

  testWidgets('33. 계정 변경 및 이전 관리자 세션 알림 차단', (tester) async {
    const productNameKey = ValueKey('product_name');

    final productNameController = TextEditingController();

    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());

      productNameController.dispose();
    });

    await prepareHostTest(
      tester,
      home: Scaffold(
        appBar: AppBar(title: const Text('상품 수정 테스트')),
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: TextField(
            key: productNameKey,
            controller: productNameController,
            decoration: const InputDecoration(labelText: '상품명'),
          ),
        ),
      ),
    );

    final activationButton = find.widgetWithText(ElevatedButton, '알림 음성 활성화');

    final activatedButton = find.widgetWithText(ElevatedButton, '알림 음성 ON');

    final acknowledgeButton = find.widgetWithText(ElevatedButton, '알림 확인');

    final notificationDialog = find.byType(AdminNotificationDialog);

    try {
      // ==========================================
      // 기존 관리자 Polling 정상 시작
      // ==========================================

      await startPollingForTest(tester);

      // ==========================================
      // 전역 음성 활성화
      // ==========================================

      await tester.tap(activationButton);

      await tester.pump();
      await tester.pumpAndSettle();

      expect(controller.isSoundUnlocked, isTrue);
      expect(soundService.unlockCalls, 1);
      expect(activatedButton, findsOneWidget);

      // ==========================================
      // 기존 관리자 작업 내용 입력
      // ==========================================

      await tester.enterText(find.byKey(productNameKey), '젊은할미 돼지고기장조림');

      await tester.pump();

      final originalText = productNameController.text;

      final originalProductNameState = tester.state(find.byKey(productNameKey));

      final originalNavigator = tester.state<NavigatorState>(
        find.byType(Navigator),
      );

      final originalController = controller;
      final originalHostState = hostKey.currentState;

      // ==========================================
      // 신규 주문 및 입금확인 이벤트 수신
      // ==========================================

      api.pages.add(
        polling_test.page([
          polling_test.event(11),
          polling_test.event(12, payment: true),
        ], 12),
      );

      await tester.pump(const Duration(seconds: 3));

      await tester.pump();
      await tester.pump();

      // ==========================================
      // 계정 변경 전 정상 알림 상태 확인
      // ==========================================

      expect(controller.currentEvent?.id, 11);
      expect(controller.trackedEventId, 11);

      expect(pollingService.pendingEventCount, 2);
      expect(pollingService.lastEventId, 12);
      expect(pollingService.hasBaseline, isTrue);

      expect(notificationDialog, findsOneWidget);
      expect(acknowledgeButton, findsOneWidget);

      expect(soundService.playCalls.length, 1);
      expect(controller.playCount, 1);

      expect(controller.isRepeatTimerActive, isTrue);

      final originalStopCalls = soundService.stopCalls;

      // ==========================================
      // 저장된 회원 ID 변경
      //
      // 기존 Polling 세션과 현재 저장된
      // 인증정보의 불일치 상황 재현
      //
      // pause() 및 stop() 직접 호출하지 않음
      // ==========================================

      final prefs = await SharedPreferences.getInstance();

      expect(prefs.getString('member_id'), polling_test.memberId);

      final changedMemberId = polling_test.memberId == '999' ? '998' : '999';

      await prefs.setString('member_id', changedMemberId);

      expect(prefs.getString('member_id'), changedMemberId);

      // ==========================================
      // 다음 Polling에서 계정 변경 감지
      // ==========================================

      await tester.pump(const Duration(seconds: 3));

      await tester.pump();
      await tester.pump();

      // ==========================================
      // 이전 관리자 Polling 세션 종료
      // ==========================================

      expect(pollingService.status, AdminNotificationPollingStatus.stopped);

      expect(pollingService.isActive, isFalse);
      expect(pollingService.hasBaseline, isFalse);

      expect(pollingService.lastEventId, 0);
      expect(pollingService.pendingEventCount, 0);
      expect(pollingService.pendingEvents, isEmpty);

      expect(pollingService.canExposePendingEvents, isFalse);

      expect(pollingService.canAcknowledgeEvents, isFalse);

      // ==========================================
      // 이전 관리자 알림 추적 정보 제거
      // ==========================================

      expect(controller.currentEvent, isNull);
      expect(controller.trackedEventId, isNull);

      expect(controller.firstDisplayedAt, isNull);
      expect(controller.playCount, 0);

      expect(controller.pendingEventCount, 0);
      expect(controller.remainingEventCount, 0);

      expect(controller.canShowNotification, isFalse);

      expect(controller.canAcknowledgeCurrentEvent, isFalse);

      // ==========================================
      // 이전 관리자 알림 UI 완전 숨김
      // ==========================================

      expect(notificationDialog, findsNothing);
      expect(acknowledgeButton, findsNothing);

      expect(activationButton, findsNothing);
      expect(activatedButton, findsNothing);

      expect(hostKey.currentState!.isNotificationVisible, isFalse);

      // ==========================================
      // 이전 세션 음성 및 반복 재생 종료
      // ==========================================

      expect(soundService.stopCalls, greaterThan(originalStopCalls));

      expect(controller.isSoundUnlocked, isFalse);
      expect(controller.isSoundUnlocking, isFalse);
      expect(controller.canUnlockSound, isFalse);

      expect(controller.isPlayingRequest, isFalse);

      expect(controller.isRepeatTimerActive, isFalse);

      expect(soundService.playCalls.length, 1);

      // ==========================================
      // 변경된 인증정보 임의 삭제 방지
      // ==========================================

      expect(prefs.getString('member_id'), changedMemberId);

      expect(prefs.getString('jwt_token'), polling_test.token);

      expect(prefs.getString('member_role'), 'ADMIN');

      // ==========================================
      // 이전 관리자 기능 직접 호출 차단
      // ==========================================

      await controller.unlockSound();

      await controller.acknowledgeCurrentEvent(11);

      await tester.pump();

      expect(soundService.unlockCalls, 1);
      expect(soundService.playCalls.length, 1);

      expect(controller.currentEvent, isNull);
      expect(controller.isSoundUnlocked, isFalse);

      // ==========================================
      // 이전 회원 ID 및 토큰을 이용한
      // Polling 재시작 차단
      // ==========================================

      final startFuture = pollingService.start(
        memberId: polling_test.memberId,
        token: polling_test.token,
      );

      await tester.pump();

      final started = await startFuture;

      await tester.pump();

      expect(started, isFalse);
      expect(pollingService.isActive, isFalse);
      expect(pollingService.hasBaseline, isFalse);

      // ==========================================
      // 추가 이벤트 준비
      //
      // 종료된 이전 세션에서는 수신 불가
      // ==========================================

      api.pages.add(polling_test.page([polling_test.event(13)], 13));

      // ==========================================
      // 이전 반복 재생 예정 시간 전체 경과
      // ==========================================

      for (int i = 0; i < 4; i++) {
        await tester.pump(const Duration(seconds: 30));

        await tester.pump();

        expect(pollingService.isActive, isFalse);
        expect(pollingService.pendingEventCount, 0);

        expect(controller.currentEvent, isNull);
        expect(controller.trackedEventId, isNull);

        expect(controller.isSoundUnlocked, isFalse);

        expect(controller.isRepeatTimerActive, isFalse);

        expect(notificationDialog, findsNothing);
        expect(activationButton, findsNothing);
        expect(activatedButton, findsNothing);

        expect(soundService.playCalls.length, 1);
        expect(soundService.unlockCalls, 1);

        expect(prefs.getString('member_id'), changedMemberId);

        expect(hostKey.currentState!.isNotificationVisible, isFalse);
      }

      // ==========================================
      // 기존 작업 화면 및 입력값 유지
      // ==========================================

      expect(find.text('상품 수정 테스트'), findsOneWidget);

      expect(productNameController.text, originalText);

      expect(
        tester.state(find.byKey(productNameKey)),
        same(originalProductNameState),
      );

      expect(
        tester.state<NavigatorState>(find.byType(Navigator)),
        same(originalNavigator),
      );

      expect(controller, same(originalController));

      expect(hostKey.currentState, same(originalHostState));

      expect(controllerCreateCalls, 1);

      // ==========================================
      // 최종 이전 관리자 세션 제거 확인
      // ==========================================

      expect(pollingService.lastEventId, 0);
      expect(pollingService.hasBaseline, isFalse);

      expect(controller.firstDisplayedAt, isNull);
      expect(controller.playCount, 0);

      expect(controller.isSoundUnlocked, isFalse);

      expect(controller.isRepeatTimerActive, isFalse);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();

      await tester.pump();
    }
  });

  // ==========================================
  // 153-15-5-6-4-8-7단계:
  // 통신 장애 및 복구 시 관리자 세션 보호
  //
  // 기존 관리자 음성 활성화
  // 다중 알림 수신
  // 일시적인 네트워크 장애 발생
  // 팝업 숨김 및 음성 재생 중단
  // 기존 세션 및 대기열 내부 보존
  // 자동 재시도 및 정상 통신 복구
  // 기존 알림 및 추가 이벤트 순차 처리
  // 최초 음성 중복 재생 방지
  // 기존 관리자 작업 화면 유지
  // ==========================================

  testWidgets('34. 통신 장애 및 복구 시 관리자 세션 보호', (tester) async {
    const productNameKey = ValueKey('product_name');

    final productNameController = TextEditingController();

    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());

      productNameController.dispose();
    });

    await prepareHostTest(
      tester,
      home: Scaffold(
        appBar: AppBar(title: const Text('상품 수정 테스트')),
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: TextField(
            key: productNameKey,
            controller: productNameController,
            decoration: const InputDecoration(labelText: '상품명'),
          ),
        ),
      ),
    );

    final activationButton = find.widgetWithText(ElevatedButton, '알림 음성 활성화');

    final activatedButton = find.widgetWithText(ElevatedButton, '알림 음성 ON');

    final acknowledgeButton = find.widgetWithText(ElevatedButton, '알림 확인');

    final notificationDialog = find.byType(AdminNotificationDialog);

    try {
      // ==========================================
      // 관리자 Polling 및 음성 활성화
      // ==========================================

      await startPollingForTest(tester);

      await tester.tap(activationButton);

      await tester.pump();
      await tester.pumpAndSettle();

      expect(controller.isSoundUnlocked, isTrue);
      expect(soundService.unlockCalls, 1);
      expect(activatedButton, findsOneWidget);

      // ==========================================
      // 기존 관리자 작업 내용 입력
      // ==========================================

      await tester.enterText(find.byKey(productNameKey), '젊은할미 돼지고기김치찜');

      await tester.pump();

      final originalText = productNameController.text;

      final originalProductNameState = tester.state(find.byKey(productNameKey));

      final originalNavigator = tester.state<NavigatorState>(
        find.byType(Navigator),
      );

      final originalController = controller;
      final originalHostState = hostKey.currentState;

      // ==========================================
      // 기존 신규 주문 및 입금확인 이벤트 수신
      // ==========================================

      final newOrderEvent = polling_test.event(11);

      final paymentEvent = polling_test.event(12, payment: true);

      final additionalEvent = polling_test.event(13);

      api.pages.add(polling_test.page([newOrderEvent, paymentEvent], 12));

      await tester.pump(const Duration(seconds: 3));

      await tester.pump();
      await tester.pump();

      // ==========================================
      // 통신 장애 발생 전 정상 상태 확인
      // ==========================================

      expect(controller.currentEvent?.id, 11);
      expect(controller.trackedEventId, 11);

      expect(pollingService.pendingEventCount, 2);
      expect(pollingService.lastEventId, 12);
      expect(pollingService.hasBaseline, isTrue);

      expect(notificationDialog, findsOneWidget);
      expect(acknowledgeButton, findsOneWidget);

      expect(soundService.playCalls.length, 1);
      expect(controller.playCount, 1);
      expect(controller.lastProcessedSlot, 0);

      expect(controller.isRepeatTimerActive, isTrue);

      final originalFirstDisplayedAt = controller.firstDisplayedAt!;

      final originalStopCalls = soundService.stopCalls;

      // ==========================================
      // 일시적인 네트워크 장애 발생
      // ==========================================

      api.eventsError = const AdminNotificationException(
        type: AdminNotificationErrorType.network,
        message: '테스트용 네트워크 연결 장애',
      );

      await tester.pump(const Duration(seconds: 3));

      await tester.pump();
      await tester.pump();

      // ==========================================
      // 통신 장애 상태 확인
      // ==========================================

      expect(pollingService.status, AdminNotificationPollingStatus.retrying);

      expect(pollingService.isActive, isTrue);
      expect(pollingService.failureCount, greaterThan(0));

      expect(pollingService.canExposePendingEvents, isFalse);

      expect(pollingService.canAcknowledgeEvents, isFalse);

      // ==========================================
      // 관리자 팝업 및 음성 버튼 숨김
      // ==========================================

      expect(controller.currentEvent, isNull);
      expect(controller.canShowNotification, isFalse);

      expect(notificationDialog, findsNothing);
      expect(acknowledgeButton, findsNothing);

      expect(activationButton, findsNothing);
      expect(activatedButton, findsNothing);

      expect(hostKey.currentState!.isNotificationVisible, isFalse);

      // ==========================================
      // 현재 음성 및 반복 타이머 중단
      // ==========================================

      expect(soundService.stopCalls, greaterThan(originalStopCalls));

      expect(controller.isRepeatTimerActive, isFalse);

      expect(controller.isPlayingRequest, isFalse);
      expect(controller.canUnlockSound, isFalse);

      expect(controller.canAcknowledgeCurrentEvent, isFalse);

      expect(soundService.playCalls.length, 1);

      // ==========================================
      // 기존 세션 및 이벤트 추적 정보 보존
      // ==========================================

      expect(pollingService.hasBaseline, isTrue);
      expect(pollingService.lastEventId, 12);

      // 통신 장애 중에는 대기열 외부 노출 차단
      expect(pollingService.pendingEvents, isEmpty);
      expect(pollingService.pendingEventCount, 0);

      expect(controller.trackedEventId, 11);

      expect(controller.firstDisplayedAt, originalFirstDisplayedAt);

      expect(controller.playCount, 1);
      expect(controller.lastProcessedSlot, 0);

      expect(controller.isSoundUnlocked, isTrue);
      expect(soundService.unlockCalls, 1);

      // ==========================================
      // 통신 장애 중 직접 기능 호출 차단
      // ==========================================

      await controller.unlockSound();

      await controller.acknowledgeCurrentEvent(11);

      await tester.pump();

      expect(soundService.unlockCalls, 1);
      expect(soundService.playCalls.length, 1);

      expect(controller.trackedEventId, 11);

      // ==========================================
      // 첫 번째 자동 재시도에서도 통신 장애 유지
      // ==========================================

      final failureCountBeforeRetry = pollingService.failureCount;

      await tester.pump(const Duration(seconds: 3));

      await tester.pump();
      await tester.pump();

      expect(pollingService.status, AdminNotificationPollingStatus.retrying);

      expect(pollingService.failureCount, greaterThan(failureCountBeforeRetry));

      expect(notificationDialog, findsNothing);
      expect(activationButton, findsNothing);
      expect(activatedButton, findsNothing);

      expect(soundService.playCalls.length, 1);

      expect(controller.isRepeatTimerActive, isFalse);

      expect(pollingService.lastEventId, 12);

      // ==========================================
      // 네트워크 연결 복구
      //
      // 장애 중 발생한 신규 주문 13번을
      // 다음 정상 Polling 응답으로 전달
      // ==========================================

      api.eventsError = null;

      api.pages.add(polling_test.page([additionalEvent], 13));

      // ==========================================
      // 자동 재시도에 의한 통신 복구 대기
      //
      // start(), resume() 직접 호출하지 않음
      // ==========================================

      for (
        int i = 0;
        i < 100 &&
            pollingService.status == AdminNotificationPollingStatus.retrying;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      await tester.pump();
      await tester.pump();

      // ==========================================
      // 통신 복구 및 기존 세션 유지 확인
      // ==========================================

      expect(pollingService.status, AdminNotificationPollingStatus.polling);

      expect(pollingService.isActive, isTrue);
      expect(pollingService.failureCount, 0);
      expect(pollingService.hasBaseline, isTrue);

      expect(pollingService.canExposePendingEvents, isTrue);

      expect(pollingService.canAcknowledgeEvents, isTrue);

      // ==========================================
      // 기존 대기열 복원 및 신규 이벤트 추가
      // ==========================================

      expect(pollingService.pendingEventCount, 3);
      expect(pollingService.lastEventId, 13);

      expect(pollingService.pendingEvents.map((event) => event.id).toList(), [
        11,
        12,
        13,
      ]);

      expect(controller.currentEvent?.id, 11);
      expect(controller.remainingEventCount, 2);

      expect(notificationDialog, findsOneWidget);
      expect(acknowledgeButton, findsOneWidget);

      expect(hostKey.currentState!.isNotificationVisible, isTrue);

      // ==========================================
      // 기존 음성 활성화 및 반복 재생 기준 유지
      // ==========================================

      expect(controller.isSoundUnlocked, isTrue);
      expect(soundService.isUnlocked, isTrue);

      expect(soundService.unlockCalls, 1);

      // 최초 음성 중복 재생 방지
      expect(soundService.playCalls.length, 1);
      expect(controller.playCount, 1);
      expect(controller.lastProcessedSlot, 0);

      expect(controller.firstDisplayedAt, originalFirstDisplayedAt);

      expect(controller.isRepeatTimerActive, isTrue);

      // ==========================================
      // 최초 표시 기준 30초 반복 재생 확인
      // ==========================================

      final delayUntilRepeat = controller.getDelayUntilSlot(1);

      expect(delayUntilRepeat, greaterThan(Duration.zero));

      await tester.pump(delayUntilRepeat);

      await tester.pump();
      await tester.pump();

      expect(controller.currentEvent?.id, 11);

      expect(soundService.playCalls.length, 2);
      expect(controller.playCount, 2);
      expect(controller.lastProcessedSlot, 1);

      expect(soundService.playCalls.last, newOrderEvent.eventType);

      expect(controller.firstDisplayedAt, originalFirstDisplayedAt);

      // ==========================================
      // 복원된 알림 및 추가 알림 순차 처리
      // ==========================================

      final expectedEvents = [newOrderEvent, paymentEvent, additionalEvent];

      for (int i = 0; i < expectedEvents.length; i++) {
        final expectedEvent = expectedEvents[i];

        expect(controller.currentEvent?.id, expectedEvent.id);

        expect(pollingService.pendingEventCount, expectedEvents.length - i);

        expect(notificationDialog, findsOneWidget);
        expect(acknowledgeButton, findsOneWidget);

        expect(soundService.playCalls.length, i + 2);

        expect(soundService.playCalls.last, expectedEvent.eventType);

        expect(controller.playCount, i == 0 ? 2 : 1);

        expect(soundService.unlockCalls, 1);
        expect(controllerCreateCalls, 1);

        expect(productNameController.text, originalText);

        await tester.ensureVisible(acknowledgeButton);

        await tester.tap(acknowledgeButton);

        await tester.pump();
        await tester.pump();
        await tester.pump();
      }

      // ==========================================
      // 전체 알림 확인 완료
      // ==========================================

      expect(controller.currentEvent, isNull);
      expect(pollingService.pendingEventCount, 0);
      expect(pollingService.lastEventId, 13);

      expect(notificationDialog, findsNothing);

      expect(hostKey.currentState!.isNotificationVisible, isFalse);

      expect(controller.isRepeatTimerActive, isFalse);

      // ==========================================
      // 전체 음성 재생 유형 및 순서 확인
      // ==========================================

      expect(soundService.playCalls, [
        newOrderEvent.eventType,
        newOrderEvent.eventType,
        paymentEvent.eventType,
        additionalEvent.eventType,
      ]);

      // ==========================================
      // 기존 관리자 인증정보 유지
      // ==========================================

      final prefs = await SharedPreferences.getInstance();

      expect(prefs.getString('member_id'), polling_test.memberId);

      expect(prefs.getString('jwt_token'), polling_test.token);

      expect(prefs.getString('member_role'), 'ADMIN');

      // ==========================================
      // 기존 관리자 작업 화면 및 입력값 유지
      // ==========================================

      expect(find.text('상품 수정 테스트'), findsOneWidget);

      expect(productNameController.text, originalText);

      expect(
        tester.state(find.byKey(productNameKey)),
        same(originalProductNameState),
      );

      expect(
        tester.state<NavigatorState>(find.byType(Navigator)),
        same(originalNavigator),
      );

      expect(controller, same(originalController));

      expect(hostKey.currentState, same(originalHostState));

      expect(controllerCreateCalls, 1);

      expect(controller.isSoundUnlocked, isTrue);
      expect(activatedButton, findsOneWidget);

      expect(soundService.unlockCalls, 1);

      // ==========================================
      // 잔여 반복 재생 타이머 보호
      // ==========================================

      await tester.pump(const Duration(seconds: 95));

      await tester.pump();

      expect(soundService.playCalls.length, 4);

      expect(controller.currentEvent, isNull);

      expect(controller.isRepeatTimerActive, isFalse);

      expect(pollingService.status, AdminNotificationPollingStatus.polling);

      expect(pollingService.failureCount, 0);

      expect(tester.takeException(), isNull);
    } finally {
      api.eventsError = null;

      pollingService.stop();

      await tester.pump();
    }
  });
  // ==========================================
  // 153-15-5-6-4-9-1단계:
  // Host 재빌드 시 Controller 및 알림 상태 유지
  //
  // 상위 위젯 반복 재빌드
  // 기존 Host State 및 Controller 유지
  // 기존 Navigator 및 입력값 유지
  // 음성 활성화 상태 유지
  // 현재 알림 및 대기열 유지
  // 반복 재생 기준 시각 유지
  // 음성 중복 재생 방지
  // ==========================================

  testWidgets('35. Host 재빌드 시 Controller 및 알림 상태 유지', (tester) async {
    const productNameKey = ValueKey('product_name');

    final productNameController = TextEditingController();

    final rebuildNotifier = ValueNotifier<int>(0);

    api = polling_test.FakeApi();

    pollingService = polling_test.createService(api);

    soundService = controller_test.FakeSoundService();

    hostKey = GlobalKey<AdminNotificationHostState>();

    controllerCreateCalls = 0;

    int parentBuildCalls = 0;

    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());

      pollingService.dispose();

      rebuildNotifier.dispose();
      productNameController.dispose();

      await tester.pump();
    });

    // ==========================================
    // 상위 위젯 재빌드 테스트 환경 구성
    // ==========================================

    final home = Scaffold(
      appBar: AppBar(title: const Text('상품 수정 테스트')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: TextField(
          key: productNameKey,
          controller: productNameController,
          decoration: const InputDecoration(labelText: '상품명'),
        ),
      ),
    );

    await tester.pumpWidget(
      ValueListenableBuilder<int>(
        valueListenable: rebuildNotifier,
        builder: (context, value, child) {
          parentBuildCalls++;

          return MaterialApp(
            builder: (context, navigatorChild) {
              return AdminNotificationHost.forTesting(
                key: hostKey,
                isWeb: true,
                controllerFactory: () {
                  controllerCreateCalls++;

                  controller = AdminNotificationController(
                    pollingService: pollingService,
                    soundService: soundService,
                    now: () => tester.binding.clock.now(),
                  );

                  return controller;
                },
                child: navigatorChild ?? const SizedBox.shrink(),
              );
            },
            home: home,
          );
        },
      ),
    );

    await tester.pump();

    final activationButton = find.widgetWithText(ElevatedButton, '알림 음성 활성화');

    final activatedButton = find.widgetWithText(ElevatedButton, '알림 음성 ON');

    final acknowledgeButton = find.widgetWithText(ElevatedButton, '알림 확인');

    final notificationDialog = find.byType(AdminNotificationDialog);

    try {
      // ==========================================
      // 관리자 Polling 및 음성 활성화
      // ==========================================

      await startPollingForTest(tester);

      await tester.tap(activationButton);

      await tester.pump();
      await tester.pumpAndSettle();

      expect(controller.isSoundUnlocked, isTrue);
      expect(soundService.unlockCalls, 1);
      expect(controllerCreateCalls, 1);

      // ==========================================
      // 기존 관리자 작업 내용 입력
      // ==========================================

      await tester.enterText(find.byKey(productNameKey), '젊은할미 소고기장조림');

      await tester.pump();

      final originalText = productNameController.text;

      final originalInputState = tester.state(find.byKey(productNameKey));

      final originalNavigator = tester.state<NavigatorState>(
        find.byType(Navigator),
      );

      final originalController = controller;
      final originalHostState = hostKey.currentState;

      final originalParentBuildCalls = parentBuildCalls;

      // ==========================================
      // 공통 상태 유지 검증 함수
      // ==========================================

      void verifyPreservedState() {
        expect(controller, same(originalController));

        expect(hostKey.currentState, same(originalHostState));

        expect(
          tester.state<NavigatorState>(find.byType(Navigator)),
          same(originalNavigator),
        );

        expect(
          tester.state(find.byKey(productNameKey)),
          same(originalInputState),
        );

        expect(productNameController.text, originalText);

        expect(controllerCreateCalls, 1);

        expect(controller.isDisposed, isFalse);

        expect(controller.isSoundUnlocked, isTrue);
        expect(soundService.isUnlocked, isTrue);

        expect(soundService.unlockCalls, 1);
        expect(soundService.disposeCalls, 0);

        expect(pollingService.status, AdminNotificationPollingStatus.polling);
      }

      // ==========================================
      // 알림이 없는 상태에서 상위 위젯 재빌드
      // ==========================================

      for (int i = 0; i < 5; i++) {
        rebuildNotifier.value++;

        await tester.pump();

        verifyPreservedState();

        expect(notificationDialog, findsNothing);
        expect(activatedButton, findsOneWidget);

        expect(soundService.playCalls, isEmpty);
      }

      expect(parentBuildCalls, originalParentBuildCalls + 5);

      // ==========================================
      // 신규 주문 및 입금확인 이벤트 수신
      // ==========================================

      final newOrderEvent = polling_test.event(11);

      final paymentEvent = polling_test.event(12, payment: true);

      api.pages.add(polling_test.page([newOrderEvent, paymentEvent], 12));

      await tester.pump(const Duration(seconds: 3));

      await tester.pump();
      await tester.pump();

      expect(controller.currentEvent?.id, 11);
      expect(pollingService.pendingEventCount, 2);

      expect(notificationDialog, findsOneWidget);

      expect(soundService.playCalls.length, 1);
      expect(controller.playCount, 1);

      expect(controller.isRepeatTimerActive, isTrue);

      final originalFirstDisplayedAt = controller.firstDisplayedAt;

      final originalStopCalls = soundService.stopCalls;

      // ==========================================
      // 알림 표시 중 상위 위젯 재빌드
      // ==========================================

      for (int i = 0; i < 5; i++) {
        rebuildNotifier.value++;

        await tester.pump();

        verifyPreservedState();

        expect(controller.currentEvent?.id, 11);
        expect(controller.trackedEventId, 11);

        expect(pollingService.pendingEventCount, 2);
        expect(pollingService.lastEventId, 12);

        expect(notificationDialog, findsOneWidget);
        expect(acknowledgeButton, findsOneWidget);

        expect(hostKey.currentState!.isNotificationVisible, isTrue);

        expect(soundService.playCalls.length, 1);
        expect(controller.playCount, 1);
        expect(controller.lastProcessedSlot, 0);

        expect(controller.firstDisplayedAt, originalFirstDisplayedAt);

        expect(soundService.stopCalls, originalStopCalls);

        expect(controller.isRepeatTimerActive, isTrue);
      }

      // 상위 위젯 총 10회 재빌드 확인
      expect(parentBuildCalls, originalParentBuildCalls + 10);

      // ==========================================
      // 기존 30초 반복 재생 정상 유지
      // ==========================================

      final delay = controller.getDelayUntilSlot(1);

      expect(delay, greaterThan(Duration.zero));

      await tester.pump(delay);

      await tester.pump();
      await tester.pump();

      expect(controller.currentEvent?.id, 11);

      expect(controller.playCount, 2);
      expect(controller.lastProcessedSlot, 1);

      expect(soundService.playCalls.length, 2);

      expect(controller.firstDisplayedAt, originalFirstDisplayedAt);

      verifyPreservedState();

      // ==========================================
      // 첫 번째 알림 확인
      // ==========================================

      await tester.ensureVisible(acknowledgeButton);

      await tester.tap(acknowledgeButton);

      await tester.pump();
      await tester.pump();
      await tester.pump();

      expect(controller.currentEvent?.id, 12);
      expect(pollingService.pendingEventCount, 1);

      expect(controller.playCount, 1);
      expect(soundService.playCalls.length, 3);

      expect(soundService.playCalls.last, paymentEvent.eventType);

      verifyPreservedState();

      // ==========================================
      // 마지막 알림 확인
      // ==========================================

      await tester.ensureVisible(acknowledgeButton);

      await tester.tap(acknowledgeButton);

      await tester.pump();
      await tester.pump();

      expect(controller.currentEvent, isNull);
      expect(pollingService.pendingEventCount, 0);

      expect(notificationDialog, findsNothing);
      expect(activatedButton, findsOneWidget);

      expect(controller.isRepeatTimerActive, isFalse);

      expect(soundService.playCalls, [
        newOrderEvent.eventType,
        newOrderEvent.eventType,
        paymentEvent.eventType,
      ]);

      verifyPreservedState();

      // ==========================================
      // 잔여 반복 재생 타이머 보호
      // ==========================================

      await tester.pump(const Duration(seconds: 95));

      await tester.pump();

      expect(soundService.playCalls.length, 3);

      expect(controller.isRepeatTimerActive, isFalse);

      expect(controllerCreateCalls, 1);

      verifyPreservedState();

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();

      await tester.pump();
    }
  });
  // ==========================================
  // 153-15-5-6-4-9-2단계:
  // Host 제거 시 음성·타이머·리스너 정리
  //
  // 관리자 음성 활성화 및 다중 알림 수신
  // 알림 표시 중 Host 제거
  // Controller 및 SoundService 자원 해제
  // 반복 재생 타이머 취소
  // PollingService 독립적인 생명주기 유지
  // Host 제거 이후 추가 이벤트 수신
  // 제거된 Controller 음성 재생 방지
  // 전역 키보드 핸들러 제거 확인
  // ==========================================

  testWidgets('36. Host 제거 시 음성 타이머 및 리스너 정리', (tester) async {
    await prepareHostTest(
      tester,
      home: Scaffold(
        appBar: AppBar(title: const Text('관리자 화면 테스트')),
        body: const Center(child: Text('기존 관리자 작업 화면')),
      ),
    );

    final activationButton = find.widgetWithText(ElevatedButton, '알림 음성 활성화');

    final notificationDialog = find.byType(AdminNotificationDialog);

    try {
      // ==========================================
      // 관리자 Polling 및 음성 활성화
      // ==========================================

      await startPollingForTest(tester);

      await tester.tap(activationButton);

      await tester.pump();
      await tester.pumpAndSettle();

      expect(controller.isSoundUnlocked, isTrue);
      expect(soundService.unlockCalls, 1);

      expect(controller.isDisposed, isFalse);
      expect(soundService.disposeCalls, 0);

      final originalController = controller;
      final originalHostState = hostKey.currentState!;

      // ==========================================
      // 신규 주문 및 입금확인 이벤트 수신
      // ==========================================

      final newOrderEvent = polling_test.event(11);

      final paymentEvent = polling_test.event(12, payment: true);

      api.pages.add(polling_test.page([newOrderEvent, paymentEvent], 12));

      await tester.pump(const Duration(seconds: 3));

      await tester.pump();
      await tester.pump();

      // ==========================================
      // Host 제거 전 정상 상태 확인
      // ==========================================

      expect(controller.currentEvent?.id, 11);
      expect(controller.trackedEventId, 11);

      expect(pollingService.pendingEventCount, 2);
      expect(pollingService.lastEventId, 12);

      expect(notificationDialog, findsOneWidget);

      expect(originalHostState.isNotificationVisible, isTrue);

      expect(soundService.playCalls.length, 1);
      expect(controller.playCount, 1);

      expect(controller.isRepeatTimerActive, isTrue);

      final originalStopCalls = soundService.stopCalls;

      // ==========================================
      // 알림 표시 중 기존 Host 제거
      //
      // PollingService.stop() 또는 dispose()
      // 직접 호출하지 않음
      // ==========================================

      int escapeShortcutCalls = 0;

      final replacementFocusNode = FocusNode();

      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());

        replacementFocusNode.dispose();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.escape): () {
                  escapeShortcutCalls++;
                },
              },
              child: Focus(
                focusNode: replacementFocusNode,
                autofocus: true,
                child: const Center(child: Text('Host 제거 이후 화면')),
              ),
            ),
          ),
        ),
      );

      await tester.pump();
      await tester.pumpAndSettle();

      // ==========================================
      // 기존 Host 제거 확인
      // ==========================================

      expect(hostKey.currentState, isNull);
      expect(originalHostState.mounted, isFalse);

      expect(find.byType(AdminNotificationHost), findsNothing);

      expect(notificationDialog, findsNothing);

      expect(find.text('Host 제거 이후 화면'), findsOneWidget);

      // ==========================================
      // Controller 및 SoundService 자원 해제
      // ==========================================

      expect(originalController.isDisposed, isTrue);

      expect(soundService.disposed, isTrue);
      expect(soundService.disposeCalls, 1);

      expect(soundService.stopCalls, greaterThan(originalStopCalls));

      expect(originalController.isRepeatTimerActive, isFalse);

      expect(originalController.isPlayingRequest, isFalse);

      expect(originalController.trackedEventId, isNull);

      expect(originalController.firstDisplayedAt, isNull);

      expect(originalController.playCount, 0);

      // ==========================================
      // PollingService 독립적인 생명주기 유지
      //
      // Host 제거가 관리자 세션 종료를
      // 의미하는 것은 아님
      // ==========================================

      expect(pollingService.status, AdminNotificationPollingStatus.polling);

      expect(pollingService.isActive, isTrue);
      expect(pollingService.hasBaseline, isTrue);

      expect(pollingService.lastEventId, 12);
      expect(pollingService.pendingEventCount, 2);

      expect(pollingService.pendingEvents.map((event) => event.id).toList(), [
        11,
        12,
      ]);

      // ==========================================
      // Host 제거 이후 ESC 입력 정상 처리
      // ==========================================

      replacementFocusNode.requestFocus();

      await tester.pump();

      expect(replacementFocusNode.hasFocus, isTrue);

      for (int i = 0; i < 3; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);

        await tester.pump();
      }

      expect(escapeShortcutCalls, 3);

      // ==========================================
      // Host 제거 이후 추가 이벤트 수신
      //
      // PollingService는 계속 작동하지만
      // 제거된 Controller는 반응하지 않아야 함
      // ==========================================

      final stopCallsAfterDispose = soundService.stopCalls;

      api.pages.add(polling_test.page([polling_test.event(13)], 13));

      await tester.pump(const Duration(seconds: 3));

      await tester.pump();
      await tester.pump();

      expect(pollingService.status, AdminNotificationPollingStatus.polling);

      expect(pollingService.lastEventId, 13);
      expect(pollingService.pendingEventCount, 3);

      expect(pollingService.pendingEvents.map((event) => event.id).toList(), [
        11,
        12,
        13,
      ]);

      expect(originalController.isDisposed, isTrue);

      expect(originalController.trackedEventId, isNull);

      expect(originalController.isRepeatTimerActive, isFalse);

      expect(soundService.playCalls.length, 1);
      expect(soundService.unlockCalls, 1);

      expect(soundService.stopCalls, stopCallsAfterDispose);

      expect(soundService.disposeCalls, 1);

      expect(notificationDialog, findsNothing);

      // ==========================================
      // 이전 반복 재생 예정 시간 전체 경과
      // ==========================================

      for (int i = 0; i < 4; i++) {
        await tester.pump(const Duration(seconds: 30));

        await tester.pump();

        expect(originalController.isDisposed, isTrue);

        expect(originalController.isRepeatTimerActive, isFalse);

        expect(originalController.trackedEventId, isNull);

        expect(soundService.playCalls.length, 1);
        expect(soundService.unlockCalls, 1);
        expect(soundService.disposeCalls, 1);

        expect(soundService.stopCalls, stopCallsAfterDispose);

        expect(notificationDialog, findsNothing);

        expect(pollingService.status, AdminNotificationPollingStatus.polling);

        expect(pollingService.pendingEventCount, 3);
      }

      // ==========================================
      // 최종 자원 해제 및 독립성 확인
      // ==========================================

      expect(controllerCreateCalls, 1);

      expect(originalController.isDisposed, isTrue);

      expect(soundService.disposeCalls, 1);

      expect(originalController.isRepeatTimerActive, isFalse);

      expect(pollingService.isActive, isTrue);
      expect(pollingService.lastEventId, 13);

      expect(find.text('Host 제거 이후 화면'), findsOneWidget);

      expect(tester.takeException(), isNull);
    } finally {
      // 테스트 종료를 위한 Polling 정리
      pollingService.stop();

      await tester.pump();
    }
  });
  // ==========================================
  // 153-15-5-6-4-9-3단계:
  // Host 재생성 시 중복 Controller 및 음성 보호
  //
  // 기존 Host 및 Controller 제거
  // 기존 PollingService 유지
  // Host가 없는 동안 추가 이벤트 수신
  // 새로운 Host 및 Controller 생성
  // 기존 알림 대기열 정상 연결
  // 음성 활성화 상태 독립 관리
  // 제거된 Controller 추가 재생 방지
  // 다중 알림 순차 처리
  // ==========================================

  testWidgets('37. Host 재생성 시 중복 Controller 및 음성 보호', (tester) async {
    await prepareHostTest(
      tester,
      home: const Scaffold(body: Center(child: Text('기존 관리자 화면'))),
    );

    final activationButton = find.widgetWithText(ElevatedButton, '알림 음성 활성화');

    final activatedButton = find.widgetWithText(ElevatedButton, '알림 음성 ON');

    final acknowledgeButton = find.widgetWithText(ElevatedButton, '알림 확인');

    final notificationDialog = find.byType(AdminNotificationDialog);

    try {
      // ==========================================
      // 기존 관리자 Polling 및 음성 활성화
      // ==========================================

      await startPollingForTest(tester);

      await tester.tap(activationButton);

      await tester.pump();
      await tester.pumpAndSettle();

      expect(controller.isSoundUnlocked, isTrue);
      expect(soundService.unlockCalls, 1);
      expect(controllerCreateCalls, 1);

      final originalController = controller;
      final originalSoundService = soundService;
      final originalHostState = hostKey.currentState!;
      final originalPollingService = pollingService;

      // ==========================================
      // 신규 주문 및 입금확인 이벤트 수신
      // ==========================================

      final newOrderEvent = polling_test.event(11);

      final paymentEvent = polling_test.event(12, payment: true);

      final additionalEvent = polling_test.event(13);

      api.pages.add(polling_test.page([newOrderEvent, paymentEvent], 12));

      await tester.pump(const Duration(seconds: 3));

      await tester.pump();
      await tester.pump();

      expect(controller.currentEvent?.id, 11);
      expect(pollingService.pendingEventCount, 2);

      expect(notificationDialog, findsOneWidget);

      expect(originalSoundService.playCalls.length, 1);

      expect(originalController.isRepeatTimerActive, isTrue);

      // ==========================================
      // 기존 Host 제거
      // ==========================================

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: Center(child: Text('Host 제거 상태'))),
        ),
      );

      await tester.pump();

      expect(originalHostState.mounted, isFalse);
      expect(originalController.isDisposed, isTrue);

      expect(originalSoundService.disposed, isTrue);
      expect(originalSoundService.disposeCalls, 1);

      expect(originalController.isRepeatTimerActive, isFalse);

      expect(hostKey.currentState, isNull);
      expect(notificationDialog, findsNothing);

      // ==========================================
      // 기존 PollingService 및 대기열 유지
      // ==========================================

      expect(pollingService, same(originalPollingService));

      expect(pollingService.status, AdminNotificationPollingStatus.polling);

      expect(pollingService.hasBaseline, isTrue);
      expect(pollingService.lastEventId, 12);
      expect(pollingService.pendingEventCount, 2);

      final oldStopCalls = originalSoundService.stopCalls;

      // ==========================================
      // Host가 없는 동안 추가 이벤트 수신
      // ==========================================

      api.pages.add(polling_test.page([additionalEvent], 13));

      await tester.pump(const Duration(seconds: 3));

      await tester.pump();
      await tester.pump();

      expect(pollingService.lastEventId, 13);
      expect(pollingService.pendingEventCount, 3);

      expect(pollingService.pendingEvents.map((event) => event.id).toList(), [
        11,
        12,
        13,
      ]);

      expect(originalSoundService.playCalls.length, 1);

      expect(originalSoundService.stopCalls, oldStopCalls);

      // ==========================================
      // 새로운 SoundService 생성
      //
      // 기존 SoundService는 이미 dispose되었으므로
      // 새로운 Controller에서 재사용하지 않음
      // ==========================================

      final newSoundService = controller_test.FakeSoundService();

      soundService = newSoundService;

      // ==========================================
      // 새로운 Host 생성
      //
      // 기존 PollingService 재사용
      // PollingService.start() 재호출하지 않음
      // ==========================================

      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) {
            return AdminNotificationHost.forTesting(
              key: hostKey,
              isWeb: true,
              controllerFactory: () {
                controllerCreateCalls++;

                controller = AdminNotificationController(
                  pollingService: pollingService,
                  soundService: newSoundService,
                  now: () => tester.binding.clock.now(),
                );

                return controller;
              },
              child: child ?? const SizedBox.shrink(),
            );
          },
          home: const Scaffold(body: Center(child: Text('새로운 관리자 화면'))),
        ),
      );

      await tester.pump();
      await tester.pump();

      // ==========================================
      // 새로운 Host 및 Controller 생성 확인
      // ==========================================

      expect(controllerCreateCalls, 2);

      expect(controller, isNot(same(originalController)));

      expect(hostKey.currentState, isNot(same(originalHostState)));

      expect(hostKey.currentState!.mounted, isTrue);

      expect(originalController.isDisposed, isTrue);
      expect(controller.isDisposed, isFalse);

      expect(newSoundService.disposed, isFalse);
      expect(newSoundService.disposeCalls, 0);

      final newController = controller;
      final newHostState = hostKey.currentState;

      // ==========================================
      // 기존 PollingService 재사용 확인
      // ==========================================

      expect(pollingService, same(originalPollingService));

      expect(pollingService.status, AdminNotificationPollingStatus.polling);

      expect(pollingService.hasBaseline, isTrue);
      expect(pollingService.lastEventId, 13);
      expect(pollingService.pendingEventCount, 3);

      // ==========================================
      // 기존 알림 대기열 정상 연결
      // ==========================================

      expect(controller.currentEvent?.id, 11);
      expect(controller.remainingEventCount, 2);

      expect(notificationDialog, findsOneWidget);
      expect(acknowledgeButton, findsOneWidget);

      expect(hostKey.currentState!.isNotificationVisible, isTrue);

      // ==========================================
      // 새로운 Controller 음성 활성화 상태 확인
      //
      // 이전 Controller의 음성 활성화 상태를
      // 그대로 상속하지 않음
      // ==========================================

      expect(controller.isSoundUnlocked, isFalse);
      expect(newSoundService.isUnlocked, isFalse);

      expect(newSoundService.unlockCalls, 0);
      expect(newSoundService.playCalls, isEmpty);

      expect(originalSoundService.playCalls.length, 1);

      expect(activationButton, findsOneWidget);
      expect(activatedButton, findsNothing);

      // ==========================================
      // 새로운 Host의 팝업 내부 음성 활성화
      // ==========================================

      await tester.ensureVisible(activationButton);

      await tester.tap(activationButton);

      await tester.pump();
      await tester.pump();

      expect(controller.isSoundUnlocked, isTrue);
      expect(newSoundService.unlockCalls, 1);

      expect(controller.currentEvent?.id, 11);

      expect(newSoundService.playCalls.length, 1);
      expect(controller.playCount, 1);

      expect(newSoundService.playCalls.last, newOrderEvent.eventType);

      expect(originalSoundService.playCalls.length, 1);

      // ==========================================
      // 새로운 Controller의 반복 재생 확인
      // ==========================================

      final delay = controller.getDelayUntilSlot(1);

      expect(delay, greaterThan(Duration.zero));

      await tester.pump(delay);

      await tester.pump();
      await tester.pump();

      expect(controller.currentEvent?.id, 11);

      expect(controller.playCount, 2);
      expect(controller.lastProcessedSlot, 1);

      expect(newSoundService.playCalls.length, 2);

      // 기존 Controller에서는 추가 재생 불가
      expect(originalSoundService.playCalls.length, 1);

      expect(originalController.isRepeatTimerActive, isFalse);

      // ==========================================
      // 기존 대기열 순차 처리
      // ==========================================

      final expectedEvents = [newOrderEvent, paymentEvent, additionalEvent];

      for (int i = 0; i < expectedEvents.length; i++) {
        final expectedEvent = expectedEvents[i];

        expect(controller.currentEvent?.id, expectedEvent.id);

        expect(pollingService.pendingEventCount, expectedEvents.length - i);

        expect(notificationDialog, findsOneWidget);

        expect(newSoundService.playCalls.length, i + 2);

        expect(newSoundService.playCalls.last, expectedEvent.eventType);

        expect(originalController.isDisposed, isTrue);

        expect(originalSoundService.playCalls.length, 1);

        expect(originalSoundService.stopCalls, oldStopCalls);

        expect(controller, same(newController));

        expect(hostKey.currentState, same(newHostState));

        expect(controllerCreateCalls, 2);

        await tester.ensureVisible(acknowledgeButton);

        await tester.tap(acknowledgeButton);

        await tester.pump();
        await tester.pump();
        await tester.pump();
      }

      // ==========================================
      // 전체 알림 확인 완료
      // ==========================================

      expect(controller.currentEvent, isNull);
      expect(pollingService.pendingEventCount, 0);
      expect(pollingService.lastEventId, 13);

      expect(notificationDialog, findsNothing);
      expect(activatedButton, findsOneWidget);

      expect(controller.isRepeatTimerActive, isFalse);

      expect(newSoundService.playCalls, [
        newOrderEvent.eventType,
        newOrderEvent.eventType,
        paymentEvent.eventType,
        additionalEvent.eventType,
      ]);

      // ==========================================
      // 기존 Controller 및 음성 완전 종료 확인
      // ==========================================

      await tester.pump(const Duration(seconds: 95));

      await tester.pump();

      expect(originalController.isDisposed, isTrue);
      expect(originalSoundService.disposed, isTrue);

      expect(originalSoundService.disposeCalls, 1);
      expect(originalSoundService.playCalls.length, 1);

      expect(originalSoundService.stopCalls, oldStopCalls);

      expect(originalController.isRepeatTimerActive, isFalse);

      // ==========================================
      // 새로운 Controller 단독 정상 작동 확인
      // ==========================================

      expect(controller, same(newController));
      expect(controller.isDisposed, isFalse);

      expect(controllerCreateCalls, 2);

      expect(newSoundService.unlockCalls, 1);
      expect(newSoundService.playCalls.length, 4);
      expect(newSoundService.disposeCalls, 0);

      expect(controller.isRepeatTimerActive, isFalse);

      expect(pollingService, same(originalPollingService));

      expect(pollingService.status, AdminNotificationPollingStatus.polling);

      expect(find.text('새로운 관리자 화면'), findsOneWidget);

      expect(tester.takeException(), isNull);
    } finally {
      pollingService.stop();

      await tester.pump();
    }
  });
}
