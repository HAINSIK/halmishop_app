import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:firebase_messaging_platform_interface/firebase_messaging_platform_interface.dart';
import 'package:halmishop_app/screens/admin_dashboard_screen.dart';

import 'package:halmishop_app/cart_provider.dart';
import 'package:halmishop_app/notification_service.dart';
import 'package:halmishop_app/screens/main_feed_screen.dart';
import 'package:halmishop_app/screens/order_list_screen.dart';
import 'package:halmishop_app/services/notification_navigation_observer.dart';
import 'package:halmishop_app/services/auth_service.dart';
import 'package:halmishop_app/screens/product_register_screen.dart';
import 'package:halmishop_app/screens/cart_screen.dart';

// ======================================================
// 153-15-5-6-5-10-4-6-5-6-10-5-9-6-3단계:
// Android 관리자 FCM 실제 MainFeedScreen 통합 테스트
// 테스트 간 인증 작업 간섭 확인
// ======================================================

// 테스트용 관리자 회원정보
const String testMemberId = '1';
const String testMemberName = '테스트관리자';

// 테스트 전용 JWT 생성
// 실제 서버 인증용 토큰이 아님
String createTestToken(String memberId) {
  final header = base64Url
      .encode(utf8.encode(jsonEncode({'alg': 'HS256', 'typ': 'JWT'})))
      .replaceAll('=', '');

  final payload = base64Url
      .encode(utf8.encode(jsonEncode({'sub': memberId})))
      .replaceAll('=', '');

  return '$header.$payload.test-signature';
}

// 테스트용 JSON 응답 생성
http.Response createJsonResponse(Object data, {int statusCode = 200}) {
  return http.Response(
    jsonEncode(data),
    statusCode,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );
}

