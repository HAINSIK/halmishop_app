import 'dart:convert';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/user_model.dart';
import '../models/member_profile_model.dart';
// 153-15-6-4-5-7-2-2단계:
// 비밀번호 변경 및 권장 상태 관련 모델
import '../models/password_change_model.dart';
import '../models/password_status_model.dart';
import '../models/password_exception.dart';
import 'api_config.dart';

// ==========================================
// 153-15-6-4-4-10-3-1단계:
// 내 정보 조회 실패 유형
// ==========================================

enum MemberProfileErrorType {
  authenticationRequired,
  sessionChanged,
  accessDenied,
  serverError,
  networkError,
  timeout,
  invalidResponse,
  memberMismatch,
}

// ==========================================
// 153-15-6-4-4-10-3-1단계:
// 내 정보 조회 전용 예외
// ==========================================

class MemberProfileException implements Exception {
  final MemberProfileErrorType type;

  const MemberProfileException(this.type);

  String get message {
    switch (type) {
      case MemberProfileErrorType.authenticationRequired:
        return '로그인 정보를 확인해주세요.';

      case MemberProfileErrorType.sessionChanged:
        return '로그인 정보가 변경되었습니다. 다시 시도해주세요.';

      case MemberProfileErrorType.accessDenied:
        return '회원정보에 접근할 권한이 없습니다.';

      case MemberProfileErrorType.serverError:
        return '회원정보를 불러오지 못했습니다. 잠시 후 다시 시도해주세요.';

      case MemberProfileErrorType.networkError:
        return '네트워크 연결을 확인한 후 다시 시도해주세요.';

      case MemberProfileErrorType.timeout:
        return '응답 시간이 초과되었습니다. 다시 시도해주세요.';

      case MemberProfileErrorType.invalidResponse:
        return '회원정보를 확인할 수 없습니다.';

      case MemberProfileErrorType.memberMismatch:
        return '회원정보가 일치하지 않습니다. 다시 로그인해주세요.';
    }
  }

  @override
  String toString() => message;
}

class AuthService {
  String get baseUrl => '${ApiConfig.baseUrl}/api/members';

  // 5-7-4-1단계:
  // 인증정보 저장·갱신·삭제 공통 대기열
  static Future<void> _pendingAuthOperation = Future<void>.value();

  // ==========================================
  // 153-15-6-4-5-7-2-3단계:
  // 비밀번호 변경 중복 요청 보호
  //
  // AuthService 인스턴스 간 공통 적용
  // 비밀번호 변경 요청 동시 실행 방지
  // 기존 인증 작업 대기열과 독립
  // ==========================================

  static bool _passwordChangeInProgress = false;

  // ==========================================
  // 153-15-6-4-5-7-4-2단계:
  // 비밀번호 변경 이후 재로그인 필요 세션 관리
  //
  // 변경 성공 또는 결과 확인 불가 시
  // 기존 로그인 세션의 비밀번호 재요청 방지
  //
  // 회원번호 및 JWT 단위로 구분
  // 다른 회원 및 새로운 로그인 세션 보호
  // 메모리에서만 관리
  // SharedPreferences 추가 저장 금지
  // ==========================================

  static String? _passwordReLoginMemberId;
  static String? _passwordReLoginToken;

  // 153-15-5-6-5-10-4-6-5-6-10-5-9-6-5단계:
  // 위젯 테스트 간 인증 작업 대기열 분리
  // 실제 인증 작업이 진행 중일 때 호출하면 안 됨
  @visibleForTesting
  static void resetAuthOperationQueueForTesting() {
    _pendingAuthOperation = Future<void>.value();

    // ==========================================
    // 153-15-6-4-5-7-6-5-1단계:
    // 비밀번호 관련 자동 테스트 상태 초기화
    //
    // 테스트 간 중복 요청 상태 분리
    // 재로그인 필요 회원 및 JWT 상태 분리
    // ==========================================

    _passwordChangeInProgress = false;
    _passwordReLoginMemberId = null;
    _passwordReLoginToken = null;
  }

  // 인증정보 변경 작업 순차 실행
  static Future<T> _queueAuthOperation<T>(Future<T> Function() operation) {
    final operationTask = _pendingAuthOperation.then<T>((_) => operation());

    // 작업 실패 여부와 관계없이 다음 인증 작업 실행 허용
    _pendingAuthOperation = operationTask.then<void>(
      (_) {},
      onError: (Object error, StackTrace stackTrace) {
        debugPrint('⚠️ 인증정보 변경 작업 실패: ${error.runtimeType}');
      },
    );

    return operationTask;
  }

  // 153-12-7-13-9-6-5-8-3-4-5-2-6-4-4-5-2-2단계:
  // JWT Payload에서 회원번호 추출
  // 클라이언트 회원정보 일치 확인 전용
  static String? extractMemberIdFromJwt(String token) {
    try {
      // JWT는 Header.Payload.Signature 구조
      final parts = token.split('.');

      if (parts.length != 3 || parts.any((part) => part.isEmpty)) {
        return null;
      }

      // JWT Payload의 Base64URL 형식 디코딩
      final normalizedPayload = base64Url.normalize(parts[1]);

      final payloadBytes = base64Url.decode(normalizedPayload);

      final payloadJson = utf8.decode(payloadBytes);

      final payload = jsonDecode(payloadJson);

      // 정상 JSON 객체 여부 확인
      if (payload is! Map<String, dynamic>) {
        return null;
      }

      // Spring Boot JwtService의 subject 값 확인
      final subject = payload['sub'];

      if (subject is! String || subject.isEmpty) {
        return null;
      }

      // 정상적인 양수 회원번호 형식 확인
      if (!RegExp(r'^[1-9][0-9]*$').hasMatch(subject)) {
        return null;
      }

      return subject;
    } catch (error) {
      debugPrint('⚠️ JWT 회원번호 추출 실패: ${error.runtimeType}');

      return null;
    }
  }

  // 153-12-7-13-9-6-5-8-3-4-5-2-6-4-4-5-3-4-7-2-1단계:
  // 현재 로그인 회원번호 확보
  static Future<String?> captureOrderMemberId() async {
    try {
      final prefs = await SharedPreferences.getInstance();

      final memberId = prefs.getString('member_id');

      // 로그인 회원번호 누락 및 형식 확인
      if (memberId == null || !RegExp(r'^[1-9][0-9]*$').hasMatch(memberId)) {
        debugPrint('⚠️ 주문 회원번호 확인 실패');

        return null;
      }

      return memberId;
    } catch (error) {
      debugPrint('⚠️ 주문 회원번호 확보 실패: ${error.runtimeType}');

      return null;
    }
  }

