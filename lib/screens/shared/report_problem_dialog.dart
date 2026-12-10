import 'coin_text.dart';
import 'package:flutter/material.dart';

import '../../core/services/auth_service.dart';
import '../../shared/demo_schedule_store.dart';
import '../../core/l10n/app_language.dart';

/// Reports a problem with a booking. Closes with `true` once the report is sent.
class ReportProblemDialog extends StatefulWidget {
  const ReportProblemDialog({super.key, required this.request});

  final DemoMeetRequest request;

  @override
  State<ReportProblemDialog> createState() => _ReportProblemDialogState();
}

class _ReportProblemDialogState extends State<ReportProblemDialog> {
  final _formKey = GlobalKey<FormState>();
  final _detailsController = TextEditingController();
  BookingReportReason? _reason;
  bool _isSending = false;
  String? _errorMessage;

  @override
  void dispose() {
    _detailsController.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    setState(() {
      _isSending = true;
      _errorMessage = null;
    });
    try {
      await demoScheduleStore.report(
        widget.request.id,
        reason: _reason!,
        details: _detailsController.text.trim(),
      );
      if (mounted) {
        Navigator.pop(context, true);
      }
    } catch (error) {
      // The booking may have changed, or the report may have arrived anyway.
      demoScheduleStore.refresh().ignore();
      if (mounted) {
        setState(() {
          _isSending = false;
          _errorMessage = error is AuthServiceException
              ? error.message
              : tr(
                  'The report could not be sent. Check your connection, then try again.',
                  'Laporan gagal dikirim. Periksa koneksi, lalu coba lagi.',
                );
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(tr('Report a problem', 'Laporkan masalah')),
      scrollable: true,
      content: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('${widget.request.hostName} • ${widget.request.dateLabel}'),
            const SizedBox(height: 16),
            DropdownButtonFormField<BookingReportReason>(
              isExpanded: true,
              decoration: InputDecoration(
                labelText: tr('Problem', 'Masalah'),
                border: OutlineInputBorder(),
              ),
              items: [
                for (final reason in BookingReportReason.values)
                  DropdownMenuItem(
                    value: reason,
                    child: Text(reason.label, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: _isSending
                  ? null
                  : (reason) => setState(() => _reason = reason),
              validator: (reason) => reason == null
                  ? tr('Choose the problem first', 'Pilih masalahnya dulu')
                  : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _detailsController,
              enabled: !_isSending,
              maxLength: 1000,
              minLines: 2,
              maxLines: 4,
              decoration: InputDecoration(
                labelText: _reason == BookingReportReason.other
                    ? tr('Explanation (required)', 'Penjelasan (wajib)')
                    : tr('Explanation (optional)', 'Penjelasan (opsional)'),
                border: const OutlineInputBorder(),
              ),
              validator: (details) =>
                  _reason == BookingReportReason.other &&
                      (details ?? '').trim().isEmpty
                  ? tr('Describe the problem', 'Jelaskan masalahnya')
                  : null,
            ),
            const SizedBox(height: 8),
            CoinText(
              tr(
                '${widget.request.coinsLabel} stay held until the admin decides. The reason and explanation are not shown to the talent. A report cannot be withdrawn.',
                '${widget.request.coinsLabel} tetap ditahan sampai admin memutuskan. Alasan dan penjelasan tidak ditampilkan ke talent. Laporan tidak bisa ditarik kembali.',
              ),
              style: const TextStyle(fontSize: 12, height: 1.4),
            ),
            if (_errorMessage != null) ...[
              const SizedBox(height: 8),
              Text(
                _errorMessage!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSending ? null : () => Navigator.pop(context, false),
          child: Text(tr('Back', 'Kembali')),
        ),
        FilledButton(
          onPressed: _isSending ? null : _send,
          child: Text(tr('Send report', 'Kirim laporan')),
        ),
      ],
    );
  }
}
