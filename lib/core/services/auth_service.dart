import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;

import '../auth/auth_session.dart';
import '../config/api_config.dart';
import '../../shared/demo_schedule_store.dart';
import 'api_client.dart';
import 'chat_media_store.dart';
import 'chat_notification_service.dart';
import 'chat_service.dart';
import 'native_call_service.dart';
import 'telephone_livekit_service.dart';
import 'telephone_session_service.dart';
import 'video_livekit_service.dart';
import 'video_session_service.dart';
import 'favorite_service.dart';
import '../l10n/app_language.dart';

class AuthService {
  AuthService._();

  /// Signs out on the server and on this phone.
  ///
  /// The server forgets the refresh token, so the old login cannot be used
  /// again, and this phone stops getting pushes for the account. The phone
  /// is cleared even when the server cannot be reached.
  static Future<void> logoutCurrentSession() async {
    final refreshToken = AuthSession.instance.refreshToken?.trim() ?? '';
    if (refreshToken.isNotEmpty && AuthSession.instance.isAuthenticated) {
      try {
        await ApiClient.postJson(
          '/auth/logout',
          body: {'refresh_token': refreshToken},
          authorized: true,
        ).timeout(const Duration(seconds: 8));
      } catch (_) {
        // Offline: the refresh token simply expires on its own.
      }
    }
    try {
      await ChatNotificationService.instance.revokePushRegistration().timeout(
        const Duration(seconds: 8),
      );
    } catch (_) {}

    ChatService.realtime.disconnect();
    TelephoneSessionService.realtime.disconnect();
    VideoSessionService.realtime.disconnect();
    await Future.wait([
      TelephoneLiveKitService.instance.disconnect(),
      VideoLiveKitService.instance.disconnect(),
      NativeCallService.endAll(),
    ]).catchError((Object _) => const <void>[]);

    // Wait until the tokens are gone from the phone's encrypted storage, so
    // closing the app right after signing out never signs back in.
    await AuthSession.instance.clear();
    ChatMediaStore.clear();
    FavoriteService.clear();
    demoScheduleStore.clear();
  }

  static Future<RegisterResult> registerUser(
    Map<String, dynamic> payload,
  ) async {
    final response = await ApiClient.postJson(
      '/register',
      body: payload,
      authorized: false,
    );

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return _finishRegistration(response);
    }

