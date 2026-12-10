import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../../core/services/chat_media_store.dart';
import '../../core/services/chat_service.dart';
import '../../core/l10n/app_language.dart';
import 'skeleton.dart';

/// Longest voice note the server accepts.
const Duration maxVoiceNote = Duration(minutes: 3);

/// "0:42"
String formatVoiceDuration(Duration value) {
  final seconds = value.inSeconds < 0 ? 0 : value.inSeconds;
  return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
}

/// MIME type from a file name, for the upload.
String chatMediaMimeType(String path) {
  final lower = path.toLowerCase();
  if (lower.endsWith('.png')) return 'image/png';
  if (lower.endsWith('.webp')) return 'image/webp';
  if (lower.endsWith('.gif')) return 'image/gif';
  if (lower.endsWith('.heic')) return 'image/heic';
  if (lower.endsWith('.heif')) return 'image/heif';
  if (lower.endsWith('.m4a') || lower.endsWith('.mp4')) return 'audio/mp4';
  if (lower.endsWith('.aac')) return 'audio/aac';
  if (lower.endsWith('.mp3')) return 'audio/mpeg';
  if (lower.endsWith('.ogg')) return 'audio/ogg';
  if (lower.endsWith('.wav')) return 'audio/wav';
  return 'image/jpeg';
}

// ─── Showing ─────────────────────────────────────────────────────────────

/// A photo in a chat bubble. Tap to see it full screen.
class ChatImageBubble extends StatelessWidget {
  const ChatImageBubble({super.key, required this.media});

  final ChatMedia media;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List>(
      future: ChatMediaStore.bytes(media.path),
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        Widget child;
        if (bytes != null) {
          child = Image.memory(bytes, fit: BoxFit.cover, gaplessPlayback: true);
        } else if (snapshot.hasError) {
          child = const Center(
            child: Icon(Icons.broken_image_outlined, color: Colors.black38),
          );
        } else {
          child = const SkeletonBlock();
        }
        return GestureDetector(
          onTap: bytes == null
              ? null
              : () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => _FullScreenImage(bytes: bytes),
                  ),
                ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Container(
              constraints: const BoxConstraints(
                maxWidth: 240,
                maxHeight: 320,
                minWidth: 160,
                minHeight: 120,
              ),
              color: const Color(0xFFEDE7E1),
              child: child,
            ),
          ),
        );
      },
    );
  }
}

class _FullScreenImage extends StatelessWidget {
  const _FullScreenImage({required this.bytes});

  final Uint8List bytes;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
      ),
      body: Center(
        child: InteractiveViewer(maxScale: 5, child: Image.memory(bytes)),
      ),
    );
  }
}

/// A voice note in a chat bubble: play, pause and how far it is.
class ChatVoiceBubble extends StatefulWidget {
  const ChatVoiceBubble({super.key, required this.media, required this.mine});

  final ChatMedia media;

  /// Sent by this phone: white on the dark bubble.
  final bool mine;

  @override
  State<ChatVoiceBubble> createState() => _ChatVoiceBubbleState();
}

class _ChatVoiceBubbleState extends State<ChatVoiceBubble> {
  /// Only one voice note plays at a time.
  static AudioPlayer? _playing;

  AudioPlayer? _player;
  bool _loading = false;
  bool _failed = false;
  Duration _position = Duration.zero;
  Duration? _duration;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<PlayerState>? _stateSub;

