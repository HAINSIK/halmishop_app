// lib/screens/main_feed_screen.dart 전체 교체
import 'package:flutter/material.dart';
// 153-15-5-6-5-10-4-6-5-2-1단계:
// Android 관리자 FCM 전용 플랫폼 확인
import 'package:flutter/foundation.dart'
    show kIsWeb, defaultTargetPlatform, TargetPlatform;

// 149-6-5단계: 네트워크 이미지 디스크 캐싱
import 'package:cached_network_image/cached_network_image.dart';

// 144-27-6단계: 공지사항 API 통신
import 'dart:convert';
// 145-35-1단계: 배너 자동 슬라이드 타이머
import 'dart:async';

import 'package:http/http.dart' as http;

import '../services/api_config.dart';
// 153-15-5-6-5-10-4-6-5-2-1단계:
// FCM 주문내역 이동 시 기존 인증 서비스 재사용
import '../services/auth_service.dart';
// 153-15-5-6-5-10-4-6-5-3-4단계:
// Android FCM 최상단 화면 위치 확인
import '../services/notification_navigation_observer.dart';

import 'package:halmishop_app/utils/image_url_helper.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:halmishop_app/screens/banchan_detail_screen.dart';

import '../models/banchan_model.dart';
import '../services/banchan_service.dart';
import '../cart_provider.dart';
import 'order_list_screen.dart';
import 'cart_screen.dart';
import 'login_screen.dart';
import 'notice_list_screen.dart';
// 153-15-6-4-4-11-6-2단계:
// 개인 설정 내 정보 화면 연결
import 'member_profile_screen.dart';
// import 'admin_notice_screen.dart';
// import 'admin_banner_screen.dart';
// import 'product_register_screen.dart';
// 149-2-2-4단계: 관리자센터 화면 연결
import 'admin_dashboard_screen.dart';

import 'package:provider/provider.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

// import 'live_product_admin_screen.dart';
// import 'recommended_product_admin_screen.dart';
// import 'today_prepared_admin_screen.dart';
import '../notification_service.dart';

class MainFeedScreen extends StatefulWidget {
  final bool openOrderTab;

  const MainFeedScreen({super.key, this.openOrderTab = false});

  @override
  State<MainFeedScreen> createState() => _MainFeedScreenState();
}

class _MainFeedScreenState extends State<MainFeedScreen> {
  bool _isAdmin = false;
  String _memberName = '';

  // 150-9-10-23: 백그라운드 FCM 알림 클릭 구독 관리
  StreamSubscription<RemoteMessage>? _fcmOpenedSubscription;

  Future<void> _checkAdminRole() async {
    final prefs = await SharedPreferences.getInstance();

    final isAdmin = prefs.getString('member_role') == 'ADMIN';
    final memberName = prefs.getString('member_name') ?? '';

    if (!mounted) return;

    setState(() {
      _isAdmin = isAdmin;
      _memberName = memberName;
    });
  }

  // 153-15-5-6-5-10-4-6-5-2-3단계:
  // Android FCM 전용 주문내역 화면 지원 여부
  bool get _supportsNotificationOrderScreen {
    return !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  }

  // 153-15-5-6-5-10-4-6-5-2-5단계:
  // Android 관리자 FCM 주문내역 이동 전 인증 및 세션 검증
  Future<bool> _validateNotificationAdminSession() async {
    // 화면 종료 및 지원 플랫폼 확인
    if (!mounted || !_supportsNotificationOrderScreen) {
      return false;
    }

    final cartProvider = context.read<CartProvider>();

    // 로그아웃 진행 및 복구 대기 중 화면 이동 차단
    if (cartProvider.isLogoutInProgressOrRecoveryPending) {
      return false;
    }

    try {
      final prefs = await SharedPreferences.getInstance();

      if (!mounted || cartProvider.isLogoutInProgressOrRecoveryPending) {
        return false;
      }

      // 일반 고객은 관리자 전용 화면 이동 대상에서 제외
      if (prefs.getString('member_role') != 'ADMIN') {
        return false;
      }

      // 현재 로그인 회원번호 확보
      final memberId = await AuthService.captureOrderMemberId();

      if (!mounted ||
          memberId == null ||
          cartProvider.isLogoutInProgressOrRecoveryPending) {
        return false;
      }

      // 현재 회원과 일치하는 JWT 확보
      final token = await AuthService.captureOrderToken(
        expectedMemberId: memberId,
      );

      if (!mounted ||
          token == null ||
          cartProvider.isLogoutInProgressOrRecoveryPending) {
        return false;
      }

      // 서버 인증 및 최신 회원 권한 확인
      final status = await AuthService().checkSavedTokenStatus(
        expectedMemberId: memberId,
        expectedToken: token,
      );

      if (!mounted || cartProvider.isLogoutInProgressOrRecoveryPending) {
        return false;
      }

      // 서버 인증 실패 및 통신 장애 보호
      if (status != 200) {
        debugPrint('⚠️ FCM 관리자 화면 이동 인증 실패: $status');
        return false;
      }

      // 서버 인증 중 로그인 계정 및 JWT 변경 여부 확인
      final currentToken = await AuthService.captureOrderToken(
        expectedMemberId: memberId,
      );

      if (!mounted || cartProvider.isLogoutInProgressOrRecoveryPending) {
        return false;
      }

      if (currentToken != token) {
        return false;
      }

      // 최종 로그인 세션 및 최신 관리자 권한 확인
      if (prefs.getString('member_id') != memberId ||
          prefs.getString('jwt_token') != token ||
          prefs.getString('member_role') != 'ADMIN') {
        return false;
      }

      debugPrint('✅ FCM 관리자 화면 이동 인증 확인 완료');

      return true;
    } catch (error) {
      debugPrint('⚠️ FCM 관리자 세션 확인 실패: ${error.runtimeType}');

      return false;
    }
  }

  // 153-15-5-6-5-10-4-6-5-3-4단계:
  // 현재 메인 화면이 Navigator 최상단인지 확인
  bool _isMainFeedTopRoute() {
    if (!mounted || !_supportsNotificationOrderScreen) {
      return false;
    }

    final observer = NotificationNavigationObserver.instance;

    // 현재 메인 화면의 Route 확보
    final mainFeedRoute = ModalRoute.of(context);

    if (mainFeedRoute == null || !observer.hasTopRoute) {
      return false;
    }

    // 기존 메인 화면과 현재 최상단 Route 비교
    return mainFeedRoute.isCurrent && observer.isTopRoute(mainFeedRoute);
  }

  // 153-15-5-6-5-10-4-6-5-6-6-2-3단계:
  // Android FCM 관리자 작업 화면 범위 확인
  bool _isAdminDashboardWorkScope() {
    if (!mounted || !_supportsNotificationOrderScreen) {
      return false;
    }

    // 관리자센터 진입 Route 확인
    final dashboardRoute = _adminDashboardRoute;

    if (dashboardRoute == null || !dashboardRoute.isActive) {
      return false;
    }

    final observer = NotificationNavigationObserver.instance;

    // 현재 최상단 화면 확인
    final topRoute = observer.topRoute;

    if (topRoute == null ||
        !topRoute.isActive ||
        !topRoute.isCurrent ||
        !observer.isTopPageRoute ||
        observer.isTopPopupRoute) {
      return false;
    }

    final navigator = Navigator.of(context);

    // 동일한 Navigator에 속한 화면인지 확인
    if (!identical(observer.navigator, navigator) ||
        !identical(dashboardRoute.navigator, navigator) ||
        !identical(topRoute.navigator, navigator)) {
      return false;
    }

    // 기존 메인 화면이 Navigator에 유지되는지 확인
    final mainFeedRoute = ModalRoute.of(context);

    if (mainFeedRoute == null || !mainFeedRoute.isActive) {
      return false;
    }

    // 메인 화면 자체는 관리자센터 작업 범위에서 제외
    if (identical(topRoute, mainFeedRoute)) {
      return false;
    }

    return true;
  }

  // 153-15-5-6-5-10-4-6-5-3-5-3단계:
  // 현재 관리자 세션의 FCM 화면 이동 요청 보류
  void _savePendingNotificationNavigation({
    required String memberId,
    required String token,
  }) {
    if (!mounted || !_supportsNotificationOrderScreen) {
      return;
    }

    final cartProvider = context.read<CartProvider>();

    // 로그아웃 진행 및 복구 대기 중 요청 저장 차단
    if (cartProvider.isLogoutInProgressOrRecoveryPending) {
      return;
    }

    // 회원번호 및 JWT 일치 여부 확인
    if (memberId.isEmpty ||
        token.isEmpty ||
        AuthService.extractMemberIdFromJwt(token) != memberId) {
      return;
    }

    // 동일 세션의 중복 보류 요청 방지
    if (_hasPendingNotificationNavigation &&
        _pendingNotificationMemberId == memberId &&
        _pendingNotificationToken == token) {
      return;
    }

    // 보류 요청 및 발생 세션 저장
    _hasPendingNotificationNavigation = true;
    _pendingNotificationMemberId = memberId;
    _pendingNotificationToken = token;

    debugPrint('⏸️ FCM 주문내역 화면 이동 요청 보류');
  }

  // 153-15-5-6-5-10-4-6-5-3-5-3단계:
  // FCM 화면 이동 보류 요청 및 세션 정보 초기화
  void _clearPendingNotificationNavigation() {
    _hasPendingNotificationNavigation = false;
    _pendingNotificationMemberId = null;
    _pendingNotificationToken = null;
  }

  // 153-15-5-6-5-10-4-6-5-6-5-5-1단계:
  // 로그아웃 및 화면 종료 시 FCM 이동 요청 상태 초기화
  void _resetNotificationNavigationRequests() {
    // 153-15-5-6-5-10-4-6-5-6-5-5-4-1단계:
    // 이전 세대의 비동기 인증 및 화면 이동 요청 무효화
    _notificationNavigationGeneration++;

    // 기존 보류 요청 및 인증정보 제거
    _clearPendingNotificationNavigation();

    // 인증 중 발생한 추가 알림 요청 초기화
    _hasAdditionalNotificationRequest = false;

    // 인증 중 발생한 화면 변경 상태 초기화
    _hasNotificationRouteChangedDuringProcessing = false;

    // 기존 주문내역 이동 요청 플래그 초기화
    NotificationService.pendingOpenOrderTab = false;

    // 153-15-5-6-5-10-4-6-5-6-8-5-7-1단계:
    // 로그아웃 및 화면 세션 종료 시 관리자 초기 알림 요청 제거
    NotificationService.pendingAdminOrderNavigation = false;
  }

  // 153-15-5-6-5-10-4-6-5-3-5-4단계:
  // 보류된 FCM 화면 이동 요청의 관리자 세션 재검증
  Future<bool> _validatePendingNotificationSession() async {
    if (!mounted ||
        !_supportsNotificationOrderScreen ||
        !_hasPendingNotificationNavigation) {
      return false;
    }

    final cartProvider = context.read<CartProvider>();

    if (cartProvider.isLogoutInProgressOrRecoveryPending) {
      return false;
    }

    // 보류 요청 발생 당시의 로그인 세션 고정
    final memberId = _pendingNotificationMemberId;
    final token = _pendingNotificationToken;

    if (memberId == null || token == null) {
      return false;
    }

    try {
      final prefs = await SharedPreferences.getInstance();

      if (!mounted || cartProvider.isLogoutInProgressOrRecoveryPending) {
        return false;
      }

      // 기존 보류 요청과 현재 로그인 세션 비교
      if (prefs.getString('member_id') != memberId ||
          prefs.getString('jwt_token') != token ||
          prefs.getString('member_role') != 'ADMIN') {
        return false;
      }

      // 기존 관리자 서버 인증 메서드 재사용
      final isValid = await _validateNotificationAdminSession();

      if (!mounted ||
          !isValid ||
          cartProvider.isLogoutInProgressOrRecoveryPending) {
        return false;
      }

      // 인증 검증 중 보류 요청 변경 및 초기화 보호
      if (!_hasPendingNotificationNavigation ||
          _pendingNotificationMemberId != memberId ||
          _pendingNotificationToken != token) {
        return false;
      }

      // 서버 인증 이후 최종 로그인 세션 확인
      if (prefs.getString('member_id') != memberId ||
          prefs.getString('jwt_token') != token ||
          prefs.getString('member_role') != 'ADMIN') {
        return false;
      }

      debugPrint('✅ FCM 보류 요청 관리자 세션 재검증 완료');

      return true;
    } catch (error) {
      debugPrint('⚠️ FCM 보류 요청 세션 확인 실패: ${error.runtimeType}');

      return false;
    }
  }

  // 153-15-5-6-5-10-4-6-5-6-5-3단계:
  // Navigator 최상단 화면 변경 감지 및 인증 중 변경 보호
  void _onNotificationRouteChanged() {
    if (!mounted || !_supportsNotificationOrderScreen) {
      return;
    }

    // 인증 또는 화면 이동 처리 중 화면 변경 감지
    if (_isNotificationNavigationInProgress) {
      _hasNotificationRouteChangedDuringProcessing = true;

      debugPrint('⏸️ FCM 처리 중 최상단 화면 변경 감지');

      return;
    }

    // 보류된 FCM 요청이 없다면 추가 처리하지 않음
    if (!_hasPendingNotificationNavigation) {
      return;
    }

    final observer = NotificationNavigationObserver.instance;

    // 일반 페이지가 최상단에 있을 때만 처리 예약
    if (!observer.hasTopRoute ||
        !observer.isTopPageRoute ||
        observer.isTopPopupRoute) {
      return;
    }

    _schedulePendingNotificationNavigation();
  }

  // 153-15-5-6-5-10-4-6-5-6-6-2-6단계:
  // 고객용 작업 종료 및 메인 화면 탭 변경 후
  // 보류된 관리자 FCM 화면 이동 재처리 확인
  void _checkPendingNotificationAfterTabChange() {
    if (!mounted ||
        !_supportsNotificationOrderScreen ||
        !_hasPendingNotificationNavigation) {
      return;
    }

    // 장바구니 작업 중에는 보류 요청 유지
    if (_currentNavigationIndex == _cartTabIndex) {
      return;
    }

    // 메인 화면이 최상단인 경우에만 재처리
    if (!_isMainFeedTopRoute()) {
      return;
    }

    // 인증 진행 중 탭이 변경되었다면
    // 기존 인증 종료 후 재처리하도록 상태 기록
    if (_isNotificationNavigationInProgress) {
      _hasNotificationRouteChangedDuringProcessing = true;

      return;
    }

    // 안전한 프레임 종료 이후 보류 요청 재처리
    _schedulePendingNotificationNavigation();
  }