    throw AuthServiceException(
      _extractMessage(
        response,
        fallbackPrefix: tr('Registration failed', 'Pendaftaran gagal'),
      ),
    );
  }

  static Future<RegisterResult> registerTalent({
    required Map<String, String> fields,
    String? identityDocumentPath,
    String? selfieVerificationPath,
  }) async {
    final request = http.MultipartRequest(
      'POST',
      ApiConfig.uri('/talent/register'),
    );
    request.headers['Accept'] = 'application/json';
    request.fields.addAll(fields);
    final files = {
      'identity_document': identityDocumentPath,
      'selfie_verification': selfieVerificationPath,
    };
    for (final entry in files.entries) {
      final path = entry.value;
      if (path != null && path.isNotEmpty) {
        request.files.add(await http.MultipartFile.fromPath(entry.key, path));
      }
    }

    final streamedResponse = await request.send();
    final response = await http.Response.fromStream(streamedResponse);
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return _finishRegistration(response);
    }

    throw AuthServiceException(
      _extractMessage(
        response,
        fallbackPrefix: tr(
          'Talent registration failed',
          'Pendaftaran talent gagal',
        ),
      ),
    );
  }

  static Future<LoginResult> loginUser({
    required String identifier,
    required String password,
  }) async {
    final response = await ApiClient.postJson(
      '/login',
      body: {'identifier': identifier, 'password': password},
      authorized: false,
    );

    if (response.statusCode >= 200 && response.statusCode < 300) {
      final result = _parseLoginResult(response);
      // Agency and admin accounts work in their web portals, never here:
      // no session is kept for them on the phone.
      if (!mobileRoles.contains(result.role.toLowerCase())) {
        throw AuthServiceException(
          tr(
            'Agency and admin accounts can only sign in through the Kongja web portal.',
            'Akun agensi dan admin hanya bisa masuk lewat portal web Kongja.',
          ),
        );
      }
      await _startSession(result);
      return result;
    }

    throw AuthServiceException(
      _extractMessage(
        response,
        fallbackPrefix: tr('Login failed', 'Masuk gagal'),
      ),
    );
  }

  /// Emails a 6-digit reset code. The server answers the same whether or
  /// not the email is registered.
  static Future<void> requestPasswordReset(String email) async {
    final response = await ApiClient.postJson(
      '/auth/request-password-reset',
      body: {'email': email.trim()},
      authorized: false,
    );
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return;
    }
    throw AuthServiceException(
      _extractMessage(
        response,
        fallbackPrefix: tr('Could not send the code', 'Kode gagal dikirim'),
      ),
    );
  }

  /// Sets a new password with the code from the email.
  static Future<void> resetPassword({
    required String email,
    required String code,
    required String password,
    required String confirmPassword,
  }) async {
    final response = await ApiClient.postJson(
      '/auth/reset-password',
      body: {
        'email': email.trim(),
        'code': code.trim(),
        'password': password,
        'confirm_password': confirmPassword,
      },
      authorized: false,
    );
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return;
    }
    throw AuthServiceException(
      _extractMessage(
        response,
        fallbackPrefix: tr(
          'Could not reset the password',
          'Kata sandi gagal diatur ulang',
        ),
      ),
    );
  }

  /// The roles the mobile app signs in.
  static const mobileRoles = {'user', 'talent'};

  static Future<void> _startSession(LoginResult result) async {
    ChatService.realtime.disconnect();
    AuthSession.instance.saveLogin(result);
    demoScheduleStore.clear();
    await ChatNotificationService.instance.refreshPushRegistration();
  }

  static bool _googleReady = false;

  /// "Sign in with Google" for the user or talent tab of the login screen.
  ///
  /// Returns the login when the Google account already has a Kongja
  /// account (or one with the same verified email). Otherwise returns a
  /// [GoogleSignup] to finish on the register screen of that [role].
  /// Null when the person closed the Google window.
  static Future<GoogleSignInOutcome?> signInWithGoogle({
    required String role,
  }) async {
    if (ApiConfig.googleServerClientId.isEmpty) {
      throw AuthServiceException(
        tr(
          'Google sign-in is not enabled in this app.',
          'Masuk Google belum diaktifkan di aplikasi ini.',
        ),
      );
    }
    final google = GoogleSignIn.instance;
    if (!_googleReady) {
      await google.initialize(serverClientId: ApiConfig.googleServerClientId);
      _googleReady = true;
    }

    final GoogleSignInAccount account;
    try {
      // Always let the person pick the account.
      await google.signOut();
      account = await google.authenticate();
    } on GoogleSignInException catch (error) {
      if (error.code == GoogleSignInExceptionCode.canceled ||
          error.code == GoogleSignInExceptionCode.interrupted) {
        return null;
      }
      throw AuthServiceException(
        tr(
          'Google sign-in failed (${error.code.name}). ${error.description ?? ''}',
          'Masuk Google gagal (${error.code.name}). '
              '${error.description ?? ''}',
        ).trim(),
      );
    }

    final idToken = account.authentication.idToken;
    if (idToken == null || idToken.isEmpty) {
      throw AuthServiceException(
        tr(
          'Google did not return a sign-in token. Please try again.',
          'Google tidak memberikan token masuk. Coba lagi.',
        ),
      );
    }

    final response = await ApiClient.postJson(
      '/auth/google',
      body: {'id_token': idToken, 'role': role},
      authorized: false,
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw AuthServiceException(
        _extractMessage(
          response,
          fallbackPrefix: tr('Google sign-in failed', 'Masuk Google gagal'),
        ),
      );
    }
    final outcome = GoogleSignInOutcome.fromResponse(response.body, role: role);
    final login = outcome.login;
    if (login != null) {
      await _startSession(login);
    }
    return outcome;
  }

  /// A registration that signed in at once (e.g. with Google) starts the
  /// session; a normal one waits for the email to be verified.
  static Future<RegisterResult> _finishRegistration(
    http.Response response,
  ) async {
    final result = RegisterResult.fromResponse(response);
    final login = result.login;
    if (login != null) {
      await _startSession(login);
    }
    return result;
  }

  static LoginResult _parseLoginResult(http.Response response) =>
      parseLoginBody(response.body) ??
      (throw AuthServiceException(
        tr(
          'Signed in, but the server response has no role.',
          'Masuk berhasil tetapi peran tidak ditemukan di respons server.',
        ),
      ));

  /// The login in a server answer, or null when it has none.
  static LoginResult? parseLoginBody(String body) {
    try {
      final decoded = jsonDecode(body);
      final data = decoded is Map<String, dynamic> ? decoded['data'] : null;
      if (data is! Map<String, dynamic>) {
        return null;
      }
      final role = data['role'];
      final accessToken = data['access_token'];
      if (role is! String || role.trim().isEmpty || accessToken is! String) {
        return null;
      }
      return LoginResult(
        role: role,
        accessToken: accessToken,
        refreshToken: data['refresh_token'] as String?,
        accountId: data['account_id'] as String?,
        routeTargetDefault: data['route_target_default'] as String?,
      );
    } on FormatException {
      return null;
    }
  }

  /// A deactivated account, told only after the right password: why, and
  /// until when (or that it is permanent).
  @visibleForTesting
  static String deactivationMessage(Map<String, dynamic> body) {
    final reason = body['reason']?.toString().trim() ?? '';
    final until = DateTime.tryParse(body['until']?.toString() ?? '')?.toLocal();
    String two(int value) => value.toString().padLeft(2, '0');
    final lines = [
      until == null
          ? tr(
              'Your account has been deactivated permanently.',
              'Akun kamu dinonaktifkan permanen.',
            )
          : tr(
              'Your account has been deactivated temporarily.',
              'Akun kamu dinonaktifkan sementara.',
            ),
      if (reason.isNotEmpty) tr('Reason: $reason', 'Alasan: $reason'),
      if (until != null)
        tr(
          'Active again on ${two(until.day)}/${two(until.month)}/${until.year} ${two(until.hour)}:${two(until.minute)}',
          'Aktif kembali pada ${two(until.day)}/${two(until.month)}/${until.year} ${two(until.hour)}:${two(until.minute)}',
        ),
    ];
    return lines.join('\n');
  }

  static String _extractMessage(
    http.Response response, {
    required String fallbackPrefix,
  }) {
    if (response.body.isEmpty) {
      return tr(
        '$fallbackPrefix. The server returned status ${response.statusCode}.',
        '$fallbackPrefix. Server mengembalikan status ${response.statusCode}.',
      );
    }

    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) {
        if (decoded['code'] == 'account_deactivated') {
          return deactivationMessage(decoded);
        }
        final message = decoded['message'] ?? decoded['error'];
        if (message is String && message.trim().isNotEmpty) {
          return message;
        }
        if (message is List && message.isNotEmpty) {
          return message.join('\n');
        }

        final errors = decoded['errors'];
        if (errors is List && errors.isNotEmpty) {
          return errors.join('\n');
        }
        if (errors is Map<String, dynamic> && errors.isNotEmpty) {
          return errors.entries
              .map((entry) => '${entry.key}: ${entry.value}')
              .join('\n');
        }
      }
    } catch (_) {
      return response.body;
    }

    return tr(
      '$fallbackPrefix. The server returned status ${response.statusCode}.',
      '$fallbackPrefix. Server mengembalikan status ${response.statusCode}.',
    );
  }
}

