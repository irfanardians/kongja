import 'package:flutter/material.dart';

import '../../core/config/api_config.dart';
import '../../core/services/api_client.dart';
import '../../core/services/talent_agency_service.dart';
import 'talent_ui_shared.dart';
import '../../core/l10n/app_language.dart';
import '../shared/skeleton.dart';
import '../shared/tier_style.dart';
import '../user/user_ui_shared.dart' show UserGenderBadge;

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
            : tr(
                'Failed to load agency data. Check your connection.',
                'Gagal memuat data agensi. Periksa koneksi kamu.',
              ),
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
                : tr(
                    'Something went wrong. Please try again.',
                    'Terjadi kesalahan. Coba lagi.',
                  ),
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
            child: Text(tr('Cancel', 'Batal')),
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
      tr('Join ${invitation.agencyName}?', 'Gabung ${invitation.agencyName}?'),
      tr(
        'You will be listed as a talent of ${invitation.agencyName}. Earnings from your next sessions go to the agency, and the agency pays you. Coins you already have stay yours.',
        'Kamu akan tercatat sebagai talent ${invitation.agencyName}. '
            'Pendapatan dari sesi berikutnya masuk ke agensi, dan agensi '
            'yang membayarmu. Koin yang sudah kamu miliki tetap milikmu.',
      ),
      tr('Join', 'Gabung'),
    );
    if (!ok) return;
    await _run(
      invitation.id,
      () => _actions.accept(invitation.id),
      tr(
        'You have joined ${invitation.agencyName}.',
        'Kamu sekarang bergabung dengan ${invitation.agencyName}.',
      ),
    );
  }

  Future<void> _decline(TalentAgencyInvitation invitation) => _run(
    invitation.id,
    () => _actions.decline(invitation.id),
    tr(
      'Invitation from ${invitation.agencyName} declined.',
      'Undangan ${invitation.agencyName} ditolak.',
    ),
  );

  Future<void> _requestLeave(TalentCurrentAgency agency) async {
    final ok = await _confirm(
      tr(
        'Request to leave ${agency.name}?',
        'Ajukan keluar dari ${agency.name}?',
      ),
      tr(
        'Your request has been sent to ${agency.name}. You stay a member of the agency until the agency approves it.',
        'Permintaanmu dikirim ke ${agency.name}. Kamu tetap anggota agensi '
            'sampai agensi menyetujuinya.',
      ),
      tr('Request to leave', 'Ajukan keluar'),
    );
    if (!ok) return;
    await _run(
      'leave',
      () => _actions.requestLeave(),
      tr(
        'Leave request sent. Wait for the agency\'s approval.',
        'Permintaan keluar dikirim. Tunggu persetujuan agensi.',
      ),
    );
  }

  Future<void> _requestJoin() async {
    final code = _codeController.text.trim();
    if (code.isEmpty) return;
    FocusScope.of(context).unfocus();
    final sent = await _run(
      'join',
      () => _actions.requestJoin(code),
      tr(
        'Join request sent. Wait for the agency\'s approval.',
        'Permintaan bergabung dikirim. Tunggu persetujuan agensi.',
      ),
    );
    if (sent) _codeController.clear();
  }

  Future<void> _cancelRequest(TalentAgencyRequest request) async {
    final ok = await _confirm(
      request.isJoin
          ? tr('Cancel the join request?', 'Batalkan permintaan bergabung?')
          : tr('Cancel the leave request?', 'Batalkan permintaan keluar?'),
      request.isJoin
          ? tr(
              'Your request to ${request.agencyName} was cancelled.',
              'Permintaanmu ke ${request.agencyName} dibatalkan.',
            )
          : tr(
              'You stay a talent of ${request.agencyName}.',
              'Kamu tetap menjadi talent ${request.agencyName}.',
            ),
      tr('Cancel request', 'Batalkan permintaan'),
    );
    if (!ok) return;
    await _run(
      request.id,
      () => _actions.cancelRequest(request.id),
      tr('Request cancelled.', 'Permintaan dibatalkan.'),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: talentBg,
      appBar: AppBar(
        title: Text(tr('My agency', 'Agensi saya')),
        backgroundColor: talentBg,
        surfaceTintColor: Colors.transparent,
      ),
      body: SkeletonRefresh(
        background: talentBg,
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
        SizedBox(height: 16),
        SkeletonLines(lines: 4, lineHeight: 18),
        SizedBox(height: 24),
        SkeletonList(rows: 3, padding: EdgeInsets.zero),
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
            child: Text(tr('Try again', 'Coba lagi')),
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
      _sectionTitle(tr('Current agency', 'Agensi saat ini')),
      if (current != null)
        _currentCard(current, state?.pendingLeave)
      else if (pendingJoin != null)
        _pendingJoinCard(pendingJoin)
      else
        _noAgencyCard(),
      if (current != null && current.members.isNotEmpty) ...[
        const SizedBox(height: 20),
        _sectionTitle(
          tr(
            'Talents in ${current.name} (${current.members.length})',
            'Talent di ${current.name} (${current.members.length})',
          ),
        ),
        TalentSectionCard(
          child: Column(
            children: [
              for (final (index, member) in current.members.indexed) ...[
                if (index > 0) const Divider(height: 20),
                _memberTile(member),
              ],
            ],
          ),
        ),
      ],
      // A member needs no "no invitations yet": only real invitations show.
      if (current == null || invitations.isNotEmpty) ...[
        const SizedBox(height: 20),
        _sectionTitle(
          invitations.isEmpty
              ? tr('Invitations', 'Undangan')
              : tr(
                  'Invitations (${invitations.length})',
                  'Undangan (${invitations.length})',
                ),
        ),
        if (invitations.isEmpty)
          TalentSectionCard(
            child: Text(
              tr(
                'No invitations yet. Invitations from agencies appear here and are sent as notifications.',
                'Belum ada undangan. Undangan dari agensi akan muncul di sini '
                    'dan dikirim sebagai notifikasi.',
              ),
              style: TextStyle(color: Colors.grey.shade700),
            ),
          )
        else
          for (final invitation in invitations) ...[
            _invitationCard(invitation, blocked: current != null),
            const SizedBox(height: 12),
          ],
      ],
    ];
  }

  Widget _memberPhoto(TalentAgencyMember member, double size) {
    final url = ApiConfig.resolveExternalUrl(member.avatarUrl ?? '');
    final initial = Text(
      member.stageName.isEmpty ? '?' : member.stageName[0].toUpperCase(),
      style: TextStyle(
        fontSize: size * 0.4,
        fontWeight: FontWeight.w700,
        color: talentAmberDark,
      ),
    );
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      clipBehavior: Clip.antiAlias,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        color: Color(0xFFFDE7C8),
      ),
      child: url.isEmpty
          ? initial
          : Image.network(
              url,
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => initial,
            ),
    );
  }

  /// A long press on the photo shows it big, with the name under it.
  void _previewPhoto(TalentAgencyMember member) {
    final url = ApiConfig.resolveExternalUrl(member.avatarUrl ?? '');
    showDialog<void>(
      context: context,
      barrierColor: Colors.black87,
      builder: (context) => GestureDetector(
        key: const ValueKey('agency-member-preview'),
        onTap: () => Navigator.pop(context),
        child: Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Fits short and landscape screens too, the name stays visible.
              Flexible(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: AspectRatio(
                    aspectRatio: 3 / 4,
                    child: url.isEmpty
                        ? Container(
                            color: const Color(0xFFFDE7C8),
                            alignment: Alignment.center,
                            child: const Icon(
                              Icons.person_rounded,
                              size: 96,
                              color: talentAmberDark,
                            ),
                          )
                        : Image.network(
                            url,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => Container(
                              color: const Color(0xFFFDE7C8),
                              alignment: Alignment.center,
                              child: const Icon(
                                Icons.broken_image_outlined,
                                size: 64,
                                color: talentAmberDark,
                              ),
                            ),
                          ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                member.stageName,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _memberTile(TalentAgencyMember member) {
    final details = [
      if (member.age != null) tr('${member.age} years', '${member.age} tahun'),
      ?member.city,
    ].join(' · ');
    return Row(
      key: ValueKey('agency-member-${member.accountId}'),
      children: [
        GestureDetector(
          key: ValueKey('agency-member-photo-${member.accountId}'),
          onLongPress: () => _previewPhoto(member),
          child: _memberPhoto(member, 52),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      member.stageName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                  ),
                  if (member.isMe)
                    Text(
                      tr(' (you)', ' (kamu)'),
                      style: TextStyle(color: Colors.grey.shade600),
                    ),
                  const SizedBox(width: 6),
                  TierLogo(level: member.level, size: 18),
                ],
              ),
              const SizedBox(height: 3),
              Row(
                children: [
                  if (UserGenderBadge.hasIcon(member.gender)) ...[
                    UserGenderBadge(gender: member.gender, size: 18),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: Text(
                      details,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.grey.shade700,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 3),
              Row(
                children: [
                  const Icon(
                    Icons.star_rounded,
                    size: 16,
                    color: Color(0xFFF5A623),
                  ),
                  const SizedBox(width: 3),
                  Text(
                    member.reviewCount == 0
                        ? tr('No reviews yet', 'Belum ada ulasan')
                        : tr(
                            '${member.averageRating.toStringAsFixed(1)} (${member.reviewCount} reviews)',
                            '${member.averageRating.toStringAsFixed(1)} (${member.reviewCount} ulasan)',
                          ),
                    style: TextStyle(
                      color: Colors.grey.shade700,
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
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
        ? tr('Your join request was declined', 'Permintaan bergabungmu ditolak')
        : tr('Your leave request was declined', 'Permintaan keluarmu ditolak');
    final by = decision.decidedBy == 'admin'
        ? tr(' by the Kongja admin', ' oleh admin Kongja')
        : '';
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
                tr(
                  'You are a personal talent and not in an agency yet.',
                  'Kamu talent pribadi dan belum tergabung di agensi.',
                ),
                style: TextStyle(color: Colors.grey.shade700),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Text(
          tr('Have an agency referral code?', 'Punya kode referal agensi?'),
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
                  hintText: tr('Enter code', 'Masukkan kode'),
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
                  : Text(tr('Send', 'Kirim')),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          tr(
            'The agency needs to approve your request first.',
            'Agensi perlu menyetujui permintaanmu dulu.',
          ),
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
                    tr(
                      'Waiting for ${request.agencyName}\'s approval',
                      'Menunggu persetujuan ${request.agencyName}',
                    ),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  if (request.createdAt != null)
                    Text(
                      tr(
                        'Sent ${formatAgencyDate(request.createdAt!)}',
                        'Dikirim ${formatAgencyDate(request.createdAt!)}',
                      ),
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
            child: Text(tr('Cancel request', 'Batalkan permintaan')),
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
                        tr(
                          'Joined ${formatAgencyDate(agency.joinedAt!)}',
                          'Bergabung ${formatAgencyDate(agency.joinedAt!)}',
                        ),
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
              tr(
                'Earnings from your sessions go to ${agency.name}\'s balance. Payments to you are handled by the agency.',
                'Pendapatan dari sesimu masuk ke saldo ${agency.name}. '
                    'Pembayaran ke kamu diatur oleh agensi.',
              ),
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
                Expanded(
                  child: Text(
                    tr(
                      'Leave request waiting for the agency\'s approval',
                      'Permintaan keluar menunggu persetujuan agensi',
                    ),
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: _busyId != null ? null : () => _cancelRequest(leave),
                child: Text(tr('Cancel request', 'Batalkan permintaan')),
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
                label: Text(
                  tr(
                    'Request to leave the agency',
                    'Ajukan keluar dari agensi',
                  ),
                ),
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
              tr(
                'Valid until ${formatAgencyDate(invitation.expiresAt!)}',
                'Berlaku sampai ${formatAgencyDate(invitation.expiresAt!)}',
              ),
              style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
            ),
          ],
          if (blocked) ...[
            const SizedBox(height: 8),
            Text(
              tr(
                'Leave your current agency first to accept this invitation.',
                'Keluar dulu dari agensimu sekarang untuk menerima undangan ini.',
              ),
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
                  child: Text(tr('Decline', 'Tolak')),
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
                      : Text(tr('Accept', 'Terima')),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

List<String> get _months => monthNamesShort;

String formatAgencyDate(DateTime date) =>
    '${date.day} ${_months[date.month - 1]} ${date.year}';
