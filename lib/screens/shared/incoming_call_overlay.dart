import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/auth/auth_session.dart';
import '../../core/config/api_config.dart';
import '../../core/services/incoming_call_service.dart';
import '../../main.dart';
import '../../core/l10n/app_language.dart';

/// Wraps the app tree and shows a full-screen incoming call overlay whenever
/// [IncomingCallService] emits a non-null [IncomingCallInfo].
///
/// Place this inside [MaterialApp.builder] so it always covers the full screen:
///
/// ```dart
/// builder: (context, child) {
///   return IncomingCallOverlay(child: child ?? const SizedBox.shrink());
/// }
/// ```
class IncomingCallOverlay extends StatefulWidget {
  const IncomingCallOverlay({super.key, required this.child});

  final Widget child;

  @override
  State<IncomingCallOverlay> createState() => _IncomingCallOverlayState();
}

class _IncomingCallOverlayState extends State<IncomingCallOverlay>
    with SingleTickerProviderStateMixin {
  StreamSubscription<IncomingCallInfo?>? _subscription;
  IncomingCallInfo? _incoming;
  late final AnimationController _pulseController;
  late final Animation<double> _pulseAnimation;

  @override
  void initState() {
    super.initState();

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    // The pulse only runs while a call is ringing; see the listener below.

    _pulseAnimation = Tween<double>(begin: 0.85, end: 1.0).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    _subscription = IncomingCallService.instance.incomingCallStream.listen((
      info,
    ) {
      if (!mounted) return;
      setState(() => _incoming = info);
      if (info != null) {
        _pulseController.repeat(reverse: true);
      } else {
        _pulseController.stop();
      }
    });
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _pulseController.dispose();
    super.dispose();
  }

  bool get _shouldShow {
    if (_incoming == null) return false;
    // Only show for the counterpart role — talent receives calls, user places calls.
    // When user receives a call it means the talent accepted — that's handled by
    // the session screen itself. We only show the overlay for incoming ringing.
    return true;
  }

  @override
  Widget build(BuildContext context) {
    if (!_shouldShow) return widget.child;

    return Stack(
      children: [
        widget.child,
        _IncomingCallScreen(
          info: _incoming!,
          pulseAnimation: _pulseAnimation,
          onAccept: () async {
            final role = AuthSession.instance.role?.trim().toLowerCase() ?? '';
            // Only talent actually needs to navigate — they are the one
            // receiving the ringing event. For any other role just dismiss.
            if (role == 'talent') {
              await IncomingCallService.instance.acceptCall(
                _incoming!,
                MyApp.navigatorKey,
              );
            } else {
              IncomingCallService.instance.rejectCall(_incoming!);
            }
          },
          onReject: () {
            unawaited(IncomingCallService.instance.rejectCall(_incoming!));
          },
        ),
      ],
    );
  }
}

class _IncomingCallScreen extends StatelessWidget {
  const _IncomingCallScreen({
    required this.info,
    required this.pulseAnimation,
    required this.onAccept,
    required this.onReject,
  });

  final IncomingCallInfo info;
  final Animation<double> pulseAnimation;
  final VoidCallback onAccept;
  final VoidCallback onReject;

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: Material(
        color: Colors.transparent,
        child: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF0D1525), Color(0xFF060A12)],
            ),
          ),
          child: SafeArea(
            child: Column(
              children: [
                const SizedBox(height: 60),
                // Call type label
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    info.isVideo
                        ? tr('Incoming Video Call', 'Panggilan video Masuk')
                        : tr('Incoming Voice Call', 'Panggilan Suara Masuk'),
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.86),
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(height: 48),
                // Pulsing avatar
                AnimatedBuilder(
                  animation: pulseAnimation,
                  builder: (context, child) {
                    return Transform.scale(
                      scale: pulseAnimation.value,
                      child: child,
                    );
                  },
                  child: _PulseAvatar(
                    avatarUrl: info.callerAvatar,
                    name: info.callerName,
                    isVideo: info.isVideo,
                  ),
                ),
                const SizedBox(height: 32),
                Text(
                  info.callerName,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 34,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: 10),
                _DotPulse(isVideo: info.isVideo),
                const Spacer(),
                // Accept / Reject buttons
                Padding(
                  padding: const EdgeInsets.fromLTRB(48, 0, 48, 48),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _RoundActionButton(
                        icon: Icons.call_end_rounded,
                        label: tr('Decline', 'Tolak'),
                        color: const Color(0xFFFF2D3F),
                        onTap: onReject,
                      ),
                      _RoundActionButton(
                        icon: info.isVideo
                            ? Icons.videocam_rounded
                            : Icons.call_rounded,
                        label: tr('Answer', 'Angkat'),
                        color: const Color(0xFF18B26A),
                        onTap: onAccept,
                      ),
                    ],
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

class _PulseAvatar extends StatelessWidget {
  const _PulseAvatar({
    required this.avatarUrl,
    required this.name,
    required this.isVideo,
  });

  final String avatarUrl;
  final String name;
  final bool isVideo;

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.center,
      children: [
        // Outer glow ring
        Container(
          width: 180,
          height: 180,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: (isVideo ? const Color(0xFF8C2DFF) : const Color(0xFF18B26A))
                .withValues(alpha: 0.18),
          ),
        ),
        // Inner gradient ring
        Container(
          width: 148,
          height: 148,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: isVideo
                  ? const [Color(0xFF5874FF), Color(0xFF8C2DFF)]
                  : const [Color(0xFF18B26A), Color(0xFF0D8C52)],
            ),
          ),
          padding: const EdgeInsets.all(5),
          child: CircleAvatar(
            backgroundColor: const Color(0xFF1A1F2C),
            // Relative or "localhost" addresses point at the Kongja server.
            backgroundImage: avatarUrl.trim().isNotEmpty
                ? NetworkImage(ApiConfig.resolveExternalUrl(avatarUrl))
                : null,
            onBackgroundImageError: avatarUrl.trim().isNotEmpty
                ? (_, _) {}
                : null,
            child: avatarUrl.trim().isEmpty
                ? Text(
                    name.isNotEmpty ? name[0].toUpperCase() : '?',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 44,
                      fontWeight: FontWeight.w700,
                    ),
                  )
                : null,
          ),
        ),
      ],
    );
  }
}

/// Animated "calling…" text with bouncing dots.
class _DotPulse extends StatefulWidget {
  const _DotPulse({required this.isVideo});

  final bool isVideo;

  @override
  State<_DotPulse> createState() => _DotPulseState();
}

class _DotPulseState extends State<_DotPulse> {
  int _tick = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (mounted) setState(() => _tick = (_tick + 1) % 4);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dots = '.' * _tick;
    final label = widget.isVideo
        ? tr('Video call$dots', 'Panggilan video$dots')
        : tr('Voice call$dots', 'Panggilan suara$dots');
    return Text(
      label,
      style: TextStyle(
        color: Colors.white.withValues(alpha: 0.58),
        fontSize: 16,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.5,
      ),
    );
  }
}

class _RoundActionButton extends StatelessWidget {
  const _RoundActionButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          onTap: onTap,
          child: Container(
            width: 76,
            height: 76,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            child: Icon(icon, color: Colors.white, size: 34),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          label,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.80),
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}
