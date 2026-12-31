import 'package:flutter_test/flutter_test.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:firebase_messaging_platform_interface/firebase_messaging_platform_interface.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

// 153-15-5-6-5-10-4-6-5-6-10-5-8단계:
// MainFeedScreen 관리자 FCM 통합 테스트 환경 검증
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('MainFeedScreen 통합 테스트 환경', () {
    // 01 Firebase 서버 연결 없이 알림 클릭 이벤트 전달
    test('01 Firebase 알림 클릭 Stream 전달', () async {
      final receivedMessage = FirebaseMessaging.onMessageOpenedApp.first;

      FirebaseMessagingPlatform.onMessageOpenedApp.add(
        const RemoteMessage(data: {'type': 'NEW_ORDER', 'targetId': '221'}),
      );

      final message = await receivedMessage.timeout(const Duration(seconds: 3));

      expect(message.data['type'], 'NEW_ORDER');
      expect(message.data['targetId'], '221');
    });

    // 02 입금확인 요청 알림 클릭 이벤트 전달
    test('02 Firebase 입금확인 요청 Stream 전달', () async {
      final receivedMessage = FirebaseMessaging.onMessageOpenedApp.first;

      FirebaseMessagingPlatform.onMessageOpenedApp.add(
        const RemoteMessage(
          data: {'type': 'PAYMENT_REQUEST', 'targetId': '221'},
        ),
      );

      final message = await receivedMessage.timeout(const Duration(seconds: 3));

      expect(message.data['type'], 'PAYMENT_REQUEST');
      expect(message.data['targetId'], '221');
    });

    // 03 기존 http.get 요청을 MockClient로 가로채기
    test('03 HTTP MockClient 요청 가로채기', () async {
      int requestCount = 0;

      final client = MockClient((request) async {
        requestCount++;

        expect(request.method, 'GET');
        expect(request.url.path, '/api/products');

        return http.Response(
          '[]',
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final response = await http.runWithClient(() async {
        return http.get(Uri.parse('https://halmishop.invalid/api/products'));
      }, () => client);

      expect(response.statusCode, 200);
      expect(response.body, '[]');
      expect(requestCount, 1);
    });

    // 04 비동기 처리 이후에도 HTTP Mock 환경 유지
    test('04 비동기 HTTP Mock 환경 유지', () async {
      int requestCount = 0;

      final client = MockClient((request) async {
        requestCount++;

        expect(request.url.path, '/api/members/auth-check');

        expect(request.headers['Authorization'], 'Bearer test-token');

        return http.Response('{}', 200);
      });

      final response = await http.runWithClient(() async {
        await Future<void>.delayed(Duration.zero);

        return http.get(
          Uri.parse('https://halmishop.invalid/api/members/auth-check'),
          headers: {'Authorization': 'Bearer test-token'},
        );
      }, () => client);

      expect(response.statusCode, 200);
      expect(requestCount, 1);
    });
  });
}
