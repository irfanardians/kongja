// Flutter translation of cocoa/src/app/pages/Login.tsx
//
// Semua input (email, password, tipe login) harus terhubung ke backend.
// Gunakan Provider/Bloc untuk state management dan koneksi API.
//
// Contoh endpoint:
// - POST /login { email, password, type }
//
// Untuk pengembangan backend, pastikan response mengembalikan token/user info.

import 'package:flutter/material.dart';

import '../../core/services/auth_service.dart';
import '../shared/loading_splash.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final TextEditingController _identifierController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();

  String loginType = 'user';
  bool showPassword = false;
  String identifier = '';
  String password = '';

  @override
  void initState() {
    super.initState();
    _bindController(_identifierController, (value) => identifier = value);
    _bindController(_passwordController, (value) => password = value);
  }

  void _bindController(
    TextEditingController controller,
    ValueChanged<String> assign,
  ) {
    assign(controller.text);
    controller.addListener(() {
      assign(controller.text);
    });
  }

  @override
  void dispose() {
    _identifierController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> handleLogin() async {
    final validationMessage = _validateForm();
    if (validationMessage != null) {
      _showSnackBar(validationMessage);
      return;
    }

    try {
      final result = await AppLoadingOverlay.of(context).run<LoginResult>(
        () => AuthService.loginUser(
          identifier: identifier.trim(),
          password: password,
        ),
        message: 'Memproses login...',
      );

      if (!mounted) {
        return;
      }

      final normalizedRole = result.role.toLowerCase();

      if (normalizedRole == 'user') {
        Navigator.pushNamedAndRemoveUntil(context, '/home', (route) => false);
      } else if (normalizedRole == 'talent') {
        Navigator.pushNamedAndRemoveUntil(
          context,
          '/talent-home',
          (route) => false,
        );
      } else {
        await _showLoginResultDialog(
          title: 'Login Gagal',
          message:
              'Role "$normalizedRole" dari backend belum didukung di aplikasi.',
        );
      }
    } on AuthServiceException catch (error) {
      if (!mounted) {
        return;
      }
      await _showLoginResultDialog(
        title: 'Login Gagal',
        message: error.message,
      );
    } catch (_) {
      if (!mounted) {
        return;
      }
      await _showLoginResultDialog(
        title: 'Login Gagal',
        message: 'Terjadi kesalahan saat login. Coba lagi.',
      );
    }
  }

  /// "Google" on the user or talent tab: signs in, or opens that tab's
  /// register screen to finish a new account.
  Future<void> handleGoogleLogin() async {
    final role = loginType == 'talent' ? 'talent' : 'user';
    try {
      final outcome = await AppLoadingOverlay.of(context)
          .run<GoogleSignInOutcome?>(
            () => AuthService.signInWithGoogle(role: role),
            message: 'Masuk dengan Google...',
          );
      if (!mounted || outcome == null) {
        return;
      }
      final login = outcome.login;
      if (login != null) {
        _openHome(login.role);
        return;
      }
      final signup = outcome.signup;
      if (signup != null) {
        _showSnackBar(
          'Akun Google belum terdaftar. Lengkapi data untuk membuat akun '
          '${role == 'talent' ? 'talent' : 'user'}.',
        );
        Navigator.pushNamed(
          context,
          role == 'talent' ? '/register-talent' : '/register',
          arguments: signup,
        );
      }
    } on AuthServiceException catch (error) {
      if (mounted) {
        await _showLoginResultDialog(
          title: 'Login Google Gagal',
          message: error.message,
        );
      }
    } catch (error) {
      if (mounted) {
        await _showLoginResultDialog(
          title: 'Login Google Gagal',
          message: 'Terjadi kesalahan saat login dengan Google. Coba lagi.',
        );
      }
    }
  }

  void _openHome(String role) {
    final normalizedRole = role.toLowerCase();
    if (normalizedRole == 'talent') {
      Navigator.pushNamedAndRemoveUntil(
        context,
        '/talent-home',
        (route) => false,
      );
    } else {
      Navigator.pushNamedAndRemoveUntil(context, '/home', (route) => false);
    }
  }

  String? _validateForm() {
    if (identifier.trim().isEmpty || password.isEmpty) {
      return 'Username dan password wajib diisi.';
    }

    return null;
  }

  void _showSnackBar(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _showLoginResultDialog({
    required String title,
    required String message,
  }) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('OK'),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFFFF8E1), Color(0xFFFFF3E0), Color(0xFFFFECB3)],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 28, 16, 24),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  // Logo/Header
                  Container(
                    width: 80,
                    height: 80,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [
                          Color(0xFF92400E),
                          Color(0xFFF59E42),
                        ], // amber-700 to amber-600
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(24),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.1),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: const Center(
                      child: Text('💬', style: TextStyle(fontSize: 36)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Attention',
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF1F2937),
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Connect with people who care',
                    style: TextStyle(color: Color(0xFF4B5563)),
                  ),
                  const SizedBox(height: 24),

                  // Login Card
                  Container(
                    width: 400,
                    constraints: const BoxConstraints(maxWidth: 400),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(28),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.08),
                          blurRadius: 24,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: Column(
                      children: [
                        // Type Selector
                        Container(
                          decoration: const BoxDecoration(
                            color: Color(0xFFF3F4F6), // gray-100
                            borderRadius: BorderRadius.vertical(
                              top: Radius.circular(28),
                            ),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: TextButton(
                                  onPressed: () =>
                                      setState(() => loginType = 'user'),
                                  style: TextButton.styleFrom(
                                    backgroundColor: loginType == 'user'
                                        ? Colors.white
                                        : Colors.transparent,
                                    foregroundColor: loginType == 'user'
                                        ? Color(0xFF92400E)
                                        : Color(0xFF6B7280),
                                    shape: const RoundedRectangleBorder(
                                      borderRadius: BorderRadius.zero,
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 18,
                                    ),
                                    textStyle: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                    elevation: loginType == 'user' ? 2 : 0,
                                  ),
                                  child: const Text('Login as User'),
                                ),
                              ),
                              Expanded(
                                child: TextButton(
                                  onPressed: () =>
                                      setState(() => loginType = 'talent'),
                                  style: TextButton.styleFrom(
                                    backgroundColor: loginType == 'talent'
                                        ? Colors.white
                                        : Colors.transparent,
                                    foregroundColor: loginType == 'talent'
                                        ? Color(0xFF92400E)
                                        : Color(0xFF6B7280),
                                    shape: const RoundedRectangleBorder(
                                      borderRadius: BorderRadius.zero,
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 18,
                                    ),
                                    textStyle: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                    elevation: loginType == 'talent' ? 2 : 0,
                                  ),
                                  child: const Text('Login as Talent'),
                                ),
                              ),
                            ],
                          ),
                        ),

                        Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Welcome Back!',
                                style: TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF1F2937),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                loginType == 'user'
                                    ? 'Sign in to find someone to talk with'
                                    : 'Sign in to start connecting with users',
                                style: const TextStyle(
                                  color: Color(0xFF6B7280),
                                  fontSize: 14,
                                ),
                              ),
                              const SizedBox(height: 24),

                              // Identifier Input
                              const Text(
                                'Username',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500,
                                  color: Color(0xFF374151),
                                ),
                              ),
                              const SizedBox(height: 6),
                              TextField(
                                controller: _identifierController,
                                decoration: InputDecoration(
                                  prefixIcon: Icon(
                                    Icons.person_outline,
                                    color: Color(0xFF9CA3AF),
                                  ),
                                  hintText: 'Enter your username',
                                  filled: true,
                                  fillColor: Color(0xFFF9FAFB),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(16),
                                    borderSide: BorderSide(
                                      color: Color(0xFFE5E7EB),
                                    ),
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(16),
                                    borderSide: BorderSide(
                                      color: Color(0xFFE5E7EB),
                                    ),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(16),
                                    borderSide: BorderSide(
                                      color: Color(0xFFF59E42),
                                    ),
                                  ),
                                  contentPadding: const EdgeInsets.symmetric(
                                    vertical: 16,
                                    horizontal: 16,
                                  ),
                                ),
                                onChanged: (_) => setState(() {}),
                              ),
                              const SizedBox(height: 18),

                              // Password Input
                              const Text(
                                'Password',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500,
                                  color: Color(0xFF374151),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Stack(
                                alignment: Alignment.centerRight,
                                children: [
                                  TextField(
                                    controller: _passwordController,
                                    obscureText: !showPassword,
                                    decoration: InputDecoration(
                                      prefixIcon: Icon(
                                        Icons.lock_outline,
                                        color: Color(0xFF9CA3AF),
                                      ),
                                      hintText: 'Enter your password',
                                      filled: true,
                                      fillColor: Color(0xFFF9FAFB),
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(16),
                                        borderSide: BorderSide(
                                          color: Color(0xFFE5E7EB),
                                        ),
                                      ),
                                      enabledBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(16),
                                        borderSide: BorderSide(
                                          color: Color(0xFFE5E7EB),
                                        ),
                                      ),
                                      focusedBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(16),
                                        borderSide: BorderSide(
                                          color: Color(0xFFF59E42),
                                        ),
                                      ),
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                            vertical: 16,
                                            horizontal: 16,
                                          ),
                                    ),
                                    onChanged: (_) => setState(() {}),
                                  ),
                                  IconButton(
                                    icon: Icon(
                                      showPassword
                                          ? Icons.visibility_off
                                          : Icons.visibility,
                                      color: const Color(0xFF9CA3AF),
                                    ),
                                    onPressed: () => setState(
                                      () => showPassword = !showPassword,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 18),

                              // Forgot Password. The login is always kept on
                              // the phone until signing out, like other apps.
                              Align(
                                alignment: Alignment.centerRight,
                                child: TextButton(
                                  onPressed: () {},
                                  style: TextButton.styleFrom(
                                    foregroundColor: Color(0xFF92400E),
                                    textStyle: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                  child: const Text('Forgot Password?'),
                                ),
                              ),
                              const SizedBox(height: 18),

                              // Login Button
                              SizedBox(
                                width: double.infinity,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: const LinearGradient(
                                      colors: [
                                        Color(0xFF92400E),
                                        Color(0xFFF59E42),
                                      ],
                                      begin: Alignment.centerLeft,
                                      end: Alignment.centerRight,
                                    ),
                                    borderRadius: BorderRadius.circular(16),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withValues(
                                          alpha: 0.15,
                                        ),
                                        blurRadius: 8,
                                        offset: const Offset(0, 4),
                                      ),
                                    ],
                                  ),
                                  child: ElevatedButton(
                                    onPressed: handleLogin,
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: Colors.transparent,
                                      shadowColor: Colors.transparent,
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 16,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(16),
                                      ),
                                      elevation: 0,
                                    ),
                                    child: const Text(
                                      'Sign In',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w600,
                                        fontSize: 16,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ),
                              ),

                              // Divider
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 18,
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Divider(
                                        color: Color(0xFFE5E7EB),
                                        thickness: 1,
                                      ),
                                    ),
                                    const Padding(
                                      padding: EdgeInsets.symmetric(
                                        horizontal: 8,
                                      ),
                                      child: Text(
                                        'Or continue with',
                                        style: TextStyle(
                                          color: Color(0xFF6B7280),
                                          fontSize: 13,
                                        ),
                                      ),
                                    ),
                                    Expanded(
                                      child: Divider(
                                        color: Color(0xFFE5E7EB),
                                        thickness: 1,
                                      ),
                                    ),
                                  ],
                                ),
                              ),

                              // Social Login
                              Row(
                                children: [
                                  Expanded(
                                    child: OutlinedButton.icon(
                                      onPressed: handleGoogleLogin,
                                      icon: Image.network(
                                        'https://upload.wikimedia.org/wikipedia/commons/4/4a/Logo_2013_Google.png',
                                        width: 20,
                                        height: 20,
                                        errorBuilder: (_, _, _) => const Text(
                                          'G',
                                          style: TextStyle(
                                            fontWeight: FontWeight.w800,
                                            color: Color(0xFF4285F4),
                                          ),
                                        ),
                                      ),
                                      label: const Text('Google'),
                                      style: OutlinedButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 12,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: OutlinedButton.icon(
                                      onPressed: () => _showSnackBar(
                                        'Login Facebook segera hadir.',
                                      ),
                                      icon: Icon(
                                        Icons.facebook,
                                        color: Color(0xFF1877F2),
                                      ),
                                      label: const Text('Facebook'),
                                      style: OutlinedButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 12,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),

                              const SizedBox(height: 18),

                              // Sign Up Link
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Text(
                                    "Don't have an account? ",
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: Color(0xFF6B7280),
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: () {
                                      Navigator.pushNamed(context, '/register');
                                    },
                                    style: TextButton.styleFrom(
                                      foregroundColor: Color(0xFF92400E),
                                      textStyle: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    child: const Text('Sign Up'),
                                  ),
                                ],
                              ),

                              // Talent Sign Up Link
                              if (loginType == 'talent')
                                Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      const Text(
                                        'Want to become a talent? ',
                                        style: TextStyle(
                                          fontSize: 13,
                                          color: Color(0xFF6B7280),
                                        ),
                                      ),
                                      TextButton(
                                        onPressed: () {
                                          Navigator.pushNamed(
                                            context,
                                            '/register-talent',
                                          );
                                        },
                                        style: TextButton.styleFrom(
                                          foregroundColor: Color(0xFF7C3AED),
                                          textStyle: const TextStyle(
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        child: const Text('Join as Talent'),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Additional Info
                  const SizedBox(height: 24),
                  const Text.rich(
                    TextSpan(
                      text: 'By continuing, you agree to our ',
                      style: TextStyle(fontSize: 11, color: Color(0xFF6B7280)),
                      children: [
                        TextSpan(
                          text: 'Terms of Service',
                          style: TextStyle(
                            color: Color(0xFF92400E),
                            decoration: TextDecoration.underline,
                          ),
                        ),
                        TextSpan(text: ' and '),
                        TextSpan(
                          text: 'Privacy Policy',
                          style: TextStyle(
                            color: Color(0xFF92400E),
                            decoration: TextDecoration.underline,
                          ),
                        ),
                      ],
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
