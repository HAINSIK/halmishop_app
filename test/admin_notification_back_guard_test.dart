import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:halmishop_app/widgets/admin_notification_back_guard.dart';

// ==========================================
// 153-15-5-6-4-5-4단계:
// 관리자 알림 BackGuard 자동화 테스트
// ==========================================

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // ==========================================
  // 00. 비웹 환경 뒤로가기 보호 미적용
  // ==========================================

  testWidgets('00. 비웹 환경에서 BackGuard 뒤로가기 보호 미적용', (tester) async {
    int visibilityCheckCalls = 0;

    final guard = AdminNotificationBackGuard.forTesting(
      isWeb: false,
      isNotificationVisible: () {
        visibilityCheckCalls++;

        return true;
      },
    );

    addTearDown(guard.dispose);

    // 비웹 환경 등록 시도
    guard.register();

    // 뒤로가기 이벤트 전달
    final handled = await guard.didPopRoute();

    // 비웹 환경에서는 뒤로가기 차단하지 않음
    expect(handled, isFalse);

    // 알림 표시 여부도 검사하지 않음
    expect(visibilityCheckCalls, 0);

    // 중복 등록 시도
    guard.register();

    expect(await guard.didPopRoute(), isFalse);

    expect(visibilityCheckCalls, 0);

    // 종료 후에도 뒤로가기 차단하지 않음
    guard.dispose();

    expect(await guard.didPopRoute(), isFalse);

    expect(visibilityCheckCalls, 0);

    expect(tester.takeException(), isNull);
  });

  // ==========================================
  // 01. 웹 환경 BackGuard 등록 전후 보호
  // ==========================================

  testWidgets('01. 웹 환경에서 BackGuard 등록 전후 보호', (tester) async {
    bool notificationVisible = false;

    int visibilityCheckCalls = 0;

    final guard = AdminNotificationBackGuard.forTesting(
      isWeb: true,
      isNotificationVisible: () {
        visibilityCheckCalls++;

        return notificationVisible;
      },
    );

    addTearDown(guard.dispose);

    // ==========================================
    // 등록 전에는 보호 기능 미적용
    // ==========================================

    notificationVisible = true;

    expect(await guard.didPopRoute(), isFalse);

    expect(visibilityCheckCalls, 0);

    // ==========================================
    // BackGuard 등록
    // ==========================================

    guard.register();

    // 알림이 없는 경우
    notificationVisible = false;

    expect(await guard.didPopRoute(), isFalse);

    expect(visibilityCheckCalls, 1);

    // 알림이 표시된 경우
    notificationVisible = true;

    expect(await guard.didPopRoute(), isTrue);

    expect(visibilityCheckCalls, 2);

    // 알림이 확인된 경우
    notificationVisible = false;

    expect(await guard.didPopRoute(), isFalse);

    expect(visibilityCheckCalls, 3);

    // ==========================================
    // BackGuard 종료 후 보호 기능 미적용
    // ==========================================

    guard.dispose();

    notificationVisible = true;

    expect(await guard.didPopRoute(), isFalse);

    // 종료 후에는 표시 여부 검사하지 않음
    expect(visibilityCheckCalls, 3);

    expect(tester.takeException(), isNull);
  });

  // ==========================================
  // 02. BackGuard 중복 등록 및 종료 보호
  // ==========================================

  testWidgets('02. BackGuard 중복 등록 및 종료 보호', (tester) async {
    int visibilityCheckCalls = 0;

    final guard = AdminNotificationBackGuard.forTesting(
      isWeb: true,
      isNotificationVisible: () {
        visibilityCheckCalls++;

        return true;
      },
    );

    addTearDown(guard.dispose);

    // 중복 등록 시도
    guard.register();
    guard.register();
    guard.register();

    // Flutter Binding을 통한 실제 이벤트 전달
    final handled = await WidgetsBinding.instance.handlePopRoute();

    expect(handled, isTrue);

    // 알림 표시 여부 검사 1회
    expect(visibilityCheckCalls, 1);

    // 중복 종료 시도
    guard.dispose();
    guard.dispose();
    guard.dispose();

    // 종료된 Guard는 이벤트 처리하지 않음
    expect(await guard.didPopRoute(), isFalse);

    expect(visibilityCheckCalls, 1);

    expect(tester.takeException(), isNull);
  });
  // ==========================================
  // 153-15-5-6-4-5-5단계:
  // Flutter 뒤로가기 이벤트 차단 검증
  //
  // MaterialApp보다 먼저 BackGuard 등록
  // 기존 관리자 화면 이동
  // 상품 수정 화면 및 입력값 유지
  // Flutter Binding 뒤로가기 이벤트 차단
  // 기존 Navigator 및 Route 유지
  // ==========================================

  testWidgets('03. 관리자 알림 표시 중 Flutter 뒤로가기 이벤트 차단', (tester) async {
    bool notificationVisible = false;

    int visibilityCheckCalls = 0;

    const productNameKey = ValueKey('product_name');
    const productPriceKey = ValueKey('product_price');

    final navigatorKey = GlobalKey<NavigatorState>();

    final productNameController = TextEditingController();
    final productPriceController = TextEditingController();

    // ==========================================
    // MaterialApp 생성 전 BackGuard 등록
    // 기존 main.dart 등록 순서와 동일
    // ==========================================

    final guard = AdminNotificationBackGuard.forTesting(
      isWeb: true,
      isNotificationVisible: () {
        visibilityCheckCalls++;

        return notificationVisible;
      },
    );

    guard.register();

    // 테스트 종료 시 자원 정리
    addTearDown(() async {
      guard.dispose();

      await tester.pumpWidget(const SizedBox.shrink());

      productNameController.dispose();
      productPriceController.dispose();
    });

    // ==========================================
    // 관리자 테스트 화면 구성
    // ==========================================

    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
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
                                            child: Column(
                                              children: [
                                                TextField(
                                                  key: productNameKey,
                                                  controller:
                                                      productNameController,
                                                  decoration:
                                                      const InputDecoration(
                                                        labelText: '상품명',
                                                      ),
                                                ),
                                                const SizedBox(height: 16),
                                                TextField(
                                                  key: productPriceKey,
                                                  controller:
                                                      productPriceController,
                                                  decoration:
                                                      const InputDecoration(
                                                        labelText: '판매가격',
                                                      ),
                                                ),
                                              ],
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
      ),
    );

    await tester.pumpAndSettle();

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

    await tester.enterText(find.byKey(productNameKey), '젊은할미 소고기장조림');

    await tester.enterText(find.byKey(productPriceKey), '10000');

    await tester.pump();

    // 기존 Navigator 보관
    final originalNavigator = navigatorKey.currentState!;

    // 기존 상품 수정 Route 보관
    final originalRoute = ModalRoute.of(
      tester.element(find.byKey(productNameKey)),
    )!;

    // 기존 입력 필드 State 보관
    final originalNameState = tester.state(find.byKey(productNameKey));

    final originalPriceState = tester.state(find.byKey(productPriceKey));

    // 실제 뒤로가기가 가능한 화면인지 확인
    expect(originalNavigator.canPop(), isTrue);
    expect(originalRoute.isCurrent, isTrue);

    // ==========================================
    // 관리자 알림 표시 상태 설정
    // ==========================================

    notificationVisible = true;

    expect(visibilityCheckCalls, 0);

    // ==========================================
    // Flutter 뒤로가기 이벤트 5회 반복
    // ==========================================

    for (int i = 0; i < 5; i++) {
      final handled = await WidgetsBinding.instance.handlePopRoute();

      await tester.pumpAndSettle();

      // BackGuard가 이벤트를 처리했는지 확인
      expect(handled, isTrue);

      // 이벤트마다 표시 여부 1회 검사
      expect(visibilityCheckCalls, i + 1);

      // 기존 상품 수정 화면 유지
      expect(find.text('상품 수정 테스트'), findsOneWidget);

      // 기존 입력값 유지
      expect(productNameController.text, '젊은할미 소고기장조림');

      expect(productPriceController.text, '10000');

      // 기존 Navigator 유지
      expect(navigatorKey.currentState, same(originalNavigator));

      // 기존 Route 유지
      expect(
        ModalRoute.of(tester.element(find.byKey(productNameKey))),
        same(originalRoute),
      );

      expect(originalRoute.isCurrent, isTrue);

      // 기존 입력 필드 State 유지
      expect(tester.state(find.byKey(productNameKey)), same(originalNameState));

      expect(
        tester.state(find.byKey(productPriceKey)),
        same(originalPriceState),
      );

      // 기존 Navigator 스택 유지
      expect(originalNavigator.canPop(), isTrue);

      // 알림 표시 상태 유지
      expect(notificationVisible, isTrue);

      expect(tester.takeException(), isNull);
    }

    // ==========================================
    // Flutter 뒤로가기 보호 최종 확인
    // ==========================================

    expect(visibilityCheckCalls, 5);

    expect(originalRoute.isCurrent, isTrue);

    expect(find.text('상품 수정 테스트'), findsOneWidget);

    expect(productNameController.text, '젊은할미 소고기장조림');

    expect(productPriceController.text, '10000');

    expect(tester.takeException(), isNull);
  });
}
