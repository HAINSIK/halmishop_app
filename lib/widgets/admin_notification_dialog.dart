import 'package:flutter/material.dart';

import '../controllers/admin_notification_controller.dart';
import '../models/admin_notification_model.dart';

// ==========================================
// 153-15-5-5-3-1단계:
// 관리자 실시간 알림 팝업 기본 구조
// ==========================================

class AdminNotificationDialog extends StatelessWidget {
  const AdminNotificationDialog({
    super.key,
    required this.controller,
    this.soundActivationBuilder,
  });

  // 기존 관리자 알림 컨트롤러 공유
  final AdminNotificationController controller;

  // ==========================================
  // 153-15-5-6-3-6-4-2단계:
  // 전역 Host 음성 활성화 버튼 재사용
  //
  // 선택적 Builder 전달
  // 기존 Dialog 생성 방식 및 테스트 호환 유지
  // 별도의 Controller 및 SoundService 생성 금지
  // ==========================================

  final WidgetBuilder? soundActivationBuilder;

  // 젊은할미 공통 디자인 색상
  static const Color _backgroundColor = Color(0xFFF8F4E9);
  static const Color _newOrderColor = Color(0xFF244C3A);
  static const Color _paymentRequestColor = Color(0xFFF47B08);

  // 알림 유형별 대표 색상
  Color _getEventColor(AdminNotificationEvent event) {
    return event.isNewOrder ? _newOrderColor : _paymentRequestColor;
  }

  // 알림 유형별 제목
  String _getEventTitle(AdminNotificationEvent event) {
    return event.isNewOrder ? '새로운 주문이 들어왔습니다!' : '입금 확인 요청이 들어왔습니다!';
  }

  // ==========================================
  // 153-15-5-5-4-1단계:
  // 관리자 알림 유형별 상단 디자인
  // ==========================================

