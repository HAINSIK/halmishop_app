// ==========================================
// 153-15-5-3-7-2단계:
// 관리자 알림 공통 소리 서비스
//
// 웹 및 모바일 조건부 import
// 이벤트 유형별 음성 파일 선택
// 플랫폼별 소리 활성화 및 재생
// 비동기 요청 버전 및 종료 보호
// 기존 Firebase FCM 알림과 독립적으로 동작
// ==========================================

import '../models/admin_notification_model.dart';

import 'admin_notification_sound_stub.dart'
    if (dart.library.js_interop) 'admin_notification_sound_web.dart';

class AdminNotificationSoundService {
  // 플랫폼별 소리 재생 구현
  final AdminNotificationSoundPlatform _platform =
      AdminNotificationSoundPlatform();

  // 신규 주문 음성 파일
  static const String newOrderAsset = 'assets/sounds/admin_new_order.mp3';

  // 입금 요청 음성 파일
  static const String paymentRequestAsset =
      'assets/sounds/admin_payment_request.mp3';

  // 서비스 종료 여부
  bool _isDisposed = false;

  // 153-15-5-3-7-2단계:
  // 비동기 요청 보호용 버전
  int _requestVersion = 0;

  // 소리 활성화 진행 여부
  bool _isUnlocking = false;

  // 현재 플랫폼의 웹 소리 재생 지원 여부
  bool get isSupported => !_isDisposed && _platform.isSupported;

  // 브라우저 소리 활성화 여부
  bool get isUnlocked => !_isDisposed && _platform.isUnlocked;

  // 소리 활성화 진행 여부
  bool get isUnlocking => !_isDisposed && _isUnlocking;

  // 현재 요청의 유효성 확인
  bool _isCurrentRequest(int requestVersion) {
    return !_isDisposed && requestVersion == _requestVersion;
  }

  // 브라우저 소리 활성화
  Future<bool> unlock() async {
    if (!isSupported) {
      return false;
    }

    if (isUnlocked) {
      return true;
    }

    // 중복 활성화 요청 방지
    if (_isUnlocking) {
      return false;
    }

    final int requestVersion = ++_requestVersion;

    _isUnlocking = true;

    try {
      final bool result = await _platform.unlock();

      // 비동기 처리 중 중단 또는 종료 여부 확인
      if (!_isCurrentRequest(requestVersion)) {
        return false;
      }

      return result && isUnlocked;
    } finally {
      // 현재 요청인 경우에만 진행 상태 초기화
      if (_isCurrentRequest(requestVersion)) {
        _isUnlocking = false;
      }
    }
  }

  // 이벤트 유형에 따른 음성 파일 선택 및 재생
  Future<bool> play(AdminNotificationEventType eventType) async {
    if (!isSupported || !isUnlocked || _isUnlocking) {
      return false;
    }

    final int requestVersion = ++_requestVersion;

    final String assetPath;

    switch (eventType) {
      case AdminNotificationEventType.newOrder:
        assetPath = newOrderAsset;
        break;

      case AdminNotificationEventType.paymentRequest:
        assetPath = paymentRequestAsset;
        break;
    }

    final bool result = await _platform.play(assetPath);

    // 이전 재생 요청 또는 종료된 서비스 응답 무시
    if (!_isCurrentRequest(requestVersion)) {
      return false;
    }

    return result && isUnlocked;
  }

  // 현재 재생 중인 소리 중단
  void stop() {
    if (_isDisposed) {
      return;
    }

    // 이전 비동기 요청 무효화
    _requestVersion++;

    _isUnlocking = false;

    _platform.stop();
  }

  // 소리 서비스 리소스 정리
  void dispose() {
    if (_isDisposed) {
      return;
    }

    // 모든 이전 비동기 요청 무효화
    _requestVersion++;

    _isDisposed = true;
    _isUnlocking = false;

    _platform.dispose();
  }
}
