import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/admin_notification_model.dart';
import 'api_config.dart';

// ==========================================
// 153-15-4-1-2-1단계:
// 관리자 실시간 알림 API 통신 서비스
//
// 관리자 세션 JWT 명시적 전달
// 기준점 조회
// 신규 알림 페이지 조회
// 인증 및 권한 오류 구분
// 통신 실패 및 서버 응답 보호
// ==========================================

// ==========================================
// 관리자 알림 API 오류 유형
// ==========================================

enum AdminNotificationErrorType {
  // 로그인 정보 누락 또는 인증 실패
  unauthorized,

  // 관리자 권한 없음
  forbidden,

  // 잘못된 요청 조건
  badRequest,

  // 서버 응답 시간 초과
  timeout,

  // 네트워크 연결 실패
  network,

  // 잘못된 서버 응답
  invalidResponse,

  // 기타 서버 오류
  server,
}

// ==========================================
// 관리자 알림 API 전용 예외
// ==========================================

class AdminNotificationException implements Exception {
  final AdminNotificationErrorType type;
  final String message;
  final int? statusCode;

  const AdminNotificationException({
    required this.type,
    required this.message,
    this.statusCode,
  });

  // 인증 및 권한 문제로 자동 조회 중단 필요
  bool get requiresStop =>
      type == AdminNotificationErrorType.unauthorized ||
      type == AdminNotificationErrorType.forbidden;

  @override
  String toString() => message;
}

// ==========================================
// 관리자 알림 API 통신 서비스
// ==========================================

class AdminNotificationService {
  // 자동 테스트에서 HTTP Client 교체 가능
  final http.Client? _client;

  AdminNotificationService({http.Client? client}) : _client = client;

  String get baseUrl => '${ApiConfig.baseUrl}/api/admin/notifications';

  static const int defaultLimit = 50;

  static const int maxLimit = 100;

  static const Duration requestTimeout = Duration(seconds: 10);

  // ==========================================
  // 관리자 세션 JWT 인증 헤더
  // ==========================================

  Map<String, String> _headers({required String token}) {
    if (token.trim().isEmpty) {
      throw const AdminNotificationException(
        type: AdminNotificationErrorType.unauthorized,
        message: '로그인이 필요합니다. 다시 로그인해 주세요.',
      );
    }

    return {'Accept': 'application/json', 'Authorization': 'Bearer $token'};
  }

  // ==========================================
  // 관리자 알림 기준점 조회
  // ==========================================

  Future<AdminNotificationBaseline> fetchBaseline({
    required String token,
  }) async {
    final uri = Uri.parse('$baseUrl/baseline');

    final json = await _getJson(uri: uri, token: token);

    try {
      return AdminNotificationBaseline.fromJson(json);
    } on FormatException {
      throw const AdminNotificationException(
        type: AdminNotificationErrorType.invalidResponse,
        message: '관리자 알림 기준점 정보가 올바르지 않습니다.',
      );
    } on TypeError {
      throw const AdminNotificationException(
        type: AdminNotificationErrorType.invalidResponse,
        message: '관리자 알림 기준점 형식이 올바르지 않습니다.',
      );
    }
  }

  // ==========================================
  // 관리자 신규 알림 페이지 조회
  // ==========================================