  // 153-12-7-13-9-6-5-8-3-4-5-2-6-4-4-5-2-3단계:
  // 주문 회원과 일치하는 JWT 인증정보 확보
  static Future<String?> captureOrderToken({
    required String expectedMemberId,
  }) async {
    try {
      // 주문을 시작한 회원번호 형식 확인
      if (!RegExp(r'^[1-9][0-9]*$').hasMatch(expectedMemberId)) {
        debugPrint('⚠️ 주문 회원번호 형식 오류');
        return null;
      }

      final prefs = await SharedPreferences.getInstance();

      // 현재 저장된 회원번호와 JWT를 함께 확보
      final memberId = prefs.getString('member_id');
      final token = prefs.getString('jwt_token');

      // 인증정보 누락 확인
      if (memberId == null ||
          memberId.isEmpty ||
          token == null ||
          token.isEmpty) {
        debugPrint('⚠️ 주문 인증정보 누락');
        return null;
      }

      // 주문 시작 회원과 현재 로그인 회원 비교
      if (memberId != expectedMemberId) {
        debugPrint('⚠️ 주문 시작 회원과 현재 회원 불일치');
        return null;
      }

      // JWT 내부 회원번호 확인
      final tokenMemberId = extractMemberIdFromJwt(token);

      // JWT 회원번호와 주문 회원번호 비교
      if (tokenMemberId != expectedMemberId) {
        debugPrint('⚠️ 주문 회원과 JWT 회원 불일치');
        return null;
      }

      // 확인된 JWT 반환
      debugPrint('✅ 주문 회원과 JWT 회원 일치 확인');

      return token;
    } catch (error) {
      debugPrint('⚠️ 주문 인증정보 확보 실패: ${error.runtimeType}');

      return null;
    }
  }

  // ==========================================
  // 153-15-6-4-4-10-3-2단계:
  // 내 정보 조회 로그인 세션 일치 확인
  //
  // 공통 인증 대기열 내부에서 저장소 재조회
  // 회원번호 및 JWT 변경 여부 확인
  // 기존 인증정보 저장·삭제 없음
  // ==========================================

  Future<bool> _isMemberProfileSessionCurrent({
    required String expectedMemberId,
    required String expectedToken,
  }) async {
    // 조회 대상 회원번호 형식 확인
    if (!RegExp(r'^[1-9][0-9]*$').hasMatch(expectedMemberId)) {
      return false;
    }

    // 조회 대상 JWT 누락 및 회원번호 불일치 확인
    if (expectedToken.trim().isEmpty ||
        extractMemberIdFromJwt(expectedToken) != expectedMemberId) {
      return false;
    }

    // 기존 인증정보 변경 작업과 충돌 방지
    return await _queueAuthOperation<bool>(() async {
      final prefs = await SharedPreferences.getInstance();

      // 실제 저장된 최신 인증정보 재조회
      await prefs.reload();

      final currentMemberId = prefs.getString('member_id');
      final currentToken = prefs.getString('jwt_token');

      // 조회 시작 시점과 현재 로그인 세션 비교
      return currentMemberId == expectedMemberId &&
          currentToken == expectedToken;
    });
  }

  // ==========================================
  // 153-15-6-4-5-7-4-2단계:
  // 재로그인 필요 세션 등록
  //
  // 기존 로그인 세션에 대해서만 등록
  // 새로운 로그인 세션 보호
  // ==========================================

  Future<void> _markPasswordReLoginRequired({
    required String expectedMemberId,
    required String expectedToken,
  }) async {
    await _queueAuthOperation<void>(() async {
      final prefs = await SharedPreferences.getInstance();

      // 최신 로그인 인증정보 확인
      await prefs.reload();

      final currentMemberId = prefs.getString('member_id');

      final currentToken = prefs.getString('jwt_token');

      // 다른 회원 및 새로운 JWT 보호
      if (currentMemberId != expectedMemberId ||
          currentToken != expectedToken) {
        return;
      }

      // 재로그인이 필요한 기존 세션 등록
      _passwordReLoginMemberId = expectedMemberId;
      _passwordReLoginToken = expectedToken;
    });
  }

  // ==========================================
  // 153-15-6-4-5-7-4-5-1단계:
  // 비밀번호 변경 후 세션 종료 대상 확인
  //
  // 재로그인 필요 상태 확인
  // 현재 저장된 회원번호 및 JWT 확인
  // 다른 회원 및 새로운 로그인 세션 보호
  // 인증정보 변경 및 삭제 없음
  // ==========================================

  Future<bool> isPasswordReLoginSessionCurrent({
    required String expectedMemberId,
    required String expectedToken,
  }) async {
    // 1. 재로그인 필요 상태 확인
    if (!requiresPasswordReLogin(
      expectedMemberId: expectedMemberId,
      expectedToken: expectedToken,
    )) {
      return false;
    }

    // 2. 기존 로그인 세션 일치 확인
    final isSessionCurrent = await _isMemberProfileSessionCurrent(
      expectedMemberId: expectedMemberId,
      expectedToken: expectedToken,
    );

    if (!isSessionCurrent) {
      return false;
    }

    // 3. 비동기 작업 이후 재로그인 필요 상태 재확인
    return requiresPasswordReLogin(
      expectedMemberId: expectedMemberId,
      expectedToken: expectedToken,
    );
  }

  // ==========================================
  // 153-15-6-4-5-7-4-2단계:
  // 재로그인 필요 세션 일치 여부 확인
  //
  // 기존 세션만 차단
  // 새로운 로그인 세션 차단 금지
  // ==========================================

  bool requiresPasswordReLogin({
    required String expectedMemberId,
    required String expectedToken,
  }) {
    return _passwordReLoginMemberId == expectedMemberId &&
        _passwordReLoginToken == expectedToken;
  }

  // ==========================================
  // 153-15-6-4-5-7-4-2단계:
  // 재로그인 필요 상태 정리
  //
  // 지정된 세션과 일치하는 경우에만 정리
  // 다른 세션의 재로그인 필요 상태 보호
  // ==========================================

  void _clearPasswordReLoginRequirement({
    required String expectedMemberId,
    required String expectedToken,
  }) {
    if (!requiresPasswordReLogin(
      expectedMemberId: expectedMemberId,
      expectedToken: expectedToken,
    )) {
      return;
    }

    _passwordReLoginMemberId = null;
    _passwordReLoginToken = null;
  }

  // ==========================================
  // 153-15-6-4-5-7-4-3-3단계:
  // 비밀번호 변경 결과 불명확 상태 보호
  //
  // 서버에서 비밀번호 변경이 완료되었을
  // 가능성이 있으므로 기존 세션 재요청 차단
  //
  // 자동 재요청 금지
  // 새로운 로그인 세션 보호
  // ==========================================

