import 'package:flutter_test/flutter_test.dart';
import 'package:halmishop_app/models/password_exception.dart';

// ==========================================
// 153-15-6-4-5-7-6-4단계:
// 비밀번호 관련 예외 처리 자동 검증
//
// 사용자 안내 메시지 검증
// 재로그인 필요 상태 검증
// 변경 결과 불명확 상태 검증
// 민감정보 출력 방지
// ==========================================

void main() {
  group('PasswordException 안내 메시지 검증', () {
    const expectedMessages = <PasswordErrorType, String>{
      PasswordErrorType.authenticationRequired: '로그인 정보를 다시 확인해주세요.',

      PasswordErrorType.sessionChanged: '로그인 정보가 변경되었습니다. 다시 시도해주세요.',

      PasswordErrorType.accessDenied: '해당 기능을 이용할 권한이 없습니다.',

      PasswordErrorType.invalidRequest: '입력한 정보를 다시 확인해주세요.',

      PasswordErrorType.requestInProgress: '비밀번호 변경 요청을 처리하고 있습니다.',

      PasswordErrorType.reLoginRequired: '안전한 서비스 이용을 위해 다시 로그인해주세요.',

      PasswordErrorType.tooManyRequests: '요청 횟수가 너무 많습니다. 잠시 후 다시 시도해주세요.',

      PasswordErrorType.conflict: '회원 정보 처리 중 충돌이 발생했습니다.',

      PasswordErrorType.serviceUnavailable: '회원 정보 처리 요청이 지연되고 있습니다.',

      PasswordErrorType.serverError: '서버 오류가 발생했습니다. 잠시 후 다시 확인해주세요.',

      PasswordErrorType.networkError: '네트워크 연결 상태를 확인해주세요.',

      PasswordErrorType.timeout: '서버 응답 시간이 초과되었습니다.',

      PasswordErrorType.invalidResponse: '서버 응답 정보를 확인할 수 없습니다.',

      PasswordErrorType.changeResultUnknown:
          '비밀번호 변경 결과를 확인할 수 없습니다. '
          '변경 요청을 반복하지 말고 다시 로그인하여 확인해주세요.',
    };

    // 1. 모든 예외 유형의 사용자 안내 메시지 검증
    for (final entry in expectedMessages.entries) {
      test('${entry.key.name} 안내 메시지 검증', () {
        final exception = PasswordException(entry.key);

        expect(exception.type, entry.key);
        expect(exception.message, entry.value);
        expect(exception.message.trim(), isNotEmpty);
      });
    }

    // 2. 신규 예외 유형 추가 시 테스트 누락 방지
    test('모든 비밀번호 예외 유형이 테스트에 포함된다', () {
      expect(expectedMessages.keys, unorderedEquals(PasswordErrorType.values));
    });
  });

  group('PasswordException 보안 및 예외 구조 검증', () {
    // 1. Exception 인터페이스 확인
    test('PasswordException은 Exception 타입이다', () {
      const exception = PasswordException(PasswordErrorType.serverError);

      expect(exception, isA<Exception>());
    });

    // 2. 예외 유형 원본 보존
    for (final type in PasswordErrorType.values) {
      test('${type.name} 예외 유형 및 출력 형식 검증', () {
        final exception = PasswordException(type);

        expect(exception.type, type);

        // 로그에는 예외 유형만 출력
        expect(exception.toString(), 'PasswordException(${type.name})');
      });
    }

    // 3. 재로그인 필요 안내
    test('재로그인 필요 상태에서 다시 로그인을 안내한다', () {
      const exception = PasswordException(PasswordErrorType.reLoginRequired);

      expect(exception.message, contains('다시 로그인'));
    });

    // 4. 변경 결과 확인 불가 시 반복 요청 방지
    test('변경 결과 불명확 상태에서 반복 요청을 금지한다', () {
      const exception = PasswordException(
        PasswordErrorType.changeResultUnknown,
      );

      expect(exception.message, contains('변경 요청을 반복하지 말고'));

      expect(exception.message, contains('다시 로그인'));
    });

    // 5. 중복 요청 처리 안내
    test('비밀번호 변경 진행 중 중복 요청 안내를 제공한다', () {
      const exception = PasswordException(PasswordErrorType.requestInProgress);

      expect(exception.message, contains('처리하고 있습니다'));
    });

    // 6. 서버 요청 횟수 제한 안내
    test('서버 요청 횟수 제한 시 사용자 안내를 제공한다', () {
      const exception = PasswordException(PasswordErrorType.tooManyRequests);

      expect(exception.message, contains('요청 횟수가 너무 많습니다'));
    });
  });
}
