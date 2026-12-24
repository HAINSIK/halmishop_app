import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../services/admin_notification_polling_service.dart';
import '../controllers/admin_notification_controller.dart';
import 'admin_notification_dialog.dart';

// ==========================================
// 153-15-5-6-3-1단계:
// 웹 관리자 실시간 알림 전역 Host
//
// 기존 화면 및 Navigator 상태 유지
// 기존 관리자 알림 PollingService 재사용
// 기존 AdminNotificationController 재사용
// 기존 AdminNotificationDialog 재사용
//
// 웹 관리자 전역 알림 표시
// 배경 조작 및 키보드 입력 보호
// ESC 및 뒤로가기 보호
// 관리자 인증 및 세션 보호
//
// Android 기존 Firebase FCM 유지
// iOS 기존 고객용 기능 유지
// ==========================================

class AdminNotificationHost extends StatefulWidget {
  // 기존 운영 환경 생성자
  const AdminNotificationHost({super.key, required this.child})
    : _isWebOverride = null,
      controllerFactory = null;

  // ==========================================
  // 153-15-5-6-4-2-1 ~ 4-2-3단계:
  // 전역 Host 자동화 테스트 전용 생성자
  //
  // 테스트용 플랫폼 환경 지정
  // 테스트용 Controller 생성 함수 주입
  // 기존 운영 환경 생성 방식 유지
  // ==========================================

  @visibleForTesting
  const AdminNotificationHost.forTesting({
    super.key,
    required this.child,
    required bool isWeb,
    required AdminNotificationController Function() this.controllerFactory,
  }) : _isWebOverride = isWeb;

  // 기존 앱 화면 및 Navigator
  final Widget child;

  // 테스트 전용 플랫폼 지정
  final bool? _isWebOverride;

  // 테스트 전용 Controller 생성 함수
  @visibleForTesting
  final AdminNotificationController Function()? controllerFactory;

  @override
  State<AdminNotificationHost> createState() => AdminNotificationHostState();
}

class AdminNotificationHostState extends State<AdminNotificationHost> {
  // ==========================================
  // 153-15-5-6-3-2단계:
  // 기존 관리자 알림 Singleton 및 Controller 연결
  //
  // 웹 환경에서만 Controller 생성
  // Host 생명주기 동안 동일 Controller 유지
  // 기존 Polling Singleton 재사용
  // ==========================================

  AdminNotificationController? _controller;

  // ==========================================
  // 153-15-5-6-4-2-2단계:
  // 운영 및 테스트 환경 플랫폼 판단 통합
  //
  // 운영 환경: 기존 kIsWeb 사용
  // 테스트 환경: 지정된 플랫폼 값 사용
  // ==========================================

  bool get _isWebEnvironment => widget._isWebOverride ?? kIsWeb;

  // ==========================================
  // 153-15-5-6-3-5-2-4단계:
  // 전역 뒤로가기 보호용 알림 표시 상태
  //
  // 기존 Controller 상태 직접 확인
  // 별도의 알림 상태 저장 및 중복 관리 방지
  // 웹 이외 환경에서는 false 반환
  // ==========================================

  bool get isNotificationVisible {
    final controller = _controller;

    return _isWebEnvironment &&
        mounted &&
        controller != null &&
        controller.canShowNotification &&
        controller.currentEvent != null;
  }

  // ==========================================
  // 153-15-5-6-3-5-1단계:
  // 관리자 알림 표시 중 키보드 이탈 보호
  //
  // ESC 및 키보드 뒤로가기 차단
  // 팝업 내부 정상 키보드 조작 허용
  // 알림 미표시 상태에서는 기존 동작 유지
  // ==========================================

  bool _handleNotificationKeyEvent(KeyEvent event) {
    // 관리자 알림 미표시 상태에서는
    // 기존 키보드 동작 그대로 허용
    if (!isNotificationVisible) {
      return false;
    }

    final key = event.logicalKey;

    // ESC 키 차단
    if (key == LogicalKeyboardKey.escape) {
      return true;
    }

    // 키보드 뒤로가기 키 차단
    if (key == LogicalKeyboardKey.browserBack ||
        key == LogicalKeyboardKey.goBack) {
      return true;
    }

    // Alt + 왼쪽 방향키 뒤로가기 차단
    if (HardwareKeyboard.instance.isAltPressed &&
        key == LogicalKeyboardKey.arrowLeft) {
      return true;
    }

    // 팝업 내부 Tab, Enter 등 정상 조작 허용
    return false;
  }

  @override
  void initState() {
    super.initState();

    // Android 및 iOS에서는 웹 관리자 알림 미생성
    if (!_isWebEnvironment) {
      return;
    }

    // 기존 Polling Singleton을 사용하는 Controller 생성
    // ==========================================
    // 153-15-5-6-4-2-3단계:
    // 운영 및 테스트 Controller 생성 방식 연결
    //
    // 운영 환경: 기존 Polling Singleton 사용
    // 테스트 환경: 독립 Controller 생성 함수 사용
    // Host에서 Controller 생성 및 종료 책임 유지
    // ==========================================

    _controller =
        widget.controllerFactory?.call() ??
        AdminNotificationController(
          pollingService: AdminNotificationPollingService.instance,
        );

    // 153-15-5-6-3-5-1단계:
    // 웹 관리자 알림 키보드 보호 핸들러 등록
    HardwareKeyboard.instance.addHandler(_handleNotificationKeyEvent);
  }

