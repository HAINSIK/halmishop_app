import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:halmishop_app/services/admin_notification_service.dart';
import 'package:halmishop_app/services/api_config.dart';

// ==========================================
// 153-15-4-1-6-3-1단계:
// 관리자 실시간 알림 API 서비스 자동 테스트
//
// HTTP 요청 및 JWT 헤더 검증
// 정상 응답 및 한글 데이터 검증
// 인증 및 권한 오류 검증
// 네트워크 및 타임아웃 검증
// 이벤트 기준점 및 페이지 보호
// 외부 HTTP Client 관리 검증
// ==========================================

const testToken = 'admin-test-token';

// 정상 이벤트 JSON
Map<String, dynamic> eventJson({
  int id = 101,
  int orderId = 201,
  String eventType = 'NEW_ORDER',
}) {
  return {
    'id': id,
    'orderId': orderId,
    'eventType': eventType,
    'customerName': '테스트손님',
    'totalPrice': 11000,
    'createdAt': '2026-12-21T11:10:53.978257',
  };
}

// 정상 페이지 JSON
Map<String, dynamic> pageJson({
  required List<dynamic> events,
  required int lastEventId,
  bool hasMore = false,
}) {
  return {'events': events, 'lastEventId': lastEventId, 'hasMore': hasMore};
}

// UTF-8 JSON 응답 생성
http.Response jsonResponse(Object? body, {int statusCode = 200}) {
  return http.Response.bytes(
    utf8.encode(jsonEncode(body)),
    statusCode,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );
}

// 지정된 응답을 반환하는 테스트 서비스
AdminNotificationService serviceWithResponse(http.Response response) {
  final client = MockClient((request) async {
    return response;
  });

  addTearDown(client.close);

  return AdminNotificationService(client: client);
}

// API 전용 예외 검증
Matcher notificationError(
  AdminNotificationErrorType type, {
  int? statusCode,
  bool requiresStop = false,
}) {
  return isA<AdminNotificationException>()
      .having((error) => error.type, 'type', type)
      .having((error) => error.statusCode, 'statusCode', statusCode)
      .having((error) => error.requiresStop, 'requiresStop', requiresStop);
}

// 외부 Client 종료 여부 확인용
class TrackingMockClient extends MockClient {
  int closeCount = 0;

  TrackingMockClient()
    : super((request) async {
        return jsonResponse({'lastEventId': 101});
      });

  @override
  void close() {
    closeCount++;
    super.close();
  }
}

