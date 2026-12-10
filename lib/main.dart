import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/l10n/app_language.dart';

import 'core/services/auth_service.dart';
import 'core/auth/auth_session.dart';
import 'core/services/chat_notification_service.dart';
import 'core/services/incoming_call_service.dart';
import 'core/services/native_call_service.dart';
import 'screens/shared/extension_prompt.dart';
import 'screens/shared/incoming_call_overlay.dart';
import 'screens/shared/telephone_session_screen.dart';
import 'screens/shared/video_session_screen.dart';
import 'screens/talent/talent_tab_shell.dart';
import 'screens/talent/register_talent_screen.dart';
import 'screens/shared/loading_splash.dart';
import 'screens/shared/startup_splash.dart';
import 'screens/user/login_screen.dart';
import 'screens/user/register_screen.dart';
import 'screens/user/profile_screen.dart';
import 'screens/user/chat_screen.dart';
import 'screens/user/settings_screen.dart';
import 'screens/user/topup_screen.dart';
import 'screens/user/transaction_history_screen.dart';
import 'screens/user/user_tab_shell.dart';

class _NoAnimationPageTransitionsBuilder extends PageTransitionsBuilder {
  const _NoAnimationPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return child;
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // The Kongja logo stays on screen while the app starts up.
  runApp(const StartupSplashApp());
  await AuthSession.instance.restore();
  await appLanguage.load();
  await ChatNotificationService.instance.initialize();
  IncomingCallService.instance.initialize();
  ExtensionPrompt.initialize();
  NativeCallService.onAnswered = _openAnsweredCall;
  AuthSession.instance.onSessionExpired = _backToLogin;
  await NativeCallService.initialize();
  runApp(MyApp(initialRoute: AuthSession.instance.launchRoute));
}

/// The saved login was refused by the server: sign in again.
void _backToLogin() {
  final navigator = MyApp.navigatorKey.currentState;
  if (navigator == null) {
    return;
  }
  navigator.pushNamedAndRemoveUntil('/login', (route) => false);
  final context = MyApp.navigatorKey.currentContext;
  if (context != null) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(
          tr(
            'Your session has ended. Please sign in again.',
            'Sesi masuk berakhir. Silakan masuk lagi.',
          ),
        ),
      ),
    );
  }
}

/// A call answered on the phone's own incoming call screen.
void _openAnsweredCall(
  String roomId, {
  required bool isVideo,
  String peerName = '',
  String peerAvatar = '',
}) {
  IncomingCallService.instance.dismiss();
  final navigator = MyApp.navigatorKey.currentState;
  if (navigator == null) {
    // The app was just started by the answer: wait for the first screen.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _openAnsweredCall(
        roomId,
        isVideo: isVideo,
        peerName: peerName,
        peerAvatar: peerAvatar,
      ),
    );
    return;
  }
  navigator.pushNamed(
    isVideo ? '/incoming-video-session' : '/incoming-phone-session',
    arguments: {
      'roomId': roomId,
      'peerName': peerName,
      'peerAvatar': peerAvatar,
    },
  );
}

class MyApp extends StatelessWidget {
  const MyApp({super.key, required this.initialRoute});

  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>();

  final String initialRoute;

  static final Map<String, WidgetBuilder> _routeBuilders = {
    '/login': (context) => const LoginScreen(),
    '/register': (context) => RegisterScreen(
      google: ModalRoute.of(context)?.settings.arguments as GoogleSignup?,
    ),
    '/home': (context) => const UserTabShell(initialRoute: '/home'),
    '/profile': (context) => const ProfileScreen(),
    '/chat': (context) => const ChatScreen(),
    '/messages': (context) => const UserTabShell(initialRoute: '/messages'),
    '/settings': (context) => const SettingsScreen(),
    '/favorites': (context) => const UserTabShell(initialRoute: '/favorites'),
    '/topup': (context) => const TopUpScreen(),
    '/transactions': (context) => const TransactionHistoryScreen(),
    '/user-profile': (context) =>
        const UserTabShell(initialRoute: '/user-profile'),
    '/talent-home': (context) =>
        const TalentTabShell(initialRoute: '/talent-home'),
    '/talent-profile': (context) =>
        const TalentTabShell(initialRoute: '/talent-profile'),
    '/talent-messages': (context) =>
        const TalentTabShell(initialRoute: '/talent-messages'),
    '/talent-settings': (context) =>
        const TalentTabShell(initialRoute: '/talent-settings'),
    '/register-talent': (context) => RegisterTalentScreen(
      google: ModalRoute.of(context)?.settings.arguments as GoogleSignup?,
    ),
  };

  Route<dynamic>? _buildRoute(RouteSettings settings) {
    final builder = _routeBuilders[settings.name];
    if (builder != null) {
      return MaterialPageRoute<dynamic>(settings: settings, builder: builder);
    }

    // Named routes for incoming call sessions (navigated from IncomingCallService).
    if (settings.name == '/incoming-phone-session') {
      final args = settings.arguments as Map<String, dynamic>? ?? {};
      return MaterialPageRoute<dynamic>(
        settings: settings,
        builder: (context) => TelephoneSessionScreen(
          roomId: args['roomId'] as String? ?? '',
          fallbackPeerName: args['peerName'] as String? ?? '',
          fallbackPeerAvatar: args['peerAvatar'] as String? ?? '',
        ),
      );
    }

    if (settings.name == '/incoming-video-session') {
      final args = settings.arguments as Map<String, dynamic>? ?? {};
      return MaterialPageRoute<dynamic>(
        settings: settings,
        builder: (context) => VideoSessionScreen(
          roomId: args['roomId'] as String? ?? '',
          fallbackPeerName: args['peerName'] as String? ?? '',
          fallbackPeerAvatar: args['peerAvatar'] as String? ?? '',
        ),
      );
    }

    return null;
  }

  // This widget is the root of your application.
  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AppLanguage>(
      valueListenable: appLanguage,
      builder: (context, _, _) => _buildApp(),
    );
  }

  Widget _buildApp() {
    return MaterialApp(
      navigatorKey: navigatorKey,
      debugShowCheckedModeBanner: false,
      title: 'Kongja',
      // Null follows the phone; resolveAppLocale maps it to id or en.
      locale: appLanguage.locale,
      supportedLocales: appSupportedLocales,
      localeListResolutionCallback: (phoneLocales, _) =>
          resolveAppLocale(phoneLocales),
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      builder: (context, child) {
        return AppLoadingOverlay(
          child: IncomingCallOverlay(child: child ?? const SizedBox.shrink()),
        );
      },
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF9A654D)),
        scaffoldBackgroundColor: const Color(0xFFF5F1E8),
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.transparent,
          elevation: 0,
          foregroundColor: Colors.black,
        ),
        pageTransitionsTheme: const PageTransitionsTheme(
          builders: {
            TargetPlatform.android: _NoAnimationPageTransitionsBuilder(),
            TargetPlatform.iOS: _NoAnimationPageTransitionsBuilder(),
            TargetPlatform.macOS: _NoAnimationPageTransitionsBuilder(),
            TargetPlatform.windows: _NoAnimationPageTransitionsBuilder(),
            TargetPlatform.linux: _NoAnimationPageTransitionsBuilder(),
          },
        ),
      ),
      initialRoute: initialRoute,
      onGenerateRoute: _buildRoute,
    );
  }
}

// Sisa kode MyHomePage dan _MyHomePageState benar-benar dihapus
// Sisa kode MyHomePage dan _MyHomePageState dihapus karena sudah tidak digunakan