  Future<AdminNotificationEvents> fetchEvents({
    required String token,
    required int afterId,
    int limit = defaultLimit,
  }) async {
    // 요청 기준점 검증
    if (afterId < 0) {
      throw const AdminNotificationException(
        type: AdminNotificationErrorType.badRequest,
        message: '알림 조회 기준점은 0 이상이어야 합니다.',
      );
    }

    // 요청 조회 수량 검증
    if (limit < 1 || limit > maxLimit) {
      throw const AdminNotificationException(
        type: AdminNotificationErrorType.badRequest,
        message: '알림 조회 건수는 1개 이상 100개 이하여야 합니다.',
      );
    }

    final uri = Uri.parse('$baseUrl/events').replace(
      queryParameters: {
        'afterId': afterId.toString(),
        'limit': limit.toString(),
      },
    );

    final json = await _getJson(uri: uri, token: token);

    try {
      final result = AdminNotificationEvents.fromJson(json);

      // 요청한 조회 수량 초과 응답 보호
      if (result.eventCount > limit) {
        throw const FormatException('관리자 알림 조회 수량이 올바르지 않습니다.');
      }

      // 응답 기준점이 이전 기준점보다 작으면 차단
      if (result.lastEventId < afterId) {
        throw const FormatException('관리자 알림 조회 기준점이 이전으로 변경되었습니다.');
      }

      // 신규 이벤트가 없는 경우 기존 기준점 유지
      if (!result.hasEvents) {
        if (result.lastEventId != afterId) {
          throw const FormatException('신규 알림이 없는 경우 조회 기준점이 유지되어야 합니다.');
        }
      }

      // 신규 이벤트는 반드시 요청 기준점보다 커야 함
      for (final event in result.events) {
        if (event.id <= afterId) {
          throw const FormatException('이미 조회한 관리자 알림이 포함되어 있습니다.');
        }
      }

      // 추가 페이지가 존재하면 현재 페이지는
      // 요청한 조회 수량만큼 반환되어야 함
      if (result.hasMore && result.eventCount != limit) {
        throw const FormatException('관리자 알림 추가 페이지 정보가 올바르지 않습니다.');
      }

      return result;
    } on FormatException {
      throw const AdminNotificationException(
        type: AdminNotificationErrorType.invalidResponse,
        message: '관리자 알림 조회 데이터가 올바르지 않습니다.',
      );
    } on TypeError {
      throw const AdminNotificationException(
        type: AdminNotificationErrorType.invalidResponse,
        message: '관리자 알림 조회 형식이 올바르지 않습니다.',
      );
    }
  }

  // ==========================================
  // 관리자 알림 공통 GET 요청
  // ==========================================

  Future<Map<String, dynamic>> _getJson({
    required Uri uri,
    required String token,
  }) async {
    final headers = _headers(token: token);

    // 외부 Client가 전달되지 않으면
    // 이번 요청 전용 Client 생성
    final client = _client ?? http.Client();

    try {
      final response = await client
          .get(uri, headers: headers)
          .timeout(requestTimeout);

      final statusCode = response.statusCode;

      // 인증 실패
      if (statusCode == 401) {
        throw const AdminNotificationException(
          type: AdminNotificationErrorType.unauthorized,
          message: '로그인이 필요합니다. 다시 로그인해 주세요.',
          statusCode: 401,
        );
      }

      // 관리자 권한 없음
      if (statusCode == 403) {
        throw const AdminNotificationException(
          type: AdminNotificationErrorType.forbidden,
          message: '관리자 알림 조회 권한이 없습니다.',
          statusCode: 403,
        );
      }

      // 잘못된 조회 조건
      if (statusCode == 400) {
        throw const AdminNotificationException(
          type: AdminNotificationErrorType.badRequest,
          message: '관리자 알림 조회 조건을 확인해 주세요.',
          statusCode: 400,
        );
      }

      // 기타 서버 응답 오류
      if (statusCode != 200) {
        throw AdminNotificationException(
          type: AdminNotificationErrorType.server,
          message: '관리자 알림 정보를 불러오지 못했습니다.',
          statusCode: statusCode,
        );
      }

      // 한글 응답 데이터 보호
      final responseBody = utf8.decode(response.bodyBytes);

      final decoded = jsonDecode(responseBody);

      // JSON 객체 응답 검증
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('올바르지 않은 관리자 알림 응답입니다.');
      }

      return decoded;
    } on TimeoutException {
      throw const AdminNotificationException(
        type: AdminNotificationErrorType.timeout,
        message: '관리자 알림 서버 응답이 지연되고 있습니다.',
      );
    } on http.ClientException {
      throw const AdminNotificationException(
        type: AdminNotificationErrorType.network,
        message: '관리자 알림 서버에 연결하지 못했습니다.',
      );
    } on FormatException {
      throw const AdminNotificationException(
        type: AdminNotificationErrorType.invalidResponse,
        message: '관리자 알림 서버 응답이 올바르지 않습니다.',
      );
    } on TypeError {
      throw const AdminNotificationException(
        type: AdminNotificationErrorType.invalidResponse,
        message: '관리자 알림 서버 응답 형식이 올바르지 않습니다.',
      );
    } finally {
      // 이번 요청에서 직접 생성한 Client만 종료
      // 외부에서 전달한 Client는 호출자가 관리
      if (_client == null) {
        client.close();
      }
    }
  }
}
