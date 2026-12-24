// ==========================================
// 153-15-4-1-1단계:
// 관리자 실시간 알림 데이터 모델
//
// 관리자 알림 기준점 조회
// 신규 주문 및 입금 요청 이벤트
// 페이지 단위 알림 조회
// 서버 응답 데이터 검증
// ==========================================

// ==========================================
// 관리자 알림 이벤트 유형
// ==========================================

enum AdminNotificationEventType {
  newOrder,
  paymentRequest;

  static AdminNotificationEventType fromJson(dynamic value) {
    switch (value) {
      case 'NEW_ORDER':
        return AdminNotificationEventType.newOrder;

      case 'PAYMENT_REQUEST':
        return AdminNotificationEventType.paymentRequest;

      default:
        throw const FormatException('올바르지 않은 관리자 알림 유형입니다.');
    }
  }
}

// ==========================================
// 관리자 알림 기준점 모델
// ==========================================

class AdminNotificationBaseline {
  final int lastEventId;

  const AdminNotificationBaseline({required this.lastEventId});

  factory AdminNotificationBaseline.fromJson(Map<String, dynamic> json) {
    return AdminNotificationBaseline(
      lastEventId: _readInt(json, 'lastEventId', min: 0),
    );
  }
}

// ==========================================
// 관리자 알림 개별 이벤트 모델
// ==========================================

class AdminNotificationEvent {
  final int id;
  final int orderId;
  final AdminNotificationEventType eventType;
  final String customerName;
  final int totalPrice;
  final DateTime createdAt;

  const AdminNotificationEvent({
    required this.id,
    required this.orderId,
    required this.eventType,
    required this.customerName,
    required this.totalPrice,
    required this.createdAt,
  });

  factory AdminNotificationEvent.fromJson(Map<String, dynamic> json) {
    return AdminNotificationEvent(
      id: _readInt(json, 'id', min: 1),
      orderId: _readInt(json, 'orderId', min: 1),
      eventType: AdminNotificationEventType.fromJson(json['eventType']),
      customerName: _readString(json, 'customerName'),
      totalPrice: _readInt(json, 'totalPrice', min: 0),
      createdAt: _readDateTime(json, 'createdAt'),
    );
  }

  // 신규 주문 여부
  bool get isNewOrder => eventType == AdminNotificationEventType.newOrder;

  // 입금 요청 여부
  bool get isPaymentRequest =>
      eventType == AdminNotificationEventType.paymentRequest;
}

// ==========================================
// 관리자 알림 페이지 조회 모델
// ==========================================

class AdminNotificationEvents {
  final List<AdminNotificationEvent> events;
  final int lastEventId;
  final bool hasMore;

  AdminNotificationEvents({
    required List<AdminNotificationEvent> events,
    required this.lastEventId,
    required this.hasMore,
  }) : events = List.unmodifiable(events);

  factory AdminNotificationEvents.fromJson(Map<String, dynamic> json) {
    final rawEvents = json['events'];

    if (rawEvents is! List) {
      throw const FormatException('관리자 알림 목록 형식이 올바르지 않습니다.');
    }

    final lastEventId = _readInt(json, 'lastEventId', min: 0);

    final hasMore = json['hasMore'];

    if (hasMore is! bool) {
      throw const FormatException('관리자 알림 추가 조회 정보가 올바르지 않습니다.');
    }

    final events = <AdminNotificationEvent>[];

    int previousEventId = 0;

    for (final rawEvent in rawEvents) {
      if (rawEvent is! Map<String, dynamic>) {
        throw const FormatException('관리자 알림 이벤트 형식이 올바르지 않습니다.');
      }

      final event = AdminNotificationEvent.fromJson(rawEvent);

      // 이벤트 ID 오름차순 및 중복 검증
      if (event.id <= previousEventId) {
        throw const FormatException('관리자 알림 이벤트 순서가 올바르지 않습니다.');
      }

      events.add(event);

      previousEventId = event.id;
    }

    // 마지막 이벤트 ID와 응답 기준점 일치 검증
    if (events.isNotEmpty && events.last.id != lastEventId) {
      throw const FormatException('관리자 알림 조회 기준점이 일치하지 않습니다.');
    }

    // 빈 목록인데 추가 페이지가 있다고 응답하는 경우 차단
    if (events.isEmpty && hasMore) {
      throw const FormatException('관리자 알림 페이지 정보가 올바르지 않습니다.');
    }

    return AdminNotificationEvents(
      events: events,
      lastEventId: lastEventId,
      hasMore: hasMore,
    );
  }

  // 신규 알림 존재 여부
  bool get hasEvents => events.isNotEmpty;

  // 신규 알림 개수
  int get eventCount => events.length;
}

// ==========================================
// JSON 정수 데이터 검증
// ==========================================

int _readInt(Map<String, dynamic> json, String key, {required int min}) {
  final value = json[key];

  if (value is! int || value < min) {
    throw FormatException('관리자 알림 정수 데이터 오류: $key');
  }

  return value;
}

// ==========================================
// JSON 문자열 데이터 검증
// ==========================================

String _readString(Map<String, dynamic> json, String key) {
  final value = json[key];

  if (value is! String || value.trim().isEmpty) {
    throw FormatException('관리자 알림 문자열 데이터 오류: $key');
  }

  return value.trim();
}

// ==========================================
// JSON 날짜 데이터 검증
// ==========================================

DateTime _readDateTime(Map<String, dynamic> json, String key) {
  final value = _readString(json, key);

  final parsed = DateTime.tryParse(value);

  if (parsed == null) {
    throw FormatException('관리자 알림 날짜 데이터 오류: $key');
  }

  return parsed;
}
