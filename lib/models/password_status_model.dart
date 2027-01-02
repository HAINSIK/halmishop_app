// ==========================================
// 153-15-6-4-5-7-1-3단계:
// 비밀번호 변경 권장 상태 응답 모델
//
// GET /api/members/password-status
//
// 관리자 및 일반 고객 공통 사용
// 기존 회원정보 모델과 독립
// 서버에서 계산한 권장 상태 그대로 사용
// 권장기간 Flutter 내부 고정 금지
// 개인정보 및 비밀번호 로컬 저장 금지
// ==========================================

// ==========================================
// 1. 비밀번호 변경 권장 상태
// ==========================================

enum PasswordStatusType { normal, warning, urgent, dueToday, overdue, unknown }

// ==========================================
// 2. 비밀번호 변경 권장 상태 모델
// ==========================================

class PasswordStatus {
  // 실제 비밀번호 변경 시각
  // 서버에서 변환한 한국 시간(KST)
  // 실제 변경 기록이 없는 기존 회원은 null
  final DateTime? passwordChangedAt;

  // 비밀번호 변경 권장기간 계산 기준일
  final DateTime policyBaseDate;

  // 실제 변경 기록이 없어
  // 정책 시작일을 기준으로 계산했는지 여부
  final bool usingPolicyStartDate;

  // 다음 비밀번호 변경 권장일
  final DateTime nextRecommendedChangeDate;

  // 서버에서 결정한 권한별 변경 권장기간
  final int recommendedIntervalDays;

  // 다음 변경 권장일까지 남은 일수
  // 음수이면 권장기간 초과
  final int remainingDays;

  // 서버에서 계산한 비밀번호 변경 권장 상태
  final PasswordStatusType status;

  // 서버에서 결정한 권장 안내 필요 여부
  final bool reminderRequired;

  const PasswordStatus({
    required this.passwordChangedAt,
    required this.policyBaseDate,
    required this.usingPolicyStartDate,
    required this.nextRecommendedChangeDate,
    required this.recommendedIntervalDays,
    required this.remainingDays,
    required this.status,
    required this.reminderRequired,
  });

  // ==========================================
  // 3. 실제 비밀번호 변경 기록 존재 여부
  // ==========================================

  bool get hasPasswordChangeHistory => passwordChangedAt != null;

  // ==========================================
  // 4. 권장기간 초과 여부
  // ==========================================

  bool get isOverdue => status == PasswordStatusType.overdue;

  // ==========================================
  // 5. 변경 권장일 당일 여부
  // ==========================================

  bool get isDueToday => status == PasswordStatusType.dueToday;

  // ==========================================
  // 6. 변경 임박 여부
  // ==========================================

  bool get isUrgent => status == PasswordStatusType.urgent;

  // ==========================================
  // 7. 정상 상태 여부
  // ==========================================

  bool get isNormal => status == PasswordStatusType.normal;

  // ==========================================
  // 8. 서버 응답 상태 인식 여부
  //
  // 향후 서버 응답 상태 추가에 대비
  // 알 수 없는 상태를 정상으로 처리하지 않음
  // ==========================================

  bool get isKnownStatus => status != PasswordStatusType.unknown;

  // ==========================================
  // 9. 서버 JSON 응답 변환
  // ==========================================

  factory PasswordStatus.fromJson(Map<String, dynamic> json) {
    // 실제 변경 시각
    // null은 기존 회원의 정상적인 응답
    if (!json.containsKey('passwordChangedAt')) {
      throw const FormatException('비밀번호 변경 시각 정보가 누락되었습니다.');
    }

    final rawChangedAt = json['passwordChangedAt'];

    final passwordChangedAt = rawChangedAt == null
        ? null
        : _parseKstDateTime(rawChangedAt, '비밀번호 변경 시각');

    // 권장기간 계산 기준일
    final policyBaseDate = _parseDate(json['policyBaseDate'], '비밀번호 변경 정책 기준일');

    // 다음 변경 권장일
    final nextRecommendedChangeDate = _parseDate(
      json['nextRecommendedChangeDate'],
      '다음 비밀번호 변경 권장일',
    );

    final usingPolicyStartDate = json['usingPolicyStartDate'];

    final recommendedIntervalDays = json['recommendedIntervalDays'];

    final remainingDays = json['remainingDays'];

    final rawStatus = json['status'];

    final reminderRequired = json['reminderRequired'];

    // ==========================================
    // 10. 서버 응답 자료형 검증
    // ==========================================

    if (usingPolicyStartDate is! bool) {
      throw const FormatException('비밀번호 정책 시작일 사용 정보가 올바르지 않습니다.');
    }

    if (recommendedIntervalDays is! int || recommendedIntervalDays <= 0) {
      throw const FormatException('비밀번호 변경 권장기간이 올바르지 않습니다.');
    }

    // 음수 및 0도 정상적인 서버 응답
    if (remainingDays is! int) {
      throw const FormatException('비밀번호 변경 권장일까지 남은 일수가 올바르지 않습니다.');
    }

    if (rawStatus is! String || rawStatus.trim().isEmpty) {
      throw const FormatException('비밀번호 변경 권장 상태가 올바르지 않습니다.');
    }

    if (reminderRequired is! bool) {
      throw const FormatException('비밀번호 변경 권장 안내 정보가 올바르지 않습니다.');
    }

    // ==========================================
    // 11. 실제 변경 기록과 정책 기준 일치 검증
    // ==========================================

    if (usingPolicyStartDate != (passwordChangedAt == null)) {
      throw const FormatException('비밀번호 변경 기록과 정책 기준 정보가 일치하지 않습니다.');
    }

    // 서버 응답 상태 변환
    final status = _parseStatus(rawStatus);

    // ==========================================
    // 12. 검증된 비밀번호 변경 권장 상태 반환
    //
    // 권장 상태 및 남은 일수 재계산 금지
    // 서버의 판단 결과 그대로 사용
    // ==========================================

    return PasswordStatus(
      passwordChangedAt: passwordChangedAt,
      policyBaseDate: policyBaseDate,
      usingPolicyStartDate: usingPolicyStartDate,
      nextRecommendedChangeDate: nextRecommendedChangeDate,
      recommendedIntervalDays: recommendedIntervalDays,
      remainingDays: remainingDays,
      status: status,
      reminderRequired: reminderRequired,
    );
  }

