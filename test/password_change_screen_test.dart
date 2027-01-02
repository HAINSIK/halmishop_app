import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:halmishop_app/screens/password_change_screen.dart';

// ==========================================
// 153-15-6-4-5-8-2-2단계:
// 비밀번호 변경 기본 화면 자동 테스트
// ==========================================

void main() {
  const String testMemberId = '6';
  const String testToken = 'test-password-change-token';

  // 비밀번호 변경 화면 공통 실행
  Future<void> pumpPasswordChangeScreen(WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: PasswordChangeScreen(
          expectedMemberId: testMemberId,
          expectedToken: testToken,
        ),
      ),
    );

    await tester.pump();
  }

  group('비밀번호 변경 기본 화면', () {
    testWidgets('1. 기본 화면 정상 표시', (tester) async {
      await pumpPasswordChangeScreen(tester);

      expect(find.byType(PasswordChangeScreen), findsOneWidget);

      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('비밀번호 변경'),
        ),
        findsOneWidget,
      );

      expect(find.text('소중한 내 정보 보호하기'), findsOneWidget);

      expect(
        find.text(
          '안전한 서비스 이용을 위해\n'
          '비밀번호를 변경해주세요.',
        ),
        findsOneWidget,
      );

      expect(tester.takeException(), isNull);
    });

    testWidgets('2. 최초 회원번호 및 JWT 전달 보호', (tester) async {
      await pumpPasswordChangeScreen(tester);

      final screen = tester.widget<PasswordChangeScreen>(
        find.byType(PasswordChangeScreen),
      );

      expect(screen.expectedMemberId, testMemberId);
      expect(screen.expectedToken, testToken);
    });

    testWidgets('3. 기존 할미샵 배경색 유지', (tester) async {
      await pumpPasswordChangeScreen(tester);

      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));

      expect(scaffold.backgroundColor, const Color(0xFFF8F4E9));

      expect(scaffold.resizeToAvoidBottomInset, isTrue);
    });

    testWidgets('4. 상단 AppBar 디자인 유지', (tester) async {
      await pumpPasswordChangeScreen(tester);

      final appBar = tester.widget<AppBar>(find.byType(AppBar));

      expect(appBar.backgroundColor, const Color(0xFF244C3A));

      expect(appBar.foregroundColor, Colors.white);
      expect(appBar.centerTitle, isTrue);
    });

    testWidgets('5. SafeArea 및 스크롤 구조 확인', (tester) async {
      await pumpPasswordChangeScreen(tester);

      expect(find.byType(SafeArea), findsWidgets);

      expect(find.byType(SingleChildScrollView), findsOneWidget);

      expect(tester.takeException(), isNull);
    });

    testWidgets('6. 콘텐츠 최대 너비 480 보호', (tester) async {
      await pumpPasswordChangeScreen(tester);

      final constrainedBox = find.byWidgetPredicate(
        (widget) =>
            widget is ConstrainedBox && widget.constraints.maxWidth == 480,
      );

      expect(constrainedBox, findsOneWidget);
    });

    testWidgets('7. 좁은 스마트폰 화면 표시 보호', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(320, 568);

      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await pumpPasswordChangeScreen(tester);

      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('비밀번호 변경'),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('8. 폴드 펼침 화면 표시 보호', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(768, 900);

      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await pumpPasswordChangeScreen(tester);

      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('비밀번호 변경'),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('9. PC 웹 크기 화면 표시 보호', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1440, 900);

      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await pumpPasswordChangeScreen(tester);

      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('비밀번호 변경'),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('10. 화면 종료 및 dispose 보호', (tester) async {
      await pumpPasswordChangeScreen(tester);

      await tester.pumpWidget(const SizedBox.shrink());

      await tester.pump();

      expect(find.byType(PasswordChangeScreen), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
  // ==========================================
  // 153-15-6-4-5-8-3-2단계:
  // 비밀번호 입력 필드 및 표시 상태 보호
  // ==========================================

  group('비밀번호 입력 필드 보호', () {
    const currentKey = Key('current_password_field');
    const newKey = Key('new_password_field');
    const confirmKey = Key('confirm_password_field');

    const currentVisibilityKey = Key('current_password_visibility');

    const newVisibilityKey = Key('new_password_visibility');

    const confirmVisibilityKey = Key('confirm_password_visibility');

    TextField getField(WidgetTester tester, Key key) {
      return tester.widget<TextField>(find.byKey(key));
    }

    Future<void> toggleVisibility(WidgetTester tester, Key key) async {
      await tester.ensureVisible(find.byKey(key));
      await tester.tap(find.byKey(key));
      await tester.pump();
    }

    testWidgets('11. 비밀번호 입력 필드 3개 정상 표시', (tester) async {
      await pumpPasswordChangeScreen(tester);

      expect(find.byType(TextField), findsNWidgets(3));

      expect(find.byKey(currentKey), findsOneWidget);
      expect(find.byKey(newKey), findsOneWidget);
      expect(find.byKey(confirmKey), findsOneWidget);

      expect(tester.takeException(), isNull);
    });

    testWidgets('12. 최초 비밀번호 숨김 상태 보호', (tester) async {
      await pumpPasswordChangeScreen(tester);

      expect(getField(tester, currentKey).obscureText, isTrue);
      expect(getField(tester, newKey).obscureText, isTrue);
      expect(getField(tester, confirmKey).obscureText, isTrue);
    });

    testWidgets('13. 현재 비밀번호 독립 표시 보호', (tester) async {
      await pumpPasswordChangeScreen(tester);

      await toggleVisibility(tester, currentVisibilityKey);

      expect(getField(tester, currentKey).obscureText, isFalse);
      expect(getField(tester, newKey).obscureText, isTrue);
      expect(getField(tester, confirmKey).obscureText, isTrue);
    });

    testWidgets('14. 새 비밀번호 독립 표시 보호', (tester) async {
      await pumpPasswordChangeScreen(tester);

      await toggleVisibility(tester, newVisibilityKey);

      expect(getField(tester, currentKey).obscureText, isTrue);
      expect(getField(tester, newKey).obscureText, isFalse);
      expect(getField(tester, confirmKey).obscureText, isTrue);
    });

    testWidgets('15. 확인 비밀번호 독립 표시 보호', (tester) async {
      await pumpPasswordChangeScreen(tester);

      await toggleVisibility(tester, confirmVisibilityKey);

      expect(getField(tester, currentKey).obscureText, isTrue);
      expect(getField(tester, newKey).obscureText, isTrue);
      expect(getField(tester, confirmKey).obscureText, isFalse);
    });

    testWidgets('16. 비밀번호 표시 후 다시 숨김', (tester) async {
      await pumpPasswordChangeScreen(tester);

      await toggleVisibility(tester, currentVisibilityKey);
      await toggleVisibility(tester, currentVisibilityKey);

      await toggleVisibility(tester, newVisibilityKey);
      await toggleVisibility(tester, newVisibilityKey);

      await toggleVisibility(tester, confirmVisibilityKey);
      await toggleVisibility(tester, confirmVisibilityKey);

      expect(getField(tester, currentKey).obscureText, isTrue);
      expect(getField(tester, newKey).obscureText, isTrue);
      expect(getField(tester, confirmKey).obscureText, isTrue);
    });

    testWidgets('17. 입력 Controller 독립성 보호', (tester) async {
      await pumpPasswordChangeScreen(tester);

      await tester.enterText(find.byKey(currentKey), 'OldPassword123!');

      await tester.enterText(find.byKey(newKey), 'NewPassword456!');

      await tester.enterText(find.byKey(confirmKey), 'ConfirmPassword789!');

      expect(getField(tester, currentKey).controller!.text, 'OldPassword123!');

      expect(getField(tester, newKey).controller!.text, 'NewPassword456!');

      expect(
        getField(tester, confirmKey).controller!.text,
        'ConfirmPassword789!',
      );
    });

    testWidgets('18. 한글 및 Unicode 원본 입력 보호', (tester) async {
      await pumpPasswordChangeScreen(tester);

      const originalPassword = '할미샵Ab123!😀';

      await tester.enterText(find.byKey(newKey), originalPassword);

      expect(getField(tester, newKey).controller!.text, originalPassword);
    });

    testWidgets('19. 앞뒤 및 중간 공백 원본 유지', (tester) async {
      await pumpPasswordChangeScreen(tester);

      const originalPassword = ' Abcd 123! ';

      for (final key in [currentKey, newKey, confirmKey]) {
        await tester.enterText(find.byKey(key), originalPassword);

        expect(getField(tester, key).controller!.text, originalPassword);
      }
    });

    testWidgets('20. 비밀번호 자동 교정 및 추천 입력 차단', (tester) async {
      await pumpPasswordChangeScreen(tester);

      for (final key in [currentKey, newKey, confirmKey]) {
        final field = getField(tester, key);

        expect(field.autocorrect, isFalse);
        expect(field.enableSuggestions, isFalse);
        expect(field.enableIMEPersonalizedLearning, isFalse);

        expect(field.textCapitalization, TextCapitalization.none);

        expect(field.keyboardType, TextInputType.visiblePassword);

        expect(field.maxLines, 1);
      }
    });

    testWidgets('21. 키보드 입력 이동 설정 보호', (tester) async {
      await pumpPasswordChangeScreen(tester);

      expect(
        getField(tester, currentKey).textInputAction,
        TextInputAction.next,
      );

      expect(getField(tester, newKey).textInputAction, TextInputAction.next);

      expect(
        getField(tester, confirmKey).textInputAction,
        TextInputAction.done,
      );
    });

    testWidgets('22. 표시 상태 변경 시 기존 입력값 유지', (tester) async {
      await pumpPasswordChangeScreen(tester);

      await tester.enterText(find.byKey(currentKey), 'OldPassword123!');

      await tester.enterText(find.byKey(newKey), 'NewPassword456!');

      await tester.enterText(find.byKey(confirmKey), 'NewPassword456!');

      await toggleVisibility(tester, currentVisibilityKey);
      await toggleVisibility(tester, newVisibilityKey);
      await toggleVisibility(tester, confirmVisibilityKey);

      expect(getField(tester, currentKey).controller!.text, 'OldPassword123!');

      expect(getField(tester, newKey).controller!.text, 'NewPassword456!');

      expect(getField(tester, confirmKey).controller!.text, 'NewPassword456!');

      expect(tester.takeException(), isNull);
    });
  }); // ==========================================
  // 153-15-6-4-5-8-4-4단계:
  // 비밀번호 실시간 정책 및 입력 검증 보호
  // ==========================================

  group('비밀번호 실시간 정책 표시 보호', () {
    const currentKey = Key('current_password_field');
    const newKey = Key('new_password_field');
    const confirmKey = Key('confirm_password_field');

    const policyGuideKey = Key('password_policy_guide');

    const samePasswordMessage = '현재 비밀번호와 다른 비밀번호를 입력해주세요.';

    const mismatchMessage = '비밀번호 확인이 일치하지 않습니다.';

    const matchMessage = '비밀번호가 일치합니다.';

    // ==========================================
    // 공통 입력 및 화면 갱신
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

    // ==========================================
    // 정책 표시 영역 내부 충족 항목 조회
    // ==========================================

    Finder satisfiedPolicies() {
      return find.descendant(
        of: find.byKey(policyGuideKey),
        matching: find.byIcon(Icons.check_circle_rounded),
      );
    }

    // ==========================================
    // 정책 표시 영역 내부 미충족 항목 조회
    // ==========================================

    Finder unsatisfiedPolicies() {
      return find.descendant(
        of: find.byKey(policyGuideKey),
        matching: find.byIcon(Icons.radio_button_unchecked),
      );
    }

    testWidgets('23. 신규 비밀번호 정책 안내 정상 표시', (tester) async {
      await pumpPasswordChangeScreen(tester);

      expect(find.byKey(policyGuideKey), findsOneWidget);

      expect(find.text('새 비밀번호 설정 조건'), findsOneWidget);

      expect(find.text('8글자 이상 · UTF-8 기준 72바이트 이하'), findsOneWidget);

      expect(find.text('영문 1개 이상 포함'), findsOneWidget);

      expect(find.text('숫자 1개 이상 포함'), findsOneWidget);

      expect(find.text('특수문자 1개 이상 포함'), findsOneWidget);

      expect(find.text('앞뒤 공백 및 사용할 수 없는 문자 없음'), findsOneWidget);
    });

    testWidgets('24. 최초 입력 전 정책 미충족 표시', (tester) async {
      await pumpPasswordChangeScreen(tester);

      expect(satisfiedPolicies(), findsNothing);
      expect(unsatisfiedPolicies(), findsNWidgets(5));

      expect(find.text(samePasswordMessage), findsNothing);
      expect(find.text(mismatchMessage), findsNothing);
      expect(find.text(matchMessage), findsNothing);
    });

    testWidgets('25. 영문 입력 시 실시간 정책 갱신', (tester) async {
      await pumpPasswordChangeScreen(tester);

      await enterPassword(tester, newKey, 'Abcd');

      expect(satisfiedPolicies(), findsNWidgets(2));
      expect(unsatisfiedPolicies(), findsNWidgets(3));
    });

    testWidgets('26. 숫자 추가 입력 시 정책 갱신', (tester) async {
      await pumpPasswordChangeScreen(tester);

      await enterPassword(tester, newKey, 'Abcd123');

      expect(satisfiedPolicies(), findsNWidgets(3));
      expect(unsatisfiedPolicies(), findsNWidgets(2));
    });

    testWidgets('27. 모든 정책 충족 시 체크 표시', (tester) async {
      await pumpPasswordChangeScreen(tester);

      await enterPassword(tester, newKey, 'Abcd123!');

      expect(satisfiedPolicies(), findsNWidgets(5));
      expect(unsatisfiedPolicies(), findsNothing);
    });

    testWidgets('28. 신규 비밀번호 삭제 시 정책 초기화', (tester) async {
      await pumpPasswordChangeScreen(tester);

      await enterPassword(tester, newKey, 'Abcd123!');

      expect(satisfiedPolicies(), findsNWidgets(5));

      await enterPassword(tester, newKey, '');

      expect(satisfiedPolicies(), findsNothing);
      expect(unsatisfiedPolicies(), findsNWidgets(5));
    });

    testWidgets('29. 신규 비밀번호 앞뒤 공백 정책 표시', (tester) async {
      await pumpPasswordChangeScreen(tester);

      for (final password in [' Abcd123!', 'Abcd123! ']) {
        await enterPassword(tester, newKey, password);

        expect(satisfiedPolicies(), findsNWidgets(4));
        expect(unsatisfiedPolicies(), findsOneWidget);
      }
    });

    testWidgets('30. 신규 비밀번호 중간 공백 허용 표시', (tester) async {
      await pumpPasswordChangeScreen(tester);

      await enterPassword(tester, newKey, 'Abcd 123!');

      expect(satisfiedPolicies(), findsNWidgets(5));
      expect(unsatisfiedPolicies(), findsNothing);
    });

    testWidgets('31. UTF-8 72바이트 경계 표시 보호', (tester) async {
      await pumpPasswordChangeScreen(tester);

      await enterPassword(tester, newKey, 'A1!${'가' * 23}');

      expect(satisfiedPolicies(), findsNWidgets(5));

      await enterPassword(tester, newKey, 'A1!${'가' * 23}a');

      expect(satisfiedPolicies(), findsNWidgets(4));
      expect(unsatisfiedPolicies(), findsOneWidget);
    });

    testWidgets('32. 한글 및 이모지 혼합 정책 표시', (tester) async {
      await pumpPasswordChangeScreen(tester);

      await enterPassword(tester, newKey, '할미샵Ab123!😀');

      expect(satisfiedPolicies(), findsNWidgets(5));
      expect(unsatisfiedPolicies(), findsNothing);
    });

    testWidgets('33. 현재 비밀번호와 동일한 경우 안내', (tester) async {
      await pumpPasswordChangeScreen(tester);

      await enterPassword(tester, currentKey, 'Abcd123!');

      await enterPassword(tester, newKey, 'Abcd123!');

      expect(find.text(samePasswordMessage), findsOneWidget);
    });

    testWidgets('34. 신규 비밀번호 수정 시 동일 오류 해제', (tester) async {
      await pumpPasswordChangeScreen(tester);

      await enterPassword(tester, currentKey, 'Abcd123!');

      await enterPassword(tester, newKey, 'Abcd123!');

      expect(find.text(samePasswordMessage), findsOneWidget);

      await enterPassword(tester, newKey, 'Abcd456!');

      expect(find.text(samePasswordMessage), findsNothing);
    });

    testWidgets('35. 현재 비밀번호 수정 시 동일 여부 재검증', (tester) async {
      await pumpPasswordChangeScreen(tester);

      await enterPassword(tester, currentKey, 'Abcd123!');

      await enterPassword(tester, newKey, 'Abcd456!');

      expect(find.text(samePasswordMessage), findsNothing);

      await enterPassword(tester, currentKey, 'Abcd456!');

      expect(find.text(samePasswordMessage), findsOneWidget);

      await enterPassword(tester, currentKey, '1234');

      expect(find.text(samePasswordMessage), findsNothing);
    });

    testWidgets('36. 확인 비밀번호 불일치 안내', (tester) async {
      await pumpPasswordChangeScreen(tester);

      await enterPassword(tester, newKey, 'Abcd123!');

      await enterPassword(tester, confirmKey, 'Abcd456!');

      expect(find.text(mismatchMessage), findsOneWidget);
      expect(find.text(matchMessage), findsNothing);
    });

    testWidgets('37. 확인 비밀번호 정상 일치 안내', (tester) async {
      await pumpPasswordChangeScreen(tester);

      await enterPassword(tester, newKey, 'Abcd123!');

      await enterPassword(tester, confirmKey, 'Abcd123!');

      expect(find.text(matchMessage), findsOneWidget);
      expect(find.text(mismatchMessage), findsNothing);
    });

    testWidgets('38. 신규 비밀번호 수정 시 확인 상태 재검증', (tester) async {
      await pumpPasswordChangeScreen(tester);

      await enterPassword(tester, newKey, 'Abcd123!');

      await enterPassword(tester, confirmKey, 'Abcd123!');

      expect(find.text(matchMessage), findsOneWidget);

      await enterPassword(tester, newKey, 'Abcd456!');

      expect(find.text(matchMessage), findsNothing);
      expect(find.text(mismatchMessage), findsOneWidget);

      await enterPassword(tester, confirmKey, 'Abcd456!');

      expect(find.text(matchMessage), findsOneWidget);
      expect(find.text(mismatchMessage), findsNothing);
    });

    testWidgets('39. 확인 비밀번호 삭제 시 안내 초기화', (tester) async {
      await pumpPasswordChangeScreen(tester);

      await enterPassword(tester, newKey, 'Abcd123!');

      await enterPassword(tester, confirmKey, 'Abcd123!');

      expect(find.text(matchMessage), findsOneWidget);

      await enterPassword(tester, confirmKey, '');

      expect(find.text(matchMessage), findsNothing);
      expect(find.text(mismatchMessage), findsNothing);
    });

    testWidgets('40. 좁은 모바일 화면 실시간 검증 표시 보호', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(320, 568);

      addTearDown(tester.view.resetPhysicalSize);

      addTearDown(tester.view.resetDevicePixelRatio);

      await pumpPasswordChangeScreen(tester);

      await enterPassword(tester, currentKey, 'Abcd123!');

      await enterPassword(tester, newKey, 'Abcd123!');

      await enterPassword(tester, confirmKey, 'Abcd456!');

      expect(find.text(samePasswordMessage), findsOneWidget);

      expect(find.text(mismatchMessage), findsOneWidget);

      await tester.ensureVisible(find.byKey(policyGuideKey));

      await tester.pump();

      expect(satisfiedPolicies(), findsNWidgets(5));
      expect(tester.takeException(), isNull);
    });
  });

  // ==========================================
  // 153-15-6-4-5-8-4-6단계:
  // 비밀번호 변경 버튼 활성화 및 취소 보호
  // ==========================================

  group('비밀번호 변경 버튼 및 취소 동작 보호', () {
    const currentKey = Key('current_password_field');
    const newKey = Key('new_password_field');
    const confirmKey = Key('confirm_password_field');

    const submitKey = Key('password_change_submit_button');

    const cancelKey = Key('password_change_cancel_button');

    const previousScreenKey = Key('previous_screen');

    const openScreenKey = Key('open_password_change_screen');

    // ==========================================
    // 공통 입력 처리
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

    // ==========================================
    // 비밀번호 변경 버튼 활성화 상태 조회
    // ==========================================

    bool isSubmitEnabled(WidgetTester tester) {
      final button = tester.widget<ElevatedButton>(find.byKey(submitKey));

      return button.onPressed != null;
    }

    // ==========================================
    // 정상 비밀번호 입력 공통 처리
    // ==========================================

    Future<void> enterValidPasswords(WidgetTester tester) async {
      await enterPassword(tester, currentKey, 'OldPassword123!');

      await enterPassword(tester, newKey, 'NewPassword456!');

      await enterPassword(tester, confirmKey, 'NewPassword456!');
    }

    // ==========================================
    // 이전 화면에서 비밀번호 변경 화면 진입
    // Navigator 복귀 검증용
    // ==========================================

    Future<void> openPasswordChangeScreen(WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            key: previousScreenKey,

            body: Builder(
              builder: (context) {
                return Center(
                  child: ElevatedButton(
                    key: openScreenKey,

                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const PasswordChangeScreen(
                            expectedMemberId: testMemberId,
                            expectedToken: testToken,
                          ),
                        ),
                      );
                    },

                    child: const Text('화면 열기'),
                  ),
                );
              },
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(openScreenKey));
      await tester.pumpAndSettle();

      expect(find.byType(PasswordChangeScreen), findsOneWidget);
    }

    testWidgets('41. 취소 및 변경 버튼 정상 표시', (tester) async {
      await pumpPasswordChangeScreen(tester);

      expect(find.byKey(cancelKey), findsOneWidget);
      expect(find.byKey(submitKey), findsOneWidget);

      expect(tester.takeException(), isNull);
    });

    testWidgets('42. 최초 변경 버튼 비활성화', (tester) async {
      await pumpPasswordChangeScreen(tester);

      expect(isSubmitEnabled(tester), isFalse);
    });

    testWidgets('43. 최초 취소 버튼 활성화', (tester) async {
      await pumpPasswordChangeScreen(tester);

      final button = tester.widget<OutlinedButton>(find.byKey(cancelKey));

      expect(button.onPressed, isNotNull);
    });

    testWidgets('44. 현재 비밀번호 미입력 시 변경 차단', (tester) async {
      await pumpPasswordChangeScreen(tester);

      await enterPassword(tester, newKey, 'NewPassword456!');

      await enterPassword(tester, confirmKey, 'NewPassword456!');

      expect(isSubmitEnabled(tester), isFalse);
    });

    testWidgets('45. 현재 비밀번호 공백만 입력 시 차단', (tester) async {
      await pumpPasswordChangeScreen(tester);
      await enterValidPasswords(tester);

      await enterPassword(tester, currentKey, '   ');

      expect(isSubmitEnabled(tester), isFalse);
    });

    testWidgets('46. 신규 비밀번호 정책 미충족 시 차단', (tester) async {
      await pumpPasswordChangeScreen(tester);
      await enterValidPasswords(tester);

      await enterPassword(tester, newKey, '1234');

      await enterPassword(tester, confirmKey, '1234');

      expect(isSubmitEnabled(tester), isFalse);
    });

    testWidgets('47. 확인 비밀번호 미입력 시 변경 차단', (tester) async {
      await pumpPasswordChangeScreen(tester);
      await enterValidPasswords(tester);

      await enterPassword(tester, confirmKey, '');

      expect(isSubmitEnabled(tester), isFalse);
    });

    testWidgets('48. 확인 비밀번호 불일치 시 변경 차단', (tester) async {
      await pumpPasswordChangeScreen(tester);
      await enterValidPasswords(tester);

      await enterPassword(tester, confirmKey, 'DifferentPassword789!');

      expect(isSubmitEnabled(tester), isFalse);
    });

    testWidgets('49. 현재 비밀번호와 동일한 경우 변경 차단', (tester) async {
      await pumpPasswordChangeScreen(tester);

      await enterPassword(tester, currentKey, 'Abcd123!');

      await enterPassword(tester, newKey, 'Abcd123!');

      await enterPassword(tester, confirmKey, 'Abcd123!');

      expect(isSubmitEnabled(tester), isFalse);
    });

    testWidgets('50. 모든 입력 조건 충족 시 변경 활성화', (tester) async {
      await pumpPasswordChangeScreen(tester);
      await enterValidPasswords(tester);

      expect(isSubmitEnabled(tester), isTrue);
    });

    testWidgets('51. 활성화 이후 입력 변경 시 재검증', (tester) async {
      await pumpPasswordChangeScreen(tester);
      await enterValidPasswords(tester);

      expect(isSubmitEnabled(tester), isTrue);

      await enterPassword(tester, newKey, 'NewPassword789!');

      expect(isSubmitEnabled(tester), isFalse);

      await enterPassword(tester, confirmKey, 'NewPassword789!');

      expect(isSubmitEnabled(tester), isTrue);

      await enterPassword(tester, currentKey, '');

      expect(isSubmitEnabled(tester), isFalse);
    });

    testWidgets('52. 기존 짧은 비밀번호 변경 허용', (tester) async {
      await pumpPasswordChangeScreen(tester);
      await enterValidPasswords(tester);

      await enterPassword(tester, currentKey, '1234');

      expect(isSubmitEnabled(tester), isTrue);
    });

    testWidgets('53. 한글 및 이모지 혼합 비밀번호 변경 허용', (tester) async {
      await pumpPasswordChangeScreen(tester);

      await enterPassword(tester, currentKey, '1234');

      await enterPassword(tester, newKey, '할미샵Ab123!😀');

      await enterPassword(tester, confirmKey, '할미샵Ab123!😀');

      expect(isSubmitEnabled(tester), isTrue);
    });

    testWidgets('54. 취소 버튼 이전 화면 정상 복귀', (tester) async {
      await openPasswordChangeScreen(tester);

      await tester.ensureVisible(find.byKey(cancelKey));

      await tester.tap(find.byKey(cancelKey));
      await tester.pumpAndSettle();

      expect(find.byType(PasswordChangeScreen), findsNothing);

      expect(find.byKey(previousScreenKey), findsOneWidget);

      expect(tester.takeException(), isNull);
    });

    testWidgets('55. 입력 후 취소 및 재진입 시 입력값 초기화', (tester) async {
      await openPasswordChangeScreen(tester);
      await enterValidPasswords(tester);

      expect(isSubmitEnabled(tester), isTrue);

      await tester.ensureVisible(find.byKey(cancelKey));

      await tester.tap(find.byKey(cancelKey));
      await tester.pumpAndSettle();

      expect(find.byType(PasswordChangeScreen), findsNothing);

      await tester.tap(find.byKey(openScreenKey));
      await tester.pumpAndSettle();

      for (final key in [currentKey, newKey, confirmKey]) {
        final field = tester.widget<TextField>(find.byKey(key));

        expect(field.controller!.text, isEmpty);
        expect(field.obscureText, isTrue);
      }

      expect(isSubmitEnabled(tester), isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('56. 좁은 모바일 화면 버튼 표시 보호', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(320, 568);

      addTearDown(tester.view.resetPhysicalSize);

      addTearDown(tester.view.resetDevicePixelRatio);

      await pumpPasswordChangeScreen(tester);
      await enterValidPasswords(tester);

      await tester.ensureVisible(find.byKey(submitKey));

      await tester.pumpAndSettle();

      expect(find.byKey(cancelKey), findsOneWidget);
      expect(find.byKey(submitKey), findsOneWidget);

      expect(isSubmitEnabled(tester), isTrue);
      expect(tester.takeException(), isNull);
    });
  });
}
