import 'package:flutter_test/flutter_test.dart';

import 'package:halmishop_app/models/admin_notification_model.dart';

// ==========================================
// 153-15-4-1-6-2-1단계:
// 관리자 실시간 알림 데이터 모델 자동 테스트
//
// 기준점 검증
// 개별 이벤트 검증
// 페이지 응답 검증
// 이벤트 순서 및 중복 보호
// 리스트 변경 보호
// ==========================================

// 정상 이벤트 테스트 데이터
Map<String, dynamic> eventJson({
  int id = 101,
  int orderId = 201,
  String eventType = 'NEW_ORDER',
  String customerName = '테스트손님',
  int totalPrice = 11000,
  String createdAt = '2026-12-21T11:10:53.978257',
}) {
  return {
    'id': id,
    'orderId': orderId,
    'eventType': eventType,
    'customerName': customerName,
    'totalPrice': totalPrice,
    'createdAt': createdAt,
  };
}

// 정상 페이지 테스트 데이터
Map<String, dynamic> pageJson({
  required List<dynamic> events,
  required int lastEventId,
  bool hasMore = false,
}) {
  return {'events': events, 'lastEventId': lastEventId, 'hasMore': hasMore};
}

void main() {
  // ==========================================
  // 1. 관리자 알림 기준점 모델
  // ==========================================

  group('관리자 알림 기준점 모델', () {
    test('01. 최초 기준점 ID 0 허용', () {
      final result = AdminNotificationBaseline.fromJson({'lastEventId': 0});

      expect(result.lastEventId, 0);
    });

    test('02. 양수 기준점 ID 정상 변환', () {
      final result = AdminNotificationBaseline.fromJson({'lastEventId': 243});

      expect(result.lastEventId, 243);
    });

    test('03. 음수 기준점 ID 거부', () {
      expect(
        () => AdminNotificationBaseline.fromJson({'lastEventId': -1}),
        throwsFormatException,
      );
    });

    test('04. 기준점 ID 누락 거부', () {
      expect(
        () => AdminNotificationBaseline.fromJson({}),
        throwsFormatException,
      );
    });

    test('05. 문자열 기준점 ID 거부', () {
      expect(
        () => AdminNotificationBaseline.fromJson({'lastEventId': '243'}),
        throwsFormatException,
      );
    });

    test('06. null 기준점 ID 거부', () {
      expect(
        () => AdminNotificationBaseline.fromJson({'lastEventId': null}),
        throwsFormatException,
      );
    });
  });

  // ==========================================
  // 2. 관리자 알림 개별 이벤트 모델
  // ==========================================

  group('관리자 알림 개별 이벤트 모델', () {
    test('07. 신규 주문 이벤트 정상 변환', () {
      final result = AdminNotificationEvent.fromJson(eventJson());

      expect(result.id, 101);
      expect(result.orderId, 201);
      expect(result.eventType, AdminNotificationEventType.newOrder);
      expect(result.customerName, '테스트손님');
      expect(result.totalPrice, 11000);
      expect(result.createdAt, DateTime.parse('2026-12-21T11:10:53.978257'));
      expect(result.isNewOrder, isTrue);
      expect(result.isPaymentRequest, isFalse);
    });

    test('08. 입금 요청 이벤트 정상 변환', () {
      final result = AdminNotificationEvent.fromJson(
        eventJson(id: 102, eventType: 'PAYMENT_REQUEST'),
      );

      expect(result.id, 102);
      expect(result.orderId, 201);
      expect(result.eventType, AdminNotificationEventType.paymentRequest);
      expect(result.isNewOrder, isFalse);
      expect(result.isPaymentRequest, isTrue);
    });

    test('09. 잘못된 이벤트 유형 거부', () {
      expect(
        () => AdminNotificationEvent.fromJson(
          eventJson(eventType: 'UNKNOWN_EVENT'),
        ),
        throwsFormatException,
      );
    });

    test('10. 이벤트 유형 누락 거부', () {
      final json = eventJson()..remove('eventType');

      expect(
        () => AdminNotificationEvent.fromJson(json),
        throwsFormatException,
      );
    });

    test('11. 잘못된 이벤트 ID 거부', () {
      for (final id in [0, -1]) {
        expect(
          () => AdminNotificationEvent.fromJson(eventJson(id: id)),
          throwsFormatException,
        );
      }
    });

    test('12. 잘못된 주문 ID 거부', () {
      for (final orderId in [0, -1]) {
        expect(
          () => AdminNotificationEvent.fromJson(eventJson(orderId: orderId)),
          throwsFormatException,
        );
      }
    });

    test('13. 문자열 이벤트 ID 거부', () {
      final json = eventJson();
      json['id'] = '101';

      expect(
        () => AdminNotificationEvent.fromJson(json),
        throwsFormatException,
      );
    });

    test('14. 고객명 누락 거부', () {
      final json = eventJson()..remove('customerName');

      expect(
        () => AdminNotificationEvent.fromJson(json),
        throwsFormatException,
      );
    });

    test('15. 빈 고객명 및 공백 고객명 거부', () {
      for (final name in ['', '   ']) {
        expect(
          () => AdminNotificationEvent.fromJson(eventJson(customerName: name)),
          throwsFormatException,
        );
      }
    });

    test('16. 고객명 앞뒤 공백 제거', () {
      final result = AdminNotificationEvent.fromJson(
        eventJson(customerName: '  테스트손님  '),
      );

      expect(result.customerName, '테스트손님');
    });

    test('17. 음수 주문금액 거부', () {
      expect(
        () => AdminNotificationEvent.fromJson(eventJson(totalPrice: -1000)),
        throwsFormatException,
      );
    });

    test('18. 주문금액 0 허용', () {
      final result = AdminNotificationEvent.fromJson(eventJson(totalPrice: 0));

      expect(result.totalPrice, 0);
    });

    test('19. 잘못된 생성일시 거부', () {
      expect(
        () => AdminNotificationEvent.fromJson(
          eventJson(createdAt: 'INVALID_DATE'),
        ),
        throwsFormatException,
      );
    });

    test('20. 생성일시 누락 거부', () {
      final json = eventJson()..remove('createdAt');

      expect(
        () => AdminNotificationEvent.fromJson(json),
        throwsFormatException,
      );
    });
  });

  // ==========================================
  // 3. 관리자 알림 페이지 조회 모델
  // ==========================================

  group('관리자 알림 페이지 조회 모델', () {
    test('21. 여러 이벤트 순차 변환 및 추가 페이지 확인', () {
      final result = AdminNotificationEvents.fromJson(
        pageJson(
          events: [
            eventJson(id: 101),
            eventJson(id: 103, eventType: 'PAYMENT_REQUEST'),
          ],
          lastEventId: 103,
          hasMore: true,
        ),
      );

      expect(result.eventCount, 2);
      expect(result.hasEvents, isTrue);
      expect(result.hasMore, isTrue);
      expect(result.lastEventId, 103);

      expect(result.events.map((event) => event.id).toList(), [101, 103]);

      expect(result.events.first.isNewOrder, isTrue);
      expect(result.events.last.isPaymentRequest, isTrue);
    });

    test('22. 빈 이벤트 목록 및 기존 기준점 유지', () {
      final result = AdminNotificationEvents.fromJson(
        pageJson(events: [], lastEventId: 243),
      );

      expect(result.events, isEmpty);
      expect(result.eventCount, 0);
      expect(result.hasEvents, isFalse);
      expect(result.hasMore, isFalse);
      expect(result.lastEventId, 243);
    });

    test('23. 중복 이벤트 ID 거부', () {
      expect(
        () => AdminNotificationEvents.fromJson(
          pageJson(
            events: [eventJson(id: 101), eventJson(id: 101)],
            lastEventId: 101,
          ),
        ),
        throwsFormatException,
      );
    });

    test('24. 이벤트 ID 역순 거부', () {
      expect(
        () => AdminNotificationEvents.fromJson(
          pageJson(
            events: [eventJson(id: 102), eventJson(id: 101)],
            lastEventId: 101,
          ),
        ),
        throwsFormatException,
      );
    });

    test('25. 마지막 이벤트 ID 불일치 거부', () {
      expect(
        () => AdminNotificationEvents.fromJson(
          pageJson(
            events: [eventJson(id: 101), eventJson(id: 102)],
            lastEventId: 999,
          ),
        ),
        throwsFormatException,
      );
    });

    test('26. 잘못된 hasMore 타입 거부', () {
      final json = pageJson(events: [eventJson()], lastEventId: 101);

      json['hasMore'] = 'true';

      expect(
        () => AdminNotificationEvents.fromJson(json),
        throwsFormatException,
      );
    });

    test('27. 빈 목록에서 hasMore=true 거부', () {
      expect(
        () => AdminNotificationEvents.fromJson(
          pageJson(events: [], lastEventId: 243, hasMore: true),
        ),
        throwsFormatException,
      );
    });

    test('28. 잘못된 이벤트 목록 및 개별 이벤트 형식 거부', () {
      final invalidList = pageJson(events: [], lastEventId: 0);

      invalidList['events'] = 'INVALID_LIST';

      expect(
        () => AdminNotificationEvents.fromJson(invalidList),
        throwsFormatException,
      );

      final invalidEvent = pageJson(
        events: ['INVALID_EVENT'],
        lastEventId: 101,
      );

      expect(
        () => AdminNotificationEvents.fromJson(invalidEvent),
        throwsFormatException,
      );
    });

    test('29. 이벤트 목록 외부 수정 차단', () {
      final result = AdminNotificationEvents.fromJson(
        pageJson(events: [eventJson()], lastEventId: 101),
      );

      final anotherEvent = AdminNotificationEvent.fromJson(eventJson(id: 102));

      expect(() => result.events.add(anotherEvent), throwsUnsupportedError);

      expect(() => result.events.clear(), throwsUnsupportedError);

      expect(() => result.events[0] = anotherEvent, throwsUnsupportedError);

      expect(result.eventCount, 1);
      expect(result.events.first.id, 101);
    });

    test('30. 원본 리스트 변경으로부터 모델 보호', () {
      final originalEvents = <AdminNotificationEvent>[
        AdminNotificationEvent.fromJson(eventJson(id: 101)),
      ];

      final result = AdminNotificationEvents(
        events: originalEvents,
        lastEventId: 101,
        hasMore: false,
      );

      originalEvents.add(AdminNotificationEvent.fromJson(eventJson(id: 102)));

      expect(originalEvents.length, 2);
      expect(result.eventCount, 1);

      originalEvents.clear();

      expect(originalEvents, isEmpty);
      expect(result.eventCount, 1);
      expect(result.events.first.id, 101);
      expect(result.lastEventId, 101);
    });
  });
}
