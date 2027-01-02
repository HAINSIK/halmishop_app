import 'dart:convert';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;

import 'package:flutter/foundation.dart';

import 'services/api_config.dart';
import 'services/auth_service.dart';

class NotificationService {
  static final FirebaseMessaging _messaging = FirebaseMessaging.instance;

  // 5-7-4-7-3-3단계:
  // FCM 등록·해제·삭제 작업 순차 실행
  static Future<void> _pendingFcmOperation = Future<void>.value();

  // 5-7-4-7-3-6-2-3-2-1단계:
  // 로그아웃 대상 회원의 FCM 재등록 차단
  static String? _blockedFcmMemberId;
  static String? _blockedFcmJwtToken;

  // 이전 세션에서 시작된 FCM 등록 요청 무효화
  static int _fcmSessionVersion = 0;

  // 5-7-4-7-3-6-2-4-2-1단계:
  // 정상 활성화된 FCM 로그인 세션 정보 보관
  static String? _activeFcmMemberId;
  static String? _activeFcmJwtToken;

  // 5-7-4-7-3-6-2-4-2-4-2단계:
  // 로그아웃 중단 시 복구할 기존 활성 FCM 세션 정보
  static String? _logoutPreviousFcmMemberId;
  static String? _logoutPreviousFcmJwtToken;

  // 5-7-4-7-3-6-2-4-3-2단계:
  // FCM 자동 토큰 갱신 리스너 중복 등록 방지
  static bool _isFcmTokenRefreshListenerRegistered = false;
  // 5-7-4-7-3-6-2-3-5-2-1단계:
  // 로그아웃 전체 진행 구간의 FCM 등록 및 세션 활성화 보호
  static bool _isFcmLogoutInProgress = false;
  // 5-7-4-7-3-6-2-3-5-5-2단계:
  // 로그아웃 인증정보 복구 대기 중 FCM 재등록 보호
  static bool _isFcmLogoutRecoveryPending = false;

  // 5-7-4-7-3-6-2-3-5-5-3단계:
  // FCM 인증정보 복구 대기 상태 확인
  static bool get isFcmLogoutRecoveryPending => _isFcmLogoutRecoveryPending;

  // 인증정보 복구 대기 상태 변경
  static void setFcmLogoutRecoveryPending(bool pending) {
    if (kIsWeb) {
      return;
    }

    // 동일 상태 중복 변경 방지
    if (_isFcmLogoutRecoveryPending == pending) {
      return;
    }

    _isFcmLogoutRecoveryPending = pending;

    // 복구 상태 변경 이전의 FCM 등록 요청 무효화
    _fcmSessionVersion++;

    if (pending) {
      // 153-15-5-6-5-10-4-6-5-6-8-5-8-2단계:
      // 인증정보 복구 대기 진입 시 관리자 초기 알림 요청 제거
      pendingAdminOrderNavigation = false;

      debugPrint('🔒 FCM 인증정보 복구 대기 잠금 활성화');
    } else {
      debugPrint('🔓 FCM 인증정보 복구 대기 잠금 해제');
    }
  }

  // 5-7-4-7-3-6-2-3-5-2-2단계:
  // FCM 로그아웃 진행 상태 확인
  static bool get isFcmLogoutInProgress => _isFcmLogoutInProgress;

  // 로그아웃 시작 및 이전 FCM 등록 요청 무효화
  static bool beginFcmLogout() {
    if (kIsWeb) {
      return true;
    }

    // 중복 FCM 로그아웃 시작 차단
    if (_isFcmLogoutInProgress) {
      return false;
    }

    _isFcmLogoutInProgress = true;

    // 153-15-5-6-5-10-4-6-5-6-8-5-7-2단계:
    // FCM 로그아웃 시작 시 관리자 초기 알림 이동 요청 제거
    pendingAdminOrderNavigation = false;

    // 이전 세션에서 시작된 FCM 등록 요청 무효화
    _fcmSessionVersion++;

    // 5-7-4-7-3-6-2-4-2-4-3단계:
    // 로그아웃 중단 시 복구할 기존 활성 세션 보관
    _logoutPreviousFcmMemberId = _activeFcmMemberId;
    _logoutPreviousFcmJwtToken = _activeFcmJwtToken;

    // 5-7-4-7-3-6-2-4-2-3단계:
    // 로그아웃 시작 시 자동 토큰 갱신 대상 세션 초기화
    _activeFcmMemberId = null;
    _activeFcmJwtToken = null;

    debugPrint('🔒 FCM 로그아웃 진행 잠금 활성화');

    return true;
  }

