import 'dart:convert';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/order_model.dart';
import '../models/production_summary_model.dart';
import 'api_config.dart';

// 153-12-7-13-9-6-5-8-3-4-5-2-6-4-3-1단계:
// 실제 주문 요청 및 접수 결과 상태 정의
enum OrderSubmissionStatus {
  // 주문 요청 이전 기본 상태
  idle,

  // 주문 처리 진행 중
  processing,

  // 정상 주문 접수 확인
  success,

  // 서버에서 주문 접수 거절
  rejected,

  // 실제 주문 요청 이전 오류
  notSent,

  // 주문 접수 여부 확인 불가
  unknown,
}

class OrderService {
  String get baseUrl => '${ApiConfig.baseUrl}/api/orders';

  // 149-7-41-10단계: 마지막 주문 실패 메시지
  String? lastOrderError;

  // 153-12-7-13-9-6-5-8-3-4-5-2-6-4-3-2단계:
  // 실제 주문 요청 및 접수 결과 상태 관리
  OrderSubmissionStatus _submissionStatus = OrderSubmissionStatus.idle;

  // 현재 주문 처리 상태 조회
  OrderSubmissionStatus get submissionStatus => _submissionStatus;

  // 153-12-7-13-9-6-3-6단계:
  // 새로운 주문 시도 전 이전 주문 결과 초기화
  void resetSubmissionState() {
    if (isSubmittingOrder) return;

    lastOrderError = null;
    _submissionStatus = OrderSubmissionStatus.idle;
  }

  // 실제 주문 처리 진행 여부
  bool get isSubmittingOrder =>
      _submissionStatus == OrderSubmissionStatus.processing;

  // 정상 주문 접수 확인 여부
  bool get isOrderSubmissionSuccessful =>
      _submissionStatus == OrderSubmissionStatus.success;

  // 주문 접수 결과 불확실 여부
  bool get isOrderSubmissionUnknown =>
      _submissionStatus == OrderSubmissionStatus.unknown;

  // 153-12-7-13-9-6-5-8-3-4-5-2-6-4-4-5-3-3단계:
  // 주문 시작 시 확보한 JWT를 우선 사용
  Future<Map<String, String>> _headers({String? orderToken}) async {
    String? token = orderToken;

    // 기존 호출부 호환을 위한 임시 JWT 조회
    // CartProvider 연동 완료 후 제거 예정
    if (token == null) {
      final prefs = await SharedPreferences.getInstance();
      token = prefs.getString('jwt_token');
    }

    // 인증정보 누락 및 빈 토큰 보호
    if (token == null || token.trim().isEmpty) {
      throw StateError('로그인이 필요합니다. 다시 로그인해 주세요.');
    }

    return {
      'Content-Type': 'application/json; charset=UTF-8',
      'Authorization': 'Bearer $token',
    };
  }

  // 153-12-7-13-9-6-5-8-3-4-5-2-6-4-4-5-3-2단계:
  // 주문 회원과 일치하는 JWT를 외부에서 전달받도록 확장
  Future<bool> createOrder(OrderRequest request, {String? orderToken}) async {
    // 153-12-7-13-9-6-5-8-3-4-5-2-6-4-3-3단계:
    // 동일 OrderService의 중복 주문 요청 차단
    if (isSubmittingOrder) {
      debugPrint('⚠️ 이미 주문 요청이 진행 중입니다.');
      return false;
    }

    // 이전 주문의 오류 메시지 초기화
    lastOrderError = null;

    // 주문 처리 시작 상태 기록
    _submissionStatus = OrderSubmissionStatus.processing;

    // 실제 주문 요청에 사용할 데이터
    late final Uri requestUri;
    late final Map<String, String> requestHeaders;
    late final String requestBody;

    // 실제 HTTP 요청 이전 준비 과정 보호

    try {
      requestUri = Uri.parse(baseUrl);

      // 주문 시작 시 확보한 JWT 전달
      requestHeaders = await _headers(orderToken: orderToken);

      requestBody = jsonEncode(request.toJson());
    } catch (error) {
      _submissionStatus = OrderSubmissionStatus.notSent;

      debugPrint('⚠️ 주문 요청 준비 실패: ${error.runtimeType}');

      lastOrderError =
          '주문 요청을 준비하지 못했습니다. '
          '로그인 상태를 확인한 후 다시 시도해 주세요.';

      return false;
    }

    // 실제 주문 API 요청
    try {
      final response = await http
          .post(requestUri, headers: requestHeaders, body: requestBody)
          .timeout(const Duration(seconds: 20));

      // 153-12-7-13-9-6-5-8-3-4-5-2-6-4-4-2단계:
      // 응답 본문 처리 이전 정상 주문 접수 여부 확인
      final statusCode = response.statusCode;

      debugPrint('주문 응답 HTTP 상태 코드: $statusCode');

      // 정상 주문 접수
      if (statusCode == 201 || statusCode == 200) {
        _submissionStatus = OrderSubmissionStatus.success;

        lastOrderError = null;

        debugPrint('✅ 정상 주문 접수 확인: HTTP $statusCode');

        return true;
      }

      // 153-12-7-13-9-6-5-8-3-4-5-2-6-4-4-3단계:
      // 서버에서 명확하게 주문을 거절한 응답 구분
      if (statusCode == 400 || statusCode == 401 || statusCode == 403) {
        _submissionStatus = OrderSubmissionStatus.rejected;

        // 서버에서 전달한 오류 메시지 확인
        try {
          final responseBody = utf8.decode(response.bodyBytes);

          final data = jsonDecode(responseBody);

          if (data is Map && data['message'] is String) {
            final message = (data['message'] as String).trim();

            if (message.isNotEmpty) {
              lastOrderError = message;
            }
          }
        } catch (_) {
          // 응답 본문 처리 실패 시 기본 안내 메시지 사용
        }

        // HTTP 상태 코드별 기본 오류 안내
        if (statusCode == 400) {
          lastOrderError ??= '주문 정보를 다시 확인해 주세요.';
        } else if (statusCode == 401) {
          lastOrderError ??= '로그인이 필요합니다. 다시 로그인해 주세요.';
        } else if (statusCode == 403) {
          lastOrderError ??= '주문 요청 권한이 없습니다.';
        }

        debugPrint('주문 접수 거절 확인: HTTP $statusCode');

        return false;
      }

      // 명확한 주문 거절로 판단할 수 없는 응답
      _submissionStatus = OrderSubmissionStatus.unknown;

      lastOrderError =
          '주문 접수 여부를 확인하지 못했습니다. '
          '다시 주문하기 전에 주문내역을 확인해 주세요.';

      debugPrint('⚠️ 주문 접수 결과 불확실: HTTP $statusCode');

      return false;
    } on TimeoutException {
      // 153-12-7-13-9-6-5-8-3-4-5-2-6-4-4-4단계:
      // 주문 응답 시간 초과 및 접수 결과 불확실 상태 보호
      _submissionStatus = OrderSubmissionStatus.unknown;

      debugPrint('⚠️ 주문 응답 시간 초과: 20초');

      lastOrderError =
          '주문 응답이 지연되고 있어요. '
          '이미 주문이 접수되었을 수 있으니 '
          '다시 주문하기 전에 주문내역을 확인해 주세요.';

      return false;
    } catch (e) {
      // 실제 주문 요청 이후 통신 및 기타 예외 보호
      _submissionStatus = OrderSubmissionStatus.unknown;

      debugPrint('⚠️ 주문 요청 결과 확인 실패: ${e.runtimeType}');

      lastOrderError =
          '주문 접수 여부를 확인하지 못했습니다. '
          '다시 주문하기 전에 주문내역을 확인해 주세요.';

      return false;
    } finally {
      // 주문 결과 상태가 확정되지 않은 경우
      // 처리 중 상태가 계속 유지되지 않도록 보호
      if (_submissionStatus == OrderSubmissionStatus.processing) {
        _submissionStatus = OrderSubmissionStatus.unknown;
      }
    }
  }

