import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
// 153-15-6-4-4-11-6-4-9-2단계:
// 실제 Firebase 관리자 알림 클릭 이벤트 검증
import 'package:firebase_messaging_platform_interface/firebase_messaging_platform_interface.dart';

import 'dart:convert';
import 'dart:async';

import 'package:halmishop_app/models/banchan_model.dart';
import 'package:halmishop_app/models/product_option_model.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import 'package:halmishop_app/cart_provider.dart';
import 'package:halmishop_app/notification_service.dart';
import 'package:halmishop_app/screens/main_feed_screen.dart';
import 'package:halmishop_app/screens/member_profile_screen.dart';
// 관리자 FCM 주문내역 화면 이동 검증
import 'package:halmishop_app/screens/order_list_screen.dart';
import 'package:halmishop_app/services/auth_service.dart';
import 'package:halmishop_app/services/notification_navigation_observer.dart';

import 'member_profile_service_test.dart' as profile_test;

// ==========================================
// 153-15-6-4-4-11-6-4-8-2-3단계:
// 로그아웃 인증정보 삭제 실패 테스트용 저장소
//
// 실제 SharedPreferences 삭제 실패 재현
// 최초 삭제 및 자동 복구 실패 제어
// 삭제 시도 횟수 기록
// 실제 앱 저장소 및 DB 변경 없음
// ==========================================

class _LogoutRecoveryTestStore extends InMemorySharedPreferencesStore {
  _LogoutRecoveryTestStore(super.initialData) : super.withData();

  // 인증정보 삭제 실패 활성화 여부
  bool failMemberNameRemoval = false;

  // 인증정보 삭제 시도 기록
  final List<String> removalAttempts = [];

  // 회원 이름 삭제 실패 횟수
  int memberNameRemovalFailureCount = 0;

  @override
  Future<bool> remove(String key) async {
    removalAttempts.add(key);

    // 회원 이름 삭제만 선택적으로 실패 처리
    if (failMemberNameRemoval && key == 'flutter.member_name') {
      memberNameRemovalFailureCount++;

      debugPrint(
        '⚠️ 테스트 회원 이름 삭제 실패: '
        '$memberNameRemovalFailureCount회',
      );

      return false;
    }

    // 나머지 저장 데이터는 기존 방식으로 삭제
    return super.remove(key);
  }
}

