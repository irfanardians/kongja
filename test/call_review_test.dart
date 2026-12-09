import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:kongja/core/services/background_permissions.dart';
import 'package:kongja/core/services/call_test_service.dart';
import 'package:kongja/core/services/chat_service.dart';
import 'package:kongja/core/services/call_tones.dart';
import 'package:kongja/core/services/native_call_service.dart';
import 'package:kongja/screens/shared/video_session_screen.dart';

void main() {
  group('a call push rings however wrong the phone clock is', () {
    Map<String, dynamic> push(Map<String, dynamic> extra) => {
      'type': 'video_ringing',
      'room_id': 'room-1',
      'caller': '{"display_name":"Jane"}',
      ...extra,
    };

    test('uses the seconds the server counted', () {
      // The phone is 10 minutes ahead: by its clock the ring has expired.
      final phoneNow = DateTime.utc(2026, 12, 5, 12, 10);
      final call = NativeIncomingCall.fromPush(
        push({
          'ring_expires_at': '2026-12-05T12:00:45.000Z',
          'ring_remaining_seconds': 44,
        }),
        now: phoneNow,
      );
      expect(call, isNotNull);
      expect(call!.ringFor, const Duration(seconds: 44));
      expect(call.isVideo, isTrue);
      expect(call.callerName, 'Jane');
    });

    test('corrects ring_expires_at with server_time on an older payload', () {
      final left = ringTimeLeft({
        'ring_expires_at': '2026-12-05T12:00:45.000Z',
        'server_time': '2026-12-05T12:00:05.000Z',
      }, now: DateTime.utc(2026, 12, 5, 11, 50));
      expect(left, const Duration(seconds: 40));
    });

    test('drops a ring that is really over', () {
      expect(
        NativeIncomingCall.fromPush(push({'ring_remaining_seconds': 0})),
        isNull,
      );
    });

    test('knows the fake call of the call test', () {
      final call = NativeIncomingCall.fromPush({
        'type': 'telephone_ringing',
        'room_id': 'test-123',
        'ring_remaining_seconds': '20',
      });
      expect(call!.isTest, isTrue);
      expect(isTestCallRoom('room-1'), isFalse);
    });
  });

  test('the caller hears ringback, the one called hears the ringtone', () {
    expect(
      CallTones.toneFor(callStatus: 'ringing', isCaller: true),
      CallTone.ringback,
    );
    expect(
      CallTones.toneFor(callStatus: 'Ringing', isCaller: false),
      CallTone.ringtone,
    );
    for (final status in ['ongoing', 'missed', 'ended', '']) {
      expect(
        CallTones.toneFor(callStatus: status, isCaller: true),
        CallTone.none,
      );
    }
  });

  test('the small video stays on screen wherever it is dragged', () {
    const size = Size(112, 160);
    const area = Rect.fromLTRB(12, 40, 400, 800);
    expect(
      clampSmallVideoOffset(const Offset(-50, -50), size: size, area: area),
      const Offset(12, 40),
    );
    expect(
      clampSmallVideoOffset(const Offset(999, 999), size: size, area: area),
      const Offset(288, 640),
    );
    expect(
      clampSmallVideoOffset(const Offset(100, 300), size: size, area: area),
      const Offset(100, 300),
    );
  });

  test('the call test says which link is broken', () {
    const phone = [CallTestCheck(label: 'Izin notifikasi', ok: true)];
    final broken = CallTestReport.fromServer({
      'push_enabled': false,
      'firebase_ready': false,
      'active_devices': 0,
      'this_device_registered': false,
      'scheduled': false,
    }, phoneChecks: phone);
    expect(broken.allOk, isFalse);
    expect(broken.scheduled, isFalse);
    expect(
      broken.checks.firstWhere((c) => c.label == 'Server mengirim push').fix,
      contains('PUSH_ENABLED=true'),
    );

    final working = CallTestReport.fromServer({
      'push_enabled': true,
      'firebase_ready': true,
      'active_devices': 1,
      'this_device_registered': true,
      'scheduled': true,
      'delay_seconds': 10,
      'last_result': {
        'outcome': 'sent',
        'success_count': 1,
        'failure_count': 0,
        'error_codes': <String>[],
      },
    }, phoneChecks: phone);
    expect(working.allOk, isTrue);
    expect(working.delaySeconds, 10);
    expect(working.lastResult, 'Tes terakhir: push diterima FCM untuk 1 HP.');
  });

  test('a chat is continued only while it runs or waits for the talent', () {
    expect(ChatService.hasReusableChatStatus({'status': 'pending'}), isTrue);
    expect(
      ChatService.hasReusableChatStatus({
        'status': 'confirmed',
        'is_active_now': true,
      }),
      isTrue,
    );
    // The hour is over: still "confirmed" on the server, but ended.
    expect(
      ChatService.hasReusableChatStatus({
        'status': 'confirmed',
        'is_active_now': false,
      }),
      isFalse,
    );
    expect(
      ChatService.hasReusableChatStatus({
        'room': {'status': 'confirmed', 'is_active_now': false},
      }),
      isFalse,
    );
    expect(ChatService.hasReusableChatStatus({'status': 'completed'}), isFalse);
  });

  test('the permission setup knows what is missing on which phone', () {
    const xiaomi = BackgroundPermissionStatus(
      notifications: true,
      fullScreenCalls: false,
      batteryUnrestricted: true,
      manufacturer: 'xiaomi',
    );
    expect(xiaomi.needsAutostart, isTrue);
    expect(xiaomi.autostartHint, contains('Mulai otomatis'));
    // Only talents get calls, so only they need the full-screen permission.
    expect(xiaomi.missingFor(receivesCalls: true), isTrue);
    expect(xiaomi.missingFor(receivesCalls: false), isFalse);

    const pixel = BackgroundPermissionStatus(
      notifications: true,
      fullScreenCalls: null,
      batteryUnrestricted: false,
      manufacturer: 'google',
    );
    expect(pixel.needsAutostart, isFalse);
    expect(pixel.missingFor(receivesCalls: false), isTrue);
    // Battery alone is not asked on every start.
    expect(pixel.criticalMissingFor(receivesCalls: true), isFalse);
  });

  test('notifications off or a muted category is asked on every start', () {
    const off = BackgroundPermissionStatus(
      notifications: false,
      fullScreenCalls: true,
      batteryUnrestricted: true,
      manufacturer: 'samsung',
    );
    expect(off.criticalMissingFor(receivesCalls: false), isTrue);

    const muted = BackgroundPermissionStatus(
      notifications: true,
      blockedChannels: ['Chat Messages'],
      fullScreenCalls: true,
      batteryUnrestricted: true,
      manufacturer: 'samsung',
    );
    expect(muted.notificationsWork, isFalse);
    expect(muted.criticalMissingFor(receivesCalls: false), isTrue);

    const noOverlay = BackgroundPermissionStatus(
      notifications: true,
      fullScreenCalls: true,
      overlay: false,
      batteryUnrestricted: true,
      manufacturer: 'vivo',
    );
    // Only talents get calls, so only they are asked to show over apps.
    expect(noOverlay.missingFor(receivesCalls: true), isTrue);
    expect(noOverlay.missingFor(receivesCalls: false), isFalse);
    expect(noOverlay.criticalMissingFor(receivesCalls: true), isFalse);
  });
}
