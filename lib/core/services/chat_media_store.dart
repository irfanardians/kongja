import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import 'api_client.dart';

/// Downloads chat photos and voice notes with the login (they are private
/// to the room) and keeps them for the rest of the app run.
class ChatMediaStore {
  ChatMediaStore._();

  static const int _maxCached = 40;
  static final Map<String, Uint8List> _bytes = <String, Uint8List>{};
  static final Map<String, Future<Uint8List>> _loading =
      <String, Future<Uint8List>>{};

  static Future<Uint8List> bytes(String path) {
    final cached = _bytes[path];
    if (cached != null) {
      return Future.value(cached);
    }
    return _loading.putIfAbsent(path, () async {
      try {
        final response = await ApiClient.get(path);
        if (response.statusCode < 200 || response.statusCode >= 300) {
          throw HttpException('Media ${response.statusCode}');
        }
        if (_bytes.length >= _maxCached) {
          _bytes.remove(_bytes.keys.first);
        }
        return _bytes[path] = response.bodyBytes;
      } finally {
        _loading.remove(path);
      }
    });
  }

  /// A local copy, for the audio player.
  static Future<File> file(String path, {String extension = '.m4a'}) async {
    final directory = await getTemporaryDirectory();
    final name = path.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_');
    final file = File('${directory.path}/chat_$name$extension');
    if (await file.exists() && await file.length() > 0) {
      return file;
    }
    return file.writeAsBytes(await bytes(path), flush: true);
  }

  static void clear() => _bytes.clear();
}
