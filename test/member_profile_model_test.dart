import 'package:flutter_test/flutter_test.dart';
import 'package:halmishop_app/models/member_profile_model.dart';

// ==========================================
// 153-15-6-4-4-9-2단계:
// 내 정보 조회 회원정보 모델 단위 테스트
//
// 서버 JSON 응답 검증
// 필수 회원정보 누락 및 타입 오류 보호
// 기존 인증 및 로그인 모델과 독립
// ==========================================

void main() {
  late Map<String, dynamic> validJson;

  setUp(() {
    validJson = {'memberId': 6, 'name': '테스트손님', 'phoneNumber': '01000000002'};
  });

  group('MemberProfile 정상 응답 테스트', () {
    // 테스트 01: 정상 회원정보 변환
    test('01 정상 회원정보 JSON 변환', () {
      final profile = MemberProfile.fromJson(validJson);

      expect(profile.memberId, 6);
      expect(profile.name, '테스트손님');
      expect(profile.phoneNumber, '01000000002');
    });

    // 테스트 02: 관리자 회원정보 변환
    test('02 관리자 회원정보 JSON 변환', () {
      final profile = MemberProfile.fromJson({
        'memberId': 5,
        'name': '테스트관리자',
        'phoneNumber': '01000000001',
      });

      expect(profile.memberId, 5);
      expect(profile.name, '테스트관리자');
      expect(profile.phoneNumber, '01000000001');
    });

    // 테스트 03: 휴대폰 번호 앞자리 0 유지
    test('03 휴대폰 번호 앞자리 0 유지', () {
      final profile = MemberProfile.fromJson(validJson);

      expect(profile.phoneNumber.startsWith('0'), isTrue);
      expect(profile.phoneNumber.length, 11);
    });

    // 테스트 04: 불필요한 추가 응답 항목 무시
    test('04 추가 JSON 항목이 있어도 정상 변환', () {
      validJson['role'] = 'CUSTOMER';
      validJson['password'] = 'TEST_ONLY_PASSWORD';
      validJson['fcmToken'] = 'TEST_ONLY_FCM_TOKEN';

      final profile = MemberProfile.fromJson(validJson);

      expect(profile.memberId, 6);
      expect(profile.name, '테스트손님');
      expect(profile.phoneNumber, '01000000002');
    });
  });

  group('MemberProfile 회원번호 보호 테스트', () {
    // 테스트 05: 회원번호 누락
    test('05 회원번호 누락 차단', () {
      validJson.remove('memberId');

      expect(() => MemberProfile.fromJson(validJson), throwsFormatException);
    });

    // 테스트 06: 회원번호 null
    test('06 회원번호 null 차단', () {
      validJson['memberId'] = null;

      expect(() => MemberProfile.fromJson(validJson), throwsFormatException);
    });

    // 테스트 07: 회원번호 문자열
    test('07 회원번호 문자열 차단', () {
      validJson['memberId'] = '6';

      expect(() => MemberProfile.fromJson(validJson), throwsFormatException);
    });

    // 테스트 08: 회원번호 0
    test('08 회원번호 0 차단', () {
      validJson['memberId'] = 0;

      expect(() => MemberProfile.fromJson(validJson), throwsFormatException);
    });

    // 테스트 09: 회원번호 음수
    test('09 회원번호 음수 차단', () {
      validJson['memberId'] = -1;

      expect(() => MemberProfile.fromJson(validJson), throwsFormatException);
    });

    // 테스트 10: 회원번호 소수
    test('10 회원번호 소수 차단', () {
      validJson['memberId'] = 6.5;

      expect(() => MemberProfile.fromJson(validJson), throwsFormatException);
    });

    // 테스트 11: 회원번호 boolean
    test('11 회원번호 boolean 차단', () {
      validJson['memberId'] = true;

      expect(() => MemberProfile.fromJson(validJson), throwsFormatException);
    });
  });

  group('MemberProfile 회원 이름 보호 테스트', () {
    // 테스트 12: 이름 누락
    test('12 회원 이름 누락 차단', () {
      validJson.remove('name');

      expect(() => MemberProfile.fromJson(validJson), throwsFormatException);
    });

    // 테스트 13: 이름 null
    test('13 회원 이름 null 차단', () {
      validJson['name'] = null;

      expect(() => MemberProfile.fromJson(validJson), throwsFormatException);
    });

    // 테스트 14: 이름 빈 문자열
    test('14 회원 이름 빈 문자열 차단', () {
      validJson['name'] = '';

      expect(() => MemberProfile.fromJson(validJson), throwsFormatException);
    });

    // 테스트 15: 이름 공백
    test('15 회원 이름 공백 차단', () {
      validJson['name'] = '   ';

      expect(() => MemberProfile.fromJson(validJson), throwsFormatException);
    });

    // 테스트 16: 이름 타입 오류
    test('16 회원 이름 숫자 타입 차단', () {
      validJson['name'] = 123;

      expect(() => MemberProfile.fromJson(validJson), throwsFormatException);
    });
  });

  group('MemberProfile 휴대폰 번호 보호 테스트', () {
    // 테스트 17: 휴대폰 번호 누락
    test('17 휴대폰 번호 누락 차단', () {
      validJson.remove('phoneNumber');

      expect(() => MemberProfile.fromJson(validJson), throwsFormatException);
    });

    // 테스트 18: 휴대폰 번호 null
    test('18 휴대폰 번호 null 차단', () {
      validJson['phoneNumber'] = null;

      expect(() => MemberProfile.fromJson(validJson), throwsFormatException);
    });

    // 테스트 19: 휴대폰 번호 빈 문자열
    test('19 휴대폰 번호 빈 문자열 차단', () {
      validJson['phoneNumber'] = '';

      expect(() => MemberProfile.fromJson(validJson), throwsFormatException);
    });

    // 테스트 20: 휴대폰 번호 공백
    test('20 휴대폰 번호 공백 차단', () {
      validJson['phoneNumber'] = '   ';

      expect(() => MemberProfile.fromJson(validJson), throwsFormatException);
    });

    // 테스트 21: 휴대폰 번호 숫자 타입
    test('21 휴대폰 번호 숫자 타입 차단', () {
      validJson['phoneNumber'] = 1000000002;

      expect(() => MemberProfile.fromJson(validJson), throwsFormatException);
    });
  });

  group('MemberProfile 전체 응답 보호 테스트', () {
    // 테스트 22: 빈 JSON 응답
    test('22 빈 JSON 응답 차단', () {
      expect(() => MemberProfile.fromJson({}), throwsFormatException);
    });

    // 테스트 23: 오류 메시지만 있는 JSON 응답
    test('23 오류 메시지만 있는 JSON 응답 차단', () {
      expect(
        () => MemberProfile.fromJson({'message': '회원 정보를 확인할 수 없습니다.'}),
        throwsFormatException,
      );
    });

    // 테스트 24: 원본 JSON 변경으로부터 모델 보호
    test('24 원본 JSON 변경 후에도 모델 정보 유지', () {
      final profile = MemberProfile.fromJson(validJson);

      validJson['memberId'] = 999;
      validJson['name'] = '다른회원';
      validJson['phoneNumber'] = '01099999999';

      expect(profile.memberId, 6);
      expect(profile.name, '테스트손님');
      expect(profile.phoneNumber, '01000000002');
    });
  });
}
