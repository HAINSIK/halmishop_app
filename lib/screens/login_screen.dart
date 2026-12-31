import 'package:flutter/material.dart';

// 153-15-6-4-3-2-1단계:
// 로그인 화면 상태 표시줄 스타일 제어
import 'package:flutter/services.dart';

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../services/admin_notification_polling_service.dart';

import '../notification_service.dart';
import '../models/user_model.dart';
import '../services/auth_service.dart';
import 'register_screen.dart';
import 'reset_password_screen.dart';
import 'main_feed_screen.dart'; // ◀ [필수] 메인 피드 화면을 정상 인식하도록 임포트 추가

import 'package:provider/provider.dart';

import '../cart_provider.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _authService = AuthService();

  final _phoneController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _isLoading = false;
  bool _isPasswordVisible = false;

  // 로그인 화면 종료 시 입력 컨트롤러 해제
  @override
  void dispose() {
    _phoneController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  // ==========================================
  // 153-15-4-1-4-1단계:
  // 일반 로그인 성공 후 웹 관리자 알림 시작
  //
  // 기존 로그인 및 FCM 기능과 독립적으로 처리
  // 관리자 알림 초기화 실패 시 로그인 유지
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
      // 로그인 시 확보한 회원번호 및 JWT 전달
      // 실제 관리자 권한은 Session 및 서버에서 검증
      final started = await AdminNotificationPollingService.instance.start(
        memberId: memberId,
        token: token,
      );

      if (started) {
        debugPrint('✅ 일반 로그인: 관리자 알림 Polling 시작');
      } else {
        debugPrint('ℹ️ 일반 로그인: 관리자 알림 Polling 미실행');
      }
    } catch (error) {
      // 관리자 알림 초기화 실패가
      // 정상적인 로그인까지 방해하지 않도록 보호
      debugPrint(
        '⚠️ 일반 로그인: 관리자 알림 초기화 실패: '
        '${error.runtimeType}',
      );
    }
  }

  // 153-12-7-13-9-6-5-8-3-4-5-2-6-4-4-5-3-4-7-7-2-3-6-2-5-2-2-1단계:
  // 일반 로그인 중복 실행 및 장바구니 복원 실패 보호
  void _handleLogin() async {
    // 로그인 중복 실행 차단
    if (_isLoading) return;

    // 153-15-5-6-5-10-4-6-5-6-8-5-7-5단계:
    // 수동 로그인 시작 시 이전 관리자 초기 알림 요청 제거
    NotificationService.pendingAdminOrderNavigation = false;

    if (!_formKey.currentState!.validate()) return;

    setState(() => _isLoading = true);

    try {
      final request = LoginRequest(
        phoneNumber: _phoneController.text.trim(),
        password: _passwordController.text.trim(),
      );

      final success = await _authService.login(request);

      if (!mounted) return;

      // 로그인 실패
      if (!success) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('로그인에 실패했습니다. 정보를 다시 확인해주세요.')),
        );

        return;
      }

      // 5-7-4-7-2-2-1단계:
      // 일반 로그인 서버 인증 및 회원별 인증정보 보호

      // 서버 인증 요청 전 로그인 회원번호 확보
      final memberId = await AuthService.captureOrderMemberId();

      if (!mounted) return;

      if (memberId == null) {
        throw StateError('로그인 회원번호 확인 실패');
      }

      // 서버 인증 요청 전 JWT 확보
      final token = await AuthService.captureOrderToken(
        expectedMemberId: memberId,
      );

      if (!mounted) return;

      if (token == null) {
        throw StateError('로그인 인증정보 확인 실패');
      }

      // 확보한 회원번호 및 JWT로 서버 인증 요청
      final authStatus = await _authService.checkSavedTokenStatus(
        expectedMemberId: memberId,
        expectedToken: token,
      );

      if (!mounted) return;

      // 서버 인증 응답 후 로그인 인증정보 재확인
      final verifiedToken = await AuthService.captureOrderToken(
        expectedMemberId: memberId,
      );

      if (!mounted) return;

      // 서버 인증 중 로그인 정보 변경 보호
      if (verifiedToken == null || verifiedToken != token) {
        debugPrint('⚠️ 일반 로그인 서버 인증 중 인증정보 변경');

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              '로그인 정보가 변경되었어요.\n'
              '다시 로그인해 주세요.',
            ),
            backgroundColor: Color(0xFF80501F),
            duration: Duration(seconds: 4),
          ),
        );

        return;
      }

      // 정상 인증이 아니면 장바구니 복원 및 화면 이동 차단
      if (authStatus != 200) {
        if (authStatus == 401 || authStatus == 403) {
          // 서버 인증을 요청했던 회원의 인증정보만 삭제
          final loggedOut = await _authService.logoutIfSessionMatches(
            expectedMemberId: memberId,
            expectedToken: token,
          );

          if (!mounted) return;

          if (!loggedOut) {
            throw StateError('로그인 인증정보 삭제 중단');
          }

          // 인증정보 삭제 후 새로운 로그인 여부 확인
          final hasNewLogin = await _authService.hasSavedLogin();

          if (!mounted) return;

          if (hasNewLogin) {
            throw StateError('새로운 로그인 인증정보 감지');
          }

          // 인증정보 삭제 성공 후 메모리 장바구니 초기화
          context.read<CartProvider>().clearCartForAccountChange();
        }

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              authStatus == 401 || authStatus == 403
                  ? '로그인 인증정보가 유효하지 않아요.\n'
                        '다시 로그인해 주세요.'
                  : '로그인 인증정보를 확인하지 못했어요.\n'
                        '잠시 후 다시 로그인해 주세요.',
            ),
            backgroundColor: const Color(0xFF80501F),
            duration: const Duration(seconds: 4),
          ),
        );

        return;
      }

      debugPrint('✅ 일반 로그인: 서버 인증 확인 완료');

      // 서버 인증 성공 후 장바구니 초기화
      final cartProvider = context.read<CartProvider>();

      cartProvider.clearCartForAccountChange();

      // 현재 로그인한 회원의 장바구니 복원
      final restored = await cartProvider.restoreCart();

      if (!mounted) return;

      // 장바구니 복원 실패 시 메인 화면 이동 차단
      if (!restored) {
        debugPrint('⚠️ 일반 로그인: 장바구니 복원 실패');

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              '장바구니를 불러오지 못했어요.\n'
              '잠시 후 다시 로그인해 주세요.',
            ),
            backgroundColor: Color(0xFF80501F),
            duration: Duration(seconds: 4),
          ),
        );

        return;
      }

      // 장바구니 복원 완료 후 로그인 인증정보 재확인
      final currentToken = await AuthService.captureOrderToken(
        expectedMemberId: memberId,
      );

      if (!mounted) return;

      if (currentToken == null || currentToken != token) {
        debugPrint('⚠️ 일반 로그인 복원 중 인증정보 변경');

        cartProvider.clearCartForAccountChange();

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              '로그인 정보가 변경되었어요.\n'
              '다시 로그인해 주세요.',
            ),
            backgroundColor: Color(0xFF80501F),
            duration: Duration(seconds: 4),
          ),
        );

        return;
      }

      debugPrint('✅ 일반 로그인: 장바구니 복원 완료');

      // 5-7-4-7-3-6-2-3-5-5-4-10-2단계:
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
        throw StateError('FCM 세션 활성화 중 로그인 인증정보 변경');
      }

      // 정상 활성화된 세션만 FCM 등록
      if (fcmSessionActivated) {
        NotificationService.registerToken(
          expectedMemberId: memberId,
          expectedToken: token,
        );
      } else {
        debugPrint('⚠️ 일반 로그인: FCM 세션 활성화 실패');
      }

      if (!mounted) return;

      // 153-15-4-1-4-1단계:
      // 일반 로그인 성공 후 웹 관리자 알림 시작
      // 알림 초기화를 기다리지 않고 메인 화면 이동
      if (kIsWeb) {
        unawaited(
          _startAdminNotificationPolling(memberId: memberId, token: token),
        );
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('젊은할미반찬가게에 오신 것을 환영합니다! ❤️')),
      );

      // 153-15-5-6-5-10-4-6-5-6-8-5-7-5단계:
      // 수동 로그인 처리 중 발생한 관리자 초기 알림 요청 제거
      NotificationService.pendingAdminOrderNavigation = false;

      // 로그인 및 장바구니 복원 완료 후 메인 화면 이동
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (context) => const MainFeedScreen()),
      );
    } catch (error) {
      debugPrint('⚠️ 일반 로그인 처리 오류: ${error.runtimeType}');

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            '로그인 처리 중 문제가 발생했어요.\n'
            '잠시 후 다시 시도해 주세요.',
          ),
          backgroundColor: Color(0xFF80501F),
          duration: Duration(seconds: 4),
        ),
      );
    } finally {
      // 로그인 성공·실패·예외 발생 시 로딩 상태 해제
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    // ==========================================
    // 153-15-6-4-3-2-1단계:
    // 로그인 화면 상태 표시줄 가독성 개선
    //
    // 크림색 배경에 어두운 상태 표시줄 아이콘 적용
    // Android 시간, 배터리, 알림 아이콘 표시 보호
    // iOS 상태 표시줄 밝기 설정
    // 기존 로그인 및 FCM 기능 유지
    // ==========================================
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
      ),
      child: Scaffold(
        backgroundColor: const Color(0xFFF8F4E9),
        resizeToAvoidBottomInset: false,
        body: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : SafeArea(
                top: true,
                bottom: true,
                child: Stack(
                  children: [
                    // 백그라운드 장식 이미지
                    Positioned.fill(
                      child: IgnorePointer(
                        child: Image.asset(
                          'assets/images/login/login_background.png',
                          fit: BoxFit.cover,
                          alignment: Alignment.center,
                        ),
                      ),
                    ),

                    // 기존 로그인 화면
                    SafeArea(
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          return SingleChildScrollView(
                            keyboardDismissBehavior:
                                ScrollViewKeyboardDismissBehavior.manual,
                            padding: EdgeInsets.fromLTRB(
                              24,
                              24,
                              24,
                              24 + MediaQuery.of(context).viewInsets.bottom,
                            ),
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                minHeight: constraints.maxHeight > 48
                                    ? constraints.maxHeight - 48
                                    : 0,
                              ),
                              child: Align(
                                alignment: const Alignment(0, -0.35),
                                child: Form(
                                  key: _formKey,
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Transform.scale(
                                        scaleX: 1.25,
                                        child: Image.asset(
                                          'assets/images/characters/halmi_login_brand_fixed.png',
                                          height: 260,
                                          fit: BoxFit.contain,
                                        ),
                                      ),

                                      // const SizedBox(height: 1),

                                      // const Text(
                                      //   '젊은할미 반찬가게',
                                      //   style: TextStyle(
                                      //     fontSize: 28,
                                      //     fontWeight: FontWeight.w700,
                                      //     color: Color(0xFF244C3A),
                                      //   ),
                                      // ),
                                      const SizedBox(height: 2),
                                      const Text(
                                        '정성 가득한 집밥, 오늘도 맛있게 준비했어요.',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w400,
                                          color: Color(0xFF777777),
                                        ),
                                      ),

                                      const SizedBox(height: 7),

                                      TextFormField(
                                        controller: _phoneController,
                                        keyboardType: TextInputType.phone,
                                        textInputAction: TextInputAction.next,

                                        decoration: InputDecoration(
                                          hintText: '휴대폰 번호를 입력하세요',

                                          hintStyle: const TextStyle(
                                            fontSize: 14,
                                            color: Color(0xFF999999),
                                          ),

                                          prefixIcon: const Icon(
                                            Icons.phone_outlined,
                                            color: Color(0xFF6B625B),
                                            size: 21,
                                          ),

                                          filled: true,
                                          fillColor: Colors.white,

                                          contentPadding:
                                              const EdgeInsets.symmetric(
                                                vertical: 18,
                                                horizontal: 16,
                                              ),

                                          enabledBorder: OutlineInputBorder(
                                            borderRadius: BorderRadius.circular(
                                              14,
                                            ),
                                            borderSide: const BorderSide(
                                              color: Color(0xFFE5DED3),
                                              width: 1,
                                            ),
                                          ),

                                          focusedBorder: OutlineInputBorder(
                                            borderRadius: BorderRadius.circular(
                                              14,
                                            ),
                                            borderSide: const BorderSide(
                                              color: Color(0xFF244C3A),
                                              width: 1.5,
                                            ),
                                          ),

                                          errorBorder: OutlineInputBorder(
                                            borderRadius: BorderRadius.circular(
                                              14,
                                            ),
                                            borderSide: const BorderSide(
                                              color: Colors.redAccent,
                                            ),
                                          ),

                                          focusedErrorBorder:
                                              OutlineInputBorder(
                                                borderRadius:
                                                    BorderRadius.circular(14),
                                                borderSide: const BorderSide(
                                                  color: Colors.redAccent,
                                                  width: 1.5,
                                                ),
                                              ),
                                        ),

                                        validator: (v) => v == null || v.isEmpty
                                            ? '전화번호를 입력하세요.'
                                            : null,
                                      ),
                                      TextFormField(
                                        controller: _passwordController,
                                        obscureText: !_isPasswordVisible,
                                        textInputAction: TextInputAction.done,
                                        onFieldSubmitted: (_) =>
                                            _isLoading ? null : _handleLogin(),

                                        decoration: InputDecoration(
                                          hintText: '비밀번호를 입력하세요',
                                          hintStyle: const TextStyle(
                                            fontSize: 14,
                                            color: Color(0xFF999999),
                                          ),

                                          prefixIcon: const Icon(
                                            Icons.lock_outline,
                                            color: Color(0xFF6B625B),
                                            size: 21,
                                          ),

                                          suffixIcon: IconButton(
                                            icon: Icon(
                                              _isPasswordVisible
                                                  ? Icons.visibility_outlined
                                                  : Icons
                                                        .visibility_off_outlined,
                                              color: const Color(0xFF888888),
                                              size: 21,
                                            ),
                                            onPressed: () {
                                              setState(() {
                                                _isPasswordVisible =
                                                    !_isPasswordVisible;
                                              });
                                            },
                                          ),

                                          filled: true,
                                          fillColor: Colors.white,

                                          contentPadding:
                                              const EdgeInsets.symmetric(
                                                vertical: 18,
                                                horizontal: 16,
                                              ),

                                          enabledBorder: OutlineInputBorder(
                                            borderRadius: BorderRadius.circular(
                                              14,
                                            ),
                                            borderSide: const BorderSide(
                                              color: Color(0xFFE5DED3),
                                            ),
                                          ),

                                          focusedBorder: OutlineInputBorder(
                                            borderRadius: BorderRadius.circular(
                                              14,
                                            ),
                                            borderSide: const BorderSide(
                                              color: Color(0xFF244C3A),
                                              width: 1.5,
                                            ),
                                          ),

                                          errorBorder: OutlineInputBorder(
                                            borderRadius: BorderRadius.circular(
                                              14,
                                            ),
                                            borderSide: const BorderSide(
                                              color: Colors.redAccent,
                                            ),
                                          ),

                                          focusedErrorBorder:
                                              OutlineInputBorder(
                                                borderRadius:
                                                    BorderRadius.circular(14),
                                                borderSide: const BorderSide(
                                                  color: Colors.redAccent,
                                                  width: 1.5,
                                                ),
                                              ),
                                        ),

                                        validator: (v) => v == null || v.isEmpty
                                            ? '비밀번호를 입력하세요.'
                                            : null,
                                      ),
                                      const SizedBox(height: 15),
                                      SizedBox(
                                        width: double.infinity,
                                        height: 54,
                                        child: ElevatedButton(
                                          onPressed: _isLoading
                                              ? null
                                              : _handleLogin,
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: const Color(
                                              0xFFF47B08,
                                            ),
                                            foregroundColor: Colors.white,
                                            disabledBackgroundColor:
                                                const Color(0xFFFFB875),
                                            elevation: 0,
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(14),
                                            ),
                                          ),
                                          child: const Text(
                                            '로그인',
                                            style: TextStyle(
                                              fontSize: 17,
                                              fontWeight: FontWeight.w700,
                                              letterSpacing: 0.3,
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 12),

                                      SizedBox(
                                        width: double.infinity,
                                        height: 54,
                                        child: OutlinedButton(
                                          onPressed: () {
                                            Navigator.push(
                                              context,
                                              MaterialPageRoute(
                                                builder: (context) =>
                                                    const RegisterScreen(),
                                              ),
                                            );
                                          },
                                          style: OutlinedButton.styleFrom(
                                            backgroundColor: Colors.white,
                                            foregroundColor: const Color(
                                              0xFF56341E,
                                            ),
                                            side: const BorderSide(
                                              color: Color(0xFF56341E),
                                              width: 1.3,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(14),
                                            ),
                                          ),
                                          child: const Text(
                                            '회원가입',
                                            style: TextStyle(
                                              fontSize: 17,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 5),

                                      Center(
                                        child: TextButton(
                                          onPressed: () {
                                            Navigator.push(
                                              context,
                                              MaterialPageRoute(
                                                builder: (context) =>
                                                    const ResetPasswordScreen(),
                                              ),
                                            );
                                          },
                                          style: TextButton.styleFrom(
                                            foregroundColor: const Color(
                                              0xFF77695F,
                                            ),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 12,
                                              vertical: 8,
                                            ),
                                          ),
                                          child: const Text.rich(
                                            TextSpan(
                                              children: [
                                                TextSpan(
                                                  text: '비밀번호를 잊으셨나요?  ',
                                                  style: TextStyle(
                                                    fontSize: 13,
                                                    fontWeight: FontWeight.w400,
                                                    color: Color(0xFF77695F),
                                                  ),
                                                ),
                                                TextSpan(
                                                  text: '비밀번호 재설정',
                                                  style: TextStyle(
                                                    fontSize: 13,
                                                    fontWeight: FontWeight.w600,
                                                    color: Color(0xFF56341E),
                                                    decoration: TextDecoration
                                                        .underline,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}
