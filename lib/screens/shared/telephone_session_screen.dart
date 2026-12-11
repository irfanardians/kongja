import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/config/api_config.dart';
import '../../core/auth/auth_session.dart';
import '../../core/services/call_tones.dart';
import '../../core/services/ongoing_call.dart';
import '../../core/services/call_audio.dart';
import '../../core/services/telephone_livekit_service.dart';
import '../../core/services/telephone_session_service.dart';
import 'call_chrome.dart';
import 'extension_prompt.dart';
import 'session_billing.dart';
import 'slide_to_answer.dart';
import '../../core/l10n/app_language.dart';
import 'skeleton.dart';
import '../../core/services/auth_service.dart';
import '../../core/services/session_extension.dart';

class TelephoneSessionScreen extends StatefulWidget {
  const TelephoneSessionScreen({
    super.key,
    required this.roomId,
    required this.fallbackPeerName,
    required this.fallbackPeerAvatar,
  });

  final String roomId;
  final String fallbackPeerName;
  final String fallbackPeerAvatar;

  @override
  State<TelephoneSessionScreen> createState() => _TelephoneSessionScreenState();
}

class _TelephoneSessionScreenState extends State<TelephoneSessionScreen> {
  TelephoneSessionDetail? _session;
  bool _isLoading = true;
  bool _isSubmitting = false;
  String _errorMessage = '';
  String _callBanner = '';
  Timer? _ticker;
  StreamSubscription<TelephoneCallEvent>? _callEventSubscription;
  StreamSubscription<TelephoneLiveKitStatus>? _liveKitSubscription;
  TelephoneLiveKitStatus _liveKitStatus =
      TelephoneLiveKitService.instance.status;
  bool _extensionOffered = false;

  /// The request for more time the talent was already asked about.
  final CallChrome _chrome = CallChrome();

