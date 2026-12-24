import 'package:flutter/material.dart';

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

  Route<dynamic>? get topRoute => _topRoute;

  // 최상단 화면 확인 가능 여부
  bool get hasTopRoute => _topRoute != null;

  // 일반 페이지 화면 여부
  bool get isTopPageRoute => _topRoute is PageRoute<dynamic>;

  // 다이얼로그 및 팝업 여부
  bool get isTopPopupRoute => _topRoute is PopupRoute<dynamic>;

  // 현재 최상단 Route 변경 감지
  @override
  void didChangeTop(Route<dynamic> topRoute, Route<dynamic>? previousTopRoute) {
    super.didChangeTop(topRoute, previousTopRoute);

    _topRoute = topRoute;
  }

  // 특정 화면이 현재 최상단인지 확인
  bool isTopRoute(Route<dynamic>? route) {
    return route != null && identical(_topRoute, route);
  }
}