  // 로그아웃 처리 종료 후 진행 잠금 해제
  static void finishFcmLogout() {
    if (kIsWeb || !_isFcmLogoutInProgress) {
      return;
    }

    _fcmSessionVersion++;

    _isFcmLogoutInProgress = false;

    debugPrint('🔓 FCM 로그아웃 진행 잠금 해제');
  }

  // 5-7-4-7-3-6-2-4-2-4-4단계:
  // 로그아웃 및 실패 복구 처리 종료 후 임시 세션 정보 초기화
  static void clearPreviousFcmLogoutSession() {
    _logoutPreviousFcmMemberId = null;
    _logoutPreviousFcmJwtToken = null;
  }

  static Future<T> _queueFcmOperation<T>(Future<T> Function() operation) {
    final operationTask = _pendingFcmOperation.then<T>((_) => operation());

    _pendingFcmOperation = operationTask.then<void>(
      (_) {},
      onError: (Object error, StackTrace stackTrace) {
        debugPrint('⚠️ FCM 작업 오류: ${error.runtimeType}');
      },
    );

    return operationTask;
  }

  // FCM 작업 대상 회원 및 JWT 일치 확인
  static Future<bool> _isFcmSessionCurrent({
    required String expectedMemberId,
    required String expectedToken,
  }) async {
    final currentToken = await AuthService.captureOrderToken(
      expectedMemberId: expectedMemberId,
    );

    return currentToken != null && currentToken == expectedToken;
  }

  // 150-9-10-12: 푸시 알림 클릭으로 주문내역 이동 요청 여부
  static bool pendingOpenOrderTab = false;

  // 153-15-5-6-5-10-4-6-5-6-8-5-2단계:
  // Android 관리자 초기 알림 주문내역 이동 요청 별도 관리
  static bool pendingAdminOrderNavigation = false;

  // 151-22단계: 공지사항 알림 클릭 시 이동할 공지사항 ID
  static int? pendingNoticeId;

  // 151-22단계: 공지사항 알림 클릭 시 실행할 콜백
  static void Function(int noticeId)? onNoticeTap;

  // 150-9-10-20: 로컬 알림 클릭 시 메인 화면에 전달할 콜백
  static VoidCallback? onNotificationTap;

  // 153-15-5-6-5-10-4-6-5-6-8-1단계:
  // Android 관리자 주문 관련 로컬 알림 클릭 전용 콜백
  static VoidCallback? onAdminOrderNotificationTap;

  // 150-9-5-11: 젊은할미 전용 Android 알림 채널
  static final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();

  static const AndroidNotificationChannel _highImportanceChannel =
      AndroidNotificationChannel(
        'halmishop_high_importance',
        '젊은할미 주문·배송 알림',
        description: '주문, 입금확인, 배송 및 관리자 알림',
        importance: Importance.high,
        playSound: true,
        enableVibration: true,
      );

  // 151-23단계: FCM 알림 종류에 따라 이동 대상 저장
  // 153-15-5-6-5-10-4-6-5-6-8-5-3단계:
  // Android 관리자 주문 알림 및 기존 고객용 알림 이동 분리
  static void handleNotificationData(Map<String, dynamic> data) {
    final type = data['type']?.toString().trim().toUpperCase();

    final noticeId = int.tryParse(data['targetId']?.toString() ?? '');

    // 이전 알림 이동 요청 초기화
    pendingOpenOrderTab = false;
    pendingAdminOrderNavigation = false;
    pendingNoticeId = null;

    // Android 관리자 주문 관련 알림 확인
    final isAdminOrderNotification =
        !kIsWeb &&
        defaultTargetPlatform == TargetPlatform.android &&
        (type == 'NEW_ORDER' || type == 'PAYMENT_REQUEST');

    if (isAdminOrderNotification) {
      // 153-15-5-6-5-10-4-6-5-6-8-5-7-3단계:
      // 로그아웃 진행 및 복구 대기 중 관리자 알림 이동 차단
      if (_isFcmLogoutInProgress || isFcmLogoutRecoveryPending) {
        pendingAdminOrderNavigation = false;

        debugPrint('⚠️ 로그아웃 진행 또는 복구 대기 중 관리자 알림 이동 차단');

        return;
      }

      // 관리자 전용 주문내역 이동 요청 저장
      pendingAdminOrderNavigation = true;

      debugPrint('📦 관리자 전용 주문내역 알림 이동 요청');

      return;
    }

    if (type == 'NOTICE' && noticeId != null && noticeId > 0) {
      // 기존 공지사항 알림 처리
      pendingNoticeId = noticeId;

      debugPrint('📢 공지사항 알림 이동 요청: $noticeId');
    } else {
      // 기존 고객용 주문·배송 알림 및 기타 알림
      pendingOpenOrderTab = true;

      debugPrint('📦 주문내역 알림 이동 요청');
    }
  }