  // 153-12-12-4-3단계:
  // 관리자 생산 및 포장 상세 집계 조회
  Future<ProductionSummary> fetchProductionSummary({
    String scope = 'UNSHIPPED',
    DateTime? date,
  }) async {
    // 조회 방식 검증
    if (scope != 'UNSHIPPED' && scope != 'DAILY') {
      throw ArgumentError('올바르지 않은 생산 집계 조회 방식입니다.');
    }

    // 날짜별 조회 시 날짜 필수
    if (scope == 'DAILY' && date == null) {
      throw ArgumentError('집계 날짜를 선택해 주세요.');
    }

    // API 요청 파라미터
    final queryParameters = <String, String>{'scope': scope};

    String? requestedDate;

    // 날짜별 집계 요청
    if (scope == 'DAILY' && date != null) {
      final year = date.year.toString().padLeft(4, '0');
      final month = date.month.toString().padLeft(2, '0');
      final day = date.day.toString().padLeft(2, '0');

      requestedDate = '$year-$month-$day';

      queryParameters['date'] = requestedDate;
    }

    final uri = Uri.parse('$baseUrl/production-summary')
        .replace(queryParameters: queryParameters);

    // 기존 JWT 인증 헤더 재사용
    final headers = await _headers();

    try {
      final response = await http
          .get(uri, headers: headers)
          .timeout(const Duration(seconds: 15));

      final statusCode = response.statusCode;

      debugPrint('생산 집계 응답 HTTP 상태 코드: $statusCode');

      // 인증 만료 및 관리자 권한 보호
      if (statusCode == 401) {
        throw StateError('로그인이 필요합니다. 다시 로그인해 주세요.');
      }

      if (statusCode == 403) {
        throw StateError('사장님 권한이 필요합니다.');
      }

      if (statusCode == 400) {
        throw StateError('생산 집계 조회 조건을 다시 확인해 주세요.');
      }

      if (statusCode != 200) {
        throw StateError('생산 집계 정보를 불러오지 못했습니다.');
      }

      // 한글 응답 데이터 보호
      final responseBody = utf8.decode(response.bodyBytes);

      final decoded = jsonDecode(responseBody);

      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('올바르지 않은 생산 집계 응답입니다.');
      }

      final summary = ProductionSummary.fromJson(decoded);

      // 요청한 조회 방식과 실제 응답 비교
      if (summary.scope != scope) {
        throw const FormatException('생산 집계 조회 방식이 일치하지 않습니다.');
      }

      // 요청한 날짜와 실제 응답 날짜 비교
      if (summary.date != requestedDate) {
        throw const FormatException('생산 집계 조회 날짜가 일치하지 않습니다.');
      }

      // 조회 결과 반환
      return summary;
    } on TimeoutException {
      throw StateError(
        '생산 집계 응답이 지연되고 있습니다. '
        '잠시 후 다시 시도해 주세요.',
      );
    } on http.ClientException {
      throw StateError(
        '서버에 연결하지 못했습니다. '
        '인터넷 연결을 확인해 주세요.',
      );
    } on FormatException {
      throw StateError(
        '생산 집계 데이터가 올바르지 않습니다. '
        '다시 조회해 주세요.',
      );
    } on TypeError {
      throw StateError(
        '생산 집계 데이터 형식이 올바르지 않습니다. '
        '다시 조회해 주세요.',
      );
    }
  }
}
