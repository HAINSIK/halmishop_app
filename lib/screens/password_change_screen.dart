import 'package:flutter/material.dart';

// 153-15-6-4-5-8-4-3단계:
// 비밀번호 정책 검증 연동
import '../utils/password_policy_validator.dart';
// 153-15-6-4-5-8-5-1단계:
// 기존 비밀번호 변경 Model 및 Service 연동
import '../models/password_change_model.dart';
import '../models/password_exception.dart';
import '../services/auth_service.dart';

// ==========================================
// 153-15-6-4-5-8-2-1단계:
// 비밀번호 변경 기본 화면
//
// 기존 내 정보 화면 디자인 유지
// 최초 회원번호 및 JWT 전달 구조
// 모바일 및 웹 반응형 화면
// 기존 인증 및 알림 기능과 독립적인 화면 구성
// ==========================================

class PasswordChangeScreen extends StatefulWidget {
  // 비밀번호 변경 화면 진입 시 확보한 회원번호
  final String expectedMemberId;

  // 비밀번호 변경 화면 진입 시 확보한 JWT
  final String expectedToken;

  const PasswordChangeScreen({
    super.key,
    required this.expectedMemberId,
    required this.expectedToken,
  });

  @override
  State<PasswordChangeScreen> createState() => _PasswordChangeScreenState();
}

class _PasswordChangeScreenState extends State<PasswordChangeScreen> {
  // ==========================================
  // 153-15-6-4-5-8-2-1단계:
  // 기존 할미샵 화면 디자인 색상
  // ==========================================

  static const Color _primaryColor = Color(0xFF244C3A);

  static const Color _backgroundColor = Color(0xFFF8F4E9);

  // ==========================================
  // 153-15-6-4-5-8-3-1단계:
  // 비밀번호 입력 Controller
  // ==========================================

  final TextEditingController _currentPasswordController =
      TextEditingController();

  final TextEditingController _newPasswordController = TextEditingController();

  final TextEditingController _confirmPasswordController =
      TextEditingController();

  // ==========================================
  // 153-15-6-4-5-8-5-1단계:
  // 비밀번호 변경 API 및 요청 상태 관리
  // ==========================================

  final AuthService _authService = AuthService();

  // 비밀번호 변경 요청 진행 여부
  bool _isSubmitting = false;

  // 재로그인 필요 상태
  bool _requiresReLogin = false;

  // 기존 로그인 세션 변경 여부
  bool _isSessionChanged = false;

  // 서버 처리 결과 안내
  String? _submitMessage;

  // 서버 처리 결과 성공 여부
  bool _isSubmitSuccess = false;

  // 각 비밀번호 입력 필드의 독립적인 숨김 상태
  bool _obscureCurrentPassword = true;
  bool _obscureNewPassword = true;
  bool _obscureConfirmPassword = true;
  // ==========================================
  // 153-15-6-4-5-8-4-3단계:
  // 비밀번호 실시간 입력 상태 갱신
  // ==========================================

  // ==========================================
  // 153-15-6-4-5-8-6-1단계:
  // 입력값 수정 시 이전 서버 오류 안내 해제
  //
  // 재로그인 및 세션 보호 상태 유지
  // ==========================================

  void _onPasswordChanged(String value) {
    if (!mounted || _isSubmitting || _requiresReLogin || _isSessionChanged) {
      return;
    }

    setState(() {
      _submitMessage = null;
      _isSubmitSuccess = false;
    });
  }

  // ==========================================
  // 현재 비밀번호와 신규 비밀번호 동일 여부
  // ==========================================

  String? get _differentPasswordError {
    final currentPassword = _currentPasswordController.text;

    final newPassword = _newPasswordController.text;

    if (currentPassword.isEmpty || newPassword.isEmpty) {
      return null;
    }

    return PasswordPolicyValidator.validateDifferentPassword(
      currentPassword: currentPassword,
      newPassword: newPassword,
    );
  }

  // ==========================================
  // 비밀번호 확인 일치 여부
  // ==========================================

