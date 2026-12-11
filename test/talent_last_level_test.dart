import 'package:flutter_test/flutter_test.dart';
import 'package:kongja/core/auth/auth_session.dart';
import 'package:kongja/core/services/auth_service.dart';
import 'package:kongja/core/services/talent_profile_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  void signIn(String accountId) => AuthSession.instance.saveLogin(
    LoginResult(role: 'talent', accessToken: 't', accountId: accountId),
  );

  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
  });

  test('the last tier is kept per talent and follows each change', () async {
    signIn('talent-a');
    expect(await TalentProfileService.lastKnownLevel(), '');

    await TalentProfileService.rememberLevel('silver');
    expect(await TalentProfileService.lastKnownLevel(), 'silver');

    // Moved up to Gold: the phone keeps the new tier.
    await TalentProfileService.rememberLevel('gold');
    expect(await TalentProfileService.lastKnownLevel(), 'gold');

    // An empty answer never wipes what is known.
    await TalentProfileService.rememberLevel('');
    expect(await TalentProfileService.lastKnownLevel(), 'gold');

    // Another talent on the same phone has their own.
    signIn('talent-b');
    expect(await TalentProfileService.lastKnownLevel(), '');
  });
}
