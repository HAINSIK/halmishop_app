import 'package:flutter_test/flutter_test.dart';
import 'package:halmishop_app/models/password_change_model.dart';

void main() {
  // ==========================================
  // 153-15-6-4-5-7-6-1단계:
  // 비밀번호 변경 요청 Model 자동 검증
  // ==========================================

  group('PasswordChangeRequest', () {
    // 1. 서버 DTO 필드명 일치 검증
    test('비밀번호 변경 요청 JSON 필드가 서버 DTO와 일치한다', () {
      const request = PasswordChangeRequest(
        currentPassword: 'OldPassword123!',
        newPassword: 'NewPassword456!',
        confirmPassword: 'NewPassword456!',
      );

      expect(request.toJson(), {
        'currentPassword': 'OldPassword123!',
        'newPassword': 'NewPassword456!',
        'confirmPassword': 'NewPassword456!',
      });
    });

    // 2. 현재 비밀번호 원본 보존
    test('현재 비밀번호의 앞뒤 공백을 임의로 제거하지 않는다', () {
      const request = PasswordChangeRequest(
        currentPassword: ' OldPassword123! ',
        newPassword: 'NewPassword456!',
        confirmPassword: 'NewPassword456!',
      );

      expect(request.toJson()['currentPassword'], ' OldPassword123! ');
    });

    // 3. 새로운 비밀번호 원본 보존
    test('새로운 비밀번호의 앞뒤 공백을 임의로 제거하지 않는다', () {
      const request = PasswordChangeRequest(
        currentPassword: 'OldPassword123!',
        newPassword: ' NewPassword456! ',
        confirmPassword: ' NewPassword456! ',
      );

      expect(request.toJson()['newPassword'], ' NewPassword456! ');

      expect(request.toJson()['confirmPassword'], ' NewPassword456! ');
    });

    // 4. 비밀번호 확인값 임의 변경 방지
    test('새 비밀번호와 확인 비밀번호가 달라도 원본을 유지한다', () {
      const request = PasswordChangeRequest(
        currentPassword: 'OldPassword123!',
        newPassword: 'NewPassword456!',
        confirmPassword: 'DifferentPassword789!',
      );

      expect(request.toJson()['newPassword'], 'NewPassword456!');

      expect(request.toJson()['confirmPassword'], 'DifferentPassword789!');
    });

    // 5. 불필요한 인증정보 전송 방지
    test('회원번호와 JWT 등 불필요한 필드를 포함하지 않는다', () {
      const request = PasswordChangeRequest(
        currentPassword: 'OldPassword123!',
        newPassword: 'NewPassword456!',
        confirmPassword: 'NewPassword456!',
      );

      final json = request.toJson();

      expect(json.length, 3);
      expect(json.containsKey('memberId'), isFalse);
      expect(json.containsKey('token'), isFalse);
      expect(json.containsKey('jwtToken'), isFalse);
      expect(json.containsKey('tokenVersion'), isFalse);
      expect(json.containsKey('role'), isFalse);
    });

    // 6. 특수문자 및 한글 원본 보존
    test('특수문자와 한글이 포함된 입력값을 그대로 유지한다', () {
      const request = PasswordChangeRequest(
        currentPassword: '기존Password123!',
        newPassword: '새로운Password@#123',
        confirmPassword: '새로운Password@#123',
      );

      expect(request.toJson()['currentPassword'], '기존Password123!');

      expect(request.toJson()['newPassword'], '새로운Password@#123');
    });
  });

  // ==========================================
  // 153-15-6-4-5-7-6-2단계:
  // 비밀번호 변경 응답 Model 자동 검증
  // ==========================================

  group('PasswordChangeResponse', () {
    // 1. 비밀번호 변경 성공
    test('SUCCESS 응답을 정상적으로 변환한다', () {
      final response = PasswordChangeResponse.fromJson({
        'code': 'SUCCESS',
        'message': '비밀번호가 변경되었습니다.',
      });

      expect(response.code, PasswordChangeResultCode.success);

      expect(response.isSuccess, isTrue);
      expect(response.requiresAuthentication, isFalse);

      expect(response.message, '비밀번호가 변경되었습니다.');
    });

    // 2. 비밀번호 정책 불일치
    test('INVALID_PASSWORD_POLICY 응답을 정상적으로 변환한다', () {
      final response = PasswordChangeResponse.fromJson({
        'code': 'INVALID_PASSWORD_POLICY',
        'message': '비밀번호 정책을 확인해주세요.',
      });

      expect(response.code, PasswordChangeResultCode.invalidPasswordPolicy);

      expect(response.isSuccess, isFalse);
      expect(response.requiresAuthentication, isFalse);
    });

    // 3. 현재 비밀번호 불일치
    test('CURRENT_PASSWORD_INCORRECT 응답을 정상적으로 변환한다', () {
      final response = PasswordChangeResponse.fromJson({
        'code': 'CURRENT_PASSWORD_INCORRECT',
        'message': '현재 비밀번호가 일치하지 않습니다.',
      });

      expect(response.code, PasswordChangeResultCode.currentPasswordIncorrect);

      expect(response.isSuccess, isFalse);
      expect(response.requiresAuthentication, isFalse);
    });

    // 4. 기존 비밀번호와 동일
    test('SAME_PASSWORD 응답을 정상적으로 변환한다', () {
      final response = PasswordChangeResponse.fromJson({
        'code': 'SAME_PASSWORD',
        'message': '기존 비밀번호와 동일합니다.',
      });

      expect(response.code, PasswordChangeResultCode.samePassword);

      expect(response.isSuccess, isFalse);
      expect(response.requiresAuthentication, isFalse);
    });

    // 5. JWT 인증 만료
    test('AUTHENTICATION_REQUIRED 응답을 정상적으로 변환한다', () {
      final response = PasswordChangeResponse.fromJson({
        'code': 'AUTHENTICATION_REQUIRED',
        'message': '다시 로그인해주세요.',
      });

      expect(response.code, PasswordChangeResultCode.authenticationRequired);

      expect(response.isSuccess, isFalse);
      expect(response.requiresAuthentication, isTrue);
    });

    // 6. 알 수 없는 서버 응답 코드
    test('알 수 없는 응답 코드를 성공으로 처리하지 않는다', () {
      final response = PasswordChangeResponse.fromJson({
        'code': 'UNSUPPORTED_RESULT',
        'message': '알 수 없는 응답입니다.',
      });

      expect(response.code, PasswordChangeResultCode.unknown);

      expect(response.isSuccess, isFalse);
      expect(response.requiresAuthentication, isFalse);
    });

    // 7. 응답 코드 대소문자 임의 변환 방지
    test('소문자 success를 정상 성공 코드로 처리하지 않는다', () {
      final response = PasswordChangeResponse.fromJson({
        'code': 'success',
        'message': '비정상 응답 코드입니다.',
      });

      expect(response.code, PasswordChangeResultCode.unknown);

      expect(response.isSuccess, isFalse);
    });

    // 8. 응답 코드 공백 임의 제거 방지
    test('공백이 포함된 SUCCESS를 성공으로 처리하지 않는다', () {
      final response = PasswordChangeResponse.fromJson({
        'code': ' SUCCESS ',
        'message': '비정상 응답 코드입니다.',
      });

      expect(response.code, PasswordChangeResultCode.unknown);

      expect(response.isSuccess, isFalse);
    });

    // 9. 응답 코드 누락
    test('응답 코드가 누락되면 FormatException이 발생한다', () {
      expect(
        () => PasswordChangeResponse.fromJson({'message': '비밀번호가 변경되었습니다.'}),
        throwsFormatException,
      );
    });

    // 10. 응답 코드 null
    test('응답 코드가 null이면 FormatException이 발생한다', () {
      expect(
        () => PasswordChangeResponse.fromJson({
          'code': null,
          'message': '테스트 메시지',
        }),
        throwsFormatException,
      );
    });

    // 11. 응답 코드 자료형 불일치
    test('응답 코드가 숫자이면 FormatException이 발생한다', () {
      expect(
        () => PasswordChangeResponse.fromJson({
          'code': 200,
          'message': '테스트 메시지',
        }),
        throwsFormatException,
      );
    });

    // 12. 빈 응답 코드
    test('응답 코드가 빈 문자열이면 FormatException이 발생한다', () {
      expect(
        () =>
            PasswordChangeResponse.fromJson({'code': '', 'message': '테스트 메시지'}),
        throwsFormatException,
      );
    });

    // 13. 공백 응답 코드
    test('응답 코드가 공백뿐이면 FormatException이 발생한다', () {
      expect(
        () => PasswordChangeResponse.fromJson({
          'code': '   ',
          'message': '테스트 메시지',
        }),
        throwsFormatException,
      );
    });

    // 14. 응답 메시지 누락
    test('응답 메시지가 누락되면 FormatException이 발생한다', () {
      expect(
        () => PasswordChangeResponse.fromJson({'code': 'SUCCESS'}),
        throwsFormatException,
      );
    });

    // 15. 응답 메시지 null
    test('응답 메시지가 null이면 FormatException이 발생한다', () {
      expect(
        () => PasswordChangeResponse.fromJson({
          'code': 'SUCCESS',
          'message': null,
        }),
        throwsFormatException,
      );
    });

    // 16. 응답 메시지 자료형 불일치
    test('응답 메시지가 숫자이면 FormatException이 발생한다', () {
      expect(
        () => PasswordChangeResponse.fromJson({
          'code': 'SUCCESS',
          'message': 123,
        }),
        throwsFormatException,
      );
    });

    // 17. 빈 응답 메시지
    test('응답 메시지가 빈 문자열이면 FormatException이 발생한다', () {
      expect(
        () =>
            PasswordChangeResponse.fromJson({'code': 'SUCCESS', 'message': ''}),
        throwsFormatException,
      );
    });

    // 18. 공백 응답 메시지
    test('응답 메시지가 공백뿐이면 FormatException이 발생한다', () {
      expect(
        () => PasswordChangeResponse.fromJson({
          'code': 'SUCCESS',
          'message': '   ',
        }),
        throwsFormatException,
      );
    });

    // 19. 정상 메시지 원본 유지
    test('정상 응답 메시지를 임의로 변경하지 않는다', () {
      const message = '비밀번호가 변경되었습니다. 다시 로그인해주세요.';

      final response = PasswordChangeResponse.fromJson({
        'code': 'SUCCESS',
        'message': message,
      });

      expect(response.message, message);
    });

    // 20. 추가 서버 응답 필드 호환성
    test('추가 필드가 포함되어도 정상 응답을 처리한다', () {
      final response = PasswordChangeResponse.fromJson({
        'code': 'SUCCESS',
        'message': '비밀번호가 변경되었습니다.',
        'additionalField': 'future-extension',
      });

      expect(response.isSuccess, isTrue);
    });
  });
}
