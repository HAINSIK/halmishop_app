import 'package:flutter/material.dart';

// ==========================================
// 153-15-5-6-5-10-4-6-5-6-9-2단계:
// 최상단 Route 변경 알림 전용 ChangeNotifier
//
// protected 멤버 외부 직접 호출 방지
// 기존 화면 변경 알림 기능 유지
// ==========================================

class _NotificationRouteChangeNotifier extends ChangeNotifier {
  void notifyRouteChanged() {
    notifyListeners();
  }
}

// ==========================================
// 153-15-5-6-5-10-4-6-5-3-2단계:
// Android 관리자 FCM 전용 화면 위치 확인
//
// 기존 Navigator 화면 이동 상태 추적
// 최상단 Route 확인
// 일반 화면과 팝업 구분
// 기존 화면 및 입력값 유지
// Navigator 직접 조작 금지
// ==========================================

class NotificationNavigationObserver extends NavigatorObserver {
  NotificationNavigationObserver._();

  // 앱 전역에서 동일한 Observer 재사용
  static final NotificationNavigationObserver instance =
      NotificationNavigationObserver._();

  // 현재 Navigator 최상단 Route
  Route<dynamic>? _topRoute;

  // 153-15-5-6-5-10-4-6-5-6-9-2단계:
  // 최상단 화면 변경 전용 Notifier 사용
  final _NotificationRouteChangeNotifier _routeChangeNotifier =
      _NotificationRouteChangeNotifier();

  // 외부에서는 화면 변경 알림 구독만 허용
  Listenable get routeChanges => _routeChangeNotifier;

  Route<dynamic>? get topRoute => _topRoute;

  // 최상단 화면 확인 가능 여부
  bool get hasTopRoute => _topRoute != null;

  // 일반 페이지 화면 여부
  bool get isTopPageRoute => _topRoute is PageRoute<dynamic>;

  // 다이얼로그 및 팝업 여부
  bool get isTopPopupRoute => _topRoute is PopupRoute<dynamic>;

  // 153-15-5-6-5-10-4-6-5-3-5-1단계:
  // 최상단 Route 변경 및 구독자 알림
  @override
  void didChangeTop(Route<dynamic> topRoute, Route<dynamic>? previousTopRoute) {
    super.didChangeTop(topRoute, previousTopRoute);

    // 동일한 Route 중복 알림 방지
    if (identical(_topRoute, topRoute)) {
      return;
    }

    _topRoute = topRoute;

    // 153-15-5-6-5-10-4-6-5-6-9-2단계:
    // 전용 Notifier 내부에서 화면 변경 알림 전달
    _routeChangeNotifier.notifyRouteChanged();
  }

  // 특정 화면이 현재 최상단인지 확인
  bool isTopRoute(Route<dynamic>? route) {
    return route != null && identical(_topRoute, route);
  }
}
