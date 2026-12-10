import 'coin_text.dart';
import 'package:flutter/material.dart';

import '../../core/services/api_client.dart';
import '../../core/services/auth_service.dart';
import '../../core/services/talent_public_profile_service.dart';
import '../../core/services/user_wallet_service.dart';
import '../../core/services/telephone_session_service.dart';
import '../../core/l10n/app_language.dart';

/// The offer of one more hour appears when this much time is left: early
/// enough for the talent to answer before the session ends.
const int extensionOfferSeconds = 10 * 60;

/// Reasons a user can give when reporting a telephone or video session.
/// Keys match SessionReportReason on the server.
Map<String, String> get sessionReportReasons => {
  'talent_not_answering': tr(
    'The talent stopped answering',
    'Talent tidak mengangkat lagi',
  ),
  'talent_ended_early': tr(
    'The talent hung up too early',
    'Talent menutup panggilan sebelum waktunya',
  ),
  'not_as_profile': tr('Not as in the profile', 'Tidak sesuai profil'),
  'unsafe_behavior': tr(
    'Unsafe or inappropriate behavior',
    'Perilaku tidak aman atau tidak pantas',
  ),
  'other': tr('Other', 'Lainnya'),
};

/// Seconds of the paid hour left right now. The hour runs on the clock from
/// the talent's first answer, also between calls. Older sessions count down
/// only while connected.
int liveRemainingSeconds(TelephoneSessionDetail session, {DateTime? now}) {
  final endsAt = session.sessionEndsAt;
  if (endsAt != null && session.status.trim().toLowerCase() == 'confirmed') {
    final left = endsAt.difference(now ?? DateTime.now()).inSeconds;
    return left < 0 ? 0 : left;
  }
  final deadline = session.deadlineAt;
  if (session.callStatus.trim().toLowerCase() == 'ongoing' &&
      deadline != null) {
    final left = deadline.difference(now ?? DateTime.now()).inSeconds;
    return left < 0 ? 0 : left;
  }
  return session.remainingDurationSeconds;
}

bool shouldOfferExtension(TelephoneSessionDetail session, {DateTime? now}) {
  return session.canExtend &&
      session.billing.packageCoinAmount != null &&
      liveRemainingSeconds(session, now: now) <= extensionOfferSeconds;
}

String formatCallDuration(int totalSeconds) {
  if (totalSeconds <= 0) {
    return '00:00:00';
  }
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  String twoDigits(int value) => value.toString().padLeft(2, '0');
  return '${twoDigits(hours)}:${twoDigits(minutes)}:${twoDigits(seconds)}';
}

String sessionStatusLabel(
  TelephoneSessionDetail? session, {
  required bool isUser,
  DateTime? now,
}) {
  if (session == null) {
    return tr('Loading...', 'Memuat...');
  }

  final status = session.status.trim().toLowerCase();
  final callStatus = session.callStatus.trim().toLowerCase();

  if (session.billing.isUnderReview) {
    return tr('Under admin review', 'Sedang ditinjau admin');
  }
  if (status == 'completed') {
    return switch (session.closedReason.trim().toLowerCase()) {
      'quota_exhausted' => tr('Package time is up', 'Waktu paket habis'),
      'expired' => tr('Package has expired', 'Masa berlaku paket habis'),
      'report' => tr('The report has been decided', 'Laporan sudah diputuskan'),
      _ => tr('Session finished', 'Sesi selesai'),
    };
  }
  if (status == 'cancelled') {
    // A first call that was not answered cancels the order.
    return switch (session.closedReason.trim().toLowerCase()) {
      'report' => tr('Coins refunded', 'Koin dikembalikan'),
      'rejected' =>
        isUser
            ? tr(
                'The talent declined the call. Order again to call',
                'Talent menolak panggilan. Pesan lagi untuk menelepon',
              )
            : tr('Call declined', 'Panggilan ditolak'),
      'missed' =>
        isUser
            ? tr(
                'Not answered. Order again to call',
                'Tidak dijawab. Pesan lagi untuk menelepon',
              )
            : tr('Missed call', 'Panggilan tak terjawab'),
      'unused' =>
        isUser
            ? tr(
                'No call within 10 minutes. Order again to call',
                'Tidak ada panggilan dalam 10 menit. Pesan lagi untuk menelepon',
              )
            : tr(
                'Closed, the user did not call',
                'Ditutup, pengguna tidak menelepon',
              ),
      _ => tr('Session cancelled', 'Sesi dibatalkan'),
    };
  }
  if (callStatus == 'ringing') {
    final expiresAt = session.ringExpiresAt;
    final stillRinging =
        expiresAt == null || expiresAt.isAfter(now ?? DateTime.now());
    if (stillRinging) {
      return isUser
          ? tr('Calling...', 'Memanggil...')
          : tr('Incoming call', 'Panggilan masuk');
    }
    return isUser
        ? tr('Not answered', 'Tidak dijawab')
        : tr('Missed call', 'Panggilan tak terjawab');
  }
  if (callStatus == 'ongoing') {
    return tr('Connected', 'Tersambung');
  }
  if (callStatus == 'missed') {
    return isUser
        ? tr('Not answered', 'Tidak dijawab')
        : tr('Missed call', 'Panggilan tak terjawab');
  }
  if (callStatus == 'rejected') {
    // A later call inside the paid hour: the session stays open.
    return isUser
        ? tr(
            'The talent declined the call. You can call again',
            'Talent menolak panggilan. Kamu bisa menelepon lagi',
          )
        : tr('Call declined', 'Panggilan ditolak');
  }
  return isUser
      ? tr('Ready to call', 'Siap menelepon')
      : tr('Waiting for a call', 'Menunggu panggilan');
}

