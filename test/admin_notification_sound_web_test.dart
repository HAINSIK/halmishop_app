// ==========================================
// 153-15-5-3-8-4-2단계:
// 관리자 알림 웹 전용 소리 서비스 테스트
//
// Chrome 웹 플랫폼 구현 선택 검증
// 브라우저 초기 활성화 상태 검증
// 활성화 이전 음성 재생 차단
// 서비스 중단 및 종료 보호
// 웹 MP3 assets 로딩 검증
// ==========================================

@TestOn('browser')
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:halmishop_app/models/admin_notification_model.dart';
import 'package:halmishop_app/services/admin_notification_sound_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AdminNotificationSoundService service;

  setUp(() {
    service = AdminNotificationSoundService();
  });

  tearDown(() {
    service.dispose();
  });

  // ==========================================
  // 그룹 1: 웹 플랫폼 및 초기 상태
  // ==========================================

  group('웹 플랫폼 및 초기 상태', () {
    test('01. 웹 테스트 환경 확인', () {
      expect(kIsWeb, isTrue);
    });

    test('02. 웹 소리 재생 지원 확인', () {
      expect(service.isSupported, isTrue);
    });

    test('03. 초기 소리 비활성화 상태', () {
      expect(service.isUnlocked, isFalse);
    });

    test('04. 초기 활성화 진행 상태', () {
      expect(service.isUnlocking, isFalse);
    });
  });

  // ==========================================
  // 그룹 2: 활성화 이전 재생 보호
  // ==========================================

  group('활성화 이전 재생 보호', () {
    test('05. 활성화 이전 신규 주문 재생 차단', () async {
      final result = await service.play(AdminNotificationEventType.newOrder);

      expect(result, isFalse);
      expect(service.isUnlocked, isFalse);
    });

    test('06. 활성화 이전 입금 요청 재생 차단', () async {
      final result = await service.play(
        AdminNotificationEventType.paymentRequest,
      );

      expect(result, isFalse);
      expect(service.isUnlocked, isFalse);
    });

    test('07. 반복 재생 요청 차단', () async {
      for (int i = 0; i < 3; i++) {
        expect(
          await service.play(AdminNotificationEventType.newOrder),
          isFalse,
        );

        expect(
          await service.play(AdminNotificationEventType.paymentRequest),
          isFalse,
        );
      }

      expect(service.isUnlocked, isFalse);
      expect(service.isUnlocking, isFalse);
    });
  });

  // ==========================================
  // 그룹 3: 웹 소리 중단 및 종료 보호
  // ==========================================

  group('웹 소리 중단 및 종료 보호', () {
    test('08. 반복적인 재생 중단 보호', () {
      expect(() {
        service.stop();
        service.stop();
        service.stop();
      }, returnsNormally);

      expect(service.isSupported, isTrue);
      expect(service.isUnlocked, isFalse);
      expect(service.isUnlocking, isFalse);
    });

    test('09. 서비스 종료 후 웹 지원 상태 확인', () {
      service.dispose();

      expect(service.isSupported, isFalse);
    });

    test('10. 서비스 종료 후 활성화 상태 확인', () {
      service.dispose();

      expect(service.isUnlocked, isFalse);
      expect(service.isUnlocking, isFalse);
    });

    test('11. 서비스 종료 후 활성화 요청 차단', () async {
      service.dispose();

      expect(await service.unlock(), isFalse);
    });

    test('12. 서비스 종료 후 신규 주문 재생 차단', () async {
      service.dispose();

      expect(await service.play(AdminNotificationEventType.newOrder), isFalse);
    });

    test('13. 서비스 종료 후 입금 요청 재생 차단', () async {
      service.dispose();

      expect(
        await service.play(AdminNotificationEventType.paymentRequest),
        isFalse,
      );
    });

    test('14. 서비스 중복 종료 및 중단 보호', () {
      expect(() {
        service.dispose();
        service.dispose();
        service.stop();
        service.dispose();
      }, returnsNormally);
    });

    test('15. 서비스 종료 후 신규 인스턴스 독립성', () {
      service.dispose();

      final newService = AdminNotificationSoundService();

      try {
        expect(service.isSupported, isFalse);
        expect(newService.isSupported, isTrue);
        expect(newService.isUnlocked, isFalse);
        expect(newService.isUnlocking, isFalse);
      } finally {
        newService.dispose();
      }
    });
  });

  // ==========================================
  // 그룹 4: 웹 MP3 assets 로딩
  // ==========================================

  group('웹 MP3 assets 로딩 검증', () {
    test('16. 웹 신규 주문 MP3 로딩 확인', () async {
      final data = await rootBundle.load(
        AdminNotificationSoundService.newOrderAsset,
      );

      expect(data.lengthInBytes, greaterThan(0));
    });

    test('17. 웹 입금 요청 MP3 로딩 확인', () async {
      final data = await rootBundle.load(
        AdminNotificationSoundService.paymentRequestAsset,
      );

      expect(data.lengthInBytes, greaterThan(0));
    });

    test('18. 웹 음성 파일 경로 분리 확인', () {
      expect(
        AdminNotificationSoundService.newOrderAsset,
        isNot(AdminNotificationSoundService.paymentRequestAsset),
      );
    });
  });
}
