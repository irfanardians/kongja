import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/services/push_diagnostics.dart';

/// The pushes that reached this phone, and its token for a test from the
/// Firebase Console. Tells "the push never arrived" from "it arrived but was
/// not shown".
class PushDiagnosticsPanel extends StatefulWidget {
  const PushDiagnosticsPanel({super.key});

  @override
  State<PushDiagnosticsPanel> createState() => _PushDiagnosticsPanelState();
}

class _PushDiagnosticsPanelState extends State<PushDiagnosticsPanel>
    with WidgetsBindingObserver {
  List<PushLogEntry>? _entries;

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

  /// Back after closing the app for a test: show what arrived meanwhile.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refresh();
    }
  }

  Future<void> _refresh() async {
    final entries = await PushDiagnostics.readLog();
    if (mounted) {
      setState(() => _entries = entries);
    }
  }

  Future<void> _copyToken() async {
    final token = await PushDiagnostics.token();
    if (!mounted) {
      return;
    }
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (token == null || token.isEmpty) {
      messenger?.showSnackBar(
        const SnackBar(content: Text('Token push belum ada di HP ini.')),
      );
      return;
    }
    await Clipboard.setData(ClipboardData(text: token));
    messenger?.showSnackBar(
      const SnackBar(content: Text('Token FCM disalin.')),
    );
  }

  String _time(DateTime at) {
    String two(int value) => value.toString().padLeft(2, '0');
    return '${two(at.day)}/${two(at.month)} '
        '${two(at.hour)}:${two(at.minute)}:${two(at.second)}';
  }

  @override
  Widget build(BuildContext context) {
    final entries = _entries;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Push yang sampai ke HP ini',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
              ),
            ),
            IconButton(
              tooltip: 'Muat ulang',
              visualDensity: VisualDensity.compact,
              onPressed: _refresh,
              icon: const Icon(Icons.refresh_rounded, size: 20),
            ),
          ],
        ),
        if (entries == null)
          const SizedBox.shrink()
        else if (entries.isEmpty)
          const Text(
            'Belum ada push yang sampai ke HP ini. Kalau server bilang '
            'terkirim tapi daftar ini kosong, push tertahan di HP '
            '(Autostart / baterai) atau di Google Play services.',
            style: TextStyle(fontSize: 12, color: Color(0xFF817A74)),
          )
        else
          for (final entry in entries.take(8))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Text(
                '${_time(entry.at)} · ${entry.label}'
                '${entry.appVisible ? '' : ' (aplikasi tertutup)'}\n'
                '→ ${entry.outcome}',
                style: const TextStyle(fontSize: 12, height: 1.35),
              ),
            ),
        const SizedBox(height: 6),
        TextButton.icon(
          onPressed: _copyToken,
          icon: const Icon(Icons.copy_rounded, size: 18),
          label: const Text('Salin token FCM (tes dari Firebase Console)'),
        ),
      ],
    );
  }
}
