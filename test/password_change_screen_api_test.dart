import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:halmishop_app/screens/password_change_screen.dart';
import 'package:halmishop_app/services/auth_service.dart';
import 'package:halmishop_app/models/password_exception.dart';

// 기존 비밀번호 Service 테스트 도우미 재사용
import 'services/auth_service_password_test.dart' as password_test;

// ==========================================
// 153-15-6-4-5-8-5-2단계:
// 비밀번호 변경 화면 API 연동 자동 테스트
//
// 실제 AuthService 사용
// 실제 서버 통신 없음
// MockClient 사용
// 테스트용 로그인 정보 사용
// 기존 저장정보 보호
// ==========================================

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const currentKey = Key('current_password_field');
  const newKey = Key('new_password_field');
  const confirmKey = Key('confirm_password_field');

  const submitKey = Key('password_change_submit_button');

  const cancelKey = Key('password_change_cancel_button');

  const successMessage = '비밀번호가 변경되었습니다. 다시 로그인해주세요.';

  late List<http.Request> capturedRequests;

  // ==========================================
  // 공통 테스트 환경
  // ==========================================

  setUp(() {
    AuthService.resetAuthOperationQueueForTesting();

    password_test.setSavedSession();

    capturedRequests = [];
  });

  tearDown(() {
    SharedPreferences.setMockInitialValues({});

    AuthService.resetAuthOperationQueueForTesting();
  });

  // ==========================================
  // 화면 및 MockClient 공통 실행
  // ==========================================

  Future<void> runScreenTest(
    WidgetTester tester, {
    required Future<http.Response> Function(http.Request request) onRequest,
    required Future<void> Function() verify,
    bool isAdmin = false,
  }) async {
    final memberId = isAdmin
        ? password_test.adminMemberId
        : password_test.customerMemberId;

    final token = isAdmin
        ? password_test.adminToken
        : password_test.customerToken;

    await http.runWithClient(
      () async {
        try {
          await tester.pumpWidget(
            MaterialApp(
              home: PasswordChangeScreen(
                expectedMemberId: memberId,
                expectedToken: token,
              ),
            ),
          );

          await tester.pump();

          await verify();
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());

          await tester.pump();
        }
      },

      () => MockClient((request) async {
        capturedRequests.add(request);

        return onRequest(request);
      }),
    );
  }

  // ==========================================
  // 비동기 작업 및 화면 갱신
  // ==========================================

  Future<void> pumpAsync(WidgetTester tester) async {
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });

    await tester.pump(const Duration(milliseconds: 100));
  }

  // ==========================================
  // 제한된 비동기 대기
  // ==========================================

  Future<void> pumpUntil(WidgetTester tester, bool Function() condition) async {
    for (int i = 0; i < 50; i++) {
      if (condition()) {
        return;
      }

      await pumpAsync(tester);
    }

    expect(condition(), isTrue, reason: '지정된 화면 또는 요청 상태 대기 실패');
  }

  // ==========================================
  // 공통 비밀번호 입력
  // ==========================================

  Future<void> enterPassword(
    WidgetTester tester,
    Key key,
    String password,
  ) async {
    final finder = find.byKey(key);

    await tester.ensureVisible(finder);
    await tester.enterText(finder, password);
    await tester.pump();
  }

  Future<void> enterValidPasswords(
    WidgetTester tester, {
    String currentPassword = 'OldPassword123!',
    String newPassword = 'NewPassword456!',
  }) async {
    await enterPassword(tester, currentKey, currentPassword);

    await enterPassword(tester, newKey, newPassword);

    await enterPassword(tester, confirmKey, newPassword);
  }

  // ==========================================
  // 버튼 및 입력 상태 조회
  // ==========================================

  bool isSubmitEnabled(WidgetTester tester) {
    return tester.widget<ElevatedButton>(find.byKey(submitKey)).onPressed !=
        null;
  }

  bool isCancelEnabled(WidgetTester tester) {
    return tester.widget<OutlinedButton>(find.byKey(cancelKey)).onPressed !=
        null;
  }

  TextField getField(WidgetTester tester, Key key) {
    return tester.widget<TextField>(find.byKey(key));
  }

  // ==========================================
  // 변경 버튼 클릭
  // ==========================================

  Future<void> submitPassword(WidgetTester tester) async {
    await tester.ensureVisible(find.byKey(submitKey));

    await tester.pump();

    await tester.tap(find.byKey(submitKey));

    await tester.pump();
  }

  // ==========================================
  // 정상 서버 응답
  // ==========================================

  http.Response successResponse() {
    return password_test.jsonResponse(password_test.successResponseJson());
  }

  // ==========================================
  // 비밀번호 초기화 및 재요청 차단 확인
  // ==========================================

  void expectProtectedInputs(WidgetTester tester) {
    for (final key in [currentKey, newKey, confirmKey]) {
      final field = getField(tester, key);

      expect(field.controller!.text, isEmpty);
      expect(field.obscureText, isTrue);
      expect(field.enabled, isFalse);
    }

    expect(isSubmitEnabled(tester), isFalse);
  }

  // ==========================================
  // 1. 최초 화면 진입 시 API 호출 금지
  // ==========================================

  testWidgets('01. 최초 화면 진입 시 변경 API 호출 금지', (tester) async {
    await runScreenTest(
      tester,
      onRequest: (_) async {
        fail('최초 화면 진입 중 HTTP 요청 발생');
      },
      verify: () async {
        await pumpAsync(tester);

        expect(capturedRequests, isEmpty);
        expect(isSubmitEnabled(tester), isFalse);
      },
    );
  });

  // ==========================================
  // 2. 정상 고객 비밀번호 변경 요청
  // ==========================================

  testWidgets('02. 고객 비밀번호 변경 API 정상 요청', (tester) async {
    await runScreenTest(
      tester,
      onRequest: (_) async => successResponse(),
      verify: () async {
        await enterValidPasswords(tester);
        await submitPassword(tester);

        await pumpUntil(
          tester,
          () => find.text(successMessage).evaluate().isNotEmpty,
        );

        expect(capturedRequests.length, 1);

        final request = capturedRequests.single;

        expect(request.method, 'POST');

        expect(request.url.path, '/api/members/change-password');

        expect(
          request.headers['authorization'],
          'Bearer ${password_test.customerToken}',
        );

        expect(
          jsonDecode(request.body),
          equals({
            'currentPassword': 'OldPassword123!',
            'newPassword': 'NewPassword456!',
            'confirmPassword': 'NewPassword456!',
          }),
        );
      },
    );
  });

  // ==========================================
  // 3. 관리자 비밀번호 변경 요청
  // ==========================================

  testWidgets('03. 관리자 JWT 정상 전달', (tester) async {
    password_test.setSavedSession(
      memberId: password_test.adminMemberId,
      token: password_test.adminToken,
      role: 'ADMIN',
    );

    await runScreenTest(
      tester,
      isAdmin: true,
      onRequest: (_) async => successResponse(),
      verify: () async {
        await enterValidPasswords(tester);
        await submitPassword(tester);

        await pumpUntil(
          tester,
          () => find.text(successMessage).evaluate().isNotEmpty,
        );

        expect(capturedRequests.length, 1);

        expect(
          capturedRequests.single.headers['authorization'],
          'Bearer ${password_test.adminToken}',
        );
      },
    );
  });

  // ==========================================
  // 4. 비밀번호 원문 유지
  // ==========================================

  testWidgets('04. Unicode 및 공백 원본 전송 보호', (tester) async {
    const currentPassword = ' 기존비번 ';
    const newPassword = '할미샵Ab 123!😀';

    await runScreenTest(
      tester,
      onRequest: (_) async => successResponse(),
      verify: () async {
        await enterValidPasswords(
          tester,
          currentPassword: currentPassword,
          newPassword: newPassword,
        );

        await submitPassword(tester);

        await pumpUntil(
          tester,
          () => find.text(successMessage).evaluate().isNotEmpty,
        );

        expect(capturedRequests.length, 1);

        expect(
          jsonDecode(capturedRequests.single.body),
          equals({
            'currentPassword': currentPassword,
            'newPassword': newPassword,
            'confirmPassword': newPassword,
          }),
        );
      },
    );
  });

  // ==========================================
  // 5. 입력 조건 미충족 요청 차단
  // ==========================================

  testWidgets('05. 잘못된 입력 상태 API 호출 차단', (tester) async {
    await runScreenTest(
      tester,
      onRequest: (_) async {
        fail('잘못된 입력 상태에서 HTTP 요청 발생');
      },
      verify: () async {
        await enterPassword(tester, currentKey, '1234');

        await enterPassword(tester, newKey, 'abcd');

        await enterPassword(tester, confirmKey, 'abcd');

        expect(isSubmitEnabled(tester), isFalse);

        await submitPassword(tester);
        await pumpAsync(tester);

        expect(capturedRequests, isEmpty);
      },
    );
  });

  // ==========================================
  // 6. 서버 요청 중 중복 요청 및 입력 보호
  // ==========================================

  testWidgets('06. 요청 중 중복 클릭 및 입력 차단', (tester) async {
    final pendingResponse = Completer<http.Response>();

    await runScreenTest(
      tester,
      onRequest: (_) => pendingResponse.future,
      verify: () async {
        try {
          await enterValidPasswords(tester);

          // 기존 활성화된 콜백 확보
          final submitCallback = tester
              .widget<ElevatedButton>(find.byKey(submitKey))
              .onPressed!;

          await submitPassword(tester);

          await pumpUntil(tester, () => capturedRequests.isNotEmpty);

          expect(capturedRequests.length, 1);

          expect(find.text('변경 중...'), findsOneWidget);

          expect(find.byType(CircularProgressIndicator), findsOneWidget);

          expect(isSubmitEnabled(tester), isFalse);
          expect(isCancelEnabled(tester), isFalse);

          for (final key in [currentKey, newKey, confirmKey]) {
            expect(getField(tester, key).enabled, isFalse);
          }

          // 기존 콜백이 다시 실행되어도 요청 차단
          submitCallback();
          submitCallback();

          await pumpAsync(tester);

          expect(capturedRequests.length, 1);

          pendingResponse.complete(successResponse());

          await pumpUntil(
            tester,
            () => find.text(successMessage).evaluate().isNotEmpty,
          );

          expect(capturedRequests.length, 1);
        } finally {
          if (!pendingResponse.isCompleted) {
            pendingResponse.complete(successResponse());
          }

          await pumpAsync(tester);
        }
      },
    );
  });

  // ==========================================
  // 7. 변경 성공 후 입력값 초기화
  // ==========================================

  testWidgets('07. 변경 성공 후 비밀번호 초기화', (tester) async {
    await runScreenTest(
      tester,
      onRequest: (_) async => successResponse(),
      verify: () async {
        await enterValidPasswords(tester);
        await submitPassword(tester);

        await pumpUntil(
          tester,
          () => find.text(successMessage).evaluate().isNotEmpty,
        );

        expectProtectedInputs(tester);

        expect(isCancelEnabled(tester), isFalse);

        expect(
          AuthService().requiresPasswordReLogin(
            expectedMemberId: password_test.customerMemberId,
            expectedToken: password_test.customerToken,
          ),
          isTrue,
        );

        expect(capturedRequests.length, 1);
      },
    );
  });

  // ==========================================
  // 8. 변경 성공 후 기존 저장정보 유지
  // ==========================================

  testWidgets('08. 변경 성공 후 기존 저장정보 보호', (tester) async {
    final before = await password_test.capturePreferences();

    await runScreenTest(
      tester,
      onRequest: (_) async => successResponse(),
      verify: () async {
        await enterValidPasswords(tester);
        await submitPassword(tester);

        await pumpUntil(
          tester,
          () => find.text(successMessage).evaluate().isNotEmpty,
        );

        final after = await password_test.capturePreferences();

        expect(after, equals(before));
        expect(capturedRequests.length, 1);
      },
    );
  });

  // ==========================================
  // 9~11. 일반적인 서버 비밀번호 검증 실패
  // ==========================================

  final businessErrors = {
    'INVALID_PASSWORD_POLICY': '비밀번호 정책을 확인해주세요.',
    'CURRENT_PASSWORD_INCORRECT': '현재 비밀번호가 일치하지 않습니다.',
    'SAME_PASSWORD': '현재 비밀번호와 다른 비밀번호를 입력해주세요.',
  };

  int businessTestNumber = 9;

  for (final entry in businessErrors.entries) {
    testWidgets('${businessTestNumber++}. ${entry.key} 응답 보호', (tester) async {
      await runScreenTest(
        tester,
        onRequest: (_) async {
          return password_test.jsonResponse({
            'code': entry.key,
            'message': entry.value,
          }, statusCode: 400);
        },
        verify: () async {
          await enterValidPasswords(tester);
          await submitPassword(tester);

          await pumpUntil(
            tester,
            () => find.text(entry.value).evaluate().isNotEmpty,
          );

          expect(isSubmitEnabled(tester), isTrue);
          expect(isCancelEnabled(tester), isTrue);

          expect(
            getField(tester, currentKey).controller!.text,
            'OldPassword123!',
          );

          expect(getField(tester, newKey).controller!.text, 'NewPassword456!');

          expect(capturedRequests.length, 1);

          expect(
            AuthService().requiresPasswordReLogin(
              expectedMemberId: password_test.customerMemberId,
              expectedToken: password_test.customerToken,
            ),
            isFalse,
          );
        },
      );
    });
  }

  // ==========================================
  // 12. 일반 실패 이후 수동 재요청 허용
  // ==========================================

  testWidgets('12. 현재 비밀번호 수정 후 재요청 허용', (tester) async {
    const errorMessage = '현재 비밀번호가 일치하지 않습니다.';

    await runScreenTest(
      tester,
      onRequest: (_) async {
        if (capturedRequests.length == 1) {
          return password_test.jsonResponse({
            'code': 'CURRENT_PASSWORD_INCORRECT',
            'message': errorMessage,
          }, statusCode: 400);
        }

        return successResponse();
      },
      verify: () async {
        await enterValidPasswords(tester);
        await submitPassword(tester);

        await pumpUntil(
          tester,
          () => find.text(errorMessage).evaluate().isNotEmpty,
        );

        expect(capturedRequests.length, 1);

        await enterPassword(tester, currentKey, 'CorrectPassword123!');

        await submitPassword(tester);

        await pumpUntil(
          tester,
          () => find.text(successMessage).evaluate().isNotEmpty,
        );

        expect(capturedRequests.length, 2);

        final body = jsonDecode(capturedRequests.last.body);

        expect(body['currentPassword'], 'CorrectPassword123!');

        expectProtectedInputs(tester);
      },
    );
  });

  // ==========================================
  // 13~16. 인증 및 변경 결과 불명확 보호
  // ==========================================

  final protectedErrors = {
    401: PasswordErrorType.authenticationRequired,
    409: PasswordErrorType.conflict,
    503: PasswordErrorType.serviceUnavailable,
    500: PasswordErrorType.changeResultUnknown,
  };

  int protectedTestNumber = 13;

  for (final entry in protectedErrors.entries) {
    testWidgets('${protectedTestNumber++}. HTTP ${entry.key} 재요청 차단', (
      tester,
    ) async {
      final message = PasswordException(entry.value).message;

      await runScreenTest(
        tester,
        onRequest: (_) async {
          return password_test.jsonResponse({
            'message': '테스트 서버 오류',
          }, statusCode: entry.key);
        },
        verify: () async {
          await enterValidPasswords(tester);

          final submitCallback = tester
              .widget<ElevatedButton>(find.byKey(submitKey))
              .onPressed!;

          await submitPassword(tester);

          await pumpUntil(
            tester,
            () => find.text(message).evaluate().isNotEmpty,
          );

          expectProtectedInputs(tester);

          expect(isCancelEnabled(tester), isFalse);

          expect(find.text(successMessage), findsNothing);

          submitCallback();

          await pumpAsync(tester);

          expect(capturedRequests.length, 1);

          expect(
            AuthService().requiresPasswordReLogin(
              expectedMemberId: password_test.customerMemberId,
              expectedToken: password_test.customerToken,
            ),
            isTrue,
          );
        },
      );
    });
  }

  // ==========================================
  // 17. 잘못된 성공 응답 보호
  // ==========================================

  testWidgets('17. HTTP 200 잘못된 JSON 응답 보호', (tester) async {
    final message = const PasswordException(
      PasswordErrorType.changeResultUnknown,
    ).message;

    await runScreenTest(
      tester,
      onRequest: (_) async {
        return http.Response('invalid json', 200);
      },
      verify: () async {
        await enterValidPasswords(tester);
        await submitPassword(tester);

        await pumpUntil(tester, () => find.text(message).evaluate().isNotEmpty);

        expectProtectedInputs(tester);

        expect(find.text(successMessage), findsNothing);

        expect(capturedRequests.length, 1);
      },
    );
  });

  // ==========================================
  // 18. 통신 단절 시 자동 재요청 금지
  // ==========================================

  testWidgets('18. 요청 전송 이후 통신 단절 보호', (tester) async {
    final message = const PasswordException(
      PasswordErrorType.changeResultUnknown,
    ).message;

    await runScreenTest(
      tester,
      onRequest: (_) async {
        throw http.ClientException('테스트 통신 단절');
      },
      verify: () async {
        await enterValidPasswords(tester);
        await submitPassword(tester);

        await pumpUntil(tester, () => find.text(message).evaluate().isNotEmpty);

        expectProtectedInputs(tester);

        expect(isCancelEnabled(tester), isFalse);

        await pumpAsync(tester);
        await pumpAsync(tester);

        expect(capturedRequests.length, 1);
      },
    );
  });

  // ==========================================
  // 19. 요청 시작 전 로그인 세션 변경 보호
  // ==========================================

  testWidgets('19. 요청 전 동일 회원 신규 JWT 보호', (tester) async {
    final message = const PasswordException(PasswordErrorType.sessionChanged)
        .message;

    await runScreenTest(
      tester,
      onRequest: (_) async {
        fail('변경된 세션에서 HTTP 요청 발생');
      },
      verify: () async {
        await enterValidPasswords(tester);

        final prefs = await SharedPreferences.getInstance();

        await prefs.setString('jwt_token', password_test.newCustomerToken);

        final before = await password_test.capturePreferences();

        await submitPassword(tester);

        await pumpUntil(tester, () => find.text(message).evaluate().isNotEmpty);

        expectProtectedInputs(tester);

        expect(capturedRequests, isEmpty);

        final after = await password_test.capturePreferences();

        expect(after, equals(before));
      },
    );
  });

  // ==========================================
  // 20. 요청 중 다른 계정 로그인 보호
  // ==========================================

  testWidgets('20. 요청 중 계정 변경 및 지연 응답 보호', (tester) async {
    final pendingResponse = Completer<http.Response>();

    final message = const PasswordException(PasswordErrorType.sessionChanged)
        .message;

    await runScreenTest(
      tester,
      onRequest: (_) => pendingResponse.future,
      verify: () async {
        try {
          await enterValidPasswords(tester);
          await submitPassword(tester);

          await pumpUntil(tester, () => capturedRequests.isNotEmpty);

          expect(capturedRequests.length, 1);

          final prefs = await SharedPreferences.getInstance();

          await prefs.setString('member_id', password_test.adminMemberId);

          await prefs.setString('jwt_token', password_test.adminToken);

          await prefs.setString('member_role', 'ADMIN');

          final before = await password_test.capturePreferences();

          pendingResponse.complete(successResponse());

          await pumpUntil(
            tester,
            () => find.text(message).evaluate().isNotEmpty,
          );

          expectProtectedInputs(tester);

          expect(find.text(successMessage), findsNothing);

          final after = await password_test.capturePreferences();

          expect(after, equals(before));

          expect(capturedRequests.length, 1);

          expect(
            AuthService().requiresPasswordReLogin(
              expectedMemberId: password_test.adminMemberId,
              expectedToken: password_test.adminToken,
            ),
            isFalse,
          );

          expect(tester.takeException(), isNull);
        } finally {
          if (!pendingResponse.isCompleted) {
            pendingResponse.complete(successResponse());
          }

          await pumpAsync(tester);
        }
      },
    );
  });

  // ==========================================
  // 153-15-6-4-5-8-6-2단계:
  // 서버 응답 안내 및 오류 상태 보호
  // ==========================================

  group('비밀번호 변경 서버 응답 안내 보호', () {
    const resultCardKey = Key('password_change_result_card');

    const incorrectPasswordMessage = '현재 비밀번호가 일치하지 않습니다.';

    // ==========================================
    // 현재 비밀번호 불일치 응답
    // ==========================================

    http.Response incorrectPasswordResponse() {
      return password_test.jsonResponse({
        'code': 'CURRENT_PASSWORD_INCORRECT',
        'message': incorrectPasswordMessage,
      }, statusCode: 400);
    }

    // ==========================================
    // 서버 응답 안내 카드 내부 문구 조회
    // ==========================================

    Finder resultText(String message) {
      return find.descendant(
        of: find.byKey(resultCardKey),
        matching: find.text(message),
      );
    }

    // ==========================================
    // 일반 서버 오류 상태 구성
    // ==========================================

    Future<void> submitIncorrectPassword(WidgetTester tester) async {
      await enterValidPasswords(tester);
      await submitPassword(tester);

      await pumpUntil(
        tester,
        () => resultText(incorrectPasswordMessage).evaluate().isNotEmpty,
      );
    }

    testWidgets('21. 최초 화면 서버 응답 안내 미표시', (tester) async {
      await runScreenTest(
        tester,
        onRequest: (_) async {
          fail('최초 화면 HTTP 요청 발생');
        },
        verify: () async {
          expect(find.byKey(resultCardKey), findsNothing);

          await enterValidPasswords(tester);

          expect(find.byKey(resultCardKey), findsNothing);

          expect(capturedRequests, isEmpty);
        },
      );
    });

    testWidgets('22. 변경 성공 안내 카드 정상 표시', (tester) async {
      await runScreenTest(
        tester,
        onRequest: (_) async => successResponse(),
        verify: () async {
          await enterValidPasswords(tester);
          await submitPassword(tester);

          await pumpUntil(
            tester,
            () => resultText(successMessage).evaluate().isNotEmpty,
          );

          expect(find.byKey(resultCardKey), findsOneWidget);

          expect(resultText('비밀번호 변경 완료'), findsOneWidget);

          expect(resultText(successMessage), findsOneWidget);

          expect(resultText('비밀번호 변경 안내'), findsNothing);

          expectProtectedInputs(tester);
          expect(capturedRequests.length, 1);
        },
      );
    });

    testWidgets('23. 일반 서버 오류 안내 카드 표시', (tester) async {
      await runScreenTest(
        tester,
        onRequest: (_) async => incorrectPasswordResponse(),
        verify: () async {
          await submitIncorrectPassword(tester);

          expect(resultText('비밀번호 변경 안내'), findsOneWidget);

          expect(resultText(incorrectPasswordMessage), findsOneWidget);

          expect(resultText('비밀번호 변경 완료'), findsNothing);

          expect(isSubmitEnabled(tester), isTrue);
          expect(isCancelEnabled(tester), isTrue);

          expect(capturedRequests.length, 1);
        },
      );
    });

    testWidgets('24. 현재 비밀번호 수정 시 오류 안내 해제', (tester) async {
      await runScreenTest(
        tester,
        onRequest: (_) async => incorrectPasswordResponse(),
        verify: () async {
          await submitIncorrectPassword(tester);

          await enterPassword(tester, currentKey, 'CorrectPassword123!');

          expect(find.byKey(resultCardKey), findsNothing);

          expect(find.text(incorrectPasswordMessage), findsNothing);

          expect(isSubmitEnabled(tester), isTrue);
          expect(capturedRequests.length, 1);
        },
      );
    });

    testWidgets('25. 신규 비밀번호 수정 시 오류 안내 해제', (tester) async {
      await runScreenTest(
        tester,
        onRequest: (_) async => incorrectPasswordResponse(),
        verify: () async {
          await submitIncorrectPassword(tester);

          await enterPassword(tester, newKey, 'AnotherPassword789!');

          expect(find.byKey(resultCardKey), findsNothing);

          // 확인 비밀번호 불일치 검증은 유지
          expect(find.text('비밀번호 확인이 일치하지 않습니다.'), findsOneWidget);

          expect(isSubmitEnabled(tester), isFalse);
          expect(capturedRequests.length, 1);
        },
      );
    });

    testWidgets('26. 확인 비밀번호 수정 시 오류 안내 해제', (tester) async {
      await runScreenTest(
        tester,
        onRequest: (_) async => incorrectPasswordResponse(),
        verify: () async {
          await submitIncorrectPassword(tester);

          await enterPassword(tester, confirmKey, 'DifferentPassword789!');

          expect(find.byKey(resultCardKey), findsNothing);

          expect(find.text('비밀번호 확인이 일치하지 않습니다.'), findsOneWidget);

          expect(isSubmitEnabled(tester), isFalse);

          await enterPassword(tester, confirmKey, 'NewPassword456!');

          expect(isSubmitEnabled(tester), isTrue);
          expect(capturedRequests.length, 1);
        },
      );
    });

    testWidgets('27. 인증 오류 재로그인 안내 카드 표시', (tester) async {
      final message = const PasswordException(
        PasswordErrorType.authenticationRequired,
      ).message;

      await runScreenTest(
        tester,
        onRequest: (_) async {
          return password_test.jsonResponse({
            'message': '인증 오류',
          }, statusCode: 401);
        },
        verify: () async {
          await enterValidPasswords(tester);
          await submitPassword(tester);

          await pumpUntil(
            tester,
            () => resultText(message).evaluate().isNotEmpty,
          );

          expect(resultText('다시 로그인이 필요합니다'), findsOneWidget);

          expect(resultText('비밀번호 변경 완료'), findsNothing);

          expectProtectedInputs(tester);
          expect(isCancelEnabled(tester), isFalse);

          expect(capturedRequests.length, 1);
        },
      );
    });

    testWidgets('28. 변경 결과 불명확 안내 카드 보호', (tester) async {
      final message = const PasswordException(
        PasswordErrorType.changeResultUnknown,
      ).message;

      await runScreenTest(
        tester,
        onRequest: (_) async {
          throw http.ClientException('테스트 통신 단절');
        },
        verify: () async {
          await enterValidPasswords(tester);
          await submitPassword(tester);

          await pumpUntil(
            tester,
            () => resultText(message).evaluate().isNotEmpty,
          );

          expect(resultText('다시 로그인이 필요합니다'), findsOneWidget);

          expect(resultText('비밀번호 변경 완료'), findsNothing);

          expect(resultText(successMessage), findsNothing);

          expectProtectedInputs(tester);

          await pumpAsync(tester);
          await pumpAsync(tester);

          expect(capturedRequests.length, 1);
        },
      );
    });

    testWidgets('29. 로그인 세션 변경 안내 카드 보호', (tester) async {
      final message = const PasswordException(PasswordErrorType.sessionChanged)
          .message;

      await runScreenTest(
        tester,
        onRequest: (_) async {
          fail('변경된 세션에서 HTTP 요청 발생');
        },
        verify: () async {
          await enterValidPasswords(tester);

          final prefs = await SharedPreferences.getInstance();

          await prefs.setString('jwt_token', password_test.newCustomerToken);

          final before = await password_test.capturePreferences();

          await submitPassword(tester);

          await pumpUntil(
            tester,
            () => resultText(message).evaluate().isNotEmpty,
          );

          expect(resultText('로그인 정보가 변경되었습니다'), findsOneWidget);

          expect(resultText('비밀번호 변경 완료'), findsNothing);

          expectProtectedInputs(tester);

          expect(capturedRequests, isEmpty);

          final after = await password_test.capturePreferences();

          expect(after, equals(before));
        },
      );
    });

    testWidgets('30. 좁은 모바일 화면 응답 안내 표시 보호', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(320, 568);

      addTearDown(tester.view.resetPhysicalSize);

      addTearDown(tester.view.resetDevicePixelRatio);

      final message = const PasswordException(
        PasswordErrorType.changeResultUnknown,
      ).message;

      await runScreenTest(
        tester,
        onRequest: (_) async {
          return password_test.jsonResponse({
            'message': '테스트 서버 오류',
          }, statusCode: 500);
        },
        verify: () async {
          await enterValidPasswords(tester);
          await submitPassword(tester);

          await pumpUntil(
            tester,
            () => resultText(message).evaluate().isNotEmpty,
          );

          await tester.ensureVisible(find.byKey(resultCardKey));

          await tester.pump();

          expect(resultText('다시 로그인이 필요합니다'), findsOneWidget);

          expect(resultText(message), findsOneWidget);

          expectProtectedInputs(tester);

          expect(capturedRequests.length, 1);
          expect(tester.takeException(), isNull);
        },
      );
    });
  });
}