  Future<void> _protectPasswordChangeSession({
    required String expectedMemberId,
    required String expectedToken,
  }) async {
    try {
      await _markPasswordReLoginRequired(
        expectedMemberId: expectedMemberId,
        expectedToken: expectedToken,
      );
    } catch (error) {
      // 저장소 조회 실패 시에도
      // 요청 대상 세션에 대한 메모리 보호 적용
      //
      // 새로운 세션의 보호 상태는 덮어쓰지 않음

      if (_passwordReLoginToken == null ||
          requiresPasswordReLogin(
            expectedMemberId: expectedMemberId,
            expectedToken: expectedToken,
          )) {
        _passwordReLoginMemberId = expectedMemberId;
        _passwordReLoginToken = expectedToken;
      }

      // 민감정보 출력 금지
      debugPrint(
        '비밀번호 변경 세션 보호 처리 오류: '
        '${error.runtimeType}',
      );
    }
  }

  // ==========================================
  // 153-15-6-4-5-7-2-4단계:
  // 로그인 회원 비밀번호 변경 API
  //
  // POST /api/members/change-password
  //
  // 요청 시작 회원 및 JWT 고정
  // 서버 요청 전후 로그인 세션 확인
  // 비밀번호 변경 중복 요청 보호
  // 기존 인증 대기열 중첩 호출 금지
  // 비밀번호 및 JWT 로그 출력 금지
  // 변경 요청 자동 재시도 금지
  // ==========================================

