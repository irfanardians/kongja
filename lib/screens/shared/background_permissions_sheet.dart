import 'package:flutter/material.dart';

import '../../core/services/background_permissions.dart';
import 'push_diagnostics_panel.dart';

/// Offers the setup once after login, when something is missing.
Future<void> offerBackgroundPermissionsOnce(
  BuildContext context, {
  required bool receivesCalls,
}) async {
  if (!await BackgroundPermissions.shouldOfferSetup(
    receivesCalls: receivesCalls,
  )) {
    return;
  }
  await BackgroundPermissions.markOffered();
  if (context.mounted) {
    await showBackgroundPermissionsSheet(context, receivesCalls: receivesCalls);
  }
}

/// Walks through what the phone must allow so calls and messages arrive
/// while the app is closed, like WhatsApp.
Future<void> showBackgroundPermissionsSheet(
  BuildContext context, {
  required bool receivesCalls,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (context) =>
        _BackgroundPermissionsSheet(receivesCalls: receivesCalls),
  );
}

class _BackgroundPermissionsSheet extends StatefulWidget {
  const _BackgroundPermissionsSheet({required this.receivesCalls});

  final bool receivesCalls;

  @override
  State<_BackgroundPermissionsSheet> createState() =>
      _BackgroundPermissionsSheetState();
}

class _BackgroundPermissionsSheetState
    extends State<_BackgroundPermissionsSheet>
    with WidgetsBindingObserver {
  BackgroundPermissionStatus? _status;
  bool _autostartOpened = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Back from a settings page: show what changed.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refresh();
    }
  }

  Future<void> _refresh() async {
    final status = await BackgroundPermissions.check();
    if (mounted) {
      setState(() => _status = status);
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = _status;
    final what = widget.receivesCalls ? 'panggilan dan pesan' : 'pesan';
    return SafeArea(
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFFE0D8CF),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Agar $what selalu masuk',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF1F1A17),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Seperti WhatsApp, Kongja perlu izin ini supaya $what tetap '
                'muncul walaupun aplikasi ditutup.',
                style: const TextStyle(color: Color(0xFF6B5E55), height: 1.4),
              ),
              const SizedBox(height: 16),
              if (status == null)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                )
              else ...[
                _PermissionRow(
                  icon: Icons.notifications_active_outlined,
                  title: 'Notifikasi',
                  subtitle: !status.notifications
                      ? 'Wajib: tanpa ini pesan, booking dan panggilan tidak '
                            'muncul sama sekali.'
                      : status.blockedChannels.isNotEmpty
                      ? 'Kategori dimatikan: '
                            '${status.blockedChannels.join(', ')}. Aktifkan '
                            'lagi di pengaturan notifikasi.'
                      : 'Pesan, booking dan panggilan muncul di layar HP.',
                  granted: status.notificationsWork,
                  fixLabel: status.notifications ? 'Buka' : 'Izinkan',
                  onFix: status.notifications
                      ? BackgroundPermissions.openNotificationSettings
                      : BackgroundPermissions.requestNotifications,
                ),
                if (widget.receivesCalls && status.fullScreenCalls != null)
                  _PermissionRow(
                    icon: Icons.ring_volume_outlined,
                    title: 'Layar panggilan penuh',
                    subtitle:
                        'Panggilan masuk tampil penuh, juga di layar '
                        'kunci.',
                    granted: status.fullScreenCalls!,
                    onFix: BackgroundPermissions.requestFullScreenCalls,
                  ),
                if (widget.receivesCalls && status.overlay != null)
                  _PermissionRow(
                    icon: Icons.open_in_new_rounded,
                    title: 'Tampil di atas aplikasi lain',
                    subtitle:
                        'Layar panggilan langsung terbuka saat HP sedang '
                        'dipakai.',
                    granted: status.overlay!,
                    onFix: BackgroundPermissions.requestOverlay,
                  ),
                _PermissionRow(
                  icon: Icons.battery_charging_full_rounded,
                  title: 'Jalan di latar belakang',
                  subtitle: 'Baterai tanpa batasan, agar tidak dimatikan HP.',
                  granted: status.batteryUnrestricted,
                  onFix: BackgroundPermissions.requestBatteryUnrestricted,
                ),
                if (status.needsAutostart)
                  _PermissionRow(
                    icon: Icons.rocket_launch_outlined,
                    title: 'Mulai otomatis (Autostart)',
                    subtitle: status.autostartHint,
                    // The phone does not tell apps this one; trust the user.
                    granted: _autostartOpened ? null : false,
                    fixLabel: 'Buka',
                    onFix: () async {
                      await BackgroundPermissions.openAutostartSettings();
                      if (mounted) {
                        setState(() => _autostartOpened = true);
                      }
                    },
                  ),
              ],
              const Divider(height: 20),
              const PushDiagnosticsPanel(),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => Navigator.of(context).pop(),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF8B5A3C),
                    minimumSize: const Size.fromHeight(48),
                  ),
                  child: const Text('Selesai'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PermissionRow extends StatelessWidget {
  const _PermissionRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.granted,
    required this.onFix,
    this.fixLabel = 'Izinkan',
  });

  final IconData icon;
  final String title;
  final String subtitle;

  /// Null: cannot be checked, shown as "sudah dibuka".
  final bool? granted;
  final Future<void> Function() onFix;
  final String fixLabel;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: const Color(0xFF8B5A3C)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF6B5E55),
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (granted == true)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Icon(Icons.check_circle_rounded, color: Color(0xFF2FA655)),
            )
          else
            OutlinedButton(
              onPressed: onFix,
              style: OutlinedButton.styleFrom(
                visualDensity: VisualDensity.compact,
              ),
              child: Text(granted == null ? 'Buka lagi' : fixLabel),
            ),
        ],
      ),
    );
  }
}
