import 'package:flutter_test/flutter_test.dart';
import 'package:kongja/core/auth/auth_session.dart';
import 'package:kongja/core/services/auth_service.dart';
import 'package:kongja/shared/meet_local_marks.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  void signIn(String accountId) => AuthSession.instance.saveLogin(
    LoginResult(role: 'talent', accessToken: 't', accountId: accountId),
  );

  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    meetLocalMarks.reset();
  });

  test('seen requests are kept per account', () async {
    signIn('talent-a');
    await meetLocalMarks.load();
    expect(meetLocalMarks.isSeen('b1'), isFalse);

    await meetLocalMarks.markSeen(['b1']);
    expect(meetLocalMarks.isSeen('b1'), isTrue);

    // Another account on the same phone starts clean.
    signIn('talent-b');
    await meetLocalMarks.load();
    expect(meetLocalMarks.isSeen('b1'), isFalse);

    // Back to the first account: still remembered after a restart.
    signIn('talent-a');
    meetLocalMarks.reset();
    await meetLocalMarks.load();
    expect(meetLocalMarks.isSeen('b1'), isTrue);
  });
}