// FCM 알림 이동 관련 전역 상태 초기화
void resetNotificationState() {
  NotificationService.finishFcmLogout();

  NotificationService.setFcmLogoutRecoveryPending(false);

  NotificationService.clearPreviousFcmLogoutSession();

  NotificationService.pendingOpenOrderTab = false;
  NotificationService.pendingAdminOrderNavigation = false;
  NotificationService.pendingNoticeId = null;

  NotificationService.onNotificationTap = null;
  NotificationService.onAdminOrderNotificationTap = null;
  NotificationService.onNoticeTap = null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late String testToken;
  late List<String> requestedPaths;
  late List<String> unexpectedRequests;
  // 153-15-5-6-5-10-4-6-5-6-10-5-9-13-1단계:
  // 관리자 인증 실패 및 권한 변경 테스트용 응답 제어
  late int mockAuthStatusCode;
  late String mockAuthRole;
  late String mockAuthMemberId;

  // 153-15-5-6-5-10-4-6-5-6-10-5-9-14-4-2단계:
  // 고객용 공지사항 FCM 회귀 테스트 응답 제어
  late List<Map<String, dynamic>> mockNotices;

  // ====================================================
  // 테스트 시작 전 초기화
  // ====================================================

  setUp(() {
    resetNotificationState();

    testToken = createTestToken(testMemberId);

    requestedPaths = [];
    unexpectedRequests = [];
    // 각 테스트 시작 시 정상 관리자 인증 상태로 초기화
    mockAuthStatusCode = 200;
    mockAuthRole = 'ADMIN';
    mockAuthMemberId = testMemberId;
    // 테스트별 공지사항 데이터 초기화
    mockNotices = [];

    SharedPreferences.setMockInitialValues({
      'member_id': testMemberId,
      'member_name': testMemberName,
      'member_role': 'ADMIN',
      'jwt_token': testToken,
    });
  });

  // ====================================================
  // 테스트 종료 후 초기화
  // ====================================================

  tearDown(() {
    resetNotificationState();

    debugDefaultTargetPlatformOverride = null;
  });

  // ====================================================
  // Mock 서버
  // ====================================================

  http.Client createMockClient() {
    return MockClient((request) async {
      final path = request.url.path;

      requestedPaths.add(path);

      // 조회 이외의 요청은 허용하지 않음
      if (request.method != 'GET') {
        unexpectedRequests.add('${request.method} $path');

        return createJsonResponse({
          'message': '허용되지 않은 테스트 요청',
        }, statusCode: 405);
      }

      switch (path) {
        case '/api/products':
        case '/api/orders':
        case '/api/banners':
          return createJsonResponse([]);

        // 153-15-5-6-5-10-4-6-5-6-10-5-9-14-4-2단계:
        // 테스트별 공개 공지사항 목록 반환
        case '/api/notices':
          return createJsonResponse(mockNotices);

        case '/api/notices/home-featured':
          return http.Response('', 204);

        case '/api/members/auth-check':
          // 기존 JWT 요청 헤더 검증 유지
          if (request.headers['Authorization'] != 'Bearer $testToken') {
            return createJsonResponse({'message': '인증 실패'}, statusCode: 401);
          }

          // 153-15-5-6-5-10-4-6-5-6-10-5-9-13-1단계:
          // 테스트별 관리자 인증 실패 응답 제어
          if (mockAuthStatusCode != 200) {
            debugPrint(
              '🧪 Mock 관리자 인증 응답: '
              '$mockAuthStatusCode',
            );

            return createJsonResponse({
              'message': mockAuthStatusCode == 401
                  ? '인증정보가 유효하지 않습니다.'
                  : '접근 권한이 없습니다.',
            }, statusCode: mockAuthStatusCode);
          }

          // 테스트별 회원번호 및 권한 변경 응답
          return createJsonResponse({
            'memberId': mockAuthMemberId,
            'name': testMemberName,
            'role': mockAuthRole,
          });

        default:
          unexpectedRequests.add('${request.method} $path');

          return createJsonResponse({
            'message': '등록되지 않은 테스트 API',
          }, statusCode: 404);
      }
    });
  }

  // ====================================================
  // 실제 MainFeedScreen 테스트 환경 공통 함수
  // ====================================================

  Future<void> runMainFeedTest(
    WidgetTester tester,
    Future<void> Function(GlobalKey<NavigatorState> navigatorKey) verify,
  ) async {
    // 153-15-5-6-5-10-4-6-5-6-10-5-9-6-6단계:
    // 현재 위젯 테스트의 비동기 환경에서
    // 새로운 인증 작업 대기열 생성
    AuthService.resetAuthOperationQueueForTesting();

    debugDefaultTargetPlatformOverride = TargetPlatform.android;

    final navigatorKey = GlobalKey<NavigatorState>();

    try {
      await tester.binding.setSurfaceSize(const Size(1080, 1920));

      await http.runWithClient(() async {
        // 153-15-5-6-5-10-4-6-5-6-10-5-9-16-2단계:
        // 실제 자동 로그인과 동일한 장바구니 세션 초기화
        final cartProvider = CartProvider();

        try {
          // 이전 회원의 장바구니 초기화
          cartProvider.clearCartForAccountChange();

          // 현재 테스트 회원의 장바구니 복원
          final restored = await cartProvider.restoreCart();

          expect(restored, isTrue, reason: '테스트 회원의 장바구니 복원에 성공해야 합니다.');

          expect(
            cartProvider.canModifyCart,
            isTrue,
            reason: '장바구니 회원 세션이 정상적으로 연결되어야 합니다.',
          );

          expect(cartProvider.cartRefreshError, isNull);

          debugPrint('✅ 테스트 회원 장바구니 세션 초기화 및 복원 완료');

          await tester.pumpWidget(
            ChangeNotifierProvider<CartProvider>.value(
              value: cartProvider,
              child: MaterialApp(
                navigatorKey: navigatorKey,
                navigatorObservers: [NotificationNavigationObserver.instance],
                home: const MainFeedScreen(),
              ),
            ),
          );

          await tester.pumpAndSettle();

          // 개별 테스트 검증 실행
          await verify(navigatorKey);

          // 공통 오류 검증
          expect(unexpectedRequests, isEmpty);
          expect(tester.takeException(), isNull);
        } finally {
          try {
            // 실제 화면 및 Stream 리스너 정리
            await tester.pumpWidget(const SizedBox.shrink());

            await tester.pumpAndSettle();
          } finally {
            // 153-15-5-6-5-10-4-6-5-6-10-5-9-16-2단계:
            // 외부에서 생성한 CartProvider 자원 직접 정리
            cartProvider.dispose();
          }
        }

        // 화면 종료 이후 콜백 해제 확인
        expect(NotificationService.onAdminOrderNotificationTap, isNull);

        expect(NotificationService.onNotificationTap, isNull);

        expect(NotificationService.onNoticeTap, isNull);
      }, createMockClient);
    } finally {
      // 테스트 본문 종료 전 플랫폼 설정 복구
      debugDefaultTargetPlatformOverride = null;

      // 테스트 화면 크기 원상복구
      await tester.binding.setSurfaceSize(null);
    }
  }

  // ====================================================
  // 관리자 FCM 주문내역 이동 공통 검증 함수
  // ====================================================

  Future<void> verifyAdminOrderNotification(
    WidgetTester tester, {
    required String notificationType,
  }) async {
    await runMainFeedTest(tester, (navigatorKey) async {
      // 최초 MainFeedScreen Route 보관
      final initialRoute = NotificationNavigationObserver.instance.topRoute;

      expect(initialRoute, isNotNull);

      // 최초 화면에서는 주문내역이 표시되지 않음
      expect(find.byType(OrderListScreen), findsNothing);

      // 최초 주문내역 API 호출 횟수
      final initialOrderRequestCount = requestedPaths
          .where((path) => path == '/api/orders')
          .length;

      // Firebase 알림 클릭 Stream에 이벤트 전달
      FirebaseMessagingPlatform.onMessageOpenedApp.add(
        RemoteMessage(data: {'type': notificationType, 'targetId': '221'}),
      );

      // 비동기 인증 및 화면 이동 처리
      await tester.pump();
      await tester.pumpAndSettle();

      // 관리자 서버 인증 요청 확인
      expect(requestedPaths, contains('/api/members/auth-check'));

      // 주문내역 탭 표시 확인
      expect(find.byType(OrderListScreen), findsOneWidget);

      // 별도의 독립 Route가 생성되지 않았는지 확인
      expect(
        identical(
          NotificationNavigationObserver.instance.topRoute,
          initialRoute,
        ),
        isTrue,
      );

      // 주문내역 서버 재조회 확인
      final updatedOrderRequestCount = requestedPaths
          .where((path) => path == '/api/orders')
          .length;

      expect(updatedOrderRequestCount, greaterThan(initialOrderRequestCount));

      // 알림 이동 요청 소비 확인
      expect(NotificationService.pendingOpenOrderTab, isFalse);

      expect(NotificationService.pendingAdminOrderNavigation, isFalse);
    });
  }

  // ====================================================
  // 실제 통합 테스트
  // 실행 순서: 01 → 03 → 02
  // ====================================================

  group('MainFeedScreen 관리자 FCM 통합 테스트', () {
    // --------------------------------------------------
    // 01 MainFeedScreen 최초 실행 검증
    // --------------------------------------------------

    testWidgets('01 MainFeedScreen 정상 실행 및 초기 API 조회', (tester) async {
      await runMainFeedTest(tester, (navigatorKey) async {
        // 실제 MainFeedScreen 생성 확인
        expect(find.byType(MainFeedScreen), findsOneWidget);

        // Navigator 연결 확인
        expect(navigatorKey.currentState, isNotNull);

        // 실제 Route 감지 확인
        expect(NotificationNavigationObserver.instance.hasTopRoute, isTrue);

        expect(NotificationNavigationObserver.instance.isTopPageRoute, isTrue);

        // Android 관리자 알림 콜백 등록 확인
        expect(NotificationService.onAdminOrderNotificationTap, isNotNull);

        // 기존 고객용 알림 콜백 유지 확인
        expect(NotificationService.onNotificationTap, isNotNull);

        expect(NotificationService.onNoticeTap, isNotNull);

        // 초기 API 조회 확인
        expect(
          requestedPaths,
          containsAll([
            '/api/products',
            '/api/notices',
            '/api/notices/home-featured',
            '/api/banners',
          ]),
        );
      });
    });

    // --------------------------------------------------
    // 03 관리자 입금확인 요청 FCM 클릭 검증
    // --------------------------------------------------

    testWidgets('03 관리자 입금확인 요청 FCM 클릭 및 주문내역 이동', (tester) async {
      await verifyAdminOrderNotification(
        tester,
        notificationType: 'PAYMENT_REQUEST',
      );
    });

    // --------------------------------------------------
    // 02 관리자 신규 주문 FCM 클릭 검증
    // --------------------------------------------------

    testWidgets('02 관리자 신규 주문 FCM 클릭 및 주문내역 이동', (tester) async {
      await verifyAdminOrderNotification(tester, notificationType: 'NEW_ORDER');
    });
    // 153-15-5-6-5-10-4-6-5-6-10-5-9-7단계:
    // 관리자센터 작업 중 독립 주문내역 화면 생성 및 복귀
    testWidgets('04 관리자센터 독립 주문내역 화면 생성 및 복귀', (tester) async {
      await runMainFeedTest(tester, (navigatorKey) async {
        final observer = NotificationNavigationObserver.instance;

        // 최초 MainFeedScreen Route 보관
        final mainFeedRoute = observer.topRoute;

        expect(mainFeedRoute, isNotNull);

        // 실제 관리자센터 진입 버튼 확인
        final adminButton = find.byIcon(Icons.admin_panel_settings);

        expect(adminButton, findsOneWidget);

        // 실제 관리자센터 진입
        await tester.tap(adminButton);
        await tester.pumpAndSettle();

        expect(find.byType(AdminDashboardScreen), findsOneWidget);

        // 기존 관리자센터 Route 보관
        final dashboardRoute = observer.topRoute;

        expect(dashboardRoute, isNotNull);

        expect(identical(dashboardRoute, mainFeedRoute), isFalse);

        // 기존 관리자센터 위젯 보관
        final dashboardWidget = tester.widget<AdminDashboardScreen>(
          find.byType(AdminDashboardScreen),
        );

        // 관리자센터 진입 후 주문내역 미표시 확인
        expect(find.byType(OrderListScreen), findsNothing);

        final initialOrderRequestCount = requestedPaths
            .where((path) => path == '/api/orders')
            .length;

        // 신규 주문 FCM 클릭 이벤트 전달
        FirebaseMessagingPlatform.onMessageOpenedApp.add(
          const RemoteMessage(data: {'type': 'NEW_ORDER', 'targetId': '221'}),
        );

        await tester.pump();
        await tester.pumpAndSettle();

        // 관리자 인증 확인
        expect(requestedPaths, contains('/api/members/auth-check'));

        // 독립 주문내역 화면 표시 확인
        expect(find.byType(OrderListScreen), findsOneWidget);

        // 독립 주문내역 Route 확인
        final notificationRoute = observer.topRoute;

        expect(notificationRoute, isNotNull);

        expect(notificationRoute?.settings.name, '/admin/notification-orders');

        expect(identical(notificationRoute, dashboardRoute), isFalse);

        // 기존 관리자센터 Route 유지 확인
        expect(dashboardRoute!.isActive, isTrue);

        expect(dashboardRoute.isCurrent, isFalse);

        // 기존 관리자센터 위젯 유지 확인
        expect(
          find.byType(AdminDashboardScreen, skipOffstage: false),
          findsOneWidget,
        );

        // 주문내역 API 조회 확인
        final updatedOrderRequestCount = requestedPaths
            .where((path) => path == '/api/orders')
            .length;

        expect(updatedOrderRequestCount, greaterThan(initialOrderRequestCount));

        // 뒤로가기 실행
        await tester.pageBack();
        await tester.pumpAndSettle();

        // 기존 관리자센터 화면 복귀 확인
        expect(find.byType(AdminDashboardScreen), findsOneWidget);

        // 기존 관리자센터 Route 복귀 확인
        expect(identical(observer.topRoute, dashboardRoute), isTrue);

        // 기존 관리자센터 위젯 재사용 확인
        expect(
          identical(
            tester.widget<AdminDashboardScreen>(
              find.byType(AdminDashboardScreen),
            ),
            dashboardWidget,
          ),
          isTrue,
        );

        // 독립 주문내역 화면 종료 확인
        expect(notificationRoute!.isActive, isFalse);

        expect(find.byType(OrderListScreen), findsNothing);

        // 알림 이동 요청 소비 확인
        expect(NotificationService.pendingOpenOrderTab, isFalse);

        expect(NotificationService.pendingAdminOrderNavigation, isFalse);
      });
    });
    // 153-15-5-6-5-10-4-6-5-6-10-5-9-8-2단계:
    // 실제 상품 등록 작업 중 FCM 알림 클릭 및 입력값 보존
    testWidgets('05 상품 등록 작업 중 FCM 클릭 및 입력값 보존', (tester) async {
      await runMainFeedTest(tester, (navigatorKey) async {
        final observer = NotificationNavigationObserver.instance;

        // 실제 관리자센터 진입
        final adminButton = find.byIcon(Icons.admin_panel_settings);

        expect(adminButton, findsOneWidget);

        await tester.tap(adminButton);
        await tester.pumpAndSettle();

        expect(find.byType(AdminDashboardScreen), findsOneWidget);

        final dashboardRoute = observer.topRoute;

        // 실제 상품 등록 화면 진입
        final registerButton = find.text('상품 등록');

        expect(registerButton, findsOneWidget);

        await tester.ensureVisible(registerButton);
        await tester.tap(registerButton);
        await tester.pumpAndSettle();

        expect(find.byType(ProductRegisterScreen), findsOneWidget);

        // 기존 상품 등록 Route 보관
        final registerRoute = observer.topRoute;

        expect(registerRoute, isNotNull);

        expect(identical(registerRoute, dashboardRoute), isFalse);

        // 기존 상품 등록 State 보관
        final registerState = tester.state(find.byType(ProductRegisterScreen));

        // 실제 상품 등록 화면의 입력 필드 검색
        Finder findInput(String label) {
          return find.descendant(
            of: find.byType(ProductRegisterScreen),
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is TextField && widget.decoration?.labelText == label,
            ),
          );
        }

        // 실제 상품 등록 화면의 11개 입력값
        const inputValues = <String, String>{
          '상품명': 'FCM 작업보호 테스트 반찬',
          '판매가격': '5000',
          '상품 상세설명': '저장하지 않은 상품 상세설명',
          '식품유형': '조림류',
          '내용량': '300g',
          '원재료명 및 함량': '테스트 원재료',
          '원산지 정보': '테스트 원산지',
          '소비기한': '테스트 소비기한',
          '보관방법': '냉장보관',
          '알레르기 정보': '테스트 알레르기 정보',
          '제조원 정보': '테스트 제조원',
        };

        // 기존 입력 컨트롤러 보관
        final originalControllers = <String, TextEditingController>{};

        // 실제 입력 필드에 테스트 데이터 입력
        for (final entry in inputValues.entries) {
          final input = findInput(entry.key);

          expect(input, findsOneWidget, reason: '${entry.key} 입력 필드 확인');

          await tester.ensureVisible(input);
          await tester.enterText(input, entry.value);
          await tester.pumpAndSettle();

          final controller = tester.widget<TextField>(input).controller;

          expect(controller, isNotNull);

          originalControllers[entry.key] = controller!;

          expect(
            controller.text,
            entry.value,
            reason: '${entry.key} 최초 입력값 확인',
          );
        }

        // 키보드 포커스 해제
        FocusManager.instance.primaryFocus?.unfocus();

        await tester.pumpAndSettle();

        // 상품 등록은 실행하지 않음
        // 저장하지 않은 입력 상태에서 FCM 클릭

        final initialOrderRequestCount = requestedPaths
            .where((path) => path == '/api/orders')
            .length;

        FirebaseMessagingPlatform.onMessageOpenedApp.add(
          const RemoteMessage(data: {'type': 'NEW_ORDER', 'targetId': '221'}),
        );

        await tester.pump();
        await tester.pumpAndSettle();

        // 관리자 인증 요청 확인
        expect(requestedPaths, contains('/api/members/auth-check'));

        // 독립 주문내역 화면 표시 확인
        expect(find.byType(OrderListScreen), findsOneWidget);

        final notificationRoute = observer.topRoute;

        expect(notificationRoute, isNotNull);

        expect(notificationRoute?.settings.name, '/admin/notification-orders');

        // 기존 상품 등록 Route 유지 확인
        expect(registerRoute!.isActive, isTrue);
        expect(registerRoute.isCurrent, isFalse);

        // 기존 관리자센터 Route 유지 확인
        expect(dashboardRoute!.isActive, isTrue);

        // 기존 상품 등록 State 유지 확인
        expect(registerState.mounted, isTrue);

        // 기존 상품 등록 화면이 제거되지 않았는지 확인
        expect(
          find.byType(ProductRegisterScreen, skipOffstage: false),
          findsOneWidget,
        );

        // 주문내역 확인 중에도 입력값이 유지되는지 검증
        for (final entry in inputValues.entries) {
          expect(
            originalControllers[entry.key]!.text,
            entry.value,
            reason: '${entry.key} 주문내역 확인 중 보존',
          );
        }

        // 주문내역 API 조회 확인
        final updatedOrderRequestCount = requestedPaths
            .where((path) => path == '/api/orders')
            .length;

        expect(updatedOrderRequestCount, greaterThan(initialOrderRequestCount));

        // 독립 주문내역 화면에서 뒤로가기
        await tester.pageBack();
        await tester.pumpAndSettle();

        // 기존 상품 등록 화면 복귀 확인
        expect(find.byType(ProductRegisterScreen), findsOneWidget);

        expect(identical(observer.topRoute, registerRoute), isTrue);

        // 기존 상품 등록 State 재사용 확인
        expect(
          identical(
            tester.state(find.byType(ProductRegisterScreen)),
            registerState,
          ),
          isTrue,
        );

        // 11개 입력 필드 및 컨트롤러 보존 확인
        for (final entry in inputValues.entries) {
          final input = findInput(entry.key);

          expect(input, findsOneWidget);

          final currentController = tester.widget<TextField>(input).controller;

          // 기존 컨트롤러 재사용 확인
          expect(
            identical(currentController, originalControllers[entry.key]),
            isTrue,
            reason: '${entry.key} 컨트롤러 유지',
          );

          // 기존 입력값 유지 확인
          expect(
            currentController?.text,
            entry.value,
            reason: '${entry.key} 복귀 후 입력값 유지',
          );

          debugPrint(
            '✅ ${entry.key} 입력값 보존 확인: '
            '${currentController?.text}',
          );
        }

        // 독립 주문내역 화면 종료 확인
        expect(notificationRoute!.isActive, isFalse);

        expect(find.byType(OrderListScreen), findsNothing);

        // 알림 이동 요청 초기화 확인
        expect(NotificationService.pendingOpenOrderTab, isFalse);

        expect(NotificationService.pendingAdminOrderNavigation, isFalse);

        debugPrint('✅ 상품 등록 입력값 11개 모두 보존 확인');
      });
    });
    // 153-15-5-6-5-10-4-6-5-6-10-5-9-9단계:
    // 관리자 FCM 중복 주문내역 화면 생성 방지
    testWidgets('06 관리자 FCM 중복 주문내역 화면 생성 방지', (tester) async {
      await runMainFeedTest(tester, (navigatorKey) async {
        final observer = NotificationNavigationObserver.instance;

        // 실제 관리자센터 진입
        final adminButton = find.byIcon(Icons.admin_panel_settings);

        expect(adminButton, findsOneWidget);

        await tester.tap(adminButton);
        await tester.pumpAndSettle();

        expect(find.byType(AdminDashboardScreen), findsOneWidget);

        // 기존 관리자센터 Route 보관
        final dashboardRoute = observer.topRoute;

        expect(dashboardRoute, isNotNull);

        // 주문내역 API 호출 횟수 확인 함수
        int countOrderRequests() {
          return requestedPaths.where((path) => path == '/api/orders').length;
        }

        // 관리자 인증 API 호출 횟수 확인 함수
        int countAuthRequests() {
          return requestedPaths
              .where((path) => path == '/api/members/auth-check')
              .length;
        }

        // 실제 Firebase 알림 클릭 이벤트 전달 함수
        Future<void> clickNotification({
          required String type,
          required String targetId,
        }) async {
          FirebaseMessagingPlatform.onMessageOpenedApp.add(
            RemoteMessage(data: {'type': type, 'targetId': targetId}),
          );

          await tester.pump();
          await tester.pumpAndSettle();
        }

        // ==========================================
        // 1. 최초 신규 주문 알림 클릭
        // ==========================================

        await clickNotification(type: 'NEW_ORDER', targetId: '221');

        expect(find.byType(OrderListScreen), findsOneWidget);

        // 최초 독립 주문내역 Route 보관
        final notificationRoute = observer.topRoute;

        expect(notificationRoute, isNotNull);

        expect(notificationRoute?.settings.name, '/admin/notification-orders');

        // 최초 주문내역 State 보관
        final originalOrderState = tester.state<OrderListScreenState>(
          find.byType(OrderListScreen),
        );

        // 최초 주문내역 위젯 전체 개수 보관
        // MainFeed 내부의 기존 주문내역 탭도 포함
        final originalOrderWidgetCount = find
            .byType(OrderListScreen, skipOffstage: false)
            .evaluate()
            .length;

        expect(originalOrderWidgetCount, greaterThanOrEqualTo(1));

        debugPrint('✅ 최초 독립 주문내역 화면 생성 확인');

        // ==========================================
        // 2. 추가 알림 클릭 시 기존 화면 재사용
        // ==========================================

        const additionalNotifications = [
          {'type': 'NEW_ORDER', 'targetId': '222'},
          {'type': 'PAYMENT_REQUEST', 'targetId': '221'},
          {'type': 'NEW_ORDER', 'targetId': '223'},
          {'type': 'PAYMENT_REQUEST', 'targetId': '222'},
        ];

        for (final notification in additionalNotifications) {
          final previousOrderRequestCount = countOrderRequests();

          final previousAuthRequestCount = countAuthRequests();

          await clickNotification(
            type: notification['type']!,
            targetId: notification['targetId']!,
          );

          // 기존 독립 주문내역 화면 표시 확인
          expect(find.byType(OrderListScreen), findsOneWidget);

          // 최초 Route 그대로 유지
          expect(
            identical(observer.topRoute, notificationRoute),
            isTrue,
            reason: '독립 주문내역 Route 중복 생성 방지',
          );

          // 최초 State 그대로 유지
          expect(
            identical(
              tester.state<OrderListScreenState>(find.byType(OrderListScreen)),
              originalOrderState,
            ),
            isTrue,
            reason: '기존 주문내역 State 재사용',
          );

          // 숨겨진 화면까지 포함하여 중복 생성 확인
          expect(
            find.byType(OrderListScreen, skipOffstage: false).evaluate().length,
            originalOrderWidgetCount,
            reason: '중복 주문내역 위젯 생성 방지',
          );

          // 추가 알림마다 관리자 인증 확인
          expect(countAuthRequests(), greaterThan(previousAuthRequestCount));

          // 추가 알림마다 최신 주문내역 재조회
          expect(countOrderRequests(), greaterThan(previousOrderRequestCount));

          // 기존 관리자센터 Route 유지
          expect(dashboardRoute!.isActive, isTrue);

          // 기존 주문내역 State 유지
          expect(originalOrderState.mounted, isTrue);

          // 알림 이동 요청 소비 확인
          expect(NotificationService.pendingOpenOrderTab, isFalse);

          expect(NotificationService.pendingAdminOrderNavigation, isFalse);

          debugPrint(
            '✅ 추가 알림 ${notification['type']} '
            '기존 주문내역 화면 재사용 확인',
          );
        }

        // ==========================================
        // 3. 뒤로가기 한 번으로 기존 화면 복귀
        // ==========================================

        await tester.pageBack();
        await tester.pumpAndSettle();

        // 기존 관리자센터 복귀 확인
        expect(find.byType(AdminDashboardScreen), findsOneWidget);

        expect(identical(observer.topRoute, dashboardRoute), isTrue);

        // 독립 주문내역 Route 종료 확인
        expect(notificationRoute!.isActive, isFalse);

        // 독립 주문내역 State 해제 확인
        expect(originalOrderState.mounted, isFalse);

        // 중복 주문내역 화면이 남아 있지 않음
        expect(find.byType(OrderListScreen), findsNothing);

        debugPrint('✅ 뒤로가기 한 번으로 관리자센터 복귀');

        debugPrint('✅ 관리자 FCM 중복 주문내역 화면 생성 방지 확인');
      });
    });
    // 153-15-5-6-5-10-4-6-5-6-10-5-9-10단계:
    // 관리자 FCM 연속 알림 클릭 및 비동기 처리 충돌 방지
    testWidgets('07 관리자 FCM 연속 알림 클릭 및 처리 충돌 방지', (tester) async {
      await runMainFeedTest(tester, (navigatorKey) async {
        final observer = NotificationNavigationObserver.instance;

        // 실제 관리자센터 진입
        final adminButton = find.byIcon(Icons.admin_panel_settings);

        expect(adminButton, findsOneWidget);

        await tester.tap(adminButton);
        await tester.pumpAndSettle();

        expect(find.byType(AdminDashboardScreen), findsOneWidget);

        final dashboardRoute = observer.topRoute;

        expect(dashboardRoute, isNotNull);

        // 주문내역 API 호출 횟수
        int countOrderRequests() {
          return requestedPaths.where((path) => path == '/api/orders').length;
        }

        // 관리자 인증 API 호출 횟수
        int countAuthRequests() {
          return requestedPaths
              .where((path) => path == '/api/members/auth-check')
              .length;
        }

        // 알림 전달 함수
        // 개별 알림마다 pump하지 않음
        void sendNotification({
          required String type,
          required String targetId,
        }) {
          FirebaseMessagingPlatform.onMessageOpenedApp.add(
            RemoteMessage(data: {'type': type, 'targetId': targetId}),
          );
        }

        final initialOrderRequestCount = countOrderRequests();

        final initialAuthRequestCount = countAuthRequests();

        final initialOrderWidgetCount = find
            .byType(OrderListScreen, skipOffstage: false)
            .evaluate()
            .length;

        // ==========================================
        // 1. 화면 생성 전 연속 알림 5개 전달
        // ==========================================

        sendNotification(type: 'NEW_ORDER', targetId: '221');

        sendNotification(type: 'PAYMENT_REQUEST', targetId: '221');

        sendNotification(type: 'NEW_ORDER', targetId: '222');

        sendNotification(type: 'PAYMENT_REQUEST', targetId: '222');

        sendNotification(type: 'NEW_ORDER', targetId: '223');

        debugPrint('🔔 최초 연속 FCM 알림 5개 전달 완료');

        // 모든 알림 전달 이후 비동기 처리
        await tester.pump();
        await tester.pumpAndSettle();

        // 독립 주문내역 화면 하나만 표시
        expect(find.byType(OrderListScreen), findsOneWidget);

        final notificationRoute = observer.topRoute;

        expect(notificationRoute, isNotNull);

        expect(notificationRoute?.settings.name, '/admin/notification-orders');

        // 기존 주문내역 탭을 포함해
        // 독립 주문내역 화면 하나만 추가되어야 함
        expect(
          find.byType(OrderListScreen, skipOffstage: false).evaluate().length,
          initialOrderWidgetCount + 1,
        );

        // 기존 관리자센터 유지
        expect(dashboardRoute!.isActive, isTrue);
        expect(dashboardRoute.isCurrent, isFalse);

        // 관리자 인증 요청 확인
        expect(countAuthRequests(), greaterThan(initialAuthRequestCount));

        // 최초 주문내역 조회 확인
        expect(countOrderRequests(), greaterThan(initialOrderRequestCount));

        final originalOrderState = tester.state<OrderListScreenState>(
          find.byType(OrderListScreen),
        );

        debugPrint('✅ 연속 알림 처리 후 독립 화면 1개 확인');

        // ==========================================
        // 2. 기존 독립 화면에서 연속 알림 추가
        // ==========================================

        final previousOrderRequestCount = countOrderRequests();

        final previousAuthRequestCount = countAuthRequests();

        sendNotification(type: 'PAYMENT_REQUEST', targetId: '223');

        sendNotification(type: 'NEW_ORDER', targetId: '224');

        sendNotification(type: 'PAYMENT_REQUEST', targetId: '224');

        sendNotification(type: 'NEW_ORDER', targetId: '225');

        sendNotification(type: 'PAYMENT_REQUEST', targetId: '225');

        debugPrint('🔔 추가 연속 FCM 알림 5개 전달 완료');

        await tester.pump();
        await tester.pumpAndSettle();

        // 기존 주문내역 화면 유지
        expect(find.byType(OrderListScreen), findsOneWidget);

        // 기존 Route 재사용 확인
        expect(identical(observer.topRoute, notificationRoute), isTrue);

        // 기존 State 재사용 확인
        expect(
          identical(
            tester.state<OrderListScreenState>(find.byType(OrderListScreen)),
            originalOrderState,
          ),
          isTrue,
        );

        // 중복 주문내역 화면 생성 방지
        expect(
          find.byType(OrderListScreen, skipOffstage: false).evaluate().length,
          initialOrderWidgetCount + 1,
        );

        // 추가 관리자 인증 확인
        expect(countAuthRequests(), greaterThan(previousAuthRequestCount));

        // 추가 주문내역 재조회 확인
        expect(countOrderRequests(), greaterThan(previousOrderRequestCount));

        expect(originalOrderState.mounted, isTrue);

        expect(NotificationService.pendingOpenOrderTab, isFalse);

        expect(NotificationService.pendingAdminOrderNavigation, isFalse);

        debugPrint('✅ 추가 연속 알림 처리 후 기존 화면 유지');

        // ==========================================
        // 3. 뒤로가기 및 지연된 중복 이동 방지
        // ==========================================

        await tester.pageBack();
        await tester.pumpAndSettle();

        expect(find.byType(AdminDashboardScreen), findsOneWidget);

        expect(identical(observer.topRoute, dashboardRoute), isTrue);

        expect(notificationRoute!.isActive, isFalse);

        expect(originalOrderState.mounted, isFalse);

        expect(find.byType(OrderListScreen), findsNothing);

        // 남아 있는 비동기 작업으로 인해
        // 주문내역 화면이 다시 열리지 않는지 확인
        await tester.pump(const Duration(seconds: 2));

        await tester.pumpAndSettle();

        expect(find.byType(AdminDashboardScreen), findsOneWidget);

        expect(identical(observer.topRoute, dashboardRoute), isTrue);

        expect(find.byType(OrderListScreen), findsNothing);

        expect(
          find.byType(OrderListScreen, skipOffstage: false).evaluate().length,
          initialOrderWidgetCount,
        );

        expect(NotificationService.pendingOpenOrderTab, isFalse);

        expect(NotificationService.pendingAdminOrderNavigation, isFalse);

        debugPrint('✅ 뒤로가기 이후 지연된 중복 이동 없음');

        debugPrint('✅ 연속 FCM 알림 10개 처리 충돌 방지 확인');
      });
    });
    // 153-15-5-6-5-10-4-6-5-6-10-5-9-11단계:
    // 팝업 작업 중 FCM 이동 보류 및 자동 복구
    testWidgets('08 팝업 작업 중 FCM 이동 보류 및 자동 복구', (tester) async {
      await runMainFeedTest(tester, (navigatorKey) async {
        final observer = NotificationNavigationObserver.instance;

        // 실제 관리자센터 진입
        final adminButton = find.byIcon(Icons.admin_panel_settings);

        expect(adminButton, findsOneWidget);

        await tester.tap(adminButton);
        await tester.pumpAndSettle();

        expect(find.byType(AdminDashboardScreen), findsOneWidget);

        final dashboardRoute = observer.topRoute;

        expect(dashboardRoute, isNotNull);

        // 주문내역 API 호출 횟수
        int countOrderRequests() {
          return requestedPaths.where((path) => path == '/api/orders').length;
        }

        // 관리자 인증 API 호출 횟수
        int countAuthRequests() {
          return requestedPaths
              .where((path) => path == '/api/members/auth-check')
              .length;
        }

        // 팝업 입력 필드 및 확인 버튼 식별
        const inputKey = ValueKey('notification_protection_dialog_input');

        const confirmKey = ValueKey('notification_protection_dialog_confirm');

        const inputValue = '저장하지 않은 팝업 입력값';

        final dashboardContext = tester.element(
          find.byType(AdminDashboardScreen),
        );

        // ==========================================
        // 1. 실제 Navigator에 입력 팝업 표시
        // ==========================================

        final dialogFuture = showDialog<String>(
          context: dashboardContext,
          barrierDismissible: false,
          builder: (dialogContext) {
            String draftValue = '';

            return AlertDialog(
              title: const Text('작업 보호 테스트'),
              content: TextField(
                key: inputKey,
                decoration: const InputDecoration(labelText: '테스트 입력'),
                onChanged: (value) {
                  draftValue = value;
                },
              ),
              actions: [
                TextButton(
                  key: confirmKey,
                  onPressed: () {
                    Navigator.of(dialogContext).pop(draftValue);
                  },
                  child: const Text('확인'),
                ),
              ],
            );
          },
        );

        await tester.pumpAndSettle();

        expect(find.byType(AlertDialog), findsOneWidget);

        expect(observer.isTopPopupRoute, isTrue);

        final popupRoute = observer.topRoute;

        expect(popupRoute, isNotNull);

        final inputFinder = find.byKey(inputKey);

        expect(inputFinder, findsOneWidget);

        await tester.enterText(inputFinder, inputValue);

        await tester.pumpAndSettle();

        // 실제 EditableText 입력값 확인
        final editableFinder = find.descendant(
          of: inputFinder,
          matching: find.byType(EditableText),
        );

        expect(editableFinder, findsOneWidget);

        final originalController = tester
            .widget<EditableText>(editableFinder)
            .controller;

        expect(originalController.text, inputValue);

        final initialOrderRequestCount = countOrderRequests();

        final initialAuthRequestCount = countAuthRequests();

        final initialOrderWidgetCount = find
            .byType(OrderListScreen, skipOffstage: false)
            .evaluate()
            .length;

        // ==========================================
        // 2. 팝업 작업 중 신규 주문 FCM 클릭
        // ==========================================

        FirebaseMessagingPlatform.onMessageOpenedApp.add(
          const RemoteMessage(data: {'type': 'NEW_ORDER', 'targetId': '221'}),
        );

        await tester.pump();
        await tester.pumpAndSettle();

        // 관리자 인증은 정상 수행
        expect(countAuthRequests(), greaterThan(initialAuthRequestCount));

        // 기존 팝업이 그대로 표시되어야 함
        expect(find.byType(AlertDialog), findsOneWidget);

        expect(observer.isTopPopupRoute, isTrue);

        expect(identical(observer.topRoute, popupRoute), isTrue);

        // 독립 주문내역 화면 생성 금지
        expect(find.byType(OrderListScreen), findsNothing);

        expect(
          find.byType(OrderListScreen, skipOffstage: false).evaluate().length,
          initialOrderWidgetCount,
        );

        // 주문내역 재조회도 보류
        expect(countOrderRequests(), initialOrderRequestCount);

        // 기존 팝업 입력 컨트롤러 유지
        expect(
          identical(
            tester.widget<EditableText>(editableFinder).controller,
            originalController,
          ),
          isTrue,
        );

        expect(originalController.text, inputValue);

        debugPrint('✅ 팝업 작업 중 신규 주문 알림 이동 보류');

        // ==========================================
        // 3. 팝업 작업 중 추가 입금확인 FCM 클릭
        // ==========================================

        FirebaseMessagingPlatform.onMessageOpenedApp.add(
          const RemoteMessage(
            data: {'type': 'PAYMENT_REQUEST', 'targetId': '222'},
          ),
        );

        await tester.pump();
        await tester.pumpAndSettle();

        // 추가 알림에도 팝업 유지
        expect(find.byType(AlertDialog), findsOneWidget);

        expect(identical(observer.topRoute, popupRoute), isTrue);

        expect(find.byType(OrderListScreen), findsNothing);

        expect(countOrderRequests(), initialOrderRequestCount);

        expect(originalController.text, inputValue);

        // 가상 시간 경과 후에도 이동 금지
        await tester.pump(const Duration(seconds: 2));

        await tester.pumpAndSettle();

        expect(identical(observer.topRoute, popupRoute), isTrue);

        expect(originalController.text, inputValue);

        expect(find.byType(OrderListScreen), findsNothing);

        debugPrint('✅ 추가 입금확인 알림에도 팝업 유지');

        debugPrint('✅ 팝업 입력값 보존 확인');

        // ==========================================
        // 4. 팝업 정상 종료 및 보류 요청 자동 처리
        // ==========================================

        final authCountBeforeClose = countAuthRequests();

        await tester.tap(find.byKey(confirmKey));
        await tester.pumpAndSettle();

        // 팝업이 기존 입력값을 정상 반환
        expect(await dialogFuture, inputValue);

        expect(find.byType(AlertDialog), findsNothing);

        // 보류된 관리자 인증 재검증 확인
        expect(countAuthRequests(), greaterThan(authCountBeforeClose));

        // 보류된 주문내역 화면 자동 생성
        expect(find.byType(OrderListScreen), findsOneWidget);

        final notificationRoute = observer.topRoute;

        expect(notificationRoute, isNotNull);

        expect(notificationRoute?.settings.name, '/admin/notification-orders');

        // 독립 주문내역 화면 하나만 추가
        expect(
          find.byType(OrderListScreen, skipOffstage: false).evaluate().length,
          initialOrderWidgetCount + 1,
        );

        // 최신 주문내역 조회 확인
        expect(countOrderRequests(), greaterThan(initialOrderRequestCount));

        // 기존 관리자센터 유지
        expect(dashboardRoute!.isActive, isTrue);

        // 기존 팝업 정상 종료
        expect(popupRoute!.isActive, isFalse);

        debugPrint('✅ 팝업 정상 종료 후 보류된 알림 자동 처리');

        // ==========================================
        // 5. 기존 관리자센터 복귀
        // ==========================================

        await tester.pageBack();
        await tester.pumpAndSettle();

        expect(find.byType(AdminDashboardScreen), findsOneWidget);

        expect(identical(observer.topRoute, dashboardRoute), isTrue);

        expect(notificationRoute!.isActive, isFalse);

        expect(find.byType(OrderListScreen), findsNothing);

        // 지연된 중복 이동 방지 확인
        await tester.pump(const Duration(seconds: 2));

        await tester.pumpAndSettle();

        expect(identical(observer.topRoute, dashboardRoute), isTrue);

        expect(find.byType(OrderListScreen), findsNothing);

        expect(NotificationService.pendingOpenOrderTab, isFalse);

        expect(NotificationService.pendingAdminOrderNavigation, isFalse);

        debugPrint('✅ 기존 관리자센터 정상 복귀');

        debugPrint('✅ 팝업 작업 보호 및 보류 알림 자동 복구 확인');
      });
    });
    // 153-15-5-6-5-10-4-6-5-6-10-5-9-12단계:
    // 장바구니 작업 중 관리자 FCM 이동 보류 및 자동 처리
    testWidgets('09 장바구니 작업 중 FCM 이동 보류 및 자동 처리', (tester) async {
      await runMainFeedTest(tester, (navigatorKey) async {
        final observer = NotificationNavigationObserver.instance;

        // 최초 MainFeedScreen Route 보관
        final mainFeedRoute = observer.topRoute;

        expect(mainFeedRoute, isNotNull);

        // 주문내역 API 호출 횟수
        int countOrderRequests() {
          return requestedPaths.where((path) => path == '/api/orders').length;
        }

        // 관리자 인증 API 호출 횟수
        int countAuthRequests() {
          return requestedPaths
              .where((path) => path == '/api/members/auth-check')
              .length;
        }

        // ==========================================
        // 1. 실제 장바구니 탭 진입
        // ==========================================

        final cartButton = find.text('장바구니');

        expect(cartButton, findsOneWidget);

        await tester.tap(cartButton);
        await tester.pumpAndSettle();

        expect(find.byType(CartScreen), findsOneWidget);

        expect(find.byType(OrderListScreen), findsNothing);

        // 기존 장바구니 State 보관
        final originalCartState = tester.state(find.byType(CartScreen));

        expect(originalCartState.mounted, isTrue);

        // MainFeedScreen Route 유지 확인
        expect(identical(observer.topRoute, mainFeedRoute), isTrue);

        final initialOrderRequestCount = countOrderRequests();

        final initialAuthRequestCount = countAuthRequests();

        final initialOrderWidgetCount = find
            .byType(OrderListScreen, skipOffstage: false)
            .evaluate()
            .length;

        // 153-15-5-6-5-10-4-6-5-6-10-5-9-16-3단계:
        // 최초 장바구니 진입 시 회원 세션 및 갱신 결과 검증
        final cartProvider = tester
            .element(find.byType(CartScreen))
            .read<CartProvider>();

        expect(
          cartProvider.isRefreshingCart,
          isFalse,
          reason: '장바구니 상품 갱신이 완료되어야 합니다.',
        );

        expect(
          cartProvider.cartRefreshError,
          isNull,
          reason: '장바구니 상품 갱신 오류가 없어야 합니다.',
        );

        expect(
          cartProvider.canModifyCart,
          isTrue,
          reason: '정상 회원의 장바구니 변경이 허용되어야 합니다.',
        );

        debugPrint('✅ 최초 장바구니 갱신 및 회원 세션 검증 완료');

        debugPrint('✅ 실제 장바구니 탭 진입 확인');

        // ==========================================
        // 2. 장바구니 작업 중 신규 주문 알림 클릭
        // ==========================================

        FirebaseMessagingPlatform.onMessageOpenedApp.add(
          const RemoteMessage(data: {'type': 'NEW_ORDER', 'targetId': '221'}),
        );

        await tester.pump();
        await tester.pumpAndSettle();

        // 관리자 인증 정상 수행
        expect(countAuthRequests(), greaterThan(initialAuthRequestCount));

        // 기존 장바구니 화면 유지
        expect(find.byType(CartScreen), findsOneWidget);

        // 기존 장바구니 State 재사용
        expect(
          identical(tester.state(find.byType(CartScreen)), originalCartState),
          isTrue,
        );

        // 주문내역 탭 강제 이동 금지
        expect(find.byType(OrderListScreen), findsNothing);

        // 독립 주문내역 화면 생성 금지
        expect(
          find.byType(OrderListScreen, skipOffstage: false).evaluate().length,
          initialOrderWidgetCount,
        );

        // 주문내역 API 재조회 보류
        expect(countOrderRequests(), initialOrderRequestCount);

        expect(identical(observer.topRoute, mainFeedRoute), isTrue);

        debugPrint('✅ 장바구니 작업 중 신규 주문 알림 이동 보류');

        // ==========================================
        // 3. 추가 입금확인 요청 알림 클릭
        // ==========================================

        final previousAuthRequestCount = countAuthRequests();

        FirebaseMessagingPlatform.onMessageOpenedApp.add(
          const RemoteMessage(
            data: {'type': 'PAYMENT_REQUEST', 'targetId': '222'},
          ),
        );

        await tester.pump();
        await tester.pumpAndSettle();

        // 추가 알림 인증 확인
        expect(countAuthRequests(), greaterThan(previousAuthRequestCount));

        // 추가 알림에도 장바구니 화면 유지
        expect(find.byType(CartScreen), findsOneWidget);

        expect(find.byType(OrderListScreen), findsNothing);

        expect(countOrderRequests(), initialOrderRequestCount);

        // 가상 시간 경과 후에도 강제 이동 금지
        await tester.pump(const Duration(seconds: 2));

        await tester.pumpAndSettle();

        expect(find.byType(CartScreen), findsOneWidget);

        expect(find.byType(OrderListScreen), findsNothing);

        expect(originalCartState.mounted, isTrue);

        expect(
          identical(tester.state(find.byType(CartScreen)), originalCartState),
          isTrue,
        );

        debugPrint('✅ 추가 입금확인 알림에도 장바구니 유지');

        // ==========================================
        // 4. 장바구니 이탈 및 보류 알림 자동 처리
        // ==========================================

        final authCountBeforeLeave = countAuthRequests();

        // 고객용 홈 탭 선택
        final homeButton = find.text('홈');

        expect(homeButton, findsOneWidget);

        await tester.tap(homeButton);
        await tester.pumpAndSettle();

        // 보류된 관리자 인증 재검증
        expect(countAuthRequests(), greaterThan(authCountBeforeLeave));

        // 기존 주문내역 탭으로 자동 이동
        expect(find.byType(OrderListScreen), findsOneWidget);

        // 장바구니는 더 이상 최상단에 표시되지 않음
        expect(find.byType(CartScreen), findsNothing);

        // 별도의 독립 Route 생성 금지
        expect(identical(observer.topRoute, mainFeedRoute), isTrue);

        expect(
          find.byType(OrderListScreen, skipOffstage: false).evaluate().length,
          initialOrderWidgetCount,
        );

        // 최신 주문내역 조회 확인
        expect(countOrderRequests(), greaterThan(initialOrderRequestCount));

        // 기존 장바구니 State 유지
        expect(originalCartState.mounted, isTrue);

        debugPrint('✅ 장바구니 이탈 후 보류 알림 자동 처리');

        // ==========================================
        // 5. 장바구니 재진입 및 중복 이동 방지
        // ==========================================

        await tester.tap(find.text('장바구니'));
        await tester.pumpAndSettle();

        expect(find.byType(CartScreen), findsOneWidget);

        // 기존 장바구니 State 재사용 확인
        expect(
          identical(tester.state(find.byType(CartScreen)), originalCartState),
          isTrue,
        );

        // 이전 보류 요청으로 다시 이동하지 않음
        await tester.pump(const Duration(seconds: 2));

        await tester.pumpAndSettle();

        expect(find.byType(CartScreen), findsOneWidget);

        expect(find.byType(OrderListScreen), findsNothing);

        // 알림 이동 요청 소비 확인
        expect(NotificationService.pendingOpenOrderTab, isFalse);

        expect(NotificationService.pendingAdminOrderNavigation, isFalse);

        // 153-15-5-6-5-10-4-6-5-6-10-5-9-16-3단계:
        // FCM 이동 이후 장바구니 재진입 시 세션 및 갱신 검증
        final reopenedCartProvider = tester
            .element(find.byType(CartScreen))
            .read<CartProvider>();

        expect(
          identical(reopenedCartProvider, cartProvider),
          isTrue,
          reason: '기존 CartProvider가 유지되어야 합니다.',
        );

        expect(reopenedCartProvider.isRefreshingCart, isFalse);

        expect(
          reopenedCartProvider.cartRefreshError,
          isNull,
          reason: '장바구니 재진입 시 갱신 오류가 없어야 합니다.',
        );

        expect(reopenedCartProvider.canModifyCart, isTrue);

        debugPrint('✅ 장바구니 재진입 갱신 및 회원 세션 검증 완료');

        debugPrint('✅ 기존 장바구니 State 재사용 확인');

        debugPrint('✅ 이전 보류 알림 중복 이동 없음');

        debugPrint('✅ 장바구니 작업 보호 및 자동 이동 확인');
      });
    });
    // 153-15-5-6-5-10-4-6-5-6-10-5-9-13-2단계:
    // 관리자 인증 실패 및 권한 변경 시 FCM 이동 차단

    const authRejectionCases = [
      (testName: '10 JWT 인증 실패 HTTP 401 이동 차단', statusCode: 401, role: 'ADMIN'),
      (testName: '11 관리자 권한 거부 HTTP 403 이동 차단', statusCode: 403, role: 'ADMIN'),
      (
        testName: '12 서버 CUSTOMER 권한 변경 이동 차단',
        statusCode: 200,
        role: 'CUSTOMER',
      ),
    ];

    for (final testCase in authRejectionCases) {
      testWidgets(testCase.testName, (tester) async {
        await runMainFeedTest(tester, (navigatorKey) async {
          final observer = NotificationNavigationObserver.instance;

          // ==========================================
          // 1. 정상 관리자 상태에서 관리자센터 진입
          // ==========================================

          final adminButton = find.byIcon(Icons.admin_panel_settings);

          expect(adminButton, findsOneWidget);

          await tester.tap(adminButton);
          await tester.pumpAndSettle();

          expect(find.byType(AdminDashboardScreen), findsOneWidget);

          final dashboardRoute = observer.topRoute;

          expect(dashboardRoute, isNotNull);

          final originalDashboard = tester.widget<AdminDashboardScreen>(
            find.byType(AdminDashboardScreen),
          );

          // 주문내역 API 호출 횟수
          int countOrderRequests() {
            return requestedPaths.where((path) => path == '/api/orders').length;
          }

          // 관리자 인증 API 호출 횟수
          int countAuthRequests() {
            return requestedPaths
                .where((path) => path == '/api/members/auth-check')
                .length;
          }

          final initialOrderRequestCount = countOrderRequests();

          final initialAuthRequestCount = countAuthRequests();

          final initialOrderWidgetCount = find
              .byType(OrderListScreen, skipOffstage: false)
              .evaluate()
              .length;

          // ==========================================
          // 2. 서버 인증 응답 변경
          // ==========================================

          mockAuthStatusCode = testCase.statusCode;
          mockAuthRole = testCase.role;

          debugPrint(
            '🧪 관리자 인증 응답 변경: '
            'HTTP $mockAuthStatusCode / '
            'ROLE $mockAuthRole',
          );

          // ==========================================
          // 3. 신규 주문 FCM 알림 클릭
          // ==========================================

          FirebaseMessagingPlatform.onMessageOpenedApp.add(
            const RemoteMessage(data: {'type': 'NEW_ORDER', 'targetId': '221'}),
          );

          await tester.pump();
          await tester.pumpAndSettle();

          // 실제 관리자 인증 요청 확인
          expect(countAuthRequests(), greaterThan(initialAuthRequestCount));

          // ==========================================
          // 4. 인증 실패 후 화면 이동 차단 확인
          // ==========================================

          expect(find.byType(AdminDashboardScreen), findsOneWidget);

          // 기존 관리자센터 Route 유지
          expect(identical(observer.topRoute, dashboardRoute), isTrue);

          expect(dashboardRoute!.isActive, isTrue);

          expect(dashboardRoute.isCurrent, isTrue);

          // 기존 관리자센터 위젯 유지
          expect(
            identical(
              tester.widget<AdminDashboardScreen>(
                find.byType(AdminDashboardScreen),
              ),
              originalDashboard,
            ),
            isTrue,
          );

          // 독립 주문내역 화면 생성 금지
          expect(find.byType(OrderListScreen), findsNothing);

          expect(
            find.byType(OrderListScreen, skipOffstage: false).evaluate().length,
            initialOrderWidgetCount,
          );

          // 인증 실패 후 주문내역 재조회 금지
          expect(countOrderRequests(), initialOrderRequestCount);

          // ==========================================
          // 5. 서버 권한 변경 반영 확인
          // ==========================================

          if (testCase.statusCode == 200 && testCase.role == 'CUSTOMER') {
            final prefs = await SharedPreferences.getInstance();

            expect(prefs.getString('member_role'), 'CUSTOMER');

            debugPrint('✅ 서버 CUSTOMER 권한 변경 반영 확인');
          }

          // ==========================================
          // 6. 추가 입금확인 요청 알림 클릭
          // ==========================================

          FirebaseMessagingPlatform.onMessageOpenedApp.add(
            const RemoteMessage(
              data: {'type': 'PAYMENT_REQUEST', 'targetId': '222'},
            ),
          );

          await tester.pump();
          await tester.pumpAndSettle();

          // 추가 알림에도 화면 이동 금지
          expect(find.byType(AdminDashboardScreen), findsOneWidget);

          expect(identical(observer.topRoute, dashboardRoute), isTrue);

          expect(find.byType(OrderListScreen), findsNothing);

          expect(countOrderRequests(), initialOrderRequestCount);

          // ==========================================
          // 7. 지연된 알림 이동 방지
          // ==========================================

          await tester.pump(const Duration(seconds: 2));

          await tester.pumpAndSettle();

          expect(identical(observer.topRoute, dashboardRoute), isTrue);

          expect(find.byType(OrderListScreen), findsNothing);

          expect(countOrderRequests(), initialOrderRequestCount);

          // 알림 이동 요청 초기화 확인
          expect(NotificationService.pendingOpenOrderTab, isFalse);

          expect(NotificationService.pendingAdminOrderNavigation, isFalse);

          debugPrint(
            '✅ HTTP ${testCase.statusCode} / '
            'ROLE ${testCase.role} '
            '관리자 FCM 이동 차단 확인',
          );

          debugPrint('✅ 기존 관리자센터 유지 확인');

          debugPrint('✅ 인증 실패 후 주문내역 재조회 없음');
        });
      });
    }
    // 153-15-5-6-5-10-4-6-5-6-10-5-9-13-3단계:
    // 일반 고객 계정에서 관리자 FCM 알림 이동 차단
    testWidgets('13 일반 고객 계정 관리자 FCM 이동 차단', (tester) async {
      // ==========================================
      // 1. 최초 로그인 상태를 일반 고객으로 설정
      // ==========================================

      SharedPreferences.setMockInitialValues({
        'member_id': testMemberId,
        'member_name': testMemberName,
        'member_role': 'CUSTOMER',
        'jwt_token': testToken,
      });

      mockAuthRole = 'CUSTOMER';

      await runMainFeedTest(tester, (navigatorKey) async {
        final observer = NotificationNavigationObserver.instance;

        final mainFeedRoute = observer.topRoute;

        expect(mainFeedRoute, isNotNull);

        expect(find.byType(MainFeedScreen), findsOneWidget);

        // 일반 고객에게 관리자센터 버튼이 표시되지 않음
        expect(find.byIcon(Icons.admin_panel_settings), findsNothing);

        expect(find.byType(AdminDashboardScreen), findsNothing);

        expect(find.byType(OrderListScreen), findsNothing);

        final prefs = await SharedPreferences.getInstance();

        expect(prefs.getString('member_role'), 'CUSTOMER');

        // 기존 MainFeed State 보관
        final originalMainFeedState = tester.state(find.byType(MainFeedScreen));

        // 주문내역 API 호출 횟수
        int countOrderRequests() {
          return requestedPaths.where((path) => path == '/api/orders').length;
        }

        // 관리자 인증 API 호출 횟수
        int countAuthRequests() {
          return requestedPaths
              .where((path) => path == '/api/members/auth-check')
              .length;
        }

        final initialOrderRequestCount = countOrderRequests();

        final initialAuthRequestCount = countAuthRequests();

        final initialOrderWidgetCount = find
            .byType(OrderListScreen, skipOffstage: false)
            .evaluate()
            .length;

        debugPrint('✅ 일반 고객 계정 최초 실행 확인');

        // ==========================================
        // 2. 관리자용 알림 클릭 이벤트 전달
        // ==========================================

        const adminNotifications = [
          {'type': 'NEW_ORDER', 'targetId': '221'},
          {'type': 'PAYMENT_REQUEST', 'targetId': '222'},
        ];

        for (final notification in adminNotifications) {
          FirebaseMessagingPlatform.onMessageOpenedApp.add(
            RemoteMessage(data: notification),
          );

          await tester.pump();
          await tester.pumpAndSettle();

          // 기존 고객용 MainFeed Route 유지
          expect(identical(observer.topRoute, mainFeedRoute), isTrue);

          // 기존 MainFeed State 유지
          expect(
            identical(
              tester.state(find.byType(MainFeedScreen)),
              originalMainFeedState,
            ),
            isTrue,
          );

          // 관리자센터 표시 금지
          expect(find.byType(AdminDashboardScreen), findsNothing);

          // 주문내역 탭 강제 이동 금지
          expect(find.byType(OrderListScreen), findsNothing);

          // 독립 주문내역 화면 생성 금지
          expect(
            find.byType(OrderListScreen, skipOffstage: false).evaluate().length,
            initialOrderWidgetCount,
          );

          // 불필요한 관리자 인증 요청 금지
          expect(countAuthRequests(), initialAuthRequestCount);

          // 불필요한 주문내역 재조회 금지
          expect(countOrderRequests(), initialOrderRequestCount);

          // 기존 고객 권한 유지
          expect(prefs.getString('member_role'), 'CUSTOMER');

          // 관리자 알림 이동 요청 소비 확인
          expect(NotificationService.pendingOpenOrderTab, isFalse);

          expect(NotificationService.pendingAdminOrderNavigation, isFalse);

          debugPrint(
            '✅ 일반 고객 ${notification['type']} '
            '관리자 알림 이동 차단 확인',
          );
        }

        // ==========================================
        // 3. 지연된 알림 이동 방지
        // ==========================================

        await tester.pump(const Duration(seconds: 2));

        await tester.pumpAndSettle();

        expect(identical(observer.topRoute, mainFeedRoute), isTrue);

        expect(find.byType(OrderListScreen), findsNothing);

        expect(countAuthRequests(), initialAuthRequestCount);

        expect(countOrderRequests(), initialOrderRequestCount);

        // ==========================================
        // 4. 기존 고객용 주문내역 기능 정상 사용
        // ==========================================

        final orderButton = find.text('주문내역');

        expect(orderButton, findsOneWidget);

        await tester.tap(orderButton);
        await tester.pumpAndSettle();

        // 일반 고객의 직접 주문내역 접근은 정상 허용
        expect(find.byType(OrderListScreen), findsOneWidget);

        // 독립 관리자 Route가 아닌 기존 탭 사용
        expect(identical(observer.topRoute, mainFeedRoute), isTrue);

        expect(
          find.byType(OrderListScreen, skipOffstage: false).evaluate().length,
          initialOrderWidgetCount,
        );

        // 관리자센터 버튼은 계속 표시되지 않음
        expect(find.byIcon(Icons.admin_panel_settings), findsNothing);

        expect(prefs.getString('member_role'), 'CUSTOMER');

        debugPrint('✅ 일반 고객 직접 주문내역 접근 정상 허용');

        debugPrint('✅ 일반 고객 관리자 FCM 이동 차단 확인');
      });
    });
    // 153-15-5-6-5-10-4-6-5-6-10-5-9-13-4단계:
    // 보류된 관리자 FCM 알림 처리 중 계정 변경 보호
    testWidgets('14 보류된 관리자 FCM 알림 계정 변경 보호', (tester) async {
      await runMainFeedTest(tester, (navigatorKey) async {
        final observer = NotificationNavigationObserver.instance;

        // ==========================================
        // 1. 관리자 A 계정으로 관리자센터 진입
        // ==========================================

        final prefs = await SharedPreferences.getInstance();

        final originalMemberId = prefs.getString('member_id');

        final originalToken = prefs.getString('jwt_token');

        expect(originalMemberId, testMemberId);
        expect(originalToken, testToken);

        expect(prefs.getString('member_role'), 'ADMIN');

        final adminButton = find.byIcon(Icons.admin_panel_settings);

        expect(adminButton, findsOneWidget);

        await tester.tap(adminButton);
        await tester.pumpAndSettle();

        expect(find.byType(AdminDashboardScreen), findsOneWidget);

        final dashboardRoute = observer.topRoute;

        expect(dashboardRoute, isNotNull);

        // 주문내역 API 호출 횟수
        int countOrderRequests() {
          return requestedPaths.where((path) => path == '/api/orders').length;
        }

        // 관리자 인증 API 호출 횟수
        int countAuthRequests() {
          return requestedPaths
              .where((path) => path == '/api/members/auth-check')
              .length;
        }

        // ==========================================
        // 2. 팝업 표시 및 관리자 A 알림 이동 보류
        // ==========================================

        const closeButtonKey = ValueKey(
          'account_change_protection_dialog_close',
        );

        final dashboardContext = tester.element(
          find.byType(AdminDashboardScreen),
        );

        final dialogFuture = showDialog<void>(
          context: dashboardContext,
          barrierDismissible: false,
          builder: (dialogContext) {
            return AlertDialog(
              title: const Text('계정 변경 보호 테스트'),
              content: const Text('관리자 알림 이동 보류 상태 확인'),
              actions: [
                TextButton(
                  key: closeButtonKey,
                  onPressed: () {
                    Navigator.of(dialogContext).pop();
                  },
                  child: const Text('닫기'),
                ),
              ],
            );
          },
        );

        await tester.pumpAndSettle();

        expect(observer.isTopPopupRoute, isTrue);

        final popupRoute = observer.topRoute;

        expect(popupRoute, isNotNull);

        final initialOrderRequestCount = countOrderRequests();

        final initialAuthRequestCount = countAuthRequests();

        final initialOrderWidgetCount = find
            .byType(OrderListScreen, skipOffstage: false)
            .evaluate()
            .length;

        FirebaseMessagingPlatform.onMessageOpenedApp.add(
          const RemoteMessage(data: {'type': 'NEW_ORDER', 'targetId': '221'}),
        );

        await tester.pump();
        await tester.pumpAndSettle();

        // 관리자 A 인증 정상 수행
        expect(countAuthRequests(), greaterThan(initialAuthRequestCount));

        // 팝업 작업으로 인해 알림 이동 보류
        expect(identical(observer.topRoute, popupRoute), isTrue);

        expect(find.byType(AlertDialog), findsOneWidget);

        expect(find.byType(OrderListScreen), findsNothing);

        expect(countOrderRequests(), initialOrderRequestCount);

        debugPrint('✅ 관리자 A 알림 이동 보류 확인');

        // ==========================================
        // 3. 다른 관리자 B 계정으로 인증정보 변경
        // ==========================================

        const changedMemberId = '2';

        final changedToken = createTestToken(changedMemberId);

        expect(changedMemberId, isNot(originalMemberId));

        expect(changedToken, isNot(originalToken));

        // 테스트 환경에서만 계정 변경 재현
        await prefs.setString('member_id', changedMemberId);

        await prefs.setString('member_name', '테스트관리자B');

        await prefs.setString('member_role', 'ADMIN');

        await prefs.setString('jwt_token', changedToken);

        // Mock 서버도 관리자 B를 정상 관리자로 인정
        testToken = changedToken;
        mockAuthMemberId = changedMemberId;
        mockAuthRole = 'ADMIN';
        mockAuthStatusCode = 200;

        expect(prefs.getString('member_id'), changedMemberId);

        expect(prefs.getString('jwt_token'), changedToken);

        expect(prefs.getString('member_role'), 'ADMIN');

        expect(
          AuthService.extractMemberIdFromJwt(changedToken),
          changedMemberId,
        );

        debugPrint('✅ 관리자 B 계정 변경 확인');

        // ==========================================
        // 4. 팝업 종료 후 이전 알림 이동 차단
        // ==========================================

        final authCountBeforeClose = countAuthRequests();

        await tester.tap(find.byKey(closeButtonKey));

        await tester.pumpAndSettle();

        await dialogFuture;

        expect(find.byType(AlertDialog), findsNothing);

        // 기존 관리자센터 유지
        expect(find.byType(AdminDashboardScreen), findsOneWidget);

        expect(identical(observer.topRoute, dashboardRoute), isTrue);

        // 이전 계정의 독립 주문내역 화면 생성 금지
        expect(find.byType(OrderListScreen), findsNothing);

        expect(
          find.byType(OrderListScreen, skipOffstage: false).evaluate().length,
          initialOrderWidgetCount,
        );

        // 이전 계정 요청으로 주문내역 재조회 금지
        expect(countOrderRequests(), initialOrderRequestCount);

        // 회원번호 및 JWT 불일치로
        // 불필요한 서버 인증 요청도 차단
        expect(countAuthRequests(), authCountBeforeClose);

        debugPrint('✅ 계정 변경 후 이전 알림 이동 차단');

        // ==========================================
        // 5. 지연된 이전 알림 이동 방지
        // ==========================================

        await tester.pump(const Duration(seconds: 2));

        await tester.pumpAndSettle();

        expect(identical(observer.topRoute, dashboardRoute), isTrue);

        expect(find.byType(OrderListScreen), findsNothing);

        expect(countOrderRequests(), initialOrderRequestCount);

        expect(NotificationService.pendingOpenOrderTab, isFalse);

        expect(NotificationService.pendingAdminOrderNavigation, isFalse);

        debugPrint('✅ 이전 계정 보류 알림 재실행 없음');

        // ==========================================
        // 6. 관리자 B의 새로운 알림 정상 처리
        // ==========================================

        FirebaseMessagingPlatform.onMessageOpenedApp.add(
          const RemoteMessage(
            data: {'type': 'PAYMENT_REQUEST', 'targetId': '223'},
          ),
        );

        await tester.pump();
        await tester.pumpAndSettle();

        // 현재 관리자 B의 인증 정상 수행
        expect(countAuthRequests(), greaterThan(authCountBeforeClose));

        // 새로운 관리자 알림은 정상 이동
        expect(find.byType(OrderListScreen), findsOneWidget);

        final notificationRoute = observer.topRoute;

        expect(notificationRoute?.settings.name, '/admin/notification-orders');

        expect(countOrderRequests(), greaterThan(initialOrderRequestCount));

        expect(prefs.getString('member_id'), changedMemberId);

        expect(prefs.getString('jwt_token'), changedToken);

        debugPrint('✅ 관리자 B 새로운 알림 정상 처리');

        // 기존 관리자센터 정상 복귀
        await tester.pageBack();
        await tester.pumpAndSettle();

        expect(identical(observer.topRoute, dashboardRoute), isTrue);

        expect(find.byType(OrderListScreen), findsNothing);

        debugPrint('✅ 보류된 관리자 알림 계정 변경 보호 확인');
      });
    });
    // 153-15-5-6-5-10-4-6-5-6-10-5-9-13-5단계:
    // 로그아웃 및 인증정보 복구 대기 중 FCM 이동 차단
    testWidgets('15 로그아웃 및 인증정보 복구 대기 보호', (tester) async {
      await runMainFeedTest(tester, (navigatorKey) async {
        final observer = NotificationNavigationObserver.instance;

        // ==========================================
        // 1. 정상 관리자 상태에서 관리자센터 진입
        // ==========================================

        final adminButton = find.byIcon(Icons.admin_panel_settings);

        expect(adminButton, findsOneWidget);

        await tester.tap(adminButton);
        await tester.pumpAndSettle();

        expect(find.byType(AdminDashboardScreen), findsOneWidget);

        final dashboardRoute = observer.topRoute;

        expect(dashboardRoute, isNotNull);

        final originalDashboard = tester.widget<AdminDashboardScreen>(
          find.byType(AdminDashboardScreen),
        );

        // 주문내역 API 호출 횟수
        int countOrderRequests() {
          return requestedPaths.where((path) => path == '/api/orders').length;
        }

        // 관리자 인증 API 호출 횟수
        int countAuthRequests() {
          return requestedPaths
              .where((path) => path == '/api/members/auth-check')
              .length;
        }

        final initialOrderRequestCount = countOrderRequests();

        final initialAuthRequestCount = countAuthRequests();

        final initialOrderWidgetCount = find
            .byType(OrderListScreen, skipOffstage: false)
            .evaluate()
            .length;

        // FCM 클릭 이벤트 전달 공통 함수
        Future<void> clickNotification(String type, String targetId) async {
          FirebaseMessagingPlatform.onMessageOpenedApp.add(
            RemoteMessage(data: {'type': type, 'targetId': targetId}),
          );

          await tester.pump();
          await tester.pumpAndSettle();
        }

        // 화면 이동 차단 공통 검증 함수
        void expectNavigationBlocked() {
          expect(find.byType(AdminDashboardScreen), findsOneWidget);

          expect(identical(observer.topRoute, dashboardRoute), isTrue);

          expect(
            identical(
              tester.widget<AdminDashboardScreen>(
                find.byType(AdminDashboardScreen),
              ),
              originalDashboard,
            ),
            isTrue,
          );

          expect(find.byType(OrderListScreen), findsNothing);

          expect(
            find.byType(OrderListScreen, skipOffstage: false).evaluate().length,
            initialOrderWidgetCount,
          );

          expect(countAuthRequests(), initialAuthRequestCount);

          expect(countOrderRequests(), initialOrderRequestCount);

          expect(NotificationService.pendingOpenOrderTab, isFalse);

          expect(NotificationService.pendingAdminOrderNavigation, isFalse);
        }

        try {
          // ==========================================
          // 2. 로그아웃 보호 잠금 활성화
          // ==========================================

          expect(NotificationService.beginFcmLogout(), isTrue);

          expect(NotificationService.isFcmLogoutInProgress, isTrue);

          debugPrint('✅ 로그아웃 보호 잠금 활성화 확인');

          // 신규 주문 알림 이동 차단
          await clickNotification('NEW_ORDER', '221');

          expectNavigationBlocked();

          debugPrint('✅ 로그아웃 중 신규 주문 알림 이동 차단');

          // 입금확인 요청 알림 이동 차단
          await clickNotification('PAYMENT_REQUEST', '222');

          expectNavigationBlocked();

          debugPrint('✅ 로그아웃 중 입금확인 알림 이동 차단');

          // ==========================================
          // 3. 로그아웃 보호 잠금 해제
          // ==========================================

          NotificationService.finishFcmLogout();

          NotificationService.clearPreviousFcmLogoutSession();

          expect(NotificationService.isFcmLogoutInProgress, isFalse);

          await tester.pump(const Duration(seconds: 2));

          await tester.pumpAndSettle();

          // 이전 알림 자동 재실행 금지
          expectNavigationBlocked();

          debugPrint('✅ 로그아웃 잠금 해제 후 이전 알림 재실행 없음');

          // ==========================================
          // 4. 인증정보 복구 대기 잠금 활성화
          // ==========================================

          NotificationService.setFcmLogoutRecoveryPending(true);

          expect(NotificationService.isFcmLogoutRecoveryPending, isTrue);

          expect(NotificationService.isFcmLogoutInProgress, isFalse);

          debugPrint('✅ 인증정보 복구 대기 잠금 활성화 확인');

          // 신규 주문 알림 이동 차단
          await clickNotification('NEW_ORDER', '223');

          expectNavigationBlocked();

          debugPrint('✅ 복구 대기 중 신규 주문 알림 이동 차단');

          // 입금확인 요청 알림 이동 차단
          await clickNotification('PAYMENT_REQUEST', '224');

          expectNavigationBlocked();

          debugPrint('✅ 복구 대기 중 입금확인 알림 이동 차단');

          // ==========================================
          // 5. 인증정보 복구 대기 잠금 해제
          // ==========================================

          NotificationService.setFcmLogoutRecoveryPending(false);

          expect(NotificationService.isFcmLogoutRecoveryPending, isFalse);

          await tester.pump(const Duration(seconds: 2));

          await tester.pumpAndSettle();

          // 이전 알림 자동 재실행 금지
          expectNavigationBlocked();

          debugPrint('✅ 복구 잠금 해제 후 이전 알림 재실행 없음');

          // ==========================================
          // 6. 정상 상태에서 새로운 관리자 알림 처리
          // ==========================================

          await clickNotification('NEW_ORDER', '225');

          // 정상 관리자 인증 요청 확인
          expect(countAuthRequests(), greaterThan(initialAuthRequestCount));

          // 독립 주문내역 화면 정상 생성
          expect(find.byType(OrderListScreen), findsOneWidget);

          final notificationRoute = observer.topRoute;

          expect(
            notificationRoute?.settings.name,
            '/admin/notification-orders',
          );

          expect(
            find.byType(OrderListScreen, skipOffstage: false).evaluate().length,
            initialOrderWidgetCount + 1,
          );

          // 최신 주문내역 정상 조회
          expect(countOrderRequests(), greaterThan(initialOrderRequestCount));

          expect(dashboardRoute!.isActive, isTrue);

          debugPrint('✅ 보호 잠금 해제 후 새로운 알림 정상 처리');

          // ==========================================
          // 7. 기존 관리자센터 정상 복귀
          // ==========================================

          await tester.pageBack();
          await tester.pumpAndSettle();

          expect(identical(observer.topRoute, dashboardRoute), isTrue);

          expect(find.byType(AdminDashboardScreen), findsOneWidget);

          expect(find.byType(OrderListScreen), findsNothing);

          expect(notificationRoute!.isActive, isFalse);

          expect(NotificationService.pendingOpenOrderTab, isFalse);

          expect(NotificationService.pendingAdminOrderNavigation, isFalse);

          debugPrint('✅ 기존 관리자센터 정상 복귀');

          debugPrint('✅ 로그아웃 및 인증정보 복구 대기 보호 확인');
        } finally {
          // 테스트 실패 시에도 보호 잠금 초기화
          NotificationService.finishFcmLogout();

          NotificationService.setFcmLogoutRecoveryPending(false);

          NotificationService.clearPreviousFcmLogoutSession();
        }
      });
    });
    // 153-15-5-6-5-10-4-6-5-6-10-5-9-14-3단계:
    // 기존 고객용 입금확정 및 배송 알림 회귀 테스트
    testWidgets('16 고객용 입금확정 및 배송 FCM 기존 이동 유지', (tester) async {
      final prefs = await SharedPreferences.getInstance();

      // 일반 고객 계정으로 테스트
      await prefs.setString('member_role', 'CUSTOMER');

      mockAuthRole = 'CUSTOMER';

      await runMainFeedTest(tester, (navigatorKey) async {
        final observer = NotificationNavigationObserver.instance;

        // ==========================================
        // 1. 일반 고객 최초 실행 확인
        // ==========================================

        expect(find.byType(MainFeedScreen), findsOneWidget);

        expect(find.byIcon(Icons.admin_panel_settings), findsNothing);

        expect(find.byType(OrderListScreen), findsNothing);

        expect(prefs.getString('member_role'), 'CUSTOMER');

        final mainFeedRoute = observer.topRoute;

        expect(mainFeedRoute, isNotNull);

        final mainFeedState = tester.state(find.byType(MainFeedScreen));

        int countOrderRequests() {
          return requestedPaths.where((path) => path == '/api/orders').length;
        }

        int countAuthRequests() {
          return requestedPaths
              .where((path) => path == '/api/members/auth-check')
              .length;
        }

        final initialAuthRequestCount = countAuthRequests();

        debugPrint('✅ 고객용 FCM 회귀 테스트 최초 실행 확인');

        // ==========================================
        // 2. 실제 서버 고객용 알림 메시지 구성
        // ==========================================

        // Spring Boot FcmService.sendPush()는
        // notification 제목과 본문만 전달함.
        // type 및 targetId 데이터는 전달하지 않음.

        const customerNotifications = [
          RemoteMessage(
            notification: RemoteNotification(
              title: '💚 젊은할미 입금확인',
              body: '고객님, 입금이 확인되었습니다!',
            ),
            data: <String, dynamic>{},
          ),
          RemoteMessage(
            notification: RemoteNotification(
              title: '📦 젊은할미 배송준비',
              body: '주문하신 반찬을 준비하고 있어요!',
            ),
            data: <String, dynamic>{},
          ),
          RemoteMessage(
            notification: RemoteNotification(
              title: '🚚 젊은할미 배송출발',
              body: '주문하신 반찬이 출발했어요!',
            ),
            data: <String, dynamic>{},
          ),
          RemoteMessage(
            notification: RemoteNotification(
              title: '💚 젊은할미 배송완료',
              body: '반찬의 배송이 완료되었어요!',
            ),
            data: <String, dynamic>{},
          ),
        ];

        State? originalOrderListState;

        // ==========================================
        // 3. 고객용 알림 4종 순차 클릭 검증
        // ==========================================

        for (final message in customerNotifications) {
          final previousOrderRequestCount = countOrderRequests();

          // 실제 서버와 동일하게 빈 data 사용
          expect(message.data, isEmpty);

          FirebaseMessagingPlatform.onMessageOpenedApp.add(message);

          await tester.pump();
          await tester.pumpAndSettle();

          // 기존 주문내역 탭 정상 표시
          expect(find.byType(OrderListScreen), findsOneWidget);

          // 기존 MainFeed Route 유지
          expect(identical(observer.topRoute, mainFeedRoute), isTrue);

          // MainFeed State 재생성 방지
          expect(
            identical(tester.state(find.byType(MainFeedScreen)), mainFeedState),
            isTrue,
          );

          // 관리자 독립 주문내역 Route 생성 금지
          expect(
            observer.topRoute?.settings.name,
            isNot('/admin/notification-orders'),
          );

          // 주문내역 화면 중복 생성 금지
          expect(
            find.byType(OrderListScreen, skipOffstage: false),
            findsOneWidget,
          );

          // 기존 주문내역 State 재사용 확인
          final currentOrderListState = tester.state(
            find.byType(OrderListScreen),
          );

          originalOrderListState ??= currentOrderListState;

          expect(
            identical(currentOrderListState, originalOrderListState),
            isTrue,
          );

          // 최신 주문내역 재조회 확인
          expect(countOrderRequests(), greaterThan(previousOrderRequestCount));

          // 관리자 전용 인증 요청 발생 금지
          expect(countAuthRequests(), initialAuthRequestCount);

          // 일반 고객 권한 유지
          expect(prefs.getString('member_role'), 'CUSTOMER');

          expect(NotificationService.pendingOpenOrderTab, isFalse);

          expect(NotificationService.pendingAdminOrderNavigation, isFalse);

          expect(NotificationService.pendingNoticeId, isNull);

          debugPrint(
            '✅ ${message.notification?.title}'
            ' 기존 주문내역 이동 확인',
          );
        }

        // ==========================================
        // 4. 최종 회귀 검증
        // ==========================================

        expect(find.byType(AdminDashboardScreen), findsNothing);

        expect(find.byIcon(Icons.admin_panel_settings), findsNothing);

        expect(countAuthRequests(), initialAuthRequestCount);

        debugPrint('✅ 기존 고객 주문내역 State 재사용 확인');

        debugPrint('✅ 관리자 전용 인증 요청 없음');

        debugPrint('✅ 관리자 독립 주문내역 화면 생성 없음');

        debugPrint('✅ 고객용 FCM 알림 4종 회귀 검증 완료');
      });
    });
    // 153-15-5-6-5-10-4-6-5-6-10-5-9-14-4-3단계:
    // 기존 고객용 공지사항 FCM 상세 팝업 회귀 테스트
    testWidgets('17 고객용 공지사항 FCM 상세 팝업 정상 표시', (tester) async {
      final prefs = await SharedPreferences.getInstance();

      // 일반 고객 계정으로 테스트
      await prefs.setString('member_role', 'CUSTOMER');

      mockAuthRole = 'CUSTOMER';

      // ==========================================
      // 1. 테스트용 공개 공지사항 준비
      // ==========================================

      const targetNoticeId = 101;

      const targetTitle = '젊은할미 배송 일정 안내';

      const targetContent =
          '주문하신 반찬은 정성껏 준비하여 '
          '다음 날 발송해 드립니다.';

      const otherTitle = '젊은할미 신메뉴 안내';

      const otherContent = '새로운 반찬을 준비했습니다.';

      mockNotices = [
        {
          'id': 102,
          'title': otherTitle,
          'content': otherContent,
          'visible': true,
          'homeFeatured': false,
          'createdAt': '2026-12-26T10:00:00',
        },
        {
          'id': targetNoticeId,
          'title': targetTitle,
          'content': targetContent,
          'visible': true,
          'homeFeatured': false,
          'createdAt': '2026-12-25T10:00:00',
        },
      ];

      await runMainFeedTest(tester, (navigatorKey) async {
        final observer = NotificationNavigationObserver.instance;

        // ==========================================
        // 2. 일반 고객 최초 화면 확인
        // ==========================================

        expect(find.byType(MainFeedScreen), findsOneWidget);

        expect(find.byIcon(Icons.admin_panel_settings), findsNothing);

        expect(find.byType(AlertDialog), findsNothing);

        expect(find.byType(OrderListScreen), findsNothing);

        final mainFeedRoute = observer.topRoute;

        expect(mainFeedRoute, isNotNull);

        final mainFeedState = tester.state(find.byType(MainFeedScreen));

        int countNoticeRequests() {
          return requestedPaths.where((path) => path == '/api/notices').length;
        }

        int countOrderRequests() {
          return requestedPaths.where((path) => path == '/api/orders').length;
        }

        int countAuthRequests() {
          return requestedPaths
              .where((path) => path == '/api/members/auth-check')
              .length;
        }

        final initialNoticeRequestCount = countNoticeRequests();

        final initialOrderRequestCount = countOrderRequests();

        final initialAuthRequestCount = countAuthRequests();

        final initialOrderWidgetCount = find
            .byType(OrderListScreen, skipOffstage: false)
            .evaluate()
            .length;

        expect(initialNoticeRequestCount, greaterThan(0));

        debugPrint('✅ 일반 고객 최초 공지사항 조회 확인');

        // ==========================================
        // 3. 실제 서버 구조와 동일한 FCM 클릭 전달
        // ==========================================

        FirebaseMessagingPlatform.onMessageOpenedApp.add(
          RemoteMessage(
            notification: const RemoteNotification(
              title: '📢 젊은할미 공지사항',
              body: '$targetTitle\n$targetContent',
            ),
            data: {'type': 'NOTICE', 'targetId': '$targetNoticeId'},
          ),
        );

        await tester.pump();
        await tester.pumpAndSettle();

        // 최신 공지사항 재조회 확인
        expect(countNoticeRequests(), greaterThan(initialNoticeRequestCount));

        debugPrint('✅ FCM 클릭 후 최신 공지사항 재조회 확인');

        // ==========================================
        // 4. 대상 공지사항 상세 팝업 확인
        // ==========================================

        final noticeDialog = find.byType(AlertDialog);

        expect(noticeDialog, findsOneWidget);

        expect(
          find.descendant(of: noticeDialog, matching: find.text(targetTitle)),
          findsOneWidget,
        );

        expect(
          find.descendant(of: noticeDialog, matching: find.text(targetContent)),
          findsOneWidget,
        );

        // 다른 공지사항 표시 금지
        expect(
          find.descendant(of: noticeDialog, matching: find.text(otherTitle)),
          findsNothing,
        );

        expect(
          find.descendant(of: noticeDialog, matching: find.text(otherContent)),
          findsNothing,
        );

        expect(
          find.descendant(of: noticeDialog, matching: find.text('전체 공지 목록')),
          findsOneWidget,
        );

        debugPrint('✅ 대상 공지번호에 해당하는 제목 및 본문 확인');

        debugPrint('✅ 다른 공지사항 표시 없음');

        // ==========================================
        // 5. 기존 화면 및 주문내역 이동 보호
        // ==========================================

        final popupRoute = observer.topRoute;

        expect(observer.isTopPopupRoute, isTrue);

        expect(mainFeedRoute!.isActive, isTrue);

        expect(
          identical(
            tester.state(find.byType(MainFeedScreen, skipOffstage: false)),
            mainFeedState,
          ),
          isTrue,
        );

        expect(countOrderRequests(), initialOrderRequestCount);

        expect(countAuthRequests(), initialAuthRequestCount);

        expect(
          find.byType(OrderListScreen, skipOffstage: false).evaluate().length,
          initialOrderWidgetCount,
        );

        expect(NotificationService.pendingNoticeId, isNull);

        expect(NotificationService.pendingOpenOrderTab, isFalse);

        expect(NotificationService.pendingAdminOrderNavigation, isFalse);

        debugPrint('✅ 기존 MainFeed State 유지 확인');

        debugPrint('✅ 주문내역 및 관리자 전용 이동 없음');

        debugPrint('✅ 공지사항 알림 이동 요청 초기화 확인');

        // ==========================================
        // 6. 공지사항 팝업 닫기
        // ==========================================

        await tester.tap(
          find.descendant(of: noticeDialog, matching: find.text('닫기')),
        );

        await tester.pumpAndSettle();

        expect(find.byType(AlertDialog), findsNothing);

        expect(identical(observer.topRoute, mainFeedRoute), isTrue);

        expect(popupRoute!.isActive, isFalse);

        expect(
          identical(tester.state(find.byType(MainFeedScreen)), mainFeedState),
          isTrue,
        );

        expect(find.byType(OrderListScreen), findsNothing);

        debugPrint('✅ 공지사항 팝업 종료 후 기존 화면 복귀');

        // ==========================================
        // 7. 이전 공지사항 알림 재실행 방지
        // ==========================================

        final completedNoticeRequestCount = countNoticeRequests();

        await tester.pump(const Duration(seconds: 2));

        await tester.pumpAndSettle();

        expect(find.byType(AlertDialog), findsNothing);

        expect(countNoticeRequests(), completedNoticeRequestCount);

        expect(countOrderRequests(), initialOrderRequestCount);

        expect(countAuthRequests(), initialAuthRequestCount);

        expect(NotificationService.pendingNoticeId, isNull);

        expect(prefs.getString('member_role'), 'CUSTOMER');

        debugPrint('✅ 이전 공지사항 알림 자동 재실행 없음');

        debugPrint('✅ 고객용 공지사항 FCM 회귀 검증 완료');
      });
    });
    // 153-15-5-6-5-10-4-6-5-6-10-5-9-14-4-5단계:
    // 존재하지 않는 공지사항 알림 초기화 및
    // 후속 정상 공지사항 알림 처리 검증
    testWidgets('18 존재하지 않는 공지사항 및 후속 정상 알림 처리', (tester) async {
      final prefs = await SharedPreferences.getInstance();

      await prefs.setString('member_role', 'CUSTOMER');

      mockAuthRole = 'CUSTOMER';

      // ==========================================
      // 1. 테스트용 공지사항 준비
      // ==========================================

      const deletedNoticeId = 201;
      const validNoticeId = 202;

      const deletedTitle = '삭제 예정 테스트 공지사항';

      const validTitle = '젊은할미 정상 배송 안내';

      const validContent = '주문하신 반찬을 정성껏 준비하고 있습니다.';

      mockNotices = [
        {
          'id': deletedNoticeId,
          'title': deletedTitle,
          'content': '삭제 예정 공지사항입니다.',
          'visible': true,
          'homeFeatured': false,
          'createdAt': '2026-12-26T10:00:00',
        },
        {
          'id': validNoticeId,
          'title': validTitle,
          'content': validContent,
          'visible': true,
          'homeFeatured': false,
          'createdAt': '2026-12-26T11:00:00',
        },
      ];

      await runMainFeedTest(tester, (navigatorKey) async {
        final observer = NotificationNavigationObserver.instance;

        final mainFeedRoute = observer.topRoute;

        expect(mainFeedRoute, isNotNull);

        final mainFeedState = tester.state(find.byType(MainFeedScreen));

        int countNoticeRequests() {
          return requestedPaths.where((path) => path == '/api/notices').length;
        }

        int countOrderRequests() {
          return requestedPaths.where((path) => path == '/api/orders').length;
        }

        int countAuthRequests() {
          return requestedPaths
              .where((path) => path == '/api/members/auth-check')
              .length;
        }

        final initialNoticeRequestCount = countNoticeRequests();

        final initialOrderRequestCount = countOrderRequests();

        final initialAuthRequestCount = countAuthRequests();

        expect(initialNoticeRequestCount, greaterThan(0));

        expect(find.byType(AlertDialog), findsNothing);

        expect(find.byType(OrderListScreen), findsNothing);

        expect(find.byIcon(Icons.admin_panel_settings), findsNothing);

        debugPrint('✅ 일반 고객 최초 공지사항 조회 확인');

        // ==========================================
        // 2. 서버에서 공지사항 삭제 상황 재현
        // ==========================================

        mockNotices.removeWhere((notice) => notice['id'] == deletedNoticeId);

        expect(mockNotices.length, 1);

        debugPrint(
          '🧪 서버 공지사항 삭제 상황 재현: '
          '$deletedNoticeId',
        );

        // ==========================================
        // 3. 삭제된 공지사항 FCM 클릭
        // ==========================================

        FirebaseMessagingPlatform.onMessageOpenedApp.add(
          RemoteMessage(
            data: {'type': 'NOTICE', 'targetId': '$deletedNoticeId'},
          ),
        );

        await tester.pump();
        await tester.pumpAndSettle();

        // 최신 공지사항 재조회 확인
        expect(countNoticeRequests(), greaterThan(initialNoticeRequestCount));

        // 삭제된 공지사항 팝업 표시 금지
        expect(find.byType(AlertDialog), findsNothing);

        // 처리할 수 없는 알림 이동 요청 초기화
        expect(NotificationService.pendingNoticeId, isNull);

        expect(NotificationService.pendingOpenOrderTab, isFalse);

        expect(NotificationService.pendingAdminOrderNavigation, isFalse);

        // 기존 화면 유지
        expect(identical(observer.topRoute, mainFeedRoute), isTrue);

        expect(
          identical(tester.state(find.byType(MainFeedScreen)), mainFeedState),
          isTrue,
        );

        expect(find.byType(OrderListScreen), findsNothing);

        expect(countOrderRequests(), initialOrderRequestCount);

        expect(countAuthRequests(), initialAuthRequestCount);

        debugPrint('✅ 삭제된 공지사항 팝업 표시 없음');

        debugPrint('✅ 삭제된 공지사항 알림 요청 초기화 확인');

        debugPrint('✅ 기존 화면 및 고객 권한 유지 확인');

        // ==========================================
        // 4. 삭제된 공지사항 자동 재실행 방지
        // ==========================================

        final deletedNoticeRequestCount = countNoticeRequests();

        await tester.pump(const Duration(seconds: 2));

        await tester.pumpAndSettle();

        expect(find.byType(AlertDialog), findsNothing);

        expect(countNoticeRequests(), deletedNoticeRequestCount);

        expect(NotificationService.pendingNoticeId, isNull);

        debugPrint('✅ 삭제된 공지사항 자동 재실행 없음');

        // ==========================================
        // 5. 새로운 정상 공지사항 FCM 클릭
        // ==========================================

        FirebaseMessagingPlatform.onMessageOpenedApp.add(
          RemoteMessage(data: {'type': 'NOTICE', 'targetId': '$validNoticeId'}),
        );

        await tester.pump();
        await tester.pumpAndSettle();

        expect(countNoticeRequests(), greaterThan(deletedNoticeRequestCount));

        final noticeDialog = find.byType(AlertDialog);

        expect(noticeDialog, findsOneWidget);

        expect(
          find.descendant(of: noticeDialog, matching: find.text(validTitle)),
          findsOneWidget,
        );

        expect(
          find.descendant(of: noticeDialog, matching: find.text(validContent)),
          findsOneWidget,
        );

        expect(
          find.descendant(of: noticeDialog, matching: find.text(deletedTitle)),
          findsNothing,
        );

        expect(observer.isTopPopupRoute, isTrue);

        expect(NotificationService.pendingNoticeId, isNull);

        debugPrint('✅ 후속 정상 공지사항 상세 팝업 표시 확인');

        // ==========================================
        // 6. 정상 공지사항 팝업 닫기
        // ==========================================

        await tester.tap(
          find.descendant(of: noticeDialog, matching: find.text('닫기')),
        );

        await tester.pumpAndSettle();

        expect(find.byType(AlertDialog), findsNothing);

        expect(identical(observer.topRoute, mainFeedRoute), isTrue);

        expect(
          identical(tester.state(find.byType(MainFeedScreen)), mainFeedState),
          isTrue,
        );

        // ==========================================
        // 7. 최종 회귀 검증
        // ==========================================

        final completedNoticeRequestCount = countNoticeRequests();

        await tester.pump(const Duration(seconds: 2));

        await tester.pumpAndSettle();

        expect(find.byType(AlertDialog), findsNothing);

        expect(find.byType(OrderListScreen), findsNothing);

        expect(countNoticeRequests(), completedNoticeRequestCount);

        expect(countOrderRequests(), initialOrderRequestCount);

        expect(countAuthRequests(), initialAuthRequestCount);

        expect(NotificationService.pendingNoticeId, isNull);

        expect(NotificationService.pendingOpenOrderTab, isFalse);

        expect(NotificationService.pendingAdminOrderNavigation, isFalse);

        expect(prefs.getString('member_role'), 'CUSTOMER');

        debugPrint('✅ 정상 공지사항 종료 후 기존 화면 복귀');

        debugPrint('✅ 주문내역 및 관리자 전용 이동 없음');

        debugPrint(
          '✅ 존재하지 않는 공지사항 및 '
          '후속 정상 알림 검증 완료',
        );
      });
    });
    // 153-15-5-6-5-10-4-6-5-6-10-5-9-15-1단계:
    // Android 관리자 로컬 알림 클릭 콜백 통합 검증
    testWidgets('19 관리자 로컬 알림 클릭 및 독립 주문내역 화면 보호', (tester) async {
      await runMainFeedTest(tester, (navigatorKey) async {
        final observer = NotificationNavigationObserver.instance;

        // ==========================================
        // 1. 관리자 로그인 및 콜백 등록 확인
        // ==========================================

        expect(find.byIcon(Icons.admin_panel_settings), findsOneWidget);

        expect(NotificationService.onAdminOrderNotificationTap, isNotNull);

        int countAuthRequests() {
          return requestedPaths
              .where((path) => path == '/api/members/auth-check')
              .length;
        }

        int countOrderRequests() {
          return requestedPaths.where((path) => path == '/api/orders').length;
        }

        debugPrint('✅ Android 관리자 로컬 알림 콜백 등록 확인');

        // ==========================================
        // 2. 기존 관리자센터 진입
        // ==========================================

        await tester.tap(find.byIcon(Icons.admin_panel_settings));

        await tester.pumpAndSettle();

        expect(find.byType(AdminDashboardScreen), findsOneWidget);

        final dashboardRoute = observer.topRoute;

        expect(dashboardRoute, isNotNull);

        final initialAuthRequestCount = countAuthRequests();

        final initialOrderRequestCount = countOrderRequests();

        final initialOrderWidgetCount = find
            .byType(OrderListScreen, skipOffstage: false)
            .evaluate()
            .length;

        // ==========================================
        // 3. 신규 주문 로컬 알림 클릭 재현
        // ==========================================

        NotificationService.handleNotificationData({
          'type': 'NEW_ORDER',
          'targetId': '301',
        });

        expect(NotificationService.pendingAdminOrderNavigation, isTrue);

        expect(NotificationService.pendingOpenOrderTab, isFalse);

        NotificationService.onAdminOrderNotificationTap!();

        await tester.pump();
        await tester.pumpAndSettle();

        expect(observer.topRoute?.settings.name, '/admin/notification-orders');

        expect(find.byType(OrderListScreen), findsOneWidget);

        expect(dashboardRoute!.isActive, isTrue);

        expect(countAuthRequests(), greaterThan(initialAuthRequestCount));

        expect(countOrderRequests(), greaterThan(initialOrderRequestCount));

        expect(NotificationService.pendingAdminOrderNavigation, isFalse);

        final notificationOrderRoute = observer.topRoute;

        final notificationOrderState = tester.state<OrderListScreenState>(
          find.byType(OrderListScreen),
        );

        expect(
          find.byType(OrderListScreen, skipOffstage: false).evaluate().length,
          initialOrderWidgetCount + 1,
        );

        debugPrint('✅ 신규 주문 로컬 알림 독립 화면 이동 확인');

        debugPrint('✅ 관리자 인증 및 주문내역 조회 확인');

        // ==========================================
        // 4. 입금확인 요청 로컬 알림 추가 클릭
        // ==========================================

        final previousAuthRequestCount = countAuthRequests();

        final previousOrderRequestCount = countOrderRequests();

        NotificationService.handleNotificationData({
          'type': 'PAYMENT_REQUEST',
          'targetId': '302',
        });

        expect(NotificationService.pendingAdminOrderNavigation, isTrue);

        NotificationService.onAdminOrderNotificationTap!();

        await tester.pump();
        await tester.pumpAndSettle();

        // 기존 독립 주문내역 Route 유지
        expect(identical(observer.topRoute, notificationOrderRoute), isTrue);

        // 기존 독립 주문내역 State 재사용
        expect(
          identical(
            tester.state<OrderListScreenState>(find.byType(OrderListScreen)),
            notificationOrderState,
          ),
          isTrue,
        );

        expect(
          find.byType(OrderListScreen, skipOffstage: false).evaluate().length,
          initialOrderWidgetCount + 1,
        );

        expect(countAuthRequests(), greaterThan(previousAuthRequestCount));

        expect(countOrderRequests(), greaterThan(previousOrderRequestCount));

        expect(NotificationService.pendingAdminOrderNavigation, isFalse);

        expect(NotificationService.pendingOpenOrderTab, isFalse);

        expect(NotificationService.pendingNoticeId, isNull);

        debugPrint('✅ 입금확인 요청 로컬 알림 정상 처리');

        debugPrint('✅ 기존 독립 주문내역 Route 및 State 재사용');

        debugPrint('✅ 중복 독립 주문내역 화면 생성 없음');

        // ==========================================
        // 5. 뒤로가기 후 기존 관리자센터 복귀
        // ==========================================

        await tester.pageBack();
        await tester.pumpAndSettle();

        expect(find.byType(AdminDashboardScreen), findsOneWidget);

        expect(identical(observer.topRoute, dashboardRoute), isTrue);

        expect(notificationOrderRoute!.isActive, isFalse);

        expect(
          find.byType(OrderListScreen, skipOffstage: false).evaluate().length,
          initialOrderWidgetCount,
        );

        debugPrint('✅ 기존 관리자센터 정상 복귀');

        // ==========================================
        // 6. 이전 로컬 알림 자동 재실행 방지
        // ==========================================

        final completedAuthRequestCount = countAuthRequests();

        final completedOrderRequestCount = countOrderRequests();

        await tester.pump(const Duration(seconds: 2));

        await tester.pumpAndSettle();

        expect(identical(observer.topRoute, dashboardRoute), isTrue);

        expect(countAuthRequests(), completedAuthRequestCount);

        expect(countOrderRequests(), completedOrderRequestCount);

        expect(NotificationService.pendingAdminOrderNavigation, isFalse);

        debugPrint('✅ 이전 로컬 알림 자동 재실행 없음');

        debugPrint('✅ Android 관리자 로컬 알림 클릭 통합 검증 완료');
      });
    });
  });
}
