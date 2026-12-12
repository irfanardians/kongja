import 'package:flutter_test/flutter_test.dart';
import 'package:kongja/core/config/api_config.dart';

void main() {
  test('the app talks to the domain over HTTPS', () {
    expect(ApiConfig.baseUrl, 'https://api.kongja.site/api/v1');
    expect(ApiConfig.socketBaseUrl, 'https://api.kongja.site');
  });

  test('links saved with the old IP or localhost go to the domain', () {
    expect(
      ApiConfig.resolveExternalUrl(
        'http://103.119.51.149:3000/uploads/avatars/a.jpg?v=2',
      ),
      'https://api.kongja.site/uploads/avatars/a.jpg?v=2',
    );
    expect(
      ApiConfig.resolveExternalUrl('http://localhost:3000/uploads/b.png'),
      'https://api.kongja.site/uploads/b.png',
    );
    expect(
      ApiConfig.resolveExternalUrl('/uploads/c.png'),
      'https://api.kongja.site/uploads/c.png',
    );
    // Other sites are left alone.
    expect(
      ApiConfig.resolveExternalUrl('https://cdn.example.com/d.png'),
      'https://cdn.example.com/d.png',
    );
  });

  test('LiveKit and other services keep their own address', () {
    expect(
      ApiConfig.resolveExternalUrl('ws://103.119.51.149:7880'),
      'ws://103.119.51.149:7880',
    );
    expect(
      ApiConfig.resolveExternalUrl('wss://livekit.kongja.site'),
      'wss://livekit.kongja.site',
    );
    expect(
      ApiConfig.resolveExternalUrl('http://103.119.51.149:7880/x'),
      'http://103.119.51.149:7880/x',
    );
  });
}
