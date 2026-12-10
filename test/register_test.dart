import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kongja/core/services/auth_service.dart';
import 'package:kongja/core/utils/register_rules.dart';
import 'package:kongja/screens/shared/loading_splash.dart';
import 'package:kongja/screens/talent/register_talent_screen.dart';
import 'package:kongja/screens/user/register_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

http.Response created({bool required = true, bool? sent = true}) =>
    http.Response(
      jsonEncode({
        'success': true,
        'data': {
          if (required) 'verification_required': true,
          if (required && sent != null) 'verification_email_sent': sent,
        },
      }),
      201,
    );

/// Answers the country and city pickers; null for any other request.
http.Response? locations(http.Request request) {
  final path = request.url.path;
  if (path.endsWith('/locations/countries')) {
    return http.Response(
      jsonEncode({
        'data': [
          {
            'code': 'ID',
            'name': 'Indonesia',
            'phone_code': '+62',
            'flag': '🇮🇩',
          },
          {
            'code': 'SG',
            'name': 'Singapore',
            'phone_code': '+65',
            'flag': '🇸🇬',
          },
        ],
      }),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  }
  if (path.endsWith('/locations/countries/ID/cities')) {
    return http.Response(
      jsonEncode({
        'data': [
          {'name': 'Bandung', 'state': 'Jawa Barat'},
          {'name': 'Jakarta Selatan', 'state': 'DKI Jakarta'},
        ],
      }),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  }
  return null;
}

void main() {
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
  });

  test('a 201 answer is a successful registration', () async {
    Future<RegisterResult> register(http.Response response) =>
        http.runWithClient(
          () => AuthService.registerUser({}),
          () => MockClient((_) async => response),
        );

    expect((await register(created())).title, 'Verifikasi Email Dikirim');
    // A server without the new field.
    expect(
      (await register(created(sent: null))).title,
      'Verifikasi Email Dikirim',
    );
    expect((await register(created(sent: false))).title, 'Akun Sudah Dibuat');
    expect(
      (await register(created(required: false))).title,
      'Pendaftaran Berhasil',
    );
    await expectLater(
      register(http.Response('{"message":"Email is already registered"}', 400)),
      throwsA(
        isA<AuthServiceException>().having(
          (error) => error.message,
          'message',
          'Email is already registered',
        ),
      ),
    );
  });

  test('talent files are only sent when chosen', () async {
    final directory = Directory.systemTemp.createTempSync();
    addTearDown(() => directory.deleteSync(recursive: true));
    final file = File('${directory.path}/id.jpg')..writeAsStringSync('x');

    Future<String> send({String? identity, String? selfie}) async {
      var body = '';
      await http.runWithClient(
        () => AuthService.registerTalent(
          fields: {'username': 'clara'},
          identityDocumentPath: identity,
          selfieVerificationPath: selfie,
        ),
        () => MockClient((request) async {
          body = request.body;
          return created();
        }),
      );
      return body;
    }

    final without = await send();
    expect(without, contains('clara'));
    expect(without, isNot(contains('filename')));

    final onlyIdentity = await send(identity: file.path);
    expect(onlyIdentity, contains('name="identity_document"'));
    expect(onlyIdentity, isNot(contains('name="selfie_verification"')));
  });

  test('the password rule matches the one shown', () {
    expect(isStrongPassword('Password123!'), isTrue);
    for (final weak in [
      '1',
      'Pass12!',
      'password123!',
      'PASSWORD123!',
      'Password!!!',
      'Password123',
    ]) {
      expect(isStrongPassword(weak), isFalse, reason: weak);
    }
  });

  test('the minimum age is 18, counted in WIB', () {
    expect(
      latestAllowedBirthDate(DateTime.utc(2026, 12, 1, 16, 59)),
      DateTime(2008, 12, 1),
    );
    expect(
      latestAllowedBirthDate(DateTime.utc(2026, 12, 1, 17)),
      DateTime(2008, 12, 2),
    );
    expect(
      latestAllowedBirthDate(DateTime.utc(2028, 2, 29, 5)),
      DateTime(2010, 2, 28),
    );
    final latest = latestAllowedBirthDate();
    expect(isOldEnough(latest), isTrue);
    expect(
      isOldEnough(DateTime(latest.year, latest.month, latest.day + 1)),
      isFalse,
    );
  });

  Future<void> pumpScreen(
    WidgetTester tester,
    Widget screen, {
    Map<String, WidgetBuilder> routes = const {},
  }) async {
    // Tall enough to show the whole form without scrolling.
    tester.view.physicalSize = const Size(900, 4500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        // The test font is about twice as wide as a real one.
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(0.5)),
          child: AppLoadingOverlay(child: child!),
        ),
        home: screen,
        routes: {
          '/login': (_) => const Scaffold(body: Text('Login page')),
          ...routes,
        },
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> fill(WidgetTester tester, Map<String, String> values) async {
    for (final entry in values.entries) {
      await tester.enterText(
        find.byWidgetPredicate(
          (widget) =>
              widget is TextField && widget.decoration?.hintText == entry.key,
        ),
        entry.value,
      );
    }
    await tester.pump();
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  /// Picks Indonesia, then Jakarta Selatan, from the two picker sheets.
  Future<void> pickLocation(
    WidgetTester tester, {
    required String countryHint,
    required String cityHint,
  }) async {
    await tapText(tester, countryHint);
    await tapText(tester, 'Indonesia');
    await tapText(tester, cityHint);
    // Only cities of Indonesia are offered.
    expect(find.text('Jawa Barat'), findsOneWidget);
    await tapText(tester, 'Jakarta Selatan');
  }

  Future<void> submitAndCheck(WidgetTester tester, String button) async {
    await tapText(tester, button);
    await tester.tap(find.text('Lanjut'));
    // The loading overlay animates for as long as it is visible.
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Verifikasi Email Dikirim'), findsOneWidget);
    await tester.tap(find.text('Oke'));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Login page'), findsOneWidget);
  }

  testWidgets('a talent can register without files or a referral code', (
    tester,
  ) async {
    final bodies = <String>[];
    await http.runWithClient(
      () async {
        await pumpScreen(tester, const RegisterTalentScreen());
        await fill(tester, {
          'Nama pengguna': 'clara',
          'Kata sandi': 'weak',
          'Konfirmasi Kata Sandi': 'weak',
          'Nama Panggung': 'Clara',
          'Bio / Deskripsi': 'Hello',
          'Nama Depan': 'Clara',
          'Nama Belakang': 'Doe',
          'Alamat Email': 'clara@test.local',
          'Nomor HP': '08123456789',
          'Alamat': 'Jl. Sudirman',
          'Kode Pos': '10220',
        });
        await pickLocation(tester, countryHint: 'Negara', cityHint: 'Kota');
        expect(find.text('5/500 karakter'), findsOneWidget);

        await tester.tap(find.text('Buat Akun Talent'));
        await tester.pump();
        expect(find.text(passwordRuleMessage), findsOneWidget);
        expect(bodies, isEmpty);
        await tester.pumpAndSettle(const Duration(seconds: 5));

        await fill(tester, {
          'Kata sandi': 'Password123!',
          'Konfirmasi Kata Sandi': 'Password123!',
        });
        await tapText(tester, 'Lama Pengalaman');
        await tapText(tester, 'Kurang dari 1 tahun');
        await tapText(tester, 'Jenis Kelamin');
        await tapText(tester, 'Perempuan');
        await tapText(tester, 'Tanggal Lahir (18+)');
        await tapText(tester, 'OK');
        await tapText(tester, 'Indonesian');
        await tapText(tester, 'Casual Chat');
        await submitAndCheck(tester, 'Buat Akun Talent');
      },
      () => MockClient((request) async {
        final location = locations(request);
        if (location != null) {
          return location;
        }
        bodies.add(request.body);
        return created();
      }),
    );

    expect(bodies, hasLength(1));
    expect(bodies.single, isNot(contains('filename')));
    expect(bodies.single, contains('Jakarta Selatan'));
    expect(bodies.single, contains('+62'));
    expect(bodies.single, contains('["Indonesian"]'));
    expect(bodies.single, contains('2000-01-01'));
  });

  testWidgets('a user can register and sees success', (tester) async {
    final bodies = <Map<String, dynamic>>[];
    await http.runWithClient(
      () async {
        await pumpScreen(tester, const RegisterScreen());
        await fill(tester, {
          'Pilih nama pengguna': 'jane',
          'Masukkan kata sandi': 'Password123',
          'Ketik ulang kata sandi': 'Password123',
          'Masukkan nama depan': 'Jane',
          'Masukkan nama belakang': 'Doe',
          'Bagaimana orang lain memanggilmu?': 'Jane',
          'Masukkan email': 'jane@test.local',
          'Contoh: 08123456789': '08123456789',
          'Masukkan alamat lengkap': 'Jl. Sudirman',
          'Masukkan kode pos': '10220',
        });
        await pickLocation(
          tester,
          countryHint: 'Pilih negara',
          cityHint: 'Pilih kota',
        );
        await tapText(tester, 'Pilih');
        await tapText(tester, 'Perempuan');
        await tapText(tester, 'HH/BB/TTTT');
        await tapText(tester, 'OK');
        await tester.tap(find.byType(Checkbox));
        await tester.pump();

        await tester.tap(find.text('Buat Akun').last);
        await tester.pump();
        expect(find.text(passwordRuleMessage), findsOneWidget);
        expect(bodies, isEmpty);
        await tester.pumpAndSettle(const Duration(seconds: 5));

        await fill(tester, {
          'Masukkan kata sandi': 'Password123!',
          'Ketik ulang kata sandi': 'Password123!',
        });
        await submitAndCheck(tester, 'Buat Akun');
      },
      () => MockClient((request) async {
        final location = locations(request);
        if (location != null) {
          return location;
        }
        bodies.add(jsonDecode(request.body) as Map<String, dynamic>);
        return created();
      }),
    );

    expect(bodies, hasLength(1));
    expect(bodies.single['date_of_birth'], '2000-01-01');
    expect(bodies.single, containsPair('country', 'Indonesia'));
    expect(bodies.single, containsPair('city', 'Jakarta Selatan'));
    expect(bodies.single, containsPair('phone_country_code', '+62'));
  });
  test(
    'reads the Google sign-in answer: signed in, or a sign-up to finish',
    () {
      final signedIn = GoogleSignInOutcome.fromResponse(
        jsonEncode({
          'data': {
            'status': 'signed_in',
            'role': 'talent',
            'access_token': 'a',
            'refresh_token': 'r',
            'account_id': 'id',
          },
        }),
        role: 'talent',
      );
      expect(signedIn.login?.role, 'talent');
      expect(signedIn.signup, isNull);

      final signup = GoogleSignInOutcome.fromResponse(
        jsonEncode({
          'data': {
            'status': 'needs_profile',
            'google_signup_token': 'tok',
            'email': 'nara@gmail.com',
            'given_name': 'Nara',
            'family_name': 'Putri',
          },
        }),
        role: 'user',
      ).signup!;
      expect(signup.signupToken, 'tok');
      expect(signup.email, 'nara@gmail.com');
      expect(signup.givenName, 'Nara');
      expect(signup.role, 'user');
    },
  );

  testWidgets('signing up with Google needs no password and signs in', (
    tester,
  ) async {
    final bodies = <Map<String, dynamic>>[];
    await http.runWithClient(
      () async {
        await pumpScreen(
          tester,
          const RegisterScreen(
            google: GoogleSignup(
              signupToken: 'signup-token',
              email: 'nara@gmail.com',
              role: 'user',
              givenName: 'Nara',
              familyName: 'Putri',
            ),
          ),
          routes: {'/home': (_) => const Scaffold(body: Text('Home page'))},
        );
        expect(find.text('Daftar dengan Google'), findsOneWidget);
        expect(find.text('Masukkan kata sandi'), findsNothing);
        expect(find.text('nara@gmail.com'), findsOneWidget);

        await fill(tester, {
          'Pilih nama pengguna': 'nara',
          'Contoh: 08123456789': '08123456789',
          'Masukkan alamat lengkap': 'Jl. Sudirman',
          'Masukkan kode pos': '10220',
        });
        await pickLocation(
          tester,
          countryHint: 'Pilih negara',
          cityHint: 'Pilih kota',
        );
        await tapText(tester, 'Pilih');
        await tapText(tester, 'Perempuan');
        await tapText(tester, 'HH/BB/TTTT');
        await tapText(tester, 'OK');
        await tester.tap(find.byType(Checkbox));
        await tester.pump();
        await tapText(tester, 'Buat Akun');
        await tester.tap(find.text('Lanjut'));
        for (var i = 0; i < 30; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(find.text('Home page'), findsOneWidget);
      },
      () => MockClient((request) async {
        final location = locations(request);
        if (location != null) {
          return location;
        }
        if (request.url.path.endsWith('/register')) {
          bodies.add(jsonDecode(request.body) as Map<String, dynamic>);
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'role': 'user',
                'account_id': 'new',
                'access_token': 'access',
                'refresh_token': 'refresh',
              },
            }),
            201,
          );
        }
        return http.Response('{}', 200);
      }),
    );

    expect(bodies, hasLength(1));
    expect(bodies.single, containsPair('google_signup_token', 'signup-token'));
    expect(bodies.single.containsKey('password'), isFalse);
    expect(bodies.single, containsPair('email', 'nara@gmail.com'));
    expect(bodies.single, containsPair('first_name', 'Nara'));
  });
}
