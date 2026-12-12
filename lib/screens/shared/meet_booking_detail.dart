import 'coin_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/auth/auth_session.dart';
import '../../core/l10n/app_language.dart';
import '../../main.dart';
import '../../shared/demo_schedule_store.dart';
import '../../shared/meet_local_marks.dart';
import 'meet_answer_buttons.dart';
import 'meet_chat_link.dart';
import 'skeleton.dart';

/// Actions on a booking (cancel, report, finish) that the opening screen owns.
typedef MeetBookingActions =
    List<Widget> Function(BuildContext context, DemoMeetRequest request);

const Color _pageBackground = Color(0xFFF5F1E8);
const Color _ink = Color(0xFF2F2A26);
const Color _muted = Color(0xFF8D8781);

/// Coloured status pill, the same everywhere a booking is shown.
class MeetBookingStatusBadge extends StatelessWidget {
  const MeetBookingStatusBadge({super.key, required this.status});

  final DemoMeetRequestStatus status;

  @override
  Widget build(BuildContext context) {
    final (background, color, label) = switch (status) {
      DemoMeetRequestStatus.pending => (
        const Color(0xFFFFF3D6),
        const Color(0xFFB7791F),
        tr('Waiting for talent', 'Menunggu talent'),
      ),
      DemoMeetRequestStatus.accepted => (
        const Color(0xFFE6F7EC),
        const Color(0xFF218C4F),
        tr('Accepted', 'Diterima'),
      ),
      DemoMeetRequestStatus.rejected => (
        const Color(0xFFFFE8E8),
        const Color(0xFFD54343),
        tr('Rejected', 'Ditolak'),
      ),
      DemoMeetRequestStatus.cancelled => (
        const Color(0xFFF0ECE8),
        _muted,
        tr('Cancelled', 'Dibatalkan'),
      ),
      DemoMeetRequestStatus.completed => (
        const Color(0xFFE8F1FF),
        const Color(0xFF356AC3),
        tr('Completed', 'Selesai'),
      ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

String _clock(DateTime time) =>
    '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';

String _dateTime(DateTime time) => '${formatDemoDate(time)}, ${_clock(time)}';

/// Whether the talent has answered, in one line, for lists and the detail.
String meetBookingAnswerText(DemoMeetRequest request, {DateTime? now}) {
  switch (request.status) {
    case DemoMeetRequestStatus.pending:
      final answerBy = request.answerBy;
      final current = now ?? DateTime.now();
      if (answerBy != null && answerBy.isAfter(current)) {
        final minutes = (answerBy.difference(current).inSeconds / 60).ceil();
        return tr(
          'The talent has not answered yet ($minutes min left to answer).',
          'Talent belum menjawab (sisa $minutes menit untuk menjawab).',
        );
      }
      return tr('The talent has not answered yet.', 'Talent belum menjawab.');
    case DemoMeetRequestStatus.accepted:
    case DemoMeetRequestStatus.completed:
      return tr(
        'The talent accepted this schedule.',
        'Talent sudah menerima jadwal ini.',
      );
    case DemoMeetRequestStatus.rejected:
      return tr(
        'The talent rejected this schedule.',
        'Talent menolak jadwal ini.',
      );
    case DemoMeetRequestStatus.cancelled:
      return request.cancelReason == 'expired'
          ? tr(
              'The talent did not answer in time.',
              'Talent tidak menjawab tepat waktu.',
            )
          : tr('This schedule was cancelled.', 'Jadwal ini dibatalkan.');
  }
}

/// Every booking of the signed-in account, with any talent (or any user for
/// a talent), newest first; tap one for its full details.
class MeetBookingListScreen extends StatefulWidget {
  const MeetBookingListScreen({super.key, this.actions});

  final MeetBookingActions? actions;

  @override
  State<MeetBookingListScreen> createState() => _MeetBookingListScreenState();
}

class _MeetBookingListScreenState extends State<MeetBookingListScreen> {
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await demoScheduleStore.refresh();
    } catch (error) {
      _error = tr(
        'Could not load your schedules. Pull down to try again.',
        'Jadwal tidak bisa dimuat. Tarik ke bawah untuk mencoba lagi.',
      );
    }
    if (mounted) {
      setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isTalent = AuthSession.instance.role?.toLowerCase() == 'talent';
    return Scaffold(
      backgroundColor: _pageBackground,
      appBar: AppBar(
        title: Text(tr('All schedules', 'Semua Jadwal')),
        backgroundColor: _pageBackground,
        surfaceTintColor: Colors.transparent,
      ),
      body: ValueListenableBuilder<List<DemoMeetRequest>>(
        valueListenable: demoScheduleStore,
        builder: (context, value, _) {
          if (_loading && value.isEmpty) {
            return const SkeletonList(avatar: false, rows: 6);
          }
          // Waiting or upcoming first (soonest first), then history (newest).
          final open = value.where((request) => request.isOpen).toList()
            ..sort((a, b) => a.date.compareTo(b.date));
          final history = value.where((request) => !request.isOpen).toList()
            ..sort((a, b) => b.requestedAt.compareTo(a.requestedAt));
          return SkeletonRefresh(
            background: _pageBackground,
            skeleton: const SkeletonList(avatar: false, rows: 6),
            onRefresh: _load,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      _error!,
                      style: const TextStyle(color: Color(0xFFD54343)),
                    ),
                  ),
                if (value.isEmpty && _error == null)
                  Padding(
                    padding: const EdgeInsets.only(top: 80),
                    child: Center(
                      child: Text(
                        tr(
                          'No schedules submitted yet.',
                          'Belum ada jadwal yang diajukan.',
                        ),
                        style: const TextStyle(color: _muted),
                      ),
                    ),
                  ),
                if (open.isNotEmpty) ...[
                  _sectionTitle(tr('Active', 'Berjalan')),
                  for (final request in open)
                    _MeetBookingTile(
                      request: request,
                      isTalent: isTalent,
                      onTap: () => _openDetail(request),
                    ),
                ],
                if (history.isNotEmpty) ...[
                  _sectionTitle(tr('History', 'Riwayat')),
                  for (final request in history)
                    _MeetBookingTile(
                      request: request,
                      isTalent: isTalent,
                      onTap: () => _openDetail(request),
                    ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _sectionTitle(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 12, 4, 10),
    child: Text(
      text,
      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
    ),
  );

  void _openDetail(DemoMeetRequest request) {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => MeetBookingDetailScreen(
          bookingId: request.id,
          initial: request,
          actions: widget.actions,
        ),
      ),
    );
  }
}

class _MeetBookingTile extends StatelessWidget {
  const _MeetBookingTile({
    required this.request,
    required this.isTalent,
    required this.onTap,
  });

  final DemoMeetRequest request;
  final bool isTalent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        isTalent ? request.userName : request.hostName,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
                    ),
                    MeetBookingStatusBadge(status: request.status),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '${eventTypeLabel(request.eventType)} • ${request.dateLabel} • '
                  '${request.startTimeLabel} - ${request.endTimeLabel}',
                  style: const TextStyle(
                    color: Color(0xFF665E58),
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  meetBookingAnswerText(request),
                  style: const TextStyle(color: _muted, fontSize: 12),
                ),
                const SizedBox(height: 4),
                Text(
                  tr(
                    'Submitted ${_dateTime(request.requestedAt)} • See details',
                    'Dikirim ${_dateTime(request.requestedAt)} • Lihat detail',
                  ),
                  style: const TextStyle(
                    color: Color(0xFFB7791F),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Everything that was submitted for one booking, and whether the talent has
/// answered. Follows the latest data, so a talent's answer shows at once.
class MeetBookingDetailScreen extends StatefulWidget {
  const MeetBookingDetailScreen({
    super.key,
    required this.bookingId,
    this.initial,
    this.actions,
  });

  final String bookingId;
  final DemoMeetRequest? initial;
  final MeetBookingActions? actions;

  @override
  State<MeetBookingDetailScreen> createState() =>
      _MeetBookingDetailScreenState();
}

class _MeetBookingDetailScreenState extends State<MeetBookingDetailScreen> {
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _load();
    if (AuthSession.instance.role?.toLowerCase() == 'talent') {
      // Opened, e.g. from the notification: the bell stops counting it.
      meetLocalMarks.markSeen([widget.bookingId]);
    }
  }

  /// A user who opens the booking has read the talent's answer.
  void _markUserUpdateSeen() {
    if (AuthSession.instance.role?.toLowerCase() == 'talent') {
      return;
    }
    final request = _find(demoScheduleStore.value);
    if (request != null && request.isUserNotificationVisible) {
      meetLocalMarks.markSeen([meetUpdateMark(request)]);
    }
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      await demoScheduleStore.refresh();
    } catch (_) {
      // Shows what is known; pulling down tries again.
    }
    if (mounted) {
      setState(() => _loading = false);
      _markUserUpdateSeen();
    }
  }

  DemoMeetRequest? _find(List<DemoMeetRequest> list) {
    for (final request in list) {
      if (request.id == widget.bookingId) {
        return request;
      }
    }
    return widget.initial;
  }

  @override
  Widget build(BuildContext context) {
    final isTalent = AuthSession.instance.role?.toLowerCase() == 'talent';
    return Scaffold(
      backgroundColor: _pageBackground,
      appBar: AppBar(
        title: Text(tr('Schedule details', 'Detail Jadwal')),
        backgroundColor: _pageBackground,
        surfaceTintColor: Colors.transparent,
      ),
      body: ValueListenableBuilder<List<DemoMeetRequest>>(
        valueListenable: demoScheduleStore,
        builder: (context, value, _) {
          final request = _find(value);
          if (request == null) {
            return _loading
                ? const SkeletonPage()
                : Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(
                        tr(
                          'This schedule was not found.',
                          'Jadwal ini tidak ditemukan.',
                        ),
                        style: const TextStyle(color: _muted),
                      ),
                    ),
                  );
          }
          final actions = widget.actions?.call(context, request) ?? const [];
          return SkeletonRefresh(
            background: _pageBackground,
            skeleton: const SkeletonPage(),
            onRefresh: _load,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                _card([
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          isTalent ? request.userName : request.hostName,
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            color: _ink,
                          ),
                        ),
                      ),
                      MeetBookingStatusBadge(status: request.status),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _answerBanner(request),
                  const SizedBox(height: 10),
                  Text(
                    request.statusDescription,
                    style: const TextStyle(color: _muted, fontSize: 13),
                  ),
                  // The talent answers right here, e.g. after tapping the
                  // notification of a new request.
                  if (isTalent &&
                      request.status == DemoMeetRequestStatus.pending) ...[
                    const SizedBox(height: 14),
                    MeetAnswerButtons(
                      key: ValueKey(request.id),
                      request: request,
                    ),
                  ],
                ]),
                _card([
                  _sectionLabel(tr('Schedule', 'Jadwal')),
                  _row(
                    Icons.celebration_outlined,
                    tr('Event', 'Acara'),
                    eventTypeLabel(request.eventType),
                  ),
                  _row(
                    Icons.calendar_today_outlined,
                    tr('Date', 'Tanggal'),
                    request.dateLabel,
                  ),
                  _row(
                    Icons.schedule_rounded,
                    tr('Time', 'Waktu'),
                    '${request.startTimeLabel} - ${request.endTimeLabel} '
                    '(${request.durationLabel})',
                  ),
                  _row(
                    Icons.monetization_on_outlined,
                    tr('Price', 'Harga'),
                    request.coinsAmountLabel,
                  ),
                ]),
                _card([
                  _sectionLabel(tr('Meeting point', 'Titik temu')),
                  _row(
                    Icons.place_outlined,
                    tr('Address', 'Alamat'),
                    request.meetingAddress,
                  ),
                  if (request.landmark.isNotEmpty)
                    _row(
                      Icons.flag_outlined,
                      tr('Landmark', 'Patokan'),
                      request.landmark,
                    ),
                  if (request.mapsUrl.isNotEmpty) _mapsRow(request.mapsUrl),
                  if (request.dressStyle.isNotEmpty)
                    _row(
                      Icons.checkroom_outlined,
                      tr('Clothing', 'Jenis pakaian'),
                      dressStyleLabel(request.dressStyle),
                    ),
                  if (request.dressColor.isNotEmpty)
                    _row(
                      Icons.palette_outlined,
                      tr('Dress code colour', 'Warna dress code'),
                      request.dressColor,
                    ),
                  if (request.dressCode.isNotEmpty)
                    _row(
                      Icons.notes_rounded,
                      tr('Dress code details', 'Detail dress code'),
                      request.dressCode,
                    ),
                  const SizedBox(height: 4),
                  Text(
                    tr(
                      'Meet at the public meeting point. The talent comes by themselves; no pick-up.',
                      'Bertemu di titik temu tempat umum. Talent datang sendiri; tidak dijemput.',
                    ),
                    style: const TextStyle(color: _muted, fontSize: 12),
                  ),
                ]),
                _card([
                  _sectionLabel(tr('Timeline', 'Riwayat')),
                  _row(
                    Icons.send_outlined,
                    tr('Submitted', 'Dikirim'),
                    _dateTime(request.requestedAt),
                  ),
                  if (request.status == DemoMeetRequestStatus.pending &&
                      request.answerBy != null)
                    _row(
                      Icons.hourglass_bottom_rounded,
                      tr('Talent answers by', 'Batas jawaban talent'),
                      _dateTime(request.answerBy!),
                    ),
                  if (request.status == DemoMeetRequestStatus.accepted &&
                      request.cancelUntil != null)
                    _row(
                      Icons.event_busy_outlined,
                      tr('Can be cancelled until', 'Bisa dibatalkan sampai'),
                      _dateTime(request.cancelUntil!),
                    ),
                  if (request.chatOpensAt != null)
                    _row(
                      Icons.chat_bubble_outline_rounded,
                      tr('Meetup chat', 'Chat meetup'),
                      '${_dateTime(request.chatOpensAt!.toLocal())} - '
                      '${_dateTime(request.chatClosesAt!.toLocal())}',
                    ),
                ]),
                if (meetChatButton(context, request, isUser: !isTalent)
                    case final chat?)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: SizedBox(width: double.infinity, child: chat),
                  ),
                if (actions.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Wrap(
                      alignment: WrapAlignment.end,
                      spacing: 8,
                      runSpacing: 8,
                      children: actions,
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _answerBanner(DemoMeetRequest request) {
    final (background, color, icon) = switch (request.status) {
      DemoMeetRequestStatus.pending => (
        const Color(0xFFFFF7E6),
        const Color(0xFFB7791F),
        Icons.hourglass_top_rounded,
      ),
      DemoMeetRequestStatus.accepted || DemoMeetRequestStatus.completed => (
        const Color(0xFFE6F7EC),
        const Color(0xFF218C4F),
        Icons.check_circle_rounded,
      ),
      _ => (const Color(0xFFFFEDED), const Color(0xFFD54343), Icons.cancel),
    };
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              meetBookingAnswerText(request),
              style: TextStyle(color: color, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  Widget _card(List<Widget> children) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    ),
  );

  Widget _sectionLabel(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Text(
      text,
      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
    ),
  );

  Widget _row(IconData icon, String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        icon == Icons.monetization_on_outlined
            ? const CoinIcon(size: 18)
            : Icon(icon, size: 18, color: _muted),
        const SizedBox(width: 10),
        SizedBox(
          width: 110,
          child: Text(label, style: const TextStyle(color: _muted)),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(color: _ink, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );

  Widget _mapsRow(String url) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      children: [
        const Icon(Icons.map_outlined, size: 18, color: _muted),
        const SizedBox(width: 10),
        SizedBox(
          width: 110,
          child: Text(tr('Map', 'Peta'), style: const TextStyle(color: _muted)),
        ),
        Expanded(
          child: SelectableText(
            url,
            style: const TextStyle(fontSize: 12, color: Color(0xFF2B6CB0)),
          ),
        ),
        IconButton(
          tooltip: tr('Copy map link', 'Salin tautan peta'),
          icon: const Icon(Icons.copy_rounded, size: 18),
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: url));
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(tr('Map link copied', 'Tautan peta disalin')),
                ),
              );
            }
          },
        ),
      ],
    ),
  );
}

/// A tapped booking notification: opens that booking's details.
void openMeetBookingFromPush(String bookingId, {int attempt = 0}) {
  final navigator = MyApp.navigatorKey.currentState;
  if (navigator == null) {
    if (attempt < 50) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => openMeetBookingFromPush(bookingId, attempt: attempt + 1),
      );
    }
    return;
  }
  navigator.push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: '/meet-booking'),
      builder: (_) => bookingId.isEmpty
          ? const MeetBookingListScreen()
          : MeetBookingDetailScreen(bookingId: bookingId),
    ),
  );
}