  // ==========================================
  // 153-15-6-4-5-7-6-10-1단계:
  // FCM 공통 등록 조건 자동 테스트 접근
  //
  // 실제 Firebase 호출 없음
  // 실제 서버 요청 없음
  // FCM 세션 상태 변경 없음
  // ==========================================

  @visibleForTesting
  static bool isFcmRegistrationAllowedForTesting({
    required String expectedMemberId,
    required String expectedToken,
  }) {
    return _isFcmRegistrationAllowed(
      expectedMemberId: expectedMemberId,
      expectedToken: expectedToken,
      expectedSessionVersion: _fcmSessionVersion,
    );
  }

  // 5-7-4-7-3-6-2-3-2-2단계:
  // 로그아웃 차단 상태 및 FCM 세션 버전 확인
  static bool _isFcmRegistrationAllowed({
    required String expectedMemberId,
    required String expectedToken,
    required int expectedSessionVersion,
  }) {
    // ==========================================
    // 153-15-6-4-5-7-5-6-1단계:
    // 비밀번호 변경 이후 FCM 재등록 차단
    //
    // 비밀번호 변경 성공
    // JWT 인증 만료
    // 비밀번호 변경 결과 확인 불가
    //
    // 재로그인이 필요한 기존 세션만 차단
    // 다른 회원 및 새로운 JWT 보호
    // ==========================================

    if (AuthService().requiresPasswordReLogin(
      expectedMemberId: expectedMemberId,
      expectedToken: expectedToken,
    )) {
      return false;
    }
    // 5-7-4-7-3-6-2-3-5-5-4-1단계:
    // 로그아웃 진행 및 인증정보 복구 대기 중 FCM 등록 차단
    if (_isFcmLogoutInProgress || _isFcmLogoutRecoveryPending) {
      return false;
    }

    // 이전 세션에서 시작된 등록 요청 차단
    if (_fcmSessionVersion != expectedSessionVersion) {
      return false;
    }

    // 로그아웃 대상 회원의 등록 요청 차단
    if (_blockedFcmMemberId == expectedMemberId &&
        _blockedFcmJwtToken == expectedToken) {
      return false;
    }

    return true;
  }

  // 인증정보 및 FCM 등록 가능 여부 통합 검증
  static Future<bool> _canRegisterFcmToken({
    required String expectedMemberId,
    required String expectedToken,
    required int expectedSessionVersion,
  }) async {
    // 비동기 인증정보 확인 전 등록 가능 여부 검증
    if (!_isFcmRegistrationAllowed(
      expectedMemberId: expectedMemberId,
      expectedToken: expectedToken,
      expectedSessionVersion: expectedSessionVersion,
    )) {
      return false;
    }

    final isSessionCurrent = await _isFcmSessionCurrent(
      expectedMemberId: expectedMemberId,
      expectedToken: expectedToken,
    );

    if (!isSessionCurrent) {
      return false;
    }

    // 인증정보 확인 중 로그아웃이 시작되었는지 재검증
    return _isFcmRegistrationAllowed(
      expectedMemberId: expectedMemberId,
      expectedToken: expectedToken,
      expectedSessionVersion: expectedSessionVersion,
    );
  }

