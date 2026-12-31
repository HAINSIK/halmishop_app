import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:halmishop_app/notification_service.dart';

// ==========================================
// 153-15-5-6-5-10-4-6-5-6-10-4-2단계:
// Android 관리자 FCM 알림 유형 및 세션 보호 테스트
//
// 관리자 알림과 고객용 알림 분리
// 기존 공지사항 이동 유지
// 로그아웃 진행 중 관리자 이동 차단
// 인증정보 복구 대기 중 이동 차단
// 이전 알림 이동 요청 초기화
// Android 이외 플랫폼 기존 동작 유지
//
// Firebase 초기화 및 실제 서버 통신 없음
// ==========================================

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // 테스트 간 알림 이동 및 로그아웃 상태 초기화
  void resetNotificationState() {
    NotificationService.finishFcmLogout();

    NotificationService.setFcmLogoutRecoveryPending(false);

    NotificationService.clearPreviousFcmLogoutSession();

    NotificationService.pendingOpenOrderTab = false;
    NotificationService.pendingAdminOrderNavigation = false;
    NotificationService.pendingNoticeId = null;

    NotificationService.onNotificationTap = null;
    NotificationService.onAdminOrderNotificationTap = null;
    NotificationService.onNoticeTap = null;
  }

  // 관리자 전용 이동 요청 확인
  void expectAdminNavigation() {
    expect(NotificationService.pendingAdminOrderNavigation, isTrue);

    expect(NotificationService.pendingOpenOrderTab, isFalse);

    expect(NotificationService.pendingNoticeId, isNull);
  }

  // 기존 일반 주문내역 이동 요청 확인
  void expectNormalOrderNavigation() {
    expect(NotificationService.pendingAdminOrderNavigation, isFalse);

    expect(NotificationService.pendingOpenOrderTab, isTrue);

    expect(NotificationService.pendingNoticeId, isNull);
  }

  // 모든 알림 이동 요청이 차단되었는지 확인
  void expectNoNavigation() {
    expect(NotificationService.pendingAdminOrderNavigation, isFalse);

    expect(NotificationService.pendingOpenOrderTab, isFalse);

    expect(NotificationService.pendingNoticeId, isNull);
  }

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;

    resetNotificationState();
  });

  tearDown(() {
    resetNotificationState();

    debugDefaultTargetPlatformOverride = null;
  });

  group('NotificationService 관리자 FCM 이동 보호', () {
    test('01 Android 신규 주문 관리자 알림 구분', () {
      NotificationService.handleNotificationData({
        'type': 'NEW_ORDER',
        'targetId': '221',
      });

      expectAdminNavigation();
    });

    test('02 Android 입금확인 요청 관리자 알림 구분', () {
      NotificationService.handleNotificationData({
        'type': 'PAYMENT_REQUEST',
        'targetId': '221',
      });

      expectAdminNavigation();
    });

    test('03 관리자 알림과 일반 주문내역 이동 분리', () {
      NotificationService.pendingOpenOrderTab = true;

      NotificationService.handleNotificationData({
        'type': 'NEW_ORDER',
        'targetId': '221',
      });

      expectAdminNavigation();
    });

    test('04 알림 유형 대소문자 및 공백 처리', () {
      NotificationService.handleNotificationData({
        'type': '  new_order  ',
        'targetId': '221',
      });

      expectAdminNavigation();

      NotificationService.handleNotificationData({
        'type': '  payment_request  ',
        'targetId': '221',
      });

      expectAdminNavigation();
    });

    test('05 기존 고객용 입금확인 알림 이동 유지', () {
      NotificationService.handleNotificationData({
        'type': 'PAYMENT_CONFIRMED',
        'targetId': '221',
      });

      expectNormalOrderNavigation();
    });

    test('06 기존 배송 관련 일반 알림 이동 유지', () {
      NotificationService.handleNotificationData({
        'type': 'SHIPPING',
        'targetId': '221',
      });

      expectNormalOrderNavigation();
    });

    test('07 공지사항 ID 처리 유지', () {
      NotificationService.handleNotificationData({
        'type': 'NOTICE',
        'targetId': '15',
      });

      expect(NotificationService.pendingNoticeId, 15);

      expect(NotificationService.pendingOpenOrderTab, isFalse);

      expect(NotificationService.pendingAdminOrderNavigation, isFalse);
    });

    test('08 잘못된 공지사항 ID 기존 처리 유지', () {
      final invalidIds = <dynamic>[null, '', 'invalid', '0', '-1'];

      for (final invalidId in invalidIds) {
        NotificationService.handleNotificationData({
          'type': 'NOTICE',
          'targetId': invalidId,
        });

        expectNormalOrderNavigation();
      }
    });

    test('09 이전 알림 이동 플래그 초기화', () {
      NotificationService.handleNotificationData({
        'type': 'NOTICE',
        'targetId': '15',
      });

      expect(NotificationService.pendingNoticeId, 15);

      NotificationService.handleNotificationData({
        'type': 'NEW_ORDER',
        'targetId': '221',
      });

      expectAdminNavigation();

      NotificationService.handleNotificationData({
        'type': 'PAYMENT_CONFIRMED',
        'targetId': '221',
      });

      expectNormalOrderNavigation();

      NotificationService.handleNotificationData({
        'type': 'NOTICE',
        'targetId': '16',
      });

      expect(NotificationService.pendingNoticeId, 16);

      expect(NotificationService.pendingOpenOrderTab, isFalse);

      expect(NotificationService.pendingAdminOrderNavigation, isFalse);
    });

    test('10 로그아웃 진행 중 관리자 이동 차단', () {
      expect(NotificationService.beginFcmLogout(), isTrue);

      expect(NotificationService.isFcmLogoutInProgress, isTrue);

      for (final type in ['NEW_ORDER', 'PAYMENT_REQUEST']) {
        NotificationService.handleNotificationData({
          'type': type,
          'targetId': '221',
        });

        expectNoNavigation();
      }
    });

    test('11 인증정보 복구 대기 중 관리자 이동 차단', () {
      NotificationService.setFcmLogoutRecoveryPending(true);

      expect(NotificationService.isFcmLogoutRecoveryPending, isTrue);

      for (final type in ['NEW_ORDER', 'PAYMENT_REQUEST']) {
        NotificationService.handleNotificationData({
          'type': type,
          'targetId': '221',
        });

        expectNoNavigation();
      }
    });

    test('12 로그아웃 시작 시 기존 관리자 요청 제거', () {
      NotificationService.handleNotificationData({
        'type': 'NEW_ORDER',
        'targetId': '221',
      });

      expectAdminNavigation();

      expect(NotificationService.beginFcmLogout(), isTrue);

      expectNoNavigation();
    });

    test('13 복구 대기 진입 시 기존 관리자 요청 제거', () {
      NotificationService.handleNotificationData({
        'type': 'PAYMENT_REQUEST',
        'targetId': '221',
      });

      expectAdminNavigation();

      NotificationService.setFcmLogoutRecoveryPending(true);

      expectNoNavigation();
    });

    test('14 iOS 기존 주문내역 알림 처리 유지', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;

      for (final type in [
        'NEW_ORDER',
        'PAYMENT_REQUEST',
        'PAYMENT_CONFIRMED',
        'SHIPPING',
      ]) {
        NotificationService.handleNotificationData({
          'type': type,
          'targetId': '221',
        });

        expectNormalOrderNavigation();
      }
    });

    test('15 로그아웃 잠금 해제 후 신규 요청 처리', () {
      expect(NotificationService.beginFcmLogout(), isTrue);

      NotificationService.handleNotificationData({
        'type': 'NEW_ORDER',
        'targetId': '221',
      });

      expectNoNavigation();

      NotificationService.finishFcmLogout();

      expect(NotificationService.isFcmLogoutInProgress, isFalse);

      // 잠금 해제만으로 이전 알림이 복원되면 안 됨
      expectNoNavigation();

      // 새로운 알림 요청은 정상적으로 구분
      NotificationService.handleNotificationData({
        'type': 'NEW_ORDER',
        'targetId': '222',
      });

      expectAdminNavigation();
    });

    test('16 복구 대기 해제 후 신규 요청 처리', () {
      NotificationService.setFcmLogoutRecoveryPending(true);

      NotificationService.handleNotificationData({
        'type': 'PAYMENT_REQUEST',
        'targetId': '221',
      });

      expectNoNavigation();

      NotificationService.setFcmLogoutRecoveryPending(false);

      expect(NotificationService.isFcmLogoutRecoveryPending, isFalse);

      expectNoNavigation();

      NotificationService.handleNotificationData({
        'type': 'PAYMENT_REQUEST',
        'targetId': '222',
      });

      expectAdminNavigation();
    });

    test('17 중복 로그아웃 시작 차단', () {
      expect(NotificationService.beginFcmLogout(), isTrue);

      expect(NotificationService.beginFcmLogout(), isFalse);

      expect(NotificationService.isFcmLogoutInProgress, isTrue);

      NotificationService.handleNotificationData({
        'type': 'NEW_ORDER',
        'targetId': '221',
      });

      expectNoNavigation();
    });

    test('18 알림 데이터가 없는 경우 기존 처리 유지', () {
      NotificationService.handleNotificationData({
        'type': 'NEW_ORDER',
        'targetId': '221',
      });

      expectAdminNavigation();

      NotificationService.handleNotificationData({});

      expectNormalOrderNavigation();
    });

    test('19 로그아웃 및 복구 대기 잠금 독립 보호', () {
      NotificationService.beginFcmLogout();

      NotificationService.setFcmLogoutRecoveryPending(true);

      NotificationService.finishFcmLogout();

      expect(NotificationService.isFcmLogoutInProgress, isFalse);

      expect(NotificationService.isFcmLogoutRecoveryPending, isTrue);

      NotificationService.handleNotificationData({
        'type': 'NEW_ORDER',
        'targetId': '221',
      });

      expectNoNavigation();

      NotificationService.setFcmLogoutRecoveryPending(false);

      NotificationService.handleNotificationData({
        'type': 'NEW_ORDER',
        'targetId': '222',
      });

      expectAdminNavigation();
    });

    test('20 테스트 간 플랫폼 및 알림 상태 초기화 확인', () {
      expect(defaultTargetPlatform, TargetPlatform.android);

      expect(NotificationService.isFcmLogoutInProgress, isFalse);

      expect(NotificationService.isFcmLogoutRecoveryPending, isFalse);

      expectNoNavigation();

      expect(NotificationService.onNotificationTap, isNull);

      expect(NotificationService.onAdminOrderNotificationTap, isNull);

      expect(NotificationService.onNoticeTap, isNull);
    });
  });
}