class AuthServiceException implements Exception {
  const AuthServiceException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The server refused because the user's free coins do not cover the price
/// (code NOT_ENOUGH_COINS). Screens catch it to offer a top up.
class NotEnoughCoinsException extends AuthServiceException {
  NotEnoughCoinsException()
    : super(
        tr(
          'Not enough coins. Top up your coins to continue.',
          'Koin tidak cukup. Isi ulang koin untuk melanjutkan.',
        ),
      );
}

/// Throws [NotEnoughCoinsException] when [body] is the server's
/// not-enough-coins answer; does nothing otherwise.
void throwIfNotEnoughCoins(String body) {
  if (!body.contains('NOT_ENOUGH_COINS')) {
    return;
  }
  try {
    final decoded = jsonDecode(body);
    if (decoded is Map && decoded['code'] == 'NOT_ENOUGH_COINS') {
      throw NotEnoughCoinsException();
    }
  } on FormatException {
    return;
  }
}

class LoginResult {
  const LoginResult({
    required this.role,
    this.accessToken,
    this.refreshToken,
    this.accountId,
    this.routeTargetDefault,
  });

  final String role;
  final String? accessToken;
  final String? refreshToken;
  final String? accountId;
  final String? routeTargetDefault;
}

/// Who a Google sign-up is for, to finish on a register screen.
class GoogleSignup {
  const GoogleSignup({
    required this.signupToken,
    required this.email,
    required this.role,
    this.givenName = '',
    this.familyName = '',
    this.name = '',
    this.avatarUrl = '',
  });

