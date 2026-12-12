import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';
import 'api_client.dart';

/// Kongja's own ad, shown full screen when the app opens.
class AppOpenAdData {
  const AppOpenAdData({
    required this.id,
    required this.imageUrl,
    required this.durationSeconds,
    this.linkUrl = '',
  });

  final String id;
  final String imageUrl;
  final int durationSeconds;

  /// Opened when the picture is tapped; empty: a tap closes the ad.
  final String linkUrl;

  /// Reads the server's `data`; null when there is no ad to show.
  static AppOpenAdData? fromJson(Object? json) {
    if (json is! Map) {
      return null;
    }
    final imageUrl = ApiConfig.resolveExternalUrl(
      json['image_url']?.toString() ?? '',
    );
    if (imageUrl.isEmpty) {
      return null;
    }
    final seconds = json['duration_seconds'];
    return AppOpenAdData(
      id: json['id']?.toString() ?? '',
      imageUrl: imageUrl,
      durationSeconds: seconds is num ? seconds.toInt().clamp(3, 15) : 5,
      linkUrl: webLink(json['link_url']),
    );
  }
}

/// [value] when it is an http(s) address, else empty: a tap on an ad may
/// only ever open a web page.
String webLink(Object? value) {
  final text = value?.toString().trim() ?? '';
  final uri = Uri.tryParse(text);
  if (uri == null || !uri.hasAuthority) {
    return '';
  }
  return uri.scheme == 'https' || uri.scheme == 'http' ? text : '';
}

class AppOpenAdService {
  AppOpenAdService._();

  static const _lastShownKey = 'app_open_ad_last_shown';

  /// The ad for this account now, or null (none, turned off, or offline).
  /// Live ads take turns: the server gives the one after the last shown here.
  static Future<AppOpenAdData?> fetchCurrent() async {
    try {
      final last = await _lastShown();
      final response = await ApiClient.get(
        '/app-open-ads/current',
        queryParameters: last.isEmpty ? null : {'after': last},
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return null;
      }
      final decoded = jsonDecode(response.body);
      return decoded is Map ? AppOpenAdData.fromJson(decoded['data']) : null;
    } catch (_) {
      return null;
    }
  }

  /// Remembers [adId] so the next app open shows the next ad.
  static Future<void> markShown(String adId) async {
    if (adId.isEmpty) {
      return;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_lastShownKey, adId);
    } catch (_) {
      // No storage: the turn starts again next time.
    }
  }

  static Future<String> _lastShown() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString(_lastShownKey) ?? '';
    } catch (_) {
      return '';
    }
  }
}
