import 'dart:convert';

// ==========================================
// 153-15-6-4-5-8-4-1단계:
// 비밀번호 정책 검증 유틸리티
//
// Spring Boot PasswordPolicyService 기준
// Unicode 글자 수 및 UTF-8 바이트 검증
// 원본 비밀번호 변경 및 저장 금지
// ==========================================

class PasswordPolicyValidator {
  PasswordPolicyValidator._();

  // ==========================================
  // 서버 비밀번호 정책 기본값
  // ==========================================

  static const int minLength = 8;
  static const int maxBytes = 72;

  static final RegExp _letterPattern = RegExp(r'[a-zA-Z]');

  static final RegExp _numberPattern = RegExp(r'[0-9]');

  static final RegExp _specialPattern = RegExp(
    r'[\x21-\x2F\x3A-\x40\x5B-\x60\x7B-\x7E]',
  );

  // ==========================================
  // Unicode 글자 수 검증
  // Java codePointCount 기준
  // ==========================================

  static int characterCount(String password) {
    return password.runes.length;
  }

  static int utf8ByteCount(String password) {
    return utf8.encode(password).length;
  }

  static bool hasMinimumLength(String password) {
    return characterCount(password) >= minLength;
  }

  static bool hasValidByteLength(String password) {
    return utf8ByteCount(password) <= maxBytes;
  }

  // ==========================================
  // 영문, 숫자, 특수문자 검증
  // ==========================================

  static bool hasLetter(String password) {
    return _letterPattern.hasMatch(password);
  }

  static bool hasNumber(String password) {
    return _numberPattern.hasMatch(password);
  }

  static bool hasSpecialCharacter(String password) {
    return _specialPattern.hasMatch(password);
  }

  // ==========================================
  // Java Character.isWhitespace 기준
  //
  // Dart trim()과 Java 공백 처리 차이 보호
  // ==========================================

  static bool _isJavaWhitespace(int codePoint) {
    return (codePoint >= 0x0009 && codePoint <= 0x000D) ||
        (codePoint >= 0x001C && codePoint <= 0x001F) ||
        codePoint == 0x0020 ||
        codePoint == 0x1680 ||
        (codePoint >= 0x2000 && codePoint <= 0x2006) ||
        (codePoint >= 0x2008 && codePoint <= 0x200A) ||
        codePoint == 0x2028 ||
        codePoint == 0x2029 ||
        codePoint == 0x205F ||
        codePoint == 0x3000;
  }

  // Java Character.isSpaceChar 기준
  static bool _isJavaSpaceChar(int codePoint) {
    return codePoint == 0x0020 ||
        codePoint == 0x00A0 ||
        codePoint == 0x1680 ||
        (codePoint >= 0x2000 && codePoint <= 0x200A) ||
        codePoint == 0x2028 ||
        codePoint == 0x2029 ||
        codePoint == 0x202F ||
        codePoint == 0x205F ||
        codePoint == 0x3000;
  }

  // Java String.isBlank 기준
  static bool _isJavaBlank(String password) {
    return password.isEmpty || password.runes.every(_isJavaWhitespace);
  }

  // ==========================================
  // 비밀번호 앞뒤 공백 검증
  //
  // 중간 일반 공백은 허용
  // 입력값을 trim()으로 변경하지 않음
  // ==========================================

  static bool hasLeadingOrTrailingWhitespace(String password) {
    if (password.isEmpty) {
      return false;
    }

    final int first = password.runes.first;
    final int last = password.runes.last;

    return _isJavaWhitespace(first) ||
        _isJavaSpaceChar(first) ||
        _isJavaWhitespace(last) ||
        _isJavaSpaceChar(last);
  }

  // ==========================================
  // 잘못된 UTF-16 surrogate 검증
  //
  // 정상적인 이모지 surrogate pair는 허용
  // 단독 high/low surrogate는 차단
  // ==========================================

  static bool _hasUnpairedSurrogate(String password) {
    final List<int> units = password.codeUnits;

    for (int i = 0; i < units.length; i++) {
      final int unit = units[i];

      // High surrogate
      if (unit >= 0xD800 && unit <= 0xDBFF) {
        if (i + 1 >= units.length) {
          return true;
        }

        final int next = units[i + 1];

        if (next < 0xDC00 || next > 0xDFFF) {
          return true;
        }

        // 정상적인 surrogate pair
        i++;
        continue;
      }

      // 단독 low surrogate
      if (unit >= 0xDC00 && unit <= 0xDFFF) {
        return true;
      }
    }

    return false;
  }

  // ==========================================
  // 사용할 수 없는 문자 검증
  //
  // Java Character.isISOControl
  // LINE_SEPARATOR
  // PARAGRAPH_SEPARATOR
  // SURROGATE
  // ==========================================