  @override
  void dispose() {
    _positionSub?.cancel();
    _stateSub?.cancel();
    if (identical(_playing, _player)) {
      _playing = null;
    }
    _player?.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    final player = _player;
    if (player != null && player.playing) {
      await player.pause();
      return;
    }
    setState(() {
      _loading = player == null;
      _failed = false;
    });
    try {
      final ready = player ?? await _prepare();
      if (!identical(_playing, ready)) {
        await _playing?.pause();
        _playing = ready;
      }
      if (ready.processingState == ProcessingState.completed) {
        await ready.seek(Duration.zero);
      }
      if (mounted) setState(() => _loading = false);
      await ready.play();
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _failed = true;
        });
      }
    }
  }

  Future<AudioPlayer> _prepare() async {
    final file = await ChatMediaStore.file(widget.media.path);
    final player = AudioPlayer();
    _duration = await player.setFilePath(file.path);
    _positionSub = player.positionStream.listen((position) {
      if (mounted) setState(() => _position = position);
    });
    _stateSub = player.playerStateStream.listen((state) {
      if (state.processingState == ProcessingState.completed) {
        player.pause();
        player.seek(Duration.zero);
      }
      if (mounted) setState(() {});
    });
    _player = player;
    return player;
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.mine ? Colors.white : const Color(0xFF2B2826);
    final total =
        _duration ?? Duration(seconds: widget.media.durationSeconds ?? 0);
    final progress = total.inMilliseconds == 0
        ? 0.0
        : (_position.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);
    final playing = _player?.playing ?? false;

    return SizedBox(
      width: 220,
      child: Row(
        children: [
          SizedBox(
            width: 40,
            height: 40,
            child: _loading
                ? Padding(
                    padding: const EdgeInsets.all(10),
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: color,
                    ),
                  )
                : IconButton(
                    padding: EdgeInsets.zero,
                    onPressed: _toggle,
                    icon: Icon(
                      _failed
                          ? Icons.refresh_rounded
                          : playing
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      color: color,
                      size: 30,
                    ),
                  ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 4,
                    color: color,
                    backgroundColor: color.withValues(alpha: 0.25),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _failed
                      ? tr(
                          'Playback failed, tap to retry',
                          'Gagal memutar, ketuk untuk coba lagi',
                        )
                      : playing || _position > Duration.zero
                      ? '${formatVoiceDuration(_position)} / ${formatVoiceDuration(total)}'
                      : '🎤 ${formatVoiceDuration(total)}',
                  style: TextStyle(
                    color: color.withValues(alpha: 0.85),
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The content of a chat bubble: photo, voice note or text.
class ChatMessageContent extends StatelessWidget {
  const ChatMessageContent({
    super.key,
    required this.message,
    required this.mine,
    required this.textStyle,
  });

  final ChatMessageData message;
  final bool mine;
  final TextStyle textStyle;

  @override
  Widget build(BuildContext context) {
    final media = message.media;
    if (message.isImage && media != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          ChatImageBubble(media: media),
          if (message.caption.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(message.caption, style: textStyle),
          ],
        ],
      );
    }
    if (message.isVoice && media != null) {
      return ChatVoiceBubble(media: media, mine: mine);
    }
    return Text(message.text, style: textStyle);
  }
}

// ─── Sending ─────────────────────────────────────────────────────────────

/// A photo or voice note ready to send.
class ChatMediaDraft {
  const ChatMediaDraft.image(this.path)
    : type = 'image',
      durationSeconds = null;

  const ChatMediaDraft.voice(this.path, this.durationSeconds) : type = 'voice';

  final String type;
  final String path;
  final int? durationSeconds;

  String get mimeType => chatMediaMimeType(path);
}

/// Camera or gallery, then the chosen photo (made smaller for sending).
Future<ChatMediaDraft?> pickChatImage(BuildContext context) async {
  final source = await showModalBottomSheet<ImageSource>(
    context: context,
    builder: (sheetContext) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.photo_camera_outlined),
            title: Text(tr('Take a photo', 'Ambil foto')),
            onTap: () => Navigator.pop(sheetContext, ImageSource.camera),
          ),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: Text(tr('Choose from gallery', 'Pilih dari galeri')),
            onTap: () => Navigator.pop(sheetContext, ImageSource.gallery),
          ),
        ],
      ),
    ),
  );
  if (source == null) {
    return null;
  }
  final picked = await ImagePicker().pickImage(
    source: source,
    maxWidth: 1600,
    maxHeight: 1600,
    imageQuality: 80,
  );
  return picked == null ? null : ChatMediaDraft.image(picked.path);
}

/// Records a voice note in a sheet: Batal throws it away, Kirim returns it.
Future<ChatMediaDraft?> recordVoiceNote(BuildContext context) {
  return showModalBottomSheet<ChatMediaDraft>(
    context: context,
    isDismissible: false,
    enableDrag: false,
    builder: (_) => const _VoiceRecorderSheet(),
  );
}