  Widget _buildHeader(AdminNotificationEvent event) {
    final eventColor = _getEventColor(event);
    final eventTitle = _getEventTitle(event);

    final eventIcon = event.isNewOrder
        ? Icons.shopping_bag_outlined
        : Icons.account_balance_wallet_outlined;

    final eventDescription = event.isNewOrder
        ? '신규 주문 내역을 확인해주세요.'
        : '고객의 입금 확인 요청을 확인해주세요.';

    return Container(
      color: eventColor,
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 젊은할미 실시간 알림 공통 제목
          Row(
            children: [
              const Icon(
                Icons.notifications_active_outlined,
                color: Colors.white,
                size: 24,
              ),

              const SizedBox(width: 10),

              const Expanded(
                child: Text(
                  '젊은할미 실시간 알림',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),

              const SizedBox(width: 8),

              // 알림 유형별 아이콘
              Icon(eventIcon, color: Colors.white, size: 26),
            ],
          ),

          const SizedBox(height: 12),

          const Divider(color: Colors.white38, height: 1, thickness: 1),

          const SizedBox(height: 16),

          // 알림 유형별 제목
          Text(
            eventTitle,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 22,
              fontWeight: FontWeight.bold,
              height: 1.4,
            ),
          ),

          const SizedBox(height: 8),

          // 알림 유형별 안내 문구
          Text(
            eventDescription,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13,
              fontWeight: FontWeight.w400,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // 153-15-5-5-5-1단계:
  // 주문금액 및 알림 시간 표시 형식
  // ==========================================

  // 주문금액 천 단위 쉼표 처리
  String _formatPrice(int price) {
    return price.toString().replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (match) => ',',
    );
  }

  // 날짜 및 시간 두 자리 표시
  String _twoDigits(int value) {
    return value.toString().padLeft(2, '0');
  }

  // 알림 발생시간 표시
  String _formatEventTime(DateTime dateTime) {
    final localTime = dateTime.toLocal();

    return '${localTime.year}.'
        '${_twoDigits(localTime.month)}.'
        '${_twoDigits(localTime.day)} '
        '${_twoDigits(localTime.hour)}:'
        '${_twoDigits(localTime.minute)}:'
        '${_twoDigits(localTime.second)}';
  }

  // ==========================================
  // 153-15-5-5-5-1단계:
  // 주문 정보 공통 행 위젯
  // ==========================================

  Widget _buildInfoRow({
    required IconData icon,
    required String label,
    required String value,
    required Color eventColor,
    bool emphasize = false,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: eventColor, size: 20),

        const SizedBox(width: 8),

        Expanded(
          flex: 2,
          child: Text(
            label,
            style: const TextStyle(
              color: Color(0xFF666666),
              fontSize: 14,
              fontWeight: FontWeight.w500,
              height: 1.5,
            ),
          ),
        ),

        const SizedBox(width: 12),

        Expanded(
          flex: 3,
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: TextStyle(
              color: emphasize ? eventColor : const Color(0xFF222222),
              fontSize: emphasize ? 20 : 14,
              fontWeight: emphasize ? FontWeight.bold : FontWeight.w600,
              height: 1.5,
            ),
          ),
        ),
      ],
    );
  }

  // ==========================================
  // 153-15-5-5-5-1단계:
  // 관리자 알림 주문 정보 카드
  // ==========================================

  Widget _buildOrderInfo(AdminNotificationEvent event) {
    final eventColor = _getEventColor(event);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE5E0D5)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // 주문번호
          _buildInfoRow(
            icon: Icons.receipt_long_outlined,
            label: '주문번호',
            value: '#${event.orderId}',
            eventColor: eventColor,
          ),

          const Divider(color: Color(0xFFEEE9DF), height: 24),

          // 고객명
          _buildInfoRow(
            icon: Icons.person_outline,
            label: '고객명',
            value: event.customerName,
            eventColor: eventColor,
          ),

          const Divider(color: Color(0xFFEEE9DF), height: 24),

          // 주문금액
          _buildInfoRow(
            icon: Icons.payments_outlined,
            label: '주문금액',
            value: '${_formatPrice(event.totalPrice)}원',
            eventColor: eventColor,
            emphasize: true,
          ),

          const Divider(color: Color(0xFFEEE9DF), height: 24),

          // 신규 주문시간 또는 입금 확인 요청시간
          _buildInfoRow(
            icon: Icons.access_time,
            label: event.isNewOrder ? '주문시간' : '요청시간',
            value: _formatEventTime(event.createdAt),
            eventColor: eventColor,
          ),
        ],
      ),
    );
  }

  // ==========================================
  // 153-15-5-5-5-2단계:
  // 입금 확인 요청 주의사항 표시
  // ==========================================

  Widget _buildPaymentNotice() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF0DB),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFF4D6AA)),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, color: Color(0xFF99520A), size: 22),

          SizedBox(width: 10),

          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '실제 입금 내역을 확인해주세요.',
                  style: TextStyle(
                    color: Color(0xFF99520A),
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    height: 1.5,
                  ),
                ),

                SizedBox(height: 4),

                Text(
                  '알림 확인은 입금확정 처리가 아닙니다.',
                  style: TextStyle(
                    color: Color(0xFF99520A),
                    fontSize: 13,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // 153-15-5-5-5-2단계:
  // 추가 대기 중인 관리자 알림 건수 표시
  // ==========================================

  Widget _buildPendingCount() {
    final remainingCount = controller.remainingEventCount;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFEEE9DB),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.layers_outlined, color: _newOrderColor, size: 22),

          const SizedBox(width: 8),

          Flexible(
            child: Text.rich(
              TextSpan(
                text: '추가 대기 중인 알림 ',
                children: [
                  TextSpan(
                    text: '$remainingCount건',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: _newOrderColor,
                fontSize: 14,
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // 153-15-5-5-6-1단계:
  // 관리자 알림 음성 재생 상태 표시
  // ==========================================

  Widget _buildSoundStatus() {
    final int playCount = controller.playCount;
    const int maxPlayCount = AdminNotificationController.maxPlayCount;

    final IconData statusIcon;
    final Color statusColor;
    final String statusMessage;

    bool showLoading = false;

    // 1. 알림 확인 처리 중
    if (controller.isAcknowledging) {
      statusIcon = Icons.check_circle_outline;
      statusColor = _newOrderColor;
      statusMessage = '알림 확인 중입니다...';
      showLoading = true;
    }
    // 2. 반복 재생 일정 종료
    else if (controller.isRepeatScheduleCompleted) {
      statusIcon = Icons.volume_off_outlined;
      statusColor = const Color(0xFF777777);
      statusMessage = '음성 알림 반복 종료';
    }
    // 3. 소리 활성화 처리 중
    else if (controller.isSoundUnlocking) {
      statusIcon = Icons.volume_up_outlined;
      statusColor = const Color(0xFF99520A);
      statusMessage = '알림 소리 활성화 중...';
      showLoading = true;
    }
    // 4. 브라우저 소리 활성화 필요
    else if (!controller.isSoundUnlocked) {
      statusIcon = Icons.volume_off_outlined;
      statusColor = const Color(0xFF99520A);
      statusMessage = '알림 소리를 활성화해주세요.';
    }
    // 5. 음성 재생 요청 처리 중
    else if (controller.isPlayingRequest) {
      statusIcon = Icons.volume_up_outlined;
      statusColor = _newOrderColor;
      statusMessage = '음성 알림 재생 요청 중...';
      showLoading = true;
    }
    // 6. 음성 활성화 및 반복 재생 대기
    else {
      statusIcon = Icons.volume_up_outlined;
      statusColor = _newOrderColor;
      statusMessage = '음성 알림 활성화 · $playCount/$maxPlayCount회 재생';
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (showLoading)
            SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: statusColor,
              ),
            )
          else
            Icon(statusIcon, color: statusColor, size: 21),

          const SizedBox(width: 8),

          Flexible(
            child: Text(
              statusMessage,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: statusColor,
                fontSize: 13,
                fontWeight: FontWeight.w600,
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // 153-15-5-5-7-1단계:
  // 관리자 알림 확인 버튼 및 컨트롤러 연결
  // ==========================================

  Widget _buildAcknowledgeButton(AdminNotificationEvent event) {
    final eventColor = _getEventColor(event);

    final bool isAcknowledging = controller.isAcknowledging;

    final bool canAcknowledge = controller.canAcknowledgeCurrentEvent;

    return SizedBox(
      width: double.infinity,
      child: ElevatedButton(
        // 확인 가능 상태에서만 버튼 활성화
        onPressed: canAcknowledge
            ? () async {
                // 현재 표시 중인 알림 ID 전달
                await controller.acknowledgeCurrentEvent(event.id);
              }
            : null,

        style: ElevatedButton.styleFrom(
          backgroundColor: eventColor,
          foregroundColor: Colors.white,
          disabledBackgroundColor: const Color(0xFFD5D5D5),
          disabledForegroundColor: const Color(0xFF777777),
          minimumSize: const Size(0, 54),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),

        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // 확인 처리 중 로딩 표시
            if (isAcknowledging)
              const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: Color(0xFF777777),
                ),
              )
            else
              const Icon(Icons.check_circle_outline, size: 24),

            const SizedBox(width: 10),

            Flexible(
              child: Text(
                isAcknowledging ? '확인 처리 중...' : '알림 확인',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                  height: 1.4,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ==========================================
  // 153-15-5-5-7-1단계:
  // 알림 확인 후 동작 안내
  // ==========================================

  Widget _buildAcknowledgeGuide() {
    return const Text(
      '알림 확인 후 다음 대기 알림이 표시됩니다.',
      textAlign: TextAlign.center,
      style: TextStyle(color: Color(0xFF666666), fontSize: 12, height: 1.5),
    );
  }

  // ==========================================
  // 153-15-5-5-7-2단계:
  // 관리자 알림 확인 실패 오류 메시지 표시
  // ==========================================

  Widget _buildAcknowledgeError() {
    final errorMessage = controller.lastAcknowledgeError;

    // 오류가 없거나 확인 처리 중이면 표시하지 않음
    if (errorMessage == null ||
        errorMessage.trim().isEmpty ||
        controller.isAcknowledging) {
      return const SizedBox.shrink();
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFDECEC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFF1BDBD)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.error_outline, color: Color(0xFFB3261E), size: 22),

          const SizedBox(width: 10),

          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Text(
                errorMessage,
                style: const TextStyle(
                  color: Color(0xFFB3261E),
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  height: 1.5,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // 153-15-5-5-8-1단계:
  // 브라우저 화면 크기별 팝업 여백 설정
  // ==========================================

  EdgeInsets _getDialogInsetPadding(BuildContext context) {
    final screenSize = MediaQuery.sizeOf(context);

    final double horizontalPadding = screenSize.width < 480 ? 12 : 20;

    final double verticalPadding = screenSize.height < 600 ? 12 : 24;

    return EdgeInsets.symmetric(
      horizontal: horizontalPadding,
      vertical: verticalPadding,
    );
  }

  @override
  Widget build(BuildContext context) {
    // 기존 컨트롤러 상태 변경 감지
    return ListenableBuilder(
      listenable: controller,
      builder: (context, child) {
        final event = controller.currentEvent;

        // 표시 가능한 관리자 알림이 없는 경우
        if (!controller.canShowNotification || event == null) {
          return const SizedBox.shrink();
        }

        return Dialog(
          backgroundColor: _backgroundColor,
          surfaceTintColor: Colors.transparent,

          // 153-15-5-5-9-11-5-2-1단계:
          // 팝업 외곽 테두리 및 그림자 개선
          elevation: 12,
          shadowColor: const Color(0x33000000),

          insetPadding: _getDialogInsetPadding(context),

          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: _getEventColor(event), width: 2),
          ),

          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            // 153-15-5-5-8-1단계:
            // 팝업 내부 세로 스크롤 보호
            child: SingleChildScrollView(
              scrollDirection: Axis.vertical,
              primary: false,
              physics: const ClampingScrollPhysics(),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 153-15-5-5-4-1단계:
                  // 알림 유형별 상단 디자인 적용
                  _buildHeader(event),

                  // ==========================================
                  // 153-15-5-5-5-2단계:
                  // 주문 정보 및 추가 대기 알림 영역
                  // ==========================================
                  Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // 실제 주문 정보
                        _buildOrderInfo(event),

                        // 입금 확인 요청인 경우에만 주의사항 표시
                        if (event.isPaymentRequest) ...[
                          const SizedBox(height: 14),
                          _buildPaymentNotice(),
                        ],

                        const SizedBox(height: 14),

                        // 153-15-5-5-6-1단계:
                        // 음성 재생 상태 표시
                        const SizedBox(height: 10),

                        _buildSoundStatus(),

                        // ==========================================
                        // 153-15-5-6-3-6-4-2단계:
                        // 팝업 내부 음성 활성화 버튼
                        //
                        // 음성 미활성화 상태에서만 표시
                        // 활성화 처리 중에는 버튼 상태 유지
                        // 알림 확인 처리 중에는 숨김
                        // 기존 Host 공통 버튼 재사용
                        // ==========================================
                        if (soundActivationBuilder != null &&
                            !controller.isSoundUnlocked &&
                            !controller.isAcknowledging) ...[
                          const SizedBox(height: 4),

                          Center(child: soundActivationBuilder!(context)),

                          const SizedBox(height: 8),
                        ],

                        const SizedBox(height: 10),

                        // 추가 대기 중인 알림 건수
                        _buildPendingCount(),

                        // 153-15-5-5-7-1단계:
                        // 관리자 알림 확인 버튼
                        const SizedBox(height: 18),

                        // 153-15-5-5-7-2단계:
                        // 알림 확인 실패 시 오류 메시지 표시
                        _buildAcknowledgeError(),

                        _buildAcknowledgeButton(event),

                        const SizedBox(height: 10),

                        _buildAcknowledgeGuide(),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
