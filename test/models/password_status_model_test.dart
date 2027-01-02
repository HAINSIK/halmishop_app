import 'package:flutter_test/flutter_test.dart';
import 'package:halmishop_app/models/password_status_model.dart';

// ==========================================
// 153-15-6-4-5-7-6-3단계:
// 비밀번호 변경 권장 상태 Model 자동 검증
// ==========================================

// 공통 정상 서버 응답 데이터
Map<String, dynamic> createValidJson() {
  return {
    'passwordChangedAt': '2026-12-20T14:30:25',
    'policyBaseDate': '2026-12-20',
    'usingPolicyStartDate': false,
    'nextRecommendedChangeDate': '2027-01-19',
    'recommendedIntervalDays': 30,
    'remainingDays': 17,
    'status': 'NORMAL',
    'reminderRequired': false,
  };
}

void main() {
  group('PasswordStatus 정상 응답 검증', () {
    // 1. 관리자 30일 변경 권장 정책
    test('관리자 30일 권장 정책을 정상적으로 변환한다', () {
      final result = PasswordStatus.fromJson(createValidJson());

      expect(result.recommendedIntervalDays, 30);
      expect(result.remainingDays, 17);
      expect(result.status, PasswordStatusType.normal);
      expect(result.reminderRequired, isFalse);
      expect(result.usingPolicyStartDate, isFalse);
      expect(result.hasPasswordChangeHistory, isTrue);
      expect(result.isNormal, isTrue);
      expect(result.isKnownStatus, isTrue);

      expect(result.policyBaseDate, DateTime.utc(2026, 12, 20));

      expect(result.nextRecommendedChangeDate, DateTime.utc(2027, 1, 19));
    });

    // 2. 고객 90일 변경 권장 정책
    test('고객 90일 권장 정책을 정상적으로 변환한다', () {
      final json = createValidJson();

      json['recommendedIntervalDays'] = 90;
      json['nextRecommendedChangeDate'] = '2027-03-20';
      json['remainingDays'] = 77;

      final result = PasswordStatus.fromJson(json);

      expect(result.recommendedIntervalDays, 90);
      expect(result.remainingDays, 77);

      expect(result.nextRecommendedChangeDate, DateTime.utc(2027, 3, 20));
    });

    // 3. 서버 정책 변경 대응
    test('변경 권장 주기를 Flutter에서 고정하지 않는다', () {
      final json = createValidJson();

      json['recommendedIntervalDays'] = 60;
      json['nextRecommendedChangeDate'] = '2027-02-18';
      json['remainingDays'] = 47;

      final result = PasswordStatus.fromJson(json);

      expect(result.recommendedIntervalDays, 60);
      expect(result.remainingDays, 47);
    });

    // 4. 기존 회원의 비밀번호 변경 이력 없음
    test('비밀번호 변경 이력이 없는 기존 회원을 처리한다', () {
      final json = createValidJson();

      json['passwordChangedAt'] = null;
      json['usingPolicyStartDate'] = true;

      final result = PasswordStatus.fromJson(json);

      expect(result.passwordChangedAt, isNull);
      expect(result.hasPasswordChangeHistory, isFalse);
      expect(result.usingPolicyStartDate, isTrue);
    });

    // 5. 서버 한국시간 원본 보존
    test('서버에서 전달한 한국시간을 임의로 변환하지 않는다', () {
      final result = PasswordStatus.fromJson(createValidJson());

      final changedAt = result.passwordChangedAt!;

      expect(changedAt.year, 2026);
      expect(changedAt.month, 12);
      expect(changedAt.day, 20);
      expect(changedAt.hour, 14);
      expect(changedAt.minute, 30);
      expect(changedAt.second, 25);
    });

    // 6. 자정 경계 날짜 보호
    test('한국시간 자정 직전 날짜를 그대로 유지한다', () {
      final json = createValidJson();

      json['passwordChangedAt'] = '2026-12-20T23:59:59';

      final result = PasswordStatus.fromJson(json);

      expect(result.passwordChangedAt!.day, 20);
      expect(result.passwordChangedAt!.hour, 23);
      expect(result.passwordChangedAt!.minute, 59);
      expect(result.passwordChangedAt!.second, 59);
    });

    // 7. 밀리초 처리
    test('서버 변경 시각의 밀리초를 정상적으로 처리한다', () {
      final json = createValidJson();

      json['passwordChangedAt'] = '2026-12-20T14:30:25.123';

      final result = PasswordStatus.fromJson(json);

      expect(result.passwordChangedAt!.millisecond, 123);

      expect(result.passwordChangedAt!.microsecond, 0);
    });

    // 8. 마이크로초 처리
    test('서버 변경 시각의 마이크로초를 정상적으로 처리한다', () {
      final json = createValidJson();

      json['passwordChangedAt'] = '2026-12-20T14:30:25.123456';

      final result = PasswordStatus.fromJson(json);

      expect(result.passwordChangedAt!.millisecond, 123);

      expect(result.passwordChangedAt!.microsecond, 456);
    });

    // 9. Java LocalDateTime 나노초 대응
    test('나노초 응답을 Dart 지원 정밀도로 변환한다', () {
      final json = createValidJson();

      json['passwordChangedAt'] = '2026-12-20T14:30:25.123456789';

      final result = PasswordStatus.fromJson(json);

      expect(result.passwordChangedAt!.millisecond, 123);

      expect(result.passwordChangedAt!.microsecond, 456);
    });

    // 10. 윤년 날짜 처리
    test('정상적인 윤년 날짜를 허용한다', () {
      final json = createValidJson();

      json['passwordChangedAt'] = '2028-02-29T10:30:00';

      json['policyBaseDate'] = '2028-02-29';
      json['nextRecommendedChangeDate'] = '2028-03-30';

      final result = PasswordStatus.fromJson(json);

      expect(result.policyBaseDate, DateTime.utc(2028, 2, 29));

      expect(result.passwordChangedAt!.day, 29);
    });

    // 11. 추가 서버 필드 호환성
    test('서버에 추가 필드가 있어도 정상 처리한다', () {
      final json = createValidJson();

      json['additionalField'] = 'future-extension';

      final result = PasswordStatus.fromJson(json);

      expect(result.isNormal, isTrue);
    });
  });

  group('PasswordStatus 권장 상태 검증', () {
    // 1. 정상
    test('NORMAL 상태를 정상 처리한다', () {
      final result = PasswordStatus.fromJson(createValidJson());

      expect(result.status, PasswordStatusType.normal);
      expect(result.isNormal, isTrue);
      expect(result.isUrgent, isFalse);
      expect(result.isDueToday, isFalse);
      expect(result.isOverdue, isFalse);
      expect(result.reminderRequired, isFalse);
    });

    // 2. 변경 권장
    test('WARNING 상태를 정상 처리한다', () {
      final json = createValidJson();

      json['status'] = 'WARNING';
      json['remainingDays'] = 7;
      json['reminderRequired'] = true;

      final result = PasswordStatus.fromJson(json);

      expect(result.status, PasswordStatusType.warning);
      expect(result.remainingDays, 7);
      expect(result.reminderRequired, isTrue);
      expect(result.isNormal, isFalse);
      expect(result.isKnownStatus, isTrue);
    });

    // 3. 변경 임박
    test('URGENT 상태를 정상 처리한다', () {
      final json = createValidJson();

      json['status'] = 'URGENT';
      json['remainingDays'] = 2;
      json['reminderRequired'] = true;

      final result = PasswordStatus.fromJson(json);

      expect(result.status, PasswordStatusType.urgent);
      expect(result.isUrgent, isTrue);
      expect(result.remainingDays, 2);
      expect(result.reminderRequired, isTrue);
    });

    // 4. 변경 권장일 당일
    test('DUE_TODAY 상태를 정상 처리한다', () {
      final json = createValidJson();

      json['status'] = 'DUE_TODAY';
      json['remainingDays'] = 0;
      json['reminderRequired'] = true;

      final result = PasswordStatus.fromJson(json);

      expect(result.status, PasswordStatusType.dueToday);
      expect(result.isDueToday, isTrue);
      expect(result.remainingDays, 0);
      expect(result.isOverdue, isFalse);
      expect(result.reminderRequired, isTrue);
    });

    // 5. 변경 권장일 초과
    test('OVERDUE 상태 및 음수 남은 일수를 유지한다', () {
      final json = createValidJson();

      json['status'] = 'OVERDUE';
      json['remainingDays'] = -10;
      json['reminderRequired'] = true;

      final result = PasswordStatus.fromJson(json);

      expect(result.status, PasswordStatusType.overdue);
      expect(result.isOverdue, isTrue);
      expect(result.remainingDays, -10);
      expect(result.reminderRequired, isTrue);
    });

    // 6. 알 수 없는 상태
    test('알 수 없는 상태를 NORMAL로 처리하지 않는다', () {
      final json = createValidJson();

      json['status'] = 'UNSUPPORTED_STATUS';

      final result = PasswordStatus.fromJson(json);

      expect(result.status, PasswordStatusType.unknown);
      expect(result.isKnownStatus, isFalse);
      expect(result.isNormal, isFalse);
    });

    // 7. 소문자 상태 임의 변환 금지
    test('소문자 normal을 정상 상태로 처리하지 않는다', () {
      final json = createValidJson();

      json['status'] = 'normal';

      final result = PasswordStatus.fromJson(json);

      expect(result.status, PasswordStatusType.unknown);
      expect(result.isKnownStatus, isFalse);
    });

    // 8. 상태 코드 공백 임의 제거 금지
    test('공백이 포함된 NORMAL을 정상 상태로 처리하지 않는다', () {
      final json = createValidJson();

      json['status'] = ' NORMAL ';

      final result = PasswordStatus.fromJson(json);

      expect(result.status, PasswordStatusType.unknown);
      expect(result.isKnownStatus, isFalse);
    });
  });

  group('PasswordStatus 필수 필드 검증', () {
    // 필수 응답 필드 8개 각각 누락 검증
    const requiredFields = [
      'passwordChangedAt',
      'policyBaseDate',
      'usingPolicyStartDate',
      'nextRecommendedChangeDate',
      'recommendedIntervalDays',
      'remainingDays',
      'status',
      'reminderRequired',
    ];

    for (final field in requiredFields) {
      test('$field 필드 누락 시 FormatException 발생', () {
        final json = createValidJson();

        json.remove(field);

        expect(() => PasswordStatus.fromJson(json), throwsFormatException);
      });
    }

    // passwordChangedAt을 제외한 필수 필드 null 검증
    for (final field in requiredFields.where(
      (field) => field != 'passwordChangedAt',
    )) {
      test('$field 값이 null이면 FormatException 발생', () {
        final json = createValidJson();

        json[field] = null;

        expect(() => PasswordStatus.fromJson(json), throwsFormatException);
      });
    }
  });

  group('PasswordStatus 잘못된 자료형 검증', () {
    final invalidValues = <String, dynamic>{
      'passwordChangedAt': 123,
      'policyBaseDate': 20261220,
      'usingPolicyStartDate': 'false',
      'nextRecommendedChangeDate': true,
      'recommendedIntervalDays': '30',
      'remainingDays': '17',
      'status': 1,
      'reminderRequired': 'false',
    };

    for (final entry in invalidValues.entries) {
      test('${entry.key} 자료형 불일치 시 예외 발생', () {
        final json = createValidJson();

        json[entry.key] = entry.value;

        expect(() => PasswordStatus.fromJson(json), throwsFormatException);
      });
    }

    test('변경 권장 주기가 0일이면 예외 발생', () {
      final json = createValidJson();

      json['recommendedIntervalDays'] = 0;

      expect(() => PasswordStatus.fromJson(json), throwsFormatException);
    });

    test('변경 권장 주기가 음수이면 예외 발생', () {
      final json = createValidJson();

      json['recommendedIntervalDays'] = -30;

      expect(() => PasswordStatus.fromJson(json), throwsFormatException);
    });

    test('상태 코드가 빈 문자열이면 예외 발생', () {
      final json = createValidJson();

      json['status'] = '';

      expect(() => PasswordStatus.fromJson(json), throwsFormatException);
    });

    test('상태 코드가 공백뿐이면 예외 발생', () {
      final json = createValidJson();

      json['status'] = '   ';

      expect(() => PasswordStatus.fromJson(json), throwsFormatException);
    });
  });

  group('PasswordStatus 날짜 및 시각 보호', () {
    // 잘못된 날짜 자동 보정 방지
    const invalidDates = [
      '2027-02-29',
      '2026-02-30',
      '2026-04-31',
      '2026-13-01',
      '2026-00-01',
      '2026-12-00',
      '2026-12-32',
      '2026-1-01',
      '2026/12/20',
      '0000-12-20',
      '',
    ];

    for (final field in ['policyBaseDate', 'nextRecommendedChangeDate']) {
      for (final value in invalidDates) {
        test('$field 잘못된 날짜 거부: $value', () {
          final json = createValidJson();

          json[field] = value;

          expect(() => PasswordStatus.fromJson(json), throwsFormatException);
        });
      }
    }

    // 잘못된 변경 시각 자동 보정 방지
    const invalidDateTimes = [
      '2026-02-30T14:30:25',
      '2026-12-20T24:00:00',
      '2026-12-20T14:60:00',
      '2026-12-20T14:30:60',
      '2026-12-20',
      '2026-12-20 14:30:25',
      '2026-12-20T14:30:25Z',
      '2026-12-20T14:30:25+09:00',
      '2026-12-20T14:30:25.1234567890',
      '0000-12-20T14:30:25',
      '',
    ];

    for (final value in invalidDateTimes) {
      test('잘못된 비밀번호 변경 시각 거부: $value', () {
        final json = createValidJson();

        json['passwordChangedAt'] = value;

        expect(() => PasswordStatus.fromJson(json), throwsFormatException);
      });
    }
  });

  group('PasswordStatus 정책 기준일 일관성 검증', () {
    // 1. 변경 이력이 없는데 정책 시작일 미사용
    test('변경 이력 없이 정책 시작일 미사용 시 예외 발생', () {
      final json = createValidJson();

      json['passwordChangedAt'] = null;
      json['usingPolicyStartDate'] = false;

      expect(() => PasswordStatus.fromJson(json), throwsFormatException);
    });

    // 2. 변경 이력이 있는데 정책 시작일 사용
    test('변경 이력이 있는데 정책 시작일 사용 시 예외 발생', () {
      final json = createValidJson();

      json['usingPolicyStartDate'] = true;

      expect(() => PasswordStatus.fromJson(json), throwsFormatException);
    });
  });
}
