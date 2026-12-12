class ApiConfig {
  ApiConfig._();

  //static const String baseUrl = 'http://localhost:3000/api/v1';
  //static const String socketBaseUrl = 'http://localhost:3000';
  static const String baseUrl = 'https://api.kongja.site/api/v1';
  static const String socketBaseUrl = 'https://api.kongja.site';
  static const bool enableLiveKit = bool.fromEnvironment(
    'ENABLE_LIVEKIT',
    defaultValue: true,
  );

  /// The "Web client" OAuth id from Firebase / Google Cloud, so Google
  /// Sign-In gives an ID token the server can check. Empty: the Google
  /// button explains that it is not set up yet. Not a secret.
  static const String googleServerClientId = String.fromEnvironment(
    'GOOGLE_SERVER_CLIENT_ID',
    defaultValue:
        '337178367552-d09j385vjm8sjd0bvn1ekrum7sg2emmp.apps.googleusercontent.com',
  );

  static Uri get publicBaseUri => Uri.parse(socketBaseUrl);

  /// The server's old address. Links saved with it (photos, files) now go
  /// to [socketBaseUrl], over HTTPS.
  static const _legacyHosts = {'103.119.51.149'};

  /// The port the API used to answer on directly.
  static const _legacyApiPort = 3000;

  static Uri uri(String path, {Map<String, dynamic>? queryParameters}) {
    final normalizedPath = path.startsWith('/') ? path : '/$path';
    return Uri.parse('$baseUrl$normalizedPath').replace(
      queryParameters: queryParameters?.map(
        (key, value) => MapEntry(key, value.toString()),
      ),
    );
  }

  static String resolveExternalUrl(String value) {
    final trimmedValue = value.trim();
    if (trimmedValue.isEmpty) {
      return '';
    }

    final parsed = Uri.tryParse(trimmedValue);
    if (parsed == null) {
      return '';
    }

    if (!parsed.hasScheme) {
      final normalizedPath = trimmedValue.startsWith('/')
          ? trimmedValue
          : '/$trimmedValue';
      return publicBaseUri.resolve(normalizedPath).toString();
    }

    final normalizedHost = parsed.host.trim().toLowerCase();
    // Only web links to the API itself (photos, files). Other services on
    // the same machine, such as LiveKit on ws://…:7880, keep their address.
    final isWebLink = parsed.scheme == 'http' || parsed.scheme == 'https';
    final isApiPort = !parsed.hasPort || parsed.port == _legacyApiPort;
    if (isWebLink &&
        isApiPort &&
        (normalizedHost == 'localhost' ||
            normalizedHost == '127.0.0.1' ||
            _legacyHosts.contains(normalizedHost))) {
      return publicBaseUri
          .replace(
            path: parsed.path,
            query: parsed.hasQuery ? parsed.query : null,
            fragment: parsed.hasFragment ? parsed.fragment : null,
          )
          .toString();
    }

    return parsed.toString();
  }
}