/// Price, held coins, review state and the session actions (extend, finish,
/// report). Hidden actions are those the server does not allow right now.
class SessionBillingPanel extends StatelessWidget {
  const SessionBillingPanel({
    super.key,
    required this.session,
    required this.isUser,
    required this.isSubmitting,
    required this.onExtend,
    required this.onFinish,
    required this.onReport,
    this.onAcceptExtension,
    this.onRejectExtension,
  });

  final TelephoneSessionDetail session;
  final bool isUser;
  final bool isSubmitting;
  final VoidCallback onExtend;
  final VoidCallback onFinish;
  final VoidCallback onReport;

  /// Talent: answers the user's request for one more hour.
  final VoidCallback? onAcceptExtension;
  final VoidCallback? onRejectExtension;

  @override
  Widget build(BuildContext context) {
    final billing = session.billing;
    final price = billing.packageCoinAmount;
    final minutes = (billing.packageDurationSeconds / 60).round();
    final status = session.status.trim().toLowerCase();
    final notes = <Widget>[];

    if (billing.isUnderReview) {
      notes.add(
        _Note(
          icon: Icons.policy_outlined,
          color: const Color(0xFFFFC542),
          text: isUser
              ? tr(
                  'Your report is under admin review. ${billing.coinsHeld} coins stay held until there is a decision.',
                  'Laporan kamu sedang ditinjau admin. ${billing.coinsHeld} koin '
                      'tetap ditahan sampai ada keputusan.',
                )
              : tr(
                  'The user reported this session. ${billing.coinsHeld} coins are held until the admin decides.',
                  'Pengguna melaporkan sesi ini. ${billing.coinsHeld} koin ditahan '
                      'sampai admin memutuskan.',
                ),
        ),
      );
    } else if (isUser && status == 'pending') {
      notes.add(
        _Note(
          icon: Icons.toll_outlined,
          color: const Color(0xFF8FB4FF),
          text: price == null
              ? tr(
                  'This talent has no price for this service yet.',
                  'Talent ini belum punya harga untuk layanan ini.',
                )
              : tr(
                  '$minutes-minute package: $price coins. Coins are only held when the talent answers. If not answered, no coins are used.',
                  'Paket $minutes menit: $price koin. Koin baru ditahan saat '
                      'talent mengangkat. Kalau tidak diangkat, koin tidak terpakai.',
                ),
        ),
      );
    } else if (billing.coinStatus == 'held') {
      notes.add(
        _Note(
          icon: Icons.lock_clock_outlined,
          color: const Color(0xFF8FB4FF),
          text: isUser
              ? tr(
                  'Coins held: ${billing.coinsHeld}. Passed to the talent when you tap Finish transaction or the package time is up.',
                  'Koin ditahan: ${billing.coinsHeld}. Diteruskan ke talent saat '
                      'kamu menekan Selesai transaksi atau waktu paket habis.',
                )
              : tr(
                  'Pending earnings: ${billing.coinsHeld} coins. Added to your balance when the session finishes.',
                  'Pendapatan tertunda: ${billing.coinsHeld} koin. Masuk ke '
                      'saldo kamu saat sesi selesai.',
                ),
        ),
      );
    }

    final request = session.extensionRequest;
    if (request != null && request.isPending) {
      final left = formatCallDuration(request.secondsLeft(DateTime.now()));
      notes.add(
        _Note(
          icon: Icons.more_time_rounded,
          color: const Color(0xFFF1B62D),
          text: isUser
              ? tr(
                  'Waiting for the talent to accept $minutes more minutes (${request.coinAmount} coins). Coins are held only if accepted. $left left to answer.',
                  'Menunggu talent menyetujui tambahan $minutes menit '
                      '(${request.coinAmount} koin). Koin baru ditahan kalau '
                      'disetujui. Sisa waktu menjawab $left.',
                )
              : tr(
                  'The user asks for $minutes more minutes. Accept or reject within $left.',
                  'Pengguna ingin menambah $minutes menit. Terima atau tolak '
                      'dalam $left.',
                ),
        ),
      );
    } else if (isUser && shouldOfferExtension(session)) {
      notes.add(
        _Note(
          icon: Icons.timer_outlined,
          color: const Color(0xFFFF8088),
          text: tr(
            'Less than ${extensionOfferSeconds ~/ 60} minutes left. Add $minutes minutes for $price coins?',
            'Sisa waktu kurang dari ${extensionOfferSeconds ~/ 60} menit. '
                'Tambah $minutes menit seharga $price koin?',
          ),
        ),
      );
    }

    final actions = <Widget>[
      if (!isUser && session.canAnswerExtension) ...[
        _ActionButton(
          icon: Icons.check_rounded,
          label: tr('Accept extra time', 'Terima tambahan'),
          color: const Color(0xFF18B26A),
          textColor: Colors.white,
          onPressed: isSubmitting ? null : onAcceptExtension,
        ),
        _ActionButton(
          icon: Icons.close_rounded,
          label: tr('Reject', 'Tolak'),
          color: const Color(0xFFE5484D),
          textColor: Colors.white,
          onPressed: isSubmitting ? null : onRejectExtension,
        ),
      ],
      if (isUser && session.canExtend && price != null)
        _ActionButton(
          icon: Icons.add_alarm_rounded,
          label: tr('Add package', 'Tambah paket'),
          color: const Color(0xFFF1B62D),
          textColor: const Color(0xFF2B1F18),
          onPressed: isSubmitting ? null : onExtend,
        ),
      if (isUser && session.canEndTransaction)
        _ActionButton(
          icon: Icons.task_alt_rounded,
          label: tr('Finish transaction', 'Selesai transaksi'),
          color: const Color(0xFF18B26A),
          textColor: Colors.white,
          onPressed: isSubmitting ? null : onFinish,
        ),
      if (isUser && session.canReport)
        _ActionButton(
          icon: Icons.flag_outlined,
          label: tr('Report a problem', 'Laporkan masalah'),
          color: const Color(0xFFE5484D),
          textColor: Colors.white,
          onPressed: isSubmitting ? null : onReport,
        ),
    ];

    if (notes.isEmpty && actions.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final note in notes) ...[note, const SizedBox(height: 10)],
        if (actions.isNotEmpty)
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 10,
            runSpacing: 10,
            children: actions,
          ),
      ],
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.icon, required this.color, required this.text});

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: color,
                fontSize: 13,
                fontWeight: FontWeight.w600,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.textColor,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final Color color;
  final Color textColor;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    // Solid colours: the session screens are dark, so light-on-transparent
    // chips were hard to read.
    return FilledButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 18),
      label: Text(label),
      style: FilledButton.styleFrom(
        backgroundColor: color,
        foregroundColor: textColor,
        disabledBackgroundColor: color.withValues(alpha: 0.35),
        disabledForegroundColor: textColor.withValues(alpha: 0.6),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      ),
    );
  }
}

