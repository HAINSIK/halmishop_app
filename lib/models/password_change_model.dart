// ==========================================
// 153-15-6-4-5-7-1-2단계:
// 로그인 회원 비밀번호 변경 요청 및 응답 모델
//
// POST /api/members/change-password
//
// 기존 회원가입 및 로그인 모델과 독립
// 기존 문자 인증 비밀번호 재설정 모델과 독립
// 비밀번호 로컬 저장 금지
// 비밀번호 및 요청 JSON 로그 출력 금지
// ==========================================

// ==========================================
// 1. 비밀번호 변경 요청 모델
// ==========================================

class PasswordChangeRequest {
  final String currentPassword;
  final String newPassword;
  final String confirmPassword;

  const PasswordChangeRequest({
    required this.currentPassword,
    required this.newPassword,
    required this.confirmPassword,
  });

  // ==========================================
  // Spring Boot PasswordChangeRequestDTO 규격
  // 서버 전송용 JSON 변환
  //
  // 비밀번호 원문 유지
  // trim() 등 임의 문자열 변환 금지
  // 회원번호 및 JWT 인증 버전 전달 금지
  // ==========================================

  Map<String, dynamic> toJson() {
    return {
      'currentPassword': currentPassword,
      'newPassword': newPassword,
      'confirmPassword': confirmPassword,
    };
  }
}

// ==========================================
// 2. 비밀번호 변경 서버 응답 코드
//
// 서버에서 반환하는 code 문자열을
// Flutter 내부에서 안전하게 구분하기 위한 enum
// ==========================================

enum PasswordChangeResultCode {
  success,
  invalidPasswordPolicy,
  currentPasswordIncorrect,
  samePassword,
  authenticationRequired,
  unknown,
}

// ==========================================
// 3. 비밀번호 변경 응답 모델
//
// 서버 JSON 응답:
// {
//   "code": "...",
//   "message": "..."
// }
//
// HTTP 상태 및 통신 오류 처리는
// 이후 AuthService에서 별도로 처리
// ==========================================

class PasswordChangeResponse {
  final PasswordChangeResultCode code;
  final String message;

  const PasswordChangeResponse({required this.code, required this.message});

  // ==========================================
  // 서버 응답 코드 기준 성공 여부
  //
  // 실제 변경 성공 확정은 Service에서
  // HTTP 200 응답과 함께 검증
  // ==========================================

  bool get isSuccess => code == PasswordChangeResultCode.success;

  // ==========================================
  // 인증 만료 또는 인증정보 오류 여부
  // ==========================================

  bool get requiresAuthentication =>
      code == PasswordChangeResultCode.authenticationRequired;

  // ==========================================
  // 서버 JSON 응답 변환
  // ==========================================

  factory PasswordChangeResponse.fromJson(Map<String, dynamic> json) {
    final code = json['code'];
    final message = json['message'];

    // 서버 응답 코드 유효성 검증
    if (code is! String || code.trim().isEmpty) {
      throw const FormatException('비밀번호 변경 응답 코드가 올바르지 않습니다.');
    }

    // 서버 응답 메시지 유효성 검증
    if (message is! String || message.trim().isEmpty) {
      throw const FormatException('비밀번호 변경 응답 메시지가 올바르지 않습니다.');
    }

    return PasswordChangeResponse(
      code: _parseResultCode(code),
      message: message,
    );
  }

  // ==========================================
  // Spring Boot 응답 코드 변환
  //
  // 향후 서버 응답 코드가 추가되더라도
  // 알 수 없는 코드를 성공으로 처리하지 않음
  // ==========================================

  static PasswordChangeResultCode _parseResultCode(String code) {
    switch (code) {
      case 'SUCCESS':
        return PasswordChangeResultCode.success;

      case 'INVALID_PASSWORD_POLICY':
        return PasswordChangeResultCode.invalidPasswordPolicy;

      case 'CURRENT_PASSWORD_INCORRECT':
        return PasswordChangeResultCode.currentPasswordIncorrect;

      case 'SAME_PASSWORD':
        return PasswordChangeResultCode.samePassword;

      case 'AUTHENTICATION_REQUIRED':
        return PasswordChangeResultCode.authenticationRequired;

      default:
        return PasswordChangeResultCode.unknown;
    }
  }
}
