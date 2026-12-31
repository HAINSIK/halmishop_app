import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import 'login_screen.dart';
import 'main_feed_screen.dart';
import '../notification_service.dart';

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../services/admin_notification_polling_service.dart';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:provider/provider.dart';

import '../cart_provider.dart';

class AutoLoginScreen extends StatefulWidget {
  const AutoLoginScreen({super.key});

  @override
  State<AutoLoginScreen> createState() => _AutoLoginScreenState();
}

class _AutoLoginScreenState extends State<AutoLoginScreen>
    with TickerProviderStateMixin {
  bool _connectionFailed = false;

  // 자동 로그인 중복 실행 보호
  bool _isCheckingLogin = false;

  // 153-15-5-6-5-10-4-6-5-6-8-5-5-5단계:
  // 관리자 초기 알림 자동 로그인 재시도 세션 보호
  String? _initialAdminNotificationMemberId;
  String? _initialAdminNotificationToken;

  late final AnimationController _loadingController;
  late final AnimationController _circleController;

  @override
  void initState() {
    super.initState();

    // 가로 진행 막대: 3초 동안 한 번만 진행
    _loadingController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3000),
    )..forward();

    // 원형 서클: 3초마다 계속 회전
    _circleController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3000),
    )..repeat();

    _checkSavedLogin();
  }

  @override
  void dispose() {
    _loadingController.dispose();
    _circleController.dispose();
    super.dispose();
  }

  // ==========================================
  // 153-15-4-1-4-2단계:
  // 자동 로그인 성공 후 웹 관리자 알림 시작
  //
  // 기존 자동 로그인 및 FCM 기능과 독립 처리
  // 관리자 알림 초기화 실패 시 자동 로그인 유지
  // ==========================================

  Future<void> _startAdminNotificationPolling({
    required String memberId,
    required String token,
  }) async {
    // 웹 환경에서만 관리자 Polling 사용
    if (!kIsWeb) {
      return;
    }

    try {
      // 자동 로그인 시 확보한 회원번호 및 JWT 전달
      // 실제 관리자 권한은 Session 및 서버에서 검증
      final started = await AdminNotificationPollingService.instance.start(
        memberId: memberId,
        token: token,
      );

      if (started) {
        debugPrint('✅ 자동 로그인: 관리자 알림 Polling 시작');
      } else {
        debugPrint('ℹ️ 자동 로그인: 관리자 알림 Polling 미실행');
      }
    } catch (error) {
      // 관리자 알림 초기화 실패가
      // 정상적인 자동 로그인을 방해하지 않도록 보호
      debugPrint(
        '⚠️ 자동 로그인: 관리자 알림 초기화 실패: '
        '${error.runtimeType}',
      );
    }
  }

  // 자동 로그인 중복 실행 및 인증·복원 실패 보호
  Future<void> _checkSavedLogin() async {
    if (!mounted || _isCheckingLogin) return;

    _isCheckingLogin = true;

    try {
      setState(() {
        _connectionFailed = false;
      });

      await Future.delayed(const Duration(milliseconds: 3000));

      if (!mounted) return;

      // 5-7-4-7-3-6-2-3-5-5-4-10-5-1단계:
      // 로그아웃 인증정보 복구 대기 중 자동 로그인 차단
      if (NotificationService.isFcmLogoutRecoveryPending) {
        debugPrint('⚠️ 로그아웃 복구 대기 중 자동 로그인 차단');

        // 153-15-5-6-5-10-4-6-5-6-8-5-5-2단계:
        // 로그아웃 복구 대기 중 관리자 초기 알림 이동 요청 제거
        NotificationService.pendingAdminOrderNavigation = false;

        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (context) => const LoginScreen()),
        );

        return;
      }

      final authService = AuthService();

      // 5-7-4-7-2-1-4-2단계:
      // 손상되거나 불완전한 로그인 인증정보 복구
      final authInfoRecovered = await authService.recoverInvalidAuthInfo();

      if (!mounted) return;

      if (authInfoRecovered) {
        debugPrint('✅ 저장된 인증정보 정리 확인 완료');
      }

      // 인증정보 복구 후 로그인 상태 확인
      final hasLogin = await authService.hasSavedLogin();

      if (!mounted) return;

      debugPrint('자동 로그인 저장 정보 확인: $hasLogin');

      // 저장된 로그인 정보가 없으면 로그인 화면 이동
      if (!hasLogin) {
        // 153-15-5-6-5-10-4-6-5-6-8-5-5-2단계:
        // 저장된 로그인 정보가 없으면 관리자 초기 알림 요청 제거
        NotificationService.pendingAdminOrderNavigation = false;

        context.read<CartProvider>().clearCartForAccountChange();

        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (context) => const LoginScreen()),
        );

        return;
      }

      // 서버 인증 요청 전 로그인 회원번호 확보
      final memberId = await AuthService.captureOrderMemberId();

      if (!mounted) return;

      if (memberId == null) {
        // 153-15-5-6-5-10-4-6-5-6-8-5-8-3단계:
        // 회원번호 확보 실패 시 관리자 초기 알림 요청 제거
        NotificationService.pendingAdminOrderNavigation = false;

        _initialAdminNotificationMemberId = null;
        _initialAdminNotificationToken = null;

        setState(() {
          _connectionFailed = true;
        });

        return;
      }

      // 서버 인증 요청 전 JWT 확보
      final token = await AuthService.captureOrderToken(
        expectedMemberId: memberId,
      );

      if (!mounted) return;

      if (token == null) {
        // 153-15-5-6-5-10-4-6-5-6-8-5-8-3단계:
        // JWT 확보 실패 시 관리자 초기 알림 요청 제거
        NotificationService.pendingAdminOrderNavigation = false;

        _initialAdminNotificationMemberId = null;
        _initialAdminNotificationToken = null;

        setState(() {
          _connectionFailed = true;
        });

        return;
      }

      // 153-15-5-6-5-10-4-6-5-6-8-5-5-5단계:
      // 관리자 초기 알림 요청을 최초 자동 로그인 세션에 연결
      if (NotificationService.pendingAdminOrderNavigation) {
        if (_initialAdminNotificationMemberId == null &&
            _initialAdminNotificationToken == null) {
          _initialAdminNotificationMemberId = memberId;
          _initialAdminNotificationToken = token;
        } else if (_initialAdminNotificationMemberId != memberId ||
            _initialAdminNotificationToken != token) {
          // 자동 로그인 재시도 사이에 인증정보가 변경된 경우
          // 이전 관리자 알림 이동 요청 제거
          NotificationService.pendingAdminOrderNavigation = false;

          _initialAdminNotificationMemberId = null;
          _initialAdminNotificationToken = null;

          debugPrint('⚠️ 자동 로그인 재시도 중 관리자 알림 세션 변경');
        }
      } else {
        _initialAdminNotificationMemberId = null;
        _initialAdminNotificationToken = null;
      }

      // 서버 JWT 인증 확인
      // 자동 로그인 시작 시 확보한 회원번호 및 JWT 직접 전달
      final statusCode = await authService.checkSavedTokenStatus(
        expectedMemberId: memberId,
        expectedToken: token,
      );

      if (!mounted) return;

      // 서버 인증 응답 후 로그인 회원 및 JWT 재확인
      final verifiedToken = await AuthService.captureOrderToken(
        expectedMemberId: memberId,
      );

      if (!mounted) return;

      // 인증 요청 전후 로그인 정보 일치 확인
      if (verifiedToken == null || verifiedToken != token) {
        debugPrint('⚠️ 자동 로그인 서버 인증 중 로그인 정보 변경');

        // 153-15-5-6-5-10-4-6-5-6-8-5-5-3단계:
        // 서버 인증 중 세션 변경 시 관리자 초기 알림 요청 제거
        NotificationService.pendingAdminOrderNavigation = false;

        setState(() {
          _connectionFailed = true;
        });

        return;
      }

      debugPrint('자동 로그인 서버 인증 결과: $statusCode');

      // 5-7-4-7-2-1-3단계:
      // 인증 만료 또는 인증 거부 시 대상 회원 인증정보만 삭제
      if (statusCode == 401 || statusCode == 403) {
        debugPrint('자동 로그인 실패: JWT 인증 만료 또는 무효');

        // 153-15-5-6-5-10-4-6-5-6-8-5-5-2단계:
        // 서버 인증 만료 및 거부 시 관리자 초기 알림 요청 제거
        NotificationService.pendingAdminOrderNavigation = false;

        // 서버 인증을 요청했던 회원 및 JWT 지정 삭제
        final loggedOut = await authService.logoutIfSessionMatches(
          expectedMemberId: memberId,
          expectedToken: token,
        );

        if (!mounted) return;

        // 인증정보 변경 또는 로그아웃 중단 보호
        if (!loggedOut) {
          debugPrint('⚠️ 자동 로그인 인증정보 삭제 중단');

          setState(() {
            _connectionFailed = true;
          });

          return;
        }

        // 인증정보 삭제 후 새로운 로그인 정보 확인
        final hasNewLogin = await authService.hasSavedLogin();

        if (!mounted) return;

        if (hasNewLogin) {
          debugPrint('⚠️ 자동 로그인 처리 중 새로운 로그인 감지');

          setState(() {
            _connectionFailed = true;
          });

          return;
        }

        // 인증정보 삭제 성공 후 메모리 장바구니 초기화
        context.read<CartProvider>().clearCartForAccountChange();

        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (context) => const LoginScreen()),
        );

        return;
      }

      // 정상 인증이 아닌 경우 재시도 안내
      if (statusCode != 200) {
        setState(() {
          _connectionFailed = true;
        });

        return;
      }

      final cartProvider = context.read<CartProvider>();

      // 이전 회원의 장바구니 초기화
      cartProvider.clearCartForAccountChange();

      // 현재 회원의 장바구니 복원
      final restored = await cartProvider.restoreCart();

      if (!mounted) return;

      if (!restored) {
        debugPrint('자동 로그인 장바구니 복원 실패 또는 보류');

        setState(() {
          _connectionFailed = true;
        });

        return;
      }

      // 장바구니 복원 완료 후 로그인 인증정보 재확인
      final currentToken = await AuthService.captureOrderToken(
        expectedMemberId: memberId,
      );

      if (!mounted) return;

      if (currentToken == null || currentToken != token) {
        debugPrint('⚠️ 자동 로그인 복원 중 인증정보 변경');

        // 153-15-5-6-5-10-4-6-5-6-8-5-5-3단계:
        // 장바구니 복원 중 세션 변경 시 관리자 초기 알림 요청 제거
        NotificationService.pendingAdminOrderNavigation = false;

        cartProvider.clearCartForAccountChange();

        setState(() {
          _connectionFailed = true;
        });

        return;
      }

      debugPrint('✅ 자동 로그인 및 장바구니 복원 완료');

      // 5-7-4-7-3-6-2-3-5-5-4-10-3단계:
      // 정상 인증 및 장바구니 복원 완료 후
      // FCM 복구 상태 정리와 새로운 세션 활성화를 통합 처리
      final fcmSessionActivated =
          await NotificationService.activateAuthenticatedFcmSession(
            expectedMemberId: memberId,
            expectedToken: token,
          );

      if (!mounted) return;

      // FCM 세션 활성화 과정에서 인증정보 변경 여부 확인
      final fcmCurrentToken = await AuthService.captureOrderToken(
        expectedMemberId: memberId,
      );

      if (!mounted) return;

      if (fcmCurrentToken == null || fcmCurrentToken != token) {
        // 153-15-5-6-5-10-4-6-5-6-8-5-5-3단계:
        // FCM 세션 활성화 중 인증정보 변경 시
        // 관리자 초기 알림 요청 제거
        NotificationService.pendingAdminOrderNavigation = false;

        throw StateError('FCM 세션 활성화 중 로그인 인증정보 변경');
      }

      // 정상 활성화된 세션만 FCM 등록
      if (fcmSessionActivated) {
        NotificationService.registerToken(
          expectedMemberId: memberId,
          expectedToken: token,
        );
      } else {
        debugPrint('⚠️ 자동 로그인: FCM 세션 활성화 실패');
      }

      if (!mounted) return;

      // 153-15-4-1-4-2단계:
      // 자동 로그인 성공 후 웹 관리자 알림 시작
      // 알림 초기화를 기다리지 않고 메인 화면 이동
      if (kIsWeb) {
        unawaited(
          _startAdminNotificationPolling(memberId: memberId, token: token),
        );
      }

      // 153-15-5-6-5-10-4-6-5-6-8-5-5-4단계:
      // 정상 자동 로그인 후 관리자 초기 알림 이동 권한 확인
      bool openAdminOrderTab = false;

      if (NotificationService.pendingAdminOrderNavigation) {
        final prefs = await SharedPreferences.getInstance();

        if (!mounted) return;

        final latestToken = await AuthService.captureOrderToken(
          expectedMemberId: memberId,
        );

        if (!mounted) return;

        // 관리자 초기 알림 이동 처리 중 인증정보 변경 보호
        if (latestToken == null || latestToken != token) {
          NotificationService.pendingAdminOrderNavigation = false;

          cartProvider.clearCartForAccountChange();

          setState(() {
            _connectionFailed = true;
          });

          return;
        }

        // 153-15-5-6-5-10-4-6-5-6-8-5-8-3단계:
        // 기존 서버 인증 결과 및 관리자 초기 알림 세션 최종 검증
        openAdminOrderTab =
            !kIsWeb &&
            defaultTargetPlatform == TargetPlatform.android &&
            NotificationService.pendingAdminOrderNavigation &&
            _initialAdminNotificationMemberId == memberId &&
            _initialAdminNotificationToken == token &&
            statusCode == 200 &&
            fcmSessionActivated &&
            prefs.getString('member_id') == memberId &&
            prefs.getString('jwt_token') == token &&
            prefs.getString('member_role') == 'ADMIN' &&
            !cartProvider.isLogoutInProgressOrRecoveryPending &&
            !NotificationService.isFcmLogoutInProgress &&
            !NotificationService.isFcmLogoutRecoveryPending;

        debugPrint(
          '🔍 자동 로그인 후 관리자 주문내역 이동 허용: '
          '$openAdminOrderTab',
        );

        // 관리자 초기 알림 이동 요청 1회 소비
        NotificationService.pendingAdminOrderNavigation = false;

        // 관리자 초기 알림 재시도 세션 정보 제거
        _initialAdminNotificationMemberId = null;
        _initialAdminNotificationToken = null;
      }

      // 기존 고객용 알림 및 관리자 초기 알림 이동 통합
      final bool openOrderTab =
          NotificationService.pendingOpenOrderTab || openAdminOrderTab;

      debugPrint('🔍 자동 로그인 후 주문내역 이동 여부: $openOrderTab');

      // 기존 고객용 알림 이동 요청 초기화
      NotificationService.pendingOpenOrderTab = false;

      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (context) => MainFeedScreen(openOrderTab: openOrderTab),
        ),
      );
    } catch (error) {
      debugPrint('⚠️ 자동 로그인 처리 오류: ${error.runtimeType}');

      if (!mounted) return;

      setState(() {
        _connectionFailed = true;
      });
    } finally {
      _isCheckingLogin = false;

      debugPrint('자동 로그인 실행 잠금 해제');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFFF8EC),
      body: Center(
        child: _connectionFailed
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.wifi_off, size: 48, color: Colors.grey),
                  const SizedBox(height: 16),
                  const Text(
                    '로그인 정보를 불러오지 못했어요.\n잠시 후 다시 시도해 주세요.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 16),
                  ),
                  const SizedBox(height: 20),
                  ElevatedButton(
                    onPressed: () {
                      _checkSavedLogin();
                    },
                    child: const Text('다시 시도'),
                  ),
                ],
              )
            : Stack(
                fit: StackFit.expand,
                children: [
                  Image.asset(
                    'assets/images/splash/splash_full.png',
                    fit: BoxFit.cover,
                  ),

                  Align(
                    alignment: const Alignment(0, 0.70),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 34,
                          height: 34,
                          child: RotationTransition(
                            turns: _circleController,
                            child: const CircularProgressIndicator(
                              value: 0.75,
                              color: Color(0xFF578D28),
                              strokeWidth: 4,
                            ),
                          ),
                        ),
                        SizedBox(height: 20),

                        Text(
                          '맛있는 반찬을 준비하고 있어요...',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF4A2819),
                          ),
                        ),

                        SizedBox(height: 20),

                        SizedBox(
                          width: 220,
                          child: AnimatedBuilder(
                            animation: _loadingController,
                            builder: (context, child) {
                              return LinearProgressIndicator(
                                value: _loadingController.value,
                                color: const Color(0xFF578D28),
                                backgroundColor: const Color(0xFFD9D2C8),
                                minHeight: 7,
                                borderRadius: BorderRadius.circular(10),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
