import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'auth_service.dart';

// ==========================================
// 153-15-4-1-3-2단계:
// 웹 관리자 실시간 알림 세션 보호
//
// 153-15-4-1-6-4-5-1단계:
// 운영 환경과 자동 테스트 환경 분리
// ==========================================

enum AdminNotificationSessionStatus {
  valid,
  changed,
  forbidden,
  unavailable,
  unsupported,
}

class AdminNotificationSession {
  final String memberId;
  final String token;

  // 세션 생성 당시의 웹 실행 환경
  final bool _isWebEnvironment;

  const AdminNotificationSession._({
    required this.memberId,
    required this.token,
    required bool isWebEnvironment,
  }) : _isWebEnvironment = isWebEnvironment;

  // ==========================================
  // 실제 운영용 관리자 로그인 세션 확보
  //
  // 기존 로그인 및 Polling 서비스에서 사용
  // 실제 웹 환경에서만 실행 가능
  // ==========================================

  static Future<AdminNotificationSession?> capture({
    required String expectedMemberId,
    required String expectedToken,
  }) {
    return _capture(
      expectedMemberId: expectedMemberId,
      expectedToken: expectedToken,
      isWebEnvironment: kIsWeb,
    );
  }

  // ==========================================
  // 자동 테스트 전용 관리자 세션 확보
  //
  // 실제 운영 코드에서는 호출하지 않음
  // ==========================================

  @visibleForTesting
  static Future<AdminNotificationSession?> captureForTesting({
    required String expectedMemberId,
    required String expectedToken,
    required bool isWebEnvironment,
  }) {
    return _capture(
      expectedMemberId: expectedMemberId,
      expectedToken: expectedToken,
      isWebEnvironment: isWebEnvironment,
    );
  }

  // ==========================================
  // 공통 관리자 세션 확보 로직
  // ==========================================

  static Future<AdminNotificationSession?> _capture({
    required String expectedMemberId,
    required String expectedToken,
    required bool isWebEnvironment,
  }) async {
    // 웹 이외 환경 차단
    if (!isWebEnvironment) {
      return null;
    }

    // 회원번호 형식 검증
    if (!RegExp(r'^[1-9][0-9]*$').hasMatch(expectedMemberId)) {
      return null;
    }

    // JWT 누락 검증
    if (expectedToken.trim().isEmpty) {
      return null;
    }

    // JWT 내부 회원번호 일치 검증
    if (AuthService.extractMemberIdFromJwt(expectedToken) != expectedMemberId) {
      return null;
    }

    // 최초 로그인 회원 및 JWT 고정
    final session = AdminNotificationSession._(
      memberId: expectedMemberId,
      token: expectedToken,
      isWebEnvironment: isWebEnvironment,
    );

    // 현재 저장된 인증정보와 비교
    final status = await session.validate();

    if (status != AdminNotificationSessionStatus.valid) {
      return null;
    }

    return session;
  }

  // ==========================================
  // 현재 로그인 세션 일치 여부 검증
  // ==========================================

  Future<AdminNotificationSessionStatus> validate() async {
    // 웹 전용 서비스 보호
    if (!_isWebEnvironment) {
      return AdminNotificationSessionStatus.unsupported;
    }

    try {
      final prefs = await SharedPreferences.getInstance();

      // 다른 브라우저 탭에서 변경된 인증정보 확인
      await prefs.reload();

      final currentMemberId = prefs.getString('member_id');

      final currentToken = prefs.getString('jwt_token');

      final currentRole = prefs.getString('member_role');

      // 최초 로그인 회원 및 JWT 일치 확인
      if (currentMemberId != memberId || currentToken != token) {
        return AdminNotificationSessionStatus.changed;
      }

      // 현재 관리자 권한 확인
      if (currentRole != 'ADMIN') {
        return AdminNotificationSessionStatus.forbidden;
      }

      // JWT 내부 회원번호 재확인
      if (AuthService.extractMemberIdFromJwt(token) != memberId) {
        return AdminNotificationSessionStatus.changed;
      }

      return AdminNotificationSessionStatus.valid;
    } catch (error) {
      // JWT 및 회원 개인정보는 로그에 출력하지 않음
      debugPrint(
        '⚠️ 관리자 알림 세션 확인 실패: '
        '${error.runtimeType}',
      );

      return AdminNotificationSessionStatus.unavailable;
    }
  }

  // ==========================================
  // 동일한 로그인 세션 비교
  // ==========================================

  bool matches({
    required String expectedMemberId,
    required String expectedToken,
  }) {
    return memberId == expectedMemberId && token == expectedToken;
  }
}
