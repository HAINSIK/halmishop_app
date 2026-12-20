import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/banchan_model.dart';
import 'api_config.dart';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:image_picker/image_picker.dart';

import 'package:http_parser/http_parser.dart';

class BanchanService {
  String get baseUrl => '${ApiConfig.baseUrl}/api/products';

  // 148-3-14-1단계: 관리자 상품등록 API
  Future<int?> registerProduct({
    required String name,
    required int price,
    required String category,
    String? description,
    String? imageUrl,

    // 153-3-4-2단계: 상품별 식품 표시정보
    String? originInfo,
    String? shelfLife,
    String? storageMethod,
    String? allergenInfo,
    String? foodType,
    String? netWeight,
    String? ingredients,
    String? manufacturer,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('jwt_token');

      if (token == null || token.isEmpty) {
        debugPrint('상품등록 실패: 로그인 정보 없음');
        return null;
      }

      final response = await http
          .post(
            Uri.parse(baseUrl),
            headers: {
              'Content-Type': 'application/json; charset=UTF-8',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode({
              'name': name,
              'price': price,
              'category': category,
              'description': description,
              'imageUrl': imageUrl,

              // 153-3-4-2단계: 식품 표시정보 전송
              'originInfo': originInfo,
              'shelfLife': shelfLife,
              'storageMethod': storageMethod,
              'allergenInfo': allergenInfo,
              'foodType': foodType,
              'netWeight': netWeight,
              'ingredients': ingredients,
              'manufacturer': manufacturer,
            }),
          )
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 200 || response.statusCode == 201) {
        final data = jsonDecode(utf8.decode(response.bodyBytes));
        final productId = (data['productId'] as num?)?.toInt();

        debugPrint('상품등록 성공! 상품 ID: $productId');
        return productId;
      }

      debugPrint(
        '상품등록 실패 (${response.statusCode}): '
        '${utf8.decode(response.bodyBytes)}',
      );
      return null;
    } catch (e) {
      debugPrint('상품등록 통신 오류: $e');
      return null;
    }
  }

  Future<String?> uploadProductImage(
    XFile imageFile, {
    required int productId,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('jwt_token');

      if (token == null || token.isEmpty) {
        debugPrint('이미지 업로드 실패: 로그인 정보 없음');
        return null;
      }

      // 152-5-3단계: 상품 ID별 대표사진 업로드
      final uri = Uri.parse('$baseUrl/$productId/upload-image');

      final request = http.MultipartRequest('POST', uri);

      request.headers['Authorization'] = 'Bearer $token';

      final Uint8List imageBytes = await imageFile.readAsBytes();

      final extension = imageFile.name.split('.').last.toLowerCase();

      final String mimeSubtype;
      if (extension == 'jpg' || extension == 'jpeg') {
        mimeSubtype = 'jpeg';
      } else if (extension == 'png') {
        mimeSubtype = 'png';
      } else if (extension == 'webp') {
        mimeSubtype = 'webp';
      } else {
        debugPrint('지원하지 않는 이미지 형식: $extension');
        return null;
      }

      request.files.add(
        http.MultipartFile.fromBytes(
          'file',
          imageBytes,
          filename: imageFile.name,
          contentType: MediaType('image', mimeSubtype),
        ),
      );

      final streamedResponse = await request.send().timeout(
        const Duration(seconds: 30),
      );

      final response = await http.Response.fromStream(streamedResponse);

      if (response.statusCode == 200) {
        final data = jsonDecode(utf8.decode(response.bodyBytes));
        final imageUrl = data['imageUrl'] as String?;

        debugPrint('이미지 업로드 성공: $imageUrl');
        return imageUrl;
      }

      debugPrint(
        '이미지 업로드 실패 (${response.statusCode}): '
        '${utf8.decode(response.bodyBytes)}',
      );
      return null;
    } catch (e) {
      debugPrint('이미지 업로드 통신 오류: $e');
      return null;
    }
  }

  // 153-8-6-4단계: 상품 수정 실패 메시지 저장
  String? lastUpdateProductError;