  static bool hasForbiddenCharacter(String password) {
    if (_hasUnpairedSurrogate(password)) {
      return true;
    }

    for (final int codePoint in password.runes) {
      final bool isIsoControl =
          (codePoint >= 0x0000 && codePoint <= 0x001F) ||
          (codePoint >= 0x007F && codePoint <= 0x009F);

      final bool isSeparator = codePoint == 0x2028 || codePoint == 0x2029;

      final bool isSurrogate = codePoint >= 0xD800 && codePoint <= 0xDFFF;

      if (isIsoControl || isSeparator || isSurrogate) {
        return true;
      }
    }

    return false;
  }

  // ==========================================
  // 실시간 정책 표시용 공백 및 문자 검증
  // ==========================================

  static bool hasValidCharacters(String password) {
    return password.isNotEmpty &&
        !hasLeadingOrTrailingWhitespace(password) &&
        !hasForbiddenCharacter(password);
  }

  // ==========================================
  // 현재 비밀번호 필수 입력 검증
  //
  // 기존 회원 비밀번호 보호
  // 신규 비밀번호 정책 적용 금지
  // 기존 AuthService 필수 입력 기준 유지
  // ==========================================

  static String? validateCurrentPassword(String password) {
    if (password.trim().isEmpty || _isJavaBlank(password)) {
      return '현재 비밀번호를 입력해주세요.';
    }

    return null;
  }

  // ==========================================
  // 신규 비밀번호 정책 검증
  //
  // Spring Boot PasswordPolicyService
  // 검증 순서 및 오류 메시지 유지
  // ==========================================

  static String? validateNewPassword(String password) {
    if (_isJavaBlank(password)) {
      return '새 비밀번호를 입력해주세요.';
    }

    if (hasLeadingOrTrailingWhitespace(password)) {
      return '비밀번호 앞뒤에는 공백을 사용할 수 없습니다.';
    }

    if (hasForbiddenCharacter(password)) {
      return '비밀번호에 사용할 수 없는 문자가 포함되어 있습니다.';
    }

    if (!hasMinimumLength(password)) {
      return '비밀번호는 최소 $minLength글자 이상이어야 합니다.';
    }

    if (!hasValidByteLength(password)) {
      return '비밀번호는 UTF-8 기준 $maxBytes바이트를 초과할 수 없습니다.';
    }

    if (!hasLetter(password)) {
      return '비밀번호에 영문을 1개 이상 포함해주세요.';
    }

    if (!hasNumber(password)) {
      return '비밀번호에 숫자를 1개 이상 포함해주세요.';
    }

    if (!hasSpecialCharacter(password)) {
      return '비밀번호에 특수문자를 1개 이상 포함해주세요.';
    }

    return null;
  }

  // ==========================================
  // 비밀번호 확인 검증
  //
  // 원본 문자열 기준 정확한 일치 검증
  // ==========================================

  static String? validatePasswordConfirmation({
    required String password,
    required String confirmation,
  }) {
    if (_isJavaBlank(password)) {
      return '새 비밀번호를 입력해주세요.';
    }

    if (_isJavaBlank(confirmation)) {
      return '비밀번호 확인을 입력해주세요.';
    }

    if (password != confirmation) {
      return '비밀번호 확인이 일치하지 않습니다.';
    }

    return null;
  }

  // ==========================================
  // 현재 비밀번호와 신규 비밀번호 비교
  //
  // 클라이언트 원본 문자열 비교
  // 최종 동일 비밀번호 검증은 서버에서 수행
  // ==========================================

  static String? validateDifferentPassword({
    required String currentPassword,
    required String newPassword,
  }) {
    if (currentPassword == newPassword) {
      return '현재 비밀번호와 다른 비밀번호를 입력해주세요.';
    }

    return null;
  }

  // ==========================================
  // 비밀번호 변경 전체 입력 검증
  // ==========================================

  static String? validatePasswordChange({
    required String currentPassword,
    required String newPassword,
    required String confirmPassword,
  }) {
    return validateCurrentPassword(currentPassword) ??
        validateNewPassword(newPassword) ??
        validatePasswordConfirmation(
          password: newPassword,
          confirmation: confirmPassword,
        ) ??
        validateDifferentPassword(
          currentPassword: currentPassword,
          newPassword: newPassword,
        );
  }

  // ==========================================
  // 비밀번호 변경 버튼 활성화 판단
  // ==========================================

  static bool canChangePassword({
    required String currentPassword,
    required String newPassword,
    required String confirmPassword,
  }) {
    return validatePasswordChange(
          currentPassword: currentPassword,
          newPassword: newPassword,
          confirmPassword: confirmPassword,
        ) ==
        null;
  }
}