  // 5-7-4-7-3-6-2-3-5-5-6-3단계:
  // 로그아웃 중단 후 기존 로그인 회원의 FCM 등록 복구
  static Future<void> restoreFcmAfterFailedLogout({
    String? expectedMemberId,
    String? expectedToken,
    required bool Function() isCartSessionCurrent,
  }) async {
    if (kIsWeb) {
      return;
    }

    // 5-7-4-7-3-6-2-4-3-3단계:
    // 로그아웃 초기 중단 시 기존 활성 FCM 세션 사용
    if (expectedMemberId == null && expectedToken == null) {
      expectedMemberId = _logoutPreviousFcmMemberId;
      expectedToken = _logoutPreviousFcmJwtToken;
    }

    // 복구 대상 인증정보가 불완전한 경우 복구 금지
    if (expectedMemberId == null ||
        expectedMemberId.isEmpty ||
        expectedToken == null ||
        expectedToken.isEmpty) {
      return;
    }

    try {
      // 로그아웃 진행 및 인증정보 복구 대기 중에는 복구 금지
      if (_isFcmLogoutInProgress ||
          _isFcmLogoutRecoveryPending ||
          !isCartSessionCurrent()) {
        return;
      }

      // 5-7-4-7-3-6-2-4-2-4-4단계:
      // 로그아웃 시작 전 활성 세션 또는 FCM 연결 해제 대상 확인
      final matchesPreviousSession =
          _logoutPreviousFcmMemberId == expectedMemberId &&
          _logoutPreviousFcmJwtToken == expectedToken;

      final matchesBlockedSession =
          _blockedFcmMemberId == expectedMemberId &&
          _blockedFcmJwtToken == expectedToken;

      if (!matchesPreviousSession && !matchesBlockedSession) {
        return;
      }

      // 다른 회원의 FCM 등록 차단 정보 보호
      if ((_blockedFcmMemberId != null || _blockedFcmJwtToken != null) &&
          !matchesBlockedSession) {
        return;
      }

      // 비동기 인증정보 확인 전 세션 버전 확보
      final sessionVersion = _fcmSessionVersion;

      final isSessionCurrent = await _isFcmSessionCurrent(
        expectedMemberId: expectedMemberId,
        expectedToken: expectedToken,
      );

      // 5-7-4-7-3-6-2-4-2-4-4단계:
      // 비동기 인증정보 확인 이후 복구 대상 세션 재확인
      final stillMatchesPreviousSession =
          _logoutPreviousFcmMemberId == expectedMemberId &&
          _logoutPreviousFcmJwtToken == expectedToken;

      final stillMatchesBlockedSession =
          _blockedFcmMemberId == expectedMemberId &&
          _blockedFcmJwtToken == expectedToken;

      // 인증정보 확인 중 회원 변경 및 로그아웃 재시작 보호
      if (!isSessionCurrent ||
          !isCartSessionCurrent() ||
          _isFcmLogoutInProgress ||
          _isFcmLogoutRecoveryPending ||
          _fcmSessionVersion != sessionVersion ||
          (!stillMatchesPreviousSession && !stillMatchesBlockedSession) ||
          ((_blockedFcmMemberId != null || _blockedFcmJwtToken != null) &&
              !stillMatchesBlockedSession)) {
        debugPrint('⚠️ 로그아웃 실패 후 FCM 복구 조건 불충족');
        return;
      }
      // 이전 FCM 등록 요청 무효화
      _fcmSessionVersion++;

      // 현재 회원의 FCM 등록 차단 해제
      _blockedFcmMemberId = null;
      _blockedFcmJwtToken = null;

      // 5-7-4-7-3-6-2-4-2-4-1단계:
      // 로그아웃 실패 후 기존 회원의 활성 FCM 세션 복구
      _activeFcmMemberId = expectedMemberId;
      _activeFcmJwtToken = expectedToken;

      debugPrint('🔄 로그아웃 실패 후 기존 회원 FCM 등록 복구 시도');

      // 기존 회원 및 JWT로 FCM 토큰 재등록
      await registerToken(
        expectedMemberId: expectedMemberId,
        expectedToken: expectedToken,
      );
    } catch (error) {
      debugPrint('⚠️ 로그아웃 실패 후 FCM 복구 오류: ${error.runtimeType}');
    }
  }

