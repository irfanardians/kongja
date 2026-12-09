import 'package:flutter/material.dart';

import '../../core/services/api_client.dart';
import '../../core/services/talent_agency_service.dart';
import 'talent_ui_shared.dart';

/// The talent's agency: the one they belong to, invitations, and join or
/// leave requests waiting for the agency.
class TalentAgencyScreen extends StatefulWidget {
  const TalentAgencyScreen({super.key, this.loader, this.actions});

  /// Injectable for tests.
  final Future<TalentAgencyState> Function()? loader;
  final TalentAgencyActions? actions;

  @override
  State<TalentAgencyScreen> createState() => _TalentAgencyScreenState();
}

/// What the screen can do, replaceable in tests.
class TalentAgencyActions {
  const TalentAgencyActions({
    this.accept = TalentAgencyService.accept,
    this.decline = TalentAgencyService.decline,
    this.requestLeave = TalentAgencyService.requestLeave,
    this.requestJoin = TalentAgencyService.requestJoin,
    this.cancelRequest = TalentAgencyService.cancelRequest,
  });

  final Future<void> Function(String id) accept;
  final Future<void> Function(String id) decline;
  final Future<void> Function([String message]) requestLeave;
  final Future<void> Function(String referralCode) requestJoin;
  final Future<void> Function(String requestId) cancelRequest;
}

class _TalentAgencyScreenState extends State<TalentAgencyScreen> {
  TalentAgencyState? _state;
  String? _error;
  bool _loading = true;
  String? _busyId;
  final _codeController = TextEditingController();