  String? get _confirmPasswordError {
    final newPassword = _newPasswordController.text;

    final confirmPassword = _confirmPasswordController.text;

    if (confirmPassword.isEmpty) {
      return null;
    }

    return PasswordPolicyValidator.validatePasswordConfirmation(
      password: newPassword,
      confirmation: confirmPassword,
    );
  }

  // ==========================================
  // 153-15-6-4-5-8-4-5단계:
  // 비밀번호 변경 버튼 활성화 조건
  // ==========================================

  // ==========================================
  // 153-15-6-4-5-8-5-1단계:
  // 비밀번호 변경 가능 여부 및 중복 요청 보호
  // ==========================================

  bool get _canChangePassword {
    if (_isSubmitting || _requiresReLogin || _isSessionChanged) {
      return false;
    }

    return PasswordPolicyValidator.canChangePassword(
      currentPassword: _currentPasswordController.text,
      newPassword: _newPasswordController.text,
      confirmPassword: _confirmPasswordController.text,
    );
  }

  // ==========================================
  // 153-15-6-4-5-8-6-1단계:
  // 서버 처리 결과별 안내 제목
  // ==========================================

  String get _submitMessageTitle {
    if (_isSessionChanged) {
      return '로그인 정보가 변경되었습니다';
    }

    if (_isSubmitSuccess) {
      return '비밀번호 변경 완료';
    }

    if (_requiresReLogin) {
      return '다시 로그인이 필요합니다';
    }

    return '비밀번호 변경 안내';
  }

  // ==========================================
  // 153-15-6-4-5-8-5-1단계:
  // 민감한 비밀번호 입력값 초기화
  // ==========================================

  void _clearPasswordInputs() {
    _currentPasswordController.clear();
    _newPasswordController.clear();
    _confirmPasswordController.clear();

    _obscureCurrentPassword = true;
    _obscureNewPassword = true;
    _obscureConfirmPassword = true;
  }

  // ==========================================
  // 153-15-6-4-5-8-4-5단계:
  // 비밀번호 변경 취소
  // ==========================================

  void _handleCancel() {
    if (!mounted || _isSubmitting || _requiresReLogin) {
      return;
    }

    FocusScope.of(context).unfocus();

    Navigator.of(context).maybePop();
  }

  // ==========================================
  // 153-15-6-4-5-8-4-5단계:
  // 비밀번호 변경 버튼 처리
  //
  // 현재 단계에서는 최종 입력 검증만 수행
  // 다음 단계에서 기존 AuthService 연동
  // ==========================================

  // ==========================================
  // 153-15-6-4-5-8-5-1단계:
  // 기존 AuthService 비밀번호 변경 API 연동
  //
  // 입력 원문 유지
  // 요청 대상 회원 및 JWT 고정
  // 중복 요청 차단
  // 자동 재요청 금지
  // 민감정보 로그 출력 금지
  // ==========================================

