import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:flutter_ringtone_player/flutter_ringtone_player.dart';
import 'package:just_audio/just_audio.dart';

enum CallTone { none, ringtone, ringback }

/// The sounds of a call before it is answered:
/// - the phone's own default ringtone for the one being called, which follows
///   the phone's silent mode like any call;
/// - the standard ringback ("tuut... tuut", 425 Hz, 1 s on, 4 s off) for the
///   caller, while the other phone rings.
class CallTones {
  CallTones._();

  static final CallTones instance = CallTones._();

  static const String ringbackAsset = 'assets/sounds/ringback.wav';

  final FlutterRingtonePlayer _ringtone = FlutterRingtonePlayer();
  AudioPlayer? _ringback;
  CallTone _current = CallTone.none;

  /// Tests replace this to see what would play.
  @visibleForTesting
  static void Function(CallTone tone)? debugOnChange;

  CallTone get current => _current;

  /// Plays [tone], or stops when [CallTone.none]. Safe to call repeatedly.
  Future<void> play(CallTone tone) async {
    if (tone == _current) {
      return;
    }
    final previous = _current;
    _current = tone;
    final debug = debugOnChange;
    if (debug != null) {
      debug(tone);
      return;
    }
    try {
      if (previous == CallTone.ringtone) {
        await _ringtone.stop();
      } else if (previous == CallTone.ringback) {
        await _ringback?.stop();
      }
      switch (tone) {
        case CallTone.ringtone:
          await _ringtone.playRingtone(looping: true);
        case CallTone.ringback:
          final player = _ringback ??= AudioPlayer(
            // The call itself manages the audio session.
            handleAudioSessionActivation: false,
          );
          await player.setAsset(ringbackAsset);
          await player.setLoopMode(LoopMode.one);
          await player.setVolume(0.6);
          unawaited(player.play());
        case CallTone.none:
          break;
      }
    } catch (error) {
      developer.log('Call tone $tone failed', error: error);
    }
  }

  Future<void> stop() => play(CallTone.none);

  /// The tone for a call screen: ringback for the caller while ringing, the
  /// ringtone for the one being called until they answer.
  static CallTone toneFor({
    required String callStatus,
    required bool isCaller,
  }) {
    if (callStatus.trim().toLowerCase() != 'ringing') {
      return CallTone.none;
    }
    return isCaller ? CallTone.ringback : CallTone.ringtone;
  }
}