  Future<PasswordChangeResponse> changePassword({
    required String expectedMemberId,
    required String expectedToken,
    required PasswordChangeRequest request,
  }) async {
    // 1. 요청 대상 인증정보 형식 검증
    if (!RegExp(r'^[1-9][0-9]*$').hasMatch(expectedMemberId) ||
        expectedToken.trim().isEmpty ||
        extractMemberIdFromJwt(expectedToken) != expectedMemberId) {
      throw const PasswordException(PasswordErrorType.authenticationRequired);
    }

    // 2. 필수 입력값 확인
    //
    // 기존 비밀번호에 신규 정책 적용 금지
    // 실제 전송할 비밀번호 원문 변경 금지
    if (request.currentPassword.trim().isEmpty ||
        request.newPassword.trim().isEmpty ||
        request.confirmPassword.trim().isEmpty) {
      throw const PasswordException(PasswordErrorType.invalidRequest);
    }

    // ==========================================
    // 153-15-6-4-5-7-4-3-1단계:
    // 재로그인 필요 세션의 변경 요청 차단
    // ==========================================

    if (requiresPasswordReLogin(
      expectedMemberId: expectedMemberId,
      expectedToken: expectedToken,
    )) {
      throw const PasswordException(PasswordErrorType.reLoginRequired);
    }

    // 3. 비밀번호 변경 중복 요청 차단
    if (_passwordChangeInProgress) {
      throw const PasswordException(PasswordErrorType.requestInProgress);
    }

    _passwordChangeInProgress = true;

    // 서버 요청 시작 여부
    // 요청 이후 통신 오류 발생 시
    // 실제 비밀번호 변경 여부를 단정하지 않음
    bool requestStarted = false;

    try {
      // 4. 서버 요청 전 로그인 세션 확인
      final isSessionCurrentBeforeRequest =
          await _isMemberProfileSessionCurrent(
            expectedMemberId: expectedMemberId,
            expectedToken: expectedToken,
          );

      if (!isSessionCurrentBeforeRequest) {
        throw const PasswordException(PasswordErrorType.sessionChanged);
      }

      // 5. 서버 요청 정보 구성
      final uri = Uri.parse('$baseUrl/change-password');

      final requestBody = jsonEncode(request.toJson());

      // 6. 비밀번호 변경 API 요청
      //
      // 공통 인증 대기열 외부에서 통신
      // 기존 로그인 및 로그아웃 작업 보호
      // 자동 재요청 금지
      requestStarted = true;

      final response = await http
          .post(
            uri,
            headers: {
              'Authorization': 'Bearer $expectedToken',
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: requestBody,
          )
          .timeout(const Duration(seconds: 15));

      // HTTP 상태만 출력
      // 응답 본문 및 요청 정보 출력 금지
      debugPrint(
        '비밀번호 변경 HTTP 상태: '
        '${response.statusCode}',
      );

      // 7. 서버 응답 도착 후 로그인 세션 확인
      final isSessionCurrentAfterRequest = await _isMemberProfileSessionCurrent(
        expectedMemberId: expectedMemberId,
        expectedToken: expectedToken,
      );

      if (!isSessionCurrentAfterRequest) {
        throw const PasswordException(PasswordErrorType.sessionChanged);
      }

      // 8. HTTP 및 서버 응답 처리
      final result = _parsePasswordChangeResponse(response);

      // 9. 결과 반환 직전 로그인 세션 최종 확인
      final isSessionCurrentBeforeReturn = await _isMemberProfileSessionCurrent(
        expectedMemberId: expectedMemberId,
        expectedToken: expectedToken,
      );

      if (!isSessionCurrentBeforeReturn) {
        throw const PasswordException(PasswordErrorType.sessionChanged);
      }

      // ==========================================
      // 153-15-6-4-5-7-4-3-2단계:
      // 비밀번호 변경 성공 후 재로그인 필요 등록
      //
      // 서버에서 기존 JWT 무효화 완료
      // 기존 세션의 비밀번호 재요청 차단
      // 다른 회원 및 새로운 JWT 보호
      // ==========================================

      if (result.isSuccess) {
        await _markPasswordReLoginRequired(
          expectedMemberId: expectedMemberId,
          expectedToken: expectedToken,
        );

        // 재로그인 필요 상태 등록 이후
        // 로그인 세션 변경 여부 재확인
        final isSessionCurrentAfterMark = await _isMemberProfileSessionCurrent(
          expectedMemberId: expectedMemberId,
          expectedToken: expectedToken,
        );

        if (!isSessionCurrentAfterMark) {
          throw const PasswordException(PasswordErrorType.sessionChanged);
        }
      }

      // 10. 검증된 서버 응답 반환
      return result;
    } on PasswordException catch (error) {
      // ==========================================
      // 153-15-6-4-5-7-4-4-1단계:
      // 인증 만료 및 변경 결과 불명확 상태 보호
      // ==========================================

      if (requestStarted &&
          (error.type == PasswordErrorType.authenticationRequired ||
              error.type == PasswordErrorType.changeResultUnknown ||
              error.type == PasswordErrorType.serviceUnavailable ||
              error.type == PasswordErrorType.conflict)) {
        await _protectPasswordChangeSession(
          expectedMemberId: expectedMemberId,
          expectedToken: expectedToken,
        );
      }

      rethrow;
    } on TimeoutException {
      // 서버에서 변경이 완료되었을 가능성 보호
      if (requestStarted) {
        await _protectPasswordChangeSession(
          expectedMemberId: expectedMemberId,
          expectedToken: expectedToken,
        );
      }

      throw PasswordException(
        requestStarted
            ? PasswordErrorType.changeResultUnknown
            : PasswordErrorType.timeout,
      );
    } on http.ClientException {
      // 요청 전송 이후 통신 단절 보호
      if (requestStarted) {
        await _protectPasswordChangeSession(
          expectedMemberId: expectedMemberId,
          expectedToken: expectedToken,
        );
      }

      throw PasswordException(
        requestStarted
            ? PasswordErrorType.changeResultUnknown
            : PasswordErrorType.networkError,
      );
    } on FormatException {
      // 서버 응답 해석 실패 시
      // 실제 비밀번호 변경 여부 단정 금지
      if (requestStarted) {
        await _protectPasswordChangeSession(
          expectedMemberId: expectedMemberId,
          expectedToken: expectedToken,
        );
      }

      throw PasswordException(
        requestStarted
            ? PasswordErrorType.changeResultUnknown
            : PasswordErrorType.invalidResponse,
      );
    } catch (error) {
      // 예상하지 못한 오류 발생 시
      // 기존 로그인 세션 재요청 보호
      if (requestStarted) {
        await _protectPasswordChangeSession(
          expectedMemberId: expectedMemberId,
          expectedToken: expectedToken,
        );
      }

      // 예외 종류만 기록
      // 비밀번호 및 JWT 정보 출력 금지
      debugPrint(
        '비밀번호 변경 처리 오류: '
        '${error.runtimeType}',
      );

      throw PasswordException(
        requestStarted
            ? PasswordErrorType.changeResultUnknown
            : PasswordErrorType.serverError,
      );
    } finally {
      // 재로그인 필요 상태 등록 완료 이후
      // 비밀번호 변경 진행 중 상태 해제
      _passwordChangeInProgress = false;
    }
  }

  // ==========================================
  // 153-15-6-4-5-7-2-5단계:
  // 비밀번호 변경 HTTP 및 서버 응답 처리
  //
  // HTTP 상태와 서버 응답 code 동시 검증
  // 인증 오류 및 서버 충돌 별도 처리
  // 일반 문자열 응답 보호
  // 미확인 응답 성공 처리 금지
  // ==========================================

  PasswordChangeResponse _parsePasswordChangeResponse(http.Response response) {
    final statusCode = response.statusCode;

    // 1. 인증정보 만료 및 기존 JWT 무효화
    if (statusCode == 401) {
      throw const PasswordException(PasswordErrorType.authenticationRequired);
    }

    // 2. 접근 권한 없음
    if (statusCode == 403) {
      throw const PasswordException(PasswordErrorType.accessDenied);
    }

    // 3. 요청 횟수 제한
    // 향후 서버 요청 제한 기능 연동 대비
    if (statusCode == 429) {
      throw const PasswordException(PasswordErrorType.tooManyRequests);
    }

    // 4. 회원정보 처리 충돌
    // 서버 일반 문자열 응답 처리
    if (statusCode == 409) {
      throw const PasswordException(PasswordErrorType.conflict);
    }

    // 5. 서버 잠금 충돌 및 처리 지연
    if (statusCode == 503) {
      throw const PasswordException(PasswordErrorType.serviceUnavailable);
    }

    // 6. 서버 내부 오류
    // 실제 변경 완료 여부를 단정하지 않음
    if (statusCode >= 500) {
      throw const PasswordException(PasswordErrorType.changeResultUnknown);
    }

    // 7. 지원하지 않는 HTTP 응답 보호
    if (statusCode != 200 && statusCode != 400) {
      throw const PasswordException(PasswordErrorType.changeResultUnknown);
    }

    // 8. 서버 JSON 응답 변환
    dynamic decoded;

    try {
      decoded = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw PasswordException(
        statusCode == 400
            ? PasswordErrorType.invalidRequest
            : PasswordErrorType.changeResultUnknown,
      );
    }

    // 9. JSON 객체 형식 검증
    if (decoded is! Map<String, dynamic>) {
      throw PasswordException(
        statusCode == 400
            ? PasswordErrorType.invalidRequest
            : PasswordErrorType.changeResultUnknown,
      );
    }

    // 10. 비밀번호 변경 응답 Model 변환
    final PasswordChangeResponse result;

    try {
      result = PasswordChangeResponse.fromJson(decoded);
    } on FormatException {
      throw PasswordException(
        statusCode == 400
            ? PasswordErrorType.invalidRequest
            : PasswordErrorType.changeResultUnknown,
      );
    }

    // 11. HTTP 200 및 SUCCESS 동시 검증
    if (statusCode == 200) {
      if (result.isSuccess) {
        return result;
      }

      throw const PasswordException(PasswordErrorType.changeResultUnknown);
    }

    // 12. HTTP 400 서버 업무 오류 처리
    switch (result.code) {
      case PasswordChangeResultCode.invalidPasswordPolicy:
      case PasswordChangeResultCode.currentPasswordIncorrect:
      case PasswordChangeResultCode.samePassword:
        return result;

      case PasswordChangeResultCode.success:
        // HTTP 상태와 성공 코드 불일치
        throw const PasswordException(PasswordErrorType.changeResultUnknown);

      case PasswordChangeResultCode.authenticationRequired:
      case PasswordChangeResultCode.unknown:
        throw const PasswordException(PasswordErrorType.invalidResponse);
    }
  }

  // ==========================================
  // 153-15-6-4-5-7-3-1단계:
  // 비밀번호 변경 권장 상태 조회 API
  //
  // GET /api/members/password-status
  //
  // 관리자 및 일반 고객 공통 사용
  // 서버에서 계산한 권장 상태 그대로 사용
  // 권장기간 Flutter 내부 고정 금지
  // 조회 시작 회원 및 JWT 고정
  // 기존 인증정보 변경 및 삭제 없음
  // 개인정보 로컬 저장 금지
  // ==========================================

  Future<PasswordStatus> fetchPasswordStatus({
    required String expectedMemberId,
    required String expectedToken,
  }) async {
    try {
      // ==========================================
      // 153-15-6-4-5-7-4-4-2단계:
      // 재로그인 필요 세션의 권장 상태 조회 차단
      // ==========================================

      if (requiresPasswordReLogin(
        expectedMemberId: expectedMemberId,
        expectedToken: expectedToken,
      )) {
        throw const PasswordException(PasswordErrorType.reLoginRequired);
      }
      // 1. 조회 대상 인증정보 형식 검증
      if (!RegExp(r'^[1-9][0-9]*$').hasMatch(expectedMemberId) ||
          expectedToken.trim().isEmpty ||
          extractMemberIdFromJwt(expectedToken) != expectedMemberId) {
        throw const PasswordException(PasswordErrorType.authenticationRequired);
      }

      // ==========================================
      // 153-15-6-4-5-7-3-3단계:
      // 서버 요청 전 로그인 세션 확인
      // ==========================================

      final isSessionCurrentBeforeRequest =
          await _isMemberProfileSessionCurrent(
            expectedMemberId: expectedMemberId,
            expectedToken: expectedToken,
          );

      if (!isSessionCurrentBeforeRequest) {
        throw const PasswordException(PasswordErrorType.sessionChanged);
      }

      // 2. 비밀번호 변경 권장 상태 조회
      //
      // 기존 인증 대기열 외부에서 서버 통신
      // 기존 로그인 및 로그아웃 작업 보호

      final response = await http
          .get(
            Uri.parse('$baseUrl/password-status'),
            headers: {
              'Authorization': 'Bearer $expectedToken',
              'Accept': 'application/json',
            },
          )
          .timeout(const Duration(seconds: 15));

      // HTTP 상태만 로그에 출력
      // JWT 및 서버 응답 본문 출력 금지

      debugPrint(
        '비밀번호 변경 권장 상태 조회 HTTP 상태: '
        '${response.statusCode}',
      );

      // 3. 서버 응답 도착 후 로그인 세션 재확인

      final isSessionCurrentAfterRequest = await _isMemberProfileSessionCurrent(
        expectedMemberId: expectedMemberId,
        expectedToken: expectedToken,
      );

      if (!isSessionCurrentAfterRequest) {
        throw const PasswordException(PasswordErrorType.sessionChanged);
      }

      // ==========================================
      // 153-15-6-4-5-7-3-2단계:
      // HTTP 응답 및 서버 오류 처리
      // ==========================================

      switch (response.statusCode) {
        case 200:
          break;

        case 400:
          throw const PasswordException(PasswordErrorType.invalidRequest);

        case 401:
          // ==========================================
          // 153-15-6-4-5-7-4-4-3단계:
          // 권장 상태 조회 중 기존 JWT 인증 만료 보호
          // ==========================================

          await _protectPasswordChangeSession(
            expectedMemberId: expectedMemberId,
            expectedToken: expectedToken,
          );

          throw const PasswordException(
            PasswordErrorType.authenticationRequired,
          );

        case 403:
          throw const PasswordException(PasswordErrorType.accessDenied);

        case 409:
          throw const PasswordException(PasswordErrorType.conflict);

        case 429:
          throw const PasswordException(PasswordErrorType.tooManyRequests);

        case 503:
          throw const PasswordException(PasswordErrorType.serviceUnavailable);

        default:
          throw const PasswordException(PasswordErrorType.serverError);
      }

      // 4. 서버 JSON 응답 변환

      final decoded = jsonDecode(utf8.decode(response.bodyBytes));

      // JSON 객체 형식 검증

      if (decoded is! Map<String, dynamic>) {
        throw const PasswordException(PasswordErrorType.invalidResponse);
      }

      // 5. 비밀번호 변경 권장 상태 Model 변환
      //
      // Model 내부에서 필수 응답값 및
      // 날짜와 자료형 유효성 검증

      final passwordStatus = PasswordStatus.fromJson(decoded);

      // 6. 알 수 없는 서버 상태 보호
      //
      // 미확인 상태를 정상 상태로 처리하지 않음

      if (!passwordStatus.isKnownStatus) {
        throw const PasswordException(PasswordErrorType.invalidResponse);
      }

      // 7. 결과 반환 직전 로그인 세션 최종 확인

      final isSessionCurrentBeforeReturn = await _isMemberProfileSessionCurrent(
        expectedMemberId: expectedMemberId,
        expectedToken: expectedToken,
      );

      if (!isSessionCurrentBeforeReturn) {
        throw const PasswordException(PasswordErrorType.sessionChanged);
      }

      // 8. 검증된 서버 응답 반환
      //
      // SharedPreferences 저장 금지
      // 권장 상태 및 남은 일수 재계산 금지
      // 기존 인증정보 변경 및 삭제 없음

      return passwordStatus;
    } on PasswordException {
      rethrow;
    } on TimeoutException {
      throw const PasswordException(PasswordErrorType.timeout);
    } on http.ClientException {
      throw const PasswordException(PasswordErrorType.networkError);
    } on FormatException {
      throw const PasswordException(PasswordErrorType.invalidResponse);
    } catch (error) {
      // 예외 종류만 로그에 기록
      // 개인정보 및 JWT 정보 출력 금지

      debugPrint(
        '비밀번호 변경 권장 상태 조회 오류: '
        '${error.runtimeType}',
      );

      throw const PasswordException(PasswordErrorType.serverError);
    }
  }

  // ==========================================
  // 153-15-6-4-4-10-3-3단계:
  // 내 정보 조회 API 연동
  //
  // 조회 시작 회원 및 JWT 고정
  // 서버 요청 전후 로그인 세션 검증
  // 서버 응답 회원번호 일치 확인
  // 개인정보 로컬 저장 없음
  // 기존 인증정보 변경 및 삭제 없음
  // ==========================================

  Future<MemberProfile> fetchMemberProfile({
    required String expectedMemberId,
    required String expectedToken,
  }) async {
    try {
      // 1. 조회 대상 인증정보 형식 검증
      if (!RegExp(r'^[1-9][0-9]*$').hasMatch(expectedMemberId) ||
          expectedToken.trim().isEmpty ||
          extractMemberIdFromJwt(expectedToken) != expectedMemberId) {
        throw const MemberProfileException(
          MemberProfileErrorType.authenticationRequired,
        );
      }

      // 2. 서버 요청 전 로그인 세션 확인
      final isSessionCurrentBeforeRequest =
          await _isMemberProfileSessionCurrent(
            expectedMemberId: expectedMemberId,
            expectedToken: expectedToken,
          );

      if (!isSessionCurrentBeforeRequest) {
        throw const MemberProfileException(
          MemberProfileErrorType.sessionChanged,
        );
      }

      // 3. 내 정보 조회 API 요청
      // 서버 통신은 공통 인증 대기열 외부에서 진행
      final response = await http
          .get(
            Uri.parse('$baseUrl/me'),
            headers: {
              'Authorization': 'Bearer $expectedToken',
              'Accept': 'application/json',
            },
          )
          .timeout(const Duration(seconds: 15));

      // 개인정보 및 JWT는 로그에 출력하지 않음
      debugPrint('내 정보 조회 HTTP 상태: ${response.statusCode}');

      // 4. 서버 응답 도착 후 로그인 세션 재확인
      final isSessionCurrentAfterRequest = await _isMemberProfileSessionCurrent(
        expectedMemberId: expectedMemberId,
        expectedToken: expectedToken,
      );

      if (!isSessionCurrentAfterRequest) {
        throw const MemberProfileException(
          MemberProfileErrorType.sessionChanged,
        );
      }

      // 5. HTTP 응답 상태 확인
      if (response.statusCode == 401) {
        throw const MemberProfileException(
          MemberProfileErrorType.authenticationRequired,
        );
      }

      if (response.statusCode == 403) {
        throw const MemberProfileException(MemberProfileErrorType.accessDenied);
      }

      if (response.statusCode != 200) {
        throw const MemberProfileException(MemberProfileErrorType.serverError);
      }

      // 6. 서버 JSON 응답 변환
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));

      // JSON 객체 형식 확인
      if (decoded is! Map<String, dynamic>) {
        throw const MemberProfileException(
          MemberProfileErrorType.invalidResponse,
        );
      }

      // 회원정보 모델 내부 유효성 검증
      final profile = MemberProfile.fromJson(decoded);

      // 7. 서버 응답 회원번호와 조회 시작 회원번호 비교
      if (profile.memberId.toString() != expectedMemberId) {
        throw const MemberProfileException(
          MemberProfileErrorType.memberMismatch,
        );
      }

      // 8. 회원정보 반환 직전 최종 로그인 세션 확인
      final isSessionCurrentBeforeReturn = await _isMemberProfileSessionCurrent(
        expectedMemberId: expectedMemberId,
        expectedToken: expectedToken,
      );

      if (!isSessionCurrentBeforeReturn) {
        throw const MemberProfileException(
          MemberProfileErrorType.sessionChanged,
        );
      }

      debugPrint('✅ 내 정보 조회 및 회원번호 일치 확인');

      // SharedPreferences에 저장하지 않고 모델만 반환
      return profile;
    } on MemberProfileException {
      rethrow;
    } on TimeoutException {
      debugPrint('⚠️ 내 정보 조회 응답 시간 초과');

      throw const MemberProfileException(MemberProfileErrorType.timeout);
    } on FormatException {
      debugPrint('⚠️ 내 정보 조회 응답 형식 오류');

      throw const MemberProfileException(
        MemberProfileErrorType.invalidResponse,
      );
    } on http.ClientException {
      debugPrint('⚠️ 내 정보 조회 네트워크 오류');

      throw const MemberProfileException(MemberProfileErrorType.networkError);
    } catch (error) {
      debugPrint('⚠️ 내 정보 조회 실패: ${error.runtimeType}');

      throw const MemberProfileException(MemberProfileErrorType.serverError);
    }
  }

  // 휴대폰 인증번호 발송
  Future<bool> requestPhoneVerification(
    String phoneNumber, {
    String purpose = 'JOIN',
  }) async {
    try {
      final response = await http
          .post(
            Uri.parse('${ApiConfig.baseUrl}/api/phone-verification/request'),
            headers: {'Content-Type': 'application/json; charset=UTF-8'},
            body: jsonEncode({
              'phoneNumber': phoneNumber.trim(),
              'purpose': purpose,
            }),
          )
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        debugPrint('휴대폰 인증번호 발송 성공');
        return true;
      }

      debugPrint(
        '인증번호 발송 실패 (${response.statusCode}): '
        '${utf8.decode(response.bodyBytes)}',
      );
      return false;
    } catch (e) {
      debugPrint('휴대폰 인증번호 발송 통신 오류: $e');
      return false;
    }
  }

  // 휴대폰 인증번호 확인 및 일회용 토큰 발급
  Future<String?> confirmPhoneVerification(
    String phoneNumber,
    String code, {
    String purpose = 'JOIN',
  }) async {
    try {
      final response = await http
          .post(
            Uri.parse('${ApiConfig.baseUrl}/api/phone-verification/confirm'),
            headers: {'Content-Type': 'application/json; charset=UTF-8'},
            body: jsonEncode({
              'phoneNumber': phoneNumber.trim(),
              'purpose': purpose,
              'code': code.trim(),
            }),
          )
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        final data = jsonDecode(utf8.decode(response.bodyBytes));

        final token = data['verificationToken']?.toString();

        if (data['verified'] == true && token != null && token.isNotEmpty) {
          debugPrint('휴대폰 인증 성공');
          return token;
        }
      }

      debugPrint(
        '휴대폰 인증 실패 (${response.statusCode}): '
        '${utf8.decode(response.bodyBytes)}',
      );

      return null;
    } catch (e) {
      debugPrint('휴대폰 인증 확인 통신 오류: $e');
      return null;
    }
  }

  Future<bool> register(RegisterRequest request) async {
    try {
      final response = await http
          .post(
            Uri.parse('$baseUrl/join'),
            headers: {'Content-Type': 'application/json; charset=UTF-8'},
            body: jsonEncode(request.toJson()),
          )
          .timeout(const Duration(seconds: 15));
      return response.statusCode == 200 || response.statusCode == 201;
    } catch (e) {
      debugPrint('회원가입 통신 오류: $e');
      return false;
    }
  }

  Future<bool> login(LoginRequest request) async {
    try {
      final response = await http
          .post(
            Uri.parse('$baseUrl/login'),
            headers: {'Content-Type': 'application/json; charset=UTF-8'},
            body: jsonEncode(request.toJson()),
          )
          .timeout(const Duration(seconds: 15));

      if (response.statusCode != 200) {
        debugPrint(
          '로그인 실패 (${response.statusCode}): ${utf8.decode(response.bodyBytes)}',
        );
        return false;
      }

      final Map<String, dynamic> data = jsonDecode(
        utf8.decode(response.bodyBytes),
      );
      final token = data['token']?.toString() ?? '';
      final memberId = data['memberId']?.toString() ?? '';
      final role = data['role']?.toString() ?? 'CUSTOMER';
      if (token.isEmpty || memberId.isEmpty) {
        debugPrint('로그인 응답에 token/memberId가 없습니다. 서버 응답 형식을 확인하세요.');
        return false;
      }

      // 로그인 응답 회원번호 형식 확인
      if (!RegExp(r'^[1-9][0-9]*$').hasMatch(memberId)) {
        debugPrint('⚠️ 로그인 응답 회원번호 형식 오류');
        return false;
      }

      // 로그인 응답 회원번호와 JWT 내부 회원번호 일치 확인
      final tokenMemberId = extractMemberIdFromJwt(token);

      if (tokenMemberId != memberId) {
        debugPrint('⚠️ 로그인 응답 회원번호와 JWT 회원번호 불일치');
        return false;
      }

      debugPrint('✅ 로그인 응답 회원번호와 JWT 일치 확인');

      // 로그인 인증정보 저장 및 저장 실패 보호
      return await _queueAuthOperation<bool>(() async {
        final prefs = await SharedPreferences.getInstance();

        try {
          // 이전 JWT를 먼저 제거하여 불완전한 인증정보 사용 방지
          final tokenRemoved = await prefs.remove('jwt_token');

          if (!tokenRemoved) {
            throw StateError('이전 JWT 제거 실패');
          }

          final memberIdSaved = await prefs.setString('member_id', memberId);

          final memberRoleSaved = await prefs.setString('member_role', role);

          final memberNameSaved = await prefs.setString(
            'member_name',
            data['name']?.toString() ?? '',
          );

          if (!memberIdSaved || !memberRoleSaved || !memberNameSaved) {
            throw StateError('로그인 회원정보 저장 실패');
          }

          // 회원정보 저장이 완료된 후 JWT 저장
          final tokenSaved = await prefs.setString('jwt_token', token);

          if (!tokenSaved) {
            throw StateError('로그인 JWT 저장 실패');
          }

          debugPrint('✅ 로그인 인증정보 저장 완료');

          return true;
        } catch (error) {
          debugPrint('⚠️ 로그인 인증정보 저장 실패: ${error.runtimeType}');

          // 불완전하게 저장된 로그인 인증정보 정리
          // 이미 대기열 내부이므로 내부 정리 함수 직접 호출
          try {
            await _clearAuthInfo();
          } catch (cleanupError) {
            debugPrint(
              '⚠️ 로그인 인증정보 정리 실패: '
              '${cleanupError.runtimeType}',
            );
          }

          return false;
        }
      });
    } catch (e) {
      debugPrint('로그인 통신 오류: $e');
      return false;
    }
  }

  // SMS 인증 후 비밀번호 재설정
  Future<bool> resetPassword({
    required String phoneNumber,
    required String newPassword,
    required String verificationToken,
  }) async {
    try {
      final response = await http
          .post(
            Uri.parse('$baseUrl/reset-password'),
            headers: {'Content-Type': 'application/json; charset=UTF-8'},
            body: jsonEncode({
              'phoneNumber': phoneNumber.trim(),
              'newPassword': newPassword,
              'verificationToken': verificationToken,
            }),
          )
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        debugPrint('비밀번호 재설정 성공');
        return true;
      }

      debugPrint(
        '비밀번호 재설정 실패 (${response.statusCode}): '
        '${utf8.decode(response.bodyBytes)}',
      );

      return false;
    } catch (e) {
      debugPrint('비밀번호 재설정 통신 오류: $e');
      return false;
    }
  }

  Future<bool> hasSavedLogin() async {
    final prefs = await SharedPreferences.getInstance();

    final token = prefs.getString('jwt_token');
    final memberId = prefs.getString('member_id');

    if (token == null || token.isEmpty) {
      return false;
    }

    if (memberId == null || memberId.isEmpty) {
      return false;
    }

    return true;
  }

  // 5-7-4-3단계:
  // JWT 인증 확인 및 회원정보 갱신 충돌 보호
  Future<int?> checkSavedTokenStatus({
    required String expectedMemberId,
    required String expectedToken,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();

      // 현재 저장된 로그인 정보 확보
      final currentToken = prefs.getString('jwt_token');
      final currentMemberId = prefs.getString('member_id');

      // 서버 인증 요청에 사용할 회원번호 및 JWT 고정
      final token = expectedToken;
      final savedMemberId = expectedMemberId;

      // 서버 인증 요청 전 현재 로그인 정보 일치 확인
      if (currentToken != token || currentMemberId != savedMemberId) {
        debugPrint('⚠️ 서버 인증 요청 전 로그인 정보 변경');
        return null;
      }

      // 서버 인증 요청 정보 형식 확인
      if (token.trim().isEmpty ||
          !RegExp(r'^[1-9][0-9]*$').hasMatch(savedMemberId)) {
        debugPrint('⚠️ 서버 인증 요청 정보 누락 또는 형식 오류');
        return null;
      }

      // 저장된 회원번호와 JWT 회원번호 일치 확인
      final tokenMemberId = extractMemberIdFromJwt(token);

      if (tokenMemberId != savedMemberId) {
        debugPrint('⚠️ 저장된 회원번호와 JWT 회원번호 불일치');
        return 401;
      }

      // 서버 통신은 공통 대기열 외부에서 진행
      final response = await http
          .get(
            Uri.parse('$baseUrl/auth-check'),
            headers: {'Authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 15));

      debugPrint('JWT 인증 확인 HTTP 상태: ${response.statusCode}');

      // 서버 응답 처리 및 회원정보 갱신 순차 실행
      return await _queueAuthOperation<int?>(() async {
        // 대기열 진입 후 현재 인증정보 다시 확인
        if (prefs.getString('jwt_token') != token ||
            prefs.getString('member_id') != savedMemberId) {
          debugPrint('⚠️ JWT 인증 확인 중 로그인 정보 변경');
          return null;
        }

        if (response.statusCode == 200) {
          final Map<String, dynamic> data = jsonDecode(
            utf8.decode(response.bodyBytes),
          );

          final memberId = data['memberId']?.toString() ?? '';
          final memberName = data['name']?.toString() ?? '';
          final memberRole = data['role']?.toString() ?? 'CUSTOMER';

          // 서버 응답 회원번호와 기존 인증정보 비교
          if (memberId != savedMemberId || memberId != tokenMemberId) {
            debugPrint('⚠️ JWT 인증 응답 회원번호 불일치');
            return 401;
          }

          // 회원 이름 갱신
          final memberNameSaved = await prefs.setString(
            'member_name',
            memberName,
          );

          // 회원정보 갱신 중 인증정보 변경 확인
          if (prefs.getString('jwt_token') != token ||
              prefs.getString('member_id') != savedMemberId) {
            debugPrint('⚠️ 회원정보 갱신 중 로그인 정보 변경');
            return null;
          }

          // 회원 권한 갱신
          final memberRoleSaved = await prefs.setString(
            'member_role',
            memberRole,
          );

          if (!memberNameSaved || !memberRoleSaved) {
            debugPrint('⚠️ 인증 확인 후 회원정보 저장 실패');
            return null;
          }

          // 최종 로그인 정보 일치 확인
          if (prefs.getString('jwt_token') != token ||
              prefs.getString('member_id') != savedMemberId) {
            debugPrint('⚠️ 인증 확인 완료 전 로그인 정보 변경');
            return null;
          }

          debugPrint('✅ JWT 인증 및 회원정보 갱신 완료');
        }

        return response.statusCode;
      });
    } catch (error) {
      debugPrint('⚠️ JWT 인증 확인 오류: ${error.runtimeType}');
      return null;
    }
  }

  // 5-7-4-4단계:
  // 로그아웃 시작 회원 및 JWT 일치 확인 후 인증정보 제거
  Future<bool> logoutIfSessionMatches({
    required String expectedMemberId,
    required String expectedToken,
  }) async {
    return await _queueAuthOperation<bool>(() async {
      // 로그아웃 대상 회원번호 형식 확인
      if (!RegExp(r'^[1-9][0-9]*$').hasMatch(expectedMemberId)) {
        debugPrint('⚠️ 로그아웃 대상 회원번호 형식 오류');
        return false;
      }

      // 로그아웃 대상 JWT 검증
      if (expectedToken.isEmpty ||
          extractMemberIdFromJwt(expectedToken) != expectedMemberId) {
        debugPrint('⚠️ 로그아웃 대상 JWT 불일치');
        return false;
      }

      final prefs = await SharedPreferences.getInstance();

      // ==========================================
      // 153-15-6-4-5-7-4-5-2단계:
      // 인증정보 삭제 직전 최신 저장소 재조회
      //
      // 기존 회원 및 JWT 일치 확인 강화
      // 새로운 로그인 세션 삭제 방지
      // ==========================================

      await prefs.reload();

      final currentMemberId = prefs.getString('member_id');
      final currentToken = prefs.getString('jwt_token');

      // 로그아웃 시작 시점과 현재 인증정보 비교
      if (currentMemberId != expectedMemberId ||
          currentToken != expectedToken) {
        debugPrint('⚠️ 로그아웃 처리 중 로그인 정보 변경');
        return false;
      }

      // 공통 대기열 내부에서 인증정보 제거
      await _clearAuthInfo();

      // ==========================================
      // 153-15-6-4-5-7-4-5-3단계:
      // 인증정보 삭제 성공 후 재로그인 상태 정리
      //
      // 삭제 대상 회원 및 JWT와 일치할 때만 정리
      // 다른 로그인 세션의 보호 상태 유지
      // 인증정보 삭제 실패 시 보호 상태 유지
      // ==========================================

      _clearPasswordReLoginRequirement(
        expectedMemberId: expectedMemberId,
        expectedToken: expectedToken,
      );

      debugPrint('✅ 로그아웃 대상 회원 인증정보 제거 완료');

      return true;
    });
  }

  // 5-7-4-7-2-3-4-2단계:
  // 공통 인증 대기열 내부에서 로그아웃 복구 처리
  Future<bool> recoverPendingLogout({
    required String expectedMemberId,
    required String expectedToken,
    required bool Function() isSessionCurrent,
  }) async {
    return await _queueAuthOperation<bool>(() async {
      // 복구 대상 회원 및 JWT 형식 확인
      if (!RegExp(r'^[1-9][0-9]*$').hasMatch(expectedMemberId) ||
          expectedToken.isEmpty ||
          extractMemberIdFromJwt(expectedToken) != expectedMemberId ||
          !isSessionCurrent()) {
        return false;
      }

      final prefs = await SharedPreferences.getInstance();

      // 공통 인증 대기열 내부에서 저장소 재조회
      await prefs.reload();

      if (!isSessionCurrent()) {
        return false;
      }

      final currentMemberId = prefs.getString('member_id');
      final currentToken = prefs.getString('jwt_token');

      // 다른 회원의 인증정보 보호
      if (currentMemberId != null && currentMemberId != expectedMemberId) {
        return false;
      }

      // 새로운 JWT 보호
      if (currentToken != null &&
          (currentToken != expectedToken ||
              currentMemberId != expectedMemberId)) {
        return false;
      }

      // 기존 인증정보 및 일부 남은 인증정보 정리
      await _clearAuthInfo();

      // 실제 삭제 결과 재확인
      await prefs.reload();

      if (!isSessionCurrent()) {
        return false;
      }

      // ==========================================
      // 153-15-6-4-5-7-4-5-4단계:
      // 로그아웃 복구 결과 확인 및
      // 재로그인 필요 상태 정리
      // ==========================================

      final isAuthInfoCleared =
          prefs.getString('jwt_token') == null &&
          prefs.getString('member_id') == null &&
          prefs.getString('member_role') == null &&
          prefs.getString('member_name') == null;

      // 인증정보 복구가 완전히 성공한 경우에만
      // 해당 세션의 재로그인 필요 상태 제거
      if (isAuthInfoCleared) {
        _clearPasswordReLoginRequirement(
          expectedMemberId: expectedMemberId,
          expectedToken: expectedToken,
        );
      }

      return isAuthInfoCleared;
    });
  }

  // 5-7-4-7-2-1-4-1단계:
  // 손상되거나 불완전한 로그인 인증정보 정리
  Future<bool> recoverInvalidAuthInfo({String? expectedMemberId}) async {
    return await _queueAuthOperation<bool>(() async {
      final prefs = await SharedPreferences.getInstance();

      // 실제 저장된 인증정보 다시 확인
      await prefs.reload();

      final memberId = prefs.getString('member_id');
      final token = prefs.getString('jwt_token');
      final memberRole = prefs.getString('member_role');
      final memberName = prefs.getString('member_name');

      // 로그아웃 복구 대상 회원 지정 보호
      if (expectedMemberId != null) {
        // 복구 대상 회원번호 형식 확인
        if (!RegExp(r'^[1-9][0-9]*$').hasMatch(expectedMemberId)) {
          return false;
        }

        // 새로운 JWT 또는 삭제되지 않은 JWT 보호
        if (token != null) {
          debugPrint('⚠️ JWT 존재: 로그아웃 복구 중단');

          return false;
        }

        // 다른 회원의 인증정보 삭제 방지
        if (memberId != null && memberId != expectedMemberId) {
          debugPrint('⚠️ 복구 대상 회원 불일치');

          return false;
        }
      }

      // 저장된 인증정보가 전혀 없는 경우
      if (memberId == null &&
          token == null &&
          memberRole == null &&
          memberName == null) {
        return true;
      }

      // 회원번호 형식 확인
      final hasValidMemberId =
          memberId != null && RegExp(r'^[1-9][0-9]*$').hasMatch(memberId);

      // JWT 구조 및 회원번호 일치 확인
      final hasMatchingToken =
          token != null &&
          token.isNotEmpty &&
          extractMemberIdFromJwt(token) == memberId;

      // 정상적인 형식의 인증정보는 삭제하지 않음
      if (hasValidMemberId && hasMatchingToken) {
        debugPrint('⚠️ 정상 형식의 인증정보 감지: 복구 삭제 중단');

        return false;
      }

      debugPrint('⚠️ 손상 또는 불완전 인증정보 감지');

      // 공통 대기열 내부에서 인증정보만 정리
      await _clearAuthInfo();

      debugPrint('✅ 손상된 로그인 인증정보 정리 완료');

      return true;
    });
  }

  // 5-7-4-7-2-3-1단계:
  // JWT 우선 제거 및 인증정보 일부 삭제 실패 보호
  Future<void> _clearAuthInfo() async {
    final prefs = await SharedPreferences.getInstance();

    // JWT를 가장 먼저 제거
    try {
      final tokenRemoved = await prefs.remove('jwt_token');

      if (!tokenRemoved) {
        throw StateError('JWT 제거 실패');
      }
    } catch (error) {
      debugPrint('⚠️ JWT 제거 실패: ${error.runtimeType}');

      // JWT 제거 실패 시 나머지 회원정보 삭제 중단
      rethrow;
    }

    // JWT 제거 성공 후 나머지 회원정보 정리
    final failedKeys = <String>[];

    const authKeys = ['member_id', 'member_role', 'member_name'];

    for (final key in authKeys) {
      try {
        final removed = await prefs.remove(key);

        if (!removed) {
          failedKeys.add(key);
        }
      } catch (error) {
        failedKeys.add(key);

        debugPrint(
          '⚠️ 인증정보 제거 오류: '
          '$key / ${error.runtimeType}',
        );
      }
    }

    // 인증정보 일부 삭제 실패 확인
    if (failedKeys.isNotEmpty) {
      debugPrint('⚠️ 인증정보 제거 실패: ${failedKeys.join(', ')}');

      throw StateError('로그인 인증정보 제거 실패');
    }

    debugPrint('✅ 로그인 인증정보 제거 완료');
  }
}
