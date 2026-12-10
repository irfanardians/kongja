import 'package:flutter/material.dart';

import '../../core/services/auth_service.dart';
import '../../core/services/chat_notification_service.dart';
import '../../core/l10n/app_language.dart';

/// Asks first, then signs out everywhere and returns to the login screen.
Future<void> confirmAndLogout(BuildContext context) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(tr('Sign out?', 'Keluar dari akun?')),
      content: Text(
        tr(
          'You will need to sign in again to use the app. Chat and call notifications for this account stop on this phone.',
          'Kamu harus masuk lagi untuk memakai aplikasi. Notifikasi obrolan dan '
              'panggilan untuk akun ini berhenti di HP ini.',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(tr('Cancel', 'Batal')),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFFE5484D),
          ),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(tr('Sign out', 'Keluar')),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) {
    return;
  }

  final navigator = Navigator.of(context);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const PopScope(
      canPop: false,
      child: Center(child: CircularProgressIndicator()),
    ),
  );
  await AuthService.logoutCurrentSession();
  ChatNotificationService.pendingChatRoom.value = null;
  navigator.pushNamedAndRemoveUntil('/login', (route) => false);
}