void main() {
  // ==========================================
  // 1. 정상 HTTP 요청 및 응답
  // ==========================================

  group('관리자 알림 정상 API 요청', () {
    test('01. 기준점 API 주소 및 GET 요청 검증', () async {
      final client = MockClient((request) async {
        expect(request.method, 'GET');

        expect(
          request.url.toString(),
          '${ApiConfig.baseUrl}/api/admin/notifications/baseline',
        );

        return jsonResponse({'lastEventId': 243});
      });

      addTearDown(client.close);

      final service = AdminNotificationService(client: client);

      final result = await service.fetchBaseline(token: testToken);

      expect(result.lastEventId, 243);
    });

    test('02. JWT 인증 헤더 및 Accept 헤더 전달', () async {
      final client = MockClient((request) async {
        expect(request.headers['authorization'], 'Bearer $testToken');

        expect(request.headers['accept'], 'application/json');

        return jsonResponse({'lastEventId': 0});
      });

      addTearDown(client.close);

      final service = AdminNotificationService(client: client);

      final result = await service.fetchBaseline(token: testToken);

      expect(result.lastEventId, 0);
    });

    test('03. 이벤트 API 주소 및 기본 조회 조건 검증', () async {
      final client = MockClient((request) async {
        expect(request.method, 'GET');

        final expectedUri = Uri.parse(
          '${ApiConfig.baseUrl}/api/admin/notifications/events',
        );

        expect(request.url.path, expectedUri.path);
        expect(request.url.origin, expectedUri.origin);

        expect(request.url.queryParameters['afterId'], '100');

        expect(request.url.queryParameters['limit'], '50');

        expect(request.headers['authorization'], 'Bearer $testToken');

        return jsonResponse(
          pageJson(events: [eventJson(id: 101)], lastEventId: 101),
        );
      });

      addTearDown(client.close);

      final service = AdminNotificationService(client: client);

      final result = await service.fetchEvents(token: testToken, afterId: 100);

      expect(result.eventCount, 1);
      expect(result.lastEventId, 101);
    });

    test('04. 사용자 지정 조회 수량 전달', () async {
      final client = MockClient((request) async {
        expect(request.url.queryParameters['afterId'], '243');

        expect(request.url.queryParameters['limit'], '100');

        return jsonResponse(pageJson(events: [], lastEventId: 243));
      });

      addTearDown(client.close);

      final service = AdminNotificationService(client: client);

      final result = await service.fetchEvents(
        token: testToken,
        afterId: 243,
        limit: 100,
      );

      expect(result.eventCount, 0);
      expect(result.lastEventId, 243);
    });

    test('05. 신규 주문 및 입금 요청 한글 응답 정상 변환', () async {
      final service = serviceWithResponse(
        jsonResponse(
          pageJson(
            events: [
              eventJson(id: 101),
              eventJson(id: 103, eventType: 'PAYMENT_REQUEST'),
            ],
            lastEventId: 103,
          ),
        ),
      );

      final result = await service.fetchEvents(token: testToken, afterId: 100);

      expect(result.eventCount, 2);
      expect(result.lastEventId, 103);
      expect(result.events.first.customerName, '테스트손님');
      expect(result.events.first.totalPrice, 11000);
      expect(result.events.first.isNewOrder, isTrue);
      expect(result.events.last.isPaymentRequest, isTrue);
      expect(result.hasMore, isFalse);
    });

    test('06. 신규 이벤트가 없는 경우 기존 기준점 유지', () async {
      final service = serviceWithResponse(
        jsonResponse(pageJson(events: [], lastEventId: 243)),
      );

      final result = await service.fetchEvents(token: testToken, afterId: 243);

      expect(result.events, isEmpty);
      expect(result.hasEvents, isFalse);
      expect(result.hasMore, isFalse);
      expect(result.lastEventId, 243);
    });

    test('07. 정상적인 추가 페이지 응답 허용', () async {
      final service = serviceWithResponse(
        jsonResponse(
          pageJson(
            events: [eventJson(id: 101), eventJson(id: 103)],
            lastEventId: 103,
            hasMore: true,
          ),
        ),
      );

      final result = await service.fetchEvents(
        token: testToken,
        afterId: 100,
        limit: 2,
      );

      expect(result.eventCount, 2);
      expect(result.lastEventId, 103);
      expect(result.hasMore, isTrue);
    });

    test('08. 연속 페이지 조회 및 기준점 전달', () async {
      int requestCount = 0;

      final client = MockClient((request) async {
        requestCount++;

        if (requestCount == 1) {
          expect(request.url.queryParameters['afterId'], '100');

          return jsonResponse(
            pageJson(
              events: [eventJson(id: 101), eventJson(id: 103)],
              lastEventId: 103,
              hasMore: true,
            ),
          );
        }

        expect(request.url.queryParameters['afterId'], '103');

        return jsonResponse(
          pageJson(events: [eventJson(id: 105)], lastEventId: 105),
        );
      });

      addTearDown(client.close);

      final service = AdminNotificationService(client: client);

      final first = await service.fetchEvents(
        token: testToken,
        afterId: 100,
        limit: 2,
      );

      final second = await service.fetchEvents(
        token: testToken,
        afterId: first.lastEventId,
        limit: 2,
      );

      expect(first.hasMore, isTrue);
      expect(second.hasMore, isFalse);
      expect(second.lastEventId, 105);
      expect(requestCount, 2);

      expect(
        [...first.events, ...second.events].map((event) => event.id).toList(),
        [101, 103, 105],
      );
    });
  });

  // ==========================================
  // 2. 잘못된 요청 사전 차단
  // ==========================================

  group('관리자 알림 요청 조건 보호', () {
    late int requestCount;
    late AdminNotificationService service;

    setUp(() {
      requestCount = 0;

      final client = MockClient((request) async {
        requestCount++;

        return jsonResponse({'lastEventId': 0});
      });

      addTearDown(client.close);

      service = AdminNotificationService(client: client);
    });

    test('09. 빈 JWT 기준점 요청 차단', () async {
      await expectLater(
        service.fetchBaseline(token: ''),
        throwsA(
          notificationError(
            AdminNotificationErrorType.unauthorized,
            requiresStop: true,
          ),
        ),
      );

      expect(requestCount, 0);
    });

    test('10. 공백 JWT 이벤트 요청 차단', () async {
      await expectLater(
        service.fetchEvents(token: '   ', afterId: 0),
        throwsA(
          notificationError(
            AdminNotificationErrorType.unauthorized,
            requiresStop: true,
          ),
        ),
      );

      expect(requestCount, 0);
    });

    test('11. 음수 조회 기준점 차단', () async {
      await expectLater(
        service.fetchEvents(token: testToken, afterId: -1),
        throwsA(notificationError(AdminNotificationErrorType.badRequest)),
      );

      expect(requestCount, 0);
    });

    test('12. 조회 수량 0 및 음수 차단', () async {
      for (final limit in [0, -1]) {
        await expectLater(
          service.fetchEvents(token: testToken, afterId: 0, limit: limit),
          throwsA(notificationError(AdminNotificationErrorType.badRequest)),
        );
      }

      expect(requestCount, 0);
    });

    test('13. 최대 조회 수량 초과 차단', () async {
      await expectLater(
        service.fetchEvents(token: testToken, afterId: 0, limit: 101),
        throwsA(notificationError(AdminNotificationErrorType.badRequest)),
      );

      expect(requestCount, 0);
    });
  });

  // ==========================================
  // 3. HTTP 응답 상태별 오류 검증
  // ==========================================

  group('관리자 알림 HTTP 오류 보호', () {
    test('14. 기준점 API 401 인증 실패', () async {
      final service = serviceWithResponse(http.Response('Unauthorized', 401));

      await expectLater(
        service.fetchBaseline(token: testToken),
        throwsA(
          notificationError(
            AdminNotificationErrorType.unauthorized,
            statusCode: 401,
            requiresStop: true,
          ),
        ),
      );
    });

    test('15. 이벤트 API 401 인증 실패', () async {
      final service = serviceWithResponse(http.Response('Unauthorized', 401));

      await expectLater(
        service.fetchEvents(token: testToken, afterId: 100),
        throwsA(
          notificationError(
            AdminNotificationErrorType.unauthorized,
            statusCode: 401,
            requiresStop: true,
          ),
        ),
      );
    });

    test('16. 기준점 API 403 관리자 권한 없음', () async {
      final service = serviceWithResponse(http.Response('Forbidden', 403));

      await expectLater(
        service.fetchBaseline(token: testToken),
        throwsA(
          notificationError(
            AdminNotificationErrorType.forbidden,
            statusCode: 403,
            requiresStop: true,
          ),
        ),
      );
    });

    test('17. 이벤트 API 403 관리자 권한 없음', () async {
      final service = serviceWithResponse(http.Response('Forbidden', 403));

      await expectLater(
        service.fetchEvents(token: testToken, afterId: 100),
        throwsA(
          notificationError(
            AdminNotificationErrorType.forbidden,
            statusCode: 403,
            requiresStop: true,
          ),
        ),
      );
    });

    test('18. HTTP 400 잘못된 조회 조건', () async {
      final service = serviceWithResponse(http.Response('Bad Request', 400));

      await expectLater(
        service.fetchEvents(token: testToken, afterId: 100),
        throwsA(
          notificationError(
            AdminNotificationErrorType.badRequest,
            statusCode: 400,
          ),
        ),
      );
    });

    test('19. HTTP 500 서버 오류', () async {
      final service = serviceWithResponse(
        http.Response('Internal Server Error', 500),
      );

      await expectLater(
        service.fetchBaseline(token: testToken),
        throwsA(
          notificationError(AdminNotificationErrorType.server, statusCode: 500),
        ),
      );
    });

    test('20. HTTP 404 및 503 응답 보호', () async {
      for (final statusCode in [404, 503]) {
        final service = serviceWithResponse(
          http.Response('Server Error', statusCode),
        );

        await expectLater(
          service.fetchEvents(token: testToken, afterId: 100),
          throwsA(
            notificationError(
              AdminNotificationErrorType.server,
              statusCode: statusCode,
            ),
          ),
        );
      }
    });
  });

  // ==========================================
  // 4. 네트워크 및 타임아웃 보호
  // ==========================================

  group('관리자 알림 통신 실패 보호', () {
    test('21. 네트워크 연결 실패', () async {
      final client = MockClient((request) async {
        throw http.ClientException('Network connection failed', request.url);
      });

      addTearDown(client.close);

      final service = AdminNotificationService(client: client);

      await expectLater(
        service.fetchBaseline(token: testToken),
        throwsA(notificationError(AdminNotificationErrorType.network)),
      );
    });

    test('22. TimeoutException 오류 변환', () async {
      final client = MockClient((request) async {
        throw TimeoutException('Simulated timeout');
      });

      addTearDown(client.close);

      final service = AdminNotificationService(client: client);

      await expectLater(
        service.fetchEvents(token: testToken, afterId: 100),
        throwsA(notificationError(AdminNotificationErrorType.timeout)),
      );
    });

    test('23. 실제 요청 제한 시간 10초 초과 보호', () async {
      final pendingResponse = Completer<http.Response>();

      final client = MockClient((request) {
        return pendingResponse.future;
      });

      addTearDown(client.close);

      final service = AdminNotificationService(client: client);

      expect(
        AdminNotificationService.requestTimeout,
        const Duration(seconds: 10),
      );

      try {
        await expectLater(
          service.fetchBaseline(token: testToken),
          throwsA(notificationError(AdminNotificationErrorType.timeout)),
        );
      } finally {
        if (!pendingResponse.isCompleted) {
          pendingResponse.complete(jsonResponse({'lastEventId': 0}));
        }
      }
    });
  });

  // ==========================================
  // 5. 잘못된 서버 응답 보호
  // ==========================================

  group('관리자 알림 서버 응답 보호', () {
    test('24. 잘못된 JSON 응답 차단', () async {
      final service = serviceWithResponse(http.Response('{INVALID_JSON', 200));

      await expectLater(
        service.fetchBaseline(token: testToken),
        throwsA(notificationError(AdminNotificationErrorType.invalidResponse)),
      );
    });

    test('25. JSON 객체가 아닌 응답 차단', () async {
      for (final body in <Object?>[[], null, 'INVALID_RESPONSE', 123]) {
        final service = serviceWithResponse(jsonResponse(body));

        await expectLater(
          service.fetchBaseline(token: testToken),
          throwsA(
            notificationError(AdminNotificationErrorType.invalidResponse),
          ),
        );
      }
    });

    test('26. 잘못된 UTF-8 응답 차단', () async {
      final service = serviceWithResponse(
        http.Response.bytes([0xFF, 0xFE, 0xFF], 200),
      );

      await expectLater(
        service.fetchBaseline(token: testToken),
        throwsA(notificationError(AdminNotificationErrorType.invalidResponse)),
      );
    });

    test('27. 잘못된 기준점 모델 응답 차단', () async {
      for (final body in <Map<String, dynamic>>[
        {},
        {'lastEventId': -1},
        {'lastEventId': '101'},
        {'lastEventId': null},
      ]) {
        final service = serviceWithResponse(jsonResponse(body));

        await expectLater(
          service.fetchBaseline(token: testToken),
          throwsA(
            notificationError(AdminNotificationErrorType.invalidResponse),
          ),
        );
      }
    });

    test('28. 잘못된 이벤트 모델 응답 차단', () async {
      final service = serviceWithResponse(
        jsonResponse(
          pageJson(
            events: [eventJson(eventType: 'UNKNOWN_EVENT')],
            lastEventId: 101,
          ),
        ),
      );

      await expectLater(
        service.fetchEvents(token: testToken, afterId: 100),
        throwsA(notificationError(AdminNotificationErrorType.invalidResponse)),
      );
    });
  });

  // ==========================================
  // 6. 조회 기준점 및 페이지 보호
  // ==========================================

  group('관리자 알림 기준점 및 페이지 보호', () {
    test('29. 요청 수량을 초과한 이벤트 응답 차단', () async {
      final service = serviceWithResponse(
        jsonResponse(
          pageJson(
            events: [eventJson(id: 101), eventJson(id: 102)],
            lastEventId: 102,
          ),
        ),
      );

      await expectLater(
        service.fetchEvents(token: testToken, afterId: 100, limit: 1),
        throwsA(notificationError(AdminNotificationErrorType.invalidResponse)),
      );
    });

    test('30. 이전으로 돌아간 조회 기준점 차단', () async {
      final service = serviceWithResponse(
        jsonResponse(pageJson(events: [], lastEventId: 99)),
      );

      await expectLater(
        service.fetchEvents(token: testToken, afterId: 100),
        throwsA(notificationError(AdminNotificationErrorType.invalidResponse)),
      );
    });

    test('31. 빈 이벤트 목록에서 기준점 증가 차단', () async {
      final service = serviceWithResponse(
        jsonResponse(pageJson(events: [], lastEventId: 105)),
      );

      await expectLater(
        service.fetchEvents(token: testToken, afterId: 100),
        throwsA(notificationError(AdminNotificationErrorType.invalidResponse)),
      );
    });

    test('32. 이미 조회한 이벤트 포함 응답 차단', () async {
      for (final oldId in [99, 100]) {
        final service = serviceWithResponse(
          jsonResponse(
            pageJson(
              events: [
                eventJson(id: oldId),
                eventJson(id: 101),
              ],
              lastEventId: 101,
            ),
          ),
        );

        await expectLater(
          service.fetchEvents(token: testToken, afterId: 100),
          throwsA(
            notificationError(AdminNotificationErrorType.invalidResponse),
          ),
        );
      }
    });

    test('33. 조회 수량 미충족 상태의 추가 페이지 차단', () async {
      final service = serviceWithResponse(
        jsonResponse(
          pageJson(
            events: [eventJson(id: 101)],
            lastEventId: 101,
            hasMore: true,
          ),
        ),
      );

      await expectLater(
        service.fetchEvents(token: testToken, afterId: 100, limit: 2),
        throwsA(notificationError(AdminNotificationErrorType.invalidResponse)),
      );
    });

    test('34. 중복 및 역순 이벤트 응답 차단', () async {
      for (final ids in [
        [101, 101],
        [102, 101],
      ]) {
        final service = serviceWithResponse(
          jsonResponse(
            pageJson(
              events: ids.map((id) => eventJson(id: id)).toList(),
              lastEventId: ids.last,
            ),
          ),
        );

        await expectLater(
          service.fetchEvents(token: testToken, afterId: 100),
          throwsA(
            notificationError(AdminNotificationErrorType.invalidResponse),
          ),
        );
      }
    });
  });

  // ==========================================
  // 7. 외부 HTTP Client 관리
  // ==========================================

  group('관리자 알림 HTTP Client 관리', () {
    test('35. 외부 Client 자동 종료 방지 및 재사용', () async {
      final client = TrackingMockClient();

      addTearDown(client.close);

      final service = AdminNotificationService(client: client);

      final first = await service.fetchBaseline(token: testToken);

      expect(first.lastEventId, 101);
      expect(client.closeCount, 0);

      final second = await service.fetchBaseline(token: testToken);

      expect(second.lastEventId, 101);
      expect(client.closeCount, 0);
    });

    test('36. 잘못된 응답 발생 시 외부 Client 유지', () async {
      final client = TrackingMockClient();

      addTearDown(client.close);

      final service = AdminNotificationService(client: client);

      // 기준점 전용 JSON을 이벤트 API 응답으로 반환하므로
      // 이벤트 모델 변환 오류가 발생해야 함
      await expectLater(
        service.fetchEvents(token: testToken, afterId: 100),
        throwsA(notificationError(AdminNotificationErrorType.invalidResponse)),
      );

      expect(client.closeCount, 0);

      // 오류 이후에도 동일 Client 재사용 가능
      final result = await service.fetchBaseline(token: testToken);

      expect(result.lastEventId, 101);
      expect(client.closeCount, 0);
    });
  });
}
