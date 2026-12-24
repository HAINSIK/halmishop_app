// ==========================================
// 153-15-5-3-8-2단계:
// 관리자 알림 소리 서비스 자동화 테스트
//
// 모바일 및 일반 Flutter 테스트 환경 보호
// 이벤트 유형별 음성 파일 경로 검증
// 서비스 중단 및 종료 보호
// MP3 assets 로딩 검증
// ==========================================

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
  // 그룹 1: 초기 상태 및 모바일 환경 보호
  // ==========================================

  group('초기 상태 및 모바일 환경 보호', () {
    test('01. 모바일 환경 웹 소리 재생 미지원', () {
      expect(service.isSupported, isFalse);
    });

    test('02. 초기 소리 비활성화 상태', () {
      expect(service.isUnlocked, isFalse);
    });

    test('03. 초기 활성화 진행 상태', () {
      expect(service.isUnlocking, isFalse);
    });

    test('04. 모바일 소리 활성화 요청 차단', () async {
      final result = await service.unlock();

      expect(result, isFalse);
      expect(service.isUnlocked, isFalse);
      expect(service.isUnlocking, isFalse);
    });

    test('05. 모바일 신규 주문 음성 재생 차단', () async {
      final result = await service.play(AdminNotificationEventType.newOrder);

      expect(result, isFalse);
    });

    test('06. 모바일 입금 요청 음성 재생 차단', () async {
      final result = await service.play(
        AdminNotificationEventType.paymentRequest,
      );

      expect(result, isFalse);
    });
  });

  // ==========================================
  // 그룹 2: 이벤트 유형별 음성 파일 경로
  // ==========================================

  group('이벤트 유형별 음성 파일 경로', () {
    test('07. 신규 주문 MP3 경로 확인', () {
      expect(
        AdminNotificationSoundService.newOrderAsset,
        'assets/sounds/admin_new_order.mp3',
      );
    });

    test('08. 입금 요청 MP3 경로 확인', () {
      expect(
        AdminNotificationSoundService.paymentRequestAsset,
        'assets/sounds/admin_payment_request.mp3',
      );
    });

    test('09. 두 이벤트의 음성 파일 분리 확인', () {
      expect(
        AdminNotificationSoundService.newOrderAsset,
        isNot(AdminNotificationSoundService.paymentRequestAsset),
      );
    });
  });

  // ==========================================
  // 그룹 3: 서비스 중단 및 종료 보호
  // ==========================================

  group('서비스 중단 및 종료 보호', () {
    test('10. 반복적인 재생 중단 요청 보호', () {
      expect(() {
        service.stop();
        service.stop();
        service.stop();
      }, returnsNormally);

      expect(service.isUnlocked, isFalse);
      expect(service.isUnlocking, isFalse);
    });

    test('11. 서비스 종료 후 활성화 차단', () async {
      service.dispose();

      final result = await service.unlock();

      expect(result, isFalse);
      expect(service.isUnlocked, isFalse);
    });

    test('12. 서비스 종료 후 신규 주문 재생 차단', () async {
      service.dispose();

      final result = await service.play(AdminNotificationEventType.newOrder);

      expect(result, isFalse);
    });

    test('13. 서비스 종료 후 입금 요청 재생 차단', () async {
      service.dispose();

      final result = await service.play(
        AdminNotificationEventType.paymentRequest,
      );

      expect(result, isFalse);
    });

    test('14. 서비스 중복 종료 보호', () {
      expect(() {
        service.dispose();
        service.dispose();
        service.dispose();
        service.stop();
      }, returnsNormally);
    });

    test('15. 서비스 종료 후 상태 Getter 확인', () {
      service.dispose();

      expect(service.isSupported, isFalse);
      expect(service.isUnlocked, isFalse);
      expect(service.isUnlocking, isFalse);
    });
  });

  // ==========================================
  // 그룹 4: MP3 assets 로딩 검증
  // ==========================================

  group('MP3 assets 로딩 검증', () {
    test('16. 신규 주문 MP3 assets 로딩 확인', () async {
      final data = await rootBundle.load(
        AdminNotificationSoundService.newOrderAsset,
      );

      expect(data.lengthInBytes, greaterThan(0));
    });

    test('17. 입금 요청 MP3 assets 로딩 확인', () async {
      final data = await rootBundle.load(
        AdminNotificationSoundService.paymentRequestAsset,
      );

      expect(data.lengthInBytes, greaterThan(0));
    });
  });
}
