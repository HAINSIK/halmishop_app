import 'package:flutter_test/flutter_test.dart';

import 'package:halmishop_app/utils/password_policy_validator.dart';

// ==========================================
// 153-15-6-4-5-8-4-2단계:
// 비밀번호 정책 검증 자동 테스트
// ==========================================

void main() {
  group('비밀번호 기본 정책 검증', () {
    test('1. 정상 비밀번호 허용', () {
      expect(PasswordPolicyValidator.validateNewPassword('Abcd123!'), isNull);
    });

    test('2. 빈 비밀번호 차단', () {
      expect(
        PasswordPolicyValidator.validateNewPassword(''),
        '새 비밀번호를 입력해주세요.',
      );
    });

    test('3. 공백만 입력한 비밀번호 차단', () {
      expect(
        PasswordPolicyValidator.validateNewPassword('   '),
        '새 비밀번호를 입력해주세요.',
      );
    });

    test('4. 7글자 비밀번호 차단', () {
      expect(
        PasswordPolicyValidator.validateNewPassword('Abc123!'),
        '비밀번호는 최소 8글자 이상이어야 합니다.',
      );
    });

    test('5. 정확히 8글자 비밀번호 허용', () {
      expect(PasswordPolicyValidator.validateNewPassword('Abcd123!'), isNull);
    });

    test('6. 9글자 비밀번호 허용', () {
      expect(PasswordPolicyValidator.validateNewPassword('Abcde123!'), isNull);
    });

    test('7. 영문 미포함 차단', () {
      expect(
        PasswordPolicyValidator.validateNewPassword('1234567!'),
        '비밀번호에 영문을 1개 이상 포함해주세요.',
      );
    });

    test('8. 숫자 미포함 차단', () {
      expect(
        PasswordPolicyValidator.validateNewPassword('Abcdefg!'),
        '비밀번호에 숫자를 1개 이상 포함해주세요.',
      );
    });

    test('9. 특수문자 미포함 차단', () {
      expect(
        PasswordPolicyValidator.validateNewPassword('Abcd1234'),
        '비밀번호에 특수문자를 1개 이상 포함해주세요.',
      );
    });

    test('10. 영문 대문자만 포함해도 허용', () {
      expect(PasswordPolicyValidator.validateNewPassword('ABCD123!'), isNull);
    });

    test('11. 영문 소문자만 포함해도 허용', () {
      expect(PasswordPolicyValidator.validateNewPassword('abcd123!'), isNull);
    });

    test('12. ASCII 특수문자 32종 전체 허용', () {
      final specialCharacters = <int>[
        for (int i = 0x21; i <= 0x2F; i++) i,
        for (int i = 0x3A; i <= 0x40; i++) i,
        for (int i = 0x5B; i <= 0x60; i++) i,
        for (int i = 0x7B; i <= 0x7E; i++) i,
      ];

      expect(specialCharacters.length, 32);

      for (final code in specialCharacters) {
        final password = 'Abcd123${String.fromCharCode(code)}';

        expect(
          PasswordPolicyValidator.validateNewPassword(password),
          isNull,
          reason: 'ASCII 특수문자 코드: $code',
        );
      }
    });
  });

  // ==========================================
  // Unicode 및 UTF-8 길이 검증
  // ==========================================

  group('Unicode 및 UTF-8 길이 보호', () {
    test('13. 한글 혼합 비밀번호 허용', () {
      expect(PasswordPolicyValidator.validateNewPassword('할미샵Ab123!'), isNull);
    });

    test('14. 한글 자음 혼합 비밀번호 허용', () {
      expect(PasswordPolicyValidator.validateNewPassword('ㅁㄴㅇㄹAb123!'), isNull);
    });

    test('15. 한글만으로 영문 조건 대체 불가', () {
      expect(
        PasswordPolicyValidator.validateNewPassword('할미샵1234!'),
        '비밀번호에 영문을 1개 이상 포함해주세요.',
      );
    });

    test('16. 전각 영문으로 영문 조건 대체 불가', () {
      expect(
        PasswordPolicyValidator.validateNewPassword('ＡＢＣＤ123!'),
        '비밀번호에 영문을 1개 이상 포함해주세요.',
      );
    });

    test('17. 전각 숫자로 숫자 조건 대체 불가', () {
      expect(
        PasswordPolicyValidator.validateNewPassword('Abcd１２３!'),
        '비밀번호에 숫자를 1개 이상 포함해주세요.',
      );
    });

    test('18. Unicode 특수문자로 ASCII 조건 대체 불가', () {
      expect(
        PasswordPolicyValidator.validateNewPassword('Abcd123★'),
        '비밀번호에 특수문자를 1개 이상 포함해주세요.',
      );
    });

    test('19. 정상 이모지 혼합 허용', () {
      expect(PasswordPolicyValidator.validateNewPassword('Abcd123!😀'), isNull);
    });

    test('20. 이모지 Unicode 글자 수 검증', () {
      expect(PasswordPolicyValidator.characterCount('😀'), 1);

      expect(PasswordPolicyValidator.characterCount('Ab123!😀'), 7);
    });

    test('21. 한글 UTF-8 바이트 계산', () {
      expect(PasswordPolicyValidator.utf8ByteCount('할미샵'), 9);
    });

    test('22. 이모지 UTF-8 바이트 계산', () {
      expect(PasswordPolicyValidator.utf8ByteCount('😀'), 4);
    });

    test('23. ASCII 71바이트 허용', () {
      final password = 'A1!${'a' * 68}';

      expect(PasswordPolicyValidator.utf8ByteCount(password), 71);

      expect(PasswordPolicyValidator.validateNewPassword(password), isNull);
    });

    test('24. ASCII 72바이트 허용', () {
      final password = 'A1!${'a' * 69}';

      expect(PasswordPolicyValidator.utf8ByteCount(password), 72);

      expect(PasswordPolicyValidator.validateNewPassword(password), isNull);
    });

    test('25. ASCII 73바이트 차단', () {
      final password = 'A1!${'a' * 70}';

      expect(PasswordPolicyValidator.utf8ByteCount(password), 73);

      expect(
        PasswordPolicyValidator.validateNewPassword(password),
        '비밀번호는 UTF-8 기준 72바이트를 초과할 수 없습니다.',
      );
    });

    test('26. 한글 혼합 72바이트 허용', () {
      final password = 'A1!${'가' * 23}';

      expect(PasswordPolicyValidator.utf8ByteCount(password), 72);

      expect(PasswordPolicyValidator.validateNewPassword(password), isNull);
    });

    test('27. 한글 혼합 73바이트 차단', () {
      final password = 'A1!${'가' * 23}a';

      expect(PasswordPolicyValidator.utf8ByteCount(password), 73);

      expect(
        PasswordPolicyValidator.validateNewPassword(password),
        '비밀번호는 UTF-8 기준 72바이트를 초과할 수 없습니다.',
      );
    });

    test('28. 이모지 혼합 72바이트 허용', () {
      final password = 'Ab1!${'😀' * 17}';

      expect(PasswordPolicyValidator.utf8ByteCount(password), 72);

      expect(PasswordPolicyValidator.validateNewPassword(password), isNull);
    });

    test('29. 이모지 혼합 73바이트 차단', () {
      final password = 'Ab1!${'😀' * 17}a';

      expect(PasswordPolicyValidator.utf8ByteCount(password), 73);

      expect(
        PasswordPolicyValidator.validateNewPassword(password),
        '비밀번호는 UTF-8 기준 72바이트를 초과할 수 없습니다.',
      );
    });
  });

  // ==========================================
  // 공백 및 사용할 수 없는 문자 검증
  // ==========================================

  group('공백 및 금지 문자 보호', () {
    test('30. 앞쪽 일반 공백 차단', () {
      expect(
        PasswordPolicyValidator.validateNewPassword(' Abcd123!'),
        '비밀번호 앞뒤에는 공백을 사용할 수 없습니다.',
      );
    });

    test('31. 뒤쪽 일반 공백 차단', () {
      expect(
        PasswordPolicyValidator.validateNewPassword('Abcd123! '),
        '비밀번호 앞뒤에는 공백을 사용할 수 없습니다.',
      );
    });

    test('32. 중간 일반 공백 허용', () {
      expect(PasswordPolicyValidator.validateNewPassword('Abcd 123!'), isNull);
    });

    test('33. Java Unicode 공백 앞뒤 차단', () {
      const whitespaceCodes = <int>[
        0x0009,
        0x000A,
        0x000B,
        0x000C,
        0x000D,
        0x001C,
        0x001D,
        0x001E,
        0x001F,
        0x0020,
        0x00A0,
        0x1680,
        0x2000,
        0x2001,
        0x2002,
        0x2003,
        0x2004,
        0x2005,
        0x2006,
        0x2007,
        0x2008,
        0x2009,
        0x200A,
        0x2028,
        0x2029,
        0x202F,
        0x205F,
        0x3000,
      ];

      for (final code in whitespaceCodes) {
        final whitespace = String.fromCharCode(code);

        expect(
          PasswordPolicyValidator.validateNewPassword('${whitespace}Abcd123!'),
          '비밀번호 앞뒤에는 공백을 사용할 수 없습니다.',
          reason: '앞쪽 공백 코드: $code',
        );

        expect(
          PasswordPolicyValidator.validateNewPassword('Abcd123!$whitespace'),
          '비밀번호 앞뒤에는 공백을 사용할 수 없습니다.',
          reason: '뒤쪽 공백 코드: $code',
        );
      }
    });

    test('34. 중간 탭 문자 차단', () {
      expect(
        PasswordPolicyValidator.validateNewPassword('Abcd\t123!'),
        '비밀번호에 사용할 수 없는 문자가 포함되어 있습니다.',
      );
    });

    test('35. 중간 줄바꿈 문자 차단', () {
      expect(
        PasswordPolicyValidator.validateNewPassword('Abcd\n123!'),
        '비밀번호에 사용할 수 없는 문자가 포함되어 있습니다.',
      );
    });

    test('36. ISO 제어문자 전체 차단', () {
      final controlCodes = <int>[
        for (int i = 0x0000; i <= 0x001F; i++) i,
        for (int i = 0x007F; i <= 0x009F; i++) i,
      ];

      for (final code in controlCodes) {
        final character = String.fromCharCode(code);

        expect(
          PasswordPolicyValidator.validateNewPassword('Abcd${character}123!'),
          '비밀번호에 사용할 수 없는 문자가 포함되어 있습니다.',
          reason: '제어문자 코드: $code',
        );
      }
    });

    test('37. Unicode 줄 구분 문자 차단', () {
      expect(
        PasswordPolicyValidator.validateNewPassword('Abcd\u2028123!'),
        '비밀번호에 사용할 수 없는 문자가 포함되어 있습니다.',
      );
    });

    test('38. Unicode 문단 구분 문자 차단', () {
      expect(
        PasswordPolicyValidator.validateNewPassword('Abcd\u2029123!'),
        '비밀번호에 사용할 수 없는 문자가 포함되어 있습니다.',
      );
    });

    test('39. 단독 high surrogate 차단', () {
      final invalid = String.fromCharCode(0xD800);

      expect(
        PasswordPolicyValidator.validateNewPassword('Abcd${invalid}123!'),
        '비밀번호에 사용할 수 없는 문자가 포함되어 있습니다.',
      );
    });

    test('40. 단독 low surrogate 차단', () {
      final invalid = String.fromCharCode(0xDC00);

      expect(
        PasswordPolicyValidator.validateNewPassword('Abcd${invalid}123!'),
        '비밀번호에 사용할 수 없는 문자가 포함되어 있습니다.',
      );
    });

    test('41. 정상 surrogate pair 허용', () {
      final emoji = String.fromCharCodes([0xD83D, 0xDE00]);

      expect(PasswordPolicyValidator.hasForbiddenCharacter(emoji), isFalse);

      expect(
        PasswordPolicyValidator.validateNewPassword('Abcd123!$emoji'),
        isNull,
      );
    });
  });

  // ==========================================
  // 기존 비밀번호 및 확인 비밀번호 검증
  // ==========================================

  group('현재 비밀번호 및 확인 비밀번호 보호', () {
    test('42. 현재 비밀번호 미입력 차단', () {
      expect(
        PasswordPolicyValidator.validateCurrentPassword(''),
        '현재 비밀번호를 입력해주세요.',
      );
    });

    test('43. 현재 비밀번호 공백만 입력 차단', () {
      expect(
        PasswordPolicyValidator.validateCurrentPassword('   '),
        '현재 비밀번호를 입력해주세요.',
      );
    });

    test('44. 기존 짧은 비밀번호 허용', () {
      expect(PasswordPolicyValidator.validateCurrentPassword('1234'), isNull);
    });

    test('45. 기존 한글 비밀번호 허용', () {
      expect(PasswordPolicyValidator.validateCurrentPassword('할미샵'), isNull);
    });

    test('46. 기존 비밀번호 앞뒤 공백 허용', () {
      expect(
        PasswordPolicyValidator.validateCurrentPassword(' oldPassword '),
        isNull,
      );
    });

    test('47. 확인 비밀번호 미입력 차단', () {
      expect(
        PasswordPolicyValidator.validatePasswordConfirmation(
          password: 'Abcd123!',
          confirmation: '',
        ),
        '비밀번호 확인을 입력해주세요.',
      );
    });

    test('48. 확인 비밀번호 불일치 차단', () {
      expect(
        PasswordPolicyValidator.validatePasswordConfirmation(
          password: 'Abcd123!',
          confirmation: 'Abcd456!',
        ),
        '비밀번호 확인이 일치하지 않습니다.',
      );
    });

    test('49. 대소문자 불일치 차단', () {
      expect(
        PasswordPolicyValidator.validatePasswordConfirmation(
          password: 'Abcd123!',
          confirmation: 'abcd123!',
        ),
        '비밀번호 확인이 일치하지 않습니다.',
      );
    });

    test('50. 공백 차이 원본 비교 보호', () {
      expect(
        PasswordPolicyValidator.validatePasswordConfirmation(
          password: 'Abcd123!',
          confirmation: 'Abcd123! ',
        ),
        '비밀번호 확인이 일치하지 않습니다.',
      );
    });

    test('51. Unicode 정규화 없는 원본 비교', () {
      expect(
        PasswordPolicyValidator.validatePasswordConfirmation(
          password: '가Abcd123!',
          confirmation: '\u1100\u1161Abcd123!',
        ),
        '비밀번호 확인이 일치하지 않습니다.',
      );
    });

    test('52. 확인 비밀번호 정상 일치', () {
      expect(
        PasswordPolicyValidator.validatePasswordConfirmation(
          password: '할미샵Ab123!',
          confirmation: '할미샵Ab123!',
        ),
        isNull,
      );
    });

    test('53. 현재 비밀번호와 동일한 신규 비밀번호 차단', () {
      expect(
        PasswordPolicyValidator.validateDifferentPassword(
          currentPassword: 'Abcd123!',
          newPassword: 'Abcd123!',
        ),
        '현재 비밀번호와 다른 비밀번호를 입력해주세요.',
      );
    });

    test('54. 현재 비밀번호와 다른 신규 비밀번호 허용', () {
      expect(
        PasswordPolicyValidator.validateDifferentPassword(
          currentPassword: 'Abcd123!',
          newPassword: 'Abcd456!',
        ),
        isNull,
      );
    });
  });

  // ==========================================
  // 전체 입력 및 버튼 활성화 검증
  // ==========================================

  group('전체 비밀번호 변경 입력 보호', () {
    test('55. 모든 조건 충족 시 변경 허용', () {
      expect(
        PasswordPolicyValidator.canChangePassword(
          currentPassword: 'OldPassword123!',
          newPassword: 'NewPassword456!',
          confirmPassword: 'NewPassword456!',
        ),
        isTrue,
      );
    });

    test('56. 현재 비밀번호 미입력 시 변경 차단', () {
      expect(
        PasswordPolicyValidator.canChangePassword(
          currentPassword: '',
          newPassword: 'NewPassword456!',
          confirmPassword: 'NewPassword456!',
        ),
        isFalse,
      );
    });

    test('57. 신규 비밀번호 정책 불충족 시 변경 차단', () {
      expect(
        PasswordPolicyValidator.canChangePassword(
          currentPassword: 'OldPassword123!',
          newPassword: '1234',
          confirmPassword: '1234',
        ),
        isFalse,
      );
    });

    test('58. 확인 비밀번호 불일치 시 변경 차단', () {
      expect(
        PasswordPolicyValidator.canChangePassword(
          currentPassword: 'OldPassword123!',
          newPassword: 'NewPassword456!',
          confirmPassword: 'NewPassword789!',
        ),
        isFalse,
      );
    });

    test('59. 현재 비밀번호와 동일할 경우 변경 차단', () {
      expect(
        PasswordPolicyValidator.canChangePassword(
          currentPassword: 'OldPassword123!',
          newPassword: 'OldPassword123!',
          confirmPassword: 'OldPassword123!',
        ),
        isFalse,
      );
    });

    test('60. 기존 비밀번호가 짧아도 변경 허용', () {
      expect(
        PasswordPolicyValidator.canChangePassword(
          currentPassword: '1234',
          newPassword: 'NewPassword456!',
          confirmPassword: 'NewPassword456!',
        ),
        isTrue,
      );
    });

    test('61. 한글 및 이모지 혼합 비밀번호 변경 허용', () {
      expect(
        PasswordPolicyValidator.canChangePassword(
          currentPassword: '1234',
          newPassword: '할미샵Ab123!😀',
          confirmPassword: '할미샵Ab123!😀',
        ),
        isTrue,
      );
    });

    test('62. 중간 일반 공백 포함 비밀번호 변경 허용', () {
      expect(
        PasswordPolicyValidator.canChangePassword(
          currentPassword: '1234',
          newPassword: 'Abcd 123!',
          confirmPassword: 'Abcd 123!',
        ),
        isTrue,
      );
    });

    test('63. 실시간 정책 표시용 검증 정상', () {
      const password = 'Abcd123!';

      expect(PasswordPolicyValidator.hasMinimumLength(password), isTrue);

      expect(PasswordPolicyValidator.hasValidByteLength(password), isTrue);

      expect(PasswordPolicyValidator.hasLetter(password), isTrue);

      expect(PasswordPolicyValidator.hasNumber(password), isTrue);

      expect(PasswordPolicyValidator.hasSpecialCharacter(password), isTrue);

      expect(PasswordPolicyValidator.hasValidCharacters(password), isTrue);
    });

    test('64. 실시간 정책 표시용 금지 문자 검증', () {
      expect(PasswordPolicyValidator.hasValidCharacters(''), isFalse);

      expect(PasswordPolicyValidator.hasValidCharacters(' Abcd123!'), isFalse);

      expect(PasswordPolicyValidator.hasValidCharacters('Abcd\t123!'), isFalse);

      expect(PasswordPolicyValidator.hasValidCharacters('Abcd 123!'), isTrue);
    });
  });
}
