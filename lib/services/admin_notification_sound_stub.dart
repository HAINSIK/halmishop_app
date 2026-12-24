// ==========================================
// 153-15-5-3-4-1단계:
// 관리자 알림 소리 모바일 대체 구현
//
// 웹이 아닌 플랫폼에서 웹 전용 소리 재생 차단
// 기존 Android 및 iOS FCM 알림과 독립적으로 동작
// ==========================================

class AdminNotificationSoundPlatform {
  // 웹 전용 소리 재생 지원 여부
  bool get isSupported => false;

  // 브라우저 소리 활성화 여부
  bool get isUnlocked => false;

  // 소리 활성화
  Future<bool> unlock() async {
    return false;
  }

  // 관리자 알림 소리 재생
  Future<bool> play(String assetPath) async {
    return false;
  }

  // 현재 재생 중인 소리 중단
  void stop() {
    // 웹이 아닌 환경에서는 처리하지 않음
  }

  // 소리 재생 리소스 정리
  void dispose() {
    // 웹이 아닌 환경에서는 처리하지 않음
  }
}
