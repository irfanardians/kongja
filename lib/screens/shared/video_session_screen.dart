import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:livekit_client/livekit_client.dart';

import '../../core/auth/auth_session.dart';
import '../../core/services/call_tones.dart';
import '../../core/services/ongoing_call.dart';
import '../../core/services/picture_in_picture.dart';
import '../../core/services/call_audio.dart';
import '../../core/services/video_livekit_service.dart';
import '../../core/services/video_session_service.dart';
import 'call_chrome.dart';
import 'session_billing.dart';
import 'slide_to_answer.dart';
import '../../core/l10n/app_language.dart';
import 'skeleton.dart';
import '../../core/services/auth_service.dart';
import '../../core/services/session_extension.dart';

class VideoSessionScreen extends StatefulWidget {
  const VideoSessionScreen({
    super.key,
    required this.roomId,
    required this.fallbackPeerName,
    required this.fallbackPeerAvatar,
  });

  final String roomId;
  final String fallbackPeerName;
  final String fallbackPeerAvatar;

  @override
  State<VideoSessionScreen> createState() => _VideoSessionScreenState();
}

class _VideoSessionScreenState extends State<VideoSessionScreen>
    with WidgetsBindingObserver {
  VideoSessionDetail? _session;
  final CallChrome _chrome = CallChrome();
  bool _isLoading = true;
  bool _isSubmitting = false;
  String _errorMessage = '';
  String _callBanner = '';
  Timer? _ticker;
  StreamSubscription<VideoCallEvent>? _callEventSubscription;
  StreamSubscription<VideoLiveKitStatus>? _liveKitSubscription;
  VideoLiveKitStatus _liveKitStatus = VideoLiveKitService.instance.status;

  bool _extensionOffered = false;

  /// The request for more time the talent was already asked about.
  String _askedExtensionKey = '';

  /// Like WhatsApp: tap the small video to swap it with the big one.
  bool _swapped = false;

  static const Size _smallVideoSize = Size(112, 160);

  bool get _isTalent =>
      AuthSession.instance.role?.trim().toLowerCase() == 'talent';

  bool get _isUser => !_isTalent;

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
    _callEventSubscription = VideoSessionService.realtime.eventStream.listen(
      _handleCallEvent,
    );
    _liveKitSubscription = VideoLiveKitService.instance.statusStream.listen((
      status,
    ) {
      if (!mounted) {
        return;
      }
      setState(() {
        _liveKitStatus = status;
      });
    });
    unawaited(
      VideoSessionService.realtime.ensureRoomSubscription(widget.roomId),
    );
    unawaited(_loadSession(forceRefresh: true));
    PictureInPicture.isActive.addListener(_pipChanged);
    WidgetsBinding.instance.addObserver(this);
  }

  /// The app was out of sight (not in the floating window).
  bool _wasHidden = false;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _wasHidden = true;
    } else if (state == AppLifecycleState.resumed && _wasHidden) {
      _wasHidden = false;
      unawaited(VideoLiveKitService.instance.recoverCameraAfterBackground());
    }
  }

  void _pipChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    unawaited(CallTones.instance.stop());
    unawaited(OngoingCall.stop(widget.roomId));
    PictureInPicture.isActive.removeListener(_pipChanged);
    WidgetsBinding.instance.removeObserver(this);
    unawaited(PictureInPicture.setEnabled(false));
    _ticker?.cancel();
    _callEventSubscription?.cancel();
    _liveKitSubscription?.cancel();
    unawaited(VideoLiveKitService.instance.disconnect());
    super.dispose();
  }

  void _handleCallEvent(VideoCallEvent event) {
    if (event.roomId.isNotEmpty && event.roomId != widget.roomId) {
      return;
    }

    if (!mounted) {
      return;
    }

    setState(() {
      _callBanner = switch (event.event) {
        'video_call_ringing' =>
          _isUser
              ? tr('Calling the talent...', 'Memanggil talent...')
              : tr('Incoming video call', 'Panggilan video masuk'),
        'video_call_accepted' => tr(
          'Video call connected',
          'Panggilan video tersambung',
        ),
        'video_call_rejected' => tr(
          'Video call declined',
          'Panggilan video ditolak',
        ),
        'video_call_missed' => tr(
          'The video call was not answered. No coins were used.',
          'Panggilan video tidak dijawab. Koin tidak terpakai.',
        ),
        'video_call_ended' => tr(
          'Video call closed. The remaining time is saved.',
          'Panggilan video ditutup. Sisa waktu tetap tersimpan.',
        ),
        'video_call_auto_ended' => tr(
          'Session finished automatically',
          'Sesi selesai otomatis',
        ),
        'video_call_transaction_completed' => tr(
          'Transaction finished',
          'Transaksi selesai',
        ),
        'video_call_extended' => tr(
          'The talent accepted. One more hour was added.',
          'Talent menyetujui. Waktu bertambah 1 jam.',
        ),
        'video_call_extension_requested' =>
          _isUser
              ? tr(
                  'Waiting for the talent to accept more time...',
                  'Menunggu talent menyetujui tambahan waktu...',
                )
              : tr(
                  'The user asks for more time',
                  'Pengguna meminta tambahan waktu',
                ),
        'video_call_extension_rejected' => tr(
          'The talent cannot add more time. The session ends as planned.',
          'Talent tidak bisa menambah waktu. Sesi berakhir sesuai jadwal.',
        ),
        'video_call_extension_failed' => tr(
          'Not enough coins, so no time was added.',
          'Koin tidak cukup, jadi waktu tidak ditambah.',
        ),
        'video_call_reported' => tr(
          'Session reported and under review',
          'Sesi dilaporkan dan sedang ditinjau',
        ),
        'connect_error' => tr(
          'Realtime video connection failed',
          'Koneksi waktu nyata video gagal',
        ),
        _ => _callBanner,
      };
    });

    if (const {
      'video_call_rejected',
      'video_call_missed',
      'video_call_ended',
      'video_call_auto_ended',
      'video_call_transaction_completed',
      'video_call_reported',
    }.contains(event.event)) {
      unawaited(VideoLiveKitService.instance.disconnect());
    }

    unawaited(_loadSession(forceRefresh: true));
  }

  Future<void> _loadSession({bool forceRefresh = false}) async {
    setState(() {
      _isLoading = true;
      _errorMessage = '';
    });

    try {
      final session = await VideoSessionService.getSessionDetail(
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
    Future<VideoSessionDetail> Function(String roomId) action,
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

  Future<void> _syncLiveKit(VideoSessionDetail session) async {
    unawaited(
      CallTones.instance.play(
        CallTones.toneFor(callStatus: session.callStatus, isCaller: _isUser),
      ),
    );
    final callStatus = session.callStatus.trim().toLowerCase();
    if (callStatus != 'ongoing') {
      unawaited(PictureInPicture.setEnabled(false));
    }
    if (callStatus != 'ongoing') {
      unawaited(OngoingCall.stop(widget.roomId));
    }
    final shouldConnect =
        session.liveKit.enabled &&
        (callStatus == 'ongoing' || (_isUser && callStatus == 'ringing'));

    if (!shouldConnect) {
      await VideoLiveKitService.instance.disconnect();
      return;
    }

    try {
      await VideoLiveKitService.instance.ensureConnected(session);
      // Keeps the microphone and camera on while the app is out of
      // sight (app switcher, another app), like WhatsApp.
      if (callStatus == 'ongoing' && mounted) {
        unawaited(
          OngoingCall.start(
            roomId: widget.roomId,
            isVideo: true,
            peerName: session.counterpartName,
          ),
        );
      }
      // Leaving the app during the call shrinks it to a floating window.
      // Only once connected: the camera permission prompt also pauses the app.
      if (callStatus == 'ongoing' && mounted) {
        unawaited(PictureInPicture.setEnabled(true));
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
        request.key == _askedExtensionKey) {
      return;
    }
    _askedExtensionKey = request.key;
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
      return VideoSessionService.getSessionDetail(roomId, forceRefresh: true);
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
      return VideoSessionService.getSessionDetail(roomId, forceRefresh: true);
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
      await _runAction(VideoSessionService.endTransaction);
    }
  }

  Future<void> _report() async {
    final sent = await showSessionReportDialog(
      context,
      onSubmit: (reason, details) => VideoSessionService.report(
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
    final activeCall = _isActiveCall(session);
    final remoteTrack = VideoLiveKitService.instance.remoteVideoTrack;
    final localTrack = VideoLiveKitService.instance.localVideoTrack;

    // In the floating window only the other person's face is shown.
    if (PictureInPicture.isActive.value) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: _RemoteVideoBackdrop(
          peerAvatar: peerAvatar,
          peerName: peerName,
          remoteTrack: remoteTrack,
          liveKitStatus: _liveKitStatus,
          compact: true,
        ),
      );
    }

    final remoteView = _RemoteVideoBackdrop(
      peerAvatar: peerAvatar,
      peerName: peerName,
      remoteTrack: remoteTrack,
      liveKitStatus: _liveKitStatus,
      compact: _swapped,
    );
    final localView = _LocalVideoView(
      localTrack: localTrack,
      liveKitStatus: _liveKitStatus,
    );

    // During the call only the faces stay; a tap brings the rest back.
    final showChrome = !_chrome.isHidden(canHide: activeCall);

    return Scaffold(
      backgroundColor: const Color(0xFF06080C),
      body: _isLoading && session == null
          ? const SafeArea(child: SkeletonList(rows: 4, dark: true))
          : CallChromeArea(
              chrome: _chrome,
              canHide: activeCall,
              onChanged: () => setState(() {}),
              child: Stack(
                children: [
                  Positioned.fill(child: _swapped ? localView : remoteView),
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.black.withValues(alpha: 0.20),
                            Colors.black.withValues(
                              alpha: activeCall ? 0.08 : 0.54,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  SafeArea(
                    child: Column(
                      children: [
                        CallChromeFade(
                          visible: showChrome,
                          child: Column(
                            children: [
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  10,
                                  16,
                                  0,
                                ),
                                child: Row(
                                  children: [
                                    _TopGlassButton(
                                      icon: Icons.arrow_back_rounded,
                                      onTap: () =>
                                          Navigator.of(context).maybePop(),
                                    ),
                                    const Spacer(),
                                    _TopGlassButton(
                                      icon: Icons.refresh_rounded,
                                      onTap: _isLoading || _isSubmitting
                                          ? null
                                          : () => _loadSession(
                                              forceRefresh: true,
                                            ),
                                    ),
                                  ],
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  16,
                                  16,
                                  0,
                                ),
                                child: Column(
                                  children: [
                                    _StatusStrip(
                                      label: tr('Valid until', 'Berlaku s/d'),
                                      value: _validityHeadline(session),
                                    ),
                                    const SizedBox(height: 10),
                                    _StatusStrip(
                                      label: tr('Time left', 'Sisa waktu'),
                                      value: _activeDurationLabel(session),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Spacer(),
                        CallChromeFade(
                          visible: showChrome,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (_errorMessage.trim().isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    0,
                                    16,
                                    12,
                                  ),
                                  child: _BannerNotice(
                                    color: const Color(0xFF6E1F28),
                                    text: _errorMessage,
                                  ),
                                )
                              else if (_callBanner.trim().isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    0,
                                    16,
                                    12,
                                  ),
                                  child: _BannerNotice(
                                    color: Colors.black.withValues(alpha: 0.40),
                                    text: _callBanner,
                                  ),
                                ),
                              if (session != null)
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    0,
                                    16,
                                    12,
                                  ),
                                  child: SessionBillingPanel(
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
                                ),
                              if (!activeCall)
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    0,
                                    16,
                                    16,
                                  ),
                                  child: _buildDetailDock(session, peerName),
                                )
                              else
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    0,
                                    16,
                                    24,
                                  ),
                                  child: _buildActiveControls(session),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  _buildSmallVideo(
                    child: _swapped ? remoteView : localView,
                    label: _swapped ? peerName : tr('You', 'Kamu'),
                  ),
                ],
              ),
            ),
    );
  }

  /// The small video: tap to swap with the big one, drag it anywhere.
  Widget _buildSmallVideo({required Widget child, required String label}) {
    return Positioned.fill(
      child: _DraggableSmallVideo(
        size: _smallVideoSize,
        onTap: () => setState(() => _swapped = !_swapped),
        child: _SmallVideoCard(
          size: _smallVideoSize,
          label: label,
          child: child,
        ),
      ),
    );
  }

  bool _isActiveCall(VideoSessionDetail? session) {
    if (session == null) {
      return false;
    }
    return session.callStatus.trim().toLowerCase() == 'ongoing';
  }

  Widget _buildDetailDock(VideoSessionDetail? session, String peerName) {
    final primaryAction = _primaryAction(session);
    final secondaryActions = _secondaryActions(session);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
      decoration: BoxDecoration(
        color: const Color(0xFFF6EFE4),
        borderRadius: BorderRadius.circular(30),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            peerName,
            style: const TextStyle(
              color: Color(0xFF151515),
              fontSize: 28,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            _statusLabel(session),
            style: const TextStyle(
              color: Color(0xFF765C4B),
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _MetricChip(label: 'Status', value: _statusLabel(session)),
              _MetricChip(
                label: tr('Time left', 'Sisa waktu'),
                value: _formatDuration(
                  session == null ? 0 : liveRemainingSeconds(session),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Text(
            _detailHint(session),
            style: const TextStyle(
              color: Color(0xFF5A4C43),
              fontSize: 14,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 18),
          if (session?.canAccept == true)
            _buildIncomingControls(session!)
          else ...[
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _isSubmitting ? null : primaryAction?.onPressed,
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF151515),
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(56),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(22),
                  ),
                ),
                child: Text(
                  primaryAction?.label ?? tr('No action', 'Tidak ada aksi'),
                ),
              ),
            ),
            if (secondaryActions.isNotEmpty) ...[
              const SizedBox(height: 12),
              Wrap(spacing: 10, runSpacing: 10, children: secondaryActions),
            ],
          ],
        ],
      ),
    );
  }

  /// Ringing on this phone: Tolak on the left, slide up to answer.
  Widget _buildIncomingControls(VideoSessionDetail session) {
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Material(
                  color: const Color(0xFFE5484D),
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: _isSubmitting || !session.canReject
                        ? null
                        : () => _runAction(VideoSessionService.reject),
                    child: const SizedBox(
                      width: 64,
                      height: 64,
                      child: Icon(
                        Icons.call_end_rounded,
                        color: Colors.white,
                        size: 28,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  tr('Decline', 'Tolak'),
                  style: TextStyle(
                    color: Color(0xFF231C18),
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            SlideToAnswer(
              icon: Icons.videocam_rounded,
              onDarkBackground: false,
              onAnswer: _isSubmitting
                  ? null
                  : () => _runAction(VideoSessionService.accept),
            ),
          ],
        ),
        const SizedBox(height: 12),
        const SlideToAnswerLabel(onDarkBackground: false),
      ],
    );
  }

  Widget _buildActiveControls(VideoSessionDetail? session) {
    final session_ = session;
    final peerName_ = session_?.counterpartName.trim().isNotEmpty == true
        ? session_!.counterpartName
        : widget.fallbackPeerName;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          peerName_,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 22,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          _statusLabel(session),
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.72),
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 18),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.30),
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _CallControl(
                label: tr('Flip', 'Balik'),
                icon: Icons.flip_camera_ios_rounded,
                onTap: _liveKitStatus.isConnected && !_isSubmitting
                    ? () => VideoLiveKitService.instance.flipCamera()
                    : null,
              ),
              _CallControl(
                label: 'Video',
                icon: _liveKitStatus.cameraEnabled
                    ? Icons.videocam_rounded
                    : Icons.videocam_off_rounded,
                onTap: _liveKitStatus.isConnected && !_isSubmitting
                    ? () => VideoLiveKitService.instance.toggleCamera()
                    : null,
              ),
              _CallControl(
                label: VideoLiveKitService.instance.wantsMicrophone
                    ? tr('Mute', 'Bisukan')
                    : tr('Unmute', 'Bunyikan'),
                icon: VideoLiveKitService.instance.wantsMicrophone
                    ? Icons.mic_rounded
                    : Icons.mic_off_rounded,
                accent: VideoLiveKitService.instance.wantsMicrophone
                    ? null
                    : const Color(0xFF5B6475),
                onTap: _isSubmitting
                    ? null
                    : () => VideoLiveKitService.instance.toggleMicrophone(),
              ),
              _CallControl(
                label: VideoLiveKitService.instance.audioOutput.label,
                icon: VideoLiveKitService.instance.audioOutput.icon,
                accent:
                    VideoLiveKitService.instance.audioOutput ==
                        CallAudioOutput.speaker
                    ? const Color(0xFF2F6BFF)
                    : null,
                onTap: _isSubmitting
                    ? null
                    : () => VideoLiveKitService.instance.toggleSpeaker(),
                onLongPress: _isSubmitting ? null : _pickAudioOutput,
              ),
              _CallControl(
                label: tr('End call', 'Akhiri panggilan'),
                icon: Icons.call_end_rounded,
                accent: const Color(0xFFE5484D),
                size: 56,
                onTap: session?.canEnd == true && !_isSubmitting
                    ? () => _runAction(VideoSessionService.endCall)
                    : null,
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Long press on the speaker button: choose speaker, earpiece or headset.
  Future<void> _pickAudioOutput() async {
    final service = VideoLiveKitService.instance;
    final choice = await showCallAudioOutputPicker(
      context,
      current: service.audioOutput,
    );
    if (choice != null) {
      await service.setOutput(choice);
    }
  }

  _VideoAction? _primaryAction(VideoSessionDetail? session) {
    if (session == null) {
      return null;
    }

    if (session.canAccept) {
      return _VideoAction(
        label: tr('Answer', 'Angkat'),
        onPressed: () => _runAction(VideoSessionService.accept),
      );
    }

    if (session.canEnd) {
      return _VideoAction(
        label: tr('Hang up', 'Tutup panggilan'),
        onPressed: () => _runAction(VideoSessionService.endCall),
      );
    }

    if (session.canRing) {
      return _VideoAction(
        label: tr('Video call', 'Panggilan video'),
        onPressed: () => _runAction(VideoSessionService.ring),
      );
    }

    return null;
  }

  List<Widget> _secondaryActions(VideoSessionDetail? session) {
    if (session == null || !session.canReject) {
      return const <Widget>[];
    }

    return [
      OutlinedButton(
        onPressed: _isSubmitting
            ? null
            : () => _runAction(VideoSessionService.reject),
        style: OutlinedButton.styleFrom(
          foregroundColor: const Color(0xFF231C18),
          side: const BorderSide(color: Color(0xFF231C18)),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
        ),
        child: Text(tr('Decline', 'Tolak')),
      ),
    ];
  }

  String _statusLabel(VideoSessionDetail? session) {
    return sessionStatusLabel(session, isUser: _isUser);
  }

  String _detailHint(VideoSessionDetail? session) {
    if (session == null) {
      return tr('Loading session details...', 'Memuat detail sesi...');
    }

    if (session.canAccept) {
      return tr(
        'Tap Answer to accept the video call from the user.',
        'Tekan Angkat untuk menerima panggilan video dari pengguna.',
      );
    }

    if (session.canRing) {
      return tr(
        'The camera and microphone are prepared while the call rings. Time only runs while connected.',
        'Kamera dan mikrofon disiapkan saat panggilan berdering. Waktu '
            'hanya berkurang selama tersambung.',
      );
    }

    if (_isTalent) {
      return tr(
        'You will get a call when the user calls.',
        'Kamu akan menerima panggilan saat pengguna menelepon.',
      );
    }

    return tr(
      'This video session cannot be used for calls yet.',
      'Sesi video belum bisa dipakai untuk menelepon.',
    );
  }

  String _validityHeadline(VideoSessionDetail? session) {
    final validUntil = session?.validUntil;
    if (validUntil == null) {
      return tr('No valid limit yet', 'Belum ada batas valid');
    }

    final remaining = validUntil.difference(DateTime.now());
    final countdown = remaining.isNegative
        ? 'expired'
        : _formatDuration(remaining.inSeconds);
    return '${_formatDateTime(validUntil)} ($countdown)';
  }

  String _activeDurationLabel(VideoSessionDetail? session) {
    return _formatDuration(session == null ? 0 : liveRemainingSeconds(session));
  }

  String _formatDuration(int seconds) {
    final safeSeconds = seconds < 0 ? 0 : seconds;
    final hours = (safeSeconds ~/ 3600).toString().padLeft(2, '0');
    final minutes = ((safeSeconds % 3600) ~/ 60).toString().padLeft(2, '0');
    final secs = (safeSeconds % 60).toString().padLeft(2, '0');
    return '$hours:$minutes:$secs';
  }

  String _formatDateTime(DateTime value) {
    final local = value.toLocal();
    final year = local.year.toString().padLeft(4, '0');
    final month = local.month.toString().padLeft(2, '0');
    final day = local.day.toString().padLeft(2, '0');
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '$year-$month-$day $hour:$minute';
  }
}

/// Keeps the small video inside [area] wherever it is dragged.
Offset clampSmallVideoOffset(
  Offset offset, {
  required Size size,
  required Rect area,
}) {
  final maxX = area.right - size.width;
  final maxY = area.bottom - size.height;
  return Offset(
    offset.dx.clamp(area.left, maxX < area.left ? area.left : maxX),
    offset.dy.clamp(area.top, maxY < area.top ? area.top : maxY),
  );
}

/// Holds the small video where the finger puts it. Its own state, so a drag
/// only moves this box instead of rebuilding the whole call screen, and it
/// follows the finger from the first touch.
class _DraggableSmallVideo extends StatefulWidget {
  const _DraggableSmallVideo({
    required this.size,
    required this.onTap,
    required this.child,
  });

  final Size size;
  final VoidCallback onTap;
  final Widget child;

  @override
  State<_DraggableSmallVideo> createState() => _DraggableSmallVideoState();
}

class _DraggableSmallVideoState extends State<_DraggableSmallVideo> {
  /// Null until first laid out: then top right.
  Offset? _offset;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final padding = MediaQuery.paddingOf(context);
        final area = Rect.fromLTRB(
          12,
          padding.top + 12,
          constraints.maxWidth - 12,
          constraints.maxHeight - padding.bottom - 12,
        );
        final offset = clampSmallVideoOffset(
          _offset ?? Offset(area.right - widget.size.width, area.top + 84),
          size: widget.size,
          area: area,
        );
        return Stack(
          children: [
            Positioned(
              left: offset.dx,
              top: offset.dy,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                // Count the move from where the finger first touched, so the
                // box does not lag behind by the drag threshold.
                dragStartBehavior: DragStartBehavior.down,
                onTap: widget.onTap,
                onPanStart: (_) => _offset = offset,
                onPanUpdate: (details) => setState(() {
                  _offset = clampSmallVideoOffset(
                    (_offset ?? offset) + details.delta,
                    size: widget.size,
                    area: area,
                  );
                }),
                child: RepaintBoundary(child: widget.child),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// The other person: their video, or their photo while it is off.
class _RemoteVideoBackdrop extends StatelessWidget {
  const _RemoteVideoBackdrop({
    required this.peerAvatar,
    required this.peerName,
    required this.remoteTrack,
    required this.liveKitStatus,
    this.compact = false,
  });

  final String peerAvatar;
  final String peerName;
  final VideoTrack? remoteTrack;
  final VideoLiveKitStatus liveKitStatus;

  /// Small window (swapped, or picture-in-picture): just the photo.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    if (remoteTrack != null && !remoteTrack!.muted) {
      return VideoTrackRenderer(
        remoteTrack!,
        fit: VideoViewFit.cover,
        renderMode: VideoRenderMode.auto,
      );
    }

    final avatar = CircleAvatar(
      radius: compact ? 28 : 54,
      backgroundColor: Colors.white.withValues(alpha: 0.16),
      backgroundImage: peerAvatar.trim().isNotEmpty
          ? NetworkImage(peerAvatar)
          : null,
      child: peerAvatar.trim().isEmpty
          ? Text(
              peerName.isNotEmpty ? peerName[0].toUpperCase() : '?',
              style: TextStyle(
                color: Colors.white,
                fontSize: compact ? 20 : 34,
                fontWeight: FontWeight.w700,
              ),
            )
          : null,
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        image: peerAvatar.trim().isNotEmpty
            ? DecorationImage(
                image: NetworkImage(peerAvatar),
                fit: BoxFit.cover,
                colorFilter: const ColorFilter.mode(
                  Color(0x66000000),
                  BlendMode.darken,
                ),
              )
            : null,
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF1B2029), Color(0xFF090B10)],
        ),
      ),
      child: Center(
        child: compact
            ? avatar
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  avatar,
                  const SizedBox(height: 18),
                  Text(
                    peerName,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 30,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    liveKitStatus.label,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.82),
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

/// This phone's camera, or a camera icon while it is off.
class _LocalVideoView extends StatelessWidget {
  const _LocalVideoView({
    required this.localTrack,
    required this.liveKitStatus,
  });

  final VideoTrack? localTrack;
  final VideoLiveKitStatus liveKitStatus;

  @override
  Widget build(BuildContext context) {
    if (localTrack != null && !localTrack!.muted) {
      return VideoTrackRenderer(
        localTrack!,
        fit: VideoViewFit.cover,
        renderMode: VideoRenderMode.auto,
      );
    }
    return Container(
      color: const Color(0xFF23262D),
      alignment: Alignment.center,
      child: Icon(
        liveKitStatus.cameraEnabled
            ? Icons.videocam_rounded
            : Icons.videocam_off_rounded,
        color: Colors.white.withValues(alpha: 0.70),
        size: 34,
      ),
    );
  }
}

/// The floating small video with a name tag.
class _SmallVideoCard extends StatelessWidget {
  const _SmallVideoCard({
    required this.size,
    required this.label,
    required this.child,
  });

  final Size size;
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size.width,
      height: size.height,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: const Color(0xFF16181D),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.30),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          child,
          Positioned(
            left: 8,
            right: 8,
            bottom: 8,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.42),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.92),
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TopGlassButton extends StatelessWidget {
  const _TopGlassButton({required this.icon, this.onTap});

  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.28),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
        ),
        child: Icon(icon, color: Colors.white),
      ),
    );
  }
}

