import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/user_model.dart';
import 'api_config.dart';

class AuthService {
  String get baseUrl => '${ApiConfig.baseUrl}/api/members';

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
        try {
          await logout();
        } catch (cleanupError) {
          debugPrint(
            '⚠️ 로그인 인증정보 정리 실패: '
            '${cleanupError.runtimeType}',
          );
        }

        return false;
      }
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

  // JWT 인증 확인 및 회원정보 변경 충돌 보호
  Future<int?> checkSavedTokenStatus() async {
    try {
      final prefs = await SharedPreferences.getInstance();

      // 인증 확인 시작 시점의 로그인 정보 확보
      final token = prefs.getString('jwt_token');
      final savedMemberId = prefs.getString('member_id');

      if (token == null ||
          token.isEmpty ||
          savedMemberId == null ||
          savedMemberId.isEmpty) {
        debugPrint('⚠️ 저장된 로그인 인증정보가 없습니다.');
        return null;
      }

      // 저장된 회원번호와 JWT 회원번호 일치 확인
      final tokenMemberId = extractMemberIdFromJwt(token);

      if (tokenMemberId != savedMemberId) {
        debugPrint('⚠️ 저장된 회원번호와 JWT 회원번호 불일치');
        return 401;
      }

      final response = await http
          .get(
            Uri.parse('$baseUrl/auth-check'),
            headers: {'Authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 15));

      debugPrint('JWT 인증 확인 HTTP 상태: ${response.statusCode}');

      // 서버 응답 대기 중 로그인 정보 변경 여부 확인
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

        // 회원번호는 이미 일치하므로 다시 저장하지 않음
        // 회원 이름과 권한 정보만 갱신
        final memberNameSaved = await prefs.setString(
          'member_name',
          memberName,
        );

        // 회원정보 저장 중 로그인 변경 여부 확인
        if (prefs.getString('jwt_token') != token ||
            prefs.getString('member_id') != savedMemberId) {
          debugPrint('⚠️ 회원정보 갱신 중 로그인 정보 변경');
          return null;
        }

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
    } catch (error) {
      debugPrint('⚠️ JWT 인증 확인 오류: ${error.runtimeType}');

      return null;
    }
  }

  // 로그인 인증정보 제거 및 제거 실패 보호
  Future<void> logout() async {
    final prefs = await SharedPreferences.getInstance();

    final failedKeys = <String>[];

    // JWT를 우선 제거하고 나머지 회원정보 정리
    const authKeys = ['jwt_token', 'member_id', 'member_role', 'member_name'];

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

    // 인증정보 제거 실패 여부 확인
    if (failedKeys.isNotEmpty) {
      debugPrint('⚠️ 인증정보 제거 실패: ${failedKeys.join(', ')}');

      throw StateError('로그인 인증정보 제거 실패');
    }

    debugPrint('✅ 로그인 인증정보 제거 완료');
  }
}
