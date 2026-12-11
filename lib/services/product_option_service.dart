import 'dart:convert';
import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/product_option_model.dart';
import 'api_config.dart';

// 153-12-4-2-2단계: 판매 옵션 API 오류 처리
class ProductOptionException implements Exception {
  final String message;
  final int? statusCode;

  const ProductOptionException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

// 153-12-4-2-2단계: 상품별 판매 옵션 API 서비스
class ProductOptionService {
  // 153-12-4-8-2단계: 자동화 테스트용 HTTP Client 주입
  final http.Client? _client;

  ProductOptionService({http.Client? client}) : _client = client;

  // 기존 공통 서버 주소 사용
  String get baseUrl => '${ApiConfig.baseUrl}/api/products';

  // JWT 인증 및 공통 요청 헤더 생성
  Future<Map<String, String>> buildAuthHeaders() async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('jwt_token');

    if (token == null || token.trim().isEmpty) {
      throw const ProductOptionException('로그인이 필요합니다.', statusCode: 401);
    }

    return {
      'Authorization': 'Bearer $token',
      'Content-Type': 'application/json; charset=UTF-8',
      'Accept': 'application/json',
    };
  }

  // 153-12-4-3-1단계: 고객용 판매 옵션 조회
  Future<List<ProductOption>> fetchAvailableOptions(int productId) async {
    return _fetchOptions('$baseUrl/$productId/options');
  }

  // 153-12-7-13-10-3-4단계:
  // 고객 장바구니 구매 옵션 상태 일괄 조회
  Future<List<ProductOption>> fetchCartOptions(Iterable<int> productIds) async {
    final uniqueProductIds = productIds.toSet().toList();

    // 빈 장바구니는 서버 요청 생략
    if (uniqueProductIds.isEmpty) {
      return [];
    }

    // 잘못된 상품 ID 차단
    if (uniqueProductIds.any((id) => id <= 0)) {
      throw const ProductOptionException('올바른 상품 ID를 입력해주세요.');
    }

    try {
      final headers = await buildAuthHeaders();
      final uri = Uri.parse('$baseUrl/options/cart');

      final List<ProductOption> options = [];
      final Set<int> receivedOptionIds = {};

      // 서버의 최대 200개 조회 제한에 맞춰 분할 요청
      for (int i = 0; i < uniqueProductIds.length; i += 200) {
        final batch = uniqueProductIds.skip(i).take(200).toList();
        final batchIds = batch.toSet();

        final body = jsonEncode({'productIds': batch});

        final response =
            await (_client?.post(uri, headers: headers, body: body) ??
                    http.post(uri, headers: headers, body: body))
                .timeout(const Duration(seconds: 15));

        final responseBody = utf8.decode(response.bodyBytes);

        if (response.statusCode != 200) {
          String message = '장바구니 구매 옵션을 불러오지 못했습니다.';

          try {
            final errorData = jsonDecode(responseBody);

            if (errorData is Map && errorData['message'] is String) {
              message = errorData['message'] as String;
            }
          } catch (_) {
            // JSON 오류 응답이 아닌 경우 기본 메시지 사용
          }

          throw ProductOptionException(
            message,
            statusCode: response.statusCode,
          );
        }

        final List<dynamic> data = jsonDecode(responseBody);

        for (final item in data) {
          final option = ProductOption.fromJson(item as Map<String, dynamic>);

          // 잘못된 옵션 응답 및 중복 데이터 차단
          if (option.id <= 0 ||
              !batchIds.contains(option.productId) ||
              option.regularPrice <= 0 ||
              option.netWeight.trim().isEmpty ||
              !receivedOptionIds.add(option.id)) {
            throw const ProductOptionException('장바구니 구매 옵션 데이터가 올바르지 않습니다.');
          }

          options.add(option);
        }
      }

      // 모든 조회가 성공한 경우에만 결과 반환
      return options;
    } on ProductOptionException {
      rethrow;
    } on TimeoutException {
      throw const ProductOptionException('서버 응답 시간이 초과되었습니다.');
    } on http.ClientException {
      throw const ProductOptionException('서버에 연결할 수 없습니다.');
    } on FormatException {
      throw const ProductOptionException('구매 옵션 응답 형식이 올바르지 않습니다.');
    } on TypeError {
      throw const ProductOptionException('구매 옵션 데이터 형식이 올바르지 않습니다.');
    } catch (_) {
      throw const ProductOptionException('장바구니 구매 옵션 조회 중 오류가 발생했습니다.');
    }
  }

