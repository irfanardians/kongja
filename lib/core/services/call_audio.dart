import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:permission_handler/permission_handler.dart';
import '../l10n/app_language.dart';

/// Where the other person's voice comes out during a call.
enum CallAudioOutput { earpiece, speaker, bluetooth, wiredHeadset }

extension CallAudioOutputLabel on CallAudioOutput {
  String get label => switch (this) {
    CallAudioOutput.earpiece => tr('Phone', 'Telepon'),
    CallAudioOutput.speaker => tr('Speaker', 'Pengeras suara'),
    CallAudioOutput.bluetooth => 'Bluetooth',
    CallAudioOutput.wiredHeadset => 'Headset',
  };

  IconData get icon => switch (this) {
    CallAudioOutput.earpiece => Icons.phone_in_talk_rounded,
    CallAudioOutput.speaker => Icons.volume_up_rounded,
    CallAudioOutput.bluetooth => Icons.bluetooth_audio_rounded,
    CallAudioOutput.wiredHeadset => Icons.headset_rounded,
  };

  /// The device id the Android WebRTC plugin uses for this output.
  String get androidDeviceId => switch (this) {
    CallAudioOutput.earpiece => 'earpiece',
    CallAudioOutput.speaker => 'speaker',
    CallAudioOutput.bluetooth => 'bluetooth',
    CallAudioOutput.wiredHeadset => 'wired-headset',
  };
}

/// Phone-call audio for telephone and video sessions: call mode, and picking
/// the speaker, the earpiece or a headset.
class CallAudio {
  CallAudio._();

  static bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  static bool get _isMobile =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  /// Puts the phone in call mode: voice-call volume, echo cancellation and
  /// audio focus, like a normal phone call. Call before joining the room.
  static Future<void> enableCallMode() async {
    if (!_isAndroid) {
      return;
    }
    try {
      await rtc.Helper.setAndroidAudioConfiguration(
        rtc.AndroidAudioConfiguration.communication,
      );
    } catch (_) {
      // Older devices may refuse; the call still works with the default mode.
    }
  }

  /// Outputs this phone can use right now. Speaker and earpiece are always
  /// offered; a headset only while it is connected.
  static Future<List<CallAudioOutput>> availableOutputs() async {
    final outputs = <CallAudioOutput>{
      CallAudioOutput.earpiece,
      CallAudioOutput.speaker,
    };
    if (!_isMobile) {
      return outputs.toList();
    }
    if (_isAndroid) {
      // Android 12+ lists Bluetooth headsets only with this permission.
      await Permission.bluetoothConnect.request();
    }
    try {
      final devices = await rtc.navigator.mediaDevices.enumerateDevices();
      for (final device in devices) {
        if (device.kind != 'audiooutput') {
          continue;
        }
        final id = device.deviceId.toLowerCase();
        final label = device.label.toLowerCase();
        if (id == 'bluetooth' || label.contains('bluetooth')) {
          outputs.add(CallAudioOutput.bluetooth);
        } else if (id == 'wired-headset' ||
            label.contains('headset') ||
            label.contains('headphone')) {
          outputs.add(CallAudioOutput.wiredHeadset);
        }
      }
    } catch (_) {
      // Listing failed: offer the two built-in outputs.
    }
    return CallAudioOutput.values.where(outputs.contains).toList();
  }

  /// Sends the call audio to [output].
  static Future<void> select(CallAudioOutput output) async {
    if (!_isMobile) {
      return;
    }
    if (_isAndroid) {
      await rtc.Helper.selectAudioOutput(output.androidDeviceId);
      return;
    }
    // iOS can only switch between the speaker and the preferred device.
    await rtc.Helper.setSpeakerphoneOn(output == CallAudioOutput.speaker);
  }
}

/// Lets the user pick where the call audio comes out. Returns the choice.
Future<CallAudioOutput?> showCallAudioOutputPicker(
  BuildContext context, {
  required CallAudioOutput current,
}) async {
  final outputs = await CallAudio.availableOutputs();
  if (!context.mounted) {
    return null;
  }
  return showModalBottomSheet<CallAudioOutput>(
    context: context,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(20, 18, 20, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                tr('Audio output', 'Suara keluar dari'),
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              ),
            ),
          ),
          for (final output in outputs)
            ListTile(
              leading: Icon(output.icon),
              title: Text(output.label),
              trailing: output == current
                  ? const Icon(Icons.check_rounded, color: Color(0xFF18B26A))
                  : null,
              onTap: () => Navigator.pop(context, output),
            ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
}
