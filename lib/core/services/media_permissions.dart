import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';

import 'auth_service.dart';
import '../l10n/app_language.dart';

/// Asks for the microphone (and camera for video) before every call.
///
/// Android shows its dialog again while the person has only said "no". Once
/// it is blocked for good, or switched off in the phone settings, the dialog
/// no longer appears: then the app's settings page opens instead, so the
/// call can never fail silently.
Future<void> ensureCallPermissions({required bool camera}) async {
  if (kIsWeb) {
    return;
  }
  final needed = [Permission.microphone, if (camera) Permission.camera];
  final statuses = await needed.request();
  final missing = [
    for (final permission in needed)
      if (!(statuses[permission]?.isGranted ?? false)) permission,
  ];
  if (missing.isEmpty) {
    return;
  }
  final what = missing.length > 1
      ? tr('camera and microphone', 'kamera dan mikrofon')
      : missing.first == Permission.camera
      ? 'kamera'
      : 'mikrofon';
  final blocked = missing.any(
    (permission) =>
        statuses[permission]!.isPermanentlyDenied ||
        statuses[permission]!.isRestricted,
  );
  if (blocked) {
    await openAppSettings();
    throw AuthServiceException(
      tr(
        'The $what permission for Kongja is off. Turn it on in Phone Settings > Apps > Kongja > Permissions, then try again.',
        'Izin $what untuk Kongja mati. Aktifkan di Pengaturan HP > Aplikasi > '
            'Kongja > Izin, lalu coba lagi.',
      ),
    );
  }
  throw AuthServiceException(
    tr(
      'Calls need the $what permission. Choose "Allow" when asked, then try again.',
      'Panggilan butuh izin $what. Pilih "Izinkan" saat diminta, lalu coba '
          'lagi.',
    ),
  );
}