  // 153-15-5-6-5-10-4-6-5-6-5-5-4-5단계:
  // 프레임 종료 이후 보류된 FCM 화면 이동 처리 예약
  // 이전 세대의 예약 콜백 실행 보호
  void _schedulePendingNotificationNavigation() {
    if (!mounted ||
        !_supportsNotificationOrderScreen ||
        !_hasPendingNotificationNavigation ||
        _isNotificationNavigationScheduled ||
        _isNotificationNavigationInProgress) {
      return;
    }

    // 예약 시점의 요청 세대 번호 보관
    final generation = _notificationNavigationGeneration;

    // 중복 예약 방지
    _isNotificationNavigationScheduled = true;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      // 기존 예약 상태 해제
      _isNotificationNavigationScheduled = false;

      if (!mounted || !_supportsNotificationOrderScreen) {
        return;
      }

      // 이전 세대에서 예약된 콜백 실행 차단
      if (generation != _notificationNavigationGeneration) {
        debugPrint('🛡️ FCM 이전 세대 예약 콜백 무효화');

        // 현재 세대에 새로운 보류 요청이 있다면 다시 예약
        if (_hasPendingNotificationNavigation) {
          _schedulePendingNotificationNavigation();
        }

        return;
      }

      if (!_hasPendingNotificationNavigation ||
          _isNotificationNavigationInProgress) {
        return;
      }

      final cartProvider = context.read<CartProvider>();

      // 로그아웃 진행 및 복구 대기 중 보류 요청 폐기
      if (cartProvider.isLogoutInProgressOrRecoveryPending) {
        _clearPendingNotificationNavigation();
        return;
      }

      final observer = NotificationNavigationObserver.instance;

      // 예약 이후 다른 팝업이 열렸는지 다시 확인
      if (!observer.hasTopRoute ||
          !observer.isTopPageRoute ||
          observer.isTopPopupRoute) {
        return;
      }

      // 안전한 프레임 종료 이후 보류 요청 재처리
      unawaited(_processPendingNotificationNavigation());
    });

    // 필요한 경우 다음 프레임 요청
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  // 153-15-5-6-5-10-4-6-5-4-2단계:
  // Android 관리자 FCM 전용 독립 주문내역 화면 생성
  void _openNotificationOrderScreen() {
    if (!mounted ||
        !_supportsNotificationOrderScreen ||
        _isNotificationOrderScreenOpen ||
        _notificationOrderRoute != null) {
      return;
    }

    final cartProvider = context.read<CartProvider>();

    // 로그아웃 진행 및 복구 대기 중 화면 생성 차단
    if (cartProvider.isLogoutInProgressOrRecoveryPending) {
      return;
    }

    final observer = NotificationNavigationObserver.instance;

    // 일반 페이지에서만 독립 주문내역 화면 생성
    if (!observer.hasTopRoute ||
        !observer.isTopPageRoute ||
        observer.isTopPopupRoute) {
      return;
    }

    final navigator = Navigator.of(context);

    // 현재 화면과 Observer의 Navigator 일치 확인
    if (!identical(observer.navigator, navigator)) {
      return;
    }

    // 기존 메인 화면이 Navigator에 남아 있는지 확인
    final mainFeedRoute = ModalRoute.of(context);

    if (mainFeedRoute == null || !mainFeedRoute.isActive) {
      return;
    }

    // 기존 주문내역 탭과 독립된 화면 생성
    final route = MaterialPageRoute<void>(
      settings: const RouteSettings(name: '/admin/notification-orders'),
      maintainState: true,
      builder: (_) => OrderListScreen(key: _notificationOrderListKey),
    );

    // 화면 생성 전 중복 방지 상태 설정
    _isNotificationOrderScreenOpen = true;
    _notificationOrderRoute = route;

    try {
      // 기존 작업 화면을 제거하지 않고 주문내역 화면 추가
      unawaited(
        navigator
            .push<void>(route)
            .then<void>(
              (_) async {
                // 화면 종료 애니메이션 및 Route 제거 완료 대기
                await route.completed;

                _finishNotificationOrderScreen(route);
              },
              onError: (Object error, StackTrace stackTrace) {
                _finishNotificationOrderScreen(route);

                debugPrint('⚠️ FCM 주문내역 화면 이동 실패: ${error.runtimeType}');
              },
            ),
      );

      debugPrint('📦 FCM 전용 독립 주문내역 화면 열기');

      // 153-15-5-6-5-10-4-6-5-6-6-3단계:
      // 독립 주문내역 화면 생성 직후 보류 요청 재처리 보호
      final generation = _notificationNavigationGeneration;

      WidgetsBinding.instance.addPostFrameCallback((_) {
        // 화면 종료 및 이전 세대 요청 실행 보호
        if (!mounted || generation != _notificationNavigationGeneration) {
          return;
        }

        // 기존 독립 주문내역 Route 유지 여부 확인
        if (!_isNotificationOrderScreenOpen ||
            !identical(_notificationOrderRoute, route) ||
            !route.isActive ||
            !route.isCurrent) {
          return;
        }

        // 실제 주문내역 화면 State 생성 여부 확인
        final orderListState = _notificationOrderListKey.currentState;

        if (orderListState == null || !orderListState.mounted) {
          return;
        }

        // 보류 요청이 없다면 추가 처리하지 않음
        if (!_hasPendingNotificationNavigation) {
          return;
        }

        // 로그아웃 진행 및 복구 대기 중 재처리 차단
        final cartProvider = context.read<CartProvider>();

        if (cartProvider.isLogoutInProgressOrRecoveryPending) {
          return;
        }

        // 인증 진행 중이면 공통 종료 처리에서 재처리
        if (_isNotificationNavigationInProgress) {
          _hasNotificationRouteChangedDuringProcessing = true;

          return;
        }

        debugPrint('▶️ FCM 독립 주문내역 화면 생성 후 보류 요청 확인');

        _schedulePendingNotificationNavigation();
      });
    } catch (error) {
      _finishNotificationOrderScreen(route);

      debugPrint('⚠️ FCM 주문내역 화면 생성 실패: ${error.runtimeType}');
    }
  }

  // 153-15-5-6-5-10-4-6-5-4-2단계:
  // 독립 주문내역 화면 종료 및 Route 관리 상태 초기화
  void _finishNotificationOrderScreen(MaterialPageRoute<void> route) {
    // 이전 Route 종료가 새로운 Route 상태에 영향을 주지 않도록 보호
    if (!identical(_notificationOrderRoute, route)) {
      return;
    }

    _notificationOrderRoute = null;
    _isNotificationOrderScreenOpen = false;

    if (!mounted) {
      return;
    }

    debugPrint('↩️ FCM 독립 주문내역 화면 종료');

    // 남아 있는 보류 요청이 있다면 안전한 시점에 처리 예약
    if (_hasPendingNotificationNavigation) {
      _schedulePendingNotificationNavigation();
    }
  }

  // 153-15-5-6-5-10-4-6-5-5-1단계:
  // 기존 FCM 독립 주문내역 화면 새로고침
  // 추가 알림 클릭 시 동일 화면 중복 생성 방지
  bool _refreshNotificationOrderScreen() {
    if (!mounted ||
        !_supportsNotificationOrderScreen ||
        !_isNotificationOrderScreenOpen) {
      return false;
    }

    final cartProvider = context.read<CartProvider>();

    // 로그아웃 진행 및 복구 대기 중 새로고침 차단
    if (cartProvider.isLogoutInProgressOrRecoveryPending) {
      return false;
    }

    final route = _notificationOrderRoute;

    // 독립 주문내역 화면의 Route 유효성 확인
    if (route == null || !route.isActive) {
      return false;
    }

    final observer = NotificationNavigationObserver.instance;

    // 독립 주문내역 화면이 최상단인 경우에만 새로고침
    if (!route.isCurrent || !observer.isTopRoute(route)) {
      return false;
    }

    // 현재 독립 주문내역 화면 State 확보
    final orderListState = _notificationOrderListKey.currentState;

    if (orderListState == null || !orderListState.mounted) {
      return false;
    }

    // 기존 주문내역 화면 새로고침
    unawaited(orderListState.refreshOrders());

    debugPrint('🔄 FCM 기존 독립 주문내역 화면 새로고침');

    return true;
  }

  // 153-15-5-6-5-10-4-6-5-6-1단계:
  // Android 관리자 전용 주문 알림 유형 판별
  bool _isAdminOrderNotification(Map<String, dynamic> data) {
    if (!_supportsNotificationOrderScreen) {
      return false;
    }

    final type = data['type']?.toString().trim().toUpperCase();

    return type == 'NEW_ORDER' || type == 'PAYMENT_REQUEST';
  }

  // 153-15-5-6-5-10-4-6-5-6-5-5-7단계:
  // 이전 세대 인증 진행 중 현재 세대의 FCM 요청 보관
  Future<void> _preserveNewGenerationNotificationRequest() async {
    if (!mounted || !_supportsNotificationOrderScreen) {
      return;
    }

    final cartProvider = context.read<CartProvider>();

    if (cartProvider.isLogoutInProgressOrRecoveryPending) {
      return;
    }

    // 새로운 알림 요청 시점의 세대 번호 보관
    final generation = _notificationNavigationGeneration;

    try {
      final prefs = await SharedPreferences.getInstance();

      // 세션 조회 중 요청 초기화 또는 로그아웃 보호
      if (!mounted ||
          generation != _notificationNavigationGeneration ||
          cartProvider.isLogoutInProgressOrRecoveryPending) {
        return;
      }

      final memberId = prefs.getString('member_id');
      final token = prefs.getString('jwt_token');
      final role = prefs.getString('member_role');

      // 현재 관리자 로그인 세션 기본 검증
      if (memberId == null ||
          token == null ||
          role != 'ADMIN' ||
          AuthService.extractMemberIdFromJwt(token) != memberId) {
        return;
      }

      // 현재 세대의 로그인 세션으로 새로운 요청 보관
      _savePendingNotificationNavigation(memberId: memberId, token: token);

      debugPrint('📥 FCM 새로운 세대의 주문내역 이동 요청 보관');

      // 이전 인증 작업이 이미 종료되었다면 재처리 예약
      if (!_isNotificationNavigationInProgress) {
        _schedulePendingNotificationNavigation();
      }
    } catch (error) {
      debugPrint('⚠️ FCM 새로운 세대 요청 보관 실패: ${error.runtimeType}');
    }
  }

  // 153-15-5-6-5-10-4-6-5-6-2단계:
  // Android 관리자 FCM 주문내역 화면 이동 통합 처리
  Future<void> _handleAdminOrderNotification() async {
    if (!mounted || !_supportsNotificationOrderScreen) return;

    // 153-15-5-6-5-10-4-6-5-6-8-5-6단계:
    // 실행 중 관리자 알림 이동 요청 소비 및 중복 이동 방지
    NotificationService.pendingOpenOrderTab = false;
    NotificationService.pendingAdminOrderNavigation = false;

    final cartProvider = context.read<CartProvider>();

    // 로그아웃 진행 및 복구 대기 중 추가 요청 차단
    if (cartProvider.isLogoutInProgressOrRecoveryPending) {
      _clearPendingNotificationNavigation();
      _hasAdditionalNotificationRequest = false;
      return;
    }

    // 기존 인증 또는 화면 이동 처리 중 추가 알림 클릭 감지
    if (_isNotificationNavigationInProgress) {
      // 153-15-5-6-5-10-4-6-5-6-5-5-7단계:
      // 이전 세대 인증과 현재 세대의 새로운 요청 구분
      if (_activeNotificationNavigationGeneration !=
          _notificationNavigationGeneration) {
        unawaited(_preserveNewGenerationNotificationRequest());

        return;
      }

      // 동일 세대에서 발생한 추가 요청은 기존 방식 유지
      _hasAdditionalNotificationRequest = true;

      debugPrint('⏸️ FCM 처리 중 추가 주문내역 이동 요청 감지');

      return;
    }
    // 새로운 처리 시작 전 추가 요청 상태 초기화
    _hasAdditionalNotificationRequest = false;

    // 중복 인증 및 화면 이동 방지
    _isNotificationNavigationInProgress = true;

    // 153-15-5-6-5-10-4-6-5-6-5-5-4-2단계:
    // 최초 FCM 인증 시작 시 요청 세대 번호 보관
    final generation = _notificationNavigationGeneration;

    // 153-15-5-6-5-10-4-6-5-6-5-5-6단계:
    // 현재 실행 중인 최초 FCM 인증 세대 기록
    _activeNotificationNavigationGeneration = generation;

    // 153-15-5-6-5-10-4-6-5-6-5-4-2단계:
    // 공통 종료 처리에 전달할 검증 완료 세션 보관
    bool sessionValidated = false;
    String? validatedMemberId;
    String? validatedToken;

    try {
      final prefs = await SharedPreferences.getInstance();

      // 세션 조회 중 로그아웃 또는 요청 초기화 여부 확인
      if (!mounted ||
          generation != _notificationNavigationGeneration ||
          cartProvider.isLogoutInProgressOrRecoveryPending) {
        return;
      }

      // 알림 처리 시작 시점의 로그인 세션 고정
      final memberId = prefs.getString('member_id');
      final token = prefs.getString('jwt_token');

      if (memberId == null ||
          token == null ||
          prefs.getString('member_role') != 'ADMIN' ||
          AuthService.extractMemberIdFromJwt(token) != memberId) {
        return;
      }

      // 기존 관리자 인증 검증 메서드 재사용
      final isValid = await _validateNotificationAdminSession();

      // 서버 인증 도중 로그아웃 또는 요청 초기화 여부 확인
      if (!mounted ||
          generation != _notificationNavigationGeneration ||
          !isValid ||
          cartProvider.isLogoutInProgressOrRecoveryPending) {
        return;
      }

      // 인증 확인 중 로그인 세션 변경 보호
      if (prefs.getString('member_id') != memberId ||
          prefs.getString('jwt_token') != token ||
          prefs.getString('member_role') != 'ADMIN') {
        return;
      }

      // 153-15-5-6-5-10-4-6-5-6-5-4-2단계:
      // 서버 인증 및 로그인 세션 일치 검증 완료
      sessionValidated = true;
      validatedMemberId = memberId;
      validatedToken = token;

      final observer = NotificationNavigationObserver.instance;

      // 팝업 또는 확인할 수 없는 화면에서는 이동 보류
      if (!observer.hasTopRoute ||
          !observer.isTopPageRoute ||
          observer.isTopPopupRoute) {
        _savePendingNotificationNavigation(memberId: memberId, token: token);
        return;
      }

      // 독립 주문내역 화면이 이미 열려 있는 경우
      if (_isNotificationOrderScreenOpen) {
        if (_refreshNotificationOrderScreen()) {
          _clearPendingNotificationNavigation();
        } else {
          // 기존 주문내역 위에 다른 화면이 열려 있거나
          // 화면 종료 애니메이션이 진행 중인 경우
          _savePendingNotificationNavigation(memberId: memberId, token: token);
        }

        return;
      }

      // 153-15-5-6-5-10-4-6-5-6-6-2-4단계:
      // 메인 화면 및 고객용 장바구니 작업 보호
      if (_isMainFeedTopRoute()) {
        // 장바구니 작업 중에는 주문내역 이동 보류
        if (_currentNavigationIndex == _cartTabIndex) {
          _savePendingNotificationNavigation(memberId: memberId, token: token);

          return;
        }

        // 기존 메인 화면 주문내역 탭 이동
        _clearPendingNotificationNavigation();

        _openOrderTabFromNotification();

        return;
      }

      // 관리자센터 작업 범위가 아닌 경우 화면 이동 보류
      if (!_isAdminDashboardWorkScope()) {
        _savePendingNotificationNavigation(memberId: memberId, token: token);

        debugPrint('⏸️ FCM 고객용 작업 화면 보호 - 이동 보류');

        return;
      }

      // 기존 관리자 작업 화면을 유지하면서
      // 독립 주문내역 화면 생성
      _openNotificationOrderScreen();

      if (_isNotificationOrderScreenOpen) {
        _clearPendingNotificationNavigation();
      } else {
        // 독립 주문내역 화면 생성 실패 시 요청 보존
        _savePendingNotificationNavigation(memberId: memberId, token: token);
      }
    } catch (error) {
      debugPrint('⚠️ FCM 주문내역 이동 처리 실패: ${error.runtimeType}');
    } finally {
      // 153-15-5-6-5-10-4-6-5-6-5-5-4-4단계:
      // 최초 FCM 인증 세대 번호를 포함한 공통 종료 처리
      _finishNotificationNavigationProcessing(
        generation: generation,
        sessionValidated: sessionValidated,
        memberId: validatedMemberId,
        token: validatedToken,
      );
    }
  }

  // 153-15-5-6-5-10-4-6-5-6-3단계:
  // 팝업 종료 이후 보류된 관리자 FCM 화면 이동 재처리
  Future<void> _processPendingNotificationNavigation() async {
    if (!mounted ||
        !_supportsNotificationOrderScreen ||
        !_hasPendingNotificationNavigation ||
        _isNotificationNavigationInProgress) {
      return;
    }

    final cartProvider = context.read<CartProvider>();

    // 로그아웃 진행 및 복구 대기 중 보류 요청 폐기
    if (cartProvider.isLogoutInProgressOrRecoveryPending) {
      _clearPendingNotificationNavigation();
      return;
    }

    final observer = NotificationNavigationObserver.instance;

    // 팝업이 유지 중이면 계속 보류
    if (!observer.hasTopRoute ||
        !observer.isTopPageRoute ||
        observer.isTopPopupRoute) {
      return;
    }

    // 중복 인증 및 화면 이동 방지
    _isNotificationNavigationInProgress = true;

    // 153-15-5-6-5-10-4-6-5-6-5-5-4-3단계:
    // 보류 FCM 인증 시작 시 요청 세대 번호 보관
    final generation = _notificationNavigationGeneration;

    // 153-15-5-6-5-10-4-6-5-6-5-5-6단계:
    // 현재 실행 중인 보류 FCM 인증 세대 기록
    _activeNotificationNavigationGeneration = generation;

    // 153-15-5-6-5-10-4-6-5-6-5-4-3단계:
    // 재검증할 보류 요청의 기존 세션 보관
    final memberId = _pendingNotificationMemberId;
    final token = _pendingNotificationToken;

    bool sessionValidated = false;

    try {
      // 기존 보류 요청 세션 검증 메서드 재사용
      final isValid = await _validatePendingNotificationSession();

      // 153-15-5-6-5-10-4-6-5-6-5-5-4-3단계:
      // 보류 요청 인증 도중 로그아웃 또는 요청 초기화 확인
      if (!mounted || generation != _notificationNavigationGeneration) {
        return;
      }

      // 인증 실패 또는 로그아웃 진행 시 보류 요청 폐기
      if (!isValid ||
          memberId == null ||
          token == null ||
          cartProvider.isLogoutInProgressOrRecoveryPending) {
        _clearPendingNotificationNavigation();
        return;
      }

      // 153-15-5-6-5-10-4-6-5-6-5-4-3단계:
      // 보류 요청의 기존 세션 일치 여부 최종 확인
      if (!_hasPendingNotificationNavigation ||
          _pendingNotificationMemberId != memberId ||
          _pendingNotificationToken != token) {
        return;
      }

      // 보류 요청 관리자 세션 재검증 완료
      sessionValidated = true;

      // 인증 확인 중 새로운 팝업이 열렸는지 재확인
      if (!observer.hasTopRoute ||
          !observer.isTopPageRoute ||
          observer.isTopPopupRoute) {
        return;
      }

      // 기존 독립 주문내역 화면이 열려 있는 경우
      if (_isNotificationOrderScreenOpen) {
        if (_refreshNotificationOrderScreen()) {
          _clearPendingNotificationNavigation();
        }

        // 다른 화면에 가려져 있다면 계속 보류
        return;
      }

      // 153-15-5-6-5-10-4-6-5-6-6-2-5단계:
      // 보류 FCM 재처리 시 고객용 작업 화면 보호
      if (_isMainFeedTopRoute()) {
        // 장바구니 작업 중에는 기존 보류 요청 유지
        if (_currentNavigationIndex == _cartTabIndex) {
          debugPrint('⏸️ FCM 장바구니 작업 중 - 보류 요청 유지');

          return;
        }

        // 안전한 메인 화면에서 기존 주문내역 탭 이동
        _clearPendingNotificationNavigation();

        _openOrderTabFromNotification();

        return;
      }

      // 관리자센터 작업 범위가 아니면 기존 보류 요청 유지
      if (!_isAdminDashboardWorkScope()) {
        debugPrint('⏸️ FCM 고객용 작업 화면 - 보류 요청 유지');

        return;
      }

      // 기존 관리자 작업 화면을 유지하면서 독립 주문내역 생성
      _openNotificationOrderScreen();

      // 독립 주문내역 화면 생성 성공 시에만 보류 요청 제거
      if (_isNotificationOrderScreenOpen) {
        _clearPendingNotificationNavigation();
      }
    } catch (error) {
      // 153-15-5-6-5-10-4-6-5-6-5-5-8단계:
      // 현재 세대의 요청에 대해서만 예외 처리 수행
      if (mounted && generation == _notificationNavigationGeneration) {
        _clearPendingNotificationNavigation();
      }

      debugPrint('⚠️ FCM 보류 요청 처리 실패: ${error.runtimeType}');
    } finally {
      // 153-15-5-6-5-10-4-6-5-6-5-5-4-4단계:
      // 보류 FCM 인증 세대 번호를 포함한 공통 종료 처리
      _finishNotificationNavigationProcessing(
        generation: generation,
        sessionValidated: sessionValidated,
        memberId: memberId,
        token: token,
      );
    }
  }

  // 153-15-5-6-5-10-4-6-5-6-5-5-4-4단계:
  // 관리자 FCM 인증 및 화면 이동 종료 공통 처리
  // 이전 세대의 비동기 인증 결과 보호
  void _finishNotificationNavigationProcessing({
    required int generation,
    required bool sessionValidated,
    required String? memberId,
    required String? token,
  }) {
    // 153-15-5-6-5-10-4-6-5-6-5-5-8단계:
    // 실제 실행 중인 인증 작업의 종료 여부 확인
    if (_activeNotificationNavigationGeneration != generation) {
      return;
    }

    // 종료된 인증 작업의 세대 번호 및 처리 잠금 해제
    _activeNotificationNavigationGeneration = null;
    _isNotificationNavigationInProgress = false;

    if (!mounted || !_supportsNotificationOrderScreen) {
      return;
    }

    // 이전 세대의 인증 결과는 현재 요청 상태에 반영하지 않음
    if (generation != _notificationNavigationGeneration) {
      debugPrint('🛡️ FCM 이전 세대 인증 종료 결과 무효화');

      final cartProvider = context.read<CartProvider>();

      // 로그아웃 진행 및 복구 대기 중에는 재처리하지 않음
      if (cartProvider.isLogoutInProgressOrRecoveryPending) {
        return;
      }

      // 현재 세대에 보관된 새로운 요청이 있다면 재처리 예약
      if (_hasPendingNotificationNavigation) {
        debugPrint('▶️ FCM 이전 인증 종료 후 새로운 세대 요청 재처리');

        _schedulePendingNotificationNavigation();
      }

      return;
    }

    // 처리 중 발생한 추가 요청 및 화면 변경 상태 확보
    final hasAdditionalRequest = _hasAdditionalNotificationRequest;

    final hasRouteChanged = _hasNotificationRouteChangedDuringProcessing;

    // 현재 세대의 추가 요청 상태 초기화
    _hasAdditionalNotificationRequest = false;
    _hasNotificationRouteChangedDuringProcessing = false;

    final cartProvider = context.read<CartProvider>();

    // 인증 실패 또는 로그아웃 진행 시 보류 요청 폐기
    if (!sessionValidated ||
        memberId == null ||
        token == null ||
        cartProvider.isLogoutInProgressOrRecoveryPending) {
      _clearPendingNotificationNavigation();
      return;
    }

    // 추가 알림 요청을 기존 검증 세션에 연결
    if (hasAdditionalRequest) {
      _savePendingNotificationNavigation(memberId: memberId, token: token);
    }

    // 실제 보류 요청이 없으면 재처리하지 않음
    if (!_hasPendingNotificationNavigation) {
      return;
    }

    // 추가 요청 또는 화면 변경 발생 시에만 재처리 예약
    if (hasAdditionalRequest || hasRouteChanged) {
      debugPrint('▶️ FCM 인증 종료 후 보류 요청 재처리 예약');

      _schedulePendingNotificationNavigation();
    }
  }

  // 153-11-9-11-6-7-2단계: 이미지 미등록 및 로딩 실패 공통 화면
  Widget _buildImageFallback({
    double? width,
    double? height,
    double iconSize = 40,
  }) {
    return Container(
      width: width,
      height: height,
      color: const Color(0xFFF1EEE6),
      child: Center(
        child: Icon(
          Icons.image_outlined,
          color: const Color(0xFF244C3A),
          size: iconSize,
        ),
      ),
    );
  }

  // 144-27-7단계: 서버에서 공개 공지사항 조회
  Future<void> _fetchNotices() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('jwt_token');

      if (token == null || token.isEmpty) {
        if (!mounted) return;
        setState(() {
          _notices = [];
        });
        return;
      }

      final response = await http
          .get(
            Uri.parse('${ApiConfig.baseUrl}/api/notices'),
            headers: {'Authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 15));

      if (!mounted) return;

      if (response.statusCode == 200) {
        final List<dynamic> data = jsonDecode(utf8.decode(response.bodyBytes));

        setState(() {
          _notices = data;
        });

        debugPrint('📢 공지사항 ${data.length}개 조회 완료');
      } else {
        debugPrint('❌ 공지사항 조회 실패: ${response.statusCode}');
      }
    } catch (e) {
      debugPrint('❌ 공지사항 조회 오류: $e');
    }
  }

  // 146-3-12-2단계: 장터홈 대표 공지 조회
  Future<void> _fetchHomeFeaturedNotice() async {
    try {
      final response = await http
          .get(Uri.parse('${ApiConfig.baseUrl}/api/notices/home-featured'))
          .timeout(const Duration(seconds: 15));

      if (!mounted) return;

      if (response.statusCode == 200) {
        final data = jsonDecode(utf8.decode(response.bodyBytes));

        if (data is Map<String, dynamic>) {
          setState(() {
            _homeFeaturedNotice = data;
          });

          debugPrint('✅ 장터홈 대표 공지 조회 성공');
        }
      } else if (response.statusCode == 204) {
        setState(() {
          _homeFeaturedNotice = null;
        });

        debugPrint('📢 지정된 장터홈 대표 공지가 없습니다.');
      } else {
        debugPrint('❌ 대표 공지 조회 실패: ${response.statusCode}');
      }
    } catch (e) {
      debugPrint('❌ 장터홈 대표 공지 조회 오류: $e');
    }
  }

  // 145-34-3단계: 고객 장터홈 공개 배너 조회

  Future<void> _fetchBanners() async {
    try {
      final response = await http
          .get(Uri.parse('${ApiConfig.baseUrl}/api/banners'))
          .timeout(const Duration(seconds: 15));

      if (!mounted) return;

      if (response.statusCode == 200) {
        final List<dynamic> data = jsonDecode(utf8.decode(response.bodyBytes));

        final updatedBanners = data
            .map((item) => Map<String, dynamic>.from(item))
            .toList();

        final bool bannerCountChanged =
            _banners.length != updatedBanners.length;

        // 배너 개수가 바뀌면 자동 슬라이드 타이머 일시 종료
        if (bannerCountChanged) {
          _bannerTimer?.cancel();
        }

        setState(() {
          if (bannerCountChanged) {
            _currentBannerIndex = 0;

            // 153-11-9-11-6-8-6-4단계: 배너 위치 표시 상태 동기화
            _bannerIndexNotifier.value = 0;
          }

          _banners = updatedBanners;
        });

        // 145-35-7단계: 실제 PageView 위치도 첫 페이지로 초기화
        if (bannerCountChanged && _bannerPageController.hasClients) {
          _bannerPageController.jumpToPage(0);
        }

        // 배너 조회 완료 후 자동 슬라이드 시작
        _startBannerAutoSlide();

        debugPrint('✅ 공개 배너 ${_banners.length}개 조회 완료');
      } else {
        debugPrint('❌ 배너 조회 실패: ${response.statusCode}');
      }
    } catch (e) {
      debugPrint('❌ 배너 조회 오류: $e');
    }
  }

  // 💡 메인 하단 네비게이션 인덱스
  // 146-2-1단계: 쇼핑몰 하단 메뉴 인덱스 정의
  static const int _homeTabIndex = 0;
  static const int _categoryTabIndex = 1;

  // 153-12-7-13-9-6-5-2단계:
  // 장바구니 탭 인덱스 정의
  static const int _cartTabIndex = 2;

  static const int _orderTabIndex = 3;

  // 마이페이지는 추후 추가 예정

  // 현재 선택된 하단 메뉴
  late int _currentNavigationIndex;

  // 153-15-5-6-5-10-4-6-5-6-6-2-6-1단계:
  // Android FCM 보류 요청 재처리를 위한 이전 탭 상태 관리
  int? _previousNotificationNavigationIndex;

  // 153-11-9-11-6-8-7-2단계: 상품 목록 화면 최초 방문 여부 관리
  bool _hasVisitedCategoryProducts = false;
  bool _hasVisitedSelectedBanchans = false;

  // 카테고리 종류 정의
  // 148-3-7-4단계: 기타 카테고리 추가
  final List<String> categories = ['전체', '국·탕', '찌개·조림', '김치', '밑반찬', '기타'];
  final BanchanService _banchanService = BanchanService();
  late Future<List<Banchan>> _banchanFuture;

  // 153-12-7-13-9-4-7-2단계:
  // 상품 목록 조회 중복 요청 방지
  Future<List<Banchan>>? _activeBanchanRequest;

  // 153-12-7-13-9-4-7-7-3-2단계:
  // 마지막 정상 상품 목록 및 조회 오류 상태 관리
  List<Banchan> _lastSuccessfulBanchans = [];
  String? _banchanLoadError;
  bool _hasSuccessfulBanchanLoad = false;

  final GlobalKey<OrderListScreenState> _orderListKey =
      GlobalKey<OrderListScreenState>();

  // 153-15-5-6-5-10-4-6-5-1단계:
  // Android 관리자 FCM 전용 독립 주문내역 화면 관리

  // 기존 주문내역 탭과 독립된 GlobalKey
  final GlobalKey<OrderListScreenState> _notificationOrderListKey =
      GlobalKey<OrderListScreenState>();

  // FCM 전용 주문내역 화면 중복 생성 방지
  bool _isNotificationOrderScreenOpen = false;

  // 153-15-5-6-5-10-4-6-5-4-1단계:
  // FCM 전용 독립 주문내역 화면 Route 관리
  MaterialPageRoute<void>? _notificationOrderRoute;

  // 153-15-5-6-5-10-4-6-5-6-6-2-1단계:
  // 관리자센터 진입 Route 및 작업 범위 관리
  MaterialPageRoute<void>? _adminDashboardRoute;
  // FCM 알림 클릭 처리 중복 실행 방지
  bool _isNotificationNavigationInProgress = false;

  // 153-15-5-6-5-10-4-6-5-6-5-5-4-1단계:
  // 이전 비동기 FCM 인증 및 화면 이동 요청 무효화
  int _notificationNavigationGeneration = 0;

  // 153-15-5-6-5-10-4-6-5-6-5-5-5단계:
  // 현재 실행 중인 FCM 인증 작업의 세대 번호 관리
  int? _activeNotificationNavigationGeneration;

  // 153-15-5-6-5-10-4-6-5-6-5-1단계:
  // 인증 및 화면 이동 처리 중 추가 FCM 요청 감지
  bool _hasAdditionalNotificationRequest = false;

  // 인증 및 화면 이동 처리 중 최상단 화면 변경 감지
  bool _hasNotificationRouteChangedDuringProcessing = false;

  // 153-15-5-6-5-10-4-6-5-3-5-2단계:
  // Android 관리자 FCM 화면 이동 보류 상태 관리

  // 팝업 종료 이후 처리할 주문내역 이동 요청
  bool _hasPendingNotificationNavigation = false;

  // 보류 요청이 발생한 로그인 회원번호
  String? _pendingNotificationMemberId;

  // 보류 요청이 발생한 로그인 JWT
  String? _pendingNotificationToken;

  // 화면 변경 이후 이동 처리 예약 중복 방지
  bool _isNotificationNavigationScheduled = false;

  // 지금 방송중인 상품만 보기 필터 스위치 상태
  bool _showOnlyLive = false;

  // 143-7단계: 홈 화면 카테고리 선택 상태
  String _selectedCategory = '전체';

  // 143-10-4단계: 공지사항 표시 여부
  // 추후 관리자 설정 및 서버 데이터와 연결 예정
  final bool _showNotice = true;

  // 144-27-3단계: 서버에서 조회한 공개 공지사항 목록
  List<dynamic> _notices = [];

  // 146-3-12-1단계: 관리자가 지정한 장터홈 대표 공지
  Map<String, dynamic>? _homeFeaturedNotice;

  // 145-34-2단계: 고객 장터홈 공개 배너 목록
  List<Map<String, dynamic>> _banners = [];

  // 145-34-8단계: 현재 표시 중인 배너 번호
  int _currentBannerIndex = 0;
  // 153-11-9-11-6-8-6-1단계: 배너 위치 표시 전용 상태 관리
  final ValueNotifier<int> _bannerIndexNotifier = ValueNotifier<int>(0);

  // 147-3-4-2단계: 전체 목록 화면의 추천 반찬 여부
  bool _showRecommendedSelection = false;

  // 145-35-2단계: 배너 슬라이드 제어
  final PageController _bannerPageController = PageController();

  // 145-35-2단계: 자동 슬라이드 타이머
  Timer? _bannerTimer;

  // 150-9-10-17: 푸시 알림 클릭 시 주문내역 탭으로 이동
  void _openOrderTabFromNotification() {
    if (!mounted) return;

    // 150-9-10-24: 처리한 알림 이동 요청 초기화
    NotificationService.pendingOpenOrderTab = false;

    setState(() {
      _currentNavigationIndex = _orderTabIndex;
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      _orderListKey.currentState?.refreshOrders();
    });

    debugPrint('🔔 푸시 알림 클릭 → 주문내역 탭 이동');
  }

  // 151-27단계: 공지사항 상세 팝업 공통 함수
  void _showNoticeDetail(Map<String, dynamic> notice) {
    if (!mounted) return;

    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFFF8F4E9),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(
          notice['title']?.toString() ?? '공지사항',
          style: const TextStyle(
            color: Color(0xFF244C3A),
            fontSize: 19,
            fontWeight: FontWeight.w700,
          ),
        ),
        content: SingleChildScrollView(
          child: Text(
            notice['content']?.toString() ?? '',
            style: const TextStyle(
              fontSize: 15,
              height: 1.6,
              color: Color(0xFF333333),
            ),
          ),
        ),
        actions: [
          OutlinedButton(
            onPressed: () {
              Navigator.pop(dialogContext);

              if (!mounted) return;

              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => NoticeListScreen(notices: _notices),
                ),
              );
            },
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFF244C3A),
              side: const BorderSide(color: Color(0xFF244C3A)),
            ),
            child: const Text('전체 공지 목록'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text(
              '닫기',
              style: TextStyle(
                color: Color(0xFF244C3A),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // 151-34-1단계: 공지사항 알림 중복 처리 방지
  bool _isOpeningNoticeFromNotification = false;

  // 151-34-1단계: FCM 공지사항 ID로 상세 팝업 열기
  Future<void> _openNoticeFromNotification(int noticeId) async {
    if (!mounted || _isOpeningNoticeFromNotification) {
      debugPrint('⚠️ 공지사항 알림 중복 실행 방지');
      return;
    }

    _isOpeningNoticeFromNotification = true;

    try {
      debugPrint('📢 FCM 공지사항 상세 열기 요청: $noticeId');

      // 최신 공지사항 목록 조회
      await _fetchNotices();

      if (!mounted) return;

      // 공지사항 ID로 대상 검색
      Map<String, dynamic>? targetNotice;

      for (final item in _notices) {
        if (item is! Map) continue;

        final id = int.tryParse(item['id']?.toString() ?? '');

        if (id == noticeId) {
          targetNotice = Map<String, dynamic>.from(item);
          break;
        }
      }

      if (targetNotice == null) {
        debugPrint('❌ 공지사항을 찾을 수 없습니다. ID: $noticeId');

        // 153-15-5-6-5-10-4-6-5-6-10-5-9-14-4-4단계:
        // 삭제·비공개 등으로 조회할 수 없는 공지사항
        // 알림 이동 요청 초기화
        if (NotificationService.pendingNoticeId == noticeId) {
          NotificationService.pendingNoticeId = null;

          debugPrint('🧹 조회할 수 없는 공지사항 알림 이동 요청 초기화: $noticeId');
        }

        return;
      }

      // 처리 완료된 알림 이동 요청 초기화
      if (NotificationService.pendingNoticeId == noticeId) {
        NotificationService.pendingNoticeId = null;
      }

      // 기존 공지사항 상세 팝업 재사용
      _showNoticeDetail(targetNotice);

      debugPrint('✅ FCM 공지사항 상세 팝업 열기 완료: $noticeId');
    } catch (e) {
      debugPrint('❌ 공지사항 알림 이동 오류: $e');
    } finally {
      _isOpeningNoticeFromNotification = false;
    }
  }

  @override
  void initState() {
    super.initState();

    // 153-15-5-6-5-10-4-6-5-3-5-6단계:
    // Android FCM 전용 최상단 화면 변경 알림 구독
    if (_supportsNotificationOrderScreen) {
      NotificationNavigationObserver.instance.routeChanges.addListener(
        _onNotificationRouteChanged,
      );
    }

    // 150-9-10-21: 로컬 알림 클릭 시 주문내역 화면으로 이동
    NotificationService.onNotificationTap = _openOrderTabFromNotification;

    // 153-15-5-6-5-10-4-6-5-6-8-3단계:
    // Android 관리자 전용 로컬 알림 클릭 콜백 연결
    if (_supportsNotificationOrderScreen) {
      NotificationService.onAdminOrderNotificationTap = () {
        if (!mounted) {
          return;
        }

        debugPrint('📦 Android 관리자 로컬 알림 클릭 처리 시작');

        unawaited(_handleAdminOrderNotification());
      };
    }

    // 151-30단계: 공지사항 알림 클릭 시 해당 공지 상세 팝업 열기
    NotificationService.onNoticeTap = _openNoticeFromNotification;

    // 151-25단계: 백그라운드 FCM 알림 종류 구분
    // 151-25단계: 백그라운드 FCM 알림 종류 구분
    // 153-15-5-6-5-10-4-6-5-6-7단계:
    // Android 관리자 전용 FCM 주문내역 화면 이동 연결
    _fcmOpenedSubscription = FirebaseMessaging.onMessageOpenedApp.listen((
      RemoteMessage message,
    ) {
      if (!mounted) {
        return;
      }

      debugPrint('🔔 메인 화면에서 FCM 알림 클릭 감지');
      debugPrint('🔎 FCM 데이터: ${message.data}');

      // 기존 알림 데이터 처리 유지
      NotificationService.handleNotificationData(message.data);

      // Android 관리자 신규 주문 및 입금확인 요청 알림
      if (_isAdminOrderNotification(message.data)) {
        // 153-15-5-6-5-10-4-6-5-6-8-5-7-4단계:
        // 관리자 알림 이동 요청이 차단된 경우 이동 처리 방지
        if (!NotificationService.pendingAdminOrderNavigation) {
          return;
        }

        debugPrint('📦 Android 관리자 전용 FCM 이동 요청');

        unawaited(_handleAdminOrderNotification());

        return;
      }

      // 기존 공지사항 알림 처리 유지
      final noticeId = NotificationService.pendingNoticeId;

      if (noticeId != null) {
        debugPrint('📢 공지사항 알림 클릭: $noticeId');

        if (NotificationService.onNoticeTap != null) {
          NotificationService.onNoticeTap!(noticeId);
        }
      } else {
        // 기존 고객용 주문내역 이동 유지
        _openOrderTabFromNotification();
      }
    });

    // 150-9-10-8: 알림 클릭으로 진입하면 주문내역 탭 선택
    _currentNavigationIndex = widget.openOrderTab
        ? _orderTabIndex
        : _homeTabIndex;

    // 153-12-7-13-9-4-7-2단계:
    // 최초 조회에도 중복 요청 방지 적용
    _banchanFuture = _requestBanchanList();
    _checkAdminRole();

    // 144-27-8단계: 메인 홈 진입 시 공지사항 조회
    _fetchNotices();

    // 146-3-12-4단계: 메인 홈 진입 시 대표 공지 조회
    _fetchHomeFeaturedNotice();

    // 145-34-4단계: 메인 홈 진입 시 공개 배너 조회
    _fetchBanners();

    // 151-32-1단계: 앱 종료 상태에서 클릭한 공지사항 알림 처리
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      final noticeId = NotificationService.pendingNoticeId;

      if (noticeId != null) {
        debugPrint('📢 앱 종료 상태에서 전달된 공지사항 ID: $noticeId');

        _openNoticeFromNotification(noticeId);
      }
    });
  }

  // 145-35-4단계: 배너 자동 슬라이드 자원 정리
  @override
  void dispose() {
    // 153-15-5-6-5-10-4-6-5-6-6-1단계:
    // Android 관리자 FCM 전용 화면 이동 자원 정리
    if (_supportsNotificationOrderScreen) {
      // 최상단 화면 변경 알림 구독 해제
      NotificationNavigationObserver.instance.routeChanges.removeListener(
        _onNotificationRouteChanged,
      );

      // FCM 보류 요청 및 추가 요청 상태 초기화
      _resetNotificationNavigationRequests();

      // 화면 이동 예약 상태 초기화
      _isNotificationNavigationScheduled = false;
    }

    _bannerTimer?.cancel();
    _bannerPageController.dispose();

    // 150-9-10-23: FCM 알림 클릭 이벤트 구독 취소
    _fcmOpenedSubscription?.cancel();

    // 150-9-10-21: 메인 화면 종료 시 알림 클릭 콜백 해제
    NotificationService.onNotificationTap = null;
    // 151-31-1단계: 메인 화면 종료 시 공지사항 알림 콜백 해제
    NotificationService.onNoticeTap = null;

    // 153-15-5-6-5-10-4-6-5-6-8-4단계:
    // Android 관리자 전용 로컬 알림 클릭 콜백 해제
    if (_supportsNotificationOrderScreen) {
      NotificationService.onAdminOrderNotificationTap = null;
    }

    // 153-11-9-11-6-8-6-5단계: 배너 상태 관리 자원 해제
    _bannerIndexNotifier.dispose();

    super.dispose();
  }

  // 145-35-5단계: 5초 간격 배너 자동 슬라이드
  void _startBannerAutoSlide() {
    // 기존 타이머가 있다면 먼저 종료
    _bannerTimer?.cancel();

    // 배너가 1개 이하라면 자동 슬라이드 불필요
    if (_banners.length <= 1) return;

    _bannerTimer = Timer.periodic(const Duration(seconds: 5), (timer) {
      // 화면이 종료되었거나 컨트롤러가 연결되지 않았다면 이동하지 않음
      if (!mounted || !_bannerPageController.hasClients) return;

      // 장터홈 화면에서만 자동 슬라이드
      if (_currentNavigationIndex != 0) return;

      // 다음 배너 번호 계산
      final nextIndex = (_currentBannerIndex + 1) % _banners.length;

      // 다음 배너로 부드럽게 이동
      _bannerPageController.animateToPage(
        nextIndex,
        duration: const Duration(milliseconds: 500),
        curve: Curves.easeInOut,
      );
    });
  }

  // 145-36-3단계: LIVE 배너 클릭 시 방송 상품 보기
  void _onLiveBannerTap() {
    setState(() {
      // 모든 카테고리에서 라이브 상품 검색
      _selectedCategory = '전체';

      // 라이브 방송 상품만 표시
      _showOnlyLive = true;

      // 뒤로가기 시 장터홈으로 복귀
      _categoryReturnIndex = _homeTabIndex;

      // 상품 목록 전용 화면으로 이동
      _currentNavigationIndex = 4;
    });

    // LIVE 상품 목록 최신 상태 조회
    _refreshBanchanList();

    debugPrint('🔴 LIVE 배너 클릭 → 라이브 상품 목록 화면 이동');
  }

  // 153-12-7-13-9-4-7-2단계:
  // 상품 목록 공통 갱신 및 중복 요청 방지
  Future<List<Banchan>> _requestBanchanList() async {
    final activeRequest = _activeBanchanRequest;

    if (activeRequest != null) {
      debugPrint('⏳ 상품 목록 조회 중 - 기존 요청 재사용');
      return activeRequest;
    }

    debugPrint('🔄 할미샵 상품 목록 서버 조회');

    final request = _loadBanchanListWithRecovery();
    _activeBanchanRequest = request;

    try {
      return await request;
    } finally {
      // 153-12-7-13-9-4-7-7-4-4단계:
      // 상품 조회 종료 및 재시도 버튼 상태 갱신
      if (mounted) {
        setState(() {
          _activeBanchanRequest = null;
        });
      } else {
        _activeBanchanRequest = null;
      }
    }
  }

  // 153-12-7-13-9-4-7-7-3-2단계:
  // 상품 조회 실패 시 마지막 정상 목록 유지
  Future<List<Banchan>> _loadBanchanListWithRecovery() async {
    final products = await _banchanService.fetchBanchanList();
    final loadError = _banchanService.lastBanchanLoadError;

    if (!mounted) {
      return products;
    }

    if (loadError != null) {
      setState(() {
        _banchanLoadError = loadError;
      });

      debugPrint(
        '⚠️ 상품 목록 조회 실패 - 이전 정상 목록 '
        '${_lastSuccessfulBanchans.length}개 유지',
      );

      return _lastSuccessfulBanchans;
    }

    setState(() {
      _lastSuccessfulBanchans = List<Banchan>.of(products);
      _hasSuccessfulBanchanLoad = true;
      _banchanLoadError = null;
    });

    debugPrint('✅ 상품 목록 정상 갱신: ${products.length}개');

    return _lastSuccessfulBanchans;
  }

  Future<void> _refreshBanchanList() async {
    if (!mounted) return;

    // 이미 조회 중이면 기존 요청 완료까지 대기
    final activeRequest = _activeBanchanRequest;

    if (activeRequest != null) {
      debugPrint('⏳ 상품 목록 새로고침 중복 요청 방지');
      await activeRequest;
      return;
    }

    final future = _requestBanchanList();

    setState(() {
      _banchanFuture = future;
    });

    await future;
  }

  // 153-12-7-13-9-6-5-2단계:
  // 장바구니 진입 시 최신 상품 정보 공통 갱신
  Future<void> _refreshCartOnEntry() async {
    if (!mounted) return;

    // 현재 장바구니 화면에서만 실행
    if (_currentNavigationIndex != _cartTabIndex) {
      return;
    }

    final cartProvider = context.read<CartProvider>();

    debugPrint('🛒 장바구니 최신 상품 정보 확인 시작');

    final result = await cartProvider.refreshCartProducts();

    if (!mounted) return;

    if (result.success) {
      debugPrint('✅ 장바구니 최신 상품 정보 확인 완료');
    } else {
      debugPrint(
        '⚠️ 장바구니 상품 정보 갱신 실패: '
        '${result.errorMessage}',
      );
    }
  }

  // 153-12-7-13-9-4-7-3단계:
  // 상품 상세화면 이동 및 복귀 시 상품 목록 자동 갱신
  Future<void> _openBanchanDetail(Banchan banchan) async {
    if (!mounted) return;

    // 153-12-7-13-9-4-7-7-4-7단계:
    // 최신 상품 정보 확인 중 상세화면 진입 보호
    if (_activeBanchanRequest != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('최신 반찬 정보를 확인하고 있어요. 잠시만 기다려 주세요.'),
          backgroundColor: Color(0xFF244C3A),
        ),
      );
      return;
    }

    // 상품 조회 실패 상태에서 상세화면 진입 보호
    if (_banchanLoadError != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('최신 반찬 정보를 확인하지 못했어요. 다시 시도해 주세요.'),
          backgroundColor: Color(0xFF244C3A),
        ),
      );
      return;
    }

    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (detailContext) => BanchanDetailScreen(
          banchan: banchan,
          onNavigateToTab: (index) {
            if (!mounted || !detailContext.mounted) return;

            // 상품 상세화면 닫기
            Navigator.pop(detailContext);

            // 기존 메인 화면 탭 변경
            setState(() {
              _currentNavigationIndex = index;
            });

            // 153-12-7-13-9-6-5-4단계:
            // 상품 상세화면에서 장바구니 이동 시 최신 정보 갱신
            if (index == _cartTabIndex) {
              _refreshCartOnEntry();
            }

            // 주문내역 탭 최신 정보 조회
            if (index == _orderTabIndex) {
              _orderListKey.currentState?.refreshOrders();
            }
          },
        ),
      ),
    );

    if (!mounted) return;

    // 상세화면에서 복귀하면 최신 상품 목록 조회
    debugPrint('🔄 상품 상세화면 복귀 - 상품 목록 자동 갱신');

    await _refreshBanchanList();
  }

  // 153-12-7-13-9-4-7-7-4-1단계:
  // 고객용 상품 목록 조회 오류 공통 안내
  Widget _buildBanchanLoadError() {
    final loadError = _banchanLoadError;

    // 오류가 없으면 안내 영역 숨김
    if (loadError == null) {
      return const SizedBox.shrink();
    }

    final isLoading = _activeBanchanRequest != null;

    final hasPreviousProducts =
        _hasSuccessfulBanchanLoad && _lastSuccessfulBanchans.isNotEmpty;

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF4E5),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE4B67E)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.wifi_off_rounded,
                color: Color(0xFFF47B08),
                size: 26,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      hasPreviousProducts
                          ? '반찬 목록을 갱신하지 못했어요.'
                          : '반찬 목록을 불러오지 못했어요.',
                      style: const TextStyle(
                        color: Color(0xFF244C3A),
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      loadError,
                      style: const TextStyle(
                        color: Color(0xFF795548),
                        fontSize: 12,
                        height: 1.5,
                      ),
                    ),
                    if (hasPreviousProducts) ...[
                      const SizedBox(height: 4),
                      const Text(
                        '이전에 조회한 반찬을 보여드리고 있어요.',
                        style: TextStyle(
                          color: Color(0xFF795548),
                          fontSize: 12,
                          height: 1.5,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: isLoading
                  ? null
                  : () async {
                      await _refreshBanchanList();
                    },
              icon: isLoading
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh, size: 18),
              label: Text(isLoading ? '다시 불러오는 중...' : '다시 시도'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF244C3A),
                foregroundColor: Colors.white,
                minimumSize: const Size(0, 44),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // 153-15-6-4-4-11-6-2단계:
  // 개인 설정 내 정보 화면 이동
  //
  // 고객 및 관리자 공통 사용
  // 기존 메인피드 및 선택된 탭 유지
  // 로그아웃 진행 및 복구 대기 중 이동 차단
  // 내 정보 화면 중복 생성 방지
  // 기존 관리자 FCM 화면 이동 정책 유지
  // ==========================================
  Future<void> _openMemberProfileScreen() async {
    // 기존 화면 종료 여부 확인
    if (!mounted) return;

    final cartProvider = context.read<CartProvider>();

    // 로그아웃 진행 및 복구 대기 중 이동 차단
    if (cartProvider.isLogoutInProgressOrRecoveryPending) {
      return;
    }

    // 현재 메인피드가 최상단 화면인지 확인
    final mainFeedRoute = ModalRoute.of(context);

    if (mainFeedRoute == null ||
        !mainFeedRoute.isActive ||
        !mainFeedRoute.isCurrent) {
      return;
    }

    // 기존 메인피드를 유지하면서 내 정보 화면 추가
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: '/member/profile'),
        maintainState: true,
        builder: (_) => const MemberProfileScreen(),
      ),
    );
  }

  // ==========================================
  // 153-15-6-4-2단계:
  // 개인 설정 메뉴 연결을 위한 로그아웃 기능 분리
  //
  // 기존 장바구니 저장 기능 유지
  // 기존 FCM 토큰 해제 기능 유지
  // Android 관리자 알림 이동 요청 초기화 유지
  // 기존 로그아웃 실패 및 예외 처리 유지
  // 기존 로그인 화면 이동 방식 유지
  // ==========================================

  void _showLogoutDialog() {
    showDialog(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('로그아웃'),
          content: const Text('정말 로그아웃하시겠습니까?'),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(dialogContext);
              },
              child: const Text('취소'),
            ),
            ElevatedButton(
              onPressed: () async {
                // 비동기 작업 전에 장바구니 Provider 확보
                final cartProvider = context.read<CartProvider>();

                // 로그아웃 확인창 닫기
                Navigator.pop(dialogContext);

                try {
                  // 153-15-5-6-5-10-4-6-5-6-5-5-3단계:
                  // 로그아웃 시작 전 Android 관리자 FCM 이동 요청 초기화
                  if (_supportsNotificationOrderScreen) {
                    _resetNotificationNavigationRequests();
                  }

                  final loggedOut = await cartProvider.logoutWithCartSaved(
                    beforeLogout: (memberId, jwtToken) async {
                      // 로그아웃 대상 회원의 FCM 연결 해제 및 기기 토큰 삭제
                      final fcmReleased =
                          await NotificationService.unregisterAndDeleteToken(
                            expectedMemberId: memberId,
                            expectedToken: jwtToken,
                          );

                      if (!fcmReleased) {
                        debugPrint('⚠️ FCM 연결 해제 또는 기기 토큰 삭제 실패');
                      }
                    },
                  );

                  // 5-7-4-6단계:
                  // 로그아웃 중단 및 실패 고객 안내
                  // 153-15-6-4-2-1단계: State 생명주기 보호
                  if (!mounted) return;

                  if (!loggedOut) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          '로그아웃을 완료하지 못했어요.\n'
                          '잠시 후 다시 시도해 주세요.',
                        ),
                        backgroundColor: Color(0xFF80501F),
                        duration: Duration(seconds: 4),
                      ),
                    );

                    return;
                  }
                } catch (e) {
                  debugPrint('⚠️ 로그아웃 처리 실패: ${e.runtimeType}');

                  // 153-15-6-4-2-1단계: State 생명주기 보호
                  if (!mounted) return;

                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        '로그아웃 처리 중 문제가 발생했어요.\n'
                        '잠시 후 다시 시도해 주세요.',
                      ),
                      backgroundColor: Color(0xFF80501F),
                      duration: Duration(seconds: 4),
                    ),
                  );

                  return;
                }

                // 153-15-6-4-2-1단계:
                // 로그인 화면 이동 전 State 생명주기 최종 확인
                if (!mounted) return;

                // 로그인 화면으로 이동
                Navigator.pushAndRemoveUntil(
                  context,
                  MaterialPageRoute(builder: (context) => const LoginScreen()),
                  (route) => false,
                );
              },
              child: const Text('로그아웃'),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    // 153-15-5-6-5-10-4-6-5-6-6-2-6-1단계:
    // Android 메인 화면 탭 변경 감지
    if (_supportsNotificationOrderScreen) {
      final previousIndex = _previousNotificationNavigationIndex;

      // 현재 탭 상태 기록
      _previousNotificationNavigationIndex = _currentNavigationIndex;

      // 장바구니 작업 종료 여부 확인
      if (previousIndex == _cartTabIndex &&
          _currentNavigationIndex != _cartTabIndex) {
        final generation = _notificationNavigationGeneration;

        // 화면 갱신 완료 이후 보류 요청 재처리 확인
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || generation != _notificationNavigationGeneration) {
            return;
          }

          _checkPendingNotificationAfterTabChange();
        });
      }
    }
    // 153-11-9-11-6-8-7-3단계: 상품 목록 최초 방문 여부 확인
    if (_currentNavigationIndex == 4) {
      _hasVisitedCategoryProducts = true;
    }

    if (_currentNavigationIndex == 5) {
      _hasVisitedSelectedBanchans = true;
    }
    // 💡 1. 하단 메뉴 선택에 따라 다른 화면을 보여줍니다.
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;

        // 148단계: 카테고리별 상품 목록 뒤로가기
        if (_currentNavigationIndex == 4) {
          setState(() {
            _currentNavigationIndex = _categoryReturnIndex;
          });

          // 장터홈으로 복귀할 때 최신 상품 목록 조회
          if (_currentNavigationIndex == _homeTabIndex) {
            await _refreshBanchanList();
          }

          return;
        }

        // 146-2-6-8단계: 상품 목록에서는 진입했던 화면으로 복귀
        // 147-2-4-8단계: 선택 반찬 전체 목록에서 장터홈으로 복귀
        if (_currentNavigationIndex == 5) {
          setState(() {
            _currentNavigationIndex = _homeTabIndex;
          });

          // 장터홈 복귀 시 최신 상품 목록 조회
          await _refreshBanchanList();

          return;
        }

        // 카테고리, 장바구니, 주문내역에서는 장터홈으로 이동
        if (_currentNavigationIndex != _homeTabIndex) {
          setState(() {
            _currentNavigationIndex = _homeTabIndex;
          });

          // 장터홈 복귀 시 최신 상품 목록 조회
          await _refreshBanchanList();

          return;
        }

        // 장터홈에서는 종료 확인 창 표시
        final shouldExit = await showDialog<bool>(
          context: context,
          builder: (dialogContext) {
            return AlertDialog(
              title: const Text('할미샵 종료'),
              content: const Text('할미샵을 종료하시겠습니까?'),
              actions: [
                TextButton(
                  onPressed: () {
                    Navigator.pop(dialogContext, false);
                  },
                  child: const Text('취소'),
                ),
                TextButton(
                  onPressed: () {
                    Navigator.pop(dialogContext, true);
                  },
                  child: const Text('종료'),
                ),
              ],
            );
          },
        );

        if (!mounted) return;

        if (shouldExit == true) {
          debugPrint('🚪 할미샵 종료 선택됨');

          try {
            const platform = MethodChannel(
              'com.example.halmishop_app/app_exit',
            );

            await platform.invokeMethod('exitApp');
          } catch (e) {
            debugPrint('❌ 할미샵 종료 처리 오류: $e');
          }
        }
      },
      child: Scaffold(
        appBar: AppBar(
          // 146-4-1단계: 젊은할미 브랜드 로고 + 앱바 문구
          titleSpacing: 12,
          title: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // 146-4-1단계: 젊은할미 캐릭터 + 크림색 원형 배경
              // 146-4-1-3단계: 배경 없이 젊은할미 캐릭터 표시
              // 146-4-1-4단계: 캐릭터 로고 위치 미세 조정
              Transform.translate(
                offset: const Offset(0, 4),
                child: SizedBox(
                  width: 55,
                  height: 55,
                  child: Image.asset(
                    'assets/images/characters/halmi_login.png',
                    fit: BoxFit.contain,
                  ),
                ),
              ),
              const SizedBox(width: 9),
              // 153-15-6-2-3단계:
              // 브랜드명 및 소개 문구 가로 배치
              // 좁은 화면에서 소개 문구 넘침 방지
              const Flexible(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Text(
                      '젊은할미',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                    SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        '정성을 담은 집밥 이야기',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10,
                          color: Color(0xFFF5D5A9),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          backgroundColor: const Color(0xFF244C3A),
          foregroundColor: Colors.white,
          centerTitle: false,
          elevation: 0,
          actions: [
            // 149-2-2-5단계: 관리자센터 화면 이동
            if (_isAdmin)
              IconButton(
                tooltip: '젊은할미 관리자센터',
                icon: const Icon(
                  Icons.admin_panel_settings,
                  color: Colors.white,
                  size: 28,
                ),
                onPressed: () async {
                  // 153-15-5-6-5-10-4-6-5-6-6-2-2단계:
                  // 관리자센터 Route 생성 및 Android FCM 작업 범위 관리
                  final route = MaterialPageRoute<void>(
                    builder: (context) => const AdminDashboardScreen(),
                  );

                  // Android에서만 관리자센터 Route 보관
                  if (_supportsNotificationOrderScreen) {
                    _adminDashboardRoute = route;
                  }

                  try {
                    // 기존 관리자센터 화면 이동
                    await Navigator.push<void>(context, route);
                  } finally {
                    // 기존 관리자센터 Route 종료 시 관리 상태 초기화
                    if (identical(_adminDashboardRoute, route)) {
                      _adminDashboardRoute = null;
                    }
                  }

                  if (!mounted) return;

                  // 153-12-7-13-9-6-5-5단계:
                  // 관리자센터 복귀 시 장바구니 최신 상품 정보 갱신
                  if (_currentNavigationIndex == _cartTabIndex) {
                    await _refreshCartOnEntry();

                    if (!mounted) return;
                  }

                  // 관리자센터에서 돌아오면 기존 데이터 새로고침
                  await _refreshBanchanList();
                  if (!mounted) return;

                  await _fetchNotices();
                  if (!mounted) return;

                  await _fetchBanners();
                },
              ),

            // 153-15-6-2-1단계:
            // 하단 주문내역 메뉴와 중복되는 상단 주문내역 버튼 제거
            // 기존 하단 주문내역 및 FCM 화면 이동 기능 유지
            // ==========================================
            // 153-15-6-4-3단계:
            // 상단 개인 설정 팝업 메뉴
            //
            // 기존 로그아웃 함수 재사용
            // 관리자 및 일반 고객 공통 사용
            // 기존 관리자센터 버튼 유지
            // ==========================================
            PopupMenuButton<String>(
              tooltip: '개인 설정',
              icon: const Icon(
                Icons.account_circle_outlined,
                color: Colors.white,
                size: 28,
              ),
              position: PopupMenuPosition.under,
              color: Colors.white,
              elevation: 6,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              // 153-15-6-4-4-11-6-3단계:
              // 개인 설정 메뉴별 기능 연결
              onSelected: (value) {
                if (value == 'profile') {
                  _openMemberProfileScreen();
                } else if (value == 'logout') {
                  _showLogoutDialog();
                }
              },
              itemBuilder: (context) => [
                const PopupMenuItem<String>(
                  enabled: false,
                  child: Text(
                    '개인 설정',
                    style: TextStyle(
                      color: Color(0xFF244C3A),
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const PopupMenuDivider(),

                // ==========================================
                // 153-15-6-4-4-11-6-3단계:
                // 고객 및 관리자 공통 내 정보 메뉴
                // ==========================================
                const PopupMenuItem<String>(
                  value: 'profile',
                  child: Row(
                    children: [
                      Icon(
                        Icons.person_outline,
                        color: Color(0xFF244C3A),
                        size: 22,
                      ),
                      SizedBox(width: 12),
                      Text('내 정보', style: TextStyle(color: Color(0xFF244C3A))),
                    ],
                  ),
                ),

                const PopupMenuDivider(),

                const PopupMenuItem<String>(
                  value: 'logout',
                  child: Row(
                    children: [
                      Icon(Icons.logout, color: Color(0xFFC62828), size: 22),
                      SizedBox(width: 12),
                      Text('로그아웃', style: TextStyle(color: Color(0xFFC62828))),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(width: 8),
          ],
        ),

        // 💡 현재 선택된 하단 메뉴가 '장터(0번)'일 때만 카테고리 탭 화면을 보여주고, 나머지는 임시 화면 전환
        body: IndexedStack(
          index: _currentNavigationIndex,
          children: [
            _buildMarketHomeScreen(), // 0: 홈
            _buildCategoryScreen(), // 1: 카테고리
            CartScreen(
              onOrderCompleted: () {
                _openOrderTabFromNotification();
              },
              onViewAllProducts: () {
                setState(() {
                  // 전체 반찬 표시
                  _selectedCategory = '전체';

                  // LIVE 상품만 보기 해제
                  _showOnlyLive = false;

                  // 하단 카테고리 메뉴 선택 유지
                  _categoryReturnIndex = 1;

                  // 상품 목록 화면으로 이동
                  _currentNavigationIndex = 4;
                });

                _refreshBanchanList();

                debugPrint('🛒 장바구니 → 전체 반찬 목록 이동');
              },
            ), // 2: 장바구니//

            OrderListScreen(
              key: _orderListKey,
              onViewAllProducts: () {
                setState(() {
                  // 전체 반찬 표시
                  _selectedCategory = '전체';

                  // LIVE 상품 필터 해제
                  _showOnlyLive = false;

                  // 하단 카테고리 메뉴 선택
                  _categoryReturnIndex = 1;

                  // 전체 상품목록으로 이동
                  _currentNavigationIndex = 4;
                });

                _refreshBanchanList();

                debugPrint('📦 주문내역 → 전체 반찬 목록 이동');
              },
            ), // 3: 주문내역
            // 153-11-9-11-6-8-7-4단계: 상품 목록 최초 방문 시 생성
            _hasVisitedCategoryProducts
                ? _buildCategoryProductScreen()
                : const SizedBox.shrink(),

            // 153-11-9-11-6-8-7-4단계: 선택 반찬 목록 최초 방문 시 생성
            _hasVisitedSelectedBanchans
                ? _buildSelectedBanchanScreen()
                : const SizedBox.shrink(),
          ],
        ),

        // 💡 2. [진짜 하단 바] 여기에 장바구니와 다른 메뉴 버튼들이 들어갑니다!
        bottomNavigationBar: BottomNavigationBar(
          // 상품 목록 화면에서는 진입했던 메뉴를 선택 상태로 표시
          currentIndex: _currentNavigationIndex == 4
              ? (_categoryReturnIndex >= 0 && _categoryReturnIndex < 4
                    ? _categoryReturnIndex
                    : 0)
              : (_currentNavigationIndex >= 0 && _currentNavigationIndex < 4
                    ? _currentNavigationIndex
                    : 0),
          type: BottomNavigationBarType.fixed,

          onTap: (index) {
            setState(() {
              _currentNavigationIndex = index;
            });

            // 153-12-7-13-9-4-7-4단계:
            // 홈 메뉴 선택 시 최신 상품 목록 조회
            if (index == _homeTabIndex) {
              _refreshBanchanList();
            }

            // 153-12-7-13-9-6-5-3단계:
            // 장바구니 메뉴 선택 시 최신 상품 정보 갱신
            if (index == _cartTabIndex) {
              _refreshCartOnEntry();
            }

            // 주문내역 메뉴 선택 시 최신 주문 조회
            if (index == _orderTabIndex) {
              _orderListKey.currentState?.refreshOrders();
            }
          },

          selectedItemColor: const Color(0xFFF47B08),
          unselectedItemColor: Colors.grey,

          items: const [
            BottomNavigationBarItem(
              icon: Icon(Icons.home_outlined),
              activeIcon: Icon(Icons.home),
              label: '홈',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.grid_view_outlined),
              activeIcon: Icon(Icons.grid_view),
              label: '카테고리',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.shopping_cart_outlined),
              activeIcon: Icon(Icons.shopping_cart),
              label: '장바구니',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.receipt_long_outlined),
              activeIcon: Icon(Icons.receipt_long),
              label: '주문내역',
            ),
          ],
        ),
      ),
    );
  }

  // 146-2-4-2단계: 음식 이미지형 카테고리 목록 카드
  Widget _buildCategoryListTile(
    String title,
    String subtitle,
    String imagePath,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: const Color(0xFFFFFCF7),
        borderRadius: BorderRadius.circular(16),
        elevation: 2,
        shadowColor: Colors.black12,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () {
            //실제 상품 목록 화면 연결
            _openCategoryProducts(title);
          },
          child: Container(
            height: 82,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFEDE5D8)),
            ),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.asset(
                    imagePath,
                    width: 66,
                    height: 66,
                    fit: BoxFit.cover,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF244C3A),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        subtitle,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.black54,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right, color: Color(0xFF244C3A)),
                const SizedBox(width: 4),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // 146-2-2단계: 새로운 카테고리 화면 기본 구조
  Widget _buildCategoryScreen() {
    return SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 카테고리 화면 제목
            const Text(
              '반찬 카테고리',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: Color(0xFF244C3A),
              ),
            ),

            const SizedBox(height: 6),

            const Text(
              '원하시는 반찬을 종류별로 찾아보세요.',
              style: TextStyle(fontSize: 13, color: Colors.grey),
            ),

            const SizedBox(height: 24),

            // 일반 카테고리 영역
            const Text(
              '전체 카테고리',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Color(0xFF244C3A),
              ),
            ),

            const SizedBox(height: 12),

            // 146-2-4-2단계: 이미지형 세로 카테고리 목록
            Column(
              children: [
                _buildCategoryListTile(
                  '전체 상품',
                  '모든 반찬 한눈에 보기',
                  'assets/images/categories/category_all.webp',
                ),
                _buildCategoryListTile(
                  '탕/국',
                  '든든한 집밥 국물요리',
                  'assets/images/categories/category_soup.webp',
                ),
                _buildCategoryListTile(
                  '찌개/조림',
                  '얼큰하고 깊은 맛',
                  'assets/images/categories/category_stew.webp',
                ),
                _buildCategoryListTile(
                  '밑반찬',
                  '매일 먹어도 좋은 반찬',
                  'assets/images/categories/category_side.webp',
                ),
                _buildCategoryListTile(
                  '김치',
                  '우리 집 밥상의 기본',
                  'assets/images/categories/category_kimchi.webp',
                ),
                // 148-3-7-7단계: 기타 카테고리
                _buildCategoryListTile(
                  '기타',
                  '다양한 별미와 특별한 먹거리',
                  'assets/images/categories/category_etc.png',
                ),
              ],
            ),

            const SizedBox(height: 24),

            // 특별 판매 카테고리 영역
            const Text(
              '특별 판매',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Color(0xFF244C3A),
              ),
            ),

            const SizedBox(height: 12),

            const Center(
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 30),
                child: Text(
                  '할인 반찬 · 오늘만 주문 · 라이브 방송 상품',
                  style: TextStyle(color: Colors.grey),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // 146-2-5-2단계: 장터홈 음식 사진 카테고리 바로가기
  Widget _buildHomeCategoryShortcuts() {
    final homeCategories = [
      {'title': '전체', 'image': 'assets/images/categories/category_all.webp'},
      {'title': '탕/국', 'image': 'assets/images/categories/category_soup.webp'},
      {
        'title': '찌개/조림',
        'image': 'assets/images/categories/category_stew.webp',
      },
      {'title': '밑반찬', 'image': 'assets/images/categories/category_side.webp'},
      {'title': '김치', 'image': 'assets/images/categories/category_kimchi.webp'},
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(left: 4, bottom: 12),
            child: Text(
              '반찬 카테고리',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: Color(0xFF244C3A),
              ),
            ),
          ),

          Row(
            children: homeCategories.map((category) {
              return Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    _openCategoryProducts(category['title']!);
                  },
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: AspectRatio(
                          aspectRatio: 1,
                          child: ClipOval(
                            child: Image.asset(
                              category['image']!,
                              fit: BoxFit.cover,
                            ),
                          ),
                        ),
                      ),

                      const SizedBox(height: 7),

                      Text(
                        category['title']!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF244C3A),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  // 💡 3. 장터 홈 화면 구조 (스위치 + 카테고리 탭 바 + 상품 그리드 목록)
  Widget _buildMarketHomeScreen() {
    return RefreshIndicator(
      onRefresh: () async {
        await _refreshBanchanList();
        if (!mounted) return;

        await _fetchNotices();
        if (!mounted) return;

        // 146-3-12-3단계: 대표 공지도 함께 갱신
        await _fetchHomeFeaturedNotice();
        if (!mounted) return;

        // 145-34-13단계: 장터홈 새로고침 시 배너도 갱신
        await _fetchBanners();
      },
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: Column(
          children: [
            // 153-1-3단계: 로그인 회원 환영 문구
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
              child: Row(
                children: [
                  const Icon(
                    Icons.person_outline,
                    color: Color(0xFF244C3A),
                    size: 22,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _memberName.trim().isNotEmpty
                          ? '${_memberName.trim()}님, 환영합니다! 👋'
                          : '젊은할미에 오신 것을 환영합니다! 👋',
                      style: const TextStyle(
                        color: Color(0xFF244C3A),
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            // 153-12-7-13-9-4-7-7-4-2단계:
            // 장터홈 상품 목록 조회 오류 안내
            _buildBanchanLoadError(),

            // 143-10-1단계: 젊은할미 공지사항 안내
            // 143-10-5단계: 공지사항 표시 여부 적용
            // 146-3-12-5단계: 지정된 대표 공지가 있을 때만 홈 공지 표시
            if (_showNotice && _homeFeaturedNotice != null)
              InkWell(
                borderRadius: BorderRadius.circular(12),

                // 146-3-12-6단계: 대표 공지 클릭 시 상세 내용 표시
                onTap: () {
                  final notice = _homeFeaturedNotice;
                  if (notice == null) return;

                  showDialog(
                    context: context,
                    builder: (dialogContext) => AlertDialog(
                      backgroundColor: const Color(0xFFF8F4E9),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                      ),
                      title: Text(
                        notice['title']?.toString() ?? '공지사항',
                        style: const TextStyle(
                          color: Color(0xFF244C3A),
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      content: SingleChildScrollView(
                        child: Text(
                          notice['content']?.toString() ?? '',
                          style: const TextStyle(
                            fontSize: 15,
                            height: 1.6,
                            color: Color(0xFF333333),
                          ),
                        ),
                      ),
                      // 146-3-15단계: 대표 공지 상세보기 + 전체 공지 목록
                      actions: [
                        OutlinedButton(
                          onPressed: () {
                            // 대표 공지 팝업 닫기
                            Navigator.pop(dialogContext);

                            // 기존 전체 공지사항 목록 화면 열기
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) =>
                                    NoticeListScreen(notices: _notices),
                              ),
                            );
                          },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFF244C3A),
                            side: const BorderSide(color: Color(0xFF244C3A)),
                          ),
                          child: const Text('전체 공지 목록'),
                        ),
                        TextButton(
                          onPressed: () => Navigator.pop(dialogContext),
                          child: const Text(
                            '닫기',
                            style: TextStyle(
                              color: Color(0xFF244C3A),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },

                // 146-3-16단계: 장터홈 대표 공지 디자인 개선
                child: Container(
                  width: double.infinity,
                  margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8F4E9),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFE8DFD0)),
                  ),
                  child: Row(
                    children: [
                      // 공지 아이콘
                      Container(
                        width: 46,
                        height: 46,
                        decoration: BoxDecoration(
                          color: const Color(0xFF244C3A),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.campaign_outlined,
                          color: Colors.white,
                          size: 26,
                        ),
                      ),
                      const SizedBox(width: 12),

                      // 공지 제목 및 내용
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Text(
                                  '젊은할미 공지사항',
                                  style: TextStyle(
                                    color: Color(0xFF244C3A),
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFFE7D1),
                                    borderRadius: BorderRadius.circular(5),
                                  ),
                                  child: const Text(
                                    '중요',
                                    style: TextStyle(
                                      color: Color(0xFFF47B08),
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            Text(
                              _homeFeaturedNotice?['title']?.toString() ??
                                  '공지사항',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Color(0xFF244C3A),
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(width: 4),
                      const Icon(
                        Icons.chevron_right,
                        color: Color(0xFF244C3A),
                        size: 20,
                      ),
                    ],
                  ),
                ),
              ),

            // 145-34-5단계: 서버에 등록된 공개 배너 표시

            // 145-34-9단계: 공개 배너 좌우 슬라이드
            if (_banners.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                child: SizedBox(
                  height: 170,
                  child: PageView.builder(
                    // 145-35-3단계: 자동 슬라이드 컨트롤러 연결
                    controller: _bannerPageController,
                    // 145-35-7단계: 배너 개수 변경 시 컨트롤러 위치 초기화
                    key: ValueKey('banner_count_${_banners.length}'),
                    itemCount: _banners.length,
                    // 153-11-9-11-6-8-6-2단계: 배너 변경 시 전체 화면 재빌드 방지
                    onPageChanged: (index) {
                      _currentBannerIndex = index;
                      _bannerIndexNotifier.value = index;
                    },
                    itemBuilder: (context, index) {
                      final banner = _banners[index];

                      // 149-7-39단계: 메인피드 배너 이미지 URL 공통 처리
                      final imagePath = banner['imageUrl']?.toString() ?? '';
                      final imageUrl = getImageUrl(imagePath);

                      return GestureDetector(
                        // 145-36-6단계: LIVE 배너 클릭 동작
                        onTap: () {
                          final category = banner['category']?.toString() ?? '';

                          if (category == 'LIVE') {
                            _onLiveBannerTap();
                          } else {
                            debugPrint('📢 일반 배너 클릭: ${banner['title']}');
                          }
                        },
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(16),

                          // 153-11-9-11-6-7-2단계: 빈 이미지 주소 네트워크 요청 방지
                          child: imageUrl.isEmpty
                              ? _buildImageFallback(
                                  width: double.infinity,
                                  height: 180,
                                )
                              : CachedNetworkImage(
                                  imageUrl: imageUrl,
                                  width: double.infinity,
                                  height: 180,
                                  fit: BoxFit.cover,

                                  // 149-6-5단계: 이미지 다운로드 중 표시
                                  placeholder: (context, url) {
                                    return Container(
                                      width: double.infinity,
                                      height: 180,
                                      color: const Color(0xFFF1EEE6),
                                      child: const Center(
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Color(0xFF244C3A),
                                        ),
                                      ),
                                    );
                                  },

                                  // 이미지 다운로드 실패 시 표시
                                  errorWidget: (context, url, error) {
                                    return Container(
                                      width: double.infinity,
                                      height: 180,
                                      color: const Color(0xFFF1EEE6),
                                      child: const Center(
                                        child: Icon(
                                          Icons.broken_image_outlined,
                                          color: Colors.grey,
                                          size: 40,
                                        ),
                                      ),
                                    );
                                  },
                                ),
                        ),
                      );
                    },
                  ),
                ),
              ),

            // 153-11-9-11-6-8-6-3단계: 배너 위치 표시 영역만 개별 갱신
            // 153-12-2-7-3-A-1단계: 배너 인디케이터 가로 오버플로우 방지
            if (_banners.length > 1)
              ValueListenableBuilder<int>(
                valueListenable: _bannerIndexNotifier,
                builder: (context, currentIndex, child) {
                  return LayoutBuilder(
                    builder: (context, constraints) {
                      final requiredWidth = 24.0 + (_banners.length - 1) * 13.0;

                      // 화면 너비가 부족하면 위치 표시 영역만 숨김
                      if (constraints.maxWidth < requiredWidth) {
                        return const SizedBox(height: 7);
                      }

                      return Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: List.generate(_banners.length, (index) {
                          final bool isSelected = index == currentIndex;

                          return AnimatedContainer(
                            duration: const Duration(milliseconds: 250),
                            width: isSelected ? 18 : 7,
                            height: 7,
                            margin: const EdgeInsets.symmetric(horizontal: 3),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? const Color(0xFFF47B08)
                                  : const Color(0xFFD5D5D5),
                              borderRadius: BorderRadius.circular(10),
                            ),
                          );
                        }),
                      );
                    },
                  );
                },
              ),

            // 146-2-5-1단계: 장터홈 음식 사진 카테고리 바로가기
            const SizedBox(height: 16),

            _buildHomeCategoryShortcuts(),

            const SizedBox(height: 8),

            // 143-8단계: 오늘의 추천 반찬 제목

            // 147-1-3단계: 준비된 반찬과 추천 반찬 독립 표시

            // 1. 지금 준비된 반찬들
            _buildTodayPreparedBanchan(),

            // 2. 처음이라면, 이 반찬부터!
            FutureBuilder<List<Banchan>>(
              future: _banchanFuture,
              builder: (context, snapshot) {
                if (!snapshot.hasData ||
                    !snapshot.data!.any((banchan) => banchan.isRecommended)) {
                  return const SizedBox.shrink();
                }

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                      child: Row(
                        children: [
                          Container(
                            width: 5,
                            height: 24,
                            decoration: BoxDecoration(
                              color: const Color(0xFFF47B08),
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                          const SizedBox(width: 10),
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '처음이라면, 이 반찬부터!',
                                  style: TextStyle(
                                    fontSize: 19,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF244C3A),
                                  ),
                                ),
                                SizedBox(height: 3),
                                Text(
                                  '젊은할미가 자신 있게 추천하는 반찬이에요.',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Colors.grey,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Icon(
                            Icons.restaurant_menu,
                            color: Color(0xFFF47B08),
                            size: 26,
                          ),
                        ],
                      ),
                    ),

                    // 관리자가 선택한 추천 반찬 목록
                    _buildRecommendedBanchan(),
                  ],
                );
              },
            ),

            // 3. 전체 상품 보러가기
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              child: SizedBox(
                width: double.infinity,
                height: 48,
                child: OutlinedButton(
                  onPressed: () {
                    _openCategoryProducts('전체');
                  },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF244C3A),
                    side: const BorderSide(
                      color: Color(0xFF244C3A),
                      width: 1.3,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        '전체 상품 보러가기',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      SizedBox(width: 8),
                      Icon(Icons.arrow_forward_ios, size: 14),
                    ],
                  ),
                ),
              ),
            ),

            // 라이브 상품만 보기 스위치 바
            // 2026-11-14 메인화면에 보이는 스위치바 삭제
            // Container(
            //   padding: const EdgeInsets.symmetric(
            //     horizontal: 16.0,
            //     vertical: 10.0,
            //   ),
            //   color: Colors.orange.shade50,
            //   child: Row(
            //     mainAxisAlignment: MainAxisAlignment.spaceBetween,
            //     children: [
            //       Row(
            //         children: [
            //           const Icon(
            //             Icons.live_tv,
            //             color: Colors.redAccent,
            //             size: 22,
            //           ),
            //           const SizedBox(width: 8),
            //           Text(
            //             _showOnlyLive
            //                 ? '🔴 지금 방송중인 주인공 반찬만 보는 중'
            //                 : '모든 맛있는 반찬 다 보는 중',
            //             style: const TextStyle(
            //               fontWeight: FontWeight.bold,
            //               fontSize: 14,
            //             ),
            //           ),
            //         ],
            //       ),
            //       Switch(
            //         value: _showOnlyLive,
            //         activeColor: Colors.redAccent,
            //         onChanged: (bool value) {
            //           setState(() {
            //             _showOnlyLive = value;
            //           });
            //         },
            //       ),
            //     ],
            //   ),
            // ),

            // 💡 카테고리 탭 바를 본문 상단에 배치 (너비에 맞게 딱 균등 분할 정렬)
            // 143-7-2단계: 젊은할미 카테고리 선택 버튼

            // 2026-11-14 메인피드 하단에 반찬목록이 나오던것을 주석처리함
            // Container(
            //   width: double.infinity,
            //   color: const Color(0xFFF8F4E9),
            //   padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            //   child: SingleChildScrollView(
            //     scrollDirection: Axis.horizontal,
            //     child: Row(
            //       children: categories.map((category) {
            //         final isSelected = _selectedCategory == category;

            //         return Padding(
            //           padding: const EdgeInsets.only(right: 8),
            //           child: ChoiceChip(
            //             label: Text(category),
            //             selected: isSelected,
            //             showCheckmark: false,
            //             onSelected: (_) {
            //               setState(() {
            //                 _selectedCategory = category;
            //               });
            //             },
            //             selectedColor: const Color(0xFF244C3A),
            //             backgroundColor: Colors.white,
            //             labelStyle: TextStyle(
            //               color: isSelected
            //                   ? Colors.white
            //                   : const Color(0xFF56341E),
            //               fontSize: 13,
            //               fontWeight: FontWeight.w600,
            //             ),
            //             side: BorderSide(
            //               color: isSelected
            //                   ? const Color(0xFF244C3A)
            //                   : const Color(0xFFE5DED3),
            //             ),
            //             shape: RoundedRectangleBorder(
            //               borderRadius: BorderRadius.circular(12),
            //             ),
            //           ),
            //         );
            //       }).toList(),
            //     ),
            //   ),
            // ),
          ],
        ),
      ),
    );
  }

  // 143-9단계: 오늘의 추천 반찬
  Widget _buildRecommendedBanchan() {
    return FutureBuilder<List<Banchan>>(
      future: _banchanFuture,
      builder: (context, snapshot) {
        if (!snapshot.hasData || snapshot.data!.isEmpty) {
          return const SizedBox.shrink();
        }

        // 우선 등록된 상품 중 앞의 4개를 추천 상품으로 표시
        // 147-3-4-1단계: 추천 반찬 전체 목록과 홈 표시 목록 분리
        final allRecommended = snapshot.data!
            .where((banchan) => banchan.isRecommended)
            .toList();

        final recommended = allRecommended.take(4).toList();

        final hasMore = allRecommended.length > 4;

        // 143-11-18: 추천 반찬이 없으면 영역 숨김
        if (recommended.isEmpty) {
          return const SizedBox.shrink();
        }

        return SizedBox(
          height: 205,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: recommended.length + (hasMore ? 1 : 0),
            itemBuilder: (context, index) {
              // 147-3-4-1단계: 추천 반찬 더보기 카드
              if (hasMore && index == recommended.length) {
                return GestureDetector(
                  onTap: () {
                    setState(() {
                      _showRecommendedSelection = true;
                      _currentNavigationIndex = 5;
                    });

                    // 추천 반찬 전체 목록 최신 상태 조회
                    _refreshBanchanList();
                  },
                  child: Container(
                    width: 145,
                    margin: const EdgeInsets.only(right: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 145,
                          height: 135,
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8F4E9),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: const Color(0xFFE7E0D1)),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Container(
                                width: 46,
                                height: 46,
                                decoration: const BoxDecoration(
                                  color: Color(0xFF244C3A),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.arrow_forward,
                                  color: Colors.white,
                                  size: 24,
                                ),
                              ),
                              const SizedBox(height: 12),
                              const Text(
                                '할미 추천 반찬\n더 보기',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 14,
                                  height: 1.4,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF244C3A),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '총 ${allRecommended.length}개 반찬',
                          style: const TextStyle(
                            fontSize: 13,
                            color: Color(0xFF777777),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }

              final banchan = recommended[index];

              return Container(
                width: 145,
                margin: const EdgeInsets.only(right: 12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  // 153-5-2-14단계: 추천 반찬 상세화면 하단 탭 연결
                  onTap: () => _openBanchanDetail(banchan),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),

                        // 153-11-9-11-6-7-3단계: 추천 반찬 빈 이미지 주소 처리
                        child: getImageUrl(banchan.imageUrl).isEmpty
                            ? _buildImageFallback(width: 145, height: 135)
                            : CachedNetworkImage(
                                imageUrl: getImageUrl(banchan.imageUrl),
                                width: 145,
                                height: 135,
                                fit: BoxFit.cover,

                                // 149-6-8단계: 추천 반찬 이미지 디스크 캐싱
                                placeholder: (context, url) {
                                  return Container(
                                    width: 145,
                                    height: 135,
                                    color: const Color(0xFFF8F4E9),
                                    child: const Center(
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Color(0xFF244C3A),
                                      ),
                                    ),
                                  );
                                },

                                errorWidget: (context, url, error) {
                                  debugPrint('❌ 추천 반찬 이미지 URL: $url');
                                  debugPrint('❌ 추천 반찬 이미지 오류: $error');

                                  return Container(
                                    width: 145,
                                    height: 135,
                                    color: Colors.grey.shade200,
                                    child: const Icon(
                                      Icons.restaurant,
                                      color: Color(0xFFF47B08),
                                    ),
                                  );
                                },
                              ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        banchan.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF244C3A),
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${banchan.price}원',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFFF47B08),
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
    );
  }

  // 146-2-6-4단계: 카테고리별 상품 목록 이동
  int _categoryReturnIndex = 0;

  void _openCategoryProducts(String category) {
    // 현재 화면이 장터홈인지 카테고리 화면인지 기억
    final returnIndex = _currentNavigationIndex == _categoryTabIndex
        ? _categoryTabIndex
        : _homeTabIndex;

    // 화면 표시 이름을 실제 DB 카테고리 이름으로 변환
    String selectedCategory;

    switch (category) {
      case '전체':
      case '전체 상품':
        selectedCategory = '전체';
        break;

      case '탕/국':
        selectedCategory = '국·탕';
        break;

      case '찌개/조림':
        selectedCategory = '찌개·조림';
        break;

      case '밑반찬':
        selectedCategory = '밑반찬';
        break;

      case '김치':
        selectedCategory = '김치';
        break;

      // 148-3-7-10단계: 기타 카테고리 연결
      case '기타':
        selectedCategory = '기타';
        break;

      default:
        selectedCategory = '전체';
    }

    setState(() {
      _categoryReturnIndex = returnIndex;
      _selectedCategory = selectedCategory;

      // 일반 카테고리에서는 LIVE 상품만 보기 필터 해제
      _showOnlyLive = false;

      // 4번 인덱스: 카테고리별 상품 목록 화면
      _currentNavigationIndex = 4;
    });

    // 153-12-7-13-9-4-7-5단계:
    // 카테고리 상품 목록 진입 시 최신 상품 조회
    _refreshBanchanList();
  }

  // 146-2-6-2단계: 카테고리별 상품 목록 화면
  Widget _buildCategoryProductScreen() {
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 선택한 카테고리 제목
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
            child: Row(
              children: [
                IconButton(
                  icon: const Icon(
                    Icons.arrow_back_ios_new,
                    color: Color(0xFF244C3A),
                  ),
                  onPressed: () {
                    setState(() {
                      _currentNavigationIndex = _categoryReturnIndex;
                    });

                    // 장터홈 복귀 시 최신 상품 조회
                    if (_currentNavigationIndex == _homeTabIndex) {
                      _refreshBanchanList();
                    }
                  },
                ),
                const SizedBox(width: 8),
                Text(
                  _showOnlyLive
                      ? '🔴 라이브 방송 상품'
                      : (_selectedCategory == '전체'
                            ? '전체 상품'
                            : _selectedCategory),
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF244C3A),
                  ),
                ),
              ],
            ),
          ),

          // 153-12-7-13-9-4-7-7-4-3단계:
          // 카테고리 및 LIVE 상품 목록 조회 오류 안내
          _buildBanchanLoadError(),

          // 기존 상품 목록 재활용
          _buildFoodList(_selectedCategory),
        ],
      ),
    );
  }

  // 146-2-8-5-8단계: 지금 준비한 반찬 표시
  Widget _buildTodayPreparedBanchan() {
    return FutureBuilder<List<Banchan>>(
      future: _banchanFuture,
      builder: (context, snapshot) {
        if (!snapshot.hasData || snapshot.data!.isEmpty) {
          return const SizedBox.shrink();
        }

        // 관리자가 오늘 준비한 반찬으로 선택한 상품만 표시
        // 147-2-4-6단계: 전체 선택 상품과 홈 표시 상품 분리
        final allTodayPrepared = snapshot.data!
            .where((banchan) => banchan.isTodayPrepared)
            .toList();

        final todayPrepared = allTodayPrepared.take(4).toList();

        // 5개 이상이면 더보기 카드 표시
        final hasMore = allTodayPrepared.length > 4;

        if (todayPrepared.isEmpty) {
          return const SizedBox.shrink();
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 147-1-1단계: 지금 준비된 반찬들 제목 디자인
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 20, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '🍱 지금 준비된 반찬들',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF244C3A),
                    ),
                  ),
                  SizedBox(height: 5),
                  Text(
                    '젊은할미가 정성껏 준비한 반찬을 만나보세요.',
                    style: TextStyle(fontSize: 13, color: Color(0xFF777777)),
                  ),
                ],
              ),
            ),

            SizedBox(
              height: 205,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: todayPrepared.length + (hasMore ? 1 : 0),
                itemBuilder: (context, index) {
                  // 147-2-4-6단계: 마지막 더보기 카드
                  if (hasMore && index == todayPrepared.length) {
                    return GestureDetector(
                      onTap: () {
                        setState(() {
                          _showRecommendedSelection = false;
                          _currentNavigationIndex = 5;
                        });

                        // 지금 준비된 반찬 전체 목록 최신 상태 조회
                        _refreshBanchanList();
                      },
                      child: Container(
                        width: 145,
                        margin: const EdgeInsets.only(right: 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 145,
                              height: 135,
                              // 전체반찬보기 버튼 배경(크림색)
                              decoration: BoxDecoration(
                                color: const Color(0xFFF8F4E9),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: const Color(0xFFE7E0D1),
                                ),
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Container(
                                    width: 46,
                                    height: 46,
                                    decoration: const BoxDecoration(
                                      color: Color(0xFF244C3A),
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.arrow_forward,
                                      color: Colors.white,
                                      size: 24,
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  const Text(
                                    '준비된 반찬\n더 보기',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 14,
                                      height: 1.4,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF244C3A),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '총 ${allTodayPrepared.length}개 반찬',
                              style: const TextStyle(
                                fontSize: 13,
                                color: Color(0xFF777777),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }

                  final banchan = todayPrepared[index];

                  // 149-7-8단계: 홈 이미지 URL 확인
                  debugPrint('🖼️ 지금 준비된 반찬 이미지 URL: ${banchan.imageUrl}');

                  return Container(
                    width: 145,
                    margin: const EdgeInsets.only(right: 12),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      // 153-5-2-16단계: 지금 준비된 반찬 상세화면 하단 탭 연결
                      onTap: () => _openBanchanDetail(banchan),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(12),

                            // 153-11-9-11-6-7-4단계: 지금 준비된 반찬 빈 이미지 주소 처리
                            child: getImageUrl(banchan.imageUrl).isEmpty
                                ? _buildImageFallback(width: 145, height: 135)
                                : CachedNetworkImage(
                                    // 149-7-10단계: 공통경로 이미지 URL 처리
                                    imageUrl: getImageUrl(banchan.imageUrl),
                                    width: 145,
                                    height: 135,
                                    fit: BoxFit.cover,

                                    // 149-6-7단계: 지금 준비된 반찬 이미지 캐싱
                                    placeholder: (context, url) {
                                      return Container(
                                        width: 145,
                                        height: 135,
                                        color: const Color(0xFFF8F4E9),
                                        child: const Center(
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: Color(0xFF244C3A),
                                          ),
                                        ),
                                      );
                                    },

                                    errorWidget: (context, url, error) {
                                      return Container(
                                        width: 145,
                                        height: 135,
                                        color: Colors.grey.shade200,
                                        child: const Icon(
                                          Icons.restaurant,
                                          color: Color(0xFFF47B08),
                                        ),
                                      );
                                    },
                                  ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            banchan.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF244C3A),
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${banchan.price}원',
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFFF47B08),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }

  // 카테고리별 반찬 목록을 그려주는 FutureBuilder + GridView 함수
  Widget _buildFoodList(
    String category, {
    bool onlyTodayPrepared = false,
    bool onlyRecommended = false,
  }) {
    return FutureBuilder<List<Banchan>>(
      future: _banchanFuture,
      builder: (context, snapshot) {
        // 153-12-7-13-9-4-7-7-4-5단계:
        // 최초 상품 조회 중에만 전체 로딩 표시
        if (snapshot.connectionState == ConnectionState.waiting &&
            !_hasSuccessfulBanchanLoad) {
          return const Center(
            child: CircularProgressIndicator(color: Color(0xFF244C3A)),
          );
        }
        if (snapshot.hasError) {
          return Center(child: Text('오류 발생:\n${snapshot.error}'));
        }
        // 재조회 중에는 마지막 정상 상품 목록 사용
        final List<Banchan> products =
            snapshot.connectionState == ConnectionState.waiting
            ? _lastSuccessfulBanchans
            : (snapshot.data ?? _lastSuccessfulBanchans);

        if (products.isEmpty) {
          // 153-12-7-13-9-4-7-7-4-6단계:
          // 조회 실패 시 정상 빈 목록 안내 중복 표시 방지
          if (_banchanLoadError != null || _activeBanchanRequest != null) {
            return const SizedBox.shrink();
          }

          return const Center(child: Text('맛있는 반찬을 준비 중입니다.'));
        }

        // 1차 필터링: 카테고리
        List<Banchan> filteredList = products;
        if (category != '전체') {
          filteredList = filteredList
              .where((item) => item.category == category)
              .toList();
        }

        // 2차 필터링: 라이브
        // 147-3-5단계: 선택 반찬 전체 목록에서는 라이브 필터 제외
        if (_showOnlyLive && !onlyTodayPrepared && !onlyRecommended) {
          filteredList = filteredList
              .where((item) => item.isLiveProduct == true)
              .toList();
        }

        // 147-2-4-2단계: 관리자가 선택한 반찬 필터
        if (onlyTodayPrepared) {
          filteredList = filteredList
              .where((item) => item.isTodayPrepared)
              .toList();
        }

        if (onlyRecommended) {
          filteredList = filteredList
              .where((item) => item.isRecommended)
              .toList();
        }

        if (filteredList.isEmpty) {
          // 조회 실패 또는 재조회 중에는
          // 카테고리 상품 없음 안내 표시하지 않음
          if (_banchanLoadError != null || _activeBanchanRequest != null) {
            return const SizedBox.shrink();
          }

          return Center(
            child: Text(
              _showOnlyLive
                  ? '현재 이 카테고리에 방송 중인 반찬이 없습니더. 👵'
                  : '[$category] 카테고리에 준비된 반찬이 없구만유.',
              style: const TextStyle(
                fontSize: 15,
                color: Colors.grey,
                fontWeight: FontWeight.bold,
              ),
              textAlign: TextAlign.center,
            ),
          );
        }

        return GridView.builder(
          // 143-7-4: 부모 스크롤 화면에서 스크롤을 관리하도록 준비
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.all(12.0),

          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            childAspectRatio: 0.72,
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
          ),
          itemCount: filteredList.length,
          itemBuilder: (context, index) {
            final banchan = filteredList[index];
            return GestureDetector(
              onTap: () {
                // 149-7-41-10단계: 판매중지 상품 상세 진입 차단
                if (!banchan.isSaleEnabled) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('현재 판매 준비중인 반찬입니다.'),
                      backgroundColor: Color(0xFF244C3A),
                    ),
                  );
                  return;
                }

                // 153-12-7-13-9-4-7-3단계:
                // 공통 상세화면 이동 및 복귀 시 자동 갱신
                _openBanchanDetail(banchan);
              },
              child: Card(
                clipBehavior: Clip.antiAlias,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                elevation: 3,
                child: Stack(
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Builder(
                            builder: (context) {
                              final imagePath = banchan.imageUrl.trim();
                              final uri = Uri.tryParse(imagePath);

                              // 상품 대표사진은 /images/products/ 경로만 허용
                              final isProductImage =
                                  uri != null &&
                                  uri.path.startsWith('/images/products/');

                              if (!isProductImage) {
                                return Container(
                                  width: double.infinity,
                                  color: Colors.grey.shade200,
                                  child: const Center(
                                    child: Icon(
                                      Icons.fastfood,
                                      color: Colors.orange,
                                      size: 40,
                                    ),
                                  ),
                                );
                              }

                              final imageUrl = uri.hasScheme
                                  ? imagePath
                                  : '${ApiConfig.baseUrl}$imagePath';

                              return CachedNetworkImage(
                                imageUrl: imageUrl,
                                width: double.infinity,
                                fit: BoxFit.cover,

                                // 149-6-9단계: 전체 상품 이미지 디스크 캐싱
                                placeholder: (context, url) {
                                  return Container(
                                    color: const Color(0xFFF8F4E9),
                                    child: const Center(
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Color(0xFF244C3A),
                                      ),
                                    ),
                                  );
                                },

                                errorWidget: (context, url, error) {
                                  return Container(
                                    color: Colors.grey.shade200,
                                    child: const Center(
                                      child: Icon(
                                        Icons.fastfood,
                                        color: Colors.orange,
                                        size: 40,
                                      ),
                                    ),
                                  );
                                },
                              );
                            },
                          ),
                        ),

                        Padding(
                          padding: const EdgeInsets.all(8.0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.orange,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  banchan.category,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                banchan.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${banchan.price}원',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                  color: Colors.orange.shade800,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (banchan.isLiveProduct == true)
                      Positioned(
                        top: 8,
                        right: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.redAccent,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: const Text(
                            '방송중',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    // 149-7-41-9단계: 판매중지 상품 오버레이
                    if (!banchan.isSaleEnabled)
                      Positioned.fill(
                        child: Container(
                          color: Colors.white.withOpacity(0.78),
                          child: Center(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFF244C3A),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Text(
                                '판매 준비중',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 15,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  // 147-2-4-5단계: 지금 준비된 반찬 전체 목록 화면
  // 147-3-4-4단계: 준비된 반찬 / 추천 반찬 전체 목록 공용 화면
  Widget _buildSelectedBanchanScreen() {
    final bool isRecommended = _showRecommendedSelection;

    final String title = isRecommended ? '처음이라면, 이 반찬부터!' : '지금 준비된 반찬들';

    final String subtitle = isRecommended
        ? '젊은할미가 자신 있게 추천하는 반찬이에요.'
        : '젊은할미가 정성껏 준비한 반찬을 만나보세요.';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
          child: Row(
            children: [
              IconButton(
                icon: const Icon(Icons.arrow_back, color: Color(0xFF244C3A)),
                onPressed: () {
                  setState(() {
                    _currentNavigationIndex = _homeTabIndex;
                  });

                  // 장터홈 복귀 시 최신 상품 조회
                  _refreshBanchanList();
                },
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF244C3A),
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Text(
            subtitle,
            style: const TextStyle(fontSize: 13, color: Colors.grey),
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 153-12-7-13-9-4-7-7-4-3단계:
                // 추천 및 지금 준비된 반찬 조회 오류 안내
                _buildBanchanLoadError(),

                _buildFoodList(
                  '전체',
                  onlyTodayPrepared: !isRecommended,
                  onlyRecommended: isRecommended,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
