import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/member_profile_model.dart';
import '../services/auth_service.dart';

// ==========================================
// 153-15-6-4-4-11-3-1단계:
// 내 정보 화면 조회 상태
// ==========================================
enum _MemberProfileViewState { loading, success, error, sessionChanged }

// ==========================================
// 153-15-6-4-4-11-2단계:
// 내 정보 화면 기본 구조
// ==========================================
class MemberProfileScreen extends StatefulWidget {
  const MemberProfileScreen({super.key});

  @override
  State<MemberProfileScreen> createState() => _MemberProfileScreenState();
}

class _MemberProfileScreenState extends State<MemberProfileScreen>
    with WidgetsBindingObserver {
  // 젊은할미 공통 디자인 색상
  static const Color _primaryColor = Color(0xFF244C3A);
  static const Color _backgroundColor = Color(0xFFF8F4E9);
  static const Color _accentColor = Color(0xFFF47B08);
  // ==========================================
  // 153-15-6-4-4-11-3-1단계:
  // 회원정보 조회 및 화면 상태 관리
  // ==========================================

  final AuthService _authService = AuthService();

  _MemberProfileViewState _viewState = _MemberProfileViewState.loading;

  // 서버에서 조회한 회원정보
  MemberProfile? _profile;

  // 화면에 표시할 오류 안내
  String? _errorMessage;

  // 화면 진입 시점의 인증정보
  String? _expectedMemberId;
  String? _expectedToken;

  // 중복 조회 방지
  bool _isFetching = false;

  // 이전 비동기 요청 결과 무효화
  int _requestGeneration = 0;

  // ==========================================
  // 153-15-6-4-4-11-4-4-2단계:
  // 회원정보 표시 이후 세션 보호
  // ==========================================

  // 로컬 인증정보 확인 타이머
  Timer? _sessionCheckTimer;

  // 세션 확인 중복 실행 방지
  bool _isCheckingSession = false;

  // 앱 활성화 상태
  bool _isAppActive = true;

  // 개인정보 표시 일시 차단
  bool _isProfileVisibilityBlocked = false;

  // 이전 생명주기 확인 결과 무효화
  int _sessionCheckGeneration = 0;

  // 로컬 인증정보 확인 간격
  static const Duration _sessionCheckInterval = Duration(seconds: 2);

  // ==========================================
  // 153-15-6-4-4-11-3-2단계:
  // 내 정보 화면 생명주기 보호
  // ==========================================

  @override
  void initState() {
    super.initState();

    // ==========================================
    // 153-15-6-4-4-11-4-4-4단계:
    // 앱 생명주기 감지 등록
    // ==========================================
    WidgetsBinding.instance.addObserver(this);

    // 현재 앱 활성화 상태 확인
    final lifecycleState = WidgetsBinding.instance.lifecycleState;

    _isAppActive =
        lifecycleState == null || lifecycleState == AppLifecycleState.resumed;

    // 비활성 상태에서 개인정보 표시 차단
    _isProfileVisibilityBlocked = !_isAppActive;

    // 최초 화면 진입 시 회원정보 조회
    _loadMemberProfile(initialLoad: true);
  }

  // ==========================================
  // 153-15-6-4-4-11-4-4-4단계:
  // 앱 백그라운드 및 포그라운드 전환 보호
  // ==========================================
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) {
      return;
    }

    final isActive = state == AppLifecycleState.resumed;

    // 동일 활성화 상태 중복 처리 방지
    if (_isAppActive == isActive) {
      return;
    }

    // 이전 생명주기의 세션 확인 결과 무효화
    _sessionCheckGeneration++;

    // 이전 세션 확인 상태 초기화
    _isCheckingSession = false;

    // ==========================================
    // 앱 비활성화 및 백그라운드 전환
    // ==========================================
    if (!isActive) {
      _stopSessionCheckTimer();

      setState(() {
        _isAppActive = false;

        // 회원정보 화면 일시 표시 차단
        _isProfileVisibilityBlocked = true;
      });

      return;
    }

    // ==========================================
    // 앱 포그라운드 복귀
    // ==========================================
    setState(() {
      _isAppActive = true;

      // 정상 조회 상태에서는 세션 확인이
      // 완료될 때까지 개인정보 표시 차단
      _isProfileVisibilityBlocked =
          _viewState == _MemberProfileViewState.success;
    });

    // 정상 회원정보 조회 상태에서만
    // 현재 로그인 세션 다시 확인
    if (_viewState == _MemberProfileViewState.success) {
      unawaited(_checkDisplayedProfileSession());

      // 로컬 인증정보 확인 타이머 재시작
      _startSessionCheckTimer();
    }
  }

  // 현재 화면 및 비동기 요청 유효성 확인
  bool _isRequestCurrent(int generation) {
    return mounted && generation == _requestGeneration;
  }

  // ==========================================
  // 153-15-6-4-4-11-3-3단계:
  // 화면 진입 시점 인증정보 확보
  // ==========================================
  Future<bool> _captureInitialSession(int generation) async {
    final prefs = await SharedPreferences.getInstance();

    // 최신 저장 인증정보 확인
    await prefs.reload();

    // 화면 종료 또는 이전 요청 여부 확인
    if (!_isRequestCurrent(generation)) {
      return false;
    }

    final memberId = prefs.getString('member_id');
    final token = prefs.getString('jwt_token');

    // 회원번호 형식 검증
    if (memberId == null || !RegExp(r'^[1-9][0-9]*$').hasMatch(memberId)) {
      return false;
    }

    // JWT 존재 여부 및 회원번호 일치 확인
    if (token == null ||
        token.trim().isEmpty ||
        AuthService.extractMemberIdFromJwt(token) != memberId) {
      return false;
    }

    // 최초 화면 진입 시점 인증정보 보관
    _expectedMemberId = memberId;
    _expectedToken = token;

    return true;
  }

  // ==========================================
  // 최초 화면 진입 시점과 현재 세션 비교
  // ==========================================
  Future<bool> _isScreenSessionCurrent(int generation) async {
    if (!_isRequestCurrent(generation)) {
      return false;
    }

    final expectedMemberId = _expectedMemberId;
    final expectedToken = _expectedToken;

    if (expectedMemberId == null ||
        expectedToken == null ||
        expectedToken.trim().isEmpty) {
      return false;
    }

    final prefs = await SharedPreferences.getInstance();

    // 최신 로그인 정보 다시 확인
    await prefs.reload();

    if (!_isRequestCurrent(generation)) {
      return false;
    }

    final currentMemberId = prefs.getString('member_id');
    final currentToken = prefs.getString('jwt_token');

    return currentMemberId == expectedMemberId &&
        currentToken == expectedToken &&
        AuthService.extractMemberIdFromJwt(expectedToken) == expectedMemberId;
  }

  // ==========================================
  // 153-15-6-4-4-11-4-4-3단계:
  // 로컬 인증정보 확인 타이머 시작
  // ==========================================
  void _startSessionCheckTimer() {
    // 화면 종료, 앱 비활성화 상태에서는 시작 금지
    if (!mounted || !_isAppActive) {
      return;
    }

    // 정상 회원정보 조회 상태에서만 실행
    if (_viewState != _MemberProfileViewState.success ||
        _profile == null ||
        _expectedMemberId == null ||
        _expectedToken == null) {
      return;
    }

    // 기존 타이머 중복 생성 방지
    if (_sessionCheckTimer?.isActive == true) {
      return;
    }

    _sessionCheckTimer = Timer.periodic(_sessionCheckInterval, (_) {
      unawaited(_checkDisplayedProfileSession());
    });
  }

  // ==========================================
  // 로컬 인증정보 확인 타이머 중지
  // ==========================================
  void _stopSessionCheckTimer() {
    _sessionCheckTimer?.cancel();
    _sessionCheckTimer = null;
  }

  // ==========================================
  // 현재 세션 확인 작업 유효성 검증
  // ==========================================
  bool _isSessionCheckCurrent({
    required int requestGeneration,
    required int sessionCheckGeneration,
  }) {
    return _isRequestCurrent(requestGeneration) &&
        sessionCheckGeneration == _sessionCheckGeneration &&
        _isAppActive &&
        _viewState == _MemberProfileViewState.success;
  }

  // ==========================================
  // 이미 표시된 회원정보의 세션 확인
  // ==========================================
  Future<void> _checkDisplayedProfileSession() async {
    // 화면 종료 및 앱 비활성화 보호
    if (!mounted || !_isAppActive) {
      return;
    }

    // 정상 조회 상태에서만 확인
    if (_viewState != _MemberProfileViewState.success) {
      return;
    }

    // 중복 세션 확인 및 회원정보 조회 중 실행 방지
    if (_isCheckingSession || _isFetching) {
      return;
    }

    final requestGeneration = _requestGeneration;
    final sessionCheckGeneration = ++_sessionCheckGeneration;

    _isCheckingSession = true;

    try {
      final sessionCurrent = await _isScreenSessionCurrent(requestGeneration);

      // 비동기 확인 이후 화면 및 생명주기 재검증
      if (!_isSessionCheckCurrent(
        requestGeneration: requestGeneration,
        sessionCheckGeneration: sessionCheckGeneration,
      )) {
        return;
      }

      // 로그인 정보 변경 시 개인정보 제거
      if (!sessionCurrent) {
        _stopSessionCheckTimer();

        _handleSessionChanged(requestGeneration);
        return;
      }

      // 화면 내부 회원정보도 다시 확인
      final profile = _profile;

      if (profile == null ||
          _expectedMemberId == null ||
          _expectedToken == null ||
          profile.memberId.toString() != _expectedMemberId) {
        _stopSessionCheckTimer();

        _handleSessionChanged(requestGeneration);
        return;
      }

      // 앱 복귀 이후 세션 확인 성공 시 표시 허용
      if (_isProfileVisibilityBlocked) {
        setState(() {
          _isProfileVisibilityBlocked = false;
        });
      }
    } catch (error) {
      // 이전 화면 또는 이전 생명주기 결과 무시
      if (!_isSessionCheckCurrent(
        requestGeneration: requestGeneration,
        sessionCheckGeneration: sessionCheckGeneration,
      )) {
        return;
      }

      debugPrint(
        '⚠️ 내 정보 표시 중 세션 확인 실패: '
        '${error.runtimeType}',
      );

      // 세션 확인 실패 시에도 개인정보 보호
      _stopSessionCheckTimer();

      _handleSessionChanged(requestGeneration);
    } finally {
      // 이전 확인 작업이 새로운 확인 상태를
      // 변경하지 않도록 보호
      if (mounted && sessionCheckGeneration == _sessionCheckGeneration) {
        _isCheckingSession = false;
      }
    }
  }

  void _handleSessionChanged(int generation) {
    if (!_isRequestCurrent(generation)) {
      return;
    }

    // 로컬 인증정보 확인 타이머 중지
    _stopSessionCheckTimer();

    setState(() {
      // 이전 비동기 요청 무효화
      _requestGeneration++;

      // 이전 세션 확인 결과 무효화
      _sessionCheckGeneration++;

      // 세션 확인 상태 정리
      _isCheckingSession = false;

      // 개인정보 표시 차단
      _isProfileVisibilityBlocked = true;

      // 기존 회원정보 및 인증정보 참조 제거
      _profile = null;
      _expectedMemberId = null;
      _expectedToken = null;

      _errorMessage =
          '로그인 정보가 변경되었습니다. '
          '이전 화면으로 돌아가 다시 이용해주세요.';

      _viewState = _MemberProfileViewState.sessionChanged;

      _isFetching = false;
    });
  }

  // ==========================================
  // 회원정보 조회 실패 처리
  // ==========================================
  void _handleProfileError(int generation, String message) {
    if (!_isRequestCurrent(generation)) {
      return;
    }

    setState(() {
      _profile = null;
      _errorMessage = message;
      _viewState = _MemberProfileViewState.error;
    });
  }

  // ==========================================
  // 실제 회원정보 API 조회
  // ==========================================
  Future<void> _loadMemberProfile({bool initialLoad = false}) async {
    // 화면 종료 및 중복 조회 방지
    if (!mounted || _isFetching) {
      return;
    }

    // 세션이 변경된 화면에서는 재조회 금지
    if (_viewState == _MemberProfileViewState.sessionChanged) {
      return;
    }

    final generation = ++_requestGeneration;

    setState(() {
      _isFetching = true;
      _profile = null;
      _errorMessage = null;
      _viewState = _MemberProfileViewState.loading;
    });

    try {
      // 최초 화면 진입 시에만 인증정보 확보
      if (initialLoad) {
        final captured = await _captureInitialSession(generation);

        if (!_isRequestCurrent(generation)) {
          return;
        }

        if (!captured) {
          _handleSessionChanged(generation);
          return;
        }
      }

      // 최초 인증정보와 현재 로그인 정보 비교
      final sessionCurrent = await _isScreenSessionCurrent(generation);

      if (!_isRequestCurrent(generation)) {
        return;
      }

      if (!sessionCurrent) {
        _handleSessionChanged(generation);
        return;
      }

      final expectedMemberId = _expectedMemberId;
      final expectedToken = _expectedToken;

      if (expectedMemberId == null || expectedToken == null) {
        _handleSessionChanged(generation);
        return;
      }

      // 기존 검증 완료된 AuthService 사용
      final profile = await _authService.fetchMemberProfile(
        expectedMemberId: expectedMemberId,
        expectedToken: expectedToken,
      );

      if (!_isRequestCurrent(generation)) {
        return;
      }

      // 서버 응답 이후 화면 세션 재확인
      final sessionCurrentAfterResponse = await _isScreenSessionCurrent(
        generation,
      );

      if (!_isRequestCurrent(generation)) {
        return;
      }

      if (!sessionCurrentAfterResponse) {
        _handleSessionChanged(generation);
        return;
      }

      // 반환된 회원정보 최종 일치 확인
      if (profile.memberId.toString() != expectedMemberId) {
        _handleSessionChanged(generation);
        return;
      }

      // 정상 회원정보 화면 상태 반영
      setState(() {
        _profile = profile;
        _errorMessage = null;
        _viewState = _MemberProfileViewState.success;

        // 앱 활성화 상태에서 세션 확인이
        // 완료되기 전까지 개인정보 표시 차단
        _isProfileVisibilityBlocked = true;
      });
    } on MemberProfileException catch (error) {
      await _handleProfileLoadFailure(
        generation,
        error.message,
        forceSessionBlock:
            error.type == MemberProfileErrorType.sessionChanged ||
            error.type == MemberProfileErrorType.memberMismatch ||
            error.type == MemberProfileErrorType.authenticationRequired,
      );
    } catch (error) {
      debugPrint(
        '⚠️ 내 정보 화면 조회 실패: '
        '${error.runtimeType}',
      );

      await _handleProfileLoadFailure(
        generation,
        '회원정보를 불러오지 못했습니다. '
        '잠시 후 다시 시도해주세요.',
      );
    } finally {
      // 현재 화면 및 현재 요청에 대해서만 조회 상태 해제
      if (_isRequestCurrent(generation)) {
        setState(() {
          _isFetching = false;
        });

        // ==========================================
        // 153-15-6-4-4-11-4-4-5단계:
        // 정상 조회 완료 후 세션 확인 시작
        // ==========================================
        if (_viewState == _MemberProfileViewState.success && _isAppActive) {
          // 현재 로그인 정보 최종 확인
          unawaited(_checkDisplayedProfileSession());

          // 2초 간격 로컬 세션 확인 시작
          _startSessionCheckTimer();
        } else {
          // 오류, 세션 변경, 앱 비활성 상태에서는
          // 타이머 실행 금지
          _stopSessionCheckTimer();
        }
      }
    }
  }

  // ==========================================
  // 조회 실패 이후에도 현재 세션 재확인
  // ==========================================
  Future<void> _handleProfileLoadFailure(
    int generation,
    String message, {
    bool forceSessionBlock = false,
  }) async {
    if (!_isRequestCurrent(generation)) {
      return;
    }

    if (forceSessionBlock) {
      _handleSessionChanged(generation);
      return;
    }

    try {
      final sessionCurrent = await _isScreenSessionCurrent(generation);

      if (!_isRequestCurrent(generation)) {
        return;
      }

      if (!sessionCurrent) {
        _handleSessionChanged(generation);
        return;
      }

      _handleProfileError(generation, message);
    } catch (error) {
      // 인증정보 확인 자체가 실패한 경우에도
      // 개인정보 표시 및 재조회 차단
      debugPrint(
        '⚠️ 내 정보 화면 세션 확인 실패: '
        '${error.runtimeType}',
      );

      _handleSessionChanged(generation);
    }
  }

  @override
  void dispose() {
    // ==========================================
    // 앱 생명주기 감지 등록 해제
    // ==========================================
    WidgetsBinding.instance.removeObserver(this);

    // 진행 중인 세션 확인 결과 무효화
    _sessionCheckGeneration++;

    // 로컬 인증정보 확인 타이머 종료
    _stopSessionCheckTimer();

    _isCheckingSession = false;
    _isAppActive = false;
    _isProfileVisibilityBlocked = true;

    // 진행 중인 이전 비동기 요청 무효화
    _requestGeneration++;

    // 화면 내부 개인정보 참조 제거
    _profile = null;

    // 화면 내부 인증정보 참조 제거
    _expectedMemberId = null;
    _expectedToken = null;

    // 오류 및 조회 상태 정리
    _errorMessage = null;
    _isFetching = false;

    super.dispose();
  }

  // ==========================================
  // 153-15-6-4-4-11-4-1단계:
  // 휴대폰 번호 화면 표시 형식 변환
  // ==========================================
  String _formatPhoneNumber(String phoneNumber) {
    final normalized = phoneNumber.trim();

    if (RegExp(r'^010[0-9]{8}$').hasMatch(normalized)) {
      return '${normalized.substring(0, 3)}-'
          '${normalized.substring(3, 7)}-'
          '${normalized.substring(7, 11)}';
    }

    // 기존 번호 형식이 다르면 원본 그대로 표시
    return normalized;
  }

  // ==========================================
  // 회원정보 조회 대기 화면
  // 다음 단계에서 AuthService 연결
  // ==========================================
  Widget _buildLoadingContent() {
    return const Center(
      child: Padding(
        padding: EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: _accentColor, strokeWidth: 3),
            SizedBox(height: 20),
            Text(
              '회원정보를 불러오고 있어요.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: _primaryColor,
                fontSize: 15,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ==========================================
  // 153-15-6-4-4-11-4-1단계:
  // 회원정보 개별 항목 표시
  // ==========================================
  Widget _buildProfileInfoRow({
    required IconData icon,
    required String label,
    required String value,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: const Color(0xFFEAF0E7),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: _primaryColor, size: 24),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(color: Color(0xFF77766D), fontSize: 13),
              ),
              const SizedBox(height: 5),
              Text(
                value,
                style: const TextStyle(
                  color: Color(0xFF26352B),
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ==========================================
  // 정상 회원정보 조회 성공 화면
  // ==========================================
  Widget _buildSuccessContent(MemberProfile profile) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 32, 24, 32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 회원 프로필 아이콘
              const Center(
                child: CircleAvatar(
                  radius: 44,
                  backgroundColor: Color(0xFFE2E9DC),
                  child: Icon(
                    Icons.person_outline_rounded,
                    color: _primaryColor,
                    size: 48,
                  ),
                ),
              ),

              const SizedBox(height: 18),

              // 회원 이름
              Text(
                '${profile.name} 님',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: _primaryColor,
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                ),
              ),

              const SizedBox(height: 8),

              const Text(
                '젊은할미 반찬가게에 오신 것을 환영합니다.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Color(0xFF77766D), fontSize: 13),
              ),

              const SizedBox(height: 36),

              // 기본 회원정보 제목
              Row(
                children: [
                  Container(
                    width: 5,
                    height: 22,
                    decoration: BoxDecoration(
                      color: _accentColor,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  const SizedBox(width: 10),
                  const Text(
                    '기본 회원정보',
                    style: TextStyle(
                      color: _primaryColor,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 14),

              // 기본 회원정보 카드
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFFE7E4DA)),
                ),
                child: Column(
                  children: [
                    _buildProfileInfoRow(
                      icon: Icons.person_outline_rounded,
                      label: '이름',
                      value: profile.name,
                    ),

                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 18),
                      child: Divider(height: 1, color: Color(0xFFEEEAE1)),
                    ),

                    _buildProfileInfoRow(
                      icon: Icons.phone_android_rounded,
                      label: '휴대폰 번호',
                      value: _formatPhoneNumber(profile.phoneNumber),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 20),

              // 개인정보 안내
              const Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.verified_user_outlined,
                    color: Color(0xFF637C69),
                    size: 21,
                  ),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '회원정보는 현재 로그인된 계정의 '
                      '정보만 표시됩니다.',
                      style: TextStyle(
                        color: Color(0xFF637C69),
                        fontSize: 13,
                        height: 1.5,
                      ),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 32),

              // 이전 화면으로 복귀
              SizedBox(
                height: 52,
                child: ElevatedButton(
                  onPressed: () {
                    Navigator.of(context).maybePop();
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _primaryColor,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text(
                    '확인',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ==========================================
  // 153-15-6-4-4-11-4-2단계:
  // 회원정보 조회 오류 및 재시도 화면
  // ==========================================
  Widget _buildErrorContent() {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 오류 안내 아이콘
              const Center(
                child: CircleAvatar(
                  radius: 42,
                  backgroundColor: Color(0xFFFBE8D4),
                  child: Icon(
                    Icons.error_outline_rounded,
                    color: _accentColor,
                    size: 46,
                  ),
                ),
              ),

              const SizedBox(height: 24),

              // 오류 안내 제목
              const Text(
                '회원정보를 불러오지 못했어요.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: _primaryColor,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),

              const SizedBox(height: 14),

              // 실제 오류 상황에 따른 안내 메시지
              Text(
                _errorMessage ?? '잠시 후 다시 시도해주세요.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Color(0xFF77766D),
                  fontSize: 15,
                  height: 1.6,
                ),
              ),

              const SizedBox(height: 32),

              // 회원정보 다시 조회
              SizedBox(
                height: 52,
                child: ElevatedButton.icon(
                  onPressed: _isFetching
                      ? null
                      : () {
                          _loadMemberProfile();
                        },
                  icon: const Icon(Icons.refresh_rounded, size: 22),
                  label: const Text(
                    '다시 시도',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _primaryColor,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 12),

              // 이전 화면으로 복귀
              SizedBox(
                height: 52,
                child: OutlinedButton(
                  onPressed: () {
                    Navigator.of(context).maybePop();
                  },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _primaryColor,
                    side: const BorderSide(color: _primaryColor),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text(
                    '이전 화면으로 돌아가기',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ==========================================
  // 153-15-6-4-4-11-4-3단계:
  // 세션 변경 및 인증정보 불일치 안내 화면
  // ==========================================
  Widget _buildSessionChangedContent() {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 개인정보 보호 안내 아이콘
              const Center(
                child: CircleAvatar(
                  radius: 42,
                  backgroundColor: Color(0xFFE2E9DC),
                  child: Icon(
                    Icons.verified_user_outlined,
                    color: _primaryColor,
                    size: 44,
                  ),
                ),
              ),

              const SizedBox(height: 24),

              // 인증정보 확인 안내 제목
              const Text(
                '로그인 정보를 확인해주세요.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: _primaryColor,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),

              const SizedBox(height: 14),

              // 개인정보 보호 안내 메시지
              const Text(
                '로그인 정보가 변경되었거나 '
                '인증정보를 확인할 수 없습니다.\n\n'
                '개인정보 보호를 위해 '
                '현재 회원정보 조회를 중단했습니다.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Color(0xFF77766D),
                  fontSize: 15,
                  height: 1.6,
                ),
              ),

              const SizedBox(height: 16),

              const Text(
                '이전 화면으로 돌아가 '
                '로그인 상태를 확인한 후 다시 이용해주세요.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Color(0xFF637C69),
                  fontSize: 14,
                  height: 1.5,
                ),
              ),

              const SizedBox(height: 32),

              // 이전 화면 복귀만 허용
              // 현재 화면에서 회원정보 재조회 금지
              SizedBox(
                height: 52,
                child: ElevatedButton(
                  onPressed: () {
                    Navigator.of(context).maybePop();
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _primaryColor,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text(
                    '이전 화면으로 돌아가기',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ==========================================
  // 153-15-6-4-4-11-4-4-5단계:
  // 개인정보 보호 및 세션 확인 대기 화면
  // ==========================================
  Widget _buildProtectedContent() {
    return const Center(
      child: Padding(
        padding: EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(
              radius: 42,
              backgroundColor: Color(0xFFE2E9DC),
              child: Icon(
                Icons.verified_user_outlined,
                color: _primaryColor,
                size: 44,
              ),
            ),

            SizedBox(height: 24),

            Text(
              '개인정보를 보호하고 있어요.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: _primaryColor,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),

            SizedBox(height: 12),

            Text(
              '로그인 정보를 확인한 후 '
              '회원정보를 표시합니다.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Color(0xFF77766D),
                fontSize: 14,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ==========================================
  // 153-15-6-4-4-11-4-4-1단계:
  // 회원정보 조회 상태별 화면 연결
  // ==========================================
  Widget _buildProfileContent() {
    switch (_viewState) {
      // 회원정보 조회 중
      case _MemberProfileViewState.loading:
        return _buildLoadingContent();

      // 회원정보 정상 조회
      case _MemberProfileViewState.success:

        // 앱 비활성화 또는 세션 확인 중에는
        // 개인정보 표시 차단
        if (!_isAppActive || _isProfileVisibilityBlocked) {
          return _buildProtectedContent();
        }

        final profile = _profile;

        // 정상 상태라도 회원정보 또는 인증정보가
        // 없으면 개인정보 표시 차단
        if (profile == null ||
            _expectedMemberId == null ||
            _expectedToken == null ||
            _expectedToken!.trim().isEmpty ||
            profile.memberId.toString() != _expectedMemberId) {
          return _buildSessionChangedContent();
        }

        return _buildSuccessContent(profile);

      // 일반 조회 오류
      case _MemberProfileViewState.error:
        return _buildErrorContent();

      // 세션 변경 및 인증정보 불일치
      case _MemberProfileViewState.sessionChanged:
        return _buildSessionChangedContent();
    }
  }

  // ==========================================
  // 내 정보 화면 기본 구성
  // ==========================================
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _backgroundColor,

      appBar: AppBar(
        backgroundColor: _primaryColor,
        foregroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        title: const Text(
          '내 정보',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
      ),

      body: SafeArea(top: false, child: _buildProfileContent()),
    );
  }
}
