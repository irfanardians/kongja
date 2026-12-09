import 'package:flutter_test/flutter_test.dart';
import 'package:kongja/core/services/chat_service.dart';
import 'package:kongja/screens/shared/chat_media.dart';

void main() {
  test('reads photo and voice note data from the server', () {
    final media = ChatMedia.tryParse({
      'url': '/chat/r1/media/m1',
      'mime_type': 'audio/mp4',
      'size_bytes': 2048,
      'duration_seconds': 12,
    })!;
    expect(media.path, '/chat/r1/media/m1');
    expect(media.durationSeconds, 12);
    expect(ChatMedia.tryParse({'url': ''}), isNull);
    expect(ChatMedia.tryParse(null), isNull);
  });

  test('a message is only shown as media when it has a file', () {
    ChatMessageData message(String type, {ChatMedia? media}) =>
        ChatMessageData(
          id: '1',
          roomId: 'r1',
          text: '📷 Foto',
          senderRole: 'user',
          senderAccountId: 'a',
          timestampLabel: '',
          createdAt: DateTime(2026),
          roomStatus: '',
          clientMessageId: '',
          messageType: type,
          media: media,
        );
    const file = ChatMedia(
      path: '/x',
      mimeType: 'image/png',
      sizeBytes: 1,
      durationSeconds: null,
    );
    expect(message('image', media: file).isImage, isTrue);
    expect(message('image').isImage, isFalse);
    expect(message('voice', media: file).isVoice, isTrue);
    expect(message('text', media: file).isImage, isFalse);
  });

  test('upload types and durations', () {
    expect(chatMediaMimeType('/tmp/a.JPG'), 'image/jpeg');
    expect(chatMediaMimeType('/tmp/a.png'), 'image/png');
    expect(chatMediaMimeType('/tmp/voice_1.m4a'), 'audio/mp4');
    expect(formatVoiceDuration(const Duration(seconds: 75)), '1:15');
    expect(const ChatMediaDraft.voice('/v.m4a', 9).mimeType, 'audio/mp4');
  });
}
