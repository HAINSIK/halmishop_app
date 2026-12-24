import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

// ==========================================
// 153-15-5-6-3-5단계:
// 관리자 알림 전역 뒤로가기 보호
//
// 153-15-5-6-4-2-4단계:
// 자동화 테스트 전용 플랫폼 판단 추가
// ==========================================

class AdminNotificationBackGuard with WidgetsBindingObserver {
  // 현재 관리자 알림 표시 여부 확인
  final bool Function() isNotificationVisible;

  // 테스트 전용 플랫폼 지정
  final bool? _isWebOverride;

  // 기존 운영 환경 생성자
  AdminNotificationBackGuard({required this.isNotificationVisible})
    : _isWebOverride = null;

  // 자동화 테스트 전용 생성자
  @visibleForTesting
  AdminNotificationBackGuard.forTesting({
    required this.isNotificationVisible,
    required bool isWeb,
  }) : _isWebOverride = isWeb;

  // 운영 및 테스트 환경 플랫폼 판단
  bool get _isWebEnvironment => _isWebOverride ?? kIsWeb;

  // Observer 등록 상태
  bool _isRegistered = false;

  // ==========================================
  // 뒤로가기 보호 등록
  // ==========================================

  void register() {
    if (!_isWebEnvironment || _isRegistered) {
      return;
    }

    WidgetsBinding.instance.addObserver(this);

    _isRegistered = true;
  }

  // ==========================================
  // 관리자 알림 표시 중 뒤로가기 차단
  // ==========================================

  @override
  Future<bool> didPopRoute() async {
    if (!_isWebEnvironment || !_isRegistered) {
      return false;
    }

    return isNotificationVisible();
  }

  // ==========================================
  // Observer 등록 해제 및 자원 정리
  // ==========================================

  void dispose() {
    if (!_isRegistered) {
      return;
    }

    WidgetsBinding.instance.removeObserver(this);

    _isRegistered = false;
  }
}
