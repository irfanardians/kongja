import 'package:flutter/material.dart';
import '../../core/l10n/app_language.dart';

/// Why a talent declines or cancels a meetup. The codes match the server.
Map<String, String> get talentDeclineReasons => {
  'too_far': tr('Distance is too far', 'Jaraknya terlalu jauh'),
  'no_dress_code': tr(
    "I don't have the requested dress code",
    'Saya tidak punya pakaian yang diminta',
  ),
  'requirement_not_met': tr(
    "I can't meet the user's requirements",
    'Saya tidak bisa memenuhi permintaan pengguna',
  ),
  'schedule_conflict': tr('My schedule clashes', 'Jadwal saya bentrok'),
  'other': tr('Other reason', 'Alasan lain'),
};

class DeclineReason {
  const DeclineReason(this.code, this.note);

  final String code;
  final String note;
}

/// Asks the talent for a reason before declining or cancelling. Returns null
/// when the talent goes back.
Future<DeclineReason?> askDeclineReason(
  BuildContext context, {
  required String title,
  required String confirmLabel,
  String? hint,
}) {
  return showDialog<DeclineReason>(
    context: context,
    builder: (context) => _DeclineReasonDialog(
      title: title,
      confirmLabel: confirmLabel,
      hint: hint,
    ),
  );
}

class _DeclineReasonDialog extends StatefulWidget {
  const _DeclineReasonDialog({
    required this.title,
    required this.confirmLabel,
    this.hint,
  });

  final String title;
  final String confirmLabel;
  final String? hint;

  @override
  State<_DeclineReasonDialog> createState() => _DeclineReasonDialogState();
}

class _DeclineReasonDialogState extends State<_DeclineReasonDialog> {
  final TextEditingController _noteController = TextEditingController();
  String? _code;

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final needsNote = _code == 'other';
    final canSubmit =
        _code != null && (!needsNote || _noteController.text.trim().isNotEmpty);

    return AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.hint != null) ...[
              Text(widget.hint!, style: const TextStyle(fontSize: 13)),
              const SizedBox(height: 8),
            ],
            RadioGroup<String>(
              groupValue: _code,
              onChanged: (value) => setState(() => _code = value),
              child: Column(
                children: [
                  for (final entry in talentDeclineReasons.entries)
                    RadioListTile<String>(
                      value: entry.key,
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        entry.value,
                        style: const TextStyle(fontSize: 14),
                      ),
                    ),
                ],
              ),
            ),
            TextField(
              controller: _noteController,
              maxLength: 200,
              maxLines: 2,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: needsNote
                    ? tr('Explain (required)', 'Jelaskan (wajib)')
                    : tr('Note (optional)', 'Catatan (opsional)'),
                border: const OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('Back', 'Kembali')),
        ),
        FilledButton(
          onPressed: canSubmit
              ? () => Navigator.pop(
                  context,
                  DeclineReason(_code!, _noteController.text.trim()),
                )
              : null,
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}