  // 153-12-4-4-1단계: 관리자용 전체 판매 옵션 조회
  Future<List<ProductOption>> fetchAllOptions(int productId) async {
    return _fetchOptions('$baseUrl/$productId/options/admin');
  }

  // 153-12-4-4-1단계: 판매 옵션 공통 조회 처리
  Future<List<ProductOption>> _fetchOptions(String url) async {
    try {
      final headers = await buildAuthHeaders();

      final uri = Uri.parse(url);

      final response =
          await (_client?.get(uri, headers: headers) ??
                  http.get(uri, headers: headers))
              .timeout(const Duration(seconds: 15));

      final responseBody = utf8.decode(response.bodyBytes);

      if (response.statusCode == 200) {
        final List<dynamic> data = jsonDecode(responseBody);

        return data
            .map((item) => ProductOption.fromJson(item as Map<String, dynamic>))
            .toList();
      }

      String message = '판매 옵션을 불러오지 못했습니다.';

      try {
        final errorData = jsonDecode(responseBody);

        if (errorData is Map && errorData['message'] is String) {
          message = errorData['message'] as String;
        }
      } catch (_) {
        // 서버 오류 응답이 JSON이 아닌 경우 기본 메시지 사용
      }

      throw ProductOptionException(message, statusCode: response.statusCode);
    } on ProductOptionException {
      rethrow;
    } on TimeoutException {
      throw const ProductOptionException('서버 응답 시간이 초과되었습니다.');
    } on http.ClientException {
      throw const ProductOptionException('서버에 연결할 수 없습니다.');
    } on FormatException {
      throw const ProductOptionException('판매 옵션 응답 형식이 올바르지 않습니다.');
    } on TypeError {
      throw const ProductOptionException('판매 옵션 데이터 형식이 올바르지 않습니다.');
    } catch (_) {
      throw const ProductOptionException('판매 옵션 조회 중 오류가 발생했습니다.');
    }
  }

  // 153-12-4-5-1단계: 판매 옵션 추가
  Future<ProductOption> createOption({
    required int productId,
    required int regularPrice,
    required String netWeight,
    bool isSaleEnabled = true,
    int sortOrder = 0,
  }) async {
    try {
      final headers = await buildAuthHeaders();

      final uri = Uri.parse('$baseUrl/$productId/options');

      final body = jsonEncode({
        'regularPrice': regularPrice,
        'netWeight': netWeight.trim(),
        'isDefault': false,
        'isSaleEnabled': isSaleEnabled,
        'sortOrder': sortOrder,
      });

      final response =
          await (_client?.post(uri, headers: headers, body: body) ??
                  http.post(uri, headers: headers, body: body))
              .timeout(const Duration(seconds: 15));

      final responseBody = utf8.decode(response.bodyBytes);

      if (response.statusCode == 201) {
        final Map<String, dynamic> data = jsonDecode(responseBody);

        return ProductOption.fromJson(data);
      }

      String message = '판매 옵션을 추가하지 못했습니다.';

      try {
        final errorData = jsonDecode(responseBody);

        if (errorData is Map && errorData['message'] is String) {
          message = errorData['message'] as String;
        }
      } catch (_) {
        // JSON 오류 응답이 아닌 경우 기본 메시지 사용
      }

      throw ProductOptionException(message, statusCode: response.statusCode);
    } on ProductOptionException {
      rethrow;
    } on TimeoutException {
      throw const ProductOptionException(
        '서버 응답 시간이 초과되었습니다. '
        '판매 옵션 목록을 다시 확인해주세요.',
      );
    } on http.ClientException {
      throw const ProductOptionException('서버에 연결할 수 없습니다.');
    } on FormatException {
      throw const ProductOptionException('판매 옵션 응답 형식이 올바르지 않습니다.');
    } on TypeError {
      throw const ProductOptionException('판매 옵션 데이터 형식이 올바르지 않습니다.');
    } catch (_) {
      throw const ProductOptionException('판매 옵션 추가 중 오류가 발생했습니다.');
    }
  }

