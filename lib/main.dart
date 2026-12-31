import 'package:flutter/material.dart';
// 153-15-5-6-5-10-4-6-5-3-3단계:
// Android 전용 NavigatorObserver 연결
import 'package:flutter/foundation.dart'
    show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:provider/provider.dart';
import 'package:firebase_core/firebase_core.dart';

import 'firebase_options.dart';
// import 'screens/login_screen.dart';
import 'screens/auto_login_screen.dart';
import 'cart_provider.dart';
import 'notification_service.dart';
import 'widgets/admin_notification_host.dart';
import 'widgets/admin_notification_back_guard.dart';
import 'services/notification_navigation_observer.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  // Firebase 알림 서비스 초기화
  await NotificationService.initialize();

  runApp(
    MultiProvider(
      providers: [ChangeNotifierProvider(create: (_) => CartProvider())],
      child: const MyApp(),
    ),
  );
}

// ==========================================
// 153-15-5-6-3-5-2-5단계:
// 웹 관리자 알림 전역 뒤로가기 보호 연결
//
// MaterialApp 생성 이전 Observer 등록
// 기존 Host 알림 표시 상태 직접 확인
// GlobalKey를 통한 기존 Host 참조
// 앱 종료 시 Observer 자원 정리
//
// Android 기존 FCM 유지
// iOS 기존 고객용 기능 유지
// ==========================================

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  // 기존 전역 관리자 알림 Host 참조
  final GlobalKey<AdminNotificationHostState> _adminNotificationHostKey =
      GlobalKey<AdminNotificationHostState>();

  // 전역 뒤로가기 보호 Observer
  late final AdminNotificationBackGuard _adminNotificationBackGuard;

  @override
  void initState() {
    super.initState();

    // 기존 Host의 실제 알림 표시 상태 확인
    _adminNotificationBackGuard = AdminNotificationBackGuard(
      isNotificationVisible: () {
        return _adminNotificationHostKey.currentState?.isNotificationVisible ??
            false;
      },
    );

    // MaterialApp 생성 이전 Observer 등록
    // 웹 이외 환경에서는 내부적으로 등록하지 않음
    _adminNotificationBackGuard.register();
  }

  @override
  void dispose() {
    // 전역 뒤로가기 보호 Observer 정리
    _adminNotificationBackGuard.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '젊은할미반찬가게',
      theme: ThemeData(primarySwatch: Colors.orange, fontFamily: 'Pretendard'),
      // 153-15-5-6-5-10-4-6-5-3-3단계:
      // Android FCM 전용 최상단 화면 추적
      // 웹 및 iOS 기존 Navigator 동작 유지
      navigatorObservers: [
        if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
          NotificationNavigationObserver.instance,
      ],

      // ==========================================
      // 153-15-5-6-3-7단계:
      // 관리자 실시간 알림 전역 Host 연결
      //
      // 기존 Navigator 및 작업 화면 유지
      // 기존 Polling Singleton 재사용
      // 전역 관리자 알림 팝업 표시
      // 전역 음성 활성화 기능 연결
      // GlobalKey 기반 뒤로가기 보호 연결
      //
      // Android 기존 FCM 유지
      // iOS 기존 고객용 기능 유지
      // ==========================================
      builder: (context, child) {
        return AdminNotificationHost(
          key: _adminNotificationHostKey,
          child: child ?? const SizedBox.shrink(),
        );
      },

      home: const AutoLoginScreen(),
    );
  }
}