  @override
  void dispose() {
    // 153-15-5-6-3-5-1단계:
    // Host 종료 시 키보드 보호 핸들러 제거
    if (_isWebEnvironment) {
      HardwareKeyboard.instance.removeHandler(_handleNotificationKeyEvent);
    }

    // Host가 종료될 때 Controller 자원만 정리
    // 기존 Polling Singleton은 직접 종료하지 않음
    _controller?.dispose();
    _controller = null;

    super.dispose();
  }
  // ==========================================
  // 153-15-5-6-3-6-2단계:
  // 웹 관리자 음성 활성화 버튼
  //
  // 기존 Controller 음성 활성화 기능 재사용
  // 정상 관리자 Polling 상태에서만 표시
  // 활성화 처리 중 중복 클릭 차단
  // 활성화 실패 시 재시도 허용
  // 활성화 완료 상태 표시
  // ==========================================

  Widget _buildSoundActivationButton(AdminNotificationController controller) {
    // 정상적인 웹 관리자 알림 상태에서만 표시
    if (!_isWebEnvironment ||
        !controller.isSupported ||
        controller.pollingStatus != AdminNotificationPollingStatus.polling) {
      return const SizedBox.shrink();
    }

    final bool isUnlocked = controller.isSoundUnlocked;
    final bool isUnlocking = controller.isSoundUnlocking;

    return ElevatedButton.icon(
      // 기존 Controller 활성화 기능 직접 호출
      onPressed: controller.canUnlockSound
          ? () async {
              await controller.unlockSound();
            }
          : null,

      // 음성 활성화 상태별 아이콘
      icon: isUnlocking
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.white,
              ),
            )
          : Icon(isUnlocked ? Icons.volume_up : Icons.volume_off, size: 20),

      // 음성 활성화 상태별 안내 문구
      label: Text(
        isUnlocked
            ? '알림 음성 ON'
            : isUnlocking
            ? '음성 활성화 중...'
            : '알림 음성 활성화',
      ),

      style: ElevatedButton.styleFrom(
        backgroundColor: isUnlocked
            ? const Color(0xFF244C3A)
            : const Color(0xFFF47B08),
        foregroundColor: Colors.white,
        disabledBackgroundColor: isUnlocked
            ? const Color(0xFF244C3A)
            : Colors.grey,
        disabledForegroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        elevation: 3,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      ),
    );
  }

  // ==========================================
  // 153-15-5-6-3-3단계:
  // 기존 관리자 알림 팝업 전역 표시
  //
  // 153-15-5-6-3-4단계:
  // 관리자 알림 표시 중 배경 조작 보호
  // 배경 클릭 및 스크롤 차단
  // 배경 키보드 포커스 및 접근성 조작 차단
  // 팝업 내부 조작 허용
  //
  // 기존 Navigator 및 작업 화면 유지
  // 기존 Controller 상태 변경 감지
  // 표시 가능한 관리자 알림만 노출
  // 기존 AdminNotificationDialog 재사용
  // ==========================================

  @override
  Widget build(BuildContext context) {
    final controller = _controller;

    // 웹 관리자 알림 미지원 환경 보호
    if (!_isWebEnvironment || controller == null) {
      return widget.child;
    }

    return ListenableBuilder(
      listenable: controller,

      // 알림 상태가 변경되어도 기존 화면 유지
      child: widget.child,

      builder: (context, child) {
        // 153-15-5-6-3-5-2-4단계:
        // 전역 알림 표시 및 보호 조건 통일
        final bool showNotification = isNotificationVisible;

        // 153-15-5-6-3-6-3단계:
        // 웹 관리자 전역 음성 활성화 버튼 표시 조건
        //
        // 정상적인 관리자 Polling 상태에서만 표시
        // 알림 팝업 표시 중에는 배경 버튼 숨김
        // 일반 고객 및 로그아웃 상태에서는 숨김
        final bool showSoundActivationButton =
            !showNotification &&
            controller.isSupported &&
            controller.pollingStatus == AdminNotificationPollingStatus.polling;
        return Stack(
          fit: StackFit.expand,
          children: [
            // 153-15-5-6-3-4단계:
            // 기존 화면의 키보드 포커스 보호
            ExcludeFocus(
              excluding: showNotification,

              // 팝업 표시 중 배경 접근성 조작 차단
              child: ExcludeSemantics(
                excluding: showNotification,

                // 배경 클릭 및 포인터 조작 차단
                child: AbsorbPointer(
                  absorbing: showNotification,

                  // 기존 Navigator 및 작업 화면 유지
                  child: child!,
                ),
              ),
            ),

            // ==========================================
            // 153-15-5-6-3-6-3단계:
            // 웹 관리자 전역 음성 활성화 버튼 배치
            //
            // 기존 작업 화면 및 Navigator 유지
            // 알림 팝업 표시 중에는 버튼 숨김
            // ==========================================
            if (showSoundActivationButton)
              Positioned(
                right: 16,
                bottom: 80,
                child: SafeArea(
                  child: Material(
                    type: MaterialType.transparency,
                    child: _buildSoundActivationButton(controller),
                  ),
                ),
              ),

            // 팝업 표시 중 배경 차단막
            if (showNotification)
              const Positioned.fill(
                child: ModalBarrier(
                  dismissible: false,
                  color: Color(0x66000000),
                ),
              ),

            // 기존 관리자 알림 팝업 표시
            if (showNotification)
              Positioned.fill(
                child: FocusScope(
                  autofocus: true,
                  child: Material(
                    type: MaterialType.transparency,
                    // 153-15-5-6-3-6-4-3단계:
                    // 기존 Host 공통 음성 활성화 버튼 전달
                    //
                    // 음성 미활성화 상태에서 알림 도착 시
                    // 팝업 내부에서도 음성 활성화 가능
                    //
                    // 기존 Controller 및 SoundService 재사용
                    child: AdminNotificationDialog(
                      controller: controller,
                      soundActivationBuilder: (context) {
                        return _buildSoundActivationButton(controller);
                      },
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