  Future<void> _handlePasswordChange() async {
    if (!mounted || !_canChangePassword) {
      return;
    }

    FocusScope.of(context).unfocus();

    // 요청 대상 비밀번호 원문 고정
    final request = PasswordChangeRequest(
      currentPassword: _currentPasswordController.text,
      newPassword: _newPasswordController.text,
      confirmPassword: _confirmPasswordController.text,
    );

    // 서버 요청 시작 전 중복 요청 차단
    setState(() {
      _isSubmitting = true;
      _submitMessage = null;
      _isSubmitSuccess = false;
    });

    try {
      final response = await _authService.changePassword(
        expectedMemberId: widget.expectedMemberId,
        expectedToken: widget.expectedToken,
        request: request,
      );

      if (!mounted) return;

      setState(() {
        if (response.isSuccess) {
          // 변경 성공 이후 기존 JWT 재사용 차단
          _requiresReLogin = true;
          _isSubmitSuccess = true;

          _submitMessage = '비밀번호가 변경되었습니다. 다시 로그인해주세요.';

          _clearPasswordInputs();
        } else if (response.requiresAuthentication ||
            response.code == PasswordChangeResultCode.unknown) {
          // 인증 오류 및 확인되지 않은 응답 보호
          _requiresReLogin = true;

          _submitMessage = '안전한 서비스 이용을 위해 다시 로그인해주세요.';

          _clearPasswordInputs();
        } else {
          // 일반적인 비밀번호 변경 실패
          _submitMessage = response.message;
        }
      });
    } on PasswordException catch (error) {
      if (!mounted) return;

      final bool requiresReLogin = _authService.requiresPasswordReLogin(
        expectedMemberId: widget.expectedMemberId,
        expectedToken: widget.expectedToken,
      );

      setState(() {
        _submitMessage = error.message;

        if (error.type == PasswordErrorType.sessionChanged) {
          _isSessionChanged = true;
          _clearPasswordInputs();
        } else if (requiresReLogin ||
            error.type == PasswordErrorType.authenticationRequired ||
            error.type == PasswordErrorType.reLoginRequired ||
            error.type == PasswordErrorType.changeResultUnknown ||
            error.type == PasswordErrorType.conflict ||
            error.type == PasswordErrorType.serviceUnavailable) {
          _requiresReLogin = true;
          _clearPasswordInputs();
        }
      });
    } catch (_) {
      if (!mounted) return;

      // 예상하지 못한 오류 발생 시
      // 변경 결과를 임의로 실패 처리하지 않음
      // 변경 요청 반복 차단

      setState(() {
        _requiresReLogin = true;

        _submitMessage =
            '비밀번호 변경 결과를 확인할 수 없습니다. '
            '변경 요청을 반복하지 말고 다시 로그인하여 확인해주세요.';

        _clearPasswordInputs();
      });
    } finally {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
        });
      }
    }
  }

  // ==========================================
  // 153-15-6-4-5-8-3-1단계:
  // 비밀번호 입력 리소스 정리
  // ==========================================

  @override
  void dispose() {
    _currentPasswordController.dispose();
    _newPasswordController.dispose();
    _confirmPasswordController.dispose();

    super.dispose();
  }

  // ==========================================
  // 153-15-6-4-5-8-2-1단계:
  // 비밀번호 변경 상단 안내 영역
  // ==========================================

  Widget _buildHeader() {
    return Column(
      children: [
        Container(
          width: 76,
          height: 76,
          decoration: const BoxDecoration(
            color: Color(0xFFE3EBE2),
            shape: BoxShape.circle,
          ),
          child: const Icon(
            Icons.security_rounded,
            size: 40,
            color: _primaryColor,
          ),
        ),

        const SizedBox(height: 20),

        const Text(
          '소중한 내 정보 보호하기',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w700,
            color: _primaryColor,
          ),
        ),

        const SizedBox(height: 12),

        const Text(
          '안전한 서비스 이용을 위해\n'
          '비밀번호를 변경해주세요.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14, height: 1.6, color: Color(0xFF666666)),
        ),
      ],
    );
  }

  // ==========================================
  // 153-15-6-4-5-8-3-1단계:
  // 공통 비밀번호 입력 필드
  //
  // 원본 문자열 유지
  // 자동 교정 및 추천 입력 비활성화
  // 한글 입력 허용
  // 개별 비밀번호 표시 및 숨김
  // ==========================================

  Widget _buildPasswordField({
    required Key fieldKey,
    required Key visibilityKey,
    required String label,
    required String hint,
    required TextEditingController controller,
    required bool obscureText,
    required VoidCallback onToggleVisibility,
    required TextInputAction textInputAction,
  }) {
    return TextField(
      key: fieldKey,
      controller: controller,
      obscureText: obscureText,

      // 153-15-6-4-5-8-5-1단계:
      // 서버 요청 및 인증 보호 상태에서 입력 차단
      enabled: !_isSubmitting && !_requiresReLogin && !_isSessionChanged,

      // 153-15-6-4-5-8-4-3단계:
      // 비밀번호 입력 변경 시 실시간 검증
      onChanged: _onPasswordChanged,

      keyboardType: TextInputType.visiblePassword,
      textInputAction: textInputAction,
      textCapitalization: TextCapitalization.none,

      autocorrect: false,
      enableSuggestions: false,
      enableIMEPersonalizedLearning: false,

      maxLines: 1,

      style: const TextStyle(fontSize: 15),

      decoration: InputDecoration(
        labelText: label,
        hintText: hint,

        labelStyle: const TextStyle(fontSize: 15, color: _primaryColor),

        hintStyle: const TextStyle(fontSize: 13, color: Color(0xFF999999)),

        filled: true,
        fillColor: Colors.white,

        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 18,
        ),

        prefixIcon: const Icon(Icons.lock_outline, color: _primaryColor),

        suffixIcon: IconButton(
          key: visibilityKey,

          tooltip: obscureText ? '비밀번호 표시' : '비밀번호 숨기기',

          onPressed: _isSubmitting || _requiresReLogin || _isSessionChanged
              ? null
              : onToggleVisibility,

          icon: Icon(
            obscureText
                ? Icons.visibility_outlined
                : Icons.visibility_off_outlined,
            color: _primaryColor,
          ),
        ),

        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: Color(0xFFE2DED6)),
        ),

        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: Color(0xFFE2DED6)),
        ),

        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: _primaryColor, width: 1.7),
        ),
      ),
    );
  }

  // ==========================================
  // 153-15-6-4-5-8-4-3단계:
  // 개별 비밀번호 정책 충족 여부 표시
  // ==========================================

  Widget _buildPolicyItem({
    required String label,
    required bool isSatisfied,
    required bool hasInput,
  }) {
    final bool showSatisfied = hasInput && isSatisfied;

    final Color itemColor = showSatisfied
        ? _primaryColor
        : const Color(0xFF777777);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),

      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            showSatisfied
                ? Icons.check_circle_rounded
                : Icons.radio_button_unchecked,
            size: 18,
            color: showSatisfied ? _primaryColor : const Color(0xFFB0B0A9),
          ),

          const SizedBox(width: 8),

          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                height: 1.4,
                color: itemColor,
                fontWeight: showSatisfied ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // 153-15-6-4-5-8-4-3단계:
  // 신규 비밀번호 실시간 정책 표시
  // ==========================================

  Widget _buildPasswordPolicyGuide() {
    final String password = _newPasswordController.text;

    final bool hasInput = password.isNotEmpty;

    return Column(
      key: const Key('password_policy_guide'),

      crossAxisAlignment: CrossAxisAlignment.start,

      children: [
        const Text(
          '새 비밀번호 설정 조건',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: _primaryColor,
          ),
        ),

        const SizedBox(height: 8),

        _buildPolicyItem(
          label:
              '${PasswordPolicyValidator.minLength}글자 이상 · '
              'UTF-8 기준 '
              '${PasswordPolicyValidator.maxBytes}바이트 이하',

          isSatisfied:
              PasswordPolicyValidator.hasMinimumLength(password) &&
              PasswordPolicyValidator.hasValidByteLength(password),

          hasInput: hasInput,
        ),

        _buildPolicyItem(
          label: '영문 1개 이상 포함',
          isSatisfied: PasswordPolicyValidator.hasLetter(password),
          hasInput: hasInput,
        ),

        _buildPolicyItem(
          label: '숫자 1개 이상 포함',
          isSatisfied: PasswordPolicyValidator.hasNumber(password),
          hasInput: hasInput,
        ),

        _buildPolicyItem(
          label: '특수문자 1개 이상 포함',
          isSatisfied: PasswordPolicyValidator.hasSpecialCharacter(password),
          hasInput: hasInput,
        ),

        _buildPolicyItem(
          label: '앞뒤 공백 및 사용할 수 없는 문자 없음',
          isSatisfied: PasswordPolicyValidator.hasValidCharacters(password),
          hasInput: hasInput,
        ),
      ],
    );
  }

  // ==========================================
  // 153-15-6-4-5-8-4-3단계:
  // 입력 오류 및 확인 메시지 공통 표시
  // ==========================================

  Widget _buildValidationMessage({
    required String message,
    required bool isError,
  }) {
    final Color messageColor = isError
        ? const Color(0xFFB44232)
        : _primaryColor;

    return Padding(
      padding: const EdgeInsets.only(top: 8, left: 4, right: 4),

      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            isError ? Icons.error_outline : Icons.check_circle_outline,
            size: 16,
            color: messageColor,
          ),

          const SizedBox(width: 6),

          Expanded(
            child: Text(
              message,
              style: TextStyle(fontSize: 12, height: 1.4, color: messageColor),
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // 153-15-6-4-5-8-4-3단계:
  // 확인 비밀번호 실시간 일치 여부 표시
  // ==========================================

  Widget _buildConfirmationMessage() {
    if (_confirmPasswordController.text.isEmpty) {
      return const SizedBox.shrink();
    }

    final String? error = _confirmPasswordError;

    return _buildValidationMessage(
      message: error ?? '비밀번호가 일치합니다.',
      isError: error != null,
    );
  }
  // ==========================================
  // 153-15-6-4-5-8-3-1단계:
  // 비밀번호 입력 카드
  // ==========================================

  Widget _buildPasswordInputCard() {
    return Container(
      padding: const EdgeInsets.all(20),

      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2DED6)),
      ),

      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 현재 비밀번호
          _buildPasswordField(
            fieldKey: const Key('current_password_field'),
            visibilityKey: const Key('current_password_visibility'),
            label: '현재 비밀번호',
            hint: '현재 비밀번호 입력',
            controller: _currentPasswordController,
            obscureText: _obscureCurrentPassword,
            textInputAction: TextInputAction.next,

            onToggleVisibility: () {
              setState(() {
                _obscureCurrentPassword = !_obscureCurrentPassword;
              });
            },
          ),

          const SizedBox(height: 20),

          // 새 비밀번호
          _buildPasswordField(
            fieldKey: const Key('new_password_field'),
            visibilityKey: const Key('new_password_visibility'),
            label: '새 비밀번호',
            hint: '새 비밀번호 입력',
            controller: _newPasswordController,
            obscureText: _obscureNewPassword,
            textInputAction: TextInputAction.next,

            onToggleVisibility: () {
              setState(() {
                _obscureNewPassword = !_obscureNewPassword;
              });
            },
          ),

          // 153-15-6-4-5-8-4-3단계:
          // 현재 비밀번호와 동일한 신규 비밀번호 안내
          if (_differentPasswordError != null)
            _buildValidationMessage(
              message: _differentPasswordError!,
              isError: true,
            ),

          const SizedBox(height: 20),

          // 새 비밀번호 확인
          _buildPasswordField(
            fieldKey: const Key('confirm_password_field'),
            visibilityKey: const Key('confirm_password_visibility'),
            label: '새 비밀번호 확인',
            hint: '새 비밀번호 다시 입력',
            controller: _confirmPasswordController,
            obscureText: _obscureConfirmPassword,
            textInputAction: TextInputAction.done,

            onToggleVisibility: () {
              setState(() {
                _obscureConfirmPassword = !_obscureConfirmPassword;
              });
            },
          ),

          // 153-15-6-4-5-8-4-3단계:
          // 비밀번호 확인 일치 여부 표시
          _buildConfirmationMessage(),

          const SizedBox(height: 20),

          const Divider(color: Color(0xFFE2DED6), height: 1),

          const SizedBox(height: 20),

          // 신규 비밀번호 실시간 정책 표시
          _buildPasswordPolicyGuide(),
        ],
      ),
    );
  }

  // ==========================================
  // 153-15-6-4-5-8-4-5단계:
  // 취소 및 비밀번호 변경 버튼
  // ==========================================

  Widget _buildActionButtons() {
    return Row(
      children: [
        // 취소 버튼
        Expanded(
          flex: 1,

          child: OutlinedButton(
            key: const Key('password_change_cancel_button'),

            onPressed: _isSubmitting || _requiresReLogin ? null : _handleCancel,

            style: OutlinedButton.styleFrom(
              foregroundColor: _primaryColor,

              minimumSize: const Size(0, 52),

              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),

              side: const BorderSide(color: _primaryColor),

              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),

            child: const Text(
              '취소',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
          ),
        ),

        const SizedBox(width: 12),

        // 비밀번호 변경 버튼
        Expanded(
          flex: 2,

          child: ElevatedButton(
            key: const Key('password_change_submit_button'),

            // 모든 입력 조건 충족 시에만 활성화
            onPressed: _canChangePassword ? _handlePasswordChange : null,

            style: ElevatedButton.styleFrom(
              backgroundColor: _primaryColor,
              foregroundColor: Colors.white,

              disabledBackgroundColor: const Color(0xFFDADDD7),

              disabledForegroundColor: const Color(0xFF92978F),

              minimumSize: const Size(0, 52),

              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),

              elevation: 0,

              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),

            child: _isSubmitting
                ? const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: _primaryColor,
                        ),
                      ),

                      SizedBox(width: 8),

                      Flexible(
                        child: Text(
                          '변경 중...',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  )
                : const Text(
                    '비밀번호 변경',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
          ),
        ),
      ],
    );
  }

  // ==========================================
  // 153-15-6-4-5-8-6-1단계:
  // 서버 응답 및 인증 보호 상태 안내 카드
  // ==========================================

  Widget _buildSubmitMessageCard() {
    final message = _submitMessage;

    if (message == null) {
      return const SizedBox.shrink();
    }

    final Color messageColor = _isSubmitSuccess
        ? _primaryColor
        : _requiresReLogin || _isSessionChanged
        ? const Color(0xFF94601E)
        : const Color(0xFFB44232);

    final Color backgroundColor = _isSubmitSuccess
        ? const Color(0xFFEAF2E8)
        : _requiresReLogin || _isSessionChanged
        ? const Color(0xFFFFF4E3)
        : const Color(0xFFFFF1EF);

    final IconData messageIcon = _isSubmitSuccess
        ? Icons.check_circle_outline
        : _requiresReLogin || _isSessionChanged
        ? Icons.security_rounded
        : Icons.error_outline;

    return Semantics(
      liveRegion: true,

      child: Container(
        key: const Key('password_change_result_card'),

        padding: const EdgeInsets.all(16),

        decoration: BoxDecoration(
          color: backgroundColor,

          borderRadius: BorderRadius.circular(12),

          border: Border.all(color: messageColor.withValues(alpha: 0.25)),
        ),

        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,

          children: [
            Icon(messageIcon, color: messageColor, size: 24),

            const SizedBox(width: 12),

            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,

                children: [
                  Text(
                    _submitMessageTitle,

                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: messageColor,
                    ),
                  ),

                  const SizedBox(height: 8),

                  Text(
                    message,

                    style: TextStyle(
                      fontSize: 13,
                      height: 1.5,
                      color: messageColor,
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

  // ==========================================
  // 153-15-6-4-5-8-2-1단계:
  // 비밀번호 변경 기본 콘텐츠
  //
  // 이후 단계에서 입력 필드 및 버튼 추가
  // ==========================================
  Widget _buildContent() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildHeader(),

        const SizedBox(height: 32),

        _buildPasswordInputCard(),

        // 153-15-6-4-5-8-5-1단계:
        // 비밀번호 변경 서버 응답 안내
        // 153-15-6-4-5-8-6-1단계:
        // 서버 처리 결과 전용 안내 카드
        if (_submitMessage != null) ...[
          const SizedBox(height: 16),

          _buildSubmitMessageCard(),
        ],

        const SizedBox(height: 24),

        _buildActionButtons(),
      ],
    );
  }

  // ==========================================
  // 153-15-6-4-5-8-2-1단계:
  // 모바일 및 웹 공통 반응형 화면
  // ==========================================

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // 153-15-6-4-5-8-5-1단계:
      // 변경 요청 및 재로그인 필요 상태에서 이탈 차단
      canPop: !_isSubmitting && !_requiresReLogin,

      child: Scaffold(
        backgroundColor: _backgroundColor,

        resizeToAvoidBottomInset: true,

        appBar: AppBar(
          title: const Text('비밀번호 변경'),
          backgroundColor: _primaryColor,
          foregroundColor: Colors.white,
          centerTitle: true,
          elevation: 0,
        ),

        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),

              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 32, 24, 32),

                child: _buildContent(),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
