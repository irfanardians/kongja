import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kongja/core/auth/auth_session.dart';
import 'package:kongja/core/services/auth_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const secure = FlutterSecureStorage();

  test('keeps the tokens encrypted, never in plain preferences', () async {
    SharedPreferences.setMockInitialValues({'auth.secure_storage_ready': true});
    FlutterSecureStorage.setMockInitialValues({});

    AuthSession.instance.saveLogin(
      const LoginResult(
        role: 'user',
        accessToken: 'access-1',
        refreshToken: 'refresh-1',
        accountId: 'user-a',
      ),
    );
    await Future<void>.delayed(Duration.zero);

    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getString('auth.access_token'), isNull);
    expect(preferences.getString('auth.refresh_token'), isNull);
    expect(await secure.read(key: 'auth.access_token'), 'access-1');
    expect(await secure.read(key: 'auth.refresh_token'), 'refresh-1');

    // The next start signs in by itself.
    await AuthSession.instance.restore();
    expect(AuthSession.instance.isAuthenticated, isTrue);
    expect(AuthSession.instance.refreshToken, 'refresh-1');
    expect(AuthSession.instance.launchRoute, '/home');
  });

  test(
    'moves a login saved before encryption, then removes the plain copy',
    () async {
      SharedPreferences.setMockInitialValues({
        'auth.secure_storage_ready': true,
        'auth.access_token': 'old-access',
        'auth.refresh_token': 'old-refresh',
        'auth.role': 'talent',
      });
      FlutterSecureStorage.setMockInitialValues({});

      await AuthSession.instance.restore();

      expect(AuthSession.instance.accessToken, 'old-access');
      expect(AuthSession.instance.launchRoute, '/talent-home');
      final preferences = await SharedPreferences.getInstance();
      expect(preferences.getString('auth.access_token'), isNull);
      expect(preferences.getString('auth.refresh_token'), isNull);
      expect(await secure.read(key: 'auth.refresh_token'), 'old-refresh');
    },
  );

  test('signing out removes the login from the phone', () async {
    SharedPreferences.setMockInitialValues({
      'auth.secure_storage_ready': true,
      'auth.role': 'user',
    });
    FlutterSecureStorage.setMockInitialValues({
      'auth.access_token': 'access-1',
      'auth.refresh_token': 'refresh-1',
    });
    await AuthSession.instance.restore();
    expect(AuthSession.instance.isAuthenticated, isTrue);

    await AuthSession.instance.clear();

    expect(AuthSession.instance.isAuthenticated, isFalse);
    expect(await secure.read(key: 'auth.access_token'), isNull);
    expect(await secure.read(key: 'auth.refresh_token'), isNull);
    await AuthSession.instance.restore();
    expect(AuthSession.instance.isAuthenticated, isFalse);
    expect(AuthSession.instance.launchRoute, '/login');
  });

  test('a fresh install does not sign in with a login left behind', () async {
    // The iPhone Keychain survives an uninstall; preferences do not.
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({
      'auth.access_token': 'left-behind',
      'auth.refresh_token': 'left-behind',
    });

    await AuthSession.instance.restore();

    expect(AuthSession.instance.isAuthenticated, isFalse);
    expect(await secure.read(key: 'auth.access_token'), isNull);
  });
}