  // ==========================================
  // 13. 서버 권장 상태 문자열 변환
  // ==========================================

  static PasswordStatusType _parseStatus(String value) {
    switch (value) {
      case 'NORMAL':
        return PasswordStatusType.normal;

      case 'WARNING':
        return PasswordStatusType.warning;

      case 'URGENT':
        return PasswordStatusType.urgent;

      case 'DUE_TODAY':
        return PasswordStatusType.dueToday;

      case 'OVERDUE':
        return PasswordStatusType.overdue;

      default:
        return PasswordStatusType.unknown;
    }
  }

  // ==========================================
  // 14. 서버 LocalDate 변환
  //
  // YYYY-MM-DD 형식만 허용
  // 날짜 구성 요소 보존을 위해 UTC 컨테이너 사용
  // 실제 UTC 시각을 의미하지 않음
  // ==========================================

  static DateTime _parseDate(dynamic value, String fieldName) {
    if (value is! String) {
      throw FormatException('$fieldName 정보가 올바르지 않습니다.');
    }

    final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(value);

    if (match == null) {
      throw FormatException('$fieldName 형식이 올바르지 않습니다.');
    }

    final year = int.parse(match.group(1)!);
    final month = int.parse(match.group(2)!);
    final day = int.parse(match.group(3)!);

    final date = DateTime.utc(year, month, day);

    // DateTime의 잘못된 날짜 자동 보정 방지
    // 예: 2월 30일이 3월 날짜로 변환되는 경우
    if (year <= 0 ||
        date.year != year ||
        date.month != month ||
        date.day != day) {
      throw FormatException('$fieldName 날짜가 올바르지 않습니다.');
    }

    return date;
  }

  // ==========================================
  // 15. 서버 KST LocalDateTime 변환
  //
  // 서버에서 이미 UTC → KST 변환 완료
  // 기기 시간대에 따른 추가 변환 금지
  //
  // DateTime.utc는 날짜 및 시각 구성 요소를
  // 보존하기 위한 컨테이너로만 사용
  //
  // 실제 UTC 시각을 의미하지 않으므로
  // 화면에서 toLocal() 호출 금지
  // ==========================================

  static DateTime _parseKstDateTime(dynamic value, String fieldName) {
    if (value is! String) {
      throw FormatException('$fieldName 정보가 올바르지 않습니다.');
    }

    final match = RegExp(
      r'^(\d{4})-(\d{2})-(\d{2})'
      r'T(\d{2}):(\d{2}):(\d{2})'
      r'(?:\.(\d{1,9}))?$',
    ).firstMatch(value);

    if (match == null) {
      throw FormatException('$fieldName 형식이 올바르지 않습니다.');
    }

    final year = int.parse(match.group(1)!);
    final month = int.parse(match.group(2)!);
    final day = int.parse(match.group(3)!);
    final hour = int.parse(match.group(4)!);
    final minute = int.parse(match.group(5)!);
    final second = int.parse(match.group(6)!);

    // Java LocalDateTime은 최대 나노초 지원
    // Dart DateTime은 최대 마이크로초 지원
    final fraction = match.group(7) ?? '';

    final microseconds = int.parse(fraction.padRight(6, '0').substring(0, 6));

    final dateTime = DateTime.utc(
      year,
      month,
      day,
      hour,
      minute,
      second,
      microseconds ~/ 1000,
      microseconds % 1000,
    );

    // 잘못된 날짜 및 시각 자동 보정 방지
    if (year <= 0 ||
        dateTime.year != year ||
        dateTime.month != month ||
        dateTime.day != day ||
        dateTime.hour != hour ||
        dateTime.minute != minute ||
        dateTime.second != second) {
      throw FormatException('$fieldName 날짜 또는 시각이 올바르지 않습니다.');
    }

    return dateTime;
  }
}