Future<bool> confirmExtendSession(
  BuildContext context, {
  required int price,
  required int minutes,
}) async {
  // The fresh balance, so the user sees what is left before asking. The
  // server checks it again on the request and when the talent accepts.
  int? balance;
  if (price > 0) {
    try {
      balance = await UserWalletService.getAvailableCoinBalance(
        forceRefresh: true,
      );
    } catch (_) {
      balance = null;
    }
    if (!context.mounted) {
      return false;
    }
    if (balance != null && balance < price) {
      await showNotEnoughCoinsDialog(context);
      return false;
    }
  }
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(tr('Add $minutes minutes?', 'Tambah $minutes menit?')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr(
              'The talent is asked to accept $minutes more minutes for $price coins, added to the time left. Coins are held only when the talent accepts.',
              'Talent akan diminta menyetujui tambahan $minutes menit seharga '
                  '$price koin, ditambahkan ke sisa waktu. Koin baru ditahan saat '
                  'talent menyetujui.',
            ),
          ),
          if (balance != null) ...[
            const SizedBox(height: 12),
            CoinText(
              tr(
                'Your balance: 🪙 $balance coins (🪙 ${balance - price} after adding)',
                'Saldo kamu: 🪙 $balance koin (🪙 ${balance - price} setelah ditambah)',
              ),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(tr('Later', 'Nanti')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(tr('Add', 'Tambah')),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}

Future<bool> confirmFinishSession(
  BuildContext context, {
  required int coinsHeld,
  required int remainingSeconds,
}) async {
  final remainingMinutes = (remainingSeconds / 60).floor();
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(tr('Finish the transaction?', 'Selesaikan transaksi?')),
      content: Text(
        [
          if (coinsHeld > 0)
            tr(
              '$coinsHeld coins will be passed to the talent.',
              '$coinsHeld koin akan diteruskan ke talent.',
            ),
          if (remainingMinutes > 0)
            tr(
              'The remaining $remainingMinutes minutes can no longer be used.',
              'Sisa $remainingMinutes menit tidak bisa dipakai lagi.',
            ),
          tr('This cannot be undone.', 'Ini tidak bisa dibatalkan.'),
        ].join(' '),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(tr('Cancel', 'Batal')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(tr('Finish', 'Selesai')),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}

/// Asks for a reason and sends the report. Returns true once it was sent.
Future<bool> showSessionReportDialog(
  BuildContext context, {
  required Future<void> Function(String reason, String details) onSubmit,
}) async {
  final sent = await showDialog<bool>(
    context: context,
    builder: (context) => _SessionReportDialog(onSubmit: onSubmit),
  );
  return sent ?? false;
}

class _SessionReportDialog extends StatefulWidget {
  const _SessionReportDialog({required this.onSubmit});

  final Future<void> Function(String reason, String details) onSubmit;

  @override
  State<_SessionReportDialog> createState() => _SessionReportDialogState();
}

class _SessionReportDialogState extends State<_SessionReportDialog> {
  final _formKey = GlobalKey<FormState>();
  final _detailsController = TextEditingController();
  String? _reason;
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
      await widget.onSubmit(_reason!, _detailsController.text.trim());
      if (mounted) {
        Navigator.pop(context, true);
      }
    } catch (error) {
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
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                tr(
                  'The call stops and the coins stay held until the admin decides: refunded to you or passed to the talent.',
                  'Panggilan dihentikan dan koin tetap ditahan sampai admin '
                      'memutuskan: dikembalikan ke kamu atau diteruskan ke talent.',
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _reason,
                isExpanded: true,
                decoration: InputDecoration(labelText: tr('Reason', 'Alasan')),
                items: [
                  for (final entry in sessionReportReasons.entries)
                    DropdownMenuItem(
                      value: entry.key,
                      child: Text(entry.value),
                    ),
                ],
                onChanged: _isSending
                    ? null
                    : (value) => setState(() => _reason = value),
                validator: (value) => value == null
                    ? tr('Choose a reason', 'Pilih alasan')
                    : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _detailsController,
                enabled: !_isSending,
                maxLength: 1000,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: _reason == 'other'
                      ? tr('Describe the problem', 'Ceritakan masalahnya')
                      : tr('Details (optional)', 'Keterangan (opsional)'),
                ),
                validator: (value) =>
                    _reason == 'other' && (value ?? '').trim().isEmpty
                    ? tr('Describe the problem', 'Ceritakan masalahnya')
                    : null,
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
      ),
      actions: [
        TextButton(
          onPressed: _isSending ? null : () => Navigator.pop(context, false),
          child: Text(tr('Cancel', 'Batal')),
        ),
        FilledButton(
          onPressed: _isSending ? null : _send,
          child: _isSending
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(tr('Send report', 'Kirim laporan')),
        ),
      ],
    );
  }
}

/// The paid package the user still has with this talent: answered at least
/// once and its hour not over yet. Null when there is none, so a
/// new call starts with the price as usual.
TelephoneSessionListItem? findOpenPackage(
  List<TelephoneSessionListItem> sessions,
  String talentAccountId, {
  DateTime? now,
}) {
  final at = now ?? DateTime.now();
  for (final session in sessions) {
    final validUntil = session.validUntil;
    if (session.counterpartAccountId == talentAccountId &&
        session.status.trim().toLowerCase() == 'confirmed' &&
        session.remainingDurationSeconds > 0 &&
        (validUntil == null || validUntil.isAfter(at))) {
      return session;
    }
  }
  return null;
}

enum OpenPackageChoice { continueSession, endAndStartNew }

/// Asks whether to use the time left or to finish that package first.
Future<OpenPackageChoice?> askAboutOpenPackage(
  BuildContext context, {
  required TelephoneSessionListItem session,
  required bool isVideo,
}) {
  final service = isVideo ? tr('video call', 'panggilan video') : 'telepon';
  final minutes = (session.remainingDurationSeconds / 60).ceil();
  return showDialog<OpenPackageChoice>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(
        tr('You still have an active session', 'Masih ada sesi aktif'),
      ),
      content: Text(
        tr(
          'You still have $minutes minutes left in a $service session with this talent. Continue that session without paying again, or end it first and start a new package? Ending the session pays the held coins to the talent.',
          'Kamu masih punya sisa $minutes menit sesi $service dengan talent ini. '
              'Lanjutkan sesi itu tanpa bayar lagi, atau akhiri dulu lalu mulai '
              'paket baru? Mengakhiri sesi membayarkan koin yang ditahan ke talent.',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('Cancel', 'Batal')),
        ),
        TextButton(
          onPressed: () =>
              Navigator.pop(context, OpenPackageChoice.endAndStartNew),
          child: Text(tr('End & start new', 'Akhiri & mulai baru')),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.pop(context, OpenPackageChoice.continueSession),
          child: Text(tr('Continue session', 'Lanjutkan sesi')),
        ),
      ],
    ),
  );
}

