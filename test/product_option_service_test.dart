import 'dart:convert';
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../lib/services/product_option_service.dart';

// 153-12-4-8-3-2단계: 테스트용 JWT 토큰
const String testToken = 'test-jwt-token';

// 153-12-4-8-3-2단계: 테스트용 판매 옵션 데이터
Map<String, dynamic> createSampleOptionJson({
  int id = 6,
  int productId = 1,
  int regularPrice = 6000,
  String netWeight = '450g',
  bool isDefault = true,
  bool isSaleEnabled = true,
  int sortOrder = 0,
}) {
  return {
    'id': id,
    'productId': productId,
    'regularPrice': regularPrice,
    'netWeight': netWeight,
    'isDefault': isDefault,
    'isSaleEnabled': isSaleEnabled,
    'sortOrder': sortOrder,
  };
}

// 153-12-4-8-3-2단계: 테스트용 JSON 응답 생성
http.Response createJsonResponse(Object data, int statusCode) {
  return http.Response(
    jsonEncode(data),
    statusCode,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // 각 테스트 실행 전 가상의 로그인 정보 초기화
  setUp(() {
    SharedPreferences.setMockInitialValues({'jwt_token': testToken});
  });

  // 153-12-4-8-3-2단계: 테스트 환경 정상 작동 확인
  test('판매 옵션 API 테스트 환경 초기화 성공', () async {
    final mockClient = MockClient((request) async {
      return createJsonResponse([createSampleOptionJson()], 200);
    });

    addTearDown(mockClient.close);

    final service = ProductOptionService(client: mockClient);

    final headers = await service.buildAuthHeaders();

    expect(headers['Authorization'], 'Bearer $testToken');

    final options = await service.fetchAvailableOptions(1);

    expect(options.length, 1);
    expect(options.first.id, 6);
    expect(options.first.productId, 1);
    expect(options.first.regularPrice, 6000);
    expect(options.first.netWeight, '450g');
    expect(options.first.isDefault, true);
    expect(options.first.isSaleEnabled, true);
    expect(options.first.sortOrder, 0);
  });

  // 153-12-4-8-4-1단계: JWT 인증 및 요청 헤더 검증
  group('JWT 인증 및 요청 헤더 검증', () {
    test('정상 JWT 토큰 및 HTTP 요청 헤더 생성 성공', () async {
      final mockClient = MockClient((request) async {
        expect(request.headers['authorization'], 'Bearer $testToken');

        expect(
          request.headers['content-type'],
          'application/json; charset=UTF-8',
        );

        expect(request.headers['accept'], 'application/json');

        return createJsonResponse([], 200);
      });

      addTearDown(mockClient.close);

      final service = ProductOptionService(client: mockClient);

      final options = await service.fetchAvailableOptions(1);

      expect(options, isEmpty);
    });

    test('JWT 토큰이 없으면 HTTP 요청 차단', () async {
      SharedPreferences.setMockInitialValues({});

      int requestCount = 0;

      final mockClient = MockClient((request) async {
        requestCount++;

        return createJsonResponse([], 200);
      });

      addTearDown(mockClient.close);

      final service = ProductOptionService(client: mockClient);

      await expectLater(
        service.fetchAvailableOptions(1),
        throwsA(
          isA<ProductOptionException>()
              .having((e) => e.statusCode, 'statusCode', 401)
              .having((e) => e.message, 'message', '로그인이 필요합니다.'),
        ),
      );

      expect(requestCount, 0);
    });

    test('JWT 토큰이 빈 문자열이면 HTTP 요청 차단', () async {
      SharedPreferences.setMockInitialValues({'jwt_token': ''});

      int requestCount = 0;

      final mockClient = MockClient((request) async {
        requestCount++;

        return createJsonResponse([], 200);
      });

      addTearDown(mockClient.close);

      final service = ProductOptionService(client: mockClient);

      await expectLater(
        service.fetchAvailableOptions(1),
        throwsA(
          isA<ProductOptionException>().having(
            (e) => e.statusCode,
            'statusCode',
            401,
          ),
        ),
      );

      expect(requestCount, 0);
    });

    test('JWT 토큰이 공백이면 HTTP 요청 차단', () async {
      SharedPreferences.setMockInitialValues({'jwt_token': '   '});

      int requestCount = 0;

      final mockClient = MockClient((request) async {
        requestCount++;

        return createJsonResponse([], 200);
      });

      addTearDown(mockClient.close);

      final service = ProductOptionService(client: mockClient);

      await expectLater(
        service.fetchAvailableOptions(1),
        throwsA(
          isA<ProductOptionException>().having(
            (e) => e.statusCode,
            'statusCode',
            401,
          ),
        ),
      );

      expect(requestCount, 0);
    });
  });

  // 153-12-4-8-5-1단계: 고객용 판매 옵션 조회 검증
  group('고객용 판매 옵션 조회', () {
    test('고객용 GET 요청 주소 및 HTTP 메서드 검증', () async {
      final mockClient = MockClient((request) async {
        expect(request.method, 'GET');

        expect(request.url.path, '/api/products/1/options');

        return createJsonResponse([createSampleOptionJson()], 200);
      });

      addTearDown(mockClient.close);

      final service = ProductOptionService(client: mockClient);

      final options = await service.fetchAvailableOptions(1);

      expect(options.length, 1);
      expect(options.first.id, 6);
    });

    test('여러 판매 옵션 정상 조회 및 데이터 변환', () async {
      final mockClient = MockClient((request) async {
        return createJsonResponse([
          createSampleOptionJson(
            id: 6,
            regularPrice: 5000,
            netWeight: '400g',
            isDefault: true,
            sortOrder: 0,
          ),
          createSampleOptionJson(
            id: 7,
            regularPrice: 10000,
            netWeight: '800g',
            isDefault: false,
            sortOrder: 1,
          ),
        ], 200);
      });

      addTearDown(mockClient.close);

      final service = ProductOptionService(client: mockClient);

      final options = await service.fetchAvailableOptions(1);

      expect(options.length, 2);

      expect(options[0].id, 6);
      expect(options[0].regularPrice, 5000);
      expect(options[0].netWeight, '400g');
      expect(options[0].isDefault, true);
      expect(options[0].isSaleEnabled, true);
      expect(options[0].sortOrder, 0);

      expect(options[1].id, 7);
      expect(options[1].regularPrice, 10000);
      expect(options[1].netWeight, '800g');
      expect(options[1].isDefault, false);
      expect(options[1].isSaleEnabled, true);
      expect(options[1].sortOrder, 1);
    });

    test('판매 가능 옵션이 없으면 정상적인 빈 목록 반환', () async {
      final mockClient = MockClient((request) async {
        return createJsonResponse([], 200);
      });

      addTearDown(mockClient.close);

      final service = ProductOptionService(client: mockClient);

      final options = await service.fetchAvailableOptions(1);

      expect(options, isEmpty);
    });

    test('고객용 판매 옵션 조회 실패 시 서버 오류 전달', () async {
      final mockClient = MockClient((request) async {
        return createJsonResponse({'message': '상품을 찾을 수 없습니다.'}, 400);
      });

      addTearDown(mockClient.close);

      final service = ProductOptionService(client: mockClient);

      await expectLater(
        service.fetchAvailableOptions(999999),
        throwsA(
          isA<ProductOptionException>()
              .having((e) => e.statusCode, 'statusCode', 400)
              .having((e) => e.message, 'message', '상품을 찾을 수 없습니다.'),
        ),
      );
    });
  });

  // 153-12-4-8-6-1단계: 관리자용 전체 판매 옵션 조회 검증
  group('관리자용 전체 판매 옵션 조회', () {
    test('관리자용 GET 요청 주소 및 HTTP 메서드 검증', () async {
      final mockClient = MockClient((request) async {
        expect(request.method, 'GET');

        expect(request.url.path, '/api/products/1/options/admin');

        expect(request.headers['authorization'], 'Bearer $testToken');

        return createJsonResponse([createSampleOptionJson()], 200);
      });

      addTearDown(mockClient.close);

      final service = ProductOptionService(client: mockClient);

      final options = await service.fetchAllOptions(1);

      expect(options.length, 1);
      expect(options.first.id, 6);
    });

    test('판매 중지 옵션을 포함한 전체 옵션 정상 조회', () async {
      final mockClient = MockClient((request) async {
        return createJsonResponse([
          createSampleOptionJson(
            id: 6,
            regularPrice: 5000,
            netWeight: '400g',
            isDefault: true,
            isSaleEnabled: true,
            sortOrder: 0,
          ),
          createSampleOptionJson(
            id: 7,
            regularPrice: 10000,
            netWeight: '800g',
            isDefault: false,
            isSaleEnabled: false,
            sortOrder: 1,
          ),
        ], 200);
      });

      addTearDown(mockClient.close);

      final service = ProductOptionService(client: mockClient);

      final options = await service.fetchAllOptions(1);

      expect(options.length, 2);

      expect(options[0].id, 6);
      expect(options[0].regularPrice, 5000);
      expect(options[0].netWeight, '400g');
      expect(options[0].isDefault, true);
      expect(options[0].isSaleEnabled, true);
      expect(options[0].sortOrder, 0);

      expect(options[1].id, 7);
      expect(options[1].regularPrice, 10000);
      expect(options[1].netWeight, '800g');
      expect(options[1].isDefault, false);
      expect(options[1].isSaleEnabled, false);
      expect(options[1].sortOrder, 1);
    });

    test('등록된 판매 옵션이 없으면 빈 목록 반환', () async {
      final mockClient = MockClient((request) async {
        return createJsonResponse([], 200);
      });

      addTearDown(mockClient.close);

      final service = ProductOptionService(client: mockClient);

      final options = await service.fetchAllOptions(1);

      expect(options, isEmpty);
    });

    test('관리자 권한이 없으면 403 오류 전달', () async {
      final mockClient = MockClient((request) async {
        return createJsonResponse({'message': '관리자만 접근할 수 있습니다.'}, 403);
      });

      addTearDown(mockClient.close);

      final service = ProductOptionService(client: mockClient);

      await expectLater(
        service.fetchAllOptions(1),
        throwsA(
          isA<ProductOptionException>()
              .having((e) => e.statusCode, 'statusCode', 403)
              .having((e) => e.message, 'message', '관리자만 접근할 수 있습니다.'),
        ),
      );
    });
  });

  // 153-12-4-8-7-1단계: 판매 옵션 추가 검증
  group('판매 옵션 추가 POST', () {
    test('판매 옵션 추가 요청 주소 및 데이터 검증', () async {
      final mockClient = MockClient((request) async {
        expect(request.method, 'POST');

        expect(request.url.path, '/api/products/1/options');

        expect(request.headers['authorization'], 'Bearer $testToken');

        final body = jsonDecode(request.body);

        expect(body, {
          'regularPrice': 10000,
          'netWeight': '800g',
          'isDefault': false,
          'isSaleEnabled': true,
          'sortOrder': 1,
        });

        return createJsonResponse(
          createSampleOptionJson(
            id: 7,
            regularPrice: 10000,
            netWeight: '800g',
            isDefault: false,
            isSaleEnabled: true,
            sortOrder: 1,
          ),
          201,
        );
      });

      addTearDown(mockClient.close);

      final service = ProductOptionService(client: mockClient);

      final option = await service.createOption(
        productId: 1,
        regularPrice: 10000,
        netWeight: ' 800g ',
        sortOrder: 1,
      );

      expect(option.id, 7);
      expect(option.productId, 1);
      expect(option.regularPrice, 10000);
      expect(option.netWeight, '800g');
      expect(option.isDefault, false);
      expect(option.isSaleEnabled, true);
      expect(option.sortOrder, 1);
    });

    test('저렴한 신규 옵션의 서버 자동 기본 지정 응답 처리', () async {
      final mockClient = MockClient((request) async {
        final body = jsonDecode(request.body);

        // Flutter에서는 기본 옵션을 직접 지정하지 않음
        expect(body['isDefault'], false);

        return createJsonResponse(
          createSampleOptionJson(
            id: 8,
            regularPrice: 5000,
            netWeight: '350g',
            isDefault: true,
            isSaleEnabled: true,
            sortOrder: 2,
          ),
          201,
        );
      });

      addTearDown(mockClient.close);

      final service = ProductOptionService(client: mockClient);

      final option = await service.createOption(
        productId: 1,
        regularPrice: 5000,
        netWeight: '350g',
        sortOrder: 2,
      );

      expect(option.id, 8);
      expect(option.regularPrice, 5000);
      expect(option.netWeight, '350g');
      expect(option.isDefault, true);
    });

    test('판매 중지 상태로 신규 옵션 등록 요청', () async {
      final mockClient = MockClient((request) async {
        final body = jsonDecode(request.body);

        expect(body['isDefault'], false);
        expect(body['isSaleEnabled'], false);
        expect(body['sortOrder'], 0);

        return createJsonResponse(
          createSampleOptionJson(
            id: 9,
            regularPrice: 15000,
            netWeight: '1kg',
            isDefault: false,
            isSaleEnabled: false,
            sortOrder: 0,
          ),
          201,
        );
      });

      addTearDown(mockClient.close);

      final service = ProductOptionService(client: mockClient);

      final option = await service.createOption(
        productId: 1,
        regularPrice: 15000,
        netWeight: '1kg',
        isSaleEnabled: false,
      );

      expect(option.isDefault, false);
      expect(option.isSaleEnabled, false);
      expect(option.sortOrder, 0);
    });

    test('판매 옵션 추가 실패 시 서버 오류 전달', () async {
      final mockClient = MockClient((request) async {
        return createJsonResponse({'message': '판매가격은 1원 이상이어야 합니다.'}, 400);
      });

      addTearDown(mockClient.close);

      final service = ProductOptionService(client: mockClient);

      await expectLater(
        service.createOption(productId: 1, regularPrice: 0, netWeight: '400g'),
        throwsA(
          isA<ProductOptionException>()
              .having((e) => e.statusCode, 'statusCode', 400)
              .having((e) => e.message, 'message', '판매가격은 1원 이상이어야 합니다.'),
        ),
      );
    });
  });

  // 153-12-4-8-8-1단계: 판매 옵션 수정 검증
  group('판매 옵션 수정 PUT', () {
    test('판매 옵션 수정 요청 주소 및 데이터 검증', () async {
      final mockClient = MockClient((request) async {
        expect(request.method, 'PUT');

        expect(request.url.path, '/api/products/1/options/7');

        expect(request.headers['authorization'], 'Bearer $testToken');

        final body = jsonDecode(request.body);

        expect(body, {
          'regularPrice': 12000,
          'netWeight': '900g',
          'isDefault': false,
          'isSaleEnabled': true,
          'sortOrder': 1,
        });

        return createJsonResponse(
          createSampleOptionJson(
            id: 7,
            regularPrice: 12000,
            netWeight: '900g',
            isDefault: false,
            isSaleEnabled: true,
            sortOrder: 1,
          ),
          200,
        );
      });

      addTearDown(mockClient.close);

      final service = ProductOptionService(client: mockClient);

      final option = await service.updateOption(
        productId: 1,
        optionId: 7,
        regularPrice: 12000,
        netWeight: ' 900g ',
        isDefault: false,
        isSaleEnabled: true,
        sortOrder: 1,
      );

      expect(option.id, 7);
      expect(option.productId, 1);
      expect(option.regularPrice, 12000);
      expect(option.netWeight, '900g');
      expect(option.isDefault, false);
      expect(option.isSaleEnabled, true);
      expect(option.sortOrder, 1);
    });

    test('기존 기본 옵션 가격 인상 후 일반 옵션 응답 처리', () async {
      final mockClient = MockClient((request) async {
        final body = jsonDecode(request.body);

        expect(body['regularPrice'], 12000);
        expect(body['isDefault'], true);

        return createJsonResponse(
          createSampleOptionJson(
            id: 6,
            regularPrice: 12000,
            netWeight: '450g',
            isDefault: false,
          ),
          200,
        );
      });

      addTearDown(mockClient.close);

      final service = ProductOptionService(client: mockClient);

      final option = await service.updateOption(
        productId: 1,
        optionId: 6,
        regularPrice: 12000,
        netWeight: '450g',
        isDefault: true,
        isSaleEnabled: true,
        sortOrder: 0,
      );

      expect(option.regularPrice, 12000);
      expect(option.isDefault, false);
    });

    test('일반 옵션 가격 인하 후 기본 옵션 응답 처리', () async {
      final mockClient = MockClient((request) async {
        final body = jsonDecode(request.body);

        expect(body['regularPrice'], 4000);
        expect(body['isDefault'], false);

        return createJsonResponse(
          createSampleOptionJson(
            id: 7,
            regularPrice: 4000,
            netWeight: '300g',
            isDefault: true,
            sortOrder: 1,
          ),
          200,
        );
      });

      addTearDown(mockClient.close);

      final service = ProductOptionService(client: mockClient);

      final option = await service.updateOption(
        productId: 1,
        optionId: 7,
        regularPrice: 4000,
        netWeight: '300g',
        isDefault: false,
        isSaleEnabled: true,
        sortOrder: 1,
      );

      expect(option.id, 7);
      expect(option.regularPrice, 4000);
      expect(option.netWeight, '300g');
      expect(option.isDefault, true);
    });

    test('판매 옵션 수정 실패 시 서버 오류 전달', () async {
      final mockClient = MockClient((request) async {
        return createJsonResponse({'message': '판매가격은 1원 이상이어야 합니다.'}, 400);
      });

      addTearDown(mockClient.close);

      final service = ProductOptionService(client: mockClient);

      await expectLater(
        service.updateOption(
          productId: 1,
          optionId: 6,
          regularPrice: 0,
          netWeight: '450g',
          isDefault: true,
          isSaleEnabled: true,
          sortOrder: 0,
        ),
        throwsA(
          isA<ProductOptionException>()
              .having((e) => e.statusCode, 'statusCode', 400)
              .having((e) => e.message, 'message', '판매가격은 1원 이상이어야 합니다.'),
        ),
      );
    });
  });

  // 153-12-4-8-9-1단계: 개별 판매 옵션 판매 상태 변경 검증
  group('개별 판매 옵션 판매 중지 및 재개', () {
    test('기존 옵션 정보를 유지하면서 판매 중지 성공', () async {
      int requestCount = 0;

      final mockClient = MockClient((request) async {
        requestCount++;

        if (requestCount == 1) {
          expect(request.method, 'GET');
          expect(request.url.path, '/api/products/1/options/admin');

          return createJsonResponse([
            createSampleOptionJson(),
            createSampleOptionJson(
              id: 7,
              regularPrice: 10000,
              netWeight: '800g',
              isDefault: false,
              sortOrder: 1,
            ),
          ], 200);
        }

        expect(requestCount, 2);
        expect(request.method, 'PUT');
        expect(request.url.path, '/api/products/1/options/7');

        final body = jsonDecode(request.body);

        expect(body, {
          'regularPrice': 10000,
          'netWeight': '800g',
          'isDefault': false,
          'isSaleEnabled': false,
          'sortOrder': 1,
        });

        return createJsonResponse(
          createSampleOptionJson(
            id: 7,
            regularPrice: 10000,
            netWeight: '800g',
            isDefault: false,
            isSaleEnabled: false,
            sortOrder: 1,
          ),
          200,
        );
      });

      addTearDown(mockClient.close);

      final service = ProductOptionService(client: mockClient);

      final option = await service.updateOptionSaleStatus(
        productId: 1,
        optionId: 7,
        isSaleEnabled: false,
      );

      expect(requestCount, 2);
      expect(option.id, 7);
      expect(option.regularPrice, 10000);
      expect(option.netWeight, '800g');
      expect(option.isDefault, false);
      expect(option.isSaleEnabled, false);
      expect(option.sortOrder, 1);
    });

    test('판매 중지 옵션 재개 및 기본 옵션 응답 처리', () async {
      int requestCount = 0;

      final mockClient = MockClient((request) async {
        requestCount++;

        if (requestCount == 1) {
          expect(request.method, 'GET');
          expect(request.url.path, '/api/products/1/options/admin');

          return createJsonResponse([
            createSampleOptionJson(),
            createSampleOptionJson(
              id: 7,
              regularPrice: 5000,
              netWeight: '350g',
              isDefault: false,
              isSaleEnabled: false,
              sortOrder: 1,
            ),
          ], 200);
        }

        expect(requestCount, 2);
        expect(request.method, 'PUT');
        expect(request.url.path, '/api/products/1/options/7');

        final body = jsonDecode(request.body);

        expect(body, {
          'regularPrice': 5000,
          'netWeight': '350g',
          'isDefault': false,
          'isSaleEnabled': true,
          'sortOrder': 1,
        });

        return createJsonResponse(
          createSampleOptionJson(
            id: 7,
            regularPrice: 5000,
            netWeight: '350g',
            isDefault: true,
            isSaleEnabled: true,
            sortOrder: 1,
          ),
          200,
        );
      });

      addTearDown(mockClient.close);

      final service = ProductOptionService(client: mockClient);

      final option = await service.updateOptionSaleStatus(
        productId: 1,
        optionId: 7,
        isSaleEnabled: true,
      );

      expect(requestCount, 2);
      expect(option.id, 7);
      expect(option.regularPrice, 5000);
      expect(option.netWeight, '350g');
      expect(option.isDefault, true);
      expect(option.isSaleEnabled, true);
    });

    test('마지막 판매 가능 옵션 중지 시 서버 오류 전달', () async {
      int requestCount = 0;

      const errorMessage = '마지막 판매 가능 옵션은 판매 중지할 수 없습니다.';

      final mockClient = MockClient((request) async {
        requestCount++;

        if (requestCount == 1) {
          expect(request.method, 'GET');

          return createJsonResponse([createSampleOptionJson()], 200);
        }

        expect(requestCount, 2);
        expect(request.method, 'PUT');

        final body = jsonDecode(request.body);

        expect(body['isSaleEnabled'], false);
        expect(body['isDefault'], true);

        return createJsonResponse({'message': errorMessage}, 400);
      });

      addTearDown(mockClient.close);

      final service = ProductOptionService(client: mockClient);

      await expectLater(
        service.updateOptionSaleStatus(
          productId: 1,
          optionId: 6,
          isSaleEnabled: false,
        ),
        throwsA(
          isA<ProductOptionException>()
              .having((e) => e.statusCode, 'statusCode', 400)
              .having((e) => e.message, 'message', errorMessage),
        ),
      );

      expect(requestCount, 2);
    });

    test('이미 동일한 판매 상태이면 PUT 요청 생략', () async {
      int requestCount = 0;

      final mockClient = MockClient((request) async {
        requestCount++;

        expect(request.method, 'GET');

        return createJsonResponse([createSampleOptionJson()], 200);
      });

      addTearDown(mockClient.close);

      final service = ProductOptionService(client: mockClient);

      final option = await service.updateOptionSaleStatus(
        productId: 1,
        optionId: 6,
        isSaleEnabled: true,
      );

      expect(requestCount, 1);
      expect(option.id, 6);
      expect(option.isSaleEnabled, true);
    });

    test('존재하지 않는 옵션의 판매 상태 변경 차단', () async {
      int requestCount = 0;

      final mockClient = MockClient((request) async {
        requestCount++;

        expect(request.method, 'GET');

        return createJsonResponse([createSampleOptionJson()], 200);
      });

      addTearDown(mockClient.close);

      final service = ProductOptionService(client: mockClient);

      await expectLater(
        service.updateOptionSaleStatus(
          productId: 1,
          optionId: 999999,
          isSaleEnabled: false,
        ),
        throwsA(
          isA<ProductOptionException>().having(
            (e) => e.message,
            'message',
            '해당 판매 옵션을 찾을 수 없습니다.',
          ),
        ),
      );

      expect(requestCount, 1);
    });
  });

  // 153-12-4-8-10-1단계: 서버 오류 및 통신 예외 처리 검증
  group('서버 오류 및 통신 예외 처리', () {
    test('로그인 정보 만료 시 401 오류 전달', () async {
      const errorMessage = '로그인 정보가 만료되었거나 올바르지 않습니다.';

      final mockClient = MockClient((request) async {
        return createJsonResponse({'message': errorMessage}, 401);
      });

      addTearDown(mockClient.close);

      final service = ProductOptionService(client: mockClient);

      await expectLater(
        service.fetchAvailableOptions(1),
        throwsA(
          isA<ProductOptionException>()
              .having((e) => e.statusCode, 'statusCode', 401)
              .having((e) => e.message, 'message', errorMessage),
        ),
      );
    });

    test('서버 내부 오류 500 처리', () async {
      final mockClient = MockClient((request) async {
        return createJsonResponse({'message': '서버 내부 오류가 발생했습니다.'}, 500);
      });

      addTearDown(mockClient.close);

      final service = ProductOptionService(client: mockClient);

      await expectLater(
        service.fetchAvailableOptions(1),
        throwsA(
          isA<ProductOptionException>()
              .having((e) => e.statusCode, 'statusCode', 500)
              .having((e) => e.message, 'message', '서버 내부 오류가 발생했습니다.'),
        ),
      );
    });

    test('JSON이 아닌 서버 오류 응답 처리', () async {
      final mockClient = MockClient((request) async {
        return http.Response('<html>Service Unavailable</html>', 503);
      });

      addTearDown(mockClient.close);

      final service = ProductOptionService(client: mockClient);

      await expectLater(
        service.fetchAvailableOptions(1),
        throwsA(
          isA<ProductOptionException>()
              .having((e) => e.statusCode, 'statusCode', 503)
              .having((e) => e.message, 'message', '판매 옵션을 불러오지 못했습니다.'),
        ),
      );
    });

    test('서버 연결 실패 처리', () async {
      final mockClient = MockClient((request) async {
        throw http.ClientException('Connection failed');
      });

      addTearDown(mockClient.close);

      final service = ProductOptionService(client: mockClient);

      await expectLater(
        service.fetchAvailableOptions(1),
        throwsA(
          isA<ProductOptionException>().having(
            (e) => e.message,
            'message',
            '서버에 연결할 수 없습니다.',
          ),
        ),
      );
    });

    test('서버 응답 시간 초과 처리', () async {
      final mockClient = MockClient((request) async {
        throw TimeoutException('Request timeout');
      });

      addTearDown(mockClient.close);

      final service = ProductOptionService(client: mockClient);

      await expectLater(
        service.fetchAvailableOptions(1),
        throwsA(
          isA<ProductOptionException>().having(
            (e) => e.message,
            'message',
            '서버 응답 시간이 초과되었습니다.',
          ),
        ),
      );
    });

    test('잘못된 JSON 응답 형식 처리', () async {
      final mockClient = MockClient((request) async {
        return http.Response('invalid-json', 200);
      });

      addTearDown(mockClient.close);

      final service = ProductOptionService(client: mockClient);

      await expectLater(
        service.fetchAvailableOptions(1),
        throwsA(
          isA<ProductOptionException>().having(
            (e) => e.message,
            'message',
            '판매 옵션 응답 형식이 올바르지 않습니다.',
          ),
        ),
      );
    });

    test('잘못된 판매 옵션 데이터 타입 처리', () async {
      final mockClient = MockClient((request) async {
        final data = createSampleOptionJson();

        // 정상 int 타입을 잘못된 String 타입으로 변경
        data['regularPrice'] = '6000';

        return createJsonResponse([data], 200);
      });

      addTearDown(mockClient.close);

      final service = ProductOptionService(client: mockClient);

      await expectLater(
        service.fetchAvailableOptions(1),
        throwsA(
          isA<ProductOptionException>().having(
            (e) => e.message,
            'message',
            '판매 옵션 데이터 형식이 올바르지 않습니다.',
          ),
        ),
      );
    });

    test('판매 옵션 추가 시간 초과 시 자동 재시도 방지', () async {
      int requestCount = 0;

      final mockClient = MockClient((request) async {
        requestCount++;

        expect(request.method, 'POST');

        throw TimeoutException('Request timeout');
      });

      addTearDown(mockClient.close);

      final service = ProductOptionService(client: mockClient);

      await expectLater(
        service.createOption(
          productId: 1,
          regularPrice: 10000,
          netWeight: '800g',
        ),
        throwsA(
          isA<ProductOptionException>().having(
            (e) => e.message,
            'message',
            '서버 응답 시간이 초과되었습니다. '
                '판매 옵션 목록을 다시 확인해주세요.',
          ),
        ),
      );

      expect(requestCount, 1);
    });
  });
}