  final String signupToken;
  final String email;

  /// 'user' or 'talent': which register screen finishes it.
  final String role;
  final String givenName;
  final String familyName;
  final String name;
  final String avatarUrl;
}

/// The answer of `POST /auth/google`: signed in, or a sign-up to finish.
class GoogleSignInOutcome {
  const GoogleSignInOutcome({this.login, this.signup});

  final LoginResult? login;
  final GoogleSignup? signup;

  static GoogleSignInOutcome fromResponse(String body, {required String role}) {
    final login = AuthService.parseLoginBody(body);
    if (login != null) {
      return GoogleSignInOutcome(login: login);
    }
    Object? data;
    try {
      final decoded = jsonDecode(body);
      data = decoded is Map ? decoded['data'] : null;
    } on FormatException {
      data = null;
    }
    if (data is Map && data['status'] == 'needs_profile') {
      String text(String key) => data is Map ? '${data[key] ?? ''}'.trim() : '';
      return GoogleSignInOutcome(
        signup: GoogleSignup(
          signupToken: text('google_signup_token'),
          email: text('email'),
          role: role,
          givenName: text('given_name'),
          familyName: text('family_name'),
          name: text('name'),
          avatarUrl: text('avatar_url'),
        ),
      );
    }
    throw AuthServiceException(
      tr(
        'The server\'s Google sign-in response could not be read.',
        'Respons masuk Google dari server tidak bisa dibaca.',
      ),
    );
  }
}

class RegisterResult {
  const RegisterResult({
    required this.verificationRequired,
    required this.verificationEmailSent,
    this.login,
  });

  /// Set when the account was signed in at once (signed up with Google).
  final LoginResult? login;

  /// The account exists once the server answers with success, so an unreadable
  /// body must not turn that into a failed registration.
  factory RegisterResult.fromResponse(http.Response response) {
    Object? data;
    try {
      final decoded = jsonDecode(response.body);
      data = decoded is Map<String, dynamic> ? decoded['data'] : null;
    } catch (_) {
      data = null;
    }
    final values = data is Map<String, dynamic> ? data : const {};
    return RegisterResult(
      verificationRequired: values['verification_required'] == true,
      verificationEmailSent: values['verification_email_sent'] != false,
      login: AuthService.parseLoginBody(response.body),
    );
  }

  final bool verificationRequired;
  final bool verificationEmailSent;

  String get title {
    if (!verificationRequired) {
      return tr('Registration Successful', 'Pendaftaran Berhasil');
    }
    return verificationEmailSent
        ? tr('Verification Email Sent', 'Verifikasi Email Dikirim')
        : tr('Account Created', 'Akun Sudah Dibuat');
  }

  String get message {
    if (!verificationRequired) {
      return tr(
        'Your account has been created. Please sign in.',
        'Akun Anda sudah dibuat. Silakan masuk.',
      );
    }
    return verificationEmailSent
        ? tr(
            'A verification link has been sent to your email. Please verify it first to activate your account.',
            'Verifikasi sudah dikirim ke email Anda. Mohon verifikasi terlebih dahulu agar akun bisa aktif.',
          )
        : tr(
            'Your account has been created, but the verification email could not be sent. Do not register again. Contact the admin to resend the email.',
            'Akun Anda sudah dibuat, tetapi email verifikasi gagal dikirim. Jangan mendaftar ulang. Hubungi admin untuk mengirim ulang email.',
          );
  }
}