  // 5-7-4-7-3-6-2-3-5-5-4-10-1단계:
  // 정상 인증 세션의 FCM 복구 상태 정리 및 활성화 통합
  static Future<bool> activateAuthenticatedFcmSession({
    required String expectedMemberId,
    required String expectedToken,
  }) async {
    if (kIsWeb) {
      return true;
    }

    // 로그아웃 진행 중에는 새로운 FCM 세션 활성화 금지
    if (_isFcmLogoutInProgress) {
      return false;
    }

    // 인증정보 확인 전 FCM 세션 버전 확보
    final sessionVersion = _fcmSessionVersion;

    // 현재 로그인 회원 및 JWT 일치 여부 확인
    final isSessionCurrent = await _isFcmSessionCurrent(
      expectedMemberId: expectedMemberId,
      expectedToken: expectedToken,
    );

    if (!isSessionCurrent) {
      return false;
    }

    // 비동기 인증 확인 중 로그아웃 및 세션 변경 보호
    if (_isFcmLogoutInProgress || _fcmSessionVersion != sessionVersion) {
      debugPrint('⚠️ FCM 통합 세션 활성화 중 세션 변경 감지');
      return false;
    }

    // 아래 상태 변경은 추가 await 없이 연속 처리

    // 이전 FCM 등록 요청 무효화
    _fcmSessionVersion++;

    // 이전 인증정보 복구 대기 잠금 해제
    _isFcmLogoutRecoveryPending = false;

    // 이전 회원별 FCM 등록 차단 정보 초기화
    _blockedFcmMemberId = null;
    _blockedFcmJwtToken = null;

    // 5-7-4-7-3-6-2-4-2-2단계:
    // 정상 인증이 완료된 회원의 FCM 활성 세션 정보 저장
    _activeFcmMemberId = expectedMemberId;
    _activeFcmJwtToken = expectedToken;

    debugPrint('✅ FCM 복구 상태 정리 및 새로운 세션 활성화 완료');

    return true;
  }

  // 5-7-4-7-3-6-2-4-3-2단계:
  // 현재 로그인 회원의 FCM 토큰 자동 갱신
  static void _registerFcmTokenRefreshListener() {
    if (kIsWeb || _isFcmTokenRefreshListenerRegistered) {
      return;
    }

    _messaging.onTokenRefresh.listen(
      (String refreshedToken) async {
        try {
          // 로그아웃 및 인증정보 복구 진행 중 자동 등록 차단
          if (_isFcmLogoutInProgress ||
              _isFcmLogoutRecoveryPending ||
              refreshedToken.isEmpty) {
            return;
          }

          // 현재 활성 FCM 세션 확보
          final memberId = _activeFcmMemberId;
          final jwtToken = _activeFcmJwtToken;

          // 활성 로그인 회원이 없는 경우 자동 등록 생략
          if (memberId == null ||
              memberId.isEmpty ||
              jwtToken == null ||
              jwtToken.isEmpty) {
            return;
          }

          debugPrint('🔄 FCM 토큰 변경 감지: 자동 등록 시도');

          // 기존 회원 검증 및 FCM 공통 대기열 재사용
          await registerToken(
            expectedMemberId: memberId,
            expectedToken: jwtToken,
          );
        } catch (error) {
          debugPrint('⚠️ FCM 자동 토큰 갱신 오류: ${error.runtimeType}');
        }
      },
      onError: (Object error) {
        debugPrint('⚠️ FCM 토큰 갱신 리스너 오류: ${error.runtimeType}');
      },
    );

    _isFcmTokenRefreshListenerRegistered = true;

    debugPrint('✅ FCM 자동 토큰 갱신 리스너 등록 완료');
  }