/// The user's coins do not cover the price: says so and offers a top up.
Future<void> showNotEnoughCoinsDialog(BuildContext context) async {
  final topUp = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      icon: const Icon(
        Icons.account_balance_wallet_outlined,
        color: Color(0xFFD54343),
      ),
      title: Text(tr('Not enough coins', 'Koin tidak cukup')),
      content: Text(
        tr(
          'Your coin balance is not enough for this service. Top up your coins to continue.',
          'Saldo koin kamu tidak cukup untuk layanan ini. Isi ulang koin untuk melanjutkan.',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: Text(tr('Later', 'Nanti')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: Text(tr('Top Up Coins', 'Isi Ulang Koin')),
        ),
      ],
    ),
  );
  if (topUp == true && context.mounted) {
    await Navigator.pushNamed(context, '/topup');
  }
}

/// Talent: asks once whether to accept the user's request for more time.
Future<bool?> askAcceptExtension(
  BuildContext context, {
  required int minutes,
  required int coins,
}) {
  return showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => AlertDialog(
      icon: const Icon(
        Icons.more_time_rounded,
        color: Color(0xFFE08A00),
        size: 36,
      ),
      title: Text(
        tr('The user wants more time', 'Pengguna ingin tambah waktu'),
      ),
      content: Text(
        tr(
          'Add $minutes minutes to this session? You earn $coins more coins when it finishes.',
          'Tambah $minutes menit ke sesi ini? Kamu mendapat $coins koin lagi '
              'saat sesi selesai.',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: Text(tr('Reject', 'Tolak')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: Text(tr('Accept', 'Terima')),
        ),
      ],
    ),
  );
}

