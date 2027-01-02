// ==========================================
// 153-15-6-4-5-7-2-1단계:
// 비밀번호 관련 Service 공통 예외 모델
//
// 비밀번호 변경 API
// 비밀번호 변경 권장 상태 조회 API
//
// 서버 응답 오류 및 통신 오류 구분
// 기존 로그인 세션 보호
// 비밀번호 및 JWT 정보 포함 금지
// ==========================================

enum PasswordErrorType {
  authenticationRequired,
  sessionChanged,
  accessDenied,
  invalidRequest,
  requestInProgress,

  // 153-15-6-4-5-7-4-1단계:
  // 비밀번호 변경 이후 재로그인 필요
  reLoginRequired,

  tooManyRequests,
  conflict,
  serviceUnavailable,
  serverError,
  networkError,
  timeout,
  invalidResponse,
  changeResultUnknown,
}

// ==========================================
// 비밀번호 관련 Service 예외 클래스
// ==========================================

class PasswordException implements Exception {
  final PasswordErrorType type;

  const PasswordException(this.type);

  // ==========================================
  // 사용자 안내 메시지
  //
  // 서버 내부 오류 및 민감정보 노출 방지
  // ==========================================

  String get message {
    switch (type) {
      case PasswordErrorType.authenticationRequired:
        return '로그인 정보를 다시 확인해주세요.';

      case PasswordErrorType.sessionChanged:
        return '로그인 정보가 변경되었습니다. 다시 시도해주세요.';

      case PasswordErrorType.accessDenied:
        return '해당 기능을 이용할 권한이 없습니다.';

      case PasswordErrorType.invalidRequest:
        return '입력한 정보를 다시 확인해주세요.';

      case PasswordErrorType.requestInProgress:
        return '비밀번호 변경 요청을 처리하고 있습니다.';

      // 153-15-6-4-5-7-4-1단계:
      // 기존 로그인 세션 재사용 방지 안내
      case PasswordErrorType.reLoginRequired:
        return '안전한 서비스 이용을 위해 다시 로그인해주세요.';

      case PasswordErrorType.tooManyRequests:
        return '요청 횟수가 너무 많습니다. 잠시 후 다시 시도해주세요.';

      case PasswordErrorType.conflict:
        return '회원 정보 처리 중 충돌이 발생했습니다.';

      case PasswordErrorType.serviceUnavailable:
        return '회원 정보 처리 요청이 지연되고 있습니다.';

      case PasswordErrorType.serverError:
        return '서버 오류가 발생했습니다. 잠시 후 다시 확인해주세요.';

      case PasswordErrorType.networkError:
        return '네트워크 연결 상태를 확인해주세요.';

      case PasswordErrorType.timeout:
        return '서버 응답 시간이 초과되었습니다.';

      case PasswordErrorType.invalidResponse:
        return '서버 응답 정보를 확인할 수 없습니다.';

      case PasswordErrorType.changeResultUnknown:
        return '비밀번호 변경 결과를 확인할 수 없습니다. '
            '변경 요청을 반복하지 말고 다시 로그인하여 확인해주세요.';
    }
  }

  // ==========================================
  // 예외 문자열에 민감정보 포함 금지
  // ==========================================

  @override
  String toString() {
    return 'PasswordException(${type.name})';
  }
}
