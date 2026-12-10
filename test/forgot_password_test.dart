import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kongja/screens/shared/forgot_password_screen.dart';
import 'package:kongja/screens/shared/loading_splash.dart';
import 'package:kongja/screens/user/login_screen.dart';

Widget _app(Widget home) => MaterialApp(
  builder: (context, child) => AppLoadingOverlay(child: child!),
  home: home,
);

void main() {
  testWidgets('"Forgot password" on the login screen opens the reset screen', (
    tester,
  ) async {
    await tester.pumpWidget(_app(const LoginScreen()));
    await tester.ensureVisible(find.byKey(const Key('login-forgot-password')));
    await tester.tap(find.byKey(const Key('login-forgot-password')));
    await tester.pumpAndSettle();

    expect(find.byType(ForgotPasswordScreen), findsOneWidget);
    expect(find.byKey(const Key('forgot-email')), findsOneWidget);
    expect(find.byKey(const Key('forgot-send-code')), findsOneWidget);
    // The code and new password come after the code is sent.
    expect(find.byKey(const Key('forgot-code')), findsNothing);
  });

  testWidgets('refuses an invalid email without calling the server', (
    tester,
  ) async {
    await tester.pumpWidget(_app(const ForgotPasswordScreen()));
    await tester.enterText(find.byKey(const Key('forgot-email')), 'not-email');
    await tester.tap(find.byKey(const Key('forgot-send-code')));
    await tester.pump();

    expect(find.text('Masukkan email yang valid.'), findsOneWidget);
    expect(find.byKey(const Key('forgot-code')), findsNothing);
  });
}