class _StatusStrip extends StatelessWidget {
  const _StatusStrip({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.28),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
      ),
      child: Row(
        children: [
          Text(
            '$label:',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.76),
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MetricChip extends StatelessWidget {
  const _MetricChip({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
      ),
      child: RichText(
        text: TextSpan(
          style: const TextStyle(color: Color(0xFF5E5147), fontSize: 12),
          children: [
            TextSpan(text: '$label\n'),
            TextSpan(
              text: value,
              style: const TextStyle(
                color: Color(0xFF171515),
                fontSize: 14,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BannerNotice extends StatelessWidget {
  const _BannerNotice({required this.color, required this.text});

  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Text(
        text,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _CallControl extends StatelessWidget {
  const _CallControl({
    required this.label,
    required this.icon,
    this.onTap,
    this.onLongPress,
    this.accent,
    this.size = 48,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Color? accent;
  final double size;

  @override
  Widget build(BuildContext context) {
    final backgroundColor = accent ?? Colors.white.withValues(alpha: 0.16);
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      borderRadius: BorderRadius.circular(18),
      child: SizedBox(
        width: 60,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                color: backgroundColor,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: Colors.white, size: size * 0.42),
            ),
            const SizedBox(height: 8),
            Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 2,
              style: TextStyle(
                color: Colors.white.withValues(
                  alpha: onTap == null ? 0.42 : 0.94,
                ),
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VideoAction {
  const _VideoAction({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;
}
