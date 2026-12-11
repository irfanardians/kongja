import 'package:flutter/material.dart';

import '../../core/l10n/app_language.dart';
import '../../core/services/auth_service.dart';
import '../../shared/demo_schedule_store.dart';
import 'decline_reason_dialog.dart';

/// The talent's Accept / Decline buttons for a meetup request that is still
/// waiting. The same buttons are shown on Home, in the schedule sheet and on
/// the booking details opened from a notification.
class MeetAnswerButtons extends StatefulWidget {
  const MeetAnswerButtons({super.key, required this.request});

  final DemoMeetRequest request;

  @override
  State<MeetAnswerButtons> createState() => _MeetAnswerButtonsState();
}

class _MeetAnswerButtonsState extends State<MeetAnswerButtons> {
  bool _busy = false;

  Future<void> _decline() async {
    final reason = await askDeclineReason(
      context,
      title: tr('Why are you declining?', 'Kenapa kamu menolak?'),
      confirmLabel: tr('Decline', 'Tolak'),
      hint: tr(
        'The user will see your reason and get their coins back.',
        'Pengguna akan melihat alasanmu dan koinnya dikembalikan.',
      ),
    );
    if (reason != null && mounted) {
      await _answer(DemoMeetRequestStatus.rejected, reason: reason);
    }
  }

  Future<void> _answer(
    DemoMeetRequestStatus status, {
    DeclineReason? reason,
  }) async {
    setState(() => _busy = true);
    String? errorMessage;
    try {
      await demoScheduleStore.changeStatus(
        widget.request.id,
        status,
        reason: reason?.code,
        note: reason?.note ?? '',
      );
    } catch (error) {
      errorMessage = error is AuthServiceException
          ? error.message
          : tr(
              'Could not update the booking. Please try again.',
              'Pemesanan gagal diubah. Coba lagi.',
            );
      // The user may have cancelled in the meantime.
      demoScheduleStore.refresh().ignore();
    }
    if (!mounted) {
      return;
    }
    setState(() => _busy = false);
    if (errorMessage != null) {
      // A dialog, because a snackbar would be hidden behind a sheet.
      final message = errorMessage;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(tr('Booking not updated', 'Pemesanan tidak berubah')),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('OK', 'Oke')),
            ),
          ],
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.request.id;
    return Row(
      children: [
        Expanded(
          child: FilledButton.icon(
            key: Key('meet-accept-$id'),
            onPressed: _busy
                ? null
                : () => _answer(DemoMeetRequestStatus.accepted),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF2BAE66),
              foregroundColor: Colors.white,
              minimumSize: const Size.fromHeight(48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            icon: _busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.check_rounded),
            label: Text(tr('Accept', 'Terima')),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: OutlinedButton.icon(
            key: Key('meet-decline-$id'),
            onPressed: _busy ? null : _decline,
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFFD54343),
              side: const BorderSide(color: Color(0xFFF0B1B1)),
              minimumSize: const Size.fromHeight(48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            icon: const Icon(Icons.close_rounded),
            label: Text(tr('Decline', 'Tolak')),
          ),
        ),
      ],
    );
  }
}