  // 149-3-26단계: 관리자 상품 기본 정보 수정 API
  Future<bool> updateProduct({
    required int productId,
    required String name,

    // 153-12-5-7-6-2단계: 대표가격 선택적 전달
    int? price,

    required String category,
    required String description,
    required String imageUrl,
    // 153-4-11단계: 식품 표시정보 수정
    String? originInfo,
    String? shelfLife,
    String? storageMethod,
    String? allergenInfo,
    String? foodType,
    String? netWeight,
    String? ingredients,
    String? manufacturer,
    // 153-8-6-2단계: ZIP 일괄등록용 사진폴더명
    String? imageFolderName,
  }) async {
    // 153-8-6-5단계: 이전 상품 수정 오류 초기화
    lastUpdateProductError = null;

    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('jwt_token');

      if (token == null || token.isEmpty) {
        lastUpdateProductError = '로그인 정보가 없습니다. 다시 로그인해 주세요.';
        debugPrint('상품 수정 실패: 로그인 정보 없음');
        return false;
      }

      final response = await http
          .put(
            Uri.parse('$baseUrl/$productId'),
            headers: {
              'Content-Type': 'application/json; charset=UTF-8',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode({
              'name': name,

              // 153-12-5-7-6-3단계: 대표가격 조건부 전송
              if (price != null) 'price': price,

              'category': category,
              'description': description,
              'imageUrl': imageUrl,

              // 153-4-11단계: 식품 표시정보 8개 전송
              if (originInfo != null) 'originInfo': originInfo,
              if (shelfLife != null) 'shelfLife': shelfLife,
              if (storageMethod != null) 'storageMethod': storageMethod,
              if (allergenInfo != null) 'allergenInfo': allergenInfo,
              if (foodType != null) 'foodType': foodType,
              if (netWeight != null) 'netWeight': netWeight,
              if (ingredients != null) 'ingredients': ingredients,
              if (manufacturer != null) 'manufacturer': manufacturer,

              // 153-8-6-2단계: 사진폴더명 서버 전송
              if (imageFolderName != null) 'imageFolderName': imageFolderName,
            }),
          )
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        debugPrint('상품 수정 성공: $productId');
        return true;
      }

      // 153-8-6-5단계: 서버 오류 메시지 추출
      final responseBody = utf8.decode(response.bodyBytes);

      lastUpdateProductError = '상품 수정에 실패했습니다. 다시 시도해 주세요.';

      try {
        final errorData = jsonDecode(responseBody);

        if (errorData is Map<String, dynamic>) {
          final message = errorData['message']?.toString().trim();

          if (message != null && message.isNotEmpty) {
            lastUpdateProductError = message;
          }
        }
      } catch (_) {
        // JSON 형식이 아닌 응답은 기본 오류 메시지 유지
      }

      debugPrint('상품 수정 실패 (${response.statusCode}): $responseBody');

      return false;
    } catch (e) {
      lastUpdateProductError = '서버 연결에 실패했습니다. 다시 시도해 주세요.';

      debugPrint('상품 수정 통신 오류: $e');
      return false;
    }
  }

  // 153-13-4-1단계: 상품 삭제 실패 메시지
  String? lastDeleteProductError;

  // 153-13-4-1단계: 관리자 상품 전체 삭제 API
  Future<bool> deleteProduct({required int productId}) async {
    lastDeleteProductError = null;

    if (productId <= 0) {
      lastDeleteProductError = '올바른 상품 ID가 아닙니다.';
      return false;
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('jwt_token');

      if (token == null || token.isEmpty) {
        lastDeleteProductError = '로그인 정보가 없습니다. 다시 로그인해 주세요.';
        return false;
      }

      final response = await http
          .delete(
            Uri.parse('$baseUrl/$productId'),
            headers: {'Authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 15));

      // 정상 삭제
      if (response.statusCode == 200) {
        debugPrint('상품 삭제 성공: 상품 ID $productId');
        return true;
      }

      // 응답 상태별 기본 오류 메시지
      switch (response.statusCode) {
        case 400:
          lastDeleteProductError = '올바른 상품 ID가 아닙니다.';
          break;

        case 401:
          lastDeleteProductError = '로그인이 만료되었습니다. 다시 로그인해 주세요.';
          break;

        case 403:
          lastDeleteProductError = '관리자만 상품을 삭제할 수 있습니다.';
          break;

        case 404:
          lastDeleteProductError = '존재하지 않는 상품입니다.';
          break;

        case 409:
          lastDeleteProductError =
              '주문 이력이 있는 상품은 삭제할 수 없습니다. '
              '고객 숨김 기능을 이용해주세요.';
          break;

        default:
          lastDeleteProductError =
              '상품 삭제 결과를 확인하지 못했습니다. '
              '상품 목록을 다시 확인해 주세요.';
      }

      // 서버에서 전달한 상세 오류 메시지 확인
      final responseBody = utf8.decode(response.bodyBytes);

      if (response.statusCode < 500) {
        try {
          final errorData = jsonDecode(responseBody);

          if (errorData is Map<String, dynamic>) {
            final message = errorData['message']?.toString().trim();

            if (message != null && message.isNotEmpty) {
              lastDeleteProductError = message;
            }
          }
        } catch (_) {
          // JSON 응답이 아니면 기본 메시지 유지
        }
      }

      debugPrint(
        '상품 삭제 실패 (${response.statusCode}): '
        '$responseBody',
      );

      return false;
    } catch (e) {
      lastDeleteProductError =
          '상품 삭제 결과를 확인하지 못했습니다. '
          '상품 목록을 다시 확인해 주세요.';

      debugPrint('상품 삭제 통신 오류: $e');

      return false;
    }
  }

  // 148-5-9-3-5단계: 상품 상세사진 업로드
  Future<bool> uploadProductDetailImage({
    required int productId,
    required XFile imageFile,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('jwt_token');

      if (token == null || token.isEmpty) {
        debugPrint('상세사진 업로드 실패: 로그인 정보 없음');
        return false;
      }

      final uri = Uri.parse('$baseUrl/$productId/images');

      final request = http.MultipartRequest('POST', uri);
      request.headers['Authorization'] = 'Bearer $token';

      final Uint8List imageBytes = await imageFile.readAsBytes();
      final extension = imageFile.name.split('.').last.toLowerCase();

      final String mimeSubtype;

      if (extension == 'jpg' || extension == 'jpeg') {
        mimeSubtype = 'jpeg';
      } else if (extension == 'png') {
        mimeSubtype = 'png';
      } else if (extension == 'webp') {
        mimeSubtype = 'webp';
      } else {
        debugPrint('지원하지 않는 상세사진 형식: $extension');
        return false;
      }

      request.files.add(
        http.MultipartFile.fromBytes(
          'file',
          imageBytes,
          filename: imageFile.name,
          contentType: MediaType('image', mimeSubtype),
        ),
      );

      final streamedResponse = await request.send().timeout(
        const Duration(seconds: 30),
      );

      final response = await http.Response.fromStream(streamedResponse);

      if (response.statusCode == 200 || response.statusCode == 201) {
        debugPrint('상세사진 업로드 성공: 상품 ID $productId');
        return true;
      }

      debugPrint(
        '상세사진 업로드 실패 (${response.statusCode}): '
        '${utf8.decode(response.bodyBytes)}',
      );

      return false;
    } catch (e) {
      debugPrint('상세사진 업로드 통신 오류: $e');
      return false;
    }
  }

  // 149-4-2단계: 상품별 상세사진 목록 조회
  Future<List<Map<String, dynamic>>> fetchProductDetailImages(
    int productId,
  ) async {
    try {
      final response = await http
          .get(Uri.parse('$baseUrl/$productId/images'))
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        final List<dynamic> data = jsonDecode(utf8.decode(response.bodyBytes));

        return data.map((item) => Map<String, dynamic>.from(item)).toList();
      }

      debugPrint(
        '상세사진 조회 실패 (${response.statusCode}): '
        '${utf8.decode(response.bodyBytes)}',
      );

      return [];
    } catch (e) {
      debugPrint('상세사진 조회 통신 오류: $e');
      return [];
    }
  }

  // 153-12-7-13-9-3-5-2단계: 관리자 상세사진 조회 실패 메시지
  String? lastAdminDetailImageLoadError;

  // 153-12-7-13-9-3-5-2단계: 관리자 전용 상세사진 목록 조회
  // 고객 노출 및 판매 상태와 관계없이 조회
  Future<List<Map<String, dynamic>>> fetchAdminProductDetailImages(
    int productId,
  ) async {
    lastAdminDetailImageLoadError = null;

    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('jwt_token');

      if (token == null || token.isEmpty) {
        lastAdminDetailImageLoadError = '로그인 정보가 없습니다. 다시 로그인해 주세요.';

        debugPrint('관리자 상세사진 조회 실패: 로그인 정보 없음');
        return [];
      }

      final response = await http
          .get(
            Uri.parse('$baseUrl/$productId/images/admin'),
            headers: {'Authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        final List<dynamic> data = jsonDecode(utf8.decode(response.bodyBytes));

        final images = data
            .map((item) => Map<String, dynamic>.from(item))
            .toList();

        debugPrint('관리자 상세사진 조회 성공: 상품 ID $productId / ${images.length}개');

        return images;
      }

      if (response.statusCode == 401) {
        lastAdminDetailImageLoadError = '로그인이 만료되었습니다. 다시 로그인해 주세요.';
      } else if (response.statusCode == 403) {
        lastAdminDetailImageLoadError = '관리자 권한이 필요합니다.';
      } else if (response.statusCode == 404) {
        lastAdminDetailImageLoadError = '존재하지 않는 상품입니다.';
      } else {
        lastAdminDetailImageLoadError = '상세사진 조회에 실패했습니다. 다시 시도해 주세요.';
      }

      debugPrint(
        '관리자 상세사진 조회 실패 (${response.statusCode}): '
        '${utf8.decode(response.bodyBytes)}',
      );

      return [];
    } catch (e) {
      lastAdminDetailImageLoadError = '상세사진을 불러오지 못했습니다. 다시 시도해 주세요.';

      debugPrint('관리자 상세사진 조회 통신 오류: $e');

      return [];
    }
  }

  // 149-4-9-6단계: 상품 상세사진 개별 삭제
  Future<bool> deleteProductDetailImage({
    required int productId,
    required int imageId,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('jwt_token');

      if (token == null || token.isEmpty) {
        debugPrint('상세사진 삭제 실패: 로그인 정보 없음');
        return false;
      }

      final response = await http
          .delete(
            Uri.parse('$baseUrl/$productId/images/$imageId'),
            headers: {'Authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        return true;
      }

      debugPrint(
        '상세사진 삭제 실패 (${response.statusCode}): '
        '${utf8.decode(response.bodyBytes)}',
      );

      return false;
    } catch (e) {
      debugPrint('상세사진 삭제 통신 오류: $e');
      return false;
    }
  }

  // 149-4-10-5단계: 상품 상세사진 표시 순서 변경
  Future<bool> reorderProductDetailImages({
    required int productId,
    required List<int> imageIds,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('jwt_token');

      if (token == null || token.isEmpty) {
        debugPrint('상세사진 순서 변경 실패: 로그인 정보 없음');
        return false;
      }

      final response = await http
          .put(
            Uri.parse('$baseUrl/$productId/images/reorder'),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(imageIds),
          )
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        return true;
      }

      debugPrint(
        '상세사진 순서 변경 실패 (${response.statusCode}): '
        '${utf8.decode(response.bodyBytes)}',
      );

      return false;
    } catch (e) {
      debugPrint('상세사진 순서 변경 통신 오류: $e');
      return false;
    }
  }

  // 149-5-9단계: 상품 판매 중지 및 판매 재개
  Future<bool> updateProductSaleStatus({
    required int productId,
    required bool saleEnabled,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('jwt_token');

      if (token == null || token.isEmpty) {
        debugPrint('판매 상태 변경 실패: 로그인 정보 없음');
        return false;
      }

      final response = await http
          .put(
            Uri.parse('$baseUrl/$productId/sale-status'),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'saleEnabled': saleEnabled}),
          )
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        return true;
      }

      debugPrint(
        '판매 상태 변경 실패 (${response.statusCode}): '
        '${utf8.decode(response.bodyBytes)}',
      );

      return false;
    } catch (e) {
      debugPrint('판매 상태 변경 통신 오류: $e');
      return false;
    }
  }

  // 153-12-7-13-9-4-7-7-2단계:
  // 고객용 상품 목록 조회 오류 상태 관리
  String? lastBanchanLoadError;

  Future<List<Banchan>> fetchBanchanList() async {
    lastBanchanLoadError = null;

    try {
      final response = await http
          .get(Uri.parse(baseUrl))
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        final List<dynamic> data = jsonDecode(utf8.decode(response.bodyBytes));

        final products = data.map((json) => Banchan.fromJson(json)).toList();

        debugPrint('고객용 상품 목록 조회 성공: ${products.length}개');

        return products;
      }

      lastBanchanLoadError = '반찬 목록을 불러오지 못했습니다. 다시 시도해 주세요.';

      debugPrint('반찬 목록 로드 실패 코드: ${response.statusCode}');

      return [];
    } catch (e) {
      lastBanchanLoadError = '서버에 연결하지 못했습니다. 잠시 후 다시 시도해 주세요.';

      debugPrint('반찬 목록 조회 중 오류: $e');

      return [];
    }
  }

  // 153-14-5-1단계: 상품 일괄 노출 설정 실패 메시지
  String? lastVisibilitySetupError;

  // 153-14-5-2단계: 관리자 상품 일괄 노출·숨김 저장
  Future<bool> saveProductVisibility(Map<int, bool> visibilityChanges) async {
    lastVisibilitySetupError = null;

    // 변경 대상 검증
    if (visibilityChanges.isEmpty) {
      lastVisibilitySetupError = '변경할 상품이 없습니다.';
      return false;
    }

    if (visibilityChanges.keys.any((id) => id <= 0)) {
      lastVisibilitySetupError = '올바르지 않은 상품이 포함되어 있습니다.';
      return false;
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('jwt_token');

      if (token == null || token.isEmpty) {
        lastVisibilitySetupError = '로그인 정보가 없습니다. 다시 로그인해 주세요.';
        return false;
      }

      // 변경된 상품만 서버에 전달
      final requestBody = visibilityChanges.entries
          .map((entry) => {'productId': entry.key, 'visible': entry.value})
          .toList();

      final response = await http
          .put(
            Uri.parse('$baseUrl/visibility-setup'),
            headers: {
              'Content-Type': 'application/json; charset=UTF-8',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode(requestBody),
          )
          .timeout(const Duration(seconds: 15));

      // 정상 저장
      if (response.statusCode == 200) {
        debugPrint(
          '상품 일괄 노출 설정 저장 성공: '
          '${visibilityChanges.length}개 요청',
        );

        return true;
      }

      // 응답 상태별 기본 오류 메시지
      switch (response.statusCode) {
        case 400:
          lastVisibilitySetupError = '상품 노출 설정 정보를 확인해 주세요.';
          break;

        case 401:
          lastVisibilitySetupError = '로그인이 만료되었습니다. 다시 로그인해 주세요.';
          break;

        case 403:
          lastVisibilitySetupError = '관리자 권한이 필요합니다.';
          break;

        case 404:
          lastVisibilitySetupError =
              '삭제되었거나 존재하지 않는 상품이 있습니다. '
              '상품 목록을 다시 확인해 주세요.';
          break;

        case 409:
          lastVisibilitySetupError =
              '상품 상태가 변경되었습니다. '
              '상품 목록을 다시 확인해 주세요.';
          break;

        default:
          lastVisibilitySetupError =
              '상품 노출 설정 결과를 확인하지 못했습니다. '
              '상품 목록을 다시 확인해 주세요.';
      }

      // 서버에서 전달한 상세 오류 메시지 확인
      final responseBody = utf8.decode(response.bodyBytes);

      if (response.statusCode < 500) {
        try {
          final errorData = jsonDecode(responseBody);

          if (errorData is Map<String, dynamic>) {
            final message = errorData['message']?.toString().trim();

            if (message != null && message.isNotEmpty) {
              lastVisibilitySetupError = message;
            }
          }
        } catch (_) {
          // JSON 응답이 아니면 기본 오류 메시지 유지
        }
      }

      debugPrint(
        '상품 일괄 노출 설정 실패 '
        '(${response.statusCode}): $responseBody',
      );

      return false;
    } catch (e) {
      // 통신 실패 시 실제 저장 여부를 단정하지 않음
      lastVisibilitySetupError =
          '상품 노출 설정 결과를 확인하지 못했습니다. '
          '상품 목록을 다시 확인해 주세요.';

      debugPrint('상품 일괄 노출 설정 통신 오류: $e');

      return false;
    }
  }

  // 153-12-7-13-8-2단계: 관리자 전체 상품 조회 실패 메시지
  String? lastAdminProductLoadError;

  // 153-12-7-13-8-2단계: 관리자 전용 전체 상품 조회
  // 판매 상태 및 고객 노출 상태와 관계없이 전체 상품 조회
  Future<List<Banchan>> fetchAdminBanchanList() async {
    lastAdminProductLoadError = null;

    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('jwt_token');

      if (token == null || token.isEmpty) {
        lastAdminProductLoadError = '로그인 정보가 없습니다. 다시 로그인해 주세요.';

        debugPrint('관리자 상품 조회 실패: 로그인 정보 없음');
        return [];
      }

      final response = await http
          .get(
            Uri.parse('$baseUrl/admin'),
            headers: {'Authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        final List<dynamic> data = jsonDecode(utf8.decode(response.bodyBytes));

        final products = data.map((json) => Banchan.fromJson(json)).toList();

        debugPrint('관리자 전체 상품 조회 성공: ${products.length}개');

        return products;
      }

      if (response.statusCode == 401) {
        lastAdminProductLoadError = '로그인이 만료되었습니다. 다시 로그인해 주세요.';
      } else if (response.statusCode == 403) {
        lastAdminProductLoadError = '관리자 권한이 필요합니다.';
      } else {
        lastAdminProductLoadError = '상품 목록 조회에 실패했습니다. 다시 시도해 주세요.';
      }

      debugPrint(
        '관리자 상품 조회 실패 (${response.statusCode}): '
        '${utf8.decode(response.bodyBytes)}',
      );

      return [];
    } catch (e) {
      lastAdminProductLoadError = '상품 목록을 불러오지 못했습니다. 다시 시도해 주세요.';

      debugPrint('관리자 상품 조회 통신 오류: $e');

      return [];
    }
  }

  Future<bool> saveLiveProducts(List<int> productIds) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('jwt_token');

      if (token == null || token.isEmpty) {
        debugPrint('라이브 상품 저장 실패: 로그인 정보 없음');
        return false;
      }

      final response = await http
          .put(
            Uri.parse('$baseUrl/live-setup'),
            headers: {
              'Content-Type': 'application/json; charset=UTF-8',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode(productIds),
          )
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        debugPrint('라이브 상품 저장 성공!');
        return true;
      }

      debugPrint(
        '라이브 상품 저장 실패 (${response.statusCode}): '
        '${utf8.decode(response.bodyBytes)}',
      );
      return false;
    } catch (e) {
      debugPrint('라이브 상품 저장 통신 오류: $e');
      return false;
    }
  }

  // 143-11-13: 관리자 추천 반찬 저장
  Future<bool> saveRecommendedProducts(List<int> productIds) async {
    try {
      // 추천 반찬은 최대 4개까지만 선택
      if (productIds.length > 10) {
        debugPrint('추천 반찬은 최대 10개까지만 선택할 수 있습니다.');
        return false;
      }

      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('jwt_token');

      if (token == null || token.isEmpty) {
        debugPrint('추천 반찬 저장 실패: 로그인 정보 없음');
        return false;
      }

      final response = await http
          .put(
            Uri.parse('$baseUrl/recommended-setup'),
            headers: {
              'Content-Type': 'application/json; charset=UTF-8',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode(productIds),
          )
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        debugPrint('추천 반찬 저장 성공!');
        return true;
      }

      debugPrint(
        '추천 반찬 저장 실패 (${response.statusCode}): '
        '${utf8.decode(response.bodyBytes)}',
      );
      return false;
    } catch (e) {
      debugPrint('추천 반찬 저장 통신 오류: $e');
      return false;
    }
  }

  // 146-2-8-5-7-1단계: 오늘 준비한 반찬 저장
  Future<bool> saveTodayPreparedProducts(List<int> productIds) async {
    try {
      if (productIds.length > 20) {
        debugPrint('지금 준비된 반찬은 최대 4개까지 선택할 수 있습니다.');
        return false;
      }

      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('jwt_token');

      if (token == null || token.isEmpty) {
        debugPrint('지금 준비된 반찬 저장 실패: 로그인 정보 없음');
        return false;
      }

      final response = await http
          .put(
            Uri.parse('$baseUrl/today-prepared-setup'),
            headers: {
              'Content-Type': 'application/json; charset=UTF-8',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode(productIds),
          )
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        debugPrint('지금 준비된 반찬 저장 성공!');
        return true;
      }

      debugPrint(
        '오늘 준비한 반찬 저장 실패 (${response.statusCode}): '
        '${utf8.decode(response.bodyBytes)}',
      );
      return false;
    } catch (e) {
      debugPrint('지금 준비된 반찬 저장 통신 오류: $e');
      return false;
    }
  }
}