/// What a new chat session with a talent costs now, what the last one cost,
/// and the user's balance, read fresh so a price change is visible.
class ChatReorderQuote {
  const ChatReorderQuote({
    required this.price,
    required this.previousPrice,
    required this.balance,
    required this.isFree,
    this.service = 'chat',
  });

  /// chat, voice or video.
  final String service;

  /// Current price per 1-hour session; null when it could not be read.
  final int? price;

  /// What the ended session cost; null for a free or unknown one.
  final int? previousPrice;
  final int? balance;
  final bool isFree;

  bool get priceChanged =>
      price != null &&
      previousPrice != null &&
      previousPrice! > 0 &&
      price != previousPrice;

  bool get notEnoughCoins =>
      !isFree && price != null && balance != null && balance! < price!;

  static Future<ChatReorderQuote> load({
    required String roomId,
    required String talentAccountId,
    String service = 'chat',
  }) async {
    Future<T?> safe<T>(Future<T> Function() read) async {
      try {
        return await read();
      } catch (_) {
        return null;
      }
    }

    final results = await Future.wait<Object?>([
      safe(
        () => TalentPublicProfileService.getTalentProfile(
          talentAccountId,
          forceRefresh: true,
        ),
      ),
      safe<Object?>(
        () => ApiClient.getJson(
          '/meet-requests/$roomId',
          useCache: false,
          forceRefresh: true,
        ),
      ),
      safe(() => UserWalletService.getAvailableCoinBalance(forceRefresh: true)),
    ]);
    final profile = results[0] as TalentPublicProfileData?;
    final room = results[1] is Map ? (results[1] as Map)['data'] : null;
    final billing = room is Map ? room['billing'] : null;
    final paid = billing is Map ? billing['coin_amount'] : null;
    final isFree = UserWalletService.isFreeCoinMode;
    final listed = profile?.servicePrices[service];
    return ChatReorderQuote(
      service: service,
      price: isFree ? 0 : (listed != null && listed > 0 ? listed : null),
      previousPrice: paid is num && paid > 0 ? paid.toInt() : null,
      balance: results[2] as int?,
      isFree: isFree,
    );
  }
}