  // 알림 권한 요청 및 FCM 토큰 확인
  static Future<void> initialize() async {
    // 153-8-11-22-2단계: 웹에서는 FCM 초기화 생략
    if (kIsWeb) {
      debugPrint('웹 환경: FCM 알림 초기화 생략');
      return;
    }

    try {
      // 150-9-7-2: 포그라운드 로컬 알림 초기화
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        const AndroidInitializationSettings androidSettings =
            AndroidInitializationSettings('@mipmap/ic_launcher');

        const InitializationSettings initializationSettings =
            InitializationSettings(android: androidSettings);

        await _localNotifications.initialize(
          initializationSettings,
          // 151-33-2단계: 로컬 알림 클릭 시 주문/공지사항 구분
          onDidReceiveNotificationResponse: (NotificationResponse response) {
            debugPrint('🔔 포그라운드 로컬 알림 클릭 감지');

            Map<String, dynamic> data = {};

            try {
              final payload = response.payload;

              if (payload != null && payload.isNotEmpty) {
                data = Map<String, dynamic>.from(jsonDecode(payload));
              }
            } catch (e) {
              debugPrint('❌ 로컬 알림 데이터 해석 오류: $e');
            }

            // 알림 종류 및 이동 대상 저장
            handleNotificationData(data);

            // 153-15-5-6-5-10-4-6-5-6-8-2단계:
            // Android 관리자 주문 관련 로컬 알림 클릭 분기
            final notificationType = data['type']
                ?.toString()
                .trim()
                .toUpperCase();

            final isAdminOrderNotification =
                !kIsWeb &&
                defaultTargetPlatform == TargetPlatform.android &&
                (notificationType == 'NEW_ORDER' ||
                    notificationType == 'PAYMENT_REQUEST');

            if (isAdminOrderNotification) {
              pendingOpenOrderTab = false;

              // 153-15-5-6-5-10-4-6-5-6-8-5-7-4단계:
              // 관리자 알림 이동 요청이 차단된 경우 콜백 호출 방지
              if (!pendingAdminOrderNavigation) {
                return;
              }

              debugPrint('📦 Android 관리자 전용 로컬 알림 이동 요청');

              final adminCallback = onAdminOrderNotificationTap;

              if (adminCallback != null) {
                adminCallback();
              } else {
                // 153-15-5-6-5-10-4-6-5-6-8-5-7-4단계:
                // 실행 중 콜백 미등록 상태의 관리자 이동 요청 제거
                pendingAdminOrderNavigation = false;

                debugPrint('⚠️ 관리자 전용 로컬 알림 콜백 미등록');
              }

              return;
            }

            // 기존 공지사항 및 고객용 주문·배송 알림 처리 유지
            final noticeId = pendingNoticeId;

            if (noticeId != null) {
              // 공지사항 알림
              if (onNoticeTap != null) {
                onNoticeTap!(noticeId);
              }
            } else {
              // 기존 주문·배송 알림
              if (onNotificationTap != null) {
                onNotificationTap!();
              }
            }
          },
        );

        debugPrint('젊은할미 로컬 알림 초기화 완료');
      }

      // 150-9-5-12: Android HIGH 중요도 알림 채널 생성
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        await _localNotifications
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >()
            ?.createNotificationChannel(_highImportanceChannel);

        debugPrint('젊은할미 HIGH 알림 채널 생성 완료');
      }

