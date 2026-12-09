import 'package:flutter/material.dart';

import '../../core/services/call_test_service.dart';
import 'push_diagnostics_panel.dart';

/// Lets a talent check that calls ring their phone while the app is closed.
class CallTestCard extends StatefulWidget {
  const CallTestCard({super.key});

  @override
  State<CallTestCard> createState() => _CallTestCardState();
}

class _CallTestCardState extends State<CallTestCard> {
  bool _running = false;
  CallTestReport? _report;
  String? _error;

  Future<void> _run() async {
    setState(() {
      _running = true;
      _error = null;
    });
    try {
      final report = await CallTestService.run();
      if (mounted) {
        setState(() => _report = report);
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error.toString().replaceFirst('Exception: ', ''),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _running = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final report = _report;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFF0ECE8)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              CircleAvatar(
                backgroundColor: Color(0xFFE7F6EC),
                child: Icon(
                  Icons.ring_volume_rounded,
                  color: Color(0xFF2FA655),
                ),
              ),
              SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Tes panggilan masuk',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'Cek apakah HP ini berdering saat aplikasi ditutup.',
                      style: TextStyle(fontSize: 12, color: Color(0xFF817A74)),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (report != null) ...[
            for (final check in report.checks) _CheckRow(check: check),
            if (report.checks.any(
              (check) =>
                  check.label == 'Izin layar panggilan penuh' &&
                  check.ok == false,
            ))
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: CallTestService.askFullScreenPermission,
                  icon: const Icon(Icons.open_in_new_rounded, size: 18),
                  label: const Text('Buka izin layar penuh'),
                ),
              ),
            const SizedBox(height: 8),
            if (report.scheduled)
              _Notice(
                color: const Color(0xFFE7F6EC),
                text:
                    'Tutup aplikasi sekarang: tekan Home, lalu geser Kongja '
                    'dari daftar aplikasi terbaru. Dalam '
                    '${report.delaySeconds ?? CallTestService.delaySeconds} '
                    'detik HP harus berdering "Tes panggilan Kongja".\n\n'
                    'Kalau tidak berdering padahal semua centang hijau: '
                    'aktifkan Autostart untuk Kongja dan set baterai ke '
                    '"Tanpa batasan" (Xiaomi, Oppo, Vivo, Realme).',
              )
            else
              const _Notice(
                color: Color(0xFFFDECEC),
                text:
                    'Tes tidak dikirim. Perbaiki yang bertanda merah di atas, '
                    'lalu coba lagi.',
              ),
            if (report.lastResult != null) ...[
              const SizedBox(height: 8),
              Text(
                report.lastResult!,
                style: const TextStyle(fontSize: 12, color: Color(0xFF817A74)),
              ),
            ],
            const SizedBox(height: 10),
          ],
          if (_error != null) ...[
            _Notice(color: const Color(0xFFFDECEC), text: _error!),
            const SizedBox(height: 10),
          ],
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _running ? null : _run,
              icon: _running
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.play_arrow_rounded),
              label: Text(report == null ? 'Mulai tes' : 'Tes lagi'),
            ),
          ),
          const Divider(height: 24),
          const PushDiagnosticsPanel(),
        ],
      ),
    );
  }
}

class _CheckRow extends StatelessWidget {
  const _CheckRow({required this.check});

  final CallTestCheck check;

  @override
  Widget build(BuildContext context) {
    final (icon, color) = switch (check.ok) {
      true => (Icons.check_circle_rounded, const Color(0xFF2FA655)),
      false => (Icons.cancel_rounded, const Color(0xFFD34C4C)),
      null => (Icons.help_rounded, const Color(0xFFB0A79F)),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(check.label, style: const TextStyle(fontSize: 13)),
                if (check.ok == false && check.fix != null)
                  Text(
                    check.fix!,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFFD34C4C),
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

class _Notice extends StatelessWidget {
  const _Notice({required this.color, required this.text});

  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(text, style: const TextStyle(fontSize: 12.5, height: 1.4)),
    );
  }
}