/// The price block of a "new session" dialog: current price per session,
/// the old price when it changed, and the balance.
class ChatReorderPriceBox extends StatelessWidget {
  const ChatReorderPriceBox({super.key, required this.quote});

  final ChatReorderQuote quote;

  @override
  Widget build(BuildContext context) {
    final price = quote.price;
    Widget row(String label, String value, {Color? color, bool bold = false}) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(color: Color(0xFF6B5E55)),
                ),
              ),
              CoinText(
                value,
                style: TextStyle(
                  color: color ?? const Color(0xFF2F2A26),
                  fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
                ),
              ),
            ],
          ),
        );
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF7EE),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFF0E2D0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          row(
            tr('Price per session (1 hour)', 'Biaya per sesi (1 jam)'),
            price == null
                ? tr('Unavailable', 'Tidak tersedia')
                : quote.isFree
                ? tr('Free (test mode)', 'Gratis (mode uji)')
                : tr('🪙 $price coins', '🪙 $price koin'),
            bold: true,
          ),
          if (quote.priceChanged)
            row(
              tr('Previous session', 'Sesi sebelumnya'),
              tr(
                '🪙 ${quote.previousPrice} coins',
                '🪙 ${quote.previousPrice} koin',
              ),
              color: const Color(0xFF8D8781),
            ),
          if (quote.balance != null && !quote.isFree)
            row(
              tr('Your balance', 'Saldo kamu'),
              tr('🪙 ${quote.balance} coins', '🪙 ${quote.balance} koin'),
              color: quote.notEnoughCoins ? const Color(0xFFD54343) : null,
            ),
          if (quote.priceChanged) ...[
            const SizedBox(height: 6),
            Text(
              price! > quote.previousPrice!
                  ? tr(
                      'The talent raised the price since your last session.',
                      'Talent menaikkan harga sejak sesi terakhirmu.',
                    )
                  : tr(
                      'The talent lowered the price since your last session.',
                      'Talent menurunkan harga sejak sesi terakhirmu.',
                    ),
              style: const TextStyle(
                color: Color(0xFFB7791F),
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          if (quote.notEnoughCoins) ...[
            const SizedBox(height: 6),
            Text(
              tr(
                'Not enough coins. Top up first.',
                'Koin tidak cukup. Isi ulang dulu.',
              ),
              style: const TextStyle(
                color: Color(0xFFD54343),
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 6),
          Text(
            quote.service == 'chat'
                ? tr(
                    'Coins are held now and come back if the talent does not open the chat within 10 minutes.',
                    'Koin ditahan sekarang dan kembali jika talent tidak membuka obrolan dalam 10 menit.',
                  )
                : tr(
                    'Coins are only taken when the talent answers the first call; the hour starts then.',
                    'Koin baru dipotong saat talent mengangkat panggilan pertama; waktu 1 jam mulai saat itu.',
                  ),
            style: const TextStyle(color: Color(0xFF8D8781), fontSize: 12),
          ),
        ],
      ),
    );
  }
}