  // 153-12-4-6-1단계: 기존 판매 옵션 수정
  Future<ProductOption> updateOption({
    required int productId,
    required int optionId,
    required int regularPrice,
    required String netWeight,
    required bool isDefault,
    required bool isSaleEnabled,
    required int sortOrder,
  }) async {
    try {
      final headers = await buildAuthHeaders();

      final uri = Uri.parse('$baseUrl/$productId/options/$optionId');

      final body = jsonEncode({
        'regularPrice': regularPrice,
        'netWeight': netWeight.trim(),
        'isDefault': isDefault,
        'isSaleEnabled': isSaleEnabled,
        'sortOrder': sortOrder,
      });

      final response =
          await (_client?.put(uri, headers: headers, body: body) ??
                  http.put(uri, headers: headers, body: body))
              .timeout(const Duration(seconds: 15));

      final responseBody = utf8.decode(response.bodyBytes);

      if (response.statusCode == 200) {
        final Map<String, dynamic> data = jsonDecode(responseBody);

        return ProductOption.fromJson(data);
      }

      String message = '판매 옵션을 수정하지 못했습니다.';

      try {
        final errorData = jsonDecode(responseBody);

        if (errorData is Map && errorData['message'] is String) {
          message = errorData['message'] as String;
        }
      } catch (_) {
        // JSON 오류 응답이 아닌 경우 기본 메시지 사용
      }

      throw ProductOptionException(message, statusCode: response.statusCode);
    } on ProductOptionException {
      rethrow;
    } on TimeoutException {
      throw const ProductOptionException(
        '서버 응답 시간이 초과되었습니다. '
        '판매 옵션 목록을 다시 확인해주세요.',
      );
    } on http.ClientException {
      throw const ProductOptionException('서버에 연결할 수 없습니다.');
    } on FormatException {
      throw const ProductOptionException('판매 옵션 응답 형식이 올바르지 않습니다.');
    } on TypeError {
      throw const ProductOptionException('판매 옵션 데이터 형식이 올바르지 않습니다.');
    } catch (_) {
      throw const ProductOptionException('판매 옵션 수정 중 오류가 발생했습니다.');
    }
  }

  // 153-12-7-12-5단계: 관리자 판매 옵션 삭제
  Future<void> deleteOption({
    required int productId,
    required int optionId,
  }) async {
    try {
      final headers = await buildAuthHeaders();

      final uri = Uri.parse('$baseUrl/$productId/options/$optionId');

      final response =
          await (_client?.delete(uri, headers: headers) ??
                  http.delete(uri, headers: headers))
              .timeout(const Duration(seconds: 15));

      // 삭제 성공: 응답 본문 없음
      if (response.statusCode == 204) {
        return;
      }

      final responseBody = utf8.decode(response.bodyBytes);

      String message = '판매 옵션을 삭제하지 못했습니다.';

      try {
        final errorData = jsonDecode(responseBody);

        if (errorData is Map && errorData['message'] is String) {
          message = errorData['message'] as String;
        }
      } catch (_) {
        // JSON 오류 응답이 아닌 경우 기본 메시지 사용
      }

      throw ProductOptionException(message, statusCode: response.statusCode);
    } on ProductOptionException {
      rethrow;
    } on TimeoutException {
      throw const ProductOptionException(
        '서버 응답 시간이 초과되었습니다. '
        '판매 옵션 목록을 다시 확인해주세요.',
      );
    } on http.ClientException {
      throw const ProductOptionException(
        '서버에 연결할 수 없습니다. '
        '판매 옵션 목록을 다시 확인해주세요.',
      );
    } on FormatException {
      throw const ProductOptionException('판매 옵션 응답 형식이 올바르지 않습니다.');
    } on TypeError {
      throw const ProductOptionException('판매 옵션 데이터 형식이 올바르지 않습니다.');
    } catch (_) {
      throw const ProductOptionException('판매 옵션 삭제 중 오류가 발생했습니다.');
    }
  }

  // 153-12-4-7-1단계: 개별 판매 옵션 판매 중지 및 재개
  Future<ProductOption> updateOptionSaleStatus({
    required int productId,
    required int optionId,
    required bool isSaleEnabled,
  }) async {
    // 최신 판매 옵션 정보 조회
    final options = await fetchAllOptions(productId);

    ProductOption? currentOption;

    for (final option in options) {
      if (option.id == optionId) {
        currentOption = option;
        break;
      }
    }

    if (currentOption == null) {
      throw const ProductOptionException('해당 판매 옵션을 찾을 수 없습니다.');
    }

    // 이미 요청한 판매 상태인 경우 추가 요청 생략
    if (currentOption.isSaleEnabled == isSaleEnabled) {
      return currentOption;
    }

    // 기존 옵션 정보를 유지하면서 판매 상태만 변경
    return updateOption(
      productId: productId,
      optionId: optionId,
      regularPrice: currentOption.regularPrice,
      netWeight: currentOption.netWeight,
      isDefault: currentOption.isDefault,
      isSaleEnabled: isSaleEnabled,
      sortOrder: currentOption.sortOrder,
    );
  }
}