  bool get _isUser =>
      (AuthSession.instance.role?.trim().toLowerCase() ?? 'user') != 'talent';

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) {
        setState(() {});
        _maybeOfferExtension();
        _maybeAskTalentToExtend();
      }
    });
    _callEventSubscription = TelephoneSessionService.realtime.eventStream
        .listen(_handleCallEvent);
    _liveKitSubscription = TelephoneLiveKitService.instance.statusStream.listen(
      (status) {
        if (!mounted) {
          return;
        }
        setState(() {
          _liveKitStatus = status;
        });
      },
    );
    unawaited(
      TelephoneSessionService.realtime.ensureRoomSubscription(widget.roomId),
    );
    unawaited(_loadSession(forceRefresh: true));
  }

  @override
  void dispose() {
    unawaited(CallTones.instance.stop());
    unawaited(OngoingCall.stop(widget.roomId));
    _ticker?.cancel();
    _callEventSubscription?.cancel();
    _liveKitSubscription?.cancel();
    unawaited(TelephoneLiveKitService.instance.disconnect());
    super.dispose();
  }

  void _handleCallEvent(TelephoneCallEvent event) {
    if (event.roomId.isNotEmpty && event.roomId != widget.roomId) {
      return;
    }

    if (!mounted) {
      return;
    }

    setState(() {
      _callBanner = switch (event.event) {
        'call_ringing' =>
          _isUser
              ? tr('Calling the talent...', 'Memanggil talent...')
              : tr('Incoming call', 'Panggilan masuk'),
        'call_accepted' => tr('Call connected', 'Panggilan tersambung'),
        'call_rejected' => tr('Call declined', 'Panggilan ditolak'),
        'call_missed' => tr(
          'The call was not answered. No coins were used.',
          'Panggilan tidak dijawab. Koin tidak terpakai.',
        ),
        'call_ended' => tr(
          'Call closed. The remaining time is saved.',
          'Panggilan ditutup. Sisa waktu tetap tersimpan.',
        ),
        'call_auto_ended' => tr(
          'Session finished automatically',
          'Sesi selesai otomatis',
        ),
        'call_transaction_completed' => tr(
          'Transaction finished',
          'Transaksi selesai',
        ),
        'call_extended' => tr(
          'The talent accepted. One more hour was added.',
          'Talent menyetujui. Waktu bertambah 1 jam.',
        ),
        'call_extension_requested' =>
          _isUser
              ? tr(
                  'Waiting for the talent to accept more time...',
                  'Menunggu talent menyetujui tambahan waktu...',
                )
              : tr(
                  'The user asks for more time',
                  'Pengguna meminta tambahan waktu',
                ),
        'call_extension_rejected' => tr(
          'The talent cannot add more time. The session ends as planned.',
          'Talent tidak bisa menambah waktu. Sesi berakhir sesuai jadwal.',
        ),
        'call_extension_failed' => tr(
          'Not enough coins, so no time was added.',
          'Koin tidak cukup, jadi waktu tidak ditambah.',
        ),
        'call_reported' => tr(
          'Session reported and under review',
          'Sesi dilaporkan dan sedang ditinjau',
        ),
        'connect_error' => tr(
          'Realtime call connection failed',
          'Koneksi waktu nyata telepon gagal',
        ),
        _ => _callBanner,
      };
    });

    if (const {
      'call_rejected',
      'call_missed',
      'call_ended',
      'call_auto_ended',
      'call_transaction_completed',
      'call_reported',
    }.contains(event.event)) {
      unawaited(TelephoneLiveKitService.instance.disconnect());
    }

    unawaited(_loadSession(forceRefresh: true));
  }

  Future<void> _loadSession({bool forceRefresh = false}) async {
    setState(() {
      _isLoading = true;
      _errorMessage = '';
    });

    try {
      final session = await TelephoneSessionService.getSessionDetail(
        widget.roomId,
        forceRefresh: forceRefresh,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _session = session;
      });
      unawaited(_syncLiveKit(session));
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _errorMessage = error.toString();
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  /// Runs a server action first. The media connection follows the new state,
  /// because the server only gives media access to a ringing or connected call.
  Future<void> _runAction(
    Future<TelephoneSessionDetail> Function(String roomId) action,
  ) async {
    setState(() {
      _isSubmitting = true;
      _errorMessage = '';
    });

    try {
      final session = await action(widget.roomId);
      if (!mounted) {
        return;
      }
      setState(() {
        _session = session;
      });
      unawaited(_syncLiveKit(session));
    } on NotEnoughCoinsException {
      if (!mounted) {
        return;
      }
      if (_isUser) {
        await showNotEnoughCoinsDialog(context);
      } else {
        setState(() {
          _errorMessage = tr(
            'The user no longer has enough coins. No time was added.',
            'Koin pengguna tidak cukup lagi. Waktu tidak ditambah.',
          );
        });
      }
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _errorMessage = error.toString();
      });
    } finally {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
        });
      }
    }
  }

  Future<void> _syncLiveKit(TelephoneSessionDetail session) async {
    unawaited(
      CallTones.instance.play(
        CallTones.toneFor(callStatus: session.callStatus, isCaller: _isUser),
      ),
    );
    final callStatus = session.callStatus.trim().toLowerCase();
    if (callStatus != 'ongoing') {
      unawaited(OngoingCall.stop(widget.roomId));
    }
    final shouldConnect =
        session.liveKit.enabled &&
        (callStatus == 'ongoing' || (_isUser && callStatus == 'ringing'));

    if (!shouldConnect) {
      await TelephoneLiveKitService.instance.disconnect();
      return;
    }

    try {
      await TelephoneLiveKitService.instance.ensureConnected(session);
      // Keeps the microphone on while the app is out of
      // sight (app switcher, another app), like WhatsApp.
      if (callStatus == 'ongoing' && mounted) {
        unawaited(
          OngoingCall.start(
            roomId: widget.roomId,
            isVideo: false,
            peerName: session.counterpartName,
          ),
        );
      }
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _errorMessage = error.toString();
      });
    }
  }

  /// Talent: asks once per request whether to accept one more hour.
  void _maybeAskTalentToExtend() {
    final session = _session;
    final request = session?.extensionRequest;
    if (session == null ||
        _isUser ||
        _isSubmitting ||
        !session.canAnswerExtension ||
        request == null ||
        !request.isPending ||
        !ExtensionPrompt.markAsked(session.roomId, request.key)) {
      return;
    }
    unawaited(_answerExtension());
  }

  /// Talent: [accept] null asks first.
  Future<void> _answerExtension({bool? accept}) async {
    final session = _session;
    final request = session?.extensionRequest;
    if (session == null || request == null || !request.isPending) {
      return;
    }
    final decision =
        accept ??
        await askAcceptExtension(
          context,
          minutes: (session.billing.packageDurationSeconds / 60).round(),
          coins: request.coinAmount,
        );
    if (decision == null || !mounted) {
      return;
    }
    await _runAction((roomId) async {
      if (decision) {
        await SessionExtensionService.accept(roomId);
      } else {
        await SessionExtensionService.reject(roomId);
      }
      return TelephoneSessionService.getSessionDetail(
        roomId,
        forceRefresh: true,
      );
    });
  }

  /// Offers one more hour once, when [extensionOfferSeconds] are left.
  void _maybeOfferExtension() {
    final session = _session;
    if (session == null || !_isUser || _isSubmitting) {
      return;
    }
    if (!shouldOfferExtension(session)) {
      // Reset after an extension, so the next package gets its own offer.
      _extensionOffered = false;
      return;
    }
    if (_extensionOffered ||
        session.callStatus.trim().toLowerCase() != 'ongoing') {
      return;
    }
    _extensionOffered = true;
    unawaited(_extend());
  }

  Future<void> _extend() async {
    final price = _session?.billing.packageCoinAmount;
    final minutes = ((_session?.billing.packageDurationSeconds ?? 3600) / 60)
        .round();
    if (price == null) {
      return;
    }
    final confirmed = await confirmExtendSession(
      context,
      price: price,
      minutes: minutes,
    );
    if (!confirmed || !mounted) {
      return;
    }
    await _runAction((roomId) async {
      await SessionExtensionService.request(roomId, expectedCoinAmount: price);
      return TelephoneSessionService.getSessionDetail(
        roomId,
        forceRefresh: true,
      );
    });
  }

  Future<void> _finish() async {
    final session = _session;
    if (session == null) {
      return;
    }
    final confirmed = await confirmFinishSession(
      context,
      coinsHeld: session.billing.coinsHeld,
      remainingSeconds: liveRemainingSeconds(session),
    );
    if (confirmed && mounted) {
      await _runAction(TelephoneSessionService.endTransaction);
    }
  }

  Future<void> _report() async {
    final sent = await showSessionReportDialog(
      context,
      onSubmit: (reason, details) => TelephoneSessionService.report(
        widget.roomId,
        reason: reason,
        details: details,
      ),
    );
    if (sent && mounted) {
      unawaited(_loadSession(forceRefresh: true));
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    final peerName = session?.counterpartName.trim().isNotEmpty == true
        ? session!.counterpartName
        : widget.fallbackPeerName;
    final peerAvatar = session?.counterpartAvatarUrl.trim().isNotEmpty == true
        ? session!.counterpartAvatarUrl
        : widget.fallbackPeerAvatar;
    final primaryAction = _primaryAction(session);
    final secondaryActions = _secondaryActions(session);
    // Only a running call hides its information.
    final canHide = session?.callStatus.trim().toLowerCase() == 'ongoing';
    final showChrome = !_chrome.isHidden(canHide: canHide);

    // Dark to the very bottom, also where the controls fade out.
    return Scaffold(
      backgroundColor: const Color(0xFF040507),
      body: _isLoading && session == null
          ? const SafeArea(child: SkeletonList(rows: 4, dark: true))
          : CallChromeArea(
              chrome: _chrome,
              canHide: canHide,
              onChanged: () => setState(() {}),
              child: Column(
                children: [
                  Expanded(
                    child: Container(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0xFF11192A), Color(0xFF040507)],
                        ),
                      ),
                      child: SafeArea(
                        bottom: false,
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(22, 8, 22, 28),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              CallChromeFade(
                                visible: showChrome,
                                child: Row(
                                  children: [
                                    _TopIconButton(
                                      icon: Icons.arrow_back_rounded,
                                      onPressed: () =>
                                          Navigator.of(context).maybePop(),
                                    ),
                                    const Spacer(),
                                    _TopIconButton(
                                      icon: Icons.refresh_rounded,
                                      onPressed: _isLoading || _isSubmitting
                                          ? null
                                          : () => _loadSession(
                                              forceRefresh: true,
                                            ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 26),
                              _CallHero(
                                name: peerName,
                                avatarUrl: peerAvatar,
                                statusLabel: sessionStatusLabel(
                                  session,
                                  isUser: _isUser,
                                ),
                                timerLabel: _ongoingDeadlineLabel(session),
                              ),
                              const SizedBox(height: 22),
                              CallChromeFade(
                                visible: showChrome,
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Wrap(
                                      alignment: WrapAlignment.center,
                                      spacing: 10,
                                      runSpacing: 10,
                                      children: [
                                        _StatusPill(
                                          label: 'Status',
                                          value: sessionStatusLabel(
                                            session,
                                            isUser: _isUser,
                                          ),
                                        ),
                                        _StatusPill(
                                          label: tr('Time left', 'Sisa waktu'),
                                          value: formatCallDuration(
                                            session == null
                                                ? 0
                                                : liveRemainingSeconds(session),
                                          ),
                                        ),
                                        // Shows whether the voice connection itself
                                        // works, separate from the call status.
                                        if (_liveKitStatus.state !=
                                            TelephoneLiveKitConnectionState
                                                .idle)
                                          _StatusPill(
                                            label: 'Audio',
                                            value: _liveKitStatus.label,
                                          ),
                                      ],
                                    ),
                                    if (session != null) ...[
                                      const SizedBox(height: 18),
                                      SessionBillingPanel(
                                        session: session,
                                        isUser: _isUser,
                                        isSubmitting: _isSubmitting,
                                        onExtend: _extend,
                                        onFinish: _finish,
                                        onReport: _report,
                                        onAcceptExtension: () =>
                                            _answerExtension(accept: true),
                                        onRejectExtension: () =>
                                            _answerExtension(accept: false),
                                      ),
                                    ],
                                    const SizedBox(height: 22),
                                    if (_callBanner.isNotEmpty) ...[
                                      const SizedBox(height: 14),
                                      _MessageCard(
                                        message: _callBanner,
                                        color: const Color(0xFF19E490),
                                      ),
                                    ],
                                    if (_errorMessage.isNotEmpty) ...[
                                      const SizedBox(height: 14),
                                      _MessageCard(
                                        message: _errorMessage,
                                        color: const Color(0xFFFF8088),
                                      ),
                                    ],
                                    if (secondaryActions.isNotEmpty) ...[
                                      const SizedBox(height: 18),
                                      Wrap(
                                        spacing: 10,
                                        runSpacing: 10,
                                        children: secondaryActions,
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  CallChromeFade(
                    visible: showChrome,
                    child: _BottomControls(
                      microphoneEnabled:
                          TelephoneLiveKitService.instance.wantsMicrophone,
                      output: TelephoneLiveKitService.instance.audioOutput,
                      onToggleMicrophone: _isSubmitting
                          ? null
                          : () => TelephoneLiveKitService.instance
                                .toggleMicrophone(),
                      onToggleSpeaker: _isSubmitting
                          ? null
                          : () => TelephoneLiveKitService.instance
                                .toggleSpeaker(),
                      onPickOutput: _isSubmitting ? null : _pickAudioOutput,
                      primaryAction: primaryAction,
                      isIncoming: session?.canAccept == true,
                      onAnswer: _isSubmitting
                          ? null
                          : () => _runAction(TelephoneSessionService.accept),
                      onReject: _isSubmitting || session?.canReject != true
                          ? null
                          : () => _runAction(TelephoneSessionService.reject),
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  /// Long press on the speaker button: choose speaker, earpiece or headset.
  Future<void> _pickAudioOutput() async {
    final service = TelephoneLiveKitService.instance;
    final choice = await showCallAudioOutputPicker(
      context,
      current: service.audioOutput,
    );
    if (choice != null) {
      await service.setOutput(choice);
    }
  }

  _PrimaryAction _primaryAction(TelephoneSessionDetail? session) {
    if (session == null) {
      return _PrimaryAction(
        icon: Icons.hourglass_empty_rounded,
        label: tr('Loading', 'Memuat'),
        backgroundColor: Color(0xFF9BA3B3),
      );
    }

    if (session.canAccept) {
      return _PrimaryAction(
        icon: Icons.call_rounded,
        label: tr('Answer', 'Angkat'),
        backgroundColor: const Color(0xFF18B26A),
        onPressed: _isSubmitting
            ? null
            : () => _runAction(TelephoneSessionService.accept),
      );
    }

    if (session.canEnd) {
      return _PrimaryAction(
        icon: Icons.call_end_rounded,
        label: tr('End call', 'Akhiri panggilan'),
        backgroundColor: const Color(0xFFFF2D3F),
        onPressed: _isSubmitting
            ? null
            : () => _runAction(TelephoneSessionService.endCall),
      );
    }

    if (session.canRing) {
      return _PrimaryAction(
        icon: Icons.call_rounded,
        label: tr('Call', 'Telepon'),
        backgroundColor: const Color(0xFF18B26A),
        onPressed: _isSubmitting
            ? null
            : () => _runAction(TelephoneSessionService.ring),
      );
    }

    return _PrimaryAction(
      icon: Icons.phone_disabled_rounded,
      label: _isUser
          ? tr('Not available', 'Tidak tersedia')
          : tr('Waiting', 'Menunggu'),
      backgroundColor: const Color(0xFFB7BDC8),
    );
  }

  List<Widget> _secondaryActions(TelephoneSessionDetail? session) {
    // While ringing on this phone, Tolak sits next to the answer slider.
    if (session == null || !session.canReject || session.canAccept) {
      return const [];
    }

    return [
      _SecondaryActionChip(
        icon: Icons.call_end_rounded,
        label: tr('Decline', 'Tolak'),
        onPressed: _isSubmitting
            ? null
            : () => _runAction(TelephoneSessionService.reject),
      ),
    ];
  }

  String _ongoingDeadlineLabel(TelephoneSessionDetail? session) {
    if (session == null ||
        session.callStatus.trim().toLowerCase() != 'ongoing') {
      return '00:00:00';
    }
    return formatCallDuration(liveRemainingSeconds(session));
  }
}

class _PrimaryAction {
  const _PrimaryAction({
    required this.icon,
    required this.label,
    required this.backgroundColor,
    this.onPressed,
  });

  final IconData icon;
  final String label;
  final Color backgroundColor;
  final VoidCallback? onPressed;
}

/// The other person's photo, or a person icon when there is none or it
/// cannot be loaded.
class _CallAvatarImage extends StatelessWidget {
  const _CallAvatarImage({required this.url});

  final String url;

  static const _placeholder = Center(
    child: Icon(Icons.person_outline_rounded, size: 84, color: Colors.white),
  );

  @override
  Widget build(BuildContext context) {
    if (url.isEmpty) {
      return _placeholder;
    }
    return Image.network(
      url,
      key: const Key('call-peer-photo'),
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      errorBuilder: (_, _, _) => _placeholder,
    );
  }
}

class _CallHero extends StatelessWidget {
  const _CallHero({
    required this.name,
    required this.avatarUrl,
    required this.statusLabel,
    required this.timerLabel,
  });

  final String name;
  final String avatarUrl;
  final String statusLabel;
  final String timerLabel;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          width: 188,
          height: 188,
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF5874FF), Color(0xFF8C2DFF)],
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: ClipOval(
              child: _CallAvatarImage(
                url: ApiConfig.resolveExternalUrl(avatarUrl),
              ),
            ),
          ),
        ),
        const SizedBox(height: 24),
        Text(
          name,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 30,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.6,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          statusLabel,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Color(0xFF16E08C),
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 18),
        Text(
          timerLabel,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 28,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }
}

class _TopIconButton extends StatelessWidget {
  const _TopIconButton({required this.icon, this.onPressed});

  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.07),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onPressed,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Icon(icon, color: Colors.white),
        ),
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: RichText(
        text: TextSpan(
          style: const TextStyle(fontFamily: 'inherit'),
          children: [
            TextSpan(
              text: '$label: ',
              style: const TextStyle(
                color: Color(0xFF939CB0),
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
            TextSpan(
              text: value,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MessageCard extends StatelessWidget {
  const _MessageCard({required this.message, required this.color});

  final String message;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Text(
        message,
        style: TextStyle(
          color: color,
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _SecondaryActionChip extends StatelessWidget {
  const _SecondaryActionChip({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return FilledButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 18),
      label: Text(label),
      style: FilledButton.styleFrom(
        backgroundColor: const Color(0xFFE5484D),
        foregroundColor: Colors.white,
        disabledBackgroundColor: const Color(0x59E5484D),
        disabledForegroundColor: Colors.white60,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      ),
    );
  }
}

class _BottomControls extends StatelessWidget {
  const _BottomControls({
    required this.microphoneEnabled,
    required this.output,
    required this.onToggleMicrophone,
    required this.onToggleSpeaker,
    required this.onPickOutput,
    required this.primaryAction,
    this.isIncoming = false,
    this.onAnswer,
    this.onReject,
  });

  final bool microphoneEnabled;
  final CallAudioOutput output;
  final VoidCallback? onToggleMicrophone;
  final VoidCallback? onToggleSpeaker;
  final VoidCallback? onPickOutput;
  final _PrimaryAction primaryAction;

  /// The call is ringing on this phone: slide up to answer instead of a tap.
  final bool isIncoming;
  final VoidCallback? onAnswer;
  final VoidCallback? onReject;

  @override
  Widget build(BuildContext context) {
    final speaker = _ControlButton(
      icon: output.icon,
      label: output.label,
      onPressed: onToggleSpeaker,
      onLongPress: onPickOutput,
      backgroundColor: output == CallAudioOutput.speaker
          ? const Color(0xFF2F6BFF)
          : Colors.white.withValues(alpha: 0.12),
      foregroundColor: Colors.white,
    );

    // Mic, call button and speaker sit together in one dock on the same
    // background as the call, like the call screen of a phone.
    return ColoredBox(
      color: const Color(0xFF040507),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 18),
          child: Container(
            padding: const EdgeInsets.fromLTRB(10, 18, 10, 16),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.07),
              borderRadius: BorderRadius.circular(40),
              border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
            ),
            child: isIncoming
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceAround,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          _ControlButton(
                            icon: Icons.call_end_rounded,
                            label: tr('Decline', 'Tolak'),
                            onPressed: onReject,
                            backgroundColor: const Color(0xFFFF2D3F),
                            foregroundColor: Colors.white,
                          ),
                          SlideToAnswer(onAnswer: onAnswer),
                          speaker,
                        ],
                      ),
                      const SizedBox(height: 12),
                      const SlideToAnswerLabel(),
                    ],
                  )
                : Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _ControlButton(
                        icon: microphoneEnabled
                            ? Icons.mic_none_rounded
                            : Icons.mic_off_rounded,
                        label: microphoneEnabled
                            ? tr('Mute', 'Bisukan')
                            : tr('Unmute', 'Bunyikan'),
                        onPressed: onToggleMicrophone,
                        backgroundColor: microphoneEnabled
                            ? Colors.white.withValues(alpha: 0.12)
                            : const Color(0xFF5B6475),
                        foregroundColor: Colors.white,
                      ),
                      _ControlButton(
                        icon: primaryAction.icon,
                        label: primaryAction.label,
                        onPressed: primaryAction.onPressed,
                        backgroundColor: primaryAction.backgroundColor,
                        foregroundColor: Colors.white,
                        size: 80,
                        iconSize: 34,
                      ),
                      speaker,
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

class _ControlButton extends StatelessWidget {
  const _ControlButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    required this.backgroundColor,
    required this.foregroundColor,
    this.onLongPress,
    this.size = 64,
    this.iconSize = 26,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final VoidCallback? onLongPress;
  final Color backgroundColor;
  final Color foregroundColor;
  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final disabled = onPressed == null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: disabled
              ? backgroundColor.withValues(alpha: 0.45)
              : backgroundColor,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onPressed,
            onLongPress: onLongPress,
            child: SizedBox(
              width: size,
              height: size,
              child: Icon(
                icon,
                size: iconSize,
                color: disabled
                    ? foregroundColor.withValues(alpha: 0.45)
                    : foregroundColor,
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: 84,
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: disabled
                  ? Colors.white.withValues(alpha: 0.28)
                  : Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}
