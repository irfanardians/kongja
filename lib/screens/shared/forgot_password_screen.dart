import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/l10n/app_language.dart';
import '../../core/services/auth_service.dart';
import '../../core/utils/register_rules.dart';
import 'loading_splash.dart';

/// "Forgot password": the email gets a 6-digit code, then the code and a
/// new password are typed here. Works for users and talents.
class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key});

  /// Seconds before another code can be asked for.
  static const resendSeconds = 60;

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  static const _brown = Color(0xFF92400E);
  static const _orange = Color(0xFFF59E42);

  final _email = TextEditingController();
  final _code = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();

  bool _codeSent = false;
  bool _showPassword = false;
  int _resendLeft = 0;
  Timer? _resendTimer;

  @override
  void dispose() {
    _resendTimer?.cancel();
    _email.dispose();
    _code.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  bool get _emailLooksValid =>
      RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(_email.text.trim());

  void _snack(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _startResendCountdown() {
    _resendTimer?.cancel();
    setState(() => _resendLeft = ForgotPasswordScreen.resendSeconds);
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() => _resendLeft--);
      if (_resendLeft <= 0) {
        timer.cancel();
      }
    });
  }

  Future<void> _sendCode() async {
    FocusScope.of(context).unfocus();
    if (!_emailLooksValid) {
      _snack(tr('Enter a valid email.', 'Masukkan email yang valid.'));
      return;
    }
    try {
      await AppLoadingOverlay.of(context).run<void>(
        () => AuthService.requestPasswordReset(_email.text),
        message: tr('Sending code...', 'Mengirim kode...'),
      );
      if (!mounted) return;
      setState(() => _codeSent = true);
      _startResendCountdown();
      _snack(
        tr(
          'If the email is registered, a 6-digit code has been sent. Check your inbox and spam folder.',
          'Jika email terdaftar, kode 6 digit sudah dikirim. Cek kotak masuk dan folder spam.',
        ),
      );
    } on AuthServiceException catch (error) {
      if (mounted) _snack(error.message);
    } catch (_) {
      if (mounted) {
        _snack(
          tr(
            'The code could not be sent. Check your connection.',
            'Kode gagal dikirim. Periksa koneksi internet.',
          ),
        );
      }
    }
  }

  Future<void> _resetPassword() async {
    FocusScope.of(context).unfocus();
    final code = _code.text.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      _snack(tr('Enter the 6-digit code.', 'Masukkan kode 6 digit.'));
      return;
    }
    if (!isStrongPassword(_password.text)) {
      _snack(passwordRuleMessage);
      return;
    }
    if (_password.text != _confirm.text) {
      _snack(
        tr(
          'The password confirmation does not match.',
          'Konfirmasi kata sandi tidak cocok.',
        ),
      );
      return;
    }
    try {
      await AppLoadingOverlay.of(context).run<void>(
        () => AuthService.resetPassword(
          email: _email.text,
          code: code,
          password: _password.text,
          confirmPassword: _confirm.text,
        ),
        message: tr('Saving...', 'Menyimpan...'),
      );
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(tr('Password changed', 'Kata sandi diubah')),
          content: Text(
            tr(
              'Your password has been changed. Sign in with the new password.',
              'Kata sandi berhasil diubah. Silakan masuk dengan kata sandi baru.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(tr('Sign in', 'Masuk')),
            ),
          ],
        ),
      );
      if (mounted) Navigator.of(context).pop();
    } on AuthServiceException catch (error) {
      if (mounted) _snack(error.message);
    } catch (_) {
      if (mounted) {
        _snack(
          tr(
            'The password could not be changed. Check your connection.',
            'Kata sandi gagal diubah. Periksa koneksi internet.',
          ),
        );
      }
    }
  }

  InputDecoration _decoration(String hint, IconData icon, {Widget? suffix}) {
    OutlineInputBorder border(Color color) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: BorderSide(color: color),
    );
    return InputDecoration(
      prefixIcon: Icon(icon, color: const Color(0xFF9CA3AF)),
      suffixIcon: suffix,
      hintText: hint,
      filled: true,
      fillColor: const Color(0xFFF9FAFB),
      border: border(const Color(0xFFE5E7EB)),
      enabledBorder: border(const Color(0xFFE5E7EB)),
      focusedBorder: border(_orange),
      contentPadding: const EdgeInsets.symmetric(vertical: 16, horizontal: 16),
    );
  }

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 6, top: 16),
    child: Text(
      text,
      style: const TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w500,
        color: Color(0xFF374151),
      ),
    ),
  );

  Widget _primaryButton(String text, VoidCallback onPressed, Key key) =>
      SizedBox(
        width: double.infinity,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: [_brown, _orange]),
            borderRadius: BorderRadius.circular(16),
          ),
          child: ElevatedButton(
            key: key,
            onPressed: onPressed,
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.transparent,
              shadowColor: Colors.transparent,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 16),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            child: Text(
              text,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final visibility = IconButton(
      icon: Icon(
        _showPassword ? Icons.visibility_off : Icons.visibility,
        color: const Color(0xFF9CA3AF),
      ),
      onPressed: () => setState(() => _showPassword = !_showPassword),
    );

    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFFFFF8E1),
        foregroundColor: const Color(0xFF1F2937),
        elevation: 0,
        title: Text(tr('Forgot Password', 'Lupa Kata Sandi')),
      ),
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFFFF8E1), Color(0xFFFFF3E0), Color(0xFFFFECB3)],
          ),
        ),
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
            children: [
              Text(
                _codeSent
                    ? tr(
                        'Enter the 6-digit code sent to ${_email.text.trim()} and choose a new password.',
                        'Masukkan kode 6 digit yang dikirim ke ${_email.text.trim()}, lalu buat kata sandi baru.',
                      )
                    : tr(
                        'Enter the email of your account. We will send a 6-digit code to reset your password.',
                        'Masukkan email akun kamu. Kami akan mengirim kode 6 digit untuk mengatur ulang kata sandi.',
                      ),
                style: const TextStyle(color: Color(0xFF4B5563), height: 1.4),
              ),
              _label('Email'),
              TextField(
                key: const Key('forgot-email'),
                controller: _email,
                enabled: !_codeSent,
                keyboardType: TextInputType.emailAddress,
                autocorrect: false,
                decoration: _decoration(
                  tr('Enter your email', 'Masukkan email'),
                  Icons.mail_outline,
                ),
              ),
              if (!_codeSent) ...[
                const SizedBox(height: 24),
                _primaryButton(
                  tr('Send Code', 'Kirim Kode'),
                  _sendCode,
                  const Key('forgot-send-code'),
                ),
              ] else ...[
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () {
                      _resendTimer?.cancel();
                      setState(() {
                        _codeSent = false;
                        _resendLeft = 0;
                        _code.clear();
                      });
                    },
                    style: TextButton.styleFrom(foregroundColor: _brown),
                    child: Text(tr('Change email', 'Ganti email')),
                  ),
                ),
                _label(tr('Code', 'Kode')),
                TextField(
                  key: const Key('forgot-code'),
                  controller: _code,
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  style: const TextStyle(letterSpacing: 6, fontSize: 18),
                  decoration: _decoration(
                    '••••••',
                    Icons.pin_outlined,
                  ).copyWith(counterText: ''),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    key: const Key('forgot-resend'),
                    onPressed: _resendLeft > 0 ? null : _sendCode,
                    style: TextButton.styleFrom(foregroundColor: _brown),
                    child: Text(
                      _resendLeft > 0
                          ? tr(
                              'Resend code in ${_resendLeft}s',
                              'Kirim ulang kode dalam $_resendLeft detik',
                            )
                          : tr('Resend code', 'Kirim ulang kode'),
                    ),
                  ),
                ),
                _label(tr('New password', 'Kata sandi baru')),
                TextField(
                  key: const Key('forgot-password'),
                  controller: _password,
                  obscureText: !_showPassword,
                  decoration: _decoration(
                    tr('Enter a new password', 'Masukkan kata sandi baru'),
                    Icons.lock_outline,
                    suffix: visibility,
                  ),
                ),
                _label(
                  tr('Confirm new password', 'Konfirmasi kata sandi baru'),
                ),
                TextField(
                  key: const Key('forgot-confirm'),
                  controller: _confirm,
                  obscureText: !_showPassword,
                  decoration: _decoration(
                    tr('Repeat the new password', 'Ulangi kata sandi baru'),
                    Icons.lock_outline,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  passwordRuleMessage,
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF6B7280),
                  ),
                ),
                const SizedBox(height: 24),
                _primaryButton(
                  tr('Save New Password', 'Simpan Kata Sandi Baru'),
                  _resetPassword,
                  const Key('forgot-save'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