      NotificationSettings settings = await _messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );

      debugPrint('알림 권한 상태: ${settings.authorizationStatus}');

      // 150-9-10-14: 앱 종료 상태에서 FCM 알림을 눌러 실행한 경우
      final RemoteMessage? initialMessage = await FirebaseMessaging.instance
          .getInitialMessage();

      debugPrint('🔍 150-9-10-27 초기 FCM 메시지 존재 여부: ${initialMessage != null}');

      // 151-24단계: 앱 종료 상태에서 알림 종류에 따라 이동 대상 저장
      if (initialMessage != null) {
        debugPrint('FCM 알림 클릭 감지 (앱 종료 상태)');
        debugPrint('FCM 알림 데이터: ${initialMessage.data}');

        handleNotificationData(initialMessage.data);
      }

      // 153-15-5-6-5-10-4-6-5-6-8-5-4단계:
      // Android 로컬 알림 클릭으로 종료된 앱을 실행한 경우 처리
      if (initialMessage == null &&
          !kIsWeb &&
          defaultTargetPlatform == TargetPlatform.android) {
        try {
          final launchDetails = await _localNotifications
              .getNotificationAppLaunchDetails();

          if (launchDetails?.didNotificationLaunchApp == true) {
            final payload = launchDetails?.notificationResponse?.payload;

            if (payload != null && payload.isNotEmpty) {
              final decoded = jsonDecode(payload);

              if (decoded is Map<String, dynamic>) {
                debugPrint('🔔 로컬 알림 클릭 감지 (앱 종료 상태)');

                // 기존 공통 알림 종류 판별 및 이동 요청 저장
                handleNotificationData(decoded);
              } else {
                debugPrint('⚠️ 초기 로컬 알림 데이터 형식 불일치');
              }
            } else {
              debugPrint('⚠️ 초기 로컬 알림 payload 없음');
            }
          }
        } catch (error) {
          debugPrint('⚠️ 초기 로컬 알림 처리 실패: ${error.runtimeType}');
        }
      }

      // 150-9-7-3: 앱 실행 중 FCM 메시지 수신
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        FirebaseMessaging.onMessage.listen((RemoteMessage message) async {
          debugPrint('포그라운드 FCM 수신: ${message.notification?.title}');

          final notification = message.notification;

          if (notification == null) {
            return;
          }

          try {
            await _localNotifications.show(
              message.messageId?.hashCode ??
                  DateTime.now().millisecondsSinceEpoch ~/ 1000,
              notification.title,
              notification.body,
              const NotificationDetails(
                android: AndroidNotificationDetails(
                  'halmishop_high_importance',
                  '젊은할미 주문·배송 알림',
                  channelDescription: '주문, 입금확인, 배송 및 관리자 알림',
                  importance: Importance.high,
                  priority: Priority.high,
                  playSound: true,
                  enableVibration: true,
                ),
              ),
              // 151-33-1단계: 알림 클릭 시 종류를 구분하기 위한 FCM 데이터
              payload: jsonEncode(message.data),
            );

            debugPrint('젊은할미 포그라운드 알림 표시 완료');
          } catch (e) {
            debugPrint('포그라운드 알림 표시 오류: $e');
          }
        });
      }

      // 5-7-4-7-3-6-2-4-3-2단계:
      // FCM 자동 토큰 갱신 리스너 등록
      _registerFcmTokenRefreshListener();

      String? token = await _messaging.getToken();

      if (token != null && token.isNotEmpty) {
        debugPrint('✅ FCM 기기 토큰 확보 완료');
      } else {
        debugPrint('FCM 토큰을 가져오지 못했습니다.');
      }
    } catch (e) {
      debugPrint('알림 초기화 오류: $e');
    }
  }

  // 5-7-4-7-3-4단계:
  // 로그인 회원 검증 및 FCM 토큰 등록 순차 처리
  static Future<void> registerToken({
    required String expectedMemberId,
    required String expectedToken,
  }) async {
    if (kIsWeb) {
      debugPrint('웹 환경: FCM 토큰 등록 생략');
      return;
    }

    try {
      // 로그인 과정에서 검증한 회원번호 및 JWT 사용
      final memberId = expectedMemberId;
      final jwtToken = expectedToken;

      // 5-7-4-7-3-6-2-3-2-3단계:
      // FCM 등록 요청 시작 시점의 세션 버전 저장
      final sessionVersion = _fcmSessionVersion;

      // FCM 등록 시작 전 인증정보 일치 확인
      if (!await _canRegisterFcmToken(
        expectedMemberId: memberId,
        expectedToken: jwtToken,
        expectedSessionVersion: sessionVersion,
      )) {
        debugPrint('⚠️ FCM 등록 실패: 인증정보 불일치');
        return;
      }

      // FCM 공통 대기열에서 순차 실행
      await _queueFcmOperation<void>(() async {
        // 대기열 진입 후 회원 및 JWT 재확인
        if (!await _canRegisterFcmToken(
          expectedMemberId: memberId,
          expectedToken: jwtToken,
          expectedSessionVersion: sessionVersion,
        )) {
          debugPrint('⚠️ FCM 등록 대기 중 회원 변경');
          return;
        }

        // TODO: 서버의 FID 등록 및 푸시 발송 방식 전환 후 제거
        // ignore: deprecated_member_use
        final fcmToken = await _messaging.getToken();

        if (fcmToken == null || fcmToken.isEmpty) {
          debugPrint('⚠️ FCM 등록 실패: 기기 토큰 없음');
          return;
        }

        // 서버 요청 직전 회원 및 JWT 재확인
        if (!await _canRegisterFcmToken(
          expectedMemberId: memberId,
          expectedToken: jwtToken,
          expectedSessionVersion: sessionVersion,
        )) {
          debugPrint('⚠️ FCM 등록 요청 전 회원 변경');
          return;
        }

        final response = await http
            .post(
              Uri.parse('${ApiConfig.baseUrl}/api/members/fcm-token'),
              headers: {
                'Content-Type': 'application/json; charset=UTF-8',
                'Authorization': 'Bearer $jwtToken',
              },
              body: jsonEncode({'fcmToken': fcmToken}),
            )
            .timeout(const Duration(seconds: 15));

        // 서버 응답 이후 회원 및 JWT 재확인
        if (!await _canRegisterFcmToken(
          expectedMemberId: memberId,
          expectedToken: jwtToken,
          expectedSessionVersion: sessionVersion,
        )) {
          debugPrint('⚠️ FCM 등록 응답 대기 중 회원 변경');
          return;
        }

        if (response.statusCode == 200) {
          debugPrint('✅ FCM 토큰 서버 등록 성공');
        } else {
          debugPrint('⚠️ FCM 토큰 등록 실패: ${response.statusCode}');
        }
      });
    } catch (error) {
      debugPrint('⚠️ FCM 토큰 서버 등록 오류: ${error.runtimeType}');
    }
  }

  // 5-7-4-7-3-4-2단계:
  // 로그아웃 대상 회원의 FCM 연결 해제 및 기기 토큰 삭제
  static Future<bool> unregisterAndDeleteToken({
    required String expectedMemberId,
    required String expectedToken,
  }) async {
    // 웹 환경에서는 FCM 처리 생략
    if (kIsWeb) {
      return true;
    }

    try {
      // 5-7-4-7-3-6-2-3-2-4단계:
      // 로그아웃 대상 회원 및 JWT 확인
      if (!await _isFcmSessionCurrent(
        expectedMemberId: expectedMemberId,
        expectedToken: expectedToken,
      )) {
        return false;
      }

      // FCM 등록 차단 활성화
      _blockedFcmMemberId = expectedMemberId;
      _blockedFcmJwtToken = expectedToken;

      // 이전에 시작된 FCM 등록 요청 무효화
      _fcmSessionVersion++;

      return await _queueFcmOperation<bool>(() async {
        // 대기열 진입 후 회원 및 JWT 확인
        if (!await _isFcmSessionCurrent(
          expectedMemberId: expectedMemberId,
          expectedToken: expectedToken,
        )) {
          debugPrint('⚠️ FCM 해제 대기 중 회원 변경');
          return false;
        }

        final fcmToken = await _messaging.getToken();

        // 기기 토큰 조회 후 회원 재확인
        if (!await _isFcmSessionCurrent(
          expectedMemberId: expectedMemberId,
          expectedToken: expectedToken,
        )) {
          debugPrint('⚠️ FCM 해제 요청 전 회원 변경');
          return false;
        }

        bool serverUnregistered = false;

        // 서버의 FCM 토큰 연결 해제
        if (fcmToken != null && fcmToken.isNotEmpty) {
          try {
            final response = await http
                .post(
                  Uri.parse(
                    '${ApiConfig.baseUrl}/api/members/fcm-token/unregister',
                  ),
                  headers: {
                    'Content-Type': 'application/json; charset=UTF-8',
                    'Authorization': 'Bearer $expectedToken',
                  },
                  body: jsonEncode({'fcmToken': fcmToken}),
                )
                .timeout(const Duration(seconds: 10));

            serverUnregistered = response.statusCode == 200;

            debugPrint(
              'FCM 서버 연결 해제 결과: '
              '${response.statusCode}',
            );
          } catch (error) {
            debugPrint(
              '⚠️ FCM 서버 연결 해제 오류: '
              '${error.runtimeType}',
            );
          }
        }

        // 기기 토큰 삭제 직전 회원 및 JWT 재확인
        if (!await _isFcmSessionCurrent(
          expectedMemberId: expectedMemberId,
          expectedToken: expectedToken,
        )) {
          debugPrint('⚠️ FCM 기기 토큰 삭제 전 회원 변경');
          return false;
        }

        bool deviceTokenDeleted = false;

        try {
          await _messaging.deleteToken();

          deviceTokenDeleted = true;

          debugPrint('✅ FCM 기기 토큰 삭제 성공');
        } catch (error) {
          debugPrint(
            '⚠️ FCM 기기 토큰 삭제 실패: '
            '${error.runtimeType}',
          );
        }

        // 전체 처리 완료 후 회원 재확인
        if (!await _isFcmSessionCurrent(
          expectedMemberId: expectedMemberId,
          expectedToken: expectedToken,
        )) {
          debugPrint('⚠️ FCM 처리 완료 전 회원 변경');
          return false;
        }

        return serverUnregistered && deviceTokenDeleted;
      });
    } catch (error) {
      debugPrint(
        '⚠️ FCM 로그아웃 통합 처리 오류: '
        '${error.runtimeType}',
      );

      return false;
    }
  }
}
