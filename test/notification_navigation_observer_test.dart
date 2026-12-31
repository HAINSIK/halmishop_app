import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:halmishop_app/services/notification_navigation_observer.dart';

// ==========================================
// 153-15-5-6-5-10-4-6-5-6-10-2단계:
// Android 관리자 FCM NavigationObserver 자동화 테스트
//
// 싱글턴 유지
// 최상단 Route 추적
// 일반 페이지 및 팝업 구분
// 기존 화면 복원
// 중복 알림 방지
// 리스너 등록 및 해제
// ==========================================

void main() {
  late NotificationNavigationObserver observer;

  setUp(() {
    observer = NotificationNavigationObserver.instance;
  });

  // 실제 Navigator 연동 테스트용 앱
  Future<void> pumpTestApp(
    WidgetTester tester,
    GlobalKey<NavigatorState> navigatorKey,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        navigatorObservers: [observer],
        home: const Scaffold(body: Center(child: Text('기존 작업 화면'))),
      ),
    );

    await tester.pumpAndSettle();

    // 테스트 종료 후 Navigator 및 Observer 연결 해제
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  }

  // 일반 페이지 테스트용 Route
  MaterialPageRoute<void> createPageRoute(String title) {
    return MaterialPageRoute<void>(
      builder: (_) => Scaffold(body: Center(child: Text(title))),
    );
  }

  group('NotificationNavigationObserver', () {
    test('01 Observer 싱글턴 유지', () {
      expect(
        identical(observer, NotificationNavigationObserver.instance),
        isTrue,
      );
    });

    testWidgets('02 최초 일반 페이지 Route 인식', (tester) async {
      final navigatorKey = GlobalKey<NavigatorState>();

      await pumpTestApp(tester, navigatorKey);

      expect(observer.hasTopRoute, isTrue);
      expect(observer.isTopPageRoute, isTrue);
      expect(observer.isTopPopupRoute, isFalse);
      expect(observer.topRoute?.isCurrent, isTrue);
      expect(find.text('기존 작업 화면'), findsOneWidget);
    });

    testWidgets('03 일반 페이지 추가 이동 감지', (tester) async {
      final navigatorKey = GlobalKey<NavigatorState>();

      await pumpTestApp(tester, navigatorKey);

      final originalRoute = observer.topRoute;
      final newRoute = createPageRoute('독립 주문내역 화면');

      navigatorKey.currentState!.push<void>(newRoute);

      await tester.pumpAndSettle();

      expect(observer.isTopRoute(newRoute), isTrue);
      expect(observer.isTopRoute(originalRoute), isFalse);
      expect(observer.isTopPageRoute, isTrue);
      expect(observer.isTopPopupRoute, isFalse);
      expect(find.text('독립 주문내역 화면'), findsOneWidget);
    });

    testWidgets('04 이전 페이지 복귀 감지', (tester) async {
      final navigatorKey = GlobalKey<NavigatorState>();

      await pumpTestApp(tester, navigatorKey);

      final originalRoute = observer.topRoute;
      final newRoute = createPageRoute('독립 주문내역 화면');

      navigatorKey.currentState!.push<void>(newRoute);

      await tester.pumpAndSettle();

      navigatorKey.currentState!.pop();

      await tester.pumpAndSettle();

      expect(observer.isTopRoute(originalRoute), isTrue);
      expect(observer.isTopRoute(newRoute), isFalse);
      expect(observer.isTopPageRoute, isTrue);
      expect(find.text('기존 작업 화면'), findsOneWidget);
    });

    testWidgets('05 다이얼로그 팝업 구분', (tester) async {
      final navigatorKey = GlobalKey<NavigatorState>();

      await pumpTestApp(tester, navigatorKey);

      final originalRoute = observer.topRoute;

      showDialog<void>(
        context: tester.element(find.text('기존 작업 화면')),
        builder: (_) => const AlertDialog(title: Text('작업 중 팝업')),
      );

      await tester.pumpAndSettle();

      expect(observer.hasTopRoute, isTrue);
      expect(observer.isTopPopupRoute, isTrue);
      expect(observer.isTopPageRoute, isFalse);
      expect(observer.isTopRoute(originalRoute), isFalse);
      expect(find.text('작업 중 팝업'), findsOneWidget);
    });

    testWidgets('06 팝업 종료 후 기존 Route 복원', (tester) async {
      final navigatorKey = GlobalKey<NavigatorState>();

      await pumpTestApp(tester, navigatorKey);

      final originalRoute = observer.topRoute;

      showDialog<void>(
        context: tester.element(find.text('기존 작업 화면')),
        builder: (_) => const AlertDialog(title: Text('작업 중 팝업')),
      );

      await tester.pumpAndSettle();

      expect(observer.isTopPopupRoute, isTrue);

      navigatorKey.currentState!.pop();

      await tester.pumpAndSettle();

      expect(observer.isTopRoute(originalRoute), isTrue);
      expect(observer.isTopPageRoute, isTrue);
      expect(observer.isTopPopupRoute, isFalse);
      expect(find.text('작업 중 팝업'), findsNothing);
      expect(find.text('기존 작업 화면'), findsOneWidget);
    });

    test('07 동일 Route 중복 알림 방지', () {
      final route = createPageRoute('테스트 화면');

      int notificationCount = 0;

      void listener() {
        notificationCount++;
      }

      observer.routeChanges.addListener(listener);

      addTearDown(() {
        observer.routeChanges.removeListener(listener);
      });

      observer.didChangeTop(route, null);

      expect(notificationCount, 1);

      observer.didChangeTop(route, route);
      observer.didChangeTop(route, route);

      expect(notificationCount, 1);
      expect(observer.isTopRoute(route), isTrue);
    });

    test('08 서로 다른 Route 변경 알림', () {
      final firstRoute = createPageRoute('첫 번째 화면');
      final secondRoute = createPageRoute('두 번째 화면');

      int notificationCount = 0;

      void listener() {
        notificationCount++;
      }

      observer.routeChanges.addListener(listener);

      addTearDown(() {
        observer.routeChanges.removeListener(listener);
      });

      observer.didChangeTop(firstRoute, null);

      expect(notificationCount, 1);
      expect(observer.isTopRoute(firstRoute), isTrue);

      observer.didChangeTop(secondRoute, firstRoute);

      expect(notificationCount, 2);
      expect(observer.isTopRoute(secondRoute), isTrue);

      observer.didChangeTop(firstRoute, secondRoute);

      expect(notificationCount, 3);
      expect(observer.isTopRoute(firstRoute), isTrue);
    });

    test('09 리스너 등록 및 해제', () {
      final firstRoute = createPageRoute('첫 번째 화면');
      final secondRoute = createPageRoute('두 번째 화면');

      int notificationCount = 0;

      void listener() {
        notificationCount++;
      }

      observer.routeChanges.addListener(listener);

      try {
        observer.didChangeTop(firstRoute, null);

        expect(notificationCount, 1);
      } finally {
        observer.routeChanges.removeListener(listener);
      }

      observer.didChangeTop(secondRoute, firstRoute);

      expect(notificationCount, 1);
      expect(observer.isTopRoute(secondRoute), isTrue);
    });

    test('10 null 및 다른 Route 비교 보호', () {
      final currentRoute = createPageRoute('현재 화면');
      final otherRoute = createPageRoute('다른 화면');

      observer.didChangeTop(currentRoute, null);

      expect(observer.isTopRoute(null), isFalse);
      expect(observer.isTopRoute(otherRoute), isFalse);
      expect(observer.isTopRoute(currentRoute), isTrue);
      expect(observer.hasTopRoute, isTrue);
    });
  });
}