class _VoiceRecorderSheet extends StatefulWidget {
  const _VoiceRecorderSheet();

  @override
  State<_VoiceRecorderSheet> createState() => _VoiceRecorderSheetState();
}

class _VoiceRecorderSheetState extends State<_VoiceRecorderSheet> {
  final AudioRecorder _recorder = AudioRecorder();
  final Stopwatch _clock = Stopwatch();
  Timer? _ticker;
  double _level = 0;
  StreamSubscription<Amplitude>? _amplitudeSub;
  String _error = '';
  bool _started = false;

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _amplitudeSub?.cancel();
    unawaited(_recorder.dispose());
    super.dispose();
  }

  Future<void> _start() async {
    try {
      if (!await _recorder.hasPermission()) {
        setState(
          () => _error = tr(
            'Allow the microphone to record voice messages.',
            'Izinkan mikrofon untuk merekam pesan suara.',
          ),
        );
        return;
      }
      final directory = await getTemporaryDirectory();
      final path =
          '${directory.path}/voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
      await _recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.aacLc,
          bitRate: 64000,
          sampleRate: 44100,
          numChannels: 1,
        ),
        path: path,
      );
      _clock.start();
      _amplitudeSub = _recorder
          .onAmplitudeChanged(const Duration(milliseconds: 150))
          .listen((amplitude) {
            // -45 dB and below is silence; 0 dB is loudest.
            final level = ((amplitude.current + 45) / 45).clamp(0.0, 1.0);
            if (mounted) setState(() => _level = level);
          });
      _ticker = Timer.periodic(const Duration(milliseconds: 250), (_) {
        if (_clock.elapsed >= maxVoiceNote) {
          unawaited(_finish(send: true));
        } else if (mounted) {
          setState(() {});
        }
      });
      if (mounted) setState(() => _started = true);
    } catch (error) {
      if (mounted)
        setState(
          () =>
              _error = tr('Recording failed: $error', 'Gagal merekam: $error'),
        );
    }
  }

  Future<void> _finish({required bool send}) async {
    _ticker?.cancel();
    _clock.stop();
    final seconds = (_clock.elapsedMilliseconds / 1000).round();
    String? path;
    try {
      path = send ? await _recorder.stop() : null;
      if (!send) await _recorder.cancel();
    } catch (_) {
      path = null;
    }
    if (!mounted) return;
    if (!send || path == null) {
      Navigator.pop(context);
      return;
    }
    if (seconds < 1) {
      Navigator.pop(context);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            tr('Voice message is too short', 'Pesan suara terlalu pendek'),
          ),
        ),
      );
      return;
    }
    final exists = await File(path).exists();
    if (!mounted) return;
    Navigator.pop(context, exists ? ChatMediaDraft.voice(path, seconds) : null);
  }

  @override
  Widget build(BuildContext context) {
    final left = maxVoiceNote - _clock.elapsed;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              width: 72 + 36 * _level,
              height: 72 + 36 * _level,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(
                  0xFFE5484D,
                ).withValues(alpha: _started ? 0.18 + 0.3 * _level : 0.1),
              ),
              child: const Icon(
                Icons.mic_rounded,
                color: Color(0xFFE5484D),
                size: 36,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              _error.isNotEmpty
                  ? _error
                  : _started
                  ? formatVoiceDuration(_clock.elapsed)
                  : tr('Preparing the microphone...', 'Menyiapkan mikrofon...'),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: _error.isEmpty ? 28 : 15,
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            if (_started && _error.isEmpty) ...[
              const SizedBox(height: 4),
              Text(
                tr(
                  '${formatVoiceDuration(left)} left',
                  'Sisa ${formatVoiceDuration(left)}',
                ),
                style: const TextStyle(color: Colors.black54),
              ),
            ],
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _finish(send: false),
                    icon: const Icon(Icons.delete_outline_rounded),
                    label: Text(tr('Cancel', 'Batal')),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _started && _error.isEmpty
                        ? () => _finish(send: true)
                        : null,
                    icon: const Icon(Icons.send_rounded),
                    label: Text(tr('Send', 'Kirim')),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