  TalentAgencyActions get _actions =>
      widget.actions ?? const TalentAgencyActions();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final state = await (widget.loader ?? TalentAgencyService.load)();
      if (!mounted) return;
      setState(() => _state = state);
    } catch (error) {
      if (!mounted) return;
      setState(
        () => _error = error is ApiClientException
            ? error.message
            : 'Gagal memuat data agency. Periksa koneksi kamu.',
      );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<bool> _run(
    String busyId,
    Future<void> Function() action,
    String success,
  ) async {
    setState(() => _busyId = busyId);
    try {
      await action();
      if (!mounted) return true;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(success)));
      await _load();
      return true;
    } catch (error) {
      if (!mounted) return false;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error is ApiClientException
                ? error.message
                : 'Terjadi kesalahan. Coba lagi.',
          ),
        ),
      );
      await _load();
      return false;
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<bool> _confirm(String title, String body, String action) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: talentAmberDark),
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  Future<void> _accept(TalentAgencyInvitation invitation) async {
    final ok = await _confirm(
      'Gabung ${invitation.agencyName}?',
      'Kamu akan tercatat sebagai talent ${invitation.agencyName}. '
          'Pendapatan dari sesi berikutnya masuk ke agency, dan agency '
          'yang membayarmu. Koin yang sudah kamu miliki tetap milikmu.',
      'Gabung',
    );
    if (!ok) return;
    await _run(
      invitation.id,
      () => _actions.accept(invitation.id),
      'Kamu sekarang bergabung dengan ${invitation.agencyName}.',
    );
  }

  Future<void> _decline(TalentAgencyInvitation invitation) => _run(
    invitation.id,
    () => _actions.decline(invitation.id),
    'Undangan ${invitation.agencyName} ditolak.',
  );

  Future<void> _requestLeave(TalentCurrentAgency agency) async {
    final ok = await _confirm(
      'Ajukan keluar dari ${agency.name}?',
      'Permintaanmu dikirim ke ${agency.name}. Kamu tetap anggota agency '
          'sampai agency menyetujuinya.',
      'Ajukan keluar',
    );
    if (!ok) return;
    await _run(
      'leave',
      () => _actions.requestLeave(),
      'Permintaan keluar dikirim. Tunggu persetujuan agency.',
    );
  }

  Future<void> _requestJoin() async {
    final code = _codeController.text.trim();
    if (code.isEmpty) return;
    FocusScope.of(context).unfocus();
    final sent = await _run(
      'join',
      () => _actions.requestJoin(code),
      'Permintaan bergabung dikirim. Tunggu persetujuan agency.',
    );
    if (sent) _codeController.clear();
  }

  Future<void> _cancelRequest(TalentAgencyRequest request) async {
    final ok = await _confirm(
      request.isJoin
          ? 'Batalkan permintaan bergabung?'
          : 'Batalkan permintaan keluar?',
      request.isJoin
          ? 'Permintaanmu ke ${request.agencyName} dibatalkan.'
          : 'Kamu tetap menjadi talent ${request.agencyName}.',
      'Batalkan permintaan',
    );
    if (!ok) return;
    await _run(
      request.id,
      () => _actions.cancelRequest(request.id),
      'Permintaan dibatalkan.',
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: talentBg,
      appBar: AppBar(
        title: const Text('Agency saya'),
        backgroundColor: talentBg,
        surfaceTintColor: Colors.transparent,
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: _children(),
        ),
      ),
    );
  }

  List<Widget> _children() {
    final state = _state;
    if (_loading && state == null) {
      return const [
        SizedBox(height: 120),
        Center(child: CircularProgressIndicator()),
      ];
    }
    if (_error != null && state == null) {
      return [
        const SizedBox(height: 80),
        Icon(Icons.cloud_off_rounded, size: 48, color: Colors.grey.shade500),
        const SizedBox(height: 12),
        Text(_error!, textAlign: TextAlign.center),
        const SizedBox(height: 12),
        Center(
          child: OutlinedButton(
            onPressed: _load,
            child: const Text('Coba lagi'),
          ),
        ),
      ];
    }
    final current = state?.current;
    final invitations = state?.invitations ?? const [];
    final pendingJoin = state?.pendingJoin;
    final decision = state?.lastDecision;
    return [
      if (decision != null && decision.isRejected) ...[
        _decisionBanner(decision),
        const SizedBox(height: 16),
      ],
      _sectionTitle('Agency saat ini'),
      if (current != null)
        _currentCard(current, state?.pendingLeave)
      else if (pendingJoin != null)
        _pendingJoinCard(pendingJoin)
      else
        _noAgencyCard(),
      const SizedBox(height: 20),
      _sectionTitle(
        invitations.isEmpty ? 'Undangan' : 'Undangan (${invitations.length})',
      ),
      if (invitations.isEmpty)
        TalentSectionCard(
          child: Text(
            'Belum ada undangan. Undangan dari agency akan muncul di sini '
            'dan dikirim sebagai notifikasi.',
            style: TextStyle(color: Colors.grey.shade700),
          ),
        )
      else
        for (final invitation in invitations) ...[
          _invitationCard(invitation, blocked: current != null),
          const SizedBox(height: 12),
        ],
    ];
  }

  Widget _sectionTitle(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8, left: 4),
    child: Text(
      text,
      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
    ),
  );

  Widget _decisionBanner(TalentAgencyDecision decision) {
    final what = decision.kind == 'join'
        ? 'Permintaan bergabungmu ditolak'
        : 'Permintaan keluarmu ditolak';
    final by = decision.decidedBy == 'admin' ? ' oleh admin Kongja' : '';
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFDECEA),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline_rounded, color: Colors.red.shade700),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              decision.note == null
                  ? '$what$by.'
                  : '$what$by: "${decision.note}"',
              style: TextStyle(color: Colors.red.shade900),
            ),
          ),
        ],
      ),
    );
  }

  Widget _noAgencyCard() => TalentSectionCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            CircleAvatar(
              backgroundColor: Colors.grey.shade200,
              child: Icon(Icons.business_outlined, color: Colors.grey.shade600),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Kamu talent personal dan belum tergabung di agency.',
                style: TextStyle(color: Colors.grey.shade700),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        const Text(
          'Punya kode referral agency?',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey('agency-referral-input'),
                controller: _codeController,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => _requestJoin(),
                decoration: InputDecoration(
                  hintText: 'Masukkan kode',
                  isDense: true,
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: talentAmberDark),
              onPressed: _busyId != null ? null : _requestJoin,
              child: _busyId == 'join'
                  ? const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text('Kirim'),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          'Agency perlu menyetujui permintaanmu dulu.',
          style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
        ),
      ],
    ),
  );

  Widget _pendingJoinCard(TalentAgencyRequest request) => TalentSectionCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const CircleAvatar(
              backgroundColor: Color(0xFFFFF3E0),
              child: Icon(Icons.hourglass_top_rounded, color: talentAmberDark),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Menunggu persetujuan ${request.agencyName}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  if (request.createdAt != null)
                    Text(
                      'Dikirim ${formatAgencyDate(request.createdAt!)}',
                      style: TextStyle(
                        color: Colors.grey.shade600,
                        fontSize: 12,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: _busyId != null ? null : () => _cancelRequest(request),
            child: const Text('Batalkan permintaan'),
          ),
        ),
      ],
    ),
  );

  Widget _currentCard(TalentCurrentAgency agency, TalentAgencyRequest? leave) {
    final place = [agency.city, agency.country].whereType<String>().join(', ');
    return TalentSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const CircleAvatar(
                backgroundColor: Color(0xFFFDE7C8),
                child: Icon(Icons.business_rounded, color: talentAmberDark),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      agency.name,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                      ),
                    ),
                    if (place.isNotEmpty)
                      Text(
                        place,
                        style: TextStyle(color: Colors.grey.shade600),
                      ),
                    if (agency.joinedAt != null)
                      Text(
                        'Bergabung ${formatAgencyDate(agency.joinedAt!)}',
                        style: TextStyle(
                          color: Colors.grey.shade600,
                          fontSize: 12,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF8EC),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              'Pendapatan dari sesimu masuk ke saldo ${agency.name}. '
              'Pembayaran ke kamu diatur oleh agency.',
              style: TextStyle(color: Colors.brown.shade700, fontSize: 12.5),
            ),
          ),
          const SizedBox(height: 12),
          if (leave != null) ...[
            Row(
              children: [
                const Icon(
                  Icons.hourglass_top_rounded,
                  size: 18,
                  color: talentAmberDark,
                ),
                const SizedBox(width: 6),
                const Expanded(
                  child: Text(
                    'Permintaan keluar menunggu persetujuan agency',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: _busyId != null ? null : () => _cancelRequest(leave),
                child: const Text('Batalkan permintaan'),
              ),
            ),
          ] else
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.red.shade700,
                  side: BorderSide(color: Colors.red.shade200),
                ),
                onPressed: _busyId != null ? null : () => _requestLeave(agency),
                icon: _busyId == 'leave'
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.logout_rounded, size: 18),
                label: const Text('Ajukan keluar dari agency'),
              ),
            ),
        ],
      ),
    );
  }

  Widget _invitationCard(
    TalentAgencyInvitation invitation, {
    required bool blocked,
  }) {
    final place = [
      invitation.agencyCity,
      invitation.agencyCountry,
    ].whereType<String>().join(', ');
    final busy = _busyId == invitation.id;
    return TalentSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            invitation.agencyName,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
          ),
          if (place.isNotEmpty)
            Text(place, style: TextStyle(color: Colors.grey.shade600)),
          if (invitation.message != null) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF3E0),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text('"${invitation.message}"'),
            ),
          ],
          if (invitation.expiresAt != null) ...[
            const SizedBox(height: 8),
            Text(
              'Berlaku sampai ${formatAgencyDate(invitation.expiresAt!)}',
              style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
            ),
          ],
          if (blocked) ...[
            const SizedBox(height: 8),
            Text(
              'Keluar dulu dari agency-mu sekarang untuk menerima undangan ini.',
              style: TextStyle(color: Colors.red.shade700, fontSize: 12),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _busyId != null
                      ? null
                      : () => _decline(invitation),
                  child: const Text('Tolak'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: talentAmberDark,
                  ),
                  onPressed: _busyId != null || blocked
                      ? null
                      : () => _accept(invitation),
                  child: busy
                      ? const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text('Terima'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'Mei',
  'Jun',
  'Jul',
  'Agu',
  'Sep',
  'Okt',
  'Nov',
  'Des',
];

String formatAgencyDate(DateTime date) =>
    '${date.day} ${_months[date.month - 1]} ${date.year}';