// ======================================================
// 153-15-6-4-4-11-6-4-3단계:
// MainFeedScreen 개인 설정 메뉴 통합 테스트
//
// 실제 MainFeedScreen 사용
// 실제 CartProvider 사용
// 실제 Navigator 및 알림 Observer 사용
// HTTP MockClient 사용
// 실제 서버 및 DB 접근 금지
// ======================================================

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late String testMemberId;
  late String testMemberName;
  late String testMemberRole;
  late String testToken;

  late List<String> requestedPaths;
  late List<String> unexpectedRequests;

  // ==========================================
  // 153-15-6-4-4-11-6-4-7-3-1단계:
  // 실제 장바구니 품목 보호 테스트용 데이터
  //
  // 기존 빈 장바구니 테스트와 독립적으로 사용
  // 실제 서버 및 DB에 상품을 등록하지 않음
  // ==========================================

  bool useCartProductFixtures = false;

  // 테스트용 상품 ID
  const int meatProductId = 9001;
  const int kimchiProductId = 9002;

  // 테스트용 구매 옵션 ID
  const int meatSmallOptionId = 9101;
  const int meatLargeOptionId = 9102;
  const int kimchiOptionId = 9103;

  // 테스트용 상품 목록
  const cartProductFixtures = <Map<String, dynamic>>[
    {
      'id': meatProductId,
      'name': '테스트 고기장조림',
      'price': 5000,
      'category': '밑반찬',
      'imageUrl': '',
      'description': '장바구니 보호 테스트용 상품',
      'liveProduct': false,
      'recommended': false,
      'todayPrepared': false,
      'saleEnabled': true,
      'visible': true,
      'netWeight': '200g',
    },
    {
      'id': kimchiProductId,
      'name': '테스트 배추김치',
      'price': 5000,
      'category': '김치',
      'imageUrl': '',
      'description': '장바구니 보호 테스트용 상품',
      'liveProduct': false,
      'recommended': false,
      'todayPrepared': false,
      'saleEnabled': true,
      'visible': true,
      'netWeight': '400g',
    },
  ];

  // 테스트용 구매 옵션 목록
  const cartOptionFixtures = <Map<String, dynamic>>[
    {
      'id': meatSmallOptionId,
      'productId': meatProductId,
      'regularPrice': 5000,
      'netWeight': '200g',
      'isDefault': true,
      'isSaleEnabled': true,
      'sortOrder': 0,
    },
    {
      'id': meatLargeOptionId,
      'productId': meatProductId,
      'regularPrice': 10000,
      'netWeight': '400g',
      'isDefault': false,
      'isSaleEnabled': true,
      'sortOrder': 1,
    },
    {
      'id': kimchiOptionId,
      'productId': kimchiProductId,
      'regularPrice': 5000,
      'netWeight': '400g',
      'isDefault': true,
      'isSaleEnabled': true,
      'sortOrder': 0,
    },
  ];

  // ====================================================
  // FCM 전역 상태 초기화
  // ====================================================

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

  // ====================================================
  // 테스트 회원 세션 설정
  // ====================================================

  void configureTestSession({bool isAdmin = false}) {
    testMemberId = isAdmin
        ? profile_test.adminMemberId
        : profile_test.customerMemberId;

    testMemberName = isAdmin ? '테스트관리자' : '테스트손님';

    testMemberRole = isAdmin ? 'ADMIN' : 'CUSTOMER';

    testToken = isAdmin ? profile_test.adminToken : profile_test.customerToken;

    SharedPreferences.setMockInitialValues({
      'member_id': testMemberId,
      'member_name': testMemberName,
      'member_role': testMemberRole,
      'jwt_token': testToken,
    });
  }

  // ====================================================
  // 테스트 시작 전 초기화
  // ====================================================

  setUp(() {
    resetNotificationState();

    AuthService.resetAuthOperationQueueForTesting();

    requestedPaths = [];
    unexpectedRequests = [];

    // 153-15-6-4-4-11-6-4-7-3-1단계:
    // 각 테스트 시작 시 기본 Mock 환경 복구
    useCartProductFixtures = false;

    configureTestSession();
  });

  // ====================================================
  // 테스트 종료 후 초기화
  // ====================================================

  tearDown(() {
    resetNotificationState();

    AuthService.resetAuthOperationQueueForTesting();

    SharedPreferences.setMockInitialValues({});

    debugDefaultTargetPlatformOverride = null;
  });

  // ====================================================
  // 개인 설정 통합 테스트 Mock 서버
  // ====================================================

  http.Client createMockClient() {
    return MockClient((request) async {
      final path = request.url.path;

      requestedPaths.add(path);

      // ==========================================
      // 153-15-6-4-4-11-6-4-7-3-2단계:
      // 장바구니 구매 옵션 일괄 조회 Mock API
      //
      // 장바구니 보호 테스트 활성화 시에만 허용
      // JWT 인증 및 요청 상품 ID 검증
      // ==========================================

      if (useCartProductFixtures &&
          request.method == 'POST' &&
          path == '/api/products/options/cart') {
        // 현재 로그인 회원의 JWT 검증
        if (request.headers['authorization'] != 'Bearer $testToken') {
          unexpectedRequests.add('구매 옵션 조회 인증정보 불일치');

          return profile_test.jsonResponse({
            'message': '인증 실패',
          }, statusCode: 401);
        }

        // 요청 JSON 데이터 확인
        final decoded = jsonDecode(request.body);

        if (decoded is! Map<String, dynamic> ||
            decoded['productIds'] is! List) {
          unexpectedRequests.add('구매 옵션 조회 요청 형식 오류');

          return profile_test.jsonResponse({
            'message': '잘못된 상품 조회 요청',
          }, statusCode: 400);
        }

        final rawProductIds = decoded['productIds'] as List;

        // 요청 상품 ID 유효성 확인
        if (rawProductIds.isEmpty ||
            rawProductIds.length > 200 ||
            rawProductIds.any(
              (id) =>
                  id is! int || (id != meatProductId && id != kimchiProductId),
            )) {
          unexpectedRequests.add('구매 옵션 조회 상품 ID 오류');

          return profile_test.jsonResponse({
            'message': '올바른 상품 ID를 입력해주세요.',
          }, statusCode: 400);
        }

        final requestedProductIds = rawProductIds.cast<int>().toSet();

        // 요청 상품 ID에 해당하는 옵션만 반환
        final matchedOptions = cartOptionFixtures
            .where(
              (option) => requestedProductIds.contains(option['productId']),
            )
            .toList();

        debugPrint(
          '✅ Mock 장바구니 구매 옵션 조회: '
          '상품 ${requestedProductIds.length}개, '
          '옵션 ${matchedOptions.length}개',
        );

        return profile_test.jsonResponse(matchedOptions);
      }

      // 조회 이외의 서버 요청 금지
      if (request.method != 'GET') {
        unexpectedRequests.add('${request.method} $path');

        return profile_test.jsonResponse({
          'message': '허용되지 않은 테스트 요청',
        }, statusCode: 405);
      }

      switch (path) {
        // 153-15-6-4-4-11-6-4-7-3-1단계:
        // 장바구니 보호 테스트 전용 상품 응답
        case '/api/products':
          return profile_test.jsonResponse(
            useCartProductFixtures ? cartProductFixtures : [],
          );

        case '/api/orders':
        case '/api/banners':
        case '/api/notices':
          return profile_test.jsonResponse([]);

        case '/api/notices/home-featured':
          return http.Response('', 204);

        case '/api/members/auth-check':
          if (request.headers['authorization'] != 'Bearer $testToken') {
            return profile_test.jsonResponse({
              'message': '인증 실패',
            }, statusCode: 401);
          }

          return profile_test.jsonResponse({
            'memberId': testMemberId,
            'name': testMemberName,
            'role': testMemberRole,
          });

        case '/api/members/me':
          if (request.headers['authorization'] != 'Bearer $testToken') {
            return profile_test.jsonResponse({
              'message': '인증 실패',
            }, statusCode: 401);
          }

          return profile_test.jsonResponse(
            testMemberRole == 'ADMIN'
                ? profile_test.adminProfileJson()
                : profile_test.customerProfileJson(),
          );

        default:
          unexpectedRequests.add('${request.method} $path');

          return profile_test.jsonResponse({
            'message': '등록되지 않은 테스트 API',
          }, statusCode: 404);
      }
    });
  }

  // ====================================================
  // 실제 MainFeedScreen 공통 테스트 환경
  // ====================================================

  Future<void> runPersonalSettingsTest(
    WidgetTester tester,
    Future<void> Function(
      GlobalKey<NavigatorState> navigatorKey,
      CartProvider cartProvider,
    )
    verify,
  ) async {
    AuthService.resetAuthOperationQueueForTesting();

    debugDefaultTargetPlatformOverride = TargetPlatform.android;

    final navigatorKey = GlobalKey<NavigatorState>();

    final originalLifecycleState = tester.binding.lifecycleState;

    try {
      await tester.binding.setSurfaceSize(const Size(1080, 1920));

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);

      await http.runWithClient(() async {
        final cartProvider = CartProvider();

        try {
          // 실제 자동 로그인과 동일한 장바구니 세션 구성
          cartProvider.clearCartForAccountChange();

          final restored = await cartProvider.restoreCart();

          expect(restored, isTrue);

          expect(cartProvider.canModifyCart, isTrue);

          expect(cartProvider.cartRefreshError, isNull);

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

          expect(find.byType(MainFeedScreen), findsOneWidget);

          expect(navigatorKey.currentState, isNotNull);

          // 개별 테스트 실행
          await verify(navigatorKey, cartProvider);

          // 공통 오류 검증
          expect(unexpectedRequests, isEmpty);

          expect(tester.takeException(), isNull);
        } finally {
          try {
            // 화면 및 Stream 리스너 정리
            await tester.pumpWidget(const SizedBox.shrink());

            await tester.pumpAndSettle();
          } finally {
            cartProvider.dispose();
          }
        }

        // 화면 종료 후 FCM 콜백 해제 확인
        expect(NotificationService.onAdminOrderNotificationTap, isNull);

        expect(NotificationService.onNotificationTap, isNull);

        expect(NotificationService.onNoticeTap, isNull);
      }, createMockClient);
    } finally {
      debugDefaultTargetPlatformOverride = null;

      await tester.binding.setSurfaceSize(null);

      if (originalLifecycleState != null) {
        tester.binding.handleAppLifecycleStateChanged(originalLifecycleState);
      }
    }
  }

  // ====================================================
  // 153-15-6-4-4-11-6-4-5단계:
  // 내 정보 화면 비동기 처리 공통 함수
  //
  // 실제 비동기 작업 처리 및 화면 갱신
  // 무한 로딩 및 무한 대기 방지
  // ====================================================

  Future<void> pumpProfileAsync(
    WidgetTester tester, {
    Duration duration = const Duration(milliseconds: 100),
  }) async {
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });

    await tester.pump(duration);
  }

  Future<void> pumpUntilFound(
    WidgetTester tester,
    Finder finder, {
    int maxPumps = 50,
  }) async {
    for (int i = 0; i < maxPumps; i++) {
      if (finder.evaluate().isNotEmpty) {
        return;
      }

      await pumpProfileAsync(tester);
    }

    expect(finder, findsWidgets);
  }

  // ====================================================
  // 153-15-6-4-4-11-6-4-5단계:
  // 실제 개인 설정 메뉴 내 정보 진입 및 복귀 검증
  //
  // 고객 및 관리자 공통 사용
  // 실제 MainFeedScreen State 유지
  // 기존 Navigator Route 유지
  // 로그인 및 장바구니 세션 보호
  // 기존 FCM 콜백 유지
  // ====================================================

  Future<void> expectPersonalProfileNavigation(
    WidgetTester tester, {
    bool isAdmin = false,
  }) async {
    configureTestSession(isAdmin: isAdmin);

    final expectedName = isAdmin ? '테스트관리자' : '테스트손님';

    final expectedPhone = isAdmin ? '010-0000-0001' : '010-0000-0002';

    final otherName = isAdmin ? '테스트손님' : '테스트관리자';

    final otherPhone = isAdmin ? '010-0000-0002' : '010-0000-0001';

    await runPersonalSettingsTest(tester, (navigatorKey, cartProvider) async {
      final observer = NotificationNavigationObserver.instance;

      final initialRoute = observer.topRoute;

      expect(initialRoute, isNotNull);
      expect(initialRoute!.isCurrent, isTrue);

      final originalMainFeedState = tester.state(find.byType(MainFeedScreen));

      // 기존 FCM 콜백 보관
      final originalAdminCallback =
          NotificationService.onAdminOrderNotificationTap;

      final originalOrderCallback = NotificationService.onNotificationTap;

      final originalNoticeCallback = NotificationService.onNoticeTap;

      // 기존 로그인 및 저장 데이터 보관
      final beforePreferences = await profile_test.capturePreferencesSnapshot();

      // 내 정보 API 호출 횟수 확인 함수
      int profileRequestCount() {
        return requestedPaths.where((path) => path == '/api/members/me').length;
      }

      expect(profileRequestCount(), 0);

      // 실제 개인 설정 메뉴 열기
      await tester.tap(find.byIcon(Icons.account_circle_outlined));

      await tester.pumpAndSettle();

      expect(observer.isTopPopupRoute, isTrue);

      expect(find.text('내 정보'), findsOneWidget);

      expect(profileRequestCount(), 0);

      // 실제 내 정보 메뉴 선택
      await tester.tap(find.text('내 정보'));

      await tester.pump();

      await pumpUntilFound(tester, find.byType(MemberProfileScreen));

      // 내 정보 화면 Route 확인
      final profileContext = tester.element(find.byType(MemberProfileScreen));

      final profileRoute = ModalRoute.of(profileContext);

      expect(profileRoute, isNotNull);

      // 화면 전환 애니메이션 완료 대기
      for (int i = 0; i < 30; i++) {
        await pumpProfileAsync(tester);

        if (profileRoute?.animation?.status == AnimationStatus.completed) {
          break;
        }
      }

      await tester.pump();

      expect(profileRoute?.animation?.status, AnimationStatus.completed);

      expect(profileRoute?.isCurrent, isTrue);

      expect(profileRoute?.isActive, isTrue);

      expect(profileRoute?.settings.name, '/member/profile');

      expect(observer.topRoute, same(profileRoute));

      expect(observer.isTopPopupRoute, isFalse);

      expect(navigatorKey.currentState!.canPop(), isTrue);

      // 기존 메인피드 제거 금지
      expect(initialRoute.isActive, isTrue);

      expect(originalMainFeedState.mounted, isTrue);

      // 회원정보 정상 표시 대기
      await pumpUntilFound(tester, find.text(expectedPhone));

      expect(find.text('내 정보'), findsOneWidget);

      expect(find.text(expectedName), findsOneWidget);

      expect(find.text('$expectedName 님'), findsOneWidget);

      expect(find.text('기본 회원정보'), findsOneWidget);

      expect(find.text(expectedPhone), findsOneWidget);

      // 다른 계정 정보 노출 금지
      expect(find.text(otherName), findsNothing);

      expect(find.text(otherPhone), findsNothing);

      // 중복 API 요청 금지
      expect(profileRequestCount(), 1);

      expect(tester.takeException(), isNull);

      // 확인 버튼으로 이전 화면 복귀
      final confirmButton = find.widgetWithText(ElevatedButton, '확인');

      await tester.ensureVisible(confirmButton);

      await tester.pump();

      expect(confirmButton.hitTestable(), findsOneWidget);

      await tester.tap(confirmButton);

      // 내 정보 화면 완전 종료 대기
      final remainingProfileFinder = find.byType(
        MemberProfileScreen,
        skipOffstage: false,
      );

      for (int i = 0; i < 50; i++) {
        await pumpProfileAsync(tester);

        if (remainingProfileFinder.evaluate().isEmpty &&
            initialRoute.isCurrent) {
          break;
        }
      }

      await tester.pump();

      expect(remainingProfileFinder, findsNothing);

      // 기존 MainFeed Route 복귀
      expect(observer.topRoute, same(initialRoute));

      expect(initialRoute.isCurrent, isTrue);

      expect(initialRoute.isActive, isTrue);

      expect(observer.isTopPopupRoute, isFalse);

      // 기존 MainFeed State 재생성 금지
      expect(
        tester.state(find.byType(MainFeedScreen)),
        same(originalMainFeedState),
      );

      expect(find.byIcon(Icons.account_circle_outlined), findsOneWidget);

      // 고객 및 관리자 버튼 표시 상태 유지
      expect(
        find.byIcon(Icons.admin_panel_settings),
        isAdmin ? findsOneWidget : findsNothing,
      );

      // 기존 FCM 콜백 유지
      expect(
        NotificationService.onAdminOrderNotificationTap,
        same(originalAdminCallback),
      );

      expect(
        NotificationService.onNotificationTap,
        same(originalOrderCallback),
      );

      expect(NotificationService.onNoticeTap, same(originalNoticeCallback));

      // 기존 장바구니 세션 유지
      expect(cartProvider.canModifyCart, isTrue);

      expect(cartProvider.cartRefreshError, isNull);

      // 화면 종료 후 추가 API 요청 방지
      await tester.pump(const Duration(seconds: 10));

      await pumpProfileAsync(tester);

      expect(profileRequestCount(), 1);

      expect(remainingProfileFinder, findsNothing);

      // 기존 로그인 및 저장 데이터 변경 금지
      final afterPreferences = await profile_test.capturePreferencesSnapshot();

      expect(afterPreferences, equals(beforePreferences));

      expect(tester.takeException(), isNull);

      debugPrint('✅ ${isAdmin ? "관리자" : "고객"} 내 정보 화면 정상 진입');

      debugPrint('✅ 현재 로그인 계정 회원정보 정상 표시');

      debugPrint('✅ 다른 계정 회원정보 노출 없음');

      debugPrint('✅ 내 정보 API 1회 호출 확인');

      debugPrint('✅ 기존 MainFeed Route 및 State 복귀');

      debugPrint('✅ 기존 로그인 및 저장 데이터 유지');

      debugPrint('✅ 기존 장바구니 및 FCM 콜백 유지');

      debugPrint('✅ 화면 종료 후 추가 API 요청 없음');
    });
  }

  // ==========================================
  // 153-15-6-4-4-11-6-4-7-4-1단계:
  // 기존 CartProvider를 이용한 테스트 품목 등록
  //
  // 동일 상품의 서로 다른 구매 옵션 구분
  // 실제 장바구니 등록 및 저장 기능 사용
  // ==========================================

  Future<void> prepareCartProductFixtures(CartProvider cartProvider) async {
    // 테스트 환경 및 장바구니 상태 확인
    expect(useCartProductFixtures, isTrue);
    expect(cartProvider.canModifyCart, isTrue);
    expect(cartProvider.items, isEmpty);
    expect(cartProvider.cartRefreshError, isNull);

    // 실제 상품 모델 변환
    final meatProduct = Banchan.fromJson(cartProductFixtures[0]);

    final kimchiProduct = Banchan.fromJson(cartProductFixtures[1]);

    // 실제 구매 옵션 모델 변환
    final meatSmallOption = ProductOption.fromJson(cartOptionFixtures[0]);

    final meatLargeOption = ProductOption.fromJson(cartOptionFixtures[1]);

    final kimchiOption = ProductOption.fromJson(cartOptionFixtures[2]);

    // 상품 및 구매 옵션 연결 확인
    expect(meatProduct.id, meatProductId);
    expect(kimchiProduct.id, kimchiProductId);

    expect(meatSmallOption.productId, meatProduct.id);

    expect(meatLargeOption.productId, meatProduct.id);

    expect(kimchiOption.productId, kimchiProduct.id);

    // 고기장조림 5,000원 옵션 2개 담기
    final meatSmallResult = cartProvider.addPurchaseOption(
      banchan: meatProduct,
      option: meatSmallOption,
      quantity: 2,
    );

    expect(meatSmallResult, isNull);

    // 고기장조림 10,000원 옵션 1개 담기
    final meatLargeResult = cartProvider.addPurchaseOption(
      banchan: meatProduct,
      option: meatLargeOption,
      quantity: 1,
    );

    expect(meatLargeResult, isNull);

    // 배추김치 5,000원 옵션 3개 담기
    final kimchiResult = cartProvider.addPurchaseOption(
      banchan: kimchiProduct,
      option: kimchiOption,
      quantity: 3,
    );

    expect(kimchiResult, isNull);

    // 실제 장바구니 저장 완료 대기
    await cartProvider.waitForCartSave(storageKey: 'cart_member_$testMemberId');

    // 장바구니 품목 수 확인
    expect(cartProvider.items.length, 3);

    // 전체 구매 수량 확인
    final totalQuantity = cartProvider.items.fold<int>(
      0,
      (sum, item) => sum + item.quantity,
    );

    expect(totalQuantity, 6);

    // 전체 상품금액 확인
    expect(cartProvider.totalPrice, 35000);

    // 구매 옵션별 고유 식별값 확인
    final itemKeys = cartProvider.items.map((item) => item.itemKey).toSet();

    expect(
      itemKeys,
      equals({
        '$meatProductId:$meatSmallOptionId',
        '$meatProductId:$meatLargeOptionId',
        '$kimchiProductId:$kimchiOptionId',
      }),
    );

    // 모든 품목의 구매 옵션 유효성 확인
    for (final item in cartProvider.items) {
      expect(item.hasValidPurchaseOption, isTrue);
      expect(item.isVisible, isTrue);
      expect(item.isSaleEnabled, isTrue);

      debugPrint(
        '✅ 테스트 장바구니 등록: '
        '${item.banchan.name} / '
        '${item.unitPrice}원 / '
        '${item.netWeight} / '
        '${item.quantity}개',
      );
    }

    expect(cartProvider.canModifyCart, isTrue);
    expect(cartProvider.hasPendingCartChanges, isFalse);

    debugPrint('✅ 테스트 장바구니 3개 품목 등록 완료');
    debugPrint('✅ 전체 구매 수량 6개 확인');
    debugPrint('✅ 상품금액 합계 35000원 확인');
    debugPrint('✅ 구매 옵션별 고유 식별값 확인');
    debugPrint('✅ 회원별 장바구니 저장 완료');
  }

  // ==========================================
  // 153-15-6-4-4-11-6-4-7-4-2단계:
  // 구매 옵션별 요청사항 입력 및 저장 검증
  //
  // 기존 CartProvider 저장 기능 재사용
  // 메모리 및 SharedPreferences 데이터 비교
  // ==========================================

  Future<String> prepareCartItemMemosAndVerifyStorage(
    CartProvider cartProvider,
  ) async {
    expect(cartProvider.items.length, 3);
    expect(cartProvider.canModifyCart, isTrue);

    // 구매 옵션별 개별 요청사항
    final expectedMemos = <String, String>{
      '$meatProductId:$meatSmallOptionId': '국물 조금만 넣어주세요.',
      '$meatProductId:$meatLargeOptionId': '고기 위주로 담아주세요.',
      '$kimchiProductId:$kimchiOptionId': '봉투 포장 부탁드려요.',
    };

    // 기존 CartProvider 요청사항 수정 기능 사용
    for (final entry in expectedMemos.entries) {
      final result = await cartProvider.updateItemMemo(
        itemKey: entry.key,
        itemMemo: entry.value,
      );

      expect(result, isNull);

      debugPrint('✅ 개별 요청사항 입력 완료: ${entry.key}');
    }

    // 현재 회원의 장바구니 저장 키
    final storageKey = 'cart_member_$testMemberId';

    // 모든 저장 작업 완료 대기
    await cartProvider.waitForCartSave(storageKey: storageKey);

    // 메모리상의 개별 요청사항 검증
    for (final item in cartProvider.items) {
      expect(item.itemMemo, expectedMemos[item.itemKey]);
    }

    expect(cartProvider.items.length, 3);
    expect(cartProvider.totalPrice, 35000);

    expect(
      cartProvider.items.fold<int>(0, (sum, item) => sum + item.quantity),
      6,
    );

    debugPrint('✅ 메모리 개별 요청사항 3건 확인');

    // SharedPreferences 실제 저장 데이터 조회
    final prefs = await SharedPreferences.getInstance();

    await prefs.reload();

    final savedCartJson = prefs.getString(storageKey);

    expect(savedCartJson, isNotNull);
    expect(savedCartJson, isNotEmpty);

    // 저장 데이터 JSON 변환
    final decoded = jsonDecode(savedCartJson!);

    expect(decoded, isA<List<dynamic>>());

    final savedItems = (decoded as List<dynamic>)
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();

    expect(savedItems.length, 3);

    // 상품 ID 및 구매 옵션 ID 기준 저장 데이터 구성
    final savedItemsByKey = <String, Map<String, dynamic>>{
      for (final item in savedItems)
        '${item['productId']}:${item['optionId']}': item,
    };

    // 중복 저장 여부 확인
    expect(savedItemsByKey.length, 3);

    expect(savedItemsByKey.keys.toSet(), equals(expectedMemos.keys.toSet()));

    // 메모리 데이터와 실제 저장 데이터 비교
    for (final item in cartProvider.items) {
      final savedItem = savedItemsByKey[item.itemKey];

      expect(savedItem, isNotNull);

      expect(
        savedItem,
        equals(<String, dynamic>{
          'productId': item.productId,
          'productName': item.banchan.name,
          'optionId': item.optionId,
          'quantity': item.quantity,
          'regularPrice': item.unitPrice,
          'netWeight': item.netWeight,
          'itemMemo': expectedMemos[item.itemKey],
        }),
      );

      debugPrint('✅ 저장 품목 데이터 일치: ${item.itemKey}');
    }

    // 저장된 전체 수량 확인
    final savedTotalQuantity = savedItems.fold<int>(
      0,
      (sum, item) => sum + (item['quantity'] as int),
    );

    expect(savedTotalQuantity, 6);

    // 저장된 전체 상품금액 확인
    final savedTotalPrice = savedItems.fold<int>(
      0,
      (sum, item) =>
          sum + (item['regularPrice'] as int) * (item['quantity'] as int),
    );

    expect(savedTotalPrice, 35000);

    // 기존 장바구니 변경 안내 상태 확인
    expect(cartProvider.hasPendingCartChanges, isFalse);
    expect(cartProvider.cartRefreshError, isNull);
    expect(cartProvider.canModifyCart, isTrue);

    debugPrint('✅ 회원별 장바구니 저장 키 확인');
    debugPrint('✅ 저장된 구매 옵션 3개 확인');
    debugPrint('✅ 저장된 전체 수량 6개 확인');
    debugPrint('✅ 저장된 상품금액 35000원 확인');
    debugPrint('✅ 저장된 개별 요청사항 3건 확인');
    debugPrint('✅ 메모리 및 저장 데이터 완전 일치');

    // 내 정보 화면 진입 전 원본 저장 데이터 반환
    // 이후 화면 진입 및 복귀 시 동일 데이터 비교
    return savedCartJson;
  }

  // ====================================================
  // 153-15-6-4-4-11-6-4-6-2단계:
  // 내 정보 화면 진입 및 기존 선택 탭 보호
  //
  // 기존 IndexedStack State 유지
  // 기존 선택 탭 유지
  // 기존 MainFeed Route 유지
  // 로그인 및 장바구니 세션 유지
  // ====================================================

  Future<void> expectProfilePreservesSelectedTab(
    WidgetTester tester, {
    required String tabName,
  }) async {
    await runPersonalSettingsTest(tester, (navigatorKey, cartProvider) async {
      final observer = NotificationNavigationObserver.instance;

      final initialRoute = observer.topRoute;

      expect(initialRoute, isNotNull);
      expect(initialRoute!.isCurrent, isTrue);

      final originalMainFeedState = tester.state(find.byType(MainFeedScreen));

      // 실제 하단 메뉴 탐색
      final bottomNavigationFinder = find.byType(BottomNavigationBar);

      expect(bottomNavigationFinder, findsOneWidget);

      final tabFinder = find.descendant(
        of: bottomNavigationFinder,
        matching: find.text(tabName),
      );

      expect(tabFinder, findsOneWidget);

      // ==========================================
      // 1. 실제 하단 메뉴 선택
      // ==========================================

      await tester.tap(tabFinder);

      await tester.pumpAndSettle();

      final selectedNavigation = tester.widget<BottomNavigationBar>(
        bottomNavigationFinder,
      );

      final selectedIndex = selectedNavigation.currentIndex;

      expect(selectedNavigation.items[selectedIndex].label, tabName);

      // 기존 IndexedStack 탐색
      final indexedStackFinder = find.descendant(
        of: find.byType(MainFeedScreen),
        matching: find.byType(IndexedStack),
      );

      expect(indexedStackFinder, findsOneWidget);

      final originalIndexedStack = tester.widget<IndexedStack>(
        indexedStackFinder,
      );

      final originalStackElement = tester.element(indexedStackFinder);

      final originalStackIndex = originalIndexedStack.index;

      expect(originalStackIndex, selectedIndex);

      // 153-15-6-4-4-11-6-4-6-2-2단계:
      // IndexedStack 내부 래퍼 구조와 무관하게
      // 실제 선택된 탭의 Widget 및 Element 탐색

      expect(originalIndexedStack.children.length, greaterThan(selectedIndex));

      final originalSelectedTabWidget =
          originalIndexedStack.children[selectedIndex];

      final originalSelectedTabFinder = find.descendant(
        of: indexedStackFinder,
        matching: find.byWidget(originalSelectedTabWidget, skipOffstage: false),
        skipOffstage: false,
      );

      expect(originalSelectedTabFinder, findsOneWidget);

      final originalSelectedTabElement = tester.element(
        originalSelectedTabFinder,
      );

      expect(originalSelectedTabElement.mounted, isTrue);

      debugPrint(
        '✅ 기존 선택 탭 Widget 확인: '
        '${originalSelectedTabWidget.runtimeType}',
      );

      expect(observer.topRoute, same(initialRoute));

      expect(cartProvider.canModifyCart, isTrue);

      final beforePreferences = await profile_test.capturePreferencesSnapshot();

      int profileRequestCount() {
        return requestedPaths.where((path) => path == '/api/members/me').length;
      }

      expect(profileRequestCount(), 0);

      debugPrint('✅ $tabName 탭 정상 선택');

      // ==========================================
      // 2. 개인 설정에서 내 정보 화면 진입
      // ==========================================

      await tester.tap(find.byIcon(Icons.account_circle_outlined));

      await tester.pumpAndSettle();

      expect(observer.isTopPopupRoute, isTrue);

      await tester.tap(find.text('내 정보'));

      await tester.pump();

      await pumpUntilFound(tester, find.text('010-0000-0002'));

      expect(find.byType(MemberProfileScreen), findsOneWidget);

      final profileRoute = ModalRoute.of(
        tester.element(find.byType(MemberProfileScreen)),
      );

      expect(profileRoute, isNotNull);

      for (int i = 0; i < 30; i++) {
        await pumpProfileAsync(tester);

        if (profileRoute?.animation?.status == AnimationStatus.completed) {
          break;
        }
      }

      await tester.pump();

      expect(profileRoute?.animation?.status, AnimationStatus.completed);

      expect(observer.topRoute, same(profileRoute));

      expect(profileRoute?.settings.name, '/member/profile');

      expect(profileRequestCount(), 1);

      expect(initialRoute.isActive, isTrue);

      expect(originalMainFeedState.mounted, isTrue);

      // 내 정보 화면 표시 중에도 기존 탭 유지
      expect(originalStackElement.mounted, isTrue);

      expect(originalSelectedTabElement.mounted, isTrue);

      debugPrint('✅ 내 정보 화면 표시 중 기존 $tabName 탭 유지');

      // ==========================================
      // 3. 내 정보 화면 종료
      // ==========================================

      final confirmButton = find.widgetWithText(ElevatedButton, '확인');

      await tester.ensureVisible(confirmButton);

      await tester.pump();

      await tester.tap(confirmButton);

      final allProfileScreens = find.byType(
        MemberProfileScreen,
        skipOffstage: false,
      );

      for (int i = 0; i < 50; i++) {
        await pumpProfileAsync(tester);

        if (allProfileScreens.evaluate().isEmpty && initialRoute.isCurrent) {
          break;
        }
      }

      await tester.pump();

      expect(allProfileScreens, findsNothing);

      expect(profileRoute?.isActive, isFalse);

      expect(observer.topRoute, same(initialRoute));

      expect(initialRoute.isCurrent, isTrue);

      // ==========================================
      // 4. 기존 선택 탭 및 화면 유지 확인
      // ==========================================

      final restoredNavigation = tester.widget<BottomNavigationBar>(
        bottomNavigationFinder,
      );

      expect(restoredNavigation.currentIndex, selectedIndex);

      expect(restoredNavigation.items[selectedIndex].label, tabName);

      final restoredIndexedStack = tester.widget<IndexedStack>(
        indexedStackFinder,
      );

      expect(restoredIndexedStack.index, originalStackIndex);

      final restoredStackElement = tester.element(indexedStackFinder);

      expect(restoredStackElement, same(originalStackElement));

      // 153-15-6-4-4-11-6-4-6-2-2단계:
      // 복귀 후 실제 선택된 탭의 Element 재탐색

      expect(restoredIndexedStack.children.length, greaterThan(selectedIndex));

      final restoredSelectedTabWidget =
          restoredIndexedStack.children[selectedIndex];

      final restoredSelectedTabFinder = find.descendant(
        of: indexedStackFinder,
        matching: find.byWidget(restoredSelectedTabWidget, skipOffstage: false),
        skipOffstage: false,
      );

      expect(restoredSelectedTabFinder, findsOneWidget);

      final restoredSelectedTabElement = tester.element(
        restoredSelectedTabFinder,
      );

      // 기존 선택 탭 Element 재사용 확인
      expect(restoredSelectedTabElement, same(originalSelectedTabElement));

      expect(restoredSelectedTabElement.mounted, isTrue);

      expect(
        tester.state(find.byType(MainFeedScreen)),
        same(originalMainFeedState),
      );

      // ==========================================
      // 5. 기존 로그인 및 장바구니 세션 보호
      // ==========================================

      final restoredCartProvider = tester
          .element(find.byType(MainFeedScreen))
          .read<CartProvider>();

      expect(restoredCartProvider, same(cartProvider));

      expect(cartProvider.canModifyCart, isTrue);

      expect(cartProvider.cartRefreshError, isNull);

      await tester.pump(const Duration(seconds: 3));

      await pumpProfileAsync(tester);

      expect(profileRequestCount(), 1);

      expect(allProfileScreens, findsNothing);

      expect(
        tester.widget<BottomNavigationBar>(bottomNavigationFinder).currentIndex,
        selectedIndex,
      );

      final afterPreferences = await profile_test.capturePreferencesSnapshot();

      expect(afterPreferences, equals(beforePreferences));

      expect(tester.takeException(), isNull);

      debugPrint('✅ 기존 $tabName 탭 정상 복귀');

      debugPrint('✅ 기존 선택 탭 Index 유지');

      debugPrint('✅ 기존 IndexedStack Element 유지');

      debugPrint('✅ 기존 선택 탭 Element 유지');

      debugPrint('✅ 기존 MainFeed State 유지');

      debugPrint('✅ 기존 CartProvider 유지');

      debugPrint('✅ 기존 로그인 및 저장 데이터 유지');

      debugPrint('✅ 내 정보 API 1회 호출 확인');
    });
  }

  // ====================================================
  // A. 개인 설정 메뉴 기본 표시 검증
  // ====================================================

  group('MainFeedScreen 개인 설정 메뉴 기본 검증', () {
    testWidgets('01 고객 개인 설정 메뉴 정상 표시', (tester) async {
      await runPersonalSettingsTest(tester, (navigatorKey, cartProvider) async {
        final observer = NotificationNavigationObserver.instance;

        final initialRoute = observer.topRoute;

        expect(initialRoute, isNotNull);

        final originalMainFeedState = tester.state(find.byType(MainFeedScreen));

        // 일반 고객에게 관리자센터 버튼 미표시
        expect(find.byIcon(Icons.admin_panel_settings), findsNothing);

        // 개인 설정 아이콘 확인
        final settingsButton = find.byIcon(Icons.account_circle_outlined);

        expect(settingsButton, findsOneWidget);

        // 내 정보 메뉴 선택 전에는 API 호출 금지
        expect(
          requestedPaths.where((path) => path == '/api/members/me'),
          isEmpty,
        );

        // 실제 개인 설정 메뉴 열기
        await tester.tap(settingsButton);

        await tester.pumpAndSettle();

        expect(observer.isTopPopupRoute, isTrue);

        expect(find.text('개인 설정'), findsOneWidget);

        expect(find.text('내 정보'), findsOneWidget);

        expect(find.text('로그아웃'), findsOneWidget);

        // 미구현 메뉴 표시 금지
        expect(find.text('비밀번호 변경'), findsNothing);

        // 메뉴 표시만으로 회원정보 조회 금지
        expect(
          requestedPaths.where((path) => path == '/api/members/me'),
          isEmpty,
        );

        // 기존 MainFeed Route 유지
        expect(initialRoute!.isActive, isTrue);

        expect(originalMainFeedState.mounted, isTrue);

        // 메뉴 선택 없이 팝업 종료
        navigatorKey.currentState!.pop();

        await tester.pumpAndSettle();

        expect(observer.topRoute, same(initialRoute));

        expect(initialRoute.isCurrent, isTrue);

        expect(find.text('내 정보'), findsNothing);

        expect(
          tester.state(find.byType(MainFeedScreen)),
          same(originalMainFeedState),
        );

        // 기존 장바구니 세션 유지
        expect(cartProvider.canModifyCart, isTrue);

        expect(cartProvider.cartRefreshError, isNull);

        // 기존 로그인 세션 유지
        final prefs = await SharedPreferences.getInstance();

        await prefs.reload();

        expect(prefs.getString('member_id'), testMemberId);

        expect(prefs.getString('member_role'), 'CUSTOMER');

        expect(prefs.getString('jwt_token'), testToken);

        expect(tester.takeException(), isNull);

        debugPrint('✅ 고객 개인 설정 메뉴 정상 표시');

        debugPrint('✅ 메뉴 종료 후 기존 MainFeed 유지');

        debugPrint('✅ 기존 로그인 및 장바구니 세션 유지');

        debugPrint('✅ 불필요한 내 정보 API 호출 없음');
      });
    });
    // ====================================================
    // 153-15-6-4-4-11-6-4-4단계:
    // 관리자 개인 설정 메뉴 표시 및 기존 기능 보호
    // ====================================================

    testWidgets('02 관리자 개인 설정 메뉴 정상 표시', (tester) async {
      // 관리자 로그인 세션으로 변경
      configureTestSession(isAdmin: true);

      await runPersonalSettingsTest(tester, (navigatorKey, cartProvider) async {
        final observer = NotificationNavigationObserver.instance;

        final initialRoute = observer.topRoute;

        expect(initialRoute, isNotNull);

        final originalMainFeedState = tester.state(find.byType(MainFeedScreen));

        // 기존 관리자센터 버튼 표시 확인
        final adminButton = find.byIcon(Icons.admin_panel_settings);

        expect(adminButton, findsOneWidget);

        // 기존 FCM 콜백 보관
        final originalAdminCallback =
            NotificationService.onAdminOrderNotificationTap;

        final originalOrderCallback = NotificationService.onNotificationTap;

        final originalNoticeCallback = NotificationService.onNoticeTap;

        expect(originalAdminCallback, isNotNull);
        expect(originalOrderCallback, isNotNull);
        expect(originalNoticeCallback, isNotNull);

        // 개인 설정 아이콘 표시 확인
        final settingsButton = find.byIcon(Icons.account_circle_outlined);

        expect(settingsButton, findsOneWidget);

        // 내 정보 API 최초 호출 여부 확인
        expect(
          requestedPaths.where((path) => path == '/api/members/me'),
          isEmpty,
        );

        // 실제 개인 설정 메뉴 열기
        await tester.tap(settingsButton);

        await tester.pumpAndSettle();

        expect(observer.isTopPopupRoute, isTrue);

        expect(find.text('개인 설정'), findsOneWidget);

        expect(find.text('내 정보'), findsOneWidget);

        expect(find.text('로그아웃'), findsOneWidget);

        // 미구현 메뉴 표시 금지
        expect(find.text('비밀번호 변경'), findsNothing);

        // 메뉴 표시만으로 내 정보 조회 금지
        expect(
          requestedPaths.where((path) => path == '/api/members/me'),
          isEmpty,
        );

        // 기존 MainFeed 유지
        expect(initialRoute!.isActive, isTrue);

        expect(originalMainFeedState.mounted, isTrue);

        // 메뉴 선택 없이 종료
        navigatorKey.currentState!.pop();

        await tester.pumpAndSettle();

        // 기존 Route 및 State 복귀
        expect(observer.topRoute, same(initialRoute));

        expect(initialRoute.isCurrent, isTrue);

        expect(
          tester.state(find.byType(MainFeedScreen)),
          same(originalMainFeedState),
        );

        expect(find.text('내 정보'), findsNothing);

        // 기존 관리자센터 버튼 유지
        expect(adminButton, findsOneWidget);

        expect(adminButton.hitTestable(), findsOneWidget);

        // 기존 관리자 FCM 콜백 유지
        expect(
          NotificationService.onAdminOrderNotificationTap,
          same(originalAdminCallback),
        );

        // 기존 고객용 주문 및 공지 FCM 콜백 유지
        expect(
          NotificationService.onNotificationTap,
          same(originalOrderCallback),
        );

        expect(NotificationService.onNoticeTap, same(originalNoticeCallback));

        // 기존 장바구니 세션 유지
        expect(cartProvider.canModifyCart, isTrue);

        expect(cartProvider.cartRefreshError, isNull);

        // 기존 관리자 로그인 세션 유지
        final prefs = await SharedPreferences.getInstance();

        await prefs.reload();

        expect(prefs.getString('member_id'), testMemberId);

        expect(prefs.getString('member_name'), testMemberName);

        expect(prefs.getString('member_role'), 'ADMIN');

        expect(prefs.getString('jwt_token'), testToken);

        // 메뉴 종료 후에도 불필요한 조회 금지
        expect(
          requestedPaths.where((path) => path == '/api/members/me'),
          isEmpty,
        );

        expect(tester.takeException(), isNull);

        debugPrint('✅ 관리자 개인 설정 메뉴 정상 표시');

        debugPrint('✅ 기존 관리자센터 버튼 유지');

        debugPrint('✅ 기존 관리자 및 고객용 FCM 콜백 유지');

        debugPrint('✅ 기존 MainFeed Route 및 State 유지');

        debugPrint('✅ 관리자 로그인 및 장바구니 세션 유지');

        debugPrint('✅ 불필요한 내 정보 API 호출 없음');
      });
    });
  });
  // ====================================================
  // B. 실제 개인 설정 메뉴 내 정보 화면 이동 검증
  // ====================================================

  group('MainFeedScreen 내 정보 화면 연결 검증', () {
    testWidgets('03 고객 내 정보 화면 진입 및 복귀 보호', (tester) async {
      await expectPersonalProfileNavigation(tester);
    });

    testWidgets('04 관리자 내 정보 화면 진입 및 복귀 보호', (tester) async {
      await expectPersonalProfileNavigation(tester, isAdmin: true);
    });
  });

  // ====================================================
  // C. 내 정보 화면 중복 생성 및 반복 진입 보호
  // ====================================================

  group('MainFeedScreen 내 정보 화면 중복 진입 보호', () {
    // ==================================================
    // 153-15-6-4-4-11-6-4-6-1단계:
    // 내 정보 화면 중복 생성 방지 및 반복 진입 검증
    // ==================================================

    testWidgets('05 내 정보 화면 중복 생성 방지 및 반복 진입', (tester) async {
      await runPersonalSettingsTest(tester, (navigatorKey, cartProvider) async {
        final observer = NotificationNavigationObserver.instance;

        final initialRoute = observer.topRoute;

        expect(initialRoute, isNotNull);
        expect(initialRoute!.isCurrent, isTrue);

        final originalMainFeedState = tester.state(find.byType(MainFeedScreen));

        final beforePreferences = await profile_test
            .capturePreferencesSnapshot();

        // 내 정보 API 호출 횟수
        int profileRequestCount() {
          return requestedPaths
              .where((path) => path == '/api/members/me')
              .length;
        }

        // 숨겨진 화면까지 포함한 내 정보 위젯
        final allProfileScreens = find.byType(
          MemberProfileScreen,
          skipOffstage: false,
        );

        expect(profileRequestCount(), 0);

        expect(allProfileScreens, findsNothing);

        Route<dynamic>? previousProfileRoute;

        // ==========================================
        // 내 정보 화면 총 3회 반복 진입
        // ==========================================

        for (int attempt = 1; attempt <= 3; attempt++) {
          // 기존 메인피드 최상단 확인
          expect(observer.topRoute, same(initialRoute));

          expect(initialRoute.isCurrent, isTrue);

          expect(allProfileScreens, findsNothing);

          // 실제 개인 설정 메뉴 열기
          await tester.tap(find.byIcon(Icons.account_circle_outlined));

          await tester.pumpAndSettle();

          expect(observer.isTopPopupRoute, isTrue);

          final profileMenu = find.text('내 정보');

          expect(profileMenu, findsOneWidget);

          // 동일 메뉴 위치에 연속 탭 입력
          final menuPosition = tester.getCenter(profileMenu);

          await tester.tapAt(menuPosition);

          await tester.tapAt(menuPosition);

          await tester.tapAt(menuPosition);

          await tester.pump();

          // 정상 회원정보 표시 대기
          await pumpUntilFound(tester, find.text('010-0000-0002'));

          // 화면 전환 완료 대기
          final profileContext = tester.element(
            find.byType(MemberProfileScreen),
          );

          final profileRoute = ModalRoute.of(profileContext);

          expect(profileRoute, isNotNull);

          for (int i = 0; i < 30; i++) {
            await pumpProfileAsync(tester);

            if (profileRoute?.animation?.status == AnimationStatus.completed) {
              break;
            }
          }

          await tester.pump();

          expect(profileRoute?.animation?.status, AnimationStatus.completed);

          // 내 정보 화면 하나만 생성되어야 함
          expect(find.byType(MemberProfileScreen), findsOneWidget);

          expect(allProfileScreens, findsOneWidget);

          expect(profileRoute?.settings.name, '/member/profile');

          expect(observer.topRoute, same(profileRoute));

          expect(profileRoute?.isCurrent, isTrue);

          // 이전에 종료된 Route 재사용 금지
          if (previousProfileRoute != null) {
            expect(profileRoute, isNot(same(previousProfileRoute)));

            expect(previousProfileRoute.isActive, isFalse);
          }

          // 진입할 때마다 API 정확히 1회 호출
          expect(profileRequestCount(), attempt);

          // 현재 로그인 계정 정보 확인
          expect(find.text('테스트손님'), findsOneWidget);

          expect(find.text('010-0000-0002'), findsOneWidget);

          expect(find.text('테스트관리자'), findsNothing);

          // 기존 메인피드 유지
          expect(initialRoute.isActive, isTrue);

          expect(originalMainFeedState.mounted, isTrue);

          // 내 정보 화면 State 보관
          final profileState = tester.state(find.byType(MemberProfileScreen));

          expect(profileState.mounted, isTrue);

          // 지연된 중복 화면 생성 여부 확인
          await tester.pump(const Duration(seconds: 3));

          await pumpProfileAsync(tester);

          expect(allProfileScreens, findsOneWidget);

          expect(observer.topRoute, same(profileRoute));

          expect(profileRequestCount(), attempt);

          expect(
            tester.state(find.byType(MemberProfileScreen)),
            same(profileState),
          );

          debugPrint('✅ $attempt회차 내 정보 화면 1개 생성 확인');

          // ========================================
          // 내 정보 화면 정상 종료
          // ========================================

          final confirmButton = find.widgetWithText(ElevatedButton, '확인');

          await tester.ensureVisible(confirmButton);

          await tester.pump();

          await tester.tap(confirmButton);

          // 화면 완전 종료 대기
          for (int i = 0; i < 50; i++) {
            await pumpProfileAsync(tester);

            if (allProfileScreens.evaluate().isEmpty &&
                initialRoute.isCurrent) {
              break;
            }
          }

          await tester.pump();

          expect(allProfileScreens, findsNothing);

          expect(profileRoute?.isActive, isFalse);

          expect(profileState.mounted, isFalse);

          // 기존 MainFeed 복귀
          expect(observer.topRoute, same(initialRoute));

          expect(initialRoute.isCurrent, isTrue);

          expect(
            tester.state(find.byType(MainFeedScreen)),
            same(originalMainFeedState),
          );

          // 장바구니 세션 유지
          expect(cartProvider.canModifyCart, isTrue);

          expect(cartProvider.cartRefreshError, isNull);

          // 화면 종료 후 지연된 중복 이동 금지
          await tester.pump(const Duration(seconds: 3));

          await pumpProfileAsync(tester);

          expect(allProfileScreens, findsNothing);

          expect(profileRequestCount(), attempt);

          expect(observer.topRoute, same(initialRoute));

          expect(tester.takeException(), isNull);

          previousProfileRoute = profileRoute;

          debugPrint('✅ $attempt회차 내 정보 화면 정상 종료');

          debugPrint('✅ $attempt회차 기존 MainFeed 복귀 확인');
        }

        // ==========================================
        // 반복 진입 최종 검증
        // ==========================================

        expect(profileRequestCount(), 3);

        expect(allProfileScreens, findsNothing);

        expect(observer.topRoute, same(initialRoute));

        expect(
          tester.state(find.byType(MainFeedScreen)),
          same(originalMainFeedState),
        );

        // 기존 로그인 및 저장 데이터 변경 금지
        final afterPreferences = await profile_test
            .capturePreferencesSnapshot();

        expect(afterPreferences, equals(beforePreferences));

        expect(tester.takeException(), isNull);

        debugPrint('✅ 내 정보 화면 3회 반복 진입 성공');

        debugPrint('✅ 연속 탭 화면 중복 생성 없음');

        debugPrint('✅ 내 정보 API 총 3회 호출 확인');

        debugPrint('✅ 종료된 내 정보 State 정상 해제');

        debugPrint('✅ 기존 MainFeed State 유지');

        debugPrint('✅ 기존 로그인 및 저장 데이터 유지');
      });
    });
  });

  // ====================================================
  // D. 내 정보 화면 기존 선택 탭 보호
  // ====================================================

  group('MainFeedScreen 내 정보 기존 선택 탭 보호', () {
    testWidgets('06 카테고리 탭 내 정보 진입 및 복귀 보호', (tester) async {
      await expectProfilePreservesSelectedTab(tester, tabName: '카테고리');
    });

    testWidgets('07 장바구니 탭 내 정보 진입 및 복귀 보호', (tester) async {
      await expectProfilePreservesSelectedTab(tester, tabName: '장바구니');
    });

    testWidgets('08 주문내역 탭 내 정보 진입 및 복귀 보호', (tester) async {
      await expectProfilePreservesSelectedTab(tester, tabName: '주문내역');
    });
  });

  // ==========================================
  // 153-15-6-4-4-11-6-4-7-5-1단계:
  // 내 정보 화면 진입 시 실제 장바구니 데이터 보호
  //
  // 동일 상품의 서로 다른 구매 옵션
  // 구매 수량, 가격, 내용량, 개별 요청사항
  // 회원별 SharedPreferences 저장 데이터 보호
  // ==========================================

  group('MainFeedScreen 내 정보 장바구니 데이터 보호', () {
    testWidgets('09 실제 장바구니 품목 및 개별 요청사항 보호', (tester) async {
      // 이번 테스트에서만 상품 및 구매 옵션 활성화
      useCartProductFixtures = true;

      await runPersonalSettingsTest(tester, (navigatorKey, cartProvider) async {
        final observer = NotificationNavigationObserver.instance;

        final initialRoute = observer.topRoute;

        expect(initialRoute, isNotNull);
        expect(initialRoute!.isCurrent, isTrue);

        final originalMainFeedState = tester.state(find.byType(MainFeedScreen));

        // ------------------------------------------
        // 1. 실제 CartProvider를 통한 품목 등록
        // ------------------------------------------

        await prepareCartProductFixtures(cartProvider);

        await tester.pumpAndSettle();

        // ------------------------------------------
        // 2. 개별 요청사항 입력 및 저장 검증
        // ------------------------------------------

        final originalSavedCartJson =
            await prepareCartItemMemosAndVerifyStorage(cartProvider);

        await tester.pumpAndSettle();

        // 장바구니 메모리 데이터 복사
        List<Map<String, dynamic>> captureCartItems() {
          return cartProvider.items.map((item) {
            return <String, dynamic>{
              'itemKey': item.itemKey,
              'productId': item.productId,
              'productName': item.banchan.name,
              'optionId': item.optionId,
              'quantity': item.quantity,
              'unitPrice': item.unitPrice,
              'netWeight': item.netWeight,
              'itemMemo': item.itemMemo,
              'subtotal': item.subtotal,
              'isVisible': item.isVisible,
              'isSaleEnabled': item.isSaleEnabled,
              'hasValidPurchaseOption': item.hasValidPurchaseOption,
            };
          }).toList();
        }

        final originalCartItems = captureCartItems();

        expect(originalCartItems.length, 3);
        expect(cartProvider.totalPrice, 35000);

        // ------------------------------------------
        // 3. 기존 장바구니 탭 이동
        // ------------------------------------------

        final bottomNavigationFinder = find.byType(BottomNavigationBar);

        final cartTabFinder = find.descendant(
          of: bottomNavigationFinder,
          matching: find.text('장바구니'),
        );

        expect(cartTabFinder, findsOneWidget);

        await tester.tap(cartTabFinder);
        await tester.pumpAndSettle();

        final selectedNavigation = tester.widget<BottomNavigationBar>(
          bottomNavigationFinder,
        );

        final selectedIndex = selectedNavigation.currentIndex;

        expect(selectedNavigation.items[selectedIndex].label, '장바구니');

        // 최신 상품 및 구매 옵션 조회 확인
        expect(
          requestedPaths.where((path) => path == '/api/products/options/cart'),
          isNotEmpty,
        );

        expect(cartProvider.cartRefreshError, isNull);
        expect(cartProvider.hasPendingCartChanges, isFalse);
        expect(cartProvider.canModifyCart, isTrue);

        expect(captureCartItems(), equals(originalCartItems));

        debugPrint('✅ 장바구니 탭 정상 진입');
        debugPrint('✅ 최신 구매 옵션 조회 확인');
        debugPrint('✅ 상품 갱신 후 기존 품목 유지');

        // ------------------------------------------
        // 4. 내 정보 진입 전 저장 데이터 확인
        // ------------------------------------------

        final storageKey = 'cart_member_$testMemberId';

        final prefs = await SharedPreferences.getInstance();

        await prefs.reload();

        expect(prefs.getString(storageKey), originalSavedCartJson);

        final beforePreferences = await profile_test
            .capturePreferencesSnapshot();

        int profileRequestCount() {
          return requestedPaths
              .where((path) => path == '/api/members/me')
              .length;
        }

        expect(profileRequestCount(), 0);

        // ------------------------------------------
        // 5. 개인 설정 → 내 정보 화면 이동
        // ------------------------------------------

        await tester.tap(find.byIcon(Icons.account_circle_outlined));

        await tester.pumpAndSettle();

        expect(observer.isTopPopupRoute, isTrue);

        await tester.tap(find.text('내 정보'));
        await tester.pump();

        await pumpUntilFound(tester, find.text('010-0000-0002'));

        expect(find.byType(MemberProfileScreen), findsOneWidget);

        final profileRoute = ModalRoute.of(
          tester.element(find.byType(MemberProfileScreen)),
        );

        expect(profileRoute, isNotNull);

        // 화면 전환 애니메이션 완료 대기
        for (int i = 0; i < 30; i++) {
          await pumpProfileAsync(tester);

          if (profileRoute?.animation?.status == AnimationStatus.completed) {
            break;
          }
        }

        await tester.pump();

        expect(profileRoute?.animation?.status, AnimationStatus.completed);

        expect(profileRoute?.settings.name, '/member/profile');

        expect(observer.topRoute, same(profileRoute));

        expect(profileRequestCount(), 1);
        expect(initialRoute.isActive, isTrue);
        expect(originalMainFeedState.mounted, isTrue);

        // ------------------------------------------
        // 6. 내 정보 화면 표시 중 장바구니 보호
        // ------------------------------------------

        expect(cartProvider.items.length, 3);

        expect(captureCartItems(), equals(originalCartItems));

        expect(cartProvider.totalPrice, 35000);
        expect(cartProvider.canModifyCart, isTrue);
        expect(cartProvider.cartRefreshError, isNull);
        expect(cartProvider.hasPendingCartChanges, isFalse);

        await prefs.reload();

        expect(prefs.getString(storageKey), originalSavedCartJson);

        final duringPreferences = await profile_test
            .capturePreferencesSnapshot();

        expect(duringPreferences, equals(beforePreferences));

        debugPrint('✅ 내 정보 화면 정상 표시');
        debugPrint('✅ 기존 MainFeed State 유지');
        debugPrint('✅ 장바구니 품목 3개 유지');
        debugPrint('✅ 구매 옵션 및 수량 유지');
        debugPrint('✅ 가격 및 내용량 유지');
        debugPrint('✅ 개별 요청사항 3건 유지');
        debugPrint('✅ 상품금액 35000원 유지');
        debugPrint('✅ 회원별 장바구니 저장 데이터 유지');
        debugPrint('✅ 기존 로그인 정보 유지');

        // ==========================================
        // 153-15-6-4-4-11-6-4-7-5-2단계:
        // 내 정보 화면 종료 및 장바구니 복귀 보호
        // ==========================================

        // ------------------------------------------
        // 7. 내 정보 확인 버튼을 통한 정상 복귀
        // ------------------------------------------

        final profileScreenFinder = find.byType(MemberProfileScreen);

        final originalProfileState = tester.state(profileScreenFinder);

        final confirmButton = find.widgetWithText(ElevatedButton, '확인');

        expect(confirmButton, findsOneWidget);

        await tester.ensureVisible(confirmButton);
        await tester.pump();

        await tester.tap(confirmButton);

        // 화면 종료 및 전환 애니메이션 완료 대기
        final allProfileScreens = find.byType(
          MemberProfileScreen,
          skipOffstage: false,
        );

        for (int i = 0; i < 50; i++) {
          await pumpProfileAsync(tester);

          if (allProfileScreens.evaluate().isEmpty && initialRoute.isCurrent) {
            break;
          }
        }

        await tester.pump();

        // 내 정보 화면 완전 종료 확인
        expect(allProfileScreens, findsNothing);
        expect(profileRoute?.isActive, isFalse);
        expect(originalProfileState.mounted, isFalse);

        // 기존 MainFeed 화면 복귀 확인
        expect(observer.topRoute, same(initialRoute));
        expect(initialRoute.isCurrent, isTrue);

        expect(
          tester.state(find.byType(MainFeedScreen)),
          same(originalMainFeedState),
        );

        debugPrint('✅ 내 정보 화면 정상 종료');
        debugPrint('✅ 내 정보 State 정상 해제');
        debugPrint('✅ 기존 MainFeed 화면 정상 복귀');

        // ------------------------------------------
        // 8. 기존 장바구니 선택 탭 유지 확인
        // ------------------------------------------

        final restoredNavigation = tester.widget<BottomNavigationBar>(
          bottomNavigationFinder,
        );

        expect(restoredNavigation.currentIndex, selectedIndex);

        expect(restoredNavigation.items[selectedIndex].label, '장바구니');

        debugPrint('✅ 기존 장바구니 탭 정상 복귀');
        debugPrint('✅ 기존 장바구니 선택 Index 유지');

        // ------------------------------------------
        // 9. 기존 CartProvider 인스턴스 유지 확인
        // ------------------------------------------

        final restoredCartProvider = tester
            .element(find.byType(MainFeedScreen))
            .read<CartProvider>();

        expect(restoredCartProvider, same(cartProvider));

        expect(cartProvider.canModifyCart, isTrue);
        expect(cartProvider.cartRefreshError, isNull);
        expect(cartProvider.hasPendingCartChanges, isFalse);

        debugPrint('✅ 기존 CartProvider 인스턴스 유지');
        debugPrint('✅ 장바구니 변경 가능 상태 유지');

        // ------------------------------------------
        // 10. 장바구니 전체 품목 데이터 비교
        // ------------------------------------------

        expect(cartProvider.items.length, 3);

        expect(captureCartItems(), equals(originalCartItems));

        final restoredTotalQuantity = cartProvider.items.fold<int>(
          0,
          (sum, item) => sum + item.quantity,
        );

        expect(restoredTotalQuantity, 6);
        expect(cartProvider.totalPrice, 35000);

        // 구매 옵션별 데이터 확인
        for (final item in cartProvider.items) {
          debugPrint(
            '✅ 복귀 후 품목 유지: '
            '${item.banchan.name} / '
            '${item.unitPrice}원 / '
            '${item.netWeight} / '
            '${item.quantity}개 / '
            '${item.itemMemo}',
          );
        }

        debugPrint('✅ 복귀 후 장바구니 품목 3개 유지');
        debugPrint('✅ 복귀 후 전체 구매 수량 6개 유지');
        debugPrint('✅ 복귀 후 구매 옵션별 가격 유지');
        debugPrint('✅ 복귀 후 구매 옵션별 내용량 유지');
        debugPrint('✅ 복귀 후 개별 요청사항 3건 유지');
        debugPrint('✅ 복귀 후 상품금액 35000원 유지');

        // ------------------------------------------
        // 11. 회원별 저장 데이터 및 로그인 정보 보호
        // ------------------------------------------

        await cartProvider.waitForCartSave(storageKey: storageKey);

        await prefs.reload();

        expect(prefs.getString(storageKey), originalSavedCartJson);

        final afterPreferences = await profile_test
            .capturePreferencesSnapshot();

        expect(afterPreferences, equals(beforePreferences));

        debugPrint('✅ 복귀 후 회원별 저장 데이터 완전 일치');
        debugPrint('✅ 복귀 후 기존 로그인 정보 유지');

        // ------------------------------------------
        // 12. 화면 종료 이후 지연 작업 보호
        // ------------------------------------------

        // 내 정보 화면의 기존 세션 확인 주기(2초)를
        // 여러 번 초과하도록 테스트 시간 진행
        await tester.pump(const Duration(seconds: 10));

        await pumpProfileAsync(tester);

        // 내 정보 화면 재생성 및 중복 API 호출 방지
        expect(allProfileScreens, findsNothing);
        expect(profileRequestCount(), 1);

        expect(observer.topRoute, same(initialRoute));
        expect(initialRoute.isCurrent, isTrue);

        expect(
          tester
              .widget<BottomNavigationBar>(bottomNavigationFinder)
              .currentIndex,
          selectedIndex,
        );

        // 지연 작업 이후에도 장바구니 데이터 유지
        expect(captureCartItems(), equals(originalCartItems));

        expect(cartProvider.items.length, 3);
        expect(cartProvider.totalPrice, 35000);
        expect(cartProvider.canModifyCart, isTrue);
        expect(cartProvider.cartRefreshError, isNull);
        expect(cartProvider.hasPendingCartChanges, isFalse);

        await prefs.reload();

        expect(prefs.getString(storageKey), originalSavedCartJson);

        final finalPreferences = await profile_test
            .capturePreferencesSnapshot();

        expect(finalPreferences, equals(beforePreferences));

        expect(tester.takeException(), isNull);

        debugPrint('✅ 화면 종료 후 지연 작업 보호');
        debugPrint('✅ 내 정보 화면 재생성 없음');
        debugPrint('✅ 내 정보 API 1회 호출 유지');
        debugPrint('✅ 지연 작업 이후 장바구니 데이터 유지');
        debugPrint('✅ 지연 작업 이후 저장 데이터 유지');

        debugPrint(
          '🎉 실제 장바구니 품목 및 개별 요청사항 '
          '보호 통합 테스트 완료',
        );
      });
    });
  });

  // ==========================================
  // 153-15-6-4-4-11-6-4-8-3-1단계:
  // 로그아웃 진행 중 내 정보 진입 차단
  //
  // 실제 CartProvider 로그아웃 기능 사용
  // 인증정보 삭제 직전 일시 중단
  // 내 정보 화면 및 API 호출 차단 검증
  // ==========================================

  group('MainFeedScreen 내 정보 로그아웃 보호', () {
    testWidgets('10 로그아웃 진행 중 내 정보 진입 차단', (tester) async {
      await runPersonalSettingsTest(tester, (navigatorKey, cartProvider) async {
        final observer = NotificationNavigationObserver.instance;

        final initialRoute = observer.topRoute;

        expect(initialRoute, isNotNull);
        expect(initialRoute!.isCurrent, isTrue);

        final originalMainFeedState = tester.state(find.byType(MainFeedScreen));

        // 로그아웃 시작 전 정상 상태 확인
        expect(cartProvider.isLogoutInProgressOrRecoveryPending, isFalse);

        expect(cartProvider.canModifyCart, isTrue);

        final beforePreferences = await profile_test
            .capturePreferencesSnapshot();

        int profileRequestCount() {
          return requestedPaths
              .where((path) => path == '/api/members/me')
              .length;
        }

        expect(profileRequestCount(), 0);

        // 로그아웃 일시 중단 제어
        final beforeLogoutEntered = Completer<void>();
        final releaseBeforeLogout = Completer<void>();

        bool logoutFinished = false;

        // 실제 CartProvider 로그아웃 시작
        final logoutFuture = cartProvider
            .logoutWithCartSaved(
              beforeLogout: (memberId, jwtToken) async {
                expect(memberId, testMemberId);
                expect(jwtToken, testToken);

                beforeLogoutEntered.complete();

                debugPrint('✅ 인증정보 삭제 직전 로그아웃 일시 중단');

                await releaseBeforeLogout.future;

                // 실제 인증정보 삭제 전 의도적으로 중단
                // 기존 로그인 세션을 유지하기 위한 테스트 예외
                throw StateError('테스트용 로그아웃 중단');
              },
            )
            .whenComplete(() {
              logoutFinished = true;
            });

        // 로그아웃 중단 예외를 즉시 처리하도록 연결
        final logoutResult = logoutFuture.then<bool>(
          (result) => result,
          onError: (Object error, StackTrace stackTrace) {
            if (error is StateError && error.message == '테스트용 로그아웃 중단') {
              return false;
            }

            Error.throwWithStackTrace(error, stackTrace);
          },
        );

        try {
          // beforeLogout 진입 대기
          for (int i = 0; i < 50; i++) {
            if (beforeLogoutEntered.isCompleted) {
              break;
            }

            await pumpProfileAsync(tester);
          }

          expect(beforeLogoutEntered.isCompleted, isTrue);
          expect(logoutFinished, isFalse);

          // 실제 로그아웃 보호 상태 확인
          expect(cartProvider.isLogoutInProgressOrRecoveryPending, isTrue);

          expect(cartProvider.canModifyCart, isFalse);

          expect(NotificationService.isFcmLogoutRecoveryPending, isFalse);

          debugPrint('✅ 실제 로그아웃 진행 상태 확인');
          debugPrint('✅ 장바구니 변경 잠금 확인');

          // 개인 설정 메뉴 열기
          await tester.tap(find.byIcon(Icons.account_circle_outlined));

          await tester.pumpAndSettle();

          expect(observer.isTopPopupRoute, isTrue);
          expect(find.text('내 정보'), findsOneWidget);

          // 로그아웃 진행 중 내 정보 진입 시도
          await tester.tap(find.text('내 정보'));

          await tester.pumpAndSettle();
          await pumpProfileAsync(tester);

          // 내 정보 화면 생성 차단 확인
          expect(
            find.byType(MemberProfileScreen, skipOffstage: false),
            findsNothing,
          );

          // 회원정보 조회 API 호출 차단
          expect(profileRequestCount(), 0);

          // 기존 MainFeed 화면 유지
          expect(observer.topRoute, same(initialRoute));
          expect(initialRoute.isCurrent, isTrue);

          expect(
            tester.state(find.byType(MainFeedScreen)),
            same(originalMainFeedState),
          );

          expect(logoutFinished, isFalse);

          // 인증정보 삭제 전 기존 저장 데이터 유지
          final duringPreferences = await profile_test
              .capturePreferencesSnapshot();

          expect(duringPreferences, equals(beforePreferences));

          debugPrint('✅ 로그아웃 중 내 정보 화면 생성 차단');
          debugPrint('✅ 내 정보 API 호출 0회 확인');
          debugPrint('✅ 기존 MainFeed State 유지');
          debugPrint('✅ 기존 로그인 및 저장 데이터 유지');
        } finally {
          // 테스트 실패 여부와 관계없이
          // 중단된 로그아웃 작업 해제
          if (!releaseBeforeLogout.isCompleted) {
            releaseBeforeLogout.complete();
          }

          for (int i = 0; i < 50; i++) {
            if (logoutFinished) {
              break;
            }

            await pumpProfileAsync(tester);
          }

          expect(logoutFinished, isTrue);
          expect(await logoutResult, isFalse);

          await tester.pumpAndSettle();
        }

        // 로그아웃 보호 잠금 정상 해제 확인
        expect(cartProvider.isLogoutInProgressOrRecoveryPending, isFalse);

        expect(cartProvider.canModifyCart, isTrue);

        expect(NotificationService.isFcmLogoutRecoveryPending, isFalse);

        // 기존 로그인 정보 유지 확인
        final afterPreferences = await profile_test
            .capturePreferencesSnapshot();

        expect(afterPreferences, equals(beforePreferences));

        // 차단된 내 정보 화면의 자동 실행 방지
        await tester.pump(const Duration(seconds: 3));

        await pumpProfileAsync(tester);

        expect(
          find.byType(MemberProfileScreen, skipOffstage: false),
          findsNothing,
        );

        expect(profileRequestCount(), 0);
        expect(observer.topRoute, same(initialRoute));
        expect(initialRoute.isCurrent, isTrue);
        expect(tester.takeException(), isNull);

        debugPrint('✅ 로그아웃 보호 잠금 정상 해제');
        debugPrint('✅ 장바구니 변경 가능 상태 복구');
        debugPrint('✅ 기존 로그인 정보 유지');
        debugPrint('✅ 차단된 내 정보 화면 자동 실행 없음');
        debugPrint('✅ 내 정보 API 호출 0회 유지');

        // ==========================================
        // 153-15-6-4-4-11-6-4-8-3-2단계:
        // 로그아웃 보호 해제 후 내 정보 정상 진입
        //
        // 기존 로그인 세션 유지
        // 사용자 직접 선택 시 정상 진입 허용
        // 기존 화면 복귀 및 저장 데이터 보호
        // ==========================================

        // ------------------------------------------
        // 1. 보호 해제 이후 개인 설정 메뉴 열기
        // ------------------------------------------

        expect(cartProvider.isLogoutInProgressOrRecoveryPending, isFalse);

        expect(cartProvider.canModifyCart, isTrue);
        expect(profileRequestCount(), 0);

        await tester.tap(find.byIcon(Icons.account_circle_outlined));

        await tester.pumpAndSettle();

        expect(observer.isTopPopupRoute, isTrue);
        expect(find.text('내 정보'), findsOneWidget);

        // ------------------------------------------
        // 2. 사용자 직접 선택을 통한 정상 진입
        // ------------------------------------------

        await tester.tap(find.text('내 정보'));
        await tester.pump();

        await pumpUntilFound(tester, find.text('010-0000-0002'));

        final profileScreenFinder = find.byType(MemberProfileScreen);

        expect(profileScreenFinder, findsOneWidget);

        final profileRoute = ModalRoute.of(tester.element(profileScreenFinder));

        expect(profileRoute, isNotNull);

        for (int i = 0; i < 30; i++) {
          await pumpProfileAsync(tester);

          if (profileRoute?.animation?.status == AnimationStatus.completed) {
            break;
          }
        }

        await tester.pump();

        expect(profileRoute?.animation?.status, AnimationStatus.completed);

        expect(profileRoute?.settings.name, '/member/profile');

        expect(observer.topRoute, same(profileRoute));
        expect(profileRoute?.isCurrent, isTrue);

        // 기존 고객 회원정보 정상 표시
        expect(find.text('테스트손님 님'), findsOneWidget);
        expect(find.text('010-0000-0002'), findsOneWidget);

        // 관리자 회원정보 노출 방지
        expect(find.text('테스트관리자 님'), findsNothing);
        expect(find.text('010-0000-0001'), findsNothing);

        // 사용자 직접 선택 이후 API 1회 호출
        expect(profileRequestCount(), 1);

        expect(initialRoute.isActive, isTrue);
        expect(originalMainFeedState.mounted, isTrue);

        debugPrint('✅ 보호 해제 후 내 정보 정상 진입');
        debugPrint('✅ 기존 고객 회원정보 정상 표시');
        debugPrint('✅ 다른 회원정보 노출 없음');
        debugPrint('✅ 사용자 직접 선택 후 API 1회 호출');

        // ------------------------------------------
        // 3. 내 정보 화면 표시 중 저장 데이터 보호
        // ------------------------------------------

        final reopenedPreferences = await profile_test
            .capturePreferencesSnapshot();

        expect(reopenedPreferences, equals(beforePreferences));

        expect(cartProvider.canModifyCart, isTrue);
        expect(cartProvider.cartRefreshError, isNull);

        debugPrint('✅ 재진입 후 기존 로그인 정보 유지');
        debugPrint('✅ 재진입 후 기존 저장 데이터 유지');

        // ------------------------------------------
        // 4. 확인 버튼을 통한 기존 화면 복귀
        // ------------------------------------------

        final originalProfileState = tester.state(profileScreenFinder);

        final confirmButton = find.widgetWithText(ElevatedButton, '확인');

        expect(confirmButton, findsOneWidget);

        await tester.ensureVisible(confirmButton);
        await tester.pump();

        await tester.tap(confirmButton);

        final allProfileScreens = find.byType(
          MemberProfileScreen,
          skipOffstage: false,
        );

        for (int i = 0; i < 50; i++) {
          await pumpProfileAsync(tester);

          if (allProfileScreens.evaluate().isEmpty && initialRoute.isCurrent) {
            break;
          }
        }

        await tester.pump();

        expect(allProfileScreens, findsNothing);
        expect(profileRoute?.isActive, isFalse);
        expect(originalProfileState.mounted, isFalse);

        expect(observer.topRoute, same(initialRoute));
        expect(initialRoute.isCurrent, isTrue);

        expect(
          tester.state(find.byType(MainFeedScreen)),
          same(originalMainFeedState),
        );

        // 기존 CartProvider 유지
        final restoredCartProvider = tester
            .element(find.byType(MainFeedScreen))
            .read<CartProvider>();

        expect(restoredCartProvider, same(cartProvider));

        expect(cartProvider.canModifyCart, isTrue);

        expect(cartProvider.isLogoutInProgressOrRecoveryPending, isFalse);

        debugPrint('✅ 재진입한 내 정보 화면 정상 종료');
        debugPrint('✅ 기존 MainFeed State 유지');
        debugPrint('✅ 기존 CartProvider 유지');

        // ------------------------------------------
        // 5. 지연 작업 및 최종 저장 데이터 검증
        // ------------------------------------------

        await tester.pump(const Duration(seconds: 10));

        await pumpProfileAsync(tester);

        expect(allProfileScreens, findsNothing);
        expect(profileRequestCount(), 1);

        expect(observer.topRoute, same(initialRoute));
        expect(initialRoute.isCurrent, isTrue);

        expect(NotificationService.isFcmLogoutRecoveryPending, isFalse);

        expect(cartProvider.isLogoutInProgressOrRecoveryPending, isFalse);

        expect(cartProvider.canModifyCart, isTrue);

        final finalPreferences = await profile_test
            .capturePreferencesSnapshot();

        expect(finalPreferences, equals(beforePreferences));

        expect(tester.takeException(), isNull);

        debugPrint('✅ 지연 작업 이후 내 정보 재생성 없음');
        debugPrint('✅ 내 정보 API 1회 호출 유지');
        debugPrint('✅ 최종 로그인 및 저장 데이터 일치');

        debugPrint(
          '🎉 로그아웃 진행 중 내 정보 진입 차단 및 '
          '보호 해제 후 정상 진입 테스트 완료',
        );
      });
    });

    // ==========================================
    // 153-15-6-4-4-11-6-4-8-4-1단계:
    // 인증정보 일부 삭제 실패 및 복구 대기 상태
    //
    // 실제 CartProvider 로그아웃 호출
    // 실제 AuthService 인증정보 삭제
    // 최초 삭제 및 자동 복구 실패 재현
    // 회원별 장바구니 저장 데이터 보호
    // ==========================================

    testWidgets('11 인증정보 복구 대기 중 내 정보 진입 차단', (tester) async {
      useCartProductFixtures = true;

      // 기존 테스트 로그인 정보를 포함한 전용 저장소
      final recoveryStore = _LogoutRecoveryTestStore({
        'flutter.member_id': testMemberId,
        'flutter.member_name': testMemberName,
        'flutter.member_role': testMemberRole,
        'flutter.jwt_token': testToken,
      });

      // 기존 SharedPreferences 캐시 초기화
      SharedPreferences.setMockInitialValues({});

      // 이번 테스트에서만 삭제 실패 저장소 사용
      SharedPreferencesStorePlatform.instance = recoveryStore;

      try {
        await runPersonalSettingsTest(tester, (
          navigatorKey,
          cartProvider,
        ) async {
          final observer = NotificationNavigationObserver.instance;

          final initialRoute = observer.topRoute;

          expect(initialRoute, isNotNull);
          expect(initialRoute!.isCurrent, isTrue);

          final originalMainFeedState = tester.state(
            find.byType(MainFeedScreen),
          );

          // ------------------------------------------
          // 1. 실제 장바구니 품목 및 요청사항 준비
          // ------------------------------------------

          await prepareCartProductFixtures(cartProvider);
          await tester.pumpAndSettle();

          final originalSavedCartJson =
              await prepareCartItemMemosAndVerifyStorage(cartProvider);

          await tester.pumpAndSettle();

          final storageKey = 'cart_member_$testMemberId';

          expect(cartProvider.items.length, 3);
          expect(cartProvider.totalPrice, 35000);
          expect(cartProvider.canModifyCart, isTrue);

          expect(cartProvider.isLogoutInProgressOrRecoveryPending, isFalse);

          expect(NotificationService.isFcmLogoutRecoveryPending, isFalse);

          final beforeStoreData = await recoveryStore.getAll();

          expect(beforeStoreData['flutter.$storageKey'], originalSavedCartJson);

          expect(beforeStoreData['flutter.jwt_token'], testToken);

          expect(beforeStoreData['flutter.member_id'], testMemberId);

          debugPrint('✅ 복구 대기 테스트용 장바구니 준비');
          debugPrint('✅ 기존 회원 인증정보 확인');

          int profileRequestCount() {
            return requestedPaths
                .where((path) => path == '/api/members/me')
                .length;
          }

          expect(profileRequestCount(), 0);

          // ------------------------------------------
          // 2. 인증정보 삭제 실패 활성화
          // ------------------------------------------

          recoveryStore.failMemberNameRemoval = true;

          expect(recoveryStore.memberNameRemovalFailureCount, 0);

          int beforeLogoutCallCount = 0;

          try {
            // 실제 로그아웃 처리 실행
            await expectLater(
              cartProvider.logoutWithCartSaved(
                beforeLogout: (memberId, jwtToken) async {
                  beforeLogoutCallCount++;

                  expect(memberId, testMemberId);
                  expect(jwtToken, testToken);

                  expect(
                    cartProvider.isLogoutInProgressOrRecoveryPending,
                    isTrue,
                  );

                  expect(cartProvider.canModifyCart, isFalse);
                },
              ),
              throwsA(
                isA<StateError>().having(
                  (error) => error.message,
                  'message',
                  '로그인 인증정보 제거 실패',
                ),
              ),
            );

            await tester.pumpAndSettle();

            expect(beforeLogoutCallCount, 1);

            // 최초 삭제 실패 1회 + 자동 복구 실패 1회
            expect(recoveryStore.memberNameRemovalFailureCount, 2);

            const expectedRemovalOrder = [
              'flutter.jwt_token',
              'flutter.member_id',
              'flutter.member_role',
              'flutter.member_name',
            ];

            expect(
              recoveryStore.removalAttempts,
              equals([...expectedRemovalOrder, ...expectedRemovalOrder]),
            );

            debugPrint('✅ 최초 인증정보 일부 삭제 실패');
            debugPrint('✅ 자동 복구 재시도 실패');
            debugPrint('✅ 회원 이름 삭제 실패 2회 확인');

            // ------------------------------------------
            // 3. 실제 인증정보 복구 대기 상태 확인
            // ------------------------------------------

            expect(cartProvider.isLogoutInProgressOrRecoveryPending, isTrue);

            expect(cartProvider.canModifyCart, isFalse);

            expect(NotificationService.isFcmLogoutRecoveryPending, isTrue);

            final failedStoreData = await recoveryStore.getAll();

            // 실제 저장소 기준 인증정보 일부 삭제 확인
            expect(failedStoreData.containsKey('flutter.jwt_token'), isFalse);

            expect(failedStoreData.containsKey('flutter.member_id'), isFalse);

            expect(failedStoreData.containsKey('flutter.member_role'), isFalse);

            // 삭제에 실패한 회원 이름만 남아 있어야 함
            expect(failedStoreData['flutter.member_name'], testMemberName);

            // 기존 회원별 장바구니 저장 데이터 유지
            expect(
              failedStoreData['flutter.$storageKey'],
              originalSavedCartJson,
            );

            expect(cartProvider.items.length, 3);
            expect(cartProvider.totalPrice, 35000);

            expect(profileRequestCount(), 0);

            expect(observer.topRoute, same(initialRoute));
            expect(initialRoute.isCurrent, isTrue);

            expect(
              tester.state(find.byType(MainFeedScreen)),
              same(originalMainFeedState),
            );

            debugPrint('✅ 실제 인증정보 복구 대기 상태 확인');
            debugPrint('✅ 장바구니 변경 잠금 유지');
            debugPrint('✅ FCM 복구 대기 잠금 유지');
            debugPrint('✅ JWT 및 회원번호 삭제 확인');
            debugPrint('✅ 삭제 실패 회원 이름 잔존 확인');
            debugPrint('✅ 회원별 장바구니 저장 데이터 유지');

            // ==========================================
            // 153-15-6-4-4-11-6-4-8-4-2단계:
            // 인증정보 복구 대기 중 내 정보 진입 차단
            //
            // 실제 복구 대기 상태에서 사용자 메뉴 선택
            // 내 정보 화면 생성 및 API 호출 차단
            // 기존 화면 및 장바구니 데이터 보호
            // ==========================================

            // ------------------------------------------
            // 1. 복구 대기 상태 재확인
            // ------------------------------------------

            expect(cartProvider.isLogoutInProgressOrRecoveryPending, isTrue);

            expect(NotificationService.isFcmLogoutRecoveryPending, isTrue);

            expect(cartProvider.canModifyCart, isFalse);
            expect(profileRequestCount(), 0);

            // 복구 대기 중 실제 저장소 상태 보관
            final beforeBlockedProfileStoreData = Map<String, Object>.from(
              await recoveryStore.getAll(),
            );

            // 기존 메모리 장바구니 데이터 보관
            final beforeBlockedProfileCartItems = cartProvider.items.map((
              item,
            ) {
              return {
                'itemKey': item.itemKey,
                'productId': item.productId,
                'optionId': item.optionId,
                'quantity': item.quantity,
                'unitPrice': item.unitPrice,
                'netWeight': item.netWeight,
                'itemMemo': item.itemMemo,
                'subtotal': item.subtotal,
              };
            }).toList();

            // ------------------------------------------
            // 2. 복구 대기 중 개인 설정 메뉴 열기
            // ------------------------------------------

            await tester.tap(find.byIcon(Icons.account_circle_outlined));

            await tester.pumpAndSettle();

            expect(observer.isTopPopupRoute, isTrue);
            expect(find.text('내 정보'), findsOneWidget);

            debugPrint('✅ 복구 대기 중 개인 설정 메뉴 표시');

            // ------------------------------------------
            // 3. 내 정보 메뉴 선택 및 진입 차단
            // ------------------------------------------

            await tester.tap(find.text('내 정보'));

            await tester.pumpAndSettle();
            await pumpProfileAsync(tester);

            final blockedProfileScreens = find.byType(
              MemberProfileScreen,
              skipOffstage: false,
            );

            // 내 정보 화면이 생성되지 않아야 함
            expect(blockedProfileScreens, findsNothing);

            // 회원정보 조회 API 호출 금지
            expect(profileRequestCount(), 0);

            // 기존 MainFeed 화면 유지
            expect(observer.topRoute, same(initialRoute));
            expect(initialRoute.isCurrent, isTrue);
            expect(initialRoute.isActive, isTrue);

            expect(
              tester.state(find.byType(MainFeedScreen)),
              same(originalMainFeedState),
            );

            expect(originalMainFeedState.mounted, isTrue);

            // 기존 CartProvider 유지
            final currentCartProvider = tester
                .element(find.byType(MainFeedScreen))
                .read<CartProvider>();

            expect(currentCartProvider, same(cartProvider));

            debugPrint('✅ 복구 대기 중 내 정보 화면 생성 차단');
            debugPrint('✅ 내 정보 API 호출 0회 확인');
            debugPrint('✅ 기존 MainFeed State 유지');
            debugPrint('✅ 기존 CartProvider 유지');

            // ------------------------------------------
            // 4. 복구 대기 잠금 및 저장 데이터 보호
            // ------------------------------------------

            expect(cartProvider.isLogoutInProgressOrRecoveryPending, isTrue);

            expect(NotificationService.isFcmLogoutRecoveryPending, isTrue);

            expect(cartProvider.canModifyCart, isFalse);

            // 내 정보 선택으로 인증정보 복구가
            // 임의 실행되지 않았는지 확인
            expect(recoveryStore.memberNameRemovalFailureCount, 2);

            expect(recoveryStore.removalAttempts.length, 8);

            // 실제 저장소 데이터 변경 여부 확인
            final afterBlockedProfileStoreData = await recoveryStore.getAll();

            expect(
              afterBlockedProfileStoreData,
              equals(beforeBlockedProfileStoreData),
            );

            expect(
              afterBlockedProfileStoreData['flutter.$storageKey'],
              originalSavedCartJson,
            );

            // 메모리 장바구니 데이터 변경 여부 확인
            final afterBlockedProfileCartItems = cartProvider.items.map((item) {
              return {
                'itemKey': item.itemKey,
                'productId': item.productId,
                'optionId': item.optionId,
                'quantity': item.quantity,
                'unitPrice': item.unitPrice,
                'netWeight': item.netWeight,
                'itemMemo': item.itemMemo,
                'subtotal': item.subtotal,
              };
            }).toList();

            expect(
              afterBlockedProfileCartItems,
              equals(beforeBlockedProfileCartItems),
            );

            expect(cartProvider.items.length, 3);
            expect(cartProvider.totalPrice, 35000);

            debugPrint('✅ 복구 대기 잠금 정상 유지');
            debugPrint('✅ 임의 인증정보 복구 실행 없음');
            debugPrint('✅ 실제 저장소 데이터 변경 없음');
            debugPrint('✅ 장바구니 품목 및 요청사항 유지');

            // ------------------------------------------
            // 5. 반복 선택 및 지연 작업 보호
            // ------------------------------------------

            for (int attempt = 0; attempt < 2; attempt++) {
              await tester.tap(find.byIcon(Icons.account_circle_outlined));

              await tester.pumpAndSettle();

              expect(observer.isTopPopupRoute, isTrue);

              await tester.tap(find.text('내 정보'));

              await tester.pumpAndSettle();
              await pumpProfileAsync(tester);

              expect(blockedProfileScreens, findsNothing);
              expect(profileRequestCount(), 0);

              expect(observer.topRoute, same(initialRoute));

              expect(cartProvider.isLogoutInProgressOrRecoveryPending, isTrue);

              expect(NotificationService.isFcmLogoutRecoveryPending, isTrue);
            }

            // 지연된 화면 이동 및 API 호출 확인
            await tester.pump(const Duration(seconds: 10));

            await pumpProfileAsync(tester);

            expect(blockedProfileScreens, findsNothing);
            expect(profileRequestCount(), 0);

            expect(observer.topRoute, same(initialRoute));
            expect(initialRoute.isCurrent, isTrue);

            expect(cartProvider.isLogoutInProgressOrRecoveryPending, isTrue);

            expect(NotificationService.isFcmLogoutRecoveryPending, isTrue);

            expect(cartProvider.canModifyCart, isFalse);

            expect(recoveryStore.memberNameRemovalFailureCount, 2);

            expect(recoveryStore.removalAttempts.length, 8);

            final finalBlockedProfileStoreData = await recoveryStore.getAll();

            expect(
              finalBlockedProfileStoreData,
              equals(beforeBlockedProfileStoreData),
            );

            expect(cartProvider.items.length, 3);
            expect(cartProvider.totalPrice, 35000);

            expect(tester.takeException(), isNull);

            debugPrint('✅ 내 정보 반복 선택 3회 모두 차단');
            debugPrint('✅ 지연 작업 이후 내 정보 화면 생성 없음');
            debugPrint('✅ 내 정보 API 호출 0회 유지');
            debugPrint('✅ 인증정보 복구 대기 상태 유지');
            debugPrint('✅ 기존 회원별 저장 데이터 유지');

            debugPrint(
              '🎉 인증정보 복구 대기 중 '
              '내 정보 진입 차단 검증 완료',
            );
          } finally {
            // ------------------------------------------
            // 4. 테스트 종료 전 실제 로그아웃 복구
            // ------------------------------------------

            recoveryStore.failMemberNameRemoval = false;

            if (cartProvider.isLogoutInProgressOrRecoveryPending) {
              final recovered = await cartProvider.logoutWithCartSaved(
                beforeLogout: (_, _) async {
                  fail(
                    '복구 재시도에서는 '
                    'beforeLogout을 호출하면 안 됩니다.',
                  );
                },
              );

              expect(recovered, isTrue);

              await tester.pumpAndSettle();
            }
          }

          // ------------------------------------------
          // 5. 복구 완료 후 인증정보 및 장바구니 검증
          // ------------------------------------------

          expect(cartProvider.isLogoutInProgressOrRecoveryPending, isFalse);

          expect(NotificationService.isFcmLogoutRecoveryPending, isFalse);

          expect(cartProvider.items, isEmpty);
          expect(cartProvider.canModifyCart, isFalse);

          final recoveredStoreData = await recoveryStore.getAll();

          for (final key in [
            'flutter.jwt_token',
            'flutter.member_id',
            'flutter.member_role',
            'flutter.member_name',
          ]) {
            expect(recoveredStoreData.containsKey(key), isFalse);
          }

          expect(
            recoveredStoreData['flutter.$storageKey'],
            originalSavedCartJson,
          );

          expect(profileRequestCount(), 0);
          expect(tester.takeException(), isNull);

          debugPrint('✅ 실제 로그아웃 복구 재시도 성공');
          debugPrint('✅ 복구 대기 잠금 정상 해제');
          debugPrint('✅ 모든 인증정보 정상 삭제');
          debugPrint('✅ 메모리 장바구니 초기화');
          debugPrint('✅ 회원별 저장 장바구니 보존');
        });
      } finally {
        recoveryStore.failMemberNameRemoval = false;

        // 다른 테스트에 전용 저장소가 영향을 주지 않도록 초기화
        SharedPreferences.setMockInitialValues({});
      }
    });
  });

  // ==========================================
  // 153-15-6-4-4-11-6-4-9-2단계:
  // 관리자 FCM 알림 및 내 정보 화면 보호
  //
  // 실제 Firebase 알림 클릭 Stream 사용
  // 실제 관리자 인증 및 화면 이동 처리
  // 기존 내 정보 화면 강제 이동 방지
  // ==========================================

  // ==========================================
  // 153-15-6-4-4-11-6-4-9-3-2단계:
  // 관리자 FCM 내 정보 화면 보호 공통 검증
  //
  // NEW_ORDER 및 PAYMENT_REQUEST 공통 사용
  // 이동 보류 및 자동 처리
  // 이전 알림 중복 실행 방지
  // 기존 화면 및 로그인 세션 보호
  // ==========================================

  Future<void> expectAdminFcmProfileProtection(
    WidgetTester tester, {
    required String notificationType,
    required String targetId,
    required String notificationLabel,

    // 153-15-6-4-4-11-6-4-9-5-2단계:
    // 연속 관리자 FCM 알림 테스트 지원
    List<Map<String, String>> additionalNotifications = const [],
  }) async {
    // 지원하는 관리자 알림 유형 확인
    expect(notificationType, isIn(['NEW_ORDER', 'PAYMENT_REQUEST']));

    // 테스트 주문번호 유효성 확인
    expect(int.tryParse(targetId) ?? 0, greaterThan(0));

    // ==========================================
    // 153-15-6-4-4-11-6-4-9-5-2단계:
    // 단일 및 연속 관리자 알림 데이터 구성
    //
    // 기존 12번, 13번: 알림 1건
    // 신규 14번: 알림 5건
    // ==========================================

    final notificationEvents = <Map<String, String>>[
      {'type': notificationType, 'targetId': targetId},
      ...additionalNotifications,
    ];

    // 모든 테스트 알림의 유효성 확인
    for (final event in notificationEvents) {
      expect(event['type'], isIn(['NEW_ORDER', 'PAYMENT_REQUEST']));

      expect(int.tryParse(event['targetId'] ?? '') ?? 0, greaterThan(0));
    }

    debugPrint(
      '✅ 관리자 FCM 테스트 알림 '
      '${notificationEvents.length}건 구성 완료',
    );

    // 관리자 로그인 세션 설정
    configureTestSession(isAdmin: true);

    await runPersonalSettingsTest(tester, (navigatorKey, cartProvider) async {
      final observer = NotificationNavigationObserver.instance;

      final initialRoute = observer.topRoute;

      expect(initialRoute, isNotNull);
      expect(initialRoute!.isCurrent, isTrue);

      final originalMainFeedState = tester.state(find.byType(MainFeedScreen));

      // ------------------------------------------
      // 1. 관리자 초기 상태 확인
      // ------------------------------------------

      expect(find.byIcon(Icons.admin_panel_settings), findsOneWidget);

      expect(NotificationService.onAdminOrderNotificationTap, isNotNull);

      expect(NotificationService.pendingAdminOrderNavigation, isFalse);

      expect(NotificationService.pendingOpenOrderTab, isFalse);

      expect(cartProvider.canModifyCart, isTrue);

      expect(find.byType(OrderListScreen), findsNothing);

      final originalAdminCallback =
          NotificationService.onAdminOrderNotificationTap;

      final originalOrderCallback = NotificationService.onNotificationTap;

      final originalNoticeCallback = NotificationService.onNoticeTap;

      final beforePreferences = await profile_test.capturePreferencesSnapshot();

      int countRequests(String path) {
        return requestedPaths
            .where((requestedPath) => requestedPath == path)
            .length;
      }

      expect(countRequests('/api/members/me'), 0);

      // 기존 하단 메뉴 선택 상태 보관
      final originalSelectedIndex = tester
          .widget<BottomNavigationBar>(find.byType(BottomNavigationBar))
          .currentIndex;

      // 숨겨진 주문내역 화면까지 포함한 개수
      final allOrderScreens = find.byType(OrderListScreen, skipOffstage: false);

      final initialOrderWidgetCount = allOrderScreens.evaluate().length;

      debugPrint('✅ 관리자 초기 로그인 상태 확인');
      debugPrint('✅ 기존 FCM 콜백 등록 확인');

      // ------------------------------------------
      // 2. 실제 관리자 내 정보 화면 진입
      // ------------------------------------------

      await tester.tap(find.byIcon(Icons.account_circle_outlined));

      await tester.pumpAndSettle();

      expect(observer.isTopPopupRoute, isTrue);

      await tester.tap(find.text('내 정보'));

      await tester.pump();

      await pumpUntilFound(tester, find.text('010-0000-0001'));

      final profileFinder = find.byType(MemberProfileScreen);

      final allProfileScreens = find.byType(
        MemberProfileScreen,
        skipOffstage: false,
      );

      final profileRoute = ModalRoute.of(tester.element(profileFinder));

      expect(profileRoute, isNotNull);

      // 내 정보 화면 전환 완료 대기
      for (int i = 0; i < 30; i++) {
        await pumpProfileAsync(tester);

        if (profileRoute?.animation?.status == AnimationStatus.completed) {
          break;
        }
      }

      expect(profileRoute?.animation?.status, AnimationStatus.completed);

      expect(profileRoute?.settings.name, '/member/profile');

      expect(observer.topRoute, same(profileRoute));
      expect(profileRoute?.isCurrent, isTrue);

      final originalProfileState = tester.state(profileFinder);

      expect(allProfileScreens, findsOneWidget);

      expect(find.text('테스트관리자 님'), findsOneWidget);

      expect(find.text('010-0000-0001'), findsOneWidget);

      expect(find.text('010-0000-0002'), findsNothing);

      expect(countRequests('/api/members/me'), 1);

      expect(initialRoute.isActive, isTrue);
      expect(originalMainFeedState.mounted, isTrue);

      debugPrint('✅ 관리자 내 정보 화면 정상 진입');
      debugPrint('✅ 관리자 회원정보 정상 표시');

      // ------------------------------------------
      // 3. 신규 주문 FCM 클릭 이벤트 전달
      // ------------------------------------------

      final initialAuthRequestCount = countRequests('/api/members/auth-check');

      final initialOrderRequestCount = countRequests('/api/orders');

      // ==========================================
      // 153-15-6-4-4-11-6-4-9-5-2단계:
      // 관리자 FCM 단일 및 연속 이벤트 전달
      //
      // 동일 관리자 세션에서 연속 클릭 재현
      // 이벤트 사이에 인증 완료 대기하지 않음
      // 기존 화면 이동 보호 기능 검증
      // ==========================================

      for (int i = 0; i < notificationEvents.length; i++) {
        final event = notificationEvents[i];

        FirebaseMessagingPlatform.onMessageOpenedApp.add(
          RemoteMessage(data: event),
        );

        debugPrint(
          '🔔 관리자 FCM 테스트 이벤트 '
          '${i + 1}/${notificationEvents.length}: '
          '${event['type']} / '
          '주문번호 ${event['targetId']}',
        );
      }

      debugPrint(
        '✅ 관리자 FCM 이벤트 '
        '${notificationEvents.length}건 전달 완료',
      );
      await tester.pump();
      await tester.pumpAndSettle();

      // 비동기 관리자 인증 요청 처리 대기
      for (int i = 0; i < 50; i++) {
        await pumpProfileAsync(tester);

        if (countRequests('/api/members/auth-check') >
            initialAuthRequestCount) {
          break;
        }
      }

      await tester.pumpAndSettle();

      await pumpProfileAsync(tester);

      await tester.pumpAndSettle();

      // 관리자 인증이 실제로 수행되어야 함
      expect(
        countRequests('/api/members/auth-check'),
        greaterThan(initialAuthRequestCount),
      );

      // 관리자 알림 처리 후 기존 내 정보 화면 유지 확인
      expect(observer.topRoute, same(profileRoute));

      expect(profileRoute?.isCurrent, isTrue);

      expect(find.byType(OrderListScreen), findsNothing);

      expect(countRequests('/api/orders'), initialOrderRequestCount);

      debugPrint('✅ $notificationLabel FCM 클릭 이벤트 처리');
      debugPrint('✅ 관리자 서버 인증 요청 확인');
      debugPrint('✅ 관리자 알림에 의한 화면 이동 없음');

      // ------------------------------------------
      // 4. 기존 내 정보 화면 보호 확인
      // ------------------------------------------

      expect(profileFinder, findsOneWidget);
      expect(allProfileScreens, findsOneWidget);

      expect(tester.state(profileFinder), same(originalProfileState));

      expect(originalProfileState.mounted, isTrue);

      expect(observer.topRoute, same(profileRoute));
      expect(profileRoute?.isCurrent, isTrue);
      expect(profileRoute?.isActive, isTrue);

      expect(find.text('테스트관리자 님'), findsOneWidget);

      expect(find.text('010-0000-0001'), findsOneWidget);

      expect(find.text('010-0000-0002'), findsNothing);

      // 주문내역 화면 강제 이동 및 생성 방지
      expect(find.byType(OrderListScreen), findsNothing);

      expect(allOrderScreens.evaluate().length, initialOrderWidgetCount);

      // 주문내역 API 재조회도 보류되어야 함
      expect(countRequests('/api/orders'), initialOrderRequestCount);

      // 내 정보 중복 조회 방지
      expect(countRequests('/api/members/me'), 1);

      // 기존 MainFeed 및 하단 메뉴 상태 유지
      expect(initialRoute.isActive, isTrue);
      expect(originalMainFeedState.mounted, isTrue);

      final hiddenBottomNavigation = tester.widget<BottomNavigationBar>(
        find.byType(BottomNavigationBar, skipOffstage: false),
      );

      expect(hiddenBottomNavigation.currentIndex, originalSelectedIndex);

      debugPrint('✅ 기존 내 정보 Route 유지');
      debugPrint('✅ 기존 내 정보 State 유지');
      debugPrint('✅ 기존 관리자 회원정보 유지');
      debugPrint('✅ 주문내역 강제 이동 없음');
      debugPrint('✅ 독립 주문내역 화면 생성 없음');
      debugPrint('✅ 주문내역 API 재조회 보류');
      debugPrint('✅ 기존 하단 메뉴 선택 상태 유지');

      // ------------------------------------------
      // 5. 지연 작업 및 기존 세션 보호
      // ------------------------------------------

      await tester.pump(const Duration(seconds: 10));

      await pumpProfileAsync(tester);
      await tester.pumpAndSettle();

      expect(profileFinder, findsOneWidget);
      expect(allProfileScreens, findsOneWidget);

      expect(tester.state(profileFinder), same(originalProfileState));

      expect(observer.topRoute, same(profileRoute));

      expect(find.text('010-0000-0001'), findsOneWidget);

      expect(find.byType(OrderListScreen), findsNothing);

      expect(allOrderScreens.evaluate().length, initialOrderWidgetCount);

      expect(countRequests('/api/orders'), initialOrderRequestCount);

      expect(countRequests('/api/members/me'), 1);

      // 지연 작업 이후에도 기존 내 정보 화면 유지
      expect(observer.topRoute, same(profileRoute));

      expect(profileRoute?.isCurrent, isTrue);

      expect(originalProfileState.mounted, isTrue);

      expect(find.byType(OrderListScreen), findsNothing);

      expect(countRequests('/api/orders'), initialOrderRequestCount);

      expect(
        NotificationService.onAdminOrderNotificationTap,
        same(originalAdminCallback),
      );

      expect(
        NotificationService.onNotificationTap,
        same(originalOrderCallback),
      );

      expect(NotificationService.onNoticeTap, same(originalNoticeCallback));

      expect(cartProvider.canModifyCart, isTrue);
      expect(cartProvider.cartRefreshError, isNull);

      expect(cartProvider.isLogoutInProgressOrRecoveryPending, isFalse);

      final afterPreferences = await profile_test.capturePreferencesSnapshot();

      expect(afterPreferences, equals(beforePreferences));

      expect(tester.takeException(), isNull);

      debugPrint('✅ 지연 작업 이후 내 정보 화면 유지');
      debugPrint('✅ 지연 작업 이후 주문내역 강제 이동 없음');
      debugPrint('✅ 기존 로그인 및 저장 데이터 유지');
      debugPrint('✅ 기존 FCM 콜백 유지');
      debugPrint('✅ 내 정보 API 1회 호출 유지');

      debugPrint(
        '🎉 관리자 $notificationLabel FCM '
        '내 정보 화면 보호 검증 완료',
      );
      // ==========================================
      // 153-15-6-4-4-11-6-4-9-2-4단계:
      // 내 정보 종료 후 보류된 신규 주문 알림 처리
      //
      // 기존 MainFeed Route 및 State 유지
      // 관리자 인증 재검증
      // 기존 주문내역 탭 자동 이동
      // 독립 주문내역 화면 중복 생성 방지
      // ==========================================

      // ------------------------------------------
      // 6. 내 정보 종료 전 API 호출 횟수 보관
      // ------------------------------------------

      final authCountBeforeClose = countRequests('/api/members/auth-check');

      final orderCountBeforeClose = countRequests('/api/orders');

      expect(orderCountBeforeClose, initialOrderRequestCount);

      expect(countRequests('/api/members/me'), 1);

      expect(observer.topRoute, same(profileRoute));

      expect(originalProfileState.mounted, isTrue);

      debugPrint('✅ 내 정보 종료 전 기존 화면 보호 확인');

      // ------------------------------------------
      // 7. 실제 내 정보 확인 버튼 선택
      // ------------------------------------------

      final confirmButton = find.widgetWithText(ElevatedButton, '확인');

      expect(confirmButton, findsOneWidget);

      await tester.ensureVisible(confirmButton);

      await tester.pump();

      expect(confirmButton.hitTestable(), findsOneWidget);

      await tester.tap(confirmButton);

      // 내 정보 종료 및 보류 알림 자동 처리 대기
      for (int i = 0; i < 50; i++) {
        await pumpProfileAsync(tester);

        if (allProfileScreens.evaluate().isEmpty &&
            initialRoute.isCurrent &&
            find.byType(OrderListScreen).evaluate().isNotEmpty &&
            countRequests('/api/orders') > orderCountBeforeClose) {
          break;
        }
      }

      await tester.pumpAndSettle();

      // ------------------------------------------
      // 8. 기존 내 정보 화면 정상 종료 확인
      // ------------------------------------------

      expect(profileFinder, findsNothing);

      expect(allProfileScreens, findsNothing);

      expect(originalProfileState.mounted, isFalse);

      expect(profileRoute?.isActive, isFalse);

      debugPrint('✅ 내 정보 화면 정상 종료');
      debugPrint('✅ 내 정보 State 정상 해제');

      // ------------------------------------------
      // 9. 보류된 관리자 알림 자동 처리 확인
      // ------------------------------------------

      // 보류된 관리자 알림의 인증 재검증
      expect(
        countRequests('/api/members/auth-check'),
        greaterThan(authCountBeforeClose),
      );

      // 기존 주문내역 탭 자동 표시
      expect(find.byType(OrderListScreen), findsOneWidget);

      // 최신 주문내역 서버 재조회
      expect(countRequests('/api/orders'), greaterThan(orderCountBeforeClose));

      debugPrint('✅ 보류된 관리자 알림 인증 재검증');
      debugPrint('✅ 기존 주문내역 탭 자동 이동');
      debugPrint('✅ 최신 주문내역 API 재조회');

      // ------------------------------------------
      // 10. 기존 MainFeed 화면 재사용 확인
      // ------------------------------------------

      expect(observer.topRoute, same(initialRoute));

      expect(initialRoute.isCurrent, isTrue);

      expect(initialRoute.isActive, isTrue);

      expect(observer.isTopPopupRoute, isFalse);

      expect(
        tester.state(find.byType(MainFeedScreen)),
        same(originalMainFeedState),
      );

      expect(originalMainFeedState.mounted, isTrue);

      // 기존 주문내역 위젯 외 추가 생성 금지
      expect(allOrderScreens.evaluate().length, initialOrderWidgetCount);

      // 기존 하단 메뉴의 주문내역 탭 선택 확인
      final currentBottomNavigation = tester.widget<BottomNavigationBar>(
        find.byType(BottomNavigationBar),
      );

      expect(
        currentBottomNavigation
            .items[currentBottomNavigation.currentIndex]
            .label,
        '주문내역',
      );

      debugPrint('✅ 기존 MainFeed Route 재사용');
      debugPrint('✅ 기존 MainFeed State 재사용');
      debugPrint('✅ 기존 주문내역 위젯 재사용');
      debugPrint('✅ 주문내역 하단 메뉴 선택 확인');
      debugPrint('✅ 독립 주문내역 Route 생성 없음');

      // ------------------------------------------
      // 11. 기존 로그인 및 장바구니 세션 보호
      // ------------------------------------------

      expect(cartProvider.canModifyCart, isTrue);

      expect(cartProvider.cartRefreshError, isNull);

      expect(cartProvider.isLogoutInProgressOrRecoveryPending, isFalse);

      expect(
        NotificationService.onAdminOrderNotificationTap,
        same(originalAdminCallback),
      );

      expect(
        NotificationService.onNotificationTap,
        same(originalOrderCallback),
      );

      expect(NotificationService.onNoticeTap, same(originalNoticeCallback));

      expect(NotificationService.pendingAdminOrderNavigation, isFalse);

      expect(NotificationService.pendingOpenOrderTab, isFalse);

      expect(countRequests('/api/members/me'), 1);

      final preferencesAfterClose = await profile_test
          .capturePreferencesSnapshot();

      expect(preferencesAfterClose, equals(beforePreferences));

      expect(tester.takeException(), isNull);

      debugPrint('✅ 기존 로그인 세션 유지');
      debugPrint('✅ 기존 장바구니 세션 유지');
      debugPrint('✅ 기존 FCM 콜백 유지');
      debugPrint('✅ FCM 전역 이동 요청 초기화 확인');
      debugPrint('✅ 내 정보 종료 후 추가 조회 없음');

      debugPrint(
        '🎉 내 정보 종료 후 보류된 '
        '$notificationLabel FCM 자동 처리 검증 완료',
      );

      // ==========================================
      // 153-15-6-4-4-11-6-4-9-2-5단계:
      // 보류된 신규 주문 알림 처리 후 중복 이동 방지
      //
      // 이전 알림 요청 재실행 금지
      // 사용자 홈 탭 선택 상태 보호
      // 기존 주문내역 State 유지
      // 내 정보 종료 후 추가 조회 방지
      // ==========================================

      // ------------------------------------------
      // 12. 기존 주문내역 State 보관
      // ------------------------------------------

      final originalOrderState = tester.state(find.byType(OrderListScreen));

      expect(originalOrderState.mounted, isTrue);

      expect(observer.topRoute, same(initialRoute));

      expect(NotificationService.pendingAdminOrderNavigation, isFalse);

      expect(NotificationService.pendingOpenOrderTab, isFalse);

      debugPrint('✅ 보류 알림 처리 완료 상태 확인');

      // ------------------------------------------
      // 13. 사용자가 직접 홈 탭 선택
      // ------------------------------------------

      final homeButton = find.descendant(
        of: find.byType(BottomNavigationBar),
        matching: find.text('홈'),
      );

      expect(homeButton, findsOneWidget);

      await tester.tap(homeButton);

      await tester.pumpAndSettle();

      await pumpProfileAsync(tester);

      await tester.pumpAndSettle();

      // 홈 탭 선택 상태 확인
      final homeBottomNavigation = tester.widget<BottomNavigationBar>(
        find.byType(BottomNavigationBar),
      );

      expect(
        homeBottomNavigation.items[homeBottomNavigation.currentIndex].label,
        '홈',
      );

      // 주문내역 화면은 현재 표시되지 않아야 함
      expect(find.byType(OrderListScreen), findsNothing);

      // 기존 주문내역 State는 유지되어야 함
      expect(originalOrderState.mounted, isTrue);

      expect(allOrderScreens.evaluate().length, initialOrderWidgetCount);

      // 기존 MainFeed 유지
      expect(observer.topRoute, same(initialRoute));

      expect(
        tester.state(find.byType(MainFeedScreen)),
        same(originalMainFeedState),
      );

      expect(allProfileScreens, findsNothing);

      debugPrint('✅ 사용자 홈 탭 정상 이동');
      debugPrint('✅ 기존 주문내역 State 유지');

      // ------------------------------------------
      // 14. 홈 이동 완료 후 API 호출 횟수 보관
      // ------------------------------------------

      final authCountAfterHome = countRequests('/api/members/auth-check');

      final orderCountAfterHome = countRequests('/api/orders');

      final profileCountAfterHome = countRequests('/api/members/me');

      expect(profileCountAfterHome, 1);

      final preferencesAfterHome = await profile_test
          .capturePreferencesSnapshot();

      // ------------------------------------------
      // 15. 지연된 알림 중복 이동 방지 검증
      // ------------------------------------------

      for (int i = 0; i < 5; i++) {
        // 총 10초 이상 경과
        await tester.pump(const Duration(seconds: 2));

        await pumpProfileAsync(tester);

        await tester.pumpAndSettle();

        final bottomNavigation = tester.widget<BottomNavigationBar>(
          find.byType(BottomNavigationBar),
        );

        // 사용자가 선택한 홈 탭 유지
        expect(
          bottomNavigation.items[bottomNavigation.currentIndex].label,
          '홈',
        );

        // 이전 알림에 의한 주문내역 재이동 금지
        expect(find.byType(OrderListScreen), findsNothing);

        // 독립 주문내역 화면 추가 생성 금지
        expect(allOrderScreens.evaluate().length, initialOrderWidgetCount);

        // 기존 MainFeed Route 유지
        expect(observer.topRoute, same(initialRoute));

        expect(initialRoute.isCurrent, isTrue);

        // 내 정보 화면 재생성 금지
        expect(allProfileScreens, findsNothing);

        // 이전 알림에 의한 추가 인증 금지
        expect(countRequests('/api/members/auth-check'), authCountAfterHome);

        // 이전 알림에 의한 주문내역 재조회 금지
        expect(countRequests('/api/orders'), orderCountAfterHome);

        // 내 정보 추가 조회 금지
        expect(countRequests('/api/members/me'), profileCountAfterHome);

        expect(NotificationService.pendingAdminOrderNavigation, isFalse);

        expect(NotificationService.pendingOpenOrderTab, isFalse);

        debugPrint(
          '✅ ${(i + 1) * 2}초 경과: '
          '홈 화면 유지 및 이전 알림 재실행 없음',
        );
      }

      // ------------------------------------------
      // 16. 최종 세션 및 기존 화면 보호
      // ------------------------------------------

      expect(originalOrderState.mounted, isTrue);

      expect(originalMainFeedState.mounted, isTrue);

      expect(
        tester.state(find.byType(MainFeedScreen)),
        same(originalMainFeedState),
      );

      expect(cartProvider.canModifyCart, isTrue);

      expect(cartProvider.cartRefreshError, isNull);

      expect(cartProvider.isLogoutInProgressOrRecoveryPending, isFalse);

      expect(
        NotificationService.onAdminOrderNotificationTap,
        same(originalAdminCallback),
      );

      expect(
        NotificationService.onNotificationTap,
        same(originalOrderCallback),
      );

      expect(NotificationService.onNoticeTap, same(originalNoticeCallback));

      final finalPreferences = await profile_test.capturePreferencesSnapshot();

      expect(finalPreferences, equals(preferencesAfterHome));

      expect(finalPreferences, equals(beforePreferences));

      expect(tester.takeException(), isNull);

      debugPrint('✅ 10초 이상 경과 후 홈 화면 유지');
      debugPrint('✅ 이전 관리자 알림 중복 실행 없음');
      debugPrint('✅ 관리자 인증 API 추가 호출 없음');
      debugPrint('✅ 주문내역 API 추가 호출 없음');
      debugPrint('✅ 내 정보 API 총 1회 유지');
      debugPrint('✅ 기존 주문내역 State 유지');
      debugPrint('✅ 기존 MainFeed State 유지');
      debugPrint('✅ 기존 로그인 및 장바구니 세션 유지');
      debugPrint('✅ 기존 FCM 콜백 유지');

      debugPrint(
        '🎉 관리자 $notificationLabel FCM '
        '이동 보류 및 자동 처리와 중복 이동 방지 검증 완료',
      );
    });
  }

  // ==========================================
  // G. 관리자 FCM 알림 및 내 정보 화면 보호
  // ==========================================

  group('MainFeedScreen 내 정보 관리자 FCM 보호', () {
    // 153-15-6-4-4-11-6-4-9-3-2단계:
    // 기존 신규 주문 FCM 공통 함수 연결

    testWidgets('12 내 정보 화면 신규 주문 FCM 이동 보류', (tester) async {
      await expectAdminFcmProfileProtection(
        tester,
        notificationType: 'NEW_ORDER',
        targetId: '221',
        notificationLabel: '신규 주문',
      );
    });

    // ==========================================
    // 153-15-6-4-4-11-6-4-9-3-3단계:
    // 내 정보 화면 입금확인 요청 FCM 보호
    //
    // 관리자 인증 및 이동 보류
    // 내 정보 종료 후 자동 처리
    // 이전 알림 중복 실행 방지
    // 기존 화면 및 로그인 세션 보호
    // ==========================================

    testWidgets('13 내 정보 화면 입금확인 요청 FCM 이동 보류', (tester) async {
      await expectAdminFcmProfileProtection(
        tester,
        notificationType: 'PAYMENT_REQUEST',
        targetId: '222',
        notificationLabel: '입금확인 요청',
      );
    });

    // ==========================================
    // 153-15-6-4-4-11-6-4-9-5-4단계:
    // 내 정보 화면 연속 관리자 FCM 알림 보호
    //
    // 신규 주문 3건
    // 입금확인 요청 2건
    // 동일 관리자 세션 연속 이벤트 전달
    // 보류 요청 통합 처리
    // 기존 화면 및 세션 보호
    // 이전 알림 중복 실행 방지
    // ==========================================

    testWidgets('14 내 정보 화면 연속 관리자 FCM 알림 보호', (tester) async {
      await expectAdminFcmProfileProtection(
        tester,
        notificationType: 'NEW_ORDER',
        targetId: '223',
        notificationLabel: '연속 관리자 알림',
        additionalNotifications: const [
          {'type': 'PAYMENT_REQUEST', 'targetId': '224'},
          {'type': 'NEW_ORDER', 'targetId': '225'},
          {'type': 'PAYMENT_REQUEST', 'targetId': '226'},
          {'type': 'NEW_ORDER', 'targetId': '227'},
        ],
      );
    });

    // ==========================================
    // 153-15-6-4-4-11-6-4-9-6-2단계:
    // 장바구니 및 내 정보 이중 보호 테스트
    //
    // 실제 관리자 로그인 세션
    // 실제 CartProvider 품목 및 요청사항
    // 내 정보 화면 FCM 이동 보류
    // 장바구니 복귀 후 이동 계속 보류
    // 장바구니 이탈 후 자동 처리
    // ==========================================

    testWidgets('15 장바구니 및 내 정보 관리자 FCM 이중 보호', (tester) async {
      // 관리자 로그인 및 장바구니 상품 활성화
      configureTestSession(isAdmin: true);

      useCartProductFixtures = true;

      await runPersonalSettingsTest(tester, (navigatorKey, cartProvider) async {
        final observer = NotificationNavigationObserver.instance;

        final initialRoute = observer.topRoute;

        expect(initialRoute, isNotNull);
        expect(initialRoute!.isCurrent, isTrue);

        final originalMainFeedState = tester.state(find.byType(MainFeedScreen));

        // ------------------------------------------
        // 1. 기존 FCM 콜백 보관
        // ------------------------------------------

        final originalAdminCallback =
            NotificationService.onAdminOrderNotificationTap;

        final originalOrderCallback = NotificationService.onNotificationTap;

        final originalNoticeCallback = NotificationService.onNoticeTap;

        expect(originalAdminCallback, isNotNull);
        expect(originalOrderCallback, isNotNull);
        expect(originalNoticeCallback, isNotNull);

        // ------------------------------------------
        // 2. 실제 장바구니 품목 등록
        // ------------------------------------------

        await prepareCartProductFixtures(cartProvider);

        await tester.pumpAndSettle();

        final originalSavedCartJson =
            await prepareCartItemMemosAndVerifyStorage(cartProvider);

        await tester.pumpAndSettle();

        // 장바구니 메모리 데이터 복사
        List<Map<String, dynamic>> captureCartItems() {
          return cartProvider.items.map((item) {
            return <String, dynamic>{
              'itemKey': item.itemKey,
              'productId': item.productId,
              'productName': item.banchan.name,
              'optionId': item.optionId,
              'quantity': item.quantity,
              'unitPrice': item.unitPrice,
              'netWeight': item.netWeight,
              'itemMemo': item.itemMemo,
              'subtotal': item.subtotal,
              'isVisible': item.isVisible,
              'isSaleEnabled': item.isSaleEnabled,
              'hasValidPurchaseOption': item.hasValidPurchaseOption,
            };
          }).toList();
        }

        final originalCartItems = captureCartItems();

        expect(originalCartItems.length, 3);

        expect(cartProvider.totalPrice, 35000);

        expect(
          cartProvider.items.fold<int>(0, (sum, item) => sum + item.quantity),
          6,
        );

        // ------------------------------------------
        // 3. 실제 장바구니 탭 선택
        // ------------------------------------------

        final bottomNavigationFinder = find.byType(BottomNavigationBar);

        final cartTabFinder = find.descendant(
          of: bottomNavigationFinder,
          matching: find.text('장바구니'),
        );

        expect(cartTabFinder, findsOneWidget);

        await tester.tap(cartTabFinder);

        await tester.pumpAndSettle();

        final selectedNavigation = tester.widget<BottomNavigationBar>(
          bottomNavigationFinder,
        );

        final originalSelectedIndex = selectedNavigation.currentIndex;

        expect(selectedNavigation.items[originalSelectedIndex].label, '장바구니');

        // 최신 구매 옵션 조회 확인
        expect(
          requestedPaths.where((path) => path == '/api/products/options/cart'),
          isNotEmpty,
        );

        expect(cartProvider.canModifyCart, isTrue);
        expect(cartProvider.cartRefreshError, isNull);
        expect(cartProvider.hasPendingCartChanges, isFalse);

        expect(captureCartItems(), equals(originalCartItems));

        // ------------------------------------------
        // 4. 기존 로그인 및 장바구니 저장 데이터 확인
        // ------------------------------------------

        final storageKey = 'cart_member_$testMemberId';

        final prefs = await SharedPreferences.getInstance();

        await prefs.reload();

        expect(prefs.getString(storageKey), originalSavedCartJson);

        expect(prefs.getString('member_role'), 'ADMIN');
        expect(prefs.getString('member_id'), testMemberId);
        expect(prefs.getString('jwt_token'), testToken);

        final beforePreferences = await profile_test
            .capturePreferencesSnapshot();

        int countRequests(String path) {
          return requestedPaths
              .where((requestedPath) => requestedPath == path)
              .length;
        }

        expect(countRequests('/api/members/me'), 0);

        debugPrint('✅ 관리자 로그인 세션 정상 구성');
        debugPrint('✅ 장바구니 탭 정상 진입');
        debugPrint('✅ 기존 장바구니 품목 3개 유지');
        debugPrint('✅ 전체 구매 수량 6개 유지');
        debugPrint('✅ 상품금액 35000원 유지');
        debugPrint('✅ 개별 요청사항 및 저장 데이터 유지');

        // ------------------------------------------
        // 5. 장바구니 탭에서 내 정보 화면 진입
        // ------------------------------------------

        await tester.tap(find.byIcon(Icons.account_circle_outlined));

        await tester.pumpAndSettle();

        expect(observer.isTopPopupRoute, isTrue);

        await tester.tap(find.text('내 정보'));

        await tester.pump();

        await pumpUntilFound(tester, find.text('010-0000-0001'));

        final profileFinder = find.byType(MemberProfileScreen);

        final allProfileScreens = find.byType(
          MemberProfileScreen,
          skipOffstage: false,
        );

        expect(profileFinder, findsOneWidget);

        final profileRoute = ModalRoute.of(tester.element(profileFinder));

        expect(profileRoute, isNotNull);

        // 화면 전환 애니메이션 완료 대기
        for (int i = 0; i < 30; i++) {
          await pumpProfileAsync(tester);

          if (profileRoute?.animation?.status == AnimationStatus.completed) {
            break;
          }
        }

        await tester.pump();

        expect(profileRoute?.animation?.status, AnimationStatus.completed);

        expect(profileRoute?.settings.name, '/member/profile');

        expect(observer.topRoute, same(profileRoute));
        expect(profileRoute?.isCurrent, isTrue);
        expect(allProfileScreens, findsOneWidget);

        final originalProfileState = tester.state(profileFinder);

        expect(originalProfileState.mounted, isTrue);

        // 현재 관리자 회원정보 확인
        expect(find.text('테스트관리자 님'), findsOneWidget);

        expect(find.text('010-0000-0001'), findsOneWidget);

        expect(find.text('010-0000-0002'), findsNothing);

        expect(countRequests('/api/members/me'), 1);

        // 기존 MainFeed 유지
        expect(initialRoute.isActive, isTrue);
        expect(originalMainFeedState.mounted, isTrue);

        // 기존 장바구니 선택 탭 유지
        final hiddenNavigationFinder = find.byType(
          BottomNavigationBar,
          skipOffstage: false,
        );

        expect(hiddenNavigationFinder, findsOneWidget);

        expect(
          tester
              .widget<BottomNavigationBar>(hiddenNavigationFinder)
              .currentIndex,
          originalSelectedIndex,
        );

        // 기존 장바구니 데이터 보호
        expect(captureCartItems(), equals(originalCartItems));

        expect(cartProvider.totalPrice, 35000);
        expect(cartProvider.canModifyCart, isTrue);
        expect(cartProvider.cartRefreshError, isNull);
        expect(cartProvider.hasPendingCartChanges, isFalse);

        await prefs.reload();

        expect(prefs.getString(storageKey), originalSavedCartJson);

        expect(
          await profile_test.capturePreferencesSnapshot(),
          equals(beforePreferences),
        );

        // 기존 FCM 콜백 유지
        expect(
          NotificationService.onAdminOrderNotificationTap,
          same(originalAdminCallback),
        );

        expect(
          NotificationService.onNotificationTap,
          same(originalOrderCallback),
        );

        expect(NotificationService.onNoticeTap, same(originalNoticeCallback));

        expect(tester.takeException(), isNull);

        debugPrint('✅ 장바구니 탭에서 관리자 내 정보 정상 진입');
        debugPrint('✅ 관리자 회원정보 정상 표시');
        debugPrint('✅ 내 정보 API 1회 호출');
        debugPrint('✅ 기존 장바구니 선택 탭 유지');
        debugPrint('✅ 기존 MainFeed State 유지');
        debugPrint('✅ 장바구니 메모리 및 저장 데이터 유지');
        debugPrint('✅ 기존 로그인 및 FCM 콜백 유지');

        debugPrint('🎉 15번 이중 보호 테스트 초기 환경 구성 완료');

        // ==========================================
        // 153-15-6-4-4-11-6-4-9-6-3단계:
        // 관리자 신규 주문 FCM 및 내 정보 1차 보호
        //
        // 실제 Firebase 알림 클릭 이벤트 전달
        // 관리자 인증 확인
        // 내 정보 화면 이동 보류
        // 기존 장바구니 데이터 보호
        // ==========================================

        final allOrderScreens = find.byType(
          OrderListScreen,
          skipOffstage: false,
        );

        final initialOrderWidgetCount = allOrderScreens.evaluate().length;

        final initialAuthRequestCount = countRequests(
          '/api/members/auth-check',
        );

        final initialOrderRequestCount = countRequests('/api/orders');

        final initialCartOptionRequestCount = countRequests(
          '/api/products/options/cart',
        );

        // 현재 내 정보 화면 표시 상태 확인
        expect(observer.topRoute, same(profileRoute));

        expect(profileRoute?.isCurrent, isTrue);

        expect(find.byType(OrderListScreen), findsNothing);

        expect(countRequests('/api/members/me'), 1);

        // ------------------------------------------
        // 6. 실제 관리자 신규 주문 FCM 클릭 이벤트
        // ------------------------------------------

        FirebaseMessagingPlatform.onMessageOpenedApp.add(
          const RemoteMessage(data: {'type': 'NEW_ORDER', 'targetId': '228'}),
        );

        debugPrint('🔔 장바구니 및 내 정보 보호 FCM 이벤트 전달');

        await tester.pump();

        // 관리자 인증 API 처리 대기
        for (int i = 0; i < 50; i++) {
          await pumpProfileAsync(tester);

          if (countRequests('/api/members/auth-check') >
              initialAuthRequestCount) {
            break;
          }
        }

        await tester.pumpAndSettle();

        expect(
          countRequests('/api/members/auth-check'),
          greaterThan(initialAuthRequestCount),
        );

        debugPrint('✅ 관리자 신규 주문 FCM 인증 요청 확인');

        // ------------------------------------------
        // 7. 내 정보 화면 1차 보호 검증
        // ------------------------------------------

        expect(observer.topRoute, same(profileRoute));

        expect(profileRoute?.isCurrent, isTrue);

        expect(profileRoute?.isActive, isTrue);

        expect(profileFinder, findsOneWidget);

        expect(allProfileScreens, findsOneWidget);

        expect(tester.state(profileFinder), same(originalProfileState));

        expect(originalProfileState.mounted, isTrue);

        expect(find.text('테스트관리자 님'), findsOneWidget);

        expect(find.text('010-0000-0001'), findsOneWidget);

        expect(find.text('010-0000-0002'), findsNothing);

        expect(countRequests('/api/members/me'), 1);

        // 주문내역 강제 이동 및 독립 화면 생성 금지
        expect(find.byType(OrderListScreen), findsNothing);

        expect(allOrderScreens.evaluate().length, initialOrderWidgetCount);

        expect(countRequests('/api/orders'), initialOrderRequestCount);

        debugPrint('✅ FCM 수신 후 기존 내 정보 화면 유지');
        debugPrint('✅ 기존 내 정보 Route 및 State 유지');
        debugPrint('✅ 주문내역 강제 이동 없음');
        debugPrint('✅ 독립 주문내역 화면 추가 생성 없음');
        debugPrint('✅ 주문내역 API 추가 호출 없음');

        // ------------------------------------------
        // 8. 기존 장바구니 및 MainFeed 보호
        // ------------------------------------------

        expect(initialRoute.isActive, isTrue);

        expect(originalMainFeedState.mounted, isTrue);

        expect(
          tester.state(find.byType(MainFeedScreen, skipOffstage: false)),
          same(originalMainFeedState),
        );

        expect(
          tester
              .widget<BottomNavigationBar>(hiddenNavigationFinder)
              .currentIndex,
          originalSelectedIndex,
        );

        expect(captureCartItems(), equals(originalCartItems));

        expect(cartProvider.items.length, 3);

        expect(cartProvider.totalPrice, 35000);

        expect(
          cartProvider.items.fold<int>(0, (sum, item) => sum + item.quantity),
          6,
        );

        expect(cartProvider.canModifyCart, isTrue);

        expect(cartProvider.cartRefreshError, isNull);

        expect(cartProvider.hasPendingCartChanges, isFalse);

        expect(
          countRequests('/api/products/options/cart'),
          initialCartOptionRequestCount,
        );

        await prefs.reload();

        expect(prefs.getString(storageKey), originalSavedCartJson);

        expect(
          await profile_test.capturePreferencesSnapshot(),
          equals(beforePreferences),
        );

        debugPrint('✅ 기존 장바구니 선택 탭 유지');
        debugPrint('✅ 기존 장바구니 품목 및 수량 유지');
        debugPrint('✅ 기존 장바구니 상품금액 유지');
        debugPrint('✅ 기존 개별 요청사항 유지');
        debugPrint('✅ 기존 회원별 저장 JSON 완전 일치');
        debugPrint('✅ 불필요한 구매 옵션 API 추가 호출 없음');

        // ------------------------------------------
        // 9. 지연된 FCM 강제 이동 여부 확인
        // ------------------------------------------

        for (int i = 1; i <= 5; i++) {
          await tester.pump(const Duration(seconds: 2));

          await pumpProfileAsync(tester);

          await tester.pumpAndSettle();

          expect(observer.topRoute, same(profileRoute));

          expect(profileRoute?.isCurrent, isTrue);

          expect(allProfileScreens, findsOneWidget);

          expect(tester.state(profileFinder), same(originalProfileState));

          expect(find.text('010-0000-0001'), findsOneWidget);

          expect(
            tester
                .widget<BottomNavigationBar>(hiddenNavigationFinder)
                .currentIndex,
            originalSelectedIndex,
          );

          expect(find.byType(OrderListScreen), findsNothing);

          expect(allOrderScreens.evaluate().length, initialOrderWidgetCount);

          expect(countRequests('/api/orders'), initialOrderRequestCount);

          expect(countRequests('/api/members/me'), 1);

          expect(captureCartItems(), equals(originalCartItems));

          debugPrint(
            '✅ ${i * 2}초 경과: '
            '내 정보 및 장바구니 보호 유지',
          );
        }

        // ------------------------------------------
        // 10. 1차 보호 최종 검증
        // ------------------------------------------

        await prefs.reload();

        expect(prefs.getString(storageKey), originalSavedCartJson);

        expect(
          await profile_test.capturePreferencesSnapshot(),
          equals(beforePreferences),
        );

        expect(
          NotificationService.onAdminOrderNotificationTap,
          same(originalAdminCallback),
        );

        expect(
          NotificationService.onNotificationTap,
          same(originalOrderCallback),
        );

        expect(NotificationService.onNoticeTap, same(originalNoticeCallback));

        expect(
          countRequests('/api/products/options/cart'),
          initialCartOptionRequestCount,
        );

        expect(cartProvider.canModifyCart, isTrue);

        expect(cartProvider.cartRefreshError, isNull);

        expect(cartProvider.hasPendingCartChanges, isFalse);

        expect(tester.takeException(), isNull);

        debugPrint('✅ 10초 이상 내 정보 화면 보호 유지');
        debugPrint('✅ 기존 장바구니 데이터 완전 유지');
        debugPrint('✅ 기존 로그인 세션 유지');
        debugPrint('✅ 기존 FCM 콜백 유지');

        debugPrint('🎉 15번 관리자 FCM 내 정보 1차 보호 검증 완료');

        // ==========================================
        // 153-15-6-4-4-11-6-4-9-6-4단계:
        // 내 정보 종료 및 장바구니 2차 보호
        //
        // 기존 내 정보 화면 정상 종료
        // 기존 장바구니 탭 정상 복귀
        // 관리자 FCM 이동 계속 보류
        // 기존 장바구니 데이터 완전 보호
        // ==========================================

        // ------------------------------------------
        // 11. 실제 내 정보 확인 버튼 선택
        // ------------------------------------------

        final confirmButton = find.widgetWithText(ElevatedButton, '확인');

        await tester.ensureVisible(confirmButton);

        await tester.pump();

        expect(confirmButton.hitTestable(), findsOneWidget);

        await tester.tap(confirmButton);

        // 내 정보 화면 완전 종료 대기
        for (int i = 0; i < 50; i++) {
          await pumpProfileAsync(tester);

          if (allProfileScreens.evaluate().isEmpty && initialRoute.isCurrent) {
            break;
          }
        }

        await tester.pumpAndSettle();

        // 내 정보 화면 정상 종료 확인
        expect(allProfileScreens, findsNothing);

        expect(profileRoute?.isActive, isFalse);

        expect(originalProfileState.mounted, isFalse);

        expect(observer.topRoute, same(initialRoute));

        expect(initialRoute.isCurrent, isTrue);

        expect(initialRoute.isActive, isTrue);

        expect(observer.isTopPopupRoute, isFalse);

        debugPrint('✅ 내 정보 화면 정상 종료');
        debugPrint('✅ 기존 내 정보 Route 및 State 정상 해제');
        debugPrint('✅ 기존 MainFeed Route 정상 복귀');

        // ------------------------------------------
        // 12. 기존 장바구니 탭 복귀 확인
        // ------------------------------------------

        final restoredNavigation = tester.widget<BottomNavigationBar>(
          bottomNavigationFinder,
        );

        expect(restoredNavigation.currentIndex, originalSelectedIndex);

        expect(
          restoredNavigation.items[restoredNavigation.currentIndex].label,
          '장바구니',
        );

        expect(
          tester.state(find.byType(MainFeedScreen)),
          same(originalMainFeedState),
        );

        final restoredCartProvider = tester
            .element(find.byType(MainFeedScreen))
            .read<CartProvider>();

        expect(restoredCartProvider, same(cartProvider));

        debugPrint('✅ 기존 장바구니 탭 정상 복귀');
        debugPrint('✅ 기존 MainFeed State 유지');
        debugPrint('✅ 기존 CartProvider 객체 유지');

        // ------------------------------------------
        // 13. 관리자 FCM 이동 계속 보류 확인
        // ------------------------------------------

        expect(find.byType(OrderListScreen), findsNothing);

        expect(allOrderScreens.evaluate().length, initialOrderWidgetCount);

        expect(countRequests('/api/orders'), initialOrderRequestCount);

        expect(countRequests('/api/members/me'), 1);

        debugPrint('✅ 내 정보 종료 후 주문내역 강제 이동 없음');
        debugPrint('✅ 독립 주문내역 화면 추가 생성 없음');
        debugPrint('✅ 주문내역 API 추가 호출 없음');
        debugPrint('✅ 내 정보 API 총 1회 유지');
        debugPrint('✅ 장바구니 2차 보호 정상 작동');

        // ------------------------------------------
        // 14. 기존 장바구니 데이터 보호 확인
        // ------------------------------------------

        expect(captureCartItems(), equals(originalCartItems));

        expect(cartProvider.items.length, 3);

        expect(cartProvider.totalPrice, 35000);

        expect(
          cartProvider.items.fold<int>(0, (sum, item) => sum + item.quantity),
          6,
        );

        expect(cartProvider.canModifyCart, isTrue);

        expect(cartProvider.cartRefreshError, isNull);

        expect(cartProvider.hasPendingCartChanges, isFalse);

        await prefs.reload();

        expect(prefs.getString(storageKey), originalSavedCartJson);

        expect(
          await profile_test.capturePreferencesSnapshot(),
          equals(beforePreferences),
        );

        debugPrint('✅ 장바구니 품목 3개 유지');
        debugPrint('✅ 전체 구매 수량 6개 유지');
        debugPrint('✅ 상품금액 35000원 유지');
        debugPrint('✅ 구매 옵션별 개별 요청사항 유지');
        debugPrint('✅ 회원별 장바구니 저장 JSON 완전 일치');

        // ------------------------------------------
        // 15. 지연된 주문내역 강제 이동 방지
        // ------------------------------------------

        final cartProtectionAuthRequestCount = countRequests(
          '/api/members/auth-check',
        );

        final cartProtectionOptionRequestCount = countRequests(
          '/api/products/options/cart',
        );

        for (int i = 1; i <= 5; i++) {
          await tester.pump(const Duration(seconds: 2));

          await pumpProfileAsync(tester);

          await tester.pumpAndSettle();

          expect(observer.topRoute, same(initialRoute));

          expect(initialRoute.isCurrent, isTrue);

          expect(allProfileScreens, findsNothing);

          final currentNavigation = tester.widget<BottomNavigationBar>(
            bottomNavigationFinder,
          );

          expect(currentNavigation.currentIndex, originalSelectedIndex);

          expect(
            currentNavigation.items[currentNavigation.currentIndex].label,
            '장바구니',
          );

          expect(find.byType(OrderListScreen), findsNothing);

          expect(allOrderScreens.evaluate().length, initialOrderWidgetCount);

          expect(countRequests('/api/orders'), initialOrderRequestCount);

          expect(countRequests('/api/members/me'), 1);

          expect(captureCartItems(), equals(originalCartItems));

          expect(cartProvider.canModifyCart, isTrue);

          expect(cartProvider.cartRefreshError, isNull);

          expect(cartProvider.hasPendingCartChanges, isFalse);

          debugPrint(
            '✅ ${i * 2}초 경과: '
            '장바구니 유지 및 주문내역 이동 보류',
          );
        }

        // ------------------------------------------
        // 16. 장바구니 2차 보호 최종 검증
        // ------------------------------------------

        expect(
          countRequests('/api/members/auth-check'),
          cartProtectionAuthRequestCount,
        );

        expect(
          countRequests('/api/products/options/cart'),
          cartProtectionOptionRequestCount,
        );

        expect(countRequests('/api/orders'), initialOrderRequestCount);

        expect(countRequests('/api/members/me'), 1);

        expect(captureCartItems(), equals(originalCartItems));

        await prefs.reload();

        expect(prefs.getString(storageKey), originalSavedCartJson);

        expect(
          await profile_test.capturePreferencesSnapshot(),
          equals(beforePreferences),
        );

        expect(
          NotificationService.onAdminOrderNotificationTap,
          same(originalAdminCallback),
        );

        expect(
          NotificationService.onNotificationTap,
          same(originalOrderCallback),
        );

        expect(NotificationService.onNoticeTap, same(originalNoticeCallback));

        expect(
          tester.state(find.byType(MainFeedScreen)),
          same(originalMainFeedState),
        );

        expect(tester.takeException(), isNull);

        debugPrint('✅ 10초 이상 장바구니 2차 보호 유지');
        debugPrint('✅ 관리자 인증 API 추가 호출 없음');
        debugPrint('✅ 구매 옵션 API 추가 호출 없음');
        debugPrint('✅ 주문내역 API 추가 호출 없음');
        debugPrint('✅ 내 정보 API 총 1회 유지');
        debugPrint('✅ 기존 장바구니 데이터 완전 유지');
        debugPrint('✅ 기존 로그인 세션 유지');
        debugPrint('✅ 기존 FCM 콜백 유지');

        debugPrint('🎉 15번 내 정보 종료 및 장바구니 2차 보호 검증 완료');

        // ==========================================
        // 153-15-6-4-4-11-6-4-9-6-5단계:
        // 장바구니 이탈 후 보류 알림 자동 처리
        //
        // 사용자 홈 탭 선택
        // 장바구니 작업 보호 해제
        // 보류된 관리자 세션 재검증
        // 기존 주문내역 탭 자동 이동
        // 기존 장바구니 데이터 보호
        // ==========================================

        // ------------------------------------------
        // 17. 자동 처리 이전 상태 확인
        // ------------------------------------------

        final beforeReleaseAuthRequestCount = countRequests(
          '/api/members/auth-check',
        );

        final beforeReleaseOrderRequestCount = countRequests('/api/orders');

        expect(observer.topRoute, same(initialRoute));

        expect(initialRoute.isCurrent, isTrue);

        expect(allProfileScreens, findsNothing);

        expect(find.byType(OrderListScreen), findsNothing);

        expect(beforeReleaseOrderRequestCount, initialOrderRequestCount);

        expect(
          tester
              .widget<BottomNavigationBar>(bottomNavigationFinder)
              .currentIndex,
          originalSelectedIndex,
        );

        expect(captureCartItems(), equals(originalCartItems));

        // 기존 주문내역 State 보관
        expect(allOrderScreens, findsOneWidget);

        final originalOrderStateBeforeRelease = tester.state(allOrderScreens);

        expect(originalOrderStateBeforeRelease.mounted, isTrue);

        debugPrint('✅ 장바구니 이탈 전 보호 상태 확인');

        // ------------------------------------------
        // 18. 실제 사용자 홈 탭 선택
        // ------------------------------------------

        final homeTabFinder = find.descendant(
          of: bottomNavigationFinder,
          matching: find.text('홈'),
        );

        expect(homeTabFinder, findsOneWidget);

        await tester.tap(homeTabFinder);

        debugPrint('✅ 사용자 홈 탭 선택');
        debugPrint('🔄 보류된 관리자 FCM 자동 처리 대기');

        await tester.pump();

        // 보류 요청 재검증 및 주문내역 조회 대기
        for (int i = 0; i < 50; i++) {
          await pumpProfileAsync(tester);

          if (find.byType(OrderListScreen).evaluate().isNotEmpty &&
              countRequests('/api/orders') > beforeReleaseOrderRequestCount) {
            break;
          }
        }

        await tester.pumpAndSettle();

        // ------------------------------------------
        // 19. 보류 관리자 세션 재검증 확인
        // ------------------------------------------

        expect(
          countRequests('/api/members/auth-check'),
          greaterThan(beforeReleaseAuthRequestCount),
        );

        debugPrint('✅ 보류된 관리자 세션 재검증 확인');

        // ------------------------------------------
        // 20. 기존 주문내역 탭 자동 이동 확인
        // ------------------------------------------

        final processedNavigation = tester.widget<BottomNavigationBar>(
          bottomNavigationFinder,
        );

        expect(
          processedNavigation.items[processedNavigation.currentIndex].label,
          '주문내역',
        );

        expect(processedNavigation.currentIndex, isNot(originalSelectedIndex));

        expect(find.byType(OrderListScreen), findsOneWidget);

        expect(allOrderScreens.evaluate().length, initialOrderWidgetCount);

        expect(
          tester.state(find.byType(OrderListScreen)),
          same(originalOrderStateBeforeRelease),
        );

        expect(originalOrderStateBeforeRelease.mounted, isTrue);

        expect(
          countRequests('/api/orders'),
          greaterThan(beforeReleaseOrderRequestCount),
        );

        expect(countRequests('/api/members/me'), 1);

        debugPrint('✅ 장바구니 이탈 후 주문내역 자동 이동');
        debugPrint('✅ 기존 주문내역 탭 정상 선택');
        debugPrint('✅ 기존 주문내역 State 유지');
        debugPrint('✅ 최신 주문내역 API 재조회');
        debugPrint('✅ 독립 주문내역 화면 추가 생성 없음');

        // ------------------------------------------
        // 21. 기존 MainFeed 및 Route 보호
        // ------------------------------------------

        expect(observer.topRoute, same(initialRoute));

        expect(initialRoute.isCurrent, isTrue);

        expect(initialRoute.isActive, isTrue);

        expect(observer.isTopPopupRoute, isFalse);

        expect(allProfileScreens, findsNothing);

        expect(originalProfileState.mounted, isFalse);

        expect(
          tester.state(find.byType(MainFeedScreen)),
          same(originalMainFeedState),
        );

        expect(originalMainFeedState.mounted, isTrue);

        final processedCartProvider = tester
            .element(find.byType(MainFeedScreen))
            .read<CartProvider>();

        expect(processedCartProvider, same(cartProvider));

        debugPrint('✅ 기존 MainFeed Route 유지');
        debugPrint('✅ 기존 MainFeed State 유지');
        debugPrint('✅ 기존 CartProvider 객체 유지');

        // ------------------------------------------
        // 22. 자동 처리 이후 장바구니 데이터 보호
        // ------------------------------------------

        expect(captureCartItems(), equals(originalCartItems));

        expect(cartProvider.items.length, 3);

        expect(cartProvider.totalPrice, 35000);

        expect(
          cartProvider.items.fold<int>(0, (sum, item) => sum + item.quantity),
          6,
        );

        expect(cartProvider.canModifyCart, isTrue);

        expect(cartProvider.cartRefreshError, isNull);

        expect(cartProvider.hasPendingCartChanges, isFalse);

        await prefs.reload();

        expect(prefs.getString(storageKey), originalSavedCartJson);

        expect(
          await profile_test.capturePreferencesSnapshot(),
          equals(beforePreferences),
        );

        debugPrint('✅ 자동 이동 후 장바구니 품목 3개 유지');
        debugPrint('✅ 전체 구매 수량 6개 유지');
        debugPrint('✅ 상품금액 35000원 유지');
        debugPrint('✅ 구매 옵션별 개별 요청사항 유지');
        debugPrint('✅ 회원별 저장 JSON 완전 일치');
        debugPrint('✅ 기존 로그인 세션 유지');

        // ------------------------------------------
        // 23. 기존 FCM 콜백 및 전역 요청 확인
        // ------------------------------------------

        expect(
          NotificationService.onAdminOrderNotificationTap,
          same(originalAdminCallback),
        );

        expect(
          NotificationService.onNotificationTap,
          same(originalOrderCallback),
        );

        expect(NotificationService.onNoticeTap, same(originalNoticeCallback));

        expect(NotificationService.pendingAdminOrderNavigation, isFalse);

        expect(NotificationService.pendingOpenOrderTab, isFalse);

        expect(tester.takeException(), isNull);

        debugPrint('✅ 기존 FCM 콜백 유지');
        debugPrint('✅ FCM 전역 이동 요청 초기화 확인');
        debugPrint('✅ 내 정보 API 총 1회 유지');

        debugPrint('🎉 15번 장바구니 이탈 후 보류 알림 자동 처리 검증 완료');

        // ==========================================
        // 153-15-6-4-4-11-6-4-9-6-6단계:
        // 장바구니 재진입 및 중복 이동 최종 검증
        //
        // 보류된 관리자 알림 처리 완료
        // 기존 장바구니 재진입
        // 기존 품목 및 개별 요청사항 유지
        // 홈 탭 재선택 후 이전 알림 재실행 방지
        // 기존 로그인 및 FCM 콜백 유지
        // ==========================================

        // ------------------------------------------
        // 24. 보류 알림 처리 완료 상태 보관
        // ------------------------------------------

        final completedAuthRequestCount = countRequests(
          '/api/members/auth-check',
        );

        final completedOrderRequestCount = countRequests('/api/orders');

        expect(find.byType(OrderListScreen), findsOneWidget);

        expect(
          tester.state(find.byType(OrderListScreen)),
          same(originalOrderStateBeforeRelease),
        );

        expect(NotificationService.pendingAdminOrderNavigation, isFalse);

        expect(NotificationService.pendingOpenOrderTab, isFalse);

        expect(countRequests('/api/members/me'), 1);

        debugPrint('✅ 보류 관리자 알림 처리 완료 상태 확인');

        // ------------------------------------------
        // 25. 실제 장바구니 탭 재진입
        // ------------------------------------------

        await tester.tap(cartTabFinder);

        await tester.pumpAndSettle();

        await pumpProfileAsync(tester);

        await tester.pumpAndSettle();

        final reopenedCartNavigation = tester.widget<BottomNavigationBar>(
          bottomNavigationFinder,
        );

        expect(reopenedCartNavigation.currentIndex, originalSelectedIndex);

        expect(
          reopenedCartNavigation
              .items[reopenedCartNavigation.currentIndex]
              .label,
          '장바구니',
        );

        expect(observer.topRoute, same(initialRoute));

        expect(initialRoute.isCurrent, isTrue);

        expect(allProfileScreens, findsNothing);

        expect(find.byType(OrderListScreen), findsNothing);

        expect(allOrderScreens.evaluate().length, initialOrderWidgetCount);

        expect(
          tester.state(allOrderScreens),
          same(originalOrderStateBeforeRelease),
        );

        expect(originalOrderStateBeforeRelease.mounted, isTrue);

        expect(
          tester.state(find.byType(MainFeedScreen)),
          same(originalMainFeedState),
        );

        final reopenedCartProvider = tester
            .element(find.byType(MainFeedScreen))
            .read<CartProvider>();

        expect(reopenedCartProvider, same(cartProvider));

        debugPrint('✅ 기존 장바구니 탭 정상 재진입');
        debugPrint('✅ 기존 주문내역 State 유지');
        debugPrint('✅ 기존 MainFeed State 유지');
        debugPrint('✅ 기존 CartProvider 객체 유지');

        // ------------------------------------------
        // 26. 장바구니 재진입 후 데이터 검증
        // ------------------------------------------

        expect(captureCartItems(), equals(originalCartItems));

        expect(cartProvider.items.length, 3);

        expect(cartProvider.totalPrice, 35000);

        expect(
          cartProvider.items.fold<int>(0, (sum, item) => sum + item.quantity),
          6,
        );

        expect(cartProvider.canModifyCart, isTrue);

        expect(cartProvider.cartRefreshError, isNull);

        expect(cartProvider.hasPendingCartChanges, isFalse);

        await cartProvider.waitForCartSave(storageKey: storageKey);

        await prefs.reload();

        expect(prefs.getString(storageKey), originalSavedCartJson);

        expect(
          await profile_test.capturePreferencesSnapshot(),
          equals(beforePreferences),
        );

        expect(countRequests('/api/orders'), completedOrderRequestCount);

        expect(
          countRequests('/api/members/auth-check'),
          completedAuthRequestCount,
        );

        expect(countRequests('/api/members/me'), 1);

        debugPrint('✅ 장바구니 재진입 후 품목 3개 유지');
        debugPrint('✅ 전체 구매 수량 6개 유지');
        debugPrint('✅ 상품금액 35000원 유지');
        debugPrint('✅ 구매 옵션별 개별 요청사항 유지');
        debugPrint('✅ 회원별 장바구니 저장 JSON 완전 일치');
        debugPrint('✅ 이전 관리자 알림 재실행 없음');

        // ------------------------------------------
        // 27. 실제 홈 탭 재선택
        // ------------------------------------------

        await tester.tap(homeTabFinder);

        await tester.pumpAndSettle();

        await pumpProfileAsync(tester);

        await tester.pumpAndSettle();

        final finalHomeNavigation = tester.widget<BottomNavigationBar>(
          bottomNavigationFinder,
        );

        final finalHomeIndex = finalHomeNavigation.currentIndex;

        expect(finalHomeNavigation.items[finalHomeIndex].label, '홈');

        expect(observer.topRoute, same(initialRoute));

        expect(initialRoute.isCurrent, isTrue);

        expect(find.byType(OrderListScreen), findsNothing);

        expect(allProfileScreens, findsNothing);

        expect(countRequests('/api/orders'), completedOrderRequestCount);

        expect(
          countRequests('/api/members/auth-check'),
          completedAuthRequestCount,
        );

        expect(countRequests('/api/members/me'), 1);

        debugPrint('✅ 장바구니 재진입 후 홈 탭 정상 이동');
        debugPrint('✅ 이전 보류 알림 중복 이동 없음');

        // 정상적인 탭 이동 및 상품 갱신 이후
        // 안정된 상태의 API 호출 횟수 보관
        final finalAuthRequestCount = countRequests('/api/members/auth-check');

        final finalOrderRequestCount = countRequests('/api/orders');

        final finalProfileRequestCount = countRequests('/api/members/me');

        final finalCartOptionRequestCount = countRequests(
          '/api/products/options/cart',
        );

        // ------------------------------------------
        // 28. 지연된 이전 알림 재실행 방지
        // ------------------------------------------

        for (int i = 1; i <= 5; i++) {
          await tester.pump(const Duration(seconds: 2));

          await pumpProfileAsync(tester);

          await tester.pumpAndSettle();

          final currentNavigation = tester.widget<BottomNavigationBar>(
            bottomNavigationFinder,
          );

          expect(currentNavigation.currentIndex, finalHomeIndex);

          expect(
            currentNavigation.items[currentNavigation.currentIndex].label,
            '홈',
          );

          expect(observer.topRoute, same(initialRoute));

          expect(initialRoute.isCurrent, isTrue);

          expect(allProfileScreens, findsNothing);

          expect(find.byType(OrderListScreen), findsNothing);

          expect(allOrderScreens.evaluate().length, initialOrderWidgetCount);

          expect(
            tester.state(allOrderScreens),
            same(originalOrderStateBeforeRelease),
          );

          expect(
            countRequests('/api/members/auth-check'),
            finalAuthRequestCount,
          );

          expect(countRequests('/api/orders'), finalOrderRequestCount);

          expect(countRequests('/api/members/me'), finalProfileRequestCount);

          expect(
            countRequests('/api/products/options/cart'),
            finalCartOptionRequestCount,
          );

          expect(captureCartItems(), equals(originalCartItems));

          expect(NotificationService.pendingAdminOrderNavigation, isFalse);

          expect(NotificationService.pendingOpenOrderTab, isFalse);

          debugPrint(
            '✅ ${i * 2}초 경과: '
            '홈 화면 유지 및 이전 알림 재실행 없음',
          );
        }

        // ------------------------------------------
        // 29. 기존 장바구니 및 저장 데이터 최종 검증
        // ------------------------------------------

        expect(captureCartItems(), equals(originalCartItems));

        expect(cartProvider.items.length, 3);

        expect(cartProvider.totalPrice, 35000);

        expect(
          cartProvider.items.fold<int>(0, (sum, item) => sum + item.quantity),
          6,
        );

        expect(cartProvider.canModifyCart, isTrue);

        expect(cartProvider.cartRefreshError, isNull);

        expect(cartProvider.hasPendingCartChanges, isFalse);

        await cartProvider.waitForCartSave(storageKey: storageKey);

        await prefs.reload();

        expect(prefs.getString(storageKey), originalSavedCartJson);

        expect(
          await profile_test.capturePreferencesSnapshot(),
          equals(beforePreferences),
        );

        debugPrint('✅ 최종 장바구니 품목 3개 유지');
        debugPrint('✅ 최종 전체 구매 수량 6개 유지');
        debugPrint('✅ 최종 상품금액 35000원 유지');
        debugPrint('✅ 최종 개별 요청사항 3건 유지');
        debugPrint('✅ 최종 회원별 저장 JSON 완전 일치');
        debugPrint('✅ 기존 로그인 세션 완전 유지');

        // ------------------------------------------
        // 30. 기존 화면 및 FCM 콜백 최종 검증
        // ------------------------------------------

        expect(
          tester.state(find.byType(MainFeedScreen)),
          same(originalMainFeedState),
        );

        expect(originalMainFeedState.mounted, isTrue);

        expect(originalOrderStateBeforeRelease.mounted, isTrue);

        expect(originalProfileState.mounted, isFalse);

        expect(allProfileScreens, findsNothing);

        final finalCartProvider = tester
            .element(find.byType(MainFeedScreen))
            .read<CartProvider>();

        expect(finalCartProvider, same(cartProvider));

        expect(
          NotificationService.onAdminOrderNotificationTap,
          same(originalAdminCallback),
        );

        expect(
          NotificationService.onNotificationTap,
          same(originalOrderCallback),
        );

        expect(NotificationService.onNoticeTap, same(originalNoticeCallback));

        expect(NotificationService.pendingAdminOrderNavigation, isFalse);

        expect(NotificationService.pendingOpenOrderTab, isFalse);

        expect(
          countRequests('/api/members/auth-check'),
          completedAuthRequestCount,
        );

        expect(countRequests('/api/orders'), completedOrderRequestCount);

        expect(countRequests('/api/members/me'), 1);

        expect(unexpectedRequests, isEmpty);

        expect(tester.takeException(), isNull);

        debugPrint('✅ 10초 이상 홈 화면 유지');
        debugPrint('✅ 이전 관리자 알림 중복 실행 없음');
        debugPrint('✅ 관리자 인증 API 추가 호출 없음');
        debugPrint('✅ 주문내역 API 추가 호출 없음');
        debugPrint('✅ 내 정보 API 총 1회 유지');
        debugPrint('✅ 기존 MainFeed State 유지');
        debugPrint('✅ 기존 주문내역 State 유지');
        debugPrint('✅ 기존 CartProvider 객체 유지');
        debugPrint('✅ 기존 FCM 콜백 유지');
        debugPrint('✅ FCM 전역 이동 요청 초기화 유지');

        debugPrint('🎉 15번 장바구니 재진입 및 중복 이동 최종 검증 완료');

        debugPrint('🎉 15번 장바구니 및 내 정보 관리자 FCM 이중 보호 전체 검증 완료');
      });
    });
  });

  // ====================================================
  // H. 고객 계정 관리자 FCM 차단 검증
  //
  // 153-15-6-4-4-11-6-4-9-7-2단계:
  // 일반 고객 로그인 및 내 정보 초기 환경 구성
  //
  // 일반 고객 계정 관리자 알림 처리 금지
  // 기존 고객 회원정보 보호
  // 기존 고객용 FCM 기능 보호
  // 실제 서버 및 DB 변경 없음
  // ====================================================

  group('MainFeedScreen 내 정보 고객 계정 관리자 FCM 차단', () {
    testWidgets('16 고객 내 정보 화면 관리자 FCM 차단', (tester) async {
      // 일반 고객 로그인 세션 명시적 구성
      configureTestSession(isAdmin: false);

      await runPersonalSettingsTest(tester, (navigatorKey, cartProvider) async {
        final observer = NotificationNavigationObserver.instance;

        final initialRoute = observer.topRoute;

        expect(initialRoute, isNotNull);
        expect(initialRoute!.isCurrent, isTrue);

        final originalMainFeedState = tester.state(find.byType(MainFeedScreen));

        // ------------------------------------------
        // 1. 일반 고객 로그인 세션 확인
        // ------------------------------------------

        final prefs = await SharedPreferences.getInstance();

        await prefs.reload();

        expect(testMemberRole, 'CUSTOMER');

        expect(testMemberId, profile_test.customerMemberId);

        expect(testToken, profile_test.customerToken);

        expect(prefs.getString('member_id'), profile_test.customerMemberId);

        expect(prefs.getString('member_name'), '테스트손님');

        expect(prefs.getString('member_role'), 'CUSTOMER');

        expect(prefs.getString('jwt_token'), profile_test.customerToken);

        expect(
          AuthService.extractMemberIdFromJwt(testToken),
          profile_test.customerMemberId,
        );

        // 일반 고객 관리자센터 접근 버튼 미표시
        expect(find.byIcon(Icons.admin_panel_settings), findsNothing);

        expect(find.byIcon(Icons.account_circle_outlined), findsOneWidget);

        debugPrint('✅ 일반 고객 로그인 세션 정상 구성');
        debugPrint('✅ 고객 회원번호 및 JWT 일치 확인');
        debugPrint('✅ 일반 고객 관리자센터 버튼 미표시');

        // ------------------------------------------
        // 2. 기존 FCM 콜백 및 저장 데이터 보관
        // ------------------------------------------

        final originalAdminCallback =
            NotificationService.onAdminOrderNotificationTap;

        final originalOrderCallback = NotificationService.onNotificationTap;

        final originalNoticeCallback = NotificationService.onNoticeTap;

        // 기존 고객용 FCM 콜백 정상 등록 확인
        expect(originalOrderCallback, isNotNull);

        expect(originalNoticeCallback, isNotNull);

        final beforePreferences = await profile_test
            .capturePreferencesSnapshot();

        expect(cartProvider.items, isEmpty);

        expect(cartProvider.canModifyCart, isTrue);

        expect(cartProvider.cartRefreshError, isNull);

        expect(cartProvider.hasPendingCartChanges, isFalse);

        expect(NotificationService.pendingAdminOrderNavigation, isFalse);

        expect(NotificationService.pendingOpenOrderTab, isFalse);

        debugPrint('✅ 기존 고객용 FCM 콜백 정상 등록');
        debugPrint('✅ 기존 로그인 및 장바구니 세션 확인');
        debugPrint('✅ 기존 FCM 이동 요청 없음');

        // ------------------------------------------
        // 3. 기존 하단 메뉴 및 주문내역 State 보관
        // ------------------------------------------

        final bottomNavigationFinder = find.byType(BottomNavigationBar);

        expect(bottomNavigationFinder, findsOneWidget);

        final originalNavigation = tester.widget<BottomNavigationBar>(
          bottomNavigationFinder,
        );

        final originalSelectedIndex = originalNavigation.currentIndex;

        expect(originalNavigation.items[originalSelectedIndex].label, '홈');

        final allOrderScreens = find.byType(
          OrderListScreen,
          skipOffstage: false,
        );

        final initialOrderWidgetCount = allOrderScreens.evaluate().length;

        expect(allOrderScreens, findsOneWidget);

        final originalOrderState = tester.state(allOrderScreens);

        expect(originalOrderState.mounted, isTrue);

        expect(find.byType(OrderListScreen), findsNothing);

        final allProfileScreens = find.byType(
          MemberProfileScreen,
          skipOffstage: false,
        );

        expect(allProfileScreens, findsNothing);

        int countRequests(String path) {
          return requestedPaths
              .where((requestedPath) => requestedPath == path)
              .length;
        }

        expect(countRequests('/api/members/me'), 0);

        debugPrint('✅ 기존 홈 탭 정상 선택');
        debugPrint('✅ 기존 주문내역 State 보관');
        debugPrint('✅ 내 정보 진입 전 API 호출 없음');

        // ------------------------------------------
        // 4. 실제 개인 설정 메뉴 내 정보 진입
        // ------------------------------------------

        await tester.tap(find.byIcon(Icons.account_circle_outlined));

        await tester.pumpAndSettle();

        expect(observer.isTopPopupRoute, isTrue);

        expect(find.text('내 정보'), findsOneWidget);

        expect(countRequests('/api/members/me'), 0);

        await tester.tap(find.text('내 정보'));

        await tester.pump();

        await pumpUntilFound(tester, find.text('010-0000-0002'));

        expect(find.byType(MemberProfileScreen), findsOneWidget);

        final profileRoute = ModalRoute.of(
          tester.element(find.byType(MemberProfileScreen)),
        );

        expect(profileRoute, isNotNull);

        for (int i = 0; i < 30; i++) {
          await pumpProfileAsync(tester);

          if (profileRoute?.animation?.status == AnimationStatus.completed) {
            break;
          }
        }

        await tester.pumpAndSettle();

        expect(profileRoute?.animation?.status, AnimationStatus.completed);

        expect(profileRoute?.settings.name, '/member/profile');

        expect(profileRoute?.isCurrent, isTrue);

        expect(profileRoute?.isActive, isTrue);

        expect(observer.topRoute, same(profileRoute));

        expect(observer.isTopPopupRoute, isFalse);

        expect(navigatorKey.currentState!.canPop(), isTrue);

        expect(allProfileScreens, findsOneWidget);

        final originalProfileState = tester.state(
          find.byType(MemberProfileScreen),
        );

        expect(originalProfileState.mounted, isTrue);

        debugPrint('✅ 고객 개인 설정 내 정보 정상 진입');
        debugPrint('✅ 내 정보 Route 및 State 정상 생성');

        // ------------------------------------------
        // 5. 고객 회원정보 및 개인정보 보호 확인
        // ------------------------------------------

        expect(find.text('내 정보'), findsOneWidget);

        expect(find.text('테스트손님'), findsOneWidget);

        expect(find.text('테스트손님 님'), findsOneWidget);

        expect(find.text('010-0000-0002'), findsOneWidget);

        expect(find.text('기본 회원정보'), findsOneWidget);

        // 관리자 개인정보 노출 금지
        expect(find.text('테스트관리자'), findsNothing);

        expect(find.text('010-0000-0001'), findsNothing);

        expect(countRequests('/api/members/me'), 1);

        debugPrint('✅ 고객 회원정보 정상 표시');
        debugPrint('✅ 관리자 회원정보 노출 없음');
        debugPrint('✅ 내 정보 API 1회 호출');

        // ------------------------------------------
        // 6. 관리자 FCM 전달 전 기존 화면 보호 확인
        // ------------------------------------------

        expect(initialRoute.isActive, isTrue);

        expect(originalMainFeedState.mounted, isTrue);

        expect(originalOrderState.mounted, isTrue);

        expect(allOrderScreens.evaluate().length, initialOrderWidgetCount);

        expect(tester.state(allOrderScreens), same(originalOrderState));

        final hiddenBottomNavigationFinder = find.byType(
          BottomNavigationBar,
          skipOffstage: false,
        );

        expect(hiddenBottomNavigationFinder, findsOneWidget);

        expect(
          tester
              .widget<BottomNavigationBar>(hiddenBottomNavigationFinder)
              .currentIndex,
          originalSelectedIndex,
        );

        expect(
          NotificationService.onAdminOrderNotificationTap,
          same(originalAdminCallback),
        );

        expect(
          NotificationService.onNotificationTap,
          same(originalOrderCallback),
        );

        expect(NotificationService.onNoticeTap, same(originalNoticeCallback));

        expect(
          await profile_test.capturePreferencesSnapshot(),
          equals(beforePreferences),
        );

        expect(cartProvider.items, isEmpty);

        expect(cartProvider.canModifyCart, isTrue);

        expect(cartProvider.cartRefreshError, isNull);

        expect(cartProvider.hasPendingCartChanges, isFalse);

        expect(unexpectedRequests, isEmpty);

        expect(tester.takeException(), isNull);

        debugPrint('✅ 기존 홈 선택 탭 유지');
        debugPrint('✅ 기존 MainFeed State 유지');
        debugPrint('✅ 기존 주문내역 State 유지');
        debugPrint('✅ 기존 고객 로그인 세션 유지');
        debugPrint('✅ 기존 장바구니 세션 유지');
        debugPrint('✅ 기존 FCM 콜백 유지');

        debugPrint('🎉 16번 고객 로그인 및 내 정보 초기 환경 구성 완료');

        // ==========================================
        // 153-15-6-4-4-11-6-4-9-7-3단계:
        // 일반 고객 계정 관리자 FCM 차단 검증
        //
        // 신규 주문 관리자 FCM 차단
        // 입금확인 요청 관리자 FCM 차단
        // 기존 고객 내 정보 화면 보호
        // 관리자 개인정보 노출 금지
        // 기존 로그인 및 장바구니 세션 보호
        // ==========================================

        // ------------------------------------------
        // 7. 관리자 FCM 전달 전 상태 보관
        // ------------------------------------------

        final initialAuthRequestCount = countRequests(
          '/api/members/auth-check',
        );

        final initialOrderRequestCount = countRequests('/api/orders');

        final initialProfileRequestCount = countRequests('/api/members/me');

        final initialCartOptionRequestCount = countRequests(
          '/api/products/options/cart',
        );

        final profileFinder = find.byType(MemberProfileScreen);

        expect(profileFinder, findsOneWidget);

        expect(observer.topRoute, same(profileRoute));

        expect(profileRoute?.isCurrent, isTrue);

        expect(initialProfileRequestCount, 1);

        expect(find.byType(OrderListScreen), findsNothing);

        expect(NotificationService.pendingAdminOrderNavigation, isFalse);

        expect(NotificationService.pendingOpenOrderTab, isFalse);

        // ------------------------------------------
        // 8. 고객 내 정보 보호 공통 검증 함수
        // ------------------------------------------

        Future<void> verifyCustomerProfileProtection() async {
          // 기존 내 정보 화면 보호
          expect(observer.topRoute, same(profileRoute));

          expect(profileRoute?.isCurrent, isTrue);

          expect(profileRoute?.isActive, isTrue);

          expect(profileFinder, findsOneWidget);

          expect(allProfileScreens, findsOneWidget);

          expect(tester.state(profileFinder), same(originalProfileState));

          expect(originalProfileState.mounted, isTrue);

          // 기존 고객 회원정보 유지
          expect(find.text('테스트손님'), findsOneWidget);

          expect(find.text('테스트손님 님'), findsOneWidget);

          expect(find.text('010-0000-0002'), findsOneWidget);

          // 관리자 개인정보 노출 금지
          expect(find.text('테스트관리자'), findsNothing);

          expect(find.text('010-0000-0001'), findsNothing);

          // 관리자 주문내역 강제 이동 금지
          expect(find.byType(OrderListScreen), findsNothing);

          expect(allOrderScreens.evaluate().length, initialOrderWidgetCount);

          expect(tester.state(allOrderScreens), same(originalOrderState));

          expect(originalOrderState.mounted, isTrue);

          // 기존 MainFeed 보호
          expect(initialRoute.isActive, isTrue);

          expect(originalMainFeedState.mounted, isTrue);

          expect(
            tester.state(find.byType(MainFeedScreen, skipOffstage: false)),
            same(originalMainFeedState),
          );

          // 기존 홈 선택 탭 유지
          expect(
            tester
                .widget<BottomNavigationBar>(hiddenBottomNavigationFinder)
                .currentIndex,
            originalSelectedIndex,
          );

          // 불필요한 주문내역 및 회원정보 조회 금지
          expect(countRequests('/api/orders'), initialOrderRequestCount);

          expect(countRequests('/api/members/me'), initialProfileRequestCount);

          expect(
            countRequests('/api/products/options/cart'),
            initialCartOptionRequestCount,
          );

          // 관리자 이동 요청 생성 금지
          expect(NotificationService.pendingAdminOrderNavigation, isFalse);

          expect(NotificationService.pendingOpenOrderTab, isFalse);

          expect(NotificationService.pendingNoticeId, isNull);

          // 기존 고객용 FCM 콜백 보호
          expect(
            NotificationService.onAdminOrderNotificationTap,
            same(originalAdminCallback),
          );

          expect(
            NotificationService.onNotificationTap,
            same(originalOrderCallback),
          );

          expect(NotificationService.onNoticeTap, same(originalNoticeCallback));

          // 기존 장바구니 세션 보호
          expect(cartProvider.items, isEmpty);

          expect(cartProvider.totalPrice, 0);

          expect(cartProvider.canModifyCart, isTrue);

          expect(cartProvider.cartRefreshError, isNull);

          expect(cartProvider.hasPendingCartChanges, isFalse);

          // 기존 고객 로그인 세션 보호
          await prefs.reload();

          expect(prefs.getString('member_id'), profile_test.customerMemberId);

          expect(prefs.getString('member_name'), '테스트손님');

          expect(prefs.getString('member_role'), 'CUSTOMER');

          expect(prefs.getString('jwt_token'), profile_test.customerToken);

          expect(
            await profile_test.capturePreferencesSnapshot(),
            equals(beforePreferences),
          );

          expect(unexpectedRequests, isEmpty);

          expect(tester.takeException(), isNull);
        }

        // FCM 전달 이전 정상 상태 확인
        await verifyCustomerProfileProtection();

        debugPrint('✅ 관리자 FCM 전달 전 고객 보호 상태 확인');

        // ------------------------------------------
        // 9. 신규 주문 관리자 FCM 클릭 이벤트 전달
        // ------------------------------------------

        FirebaseMessagingPlatform.onMessageOpenedApp.add(
          const RemoteMessage(data: {'type': 'NEW_ORDER', 'targetId': '229'}),
        );

        debugPrint('🔔 일반 고객 계정 신규 주문 FCM 이벤트 전달');

        await tester.pump();

        // 비동기 이벤트 처리 완료 대기
        for (int i = 0; i < 10; i++) {
          await pumpProfileAsync(tester);
        }

        await tester.pumpAndSettle();

        await verifyCustomerProfileProtection();

        debugPrint('✅ 고객 계정 신규 주문 FCM 이동 차단');
        debugPrint('✅ 기존 고객 내 정보 화면 유지');
        debugPrint('✅ 관리자 회원정보 노출 없음');
        debugPrint('✅ 주문내역 API 추가 호출 없음');

        // ------------------------------------------
        // 10. 입금확인 요청 관리자 FCM 이벤트 전달
        // ------------------------------------------

        FirebaseMessagingPlatform.onMessageOpenedApp.add(
          const RemoteMessage(
            data: {'type': 'PAYMENT_REQUEST', 'targetId': '230'},
          ),
        );

        debugPrint('🔔 일반 고객 계정 입금확인 요청 FCM 이벤트 전달');

        await tester.pump();

        // 비동기 이벤트 처리 완료 대기
        for (int i = 0; i < 10; i++) {
          await pumpProfileAsync(tester);
        }

        await tester.pumpAndSettle();

        await verifyCustomerProfileProtection();

        debugPrint('✅ 고객 계정 입금확인 요청 FCM 이동 차단');
        debugPrint('✅ 기존 고객 내 정보 Route 및 State 유지');
        debugPrint('✅ 관리자 주문내역 화면 추가 생성 없음');
        debugPrint('✅ 기존 고객 로그인 세션 유지');

        // ------------------------------------------
        // 11. 지연된 관리자 FCM 이동 방지
        // ------------------------------------------

        final protectedAuthRequestCount = countRequests(
          '/api/members/auth-check',
        );

        for (int i = 1; i <= 5; i++) {
          await tester.pump(const Duration(seconds: 2));

          await pumpProfileAsync(tester);

          await tester.pumpAndSettle();

          await verifyCustomerProfileProtection();

          expect(
            countRequests('/api/members/auth-check'),
            protectedAuthRequestCount,
          );

          debugPrint(
            '✅ ${i * 2}초 경과: '
            '고객 내 정보 유지 및 관리자 FCM 이동 차단',
          );
        }

        // ------------------------------------------
        // 12. 관리자 FCM 차단 최종 검증
        // ------------------------------------------

        await verifyCustomerProfileProtection();

        final adminEventAuthRequestCount =
            countRequests('/api/members/auth-check') - initialAuthRequestCount;

        debugPrint(
          'ℹ️ 관리자 FCM 이벤트 처리 중 '
          '인증 API 추가 호출: '
          '$adminEventAuthRequestCount회',
        );

        expect(
          countRequests('/api/members/auth-check'),
          protectedAuthRequestCount,
        );

        expect(countRequests('/api/members/me'), 1);

        debugPrint('✅ 신규 주문 관리자 FCM 이동 차단 유지');
        debugPrint('✅ 입금확인 요청 관리자 FCM 이동 차단 유지');
        debugPrint('✅ 10초 이상 기존 고객 내 정보 화면 유지');
        debugPrint('✅ 지연된 관리자 주문내역 이동 없음');
        debugPrint('✅ 관리자 개인정보 노출 없음');
        debugPrint('✅ 주문내역 API 추가 호출 없음');
        debugPrint('✅ 내 정보 API 총 1회 유지');
        debugPrint('✅ 기존 고객 로그인 및 장바구니 세션 유지');
        debugPrint('✅ 기존 고객용 FCM 콜백 유지');
        debugPrint('✅ FCM 전역 이동 요청 생성 없음');

        debugPrint('🎉 16번 고객 계정 신규 주문 및 입금확인 요청 FCM 차단 검증 완료');

        // ==========================================
        // 153-15-6-4-4-11-6-4-9-7-4단계:
        // 내 정보 종료 후 관리자 알림 실행 방지
        //
        // 기존 고객 내 정보 화면 정상 종료
        // 기존 홈 화면 정상 복귀
        // 관리자 주문내역 자동 이동 금지
        // 지연된 관리자 알림 실행 금지
        // 기존 고객 로그인 및 장바구니 보호
        // ==========================================

        // ------------------------------------------
        // 13. 내 정보 종료 전 보호 상태 확인
        // ------------------------------------------

        await verifyCustomerProfileProtection();

        final beforeCloseAuthRequestCount = countRequests(
          '/api/members/auth-check',
        );

        final beforeCloseOrderRequestCount = countRequests('/api/orders');

        expect(beforeCloseOrderRequestCount, initialOrderRequestCount);

        expect(countRequests('/api/members/me'), 1);

        expect(observer.topRoute, same(profileRoute));

        expect(profileRoute?.isCurrent, isTrue);

        expect(originalProfileState.mounted, isTrue);

        debugPrint('✅ 내 정보 종료 전 고객 보호 상태 확인');

        // ------------------------------------------
        // 14. 실제 내 정보 확인 버튼 선택
        // ------------------------------------------

        final confirmButton = find.widgetWithText(ElevatedButton, '확인');

        await tester.ensureVisible(confirmButton);

        await tester.pump();

        expect(confirmButton.hitTestable(), findsOneWidget);

        await tester.tap(confirmButton);

        // 내 정보 화면 완전 종료 대기
        for (int i = 0; i < 50; i++) {
          await pumpProfileAsync(tester);

          if (allProfileScreens.evaluate().isEmpty && initialRoute.isCurrent) {
            break;
          }
        }

        await tester.pumpAndSettle();

        expect(allProfileScreens, findsNothing);

        expect(profileRoute?.isActive, isFalse);

        expect(originalProfileState.mounted, isFalse);

        expect(observer.topRoute, same(initialRoute));

        expect(initialRoute.isCurrent, isTrue);

        expect(initialRoute.isActive, isTrue);

        expect(observer.isTopPopupRoute, isFalse);

        debugPrint('✅ 고객 내 정보 화면 정상 종료');
        debugPrint('✅ 기존 내 정보 Route 및 State 정상 해제');
        debugPrint('✅ 기존 MainFeed Route 정상 복귀');

        // ------------------------------------------
        // 15. 고객 홈 화면 보호 공통 검증 함수
        // ------------------------------------------

        Future<void> verifyCustomerHomeProtection() async {
          // 기존 MainFeed 화면 보호
          expect(observer.topRoute, same(initialRoute));

          expect(initialRoute.isCurrent, isTrue);

          expect(initialRoute.isActive, isTrue);

          expect(observer.isTopPopupRoute, isFalse);

          expect(find.byType(MainFeedScreen), findsOneWidget);

          expect(
            tester.state(find.byType(MainFeedScreen)),
            same(originalMainFeedState),
          );

          expect(originalMainFeedState.mounted, isTrue);

          // 종료된 내 정보 화면 재생성 금지
          expect(allProfileScreens, findsNothing);

          expect(originalProfileState.mounted, isFalse);

          // 기존 홈 탭 유지
          final currentNavigation = tester.widget<BottomNavigationBar>(
            bottomNavigationFinder,
          );

          expect(currentNavigation.currentIndex, originalSelectedIndex);

          expect(
            currentNavigation.items[currentNavigation.currentIndex].label,
            '홈',
          );

          // 관리자센터 접근 버튼 미표시
          expect(find.byIcon(Icons.admin_panel_settings), findsNothing);

          expect(find.byIcon(Icons.account_circle_outlined), findsOneWidget);

          // 주문내역 강제 이동 및 추가 화면 생성 금지
          expect(find.byType(OrderListScreen), findsNothing);

          expect(allOrderScreens.evaluate().length, initialOrderWidgetCount);

          expect(tester.state(allOrderScreens), same(originalOrderState));

          expect(originalOrderState.mounted, isTrue);

          // 불필요한 주문내역 및 내 정보 API 호출 금지
          expect(countRequests('/api/orders'), initialOrderRequestCount);

          expect(countRequests('/api/members/me'), 1);

          expect(
            countRequests('/api/products/options/cart'),
            initialCartOptionRequestCount,
          );

          // 관리자 FCM 전역 이동 요청 생성 금지
          expect(NotificationService.pendingAdminOrderNavigation, isFalse);

          expect(NotificationService.pendingOpenOrderTab, isFalse);

          expect(NotificationService.pendingNoticeId, isNull);

          // 기존 FCM 콜백 유지
          expect(
            NotificationService.onAdminOrderNotificationTap,
            same(originalAdminCallback),
          );

          expect(
            NotificationService.onNotificationTap,
            same(originalOrderCallback),
          );

          expect(NotificationService.onNoticeTap, same(originalNoticeCallback));

          // 기존 CartProvider 객체 및 장바구니 세션 유지
          final currentCartProvider = tester
              .element(find.byType(MainFeedScreen))
              .read<CartProvider>();

          expect(currentCartProvider, same(cartProvider));

          expect(cartProvider.items, isEmpty);

          expect(cartProvider.totalPrice, 0);

          expect(cartProvider.canModifyCart, isTrue);

          expect(cartProvider.cartRefreshError, isNull);

          expect(cartProvider.hasPendingCartChanges, isFalse);

          // 기존 고객 로그인 세션 유지
          await prefs.reload();

          expect(prefs.getString('member_id'), profile_test.customerMemberId);

          expect(prefs.getString('member_name'), '테스트손님');

          expect(prefs.getString('member_role'), 'CUSTOMER');

          expect(prefs.getString('jwt_token'), profile_test.customerToken);

          expect(
            await profile_test.capturePreferencesSnapshot(),
            equals(beforePreferences),
          );

          expect(unexpectedRequests, isEmpty);

          expect(tester.takeException(), isNull);
        }

        // ------------------------------------------
        // 16. 내 정보 종료 직후 홈 화면 보호
        // ------------------------------------------

        await verifyCustomerHomeProtection();

        debugPrint('✅ 기존 고객 홈 탭 정상 복귀');
        debugPrint('✅ 기존 MainFeed State 유지');
        debugPrint('✅ 기존 주문내역 State 유지');
        debugPrint('✅ 관리자센터 버튼 미표시 유지');
        debugPrint('✅ 관리자 주문내역 강제 이동 없음');
        debugPrint('✅ 독립 주문내역 화면 추가 생성 없음');
        debugPrint('✅ 주문내역 API 추가 호출 없음');
        debugPrint('✅ 기존 고객 로그인 및 장바구니 유지');

        // 정상적인 화면 복귀 처리 이후
        // 안정된 상태의 인증 API 호출 횟수 보관
        final homeProtectionAuthRequestCount = countRequests(
          '/api/members/auth-check',
        );

        // ------------------------------------------
        // 17. 지연된 관리자 알림 실행 방지
        // ------------------------------------------

        for (int i = 1; i <= 5; i++) {
          await tester.pump(const Duration(seconds: 2));

          await pumpProfileAsync(tester);

          await tester.pumpAndSettle();

          await verifyCustomerHomeProtection();

          expect(
            countRequests('/api/members/auth-check'),
            homeProtectionAuthRequestCount,
          );

          debugPrint(
            '✅ ${i * 2}초 경과: '
            '고객 홈 화면 유지 및 관리자 알림 실행 없음',
          );
        }

        // ------------------------------------------
        // 18. 내 정보 종료 후 최종 보호 확인
        // ------------------------------------------

        await verifyCustomerHomeProtection();

        expect(
          countRequests('/api/members/auth-check'),
          homeProtectionAuthRequestCount,
        );

        expect(countRequests('/api/orders'), beforeCloseOrderRequestCount);

        expect(countRequests('/api/members/me'), 1);

        final closeAuthRequestCount =
            homeProtectionAuthRequestCount - beforeCloseAuthRequestCount;

        debugPrint(
          'ℹ️ 내 정보 종료 과정 인증 API 추가 호출: '
          '$closeAuthRequestCount회',
        );

        debugPrint('✅ 10초 이상 기존 고객 홈 화면 유지');
        debugPrint('✅ 지연된 관리자 알림 실행 없음');
        debugPrint('✅ 관리자 주문내역 자동 이동 없음');
        debugPrint('✅ 독립 주문내역 화면 추가 생성 없음');
        debugPrint('✅ 안정화 이후 인증 API 추가 호출 없음');
        debugPrint('✅ 주문내역 API 추가 호출 없음');
        debugPrint('✅ 내 정보 API 총 1회 유지');
        debugPrint('✅ 기존 MainFeed State 유지');
        debugPrint('✅ 기존 주문내역 State 유지');
        debugPrint('✅ 기존 CartProvider 객체 유지');
        debugPrint('✅ 기존 고객 로그인 세션 유지');
        debugPrint('✅ 기존 고객용 FCM 콜백 유지');
        debugPrint('✅ FCM 전역 이동 요청 생성 없음');

        debugPrint('🎉 16번 내 정보 종료 후 관리자 알림 실행 방지 검증 완료');

        // ==========================================
        // 153-15-6-4-4-11-6-4-9-7-5단계:
        // 고객용 정상 FCM 및 기존 기능 최종 보호
        //
        // 관리자 FCM 차단 이후 고객용 FCM 정상 처리
        // 입금확정 및 배송 단계별 알림 검증
        // 기존 주문내역 State 재사용
        // 기존 고객 로그인 및 장바구니 보호
        // 이전 관리자 알림 재실행 방지
        // ==========================================

        // ------------------------------------------
        // 19. 고객용 정상 FCM 전달 전 상태 확인
        // ------------------------------------------

        await verifyCustomerHomeProtection();

        final beforeCustomerFcmAuthCount = countRequests(
          '/api/members/auth-check',
        );

        final beforeCustomerFcmOrderCount = countRequests('/api/orders');

        expect(countRequests('/api/members/me'), 1);

        expect(beforeCustomerFcmOrderCount, initialOrderRequestCount);

        debugPrint('✅ 고객용 정상 FCM 전달 전 보호 상태 확인');

        // ------------------------------------------
        // 20. 기존 고객용 FCM 메시지 구성
        // ------------------------------------------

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
              body: '주문하신 반찬이 도착했어요!',
            ),
            data: <String, dynamic>{},
          ),
        ];

        const customerNotificationLabels = ['입금확정', '배송준비', '배송출발', '배송완료'];

        expect(customerNotifications.length, 4);

        debugPrint('✅ 고객용 정상 FCM 4종 구성 완료');

        // ------------------------------------------
        // 21. 고객 세션 공통 보호 검증 함수
        // ------------------------------------------

        Future<void> verifyFinalCustomerSession() async {
          expect(observer.topRoute, same(initialRoute));

          expect(initialRoute.isCurrent, isTrue);

          expect(initialRoute.isActive, isTrue);

          expect(observer.isTopPopupRoute, isFalse);

          expect(
            tester.state(find.byType(MainFeedScreen)),
            same(originalMainFeedState),
          );

          expect(originalMainFeedState.mounted, isTrue);

          expect(allProfileScreens, findsNothing);

          expect(originalProfileState.mounted, isFalse);

          expect(allOrderScreens.evaluate().length, initialOrderWidgetCount);

          expect(tester.state(allOrderScreens), same(originalOrderState));

          expect(originalOrderState.mounted, isTrue);

          expect(find.byIcon(Icons.admin_panel_settings), findsNothing);

          expect(countRequests('/api/members/me'), 1);

          expect(NotificationService.pendingAdminOrderNavigation, isFalse);

          expect(NotificationService.pendingOpenOrderTab, isFalse);

          expect(NotificationService.pendingNoticeId, isNull);

          expect(
            NotificationService.onAdminOrderNotificationTap,
            same(originalAdminCallback),
          );

          expect(
            NotificationService.onNotificationTap,
            same(originalOrderCallback),
          );

          expect(NotificationService.onNoticeTap, same(originalNoticeCallback));

          final currentCartProvider = tester
              .element(find.byType(MainFeedScreen))
              .read<CartProvider>();

          expect(currentCartProvider, same(cartProvider));

          expect(cartProvider.items, isEmpty);

          expect(cartProvider.totalPrice, 0);

          expect(cartProvider.canModifyCart, isTrue);

          expect(cartProvider.cartRefreshError, isNull);

          expect(cartProvider.hasPendingCartChanges, isFalse);

          await prefs.reload();

          expect(prefs.getString('member_id'), profile_test.customerMemberId);

          expect(prefs.getString('member_name'), '테스트손님');

          expect(prefs.getString('member_role'), 'CUSTOMER');

          expect(prefs.getString('jwt_token'), profile_test.customerToken);

          expect(
            await profile_test.capturePreferencesSnapshot(),
            equals(beforePreferences),
          );

          expect(unexpectedRequests, isEmpty);

          expect(tester.takeException(), isNull);
        }

        // ------------------------------------------
        // 22. 고객용 FCM 4종 순차 전달 및 검증
        // ------------------------------------------

        final homeTabFinder = find.descendant(
          of: bottomNavigationFinder,
          matching: find.text('홈'),
        );

        for (int i = 0; i < customerNotifications.length; i++) {
          final notificationLabel = customerNotificationLabels[i];

          final beforeEventOrderCount = countRequests('/api/orders');

          final beforeEventAuthCount = countRequests('/api/members/auth-check');

          expect(
            tester
                .widget<BottomNavigationBar>(bottomNavigationFinder)
                .currentIndex,
            originalSelectedIndex,
          );

          expect(find.byType(OrderListScreen), findsNothing);

          // 실제 Firebase 클릭 이벤트 모의 전달
          FirebaseMessagingPlatform.onMessageOpenedApp.add(
            customerNotifications[i],
          );

          debugPrint('🔔 고객용 $notificationLabel FCM 이벤트 전달');

          await tester.pump();

          // 기존 주문내역 탭 이동 및 API 조회 대기
          for (int j = 0; j < 50; j++) {
            await pumpProfileAsync(tester);

            if (find.byType(OrderListScreen).evaluate().isNotEmpty &&
                countRequests('/api/orders') > beforeEventOrderCount) {
              break;
            }
          }

          await tester.pumpAndSettle();

          final selectedNavigation = tester.widget<BottomNavigationBar>(
            bottomNavigationFinder,
          );

          expect(
            selectedNavigation.items[selectedNavigation.currentIndex].label,
            '주문내역',
          );

          expect(find.byType(OrderListScreen), findsOneWidget);

          expect(
            tester.state(find.byType(OrderListScreen)),
            same(originalOrderState),
          );

          expect(
            countRequests('/api/orders'),
            greaterThan(beforeEventOrderCount),
          );

          // 고객용 FCM에서 관리자 인증 불필요
          expect(
            countRequests('/api/members/auth-check'),
            beforeEventAuthCount,
          );

          await verifyFinalCustomerSession();

          debugPrint('✅ 고객용 $notificationLabel FCM 정상 이동');

          debugPrint('✅ 기존 주문내역 State 재사용');
          debugPrint('✅ 최신 주문내역 API 재조회');
          debugPrint('✅ 관리자 전용 인증 API 호출 없음');

          // 다음 고객용 알림 검증을 위해 홈 복귀
          expect(homeTabFinder, findsOneWidget);

          await tester.tap(homeTabFinder);

          await tester.pumpAndSettle();

          await pumpProfileAsync(tester);

          await tester.pumpAndSettle();

          expect(
            tester
                .widget<BottomNavigationBar>(bottomNavigationFinder)
                .currentIndex,
            originalSelectedIndex,
          );

          expect(find.byType(OrderListScreen), findsNothing);

          await verifyFinalCustomerSession();

          debugPrint('✅ $notificationLabel 처리 후 기존 홈 정상 복귀');
        }

        expect(
          countRequests('/api/orders'),
          greaterThanOrEqualTo(beforeCustomerFcmOrderCount + 4),
        );

        expect(
          countRequests('/api/members/auth-check'),
          beforeCustomerFcmAuthCount,
        );

        debugPrint('✅ 고객용 입금확정 및 배송 FCM 4종 정상 처리');

        // ------------------------------------------
        // 23. 이전 알림 지연 및 중복 실행 방지
        // ------------------------------------------

        final finalAuthRequestCount = countRequests('/api/members/auth-check');

        final finalOrderRequestCount = countRequests('/api/orders');

        final finalProfileRequestCount = countRequests('/api/members/me');

        final finalCartOptionRequestCount = countRequests(
          '/api/products/options/cart',
        );

        for (int i = 1; i <= 5; i++) {
          await tester.pump(const Duration(seconds: 2));

          await pumpProfileAsync(tester);

          await tester.pumpAndSettle();

          expect(
            tester
                .widget<BottomNavigationBar>(bottomNavigationFinder)
                .currentIndex,
            originalSelectedIndex,
          );

          expect(find.byType(OrderListScreen), findsNothing);

          expect(
            countRequests('/api/members/auth-check'),
            finalAuthRequestCount,
          );

          expect(countRequests('/api/orders'), finalOrderRequestCount);

          expect(countRequests('/api/members/me'), finalProfileRequestCount);

          expect(
            countRequests('/api/products/options/cart'),
            finalCartOptionRequestCount,
          );

          await verifyFinalCustomerSession();

          debugPrint(
            '✅ ${i * 2}초 경과: '
            '고객 홈 유지 및 이전 알림 재실행 없음',
          );
        }

        // ------------------------------------------
        // 24. 고객 계정 최종 보호 검증
        // ------------------------------------------

        await verifyFinalCustomerSession();

        expect(countRequests('/api/members/me'), 1);

        expect(
          countRequests('/api/members/auth-check'),
          beforeCustomerFcmAuthCount,
        );

        expect(countRequests('/api/orders'), finalOrderRequestCount);

        expect(unexpectedRequests, isEmpty);

        expect(tester.takeException(), isNull);

        debugPrint('✅ 고객용 입금확정 FCM 정상 작동');
        debugPrint('✅ 고객용 배송준비 FCM 정상 작동');
        debugPrint('✅ 고객용 배송출발 FCM 정상 작동');
        debugPrint('✅ 고객용 배송완료 FCM 정상 작동');
        debugPrint('✅ 이전 관리자 알림 재실행 없음');
        debugPrint('✅ 이전 고객 알림 중복 실행 없음');
        debugPrint('✅ 관리자 전용 인증 API 추가 호출 없음');
        debugPrint('✅ 내 정보 API 총 1회 유지');
        debugPrint('✅ 기존 MainFeed State 유지');
        debugPrint('✅ 기존 주문내역 State 유지');
        debugPrint('✅ 기존 CartProvider 객체 유지');
        debugPrint('✅ 기존 고객 로그인 세션 완전 유지');
        debugPrint('✅ 기존 FCM 콜백 완전 유지');
        debugPrint('✅ FCM 전역 이동 요청 초기화 유지');

        debugPrint('🎉 16번 고객용 정상 FCM 및 기존 기능 최종 보호 검증 완료');

        debugPrint('🎉 16번 고객 내 정보 화면 관리자 FCM 차단 전체 검증 완료');
      });
    });
  });
}
