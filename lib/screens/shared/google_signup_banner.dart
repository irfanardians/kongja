import 'package:flutter/material.dart';

import '../../core/services/auth_service.dart';
import '../../core/l10n/app_language.dart';

/// Top of a register screen finishing a Google sign-up: no password and no
/// verification email are needed.
class GoogleSignupBanner extends StatelessWidget {
  const GoogleSignupBanner({super.key, required this.signup});

  final GoogleSignup signup;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 20),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFEFF6FF),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFBFDBFE)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const CircleAvatar(
            radius: 16,
            backgroundColor: Colors.white,
            child: Text(
              'G',
              style: TextStyle(
                fontWeight: FontWeight.w800,
                color: Color(0xFF4285F4),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('Sign up with Google', 'Daftar dengan Google'),
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(
                  tr(
                    '${signup.email}\nNo password or email verification needed. Complete the details below and your account is active right away.',
                    '${signup.email}\nTidak perlu kata sandi dan verifikasi '
                        'email. Lengkapi data di bawah, lalu akun langsung aktif.',
                  ),
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF475569),
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
