import '../../core/utils/country_code.dart';
import 'user_ui_shared.dart';
import '../../core/l10n/app_language.dart';

/// Turns talents from the server (`/talents`, `/favorites`) into the cards
/// of the user screens. Shared by Home and Favorites.
List<DemoUserHost> mapTalentsToHosts(List<Map<String, dynamic>> talents) {
  return talents
      .asMap()
      .entries
      .map((entry) => mapTalentToHost(entry.value, entry.key))
      .toList(growable: false);
}

DemoUserHost mapTalentToHost(Map<String, dynamic> talent, int index) {
  final accountId = _stringValue(talent['account_id']);
  final stageName = _stringValue(
    talent['stage_name'],
    fallback: 'Talent ${index + 1}',
  );
  final bio = _stringValue(talent['bio']);
  final city = _stringValue(
    talent['city'],
    fallback: tr('Unknown City', 'Kota tidak diketahui'),
  );
  final country = _stringValue(talent['country'], fallback: 'Indonesia');
  final avatarUrl = _stringValue(
    talent['avatar_url'],
    fallback: _nestedStringValue(talent['talent_information'], 'avatar_url'),
  );
  final specialties = _stringList(talent['specialties']);
  final languages = _stringList(talent['languages']);
  final level = _stringValue(talent['level'], fallback: 'basic');
  final verificationStatus = _stringValue(talent['verification_status']);
  final description = bio.isNotEmpty
      ? bio
      : specialties.isNotEmpty
      ? specialties.join(' • ')
      : tr('Ready to connect', 'Siap terhubung');

  return DemoUserHost(
    id: accountId.hashCode == 0 ? index + 1 : accountId.hashCode,
    accountId: accountId,
    name: stageName,
    age: _intValue(talent['age']),
    city: city,
    countryCode: countryCodeFor(code: talent['country_code'], country: country),
    description: description,
    imageUrl: avatarUrl,
    pricePerMin: _resolvePricePerHour(talent['tier_pricing'], level),
    tierLabel: _tierLabel(level),
    rating: _doubleValue(talent['average_rating']),
    reviewCount: _intValue(talent['review_count']),
    badges: _buildBadges(
      level: level,
      verificationStatus: verificationStatus,
      specialties: specialties,
      languages: languages,
    ),
    portfolio: avatarUrl.isEmpty ? const [] : [avatarUrl],
    isOnline: _boolValue(talent['is_online_setting']),
    location: '$city, $country',
    biography: bio.isNotEmpty ? bio : description,
    languages: languages,
    specialties: specialties,
    servicePrices: _resolveServicePrices(talent['tier_pricing']),
    gender: _stringValue(talent['gender']),
  );
}

String _stringValue(dynamic value, {String fallback = ''}) {
  if (value is String && value.trim().isNotEmpty) {
    return value.trim();
  }
  return fallback;
}

String _nestedStringValue(dynamic parent, String key) {
  if (parent is Map<String, dynamic>) {
    return _stringValue(parent[key]);
  }
  return '';
}

List<String> _stringList(dynamic value) {
  if (value is List) {
    return value
        .whereType<String>()
        .map((item) => item.trim())
        .where((item) => item.isNotEmpty)
        .toList(growable: false);
  }
  return const [];
}

int _intValue(dynamic value) {
  if (value is int) {
    return value;
  }
  if (value is num) {
    return value.toInt();
  }
  if (value is String) {
    return int.tryParse(value) ?? 0;
  }
  return 0;
}

double _doubleValue(dynamic value) {
  if (value is double) {
    return value;
  }
  if (value is num) {
    return value.toDouble();
  }
  if (value is String) {
    return double.tryParse(value) ?? 0;
  }
  return 0;
}

bool _boolValue(dynamic value) {
  if (value is bool) {
    return value;
  }
  if (value is num) {
    return value != 0;
  }
  if (value is String) {
    final normalized = value.trim().toLowerCase();
    return normalized == 'true' || normalized == '1';
  }
  return false;
}

List<String> _buildBadges({
  required String level,
  required String verificationStatus,
  required List<String> specialties,
  required List<String> languages,
}) {
  final badges = <String>[];
  if (level.isNotEmpty) {
    badges.add(_capitalize(level));
  }
  if (verificationStatus.isNotEmpty && verificationStatus != 'draft') {
    badges.add(_capitalize(verificationStatus));
  }
  badges.addAll(specialties.take(2));
  if (badges.length < 3) {
    badges.addAll(languages.take(3 - badges.length));
  }
  return badges.toSet().toList(growable: false);
}

String _capitalize(String value) {
  if (value.isEmpty) {
    return value;
  }
  return '${value[0].toUpperCase()}${value.substring(1)}';
}

String _tierLabel(String level) {
  final normalized = level.trim();
  if (normalized.isEmpty) {
    return tr('Basic', 'Dasar');
  }

  return _capitalize(normalized);
}

int _resolvePricePerHour(dynamic tierPricing, String level) {
  final servicePrices = _resolveServicePrices(tierPricing);
  final chatPrice = servicePrices['chat'] ?? 0;
  if (chatPrice > 0) {
    return chatPrice;
  }

  switch (level.toLowerCase()) {
    case 'bronze':
    case 'basic':
      return 20;
    case 'silver':
      return 25;
    case 'gold':
      return 30;
    case 'platinum':
      return 35;
    case 'diamond':
      return 40;
    case 'star':
      return 45;
    case 'premium':
      return 50;
    default:
      return 20;
  }
}

Map<String, int> _resolveServicePrices(dynamic tierPricing) {
  final prices = <String, int>{};
  if (tierPricing is Map<String, dynamic>) {
    final services = tierPricing['services'];
    if (services is List) {
      for (final service in services) {
        if (service is! Map<String, dynamic>) {
          continue;
        }

        final serviceType = _stringValue(service['service_type']).toLowerCase();
        final parsedCoinAmount = _intValue(service['coin_amount']);
        final normalizedServiceType = _normalizeServiceType(serviceType);
        if (normalizedServiceType.isNotEmpty && parsedCoinAmount > 0) {
          prices[normalizedServiceType] = parsedCoinAmount;
        }
      }
    }

    for (final key in const [
      'chat',
      'voice',
      'call',
      'voice_call',
      'video',
      'video_call',
      'meet',
      'offline_meet',
    ]) {
      final normalizedServiceType = _normalizeServiceType(key);
      if (normalizedServiceType.isEmpty) {
        continue;
      }

      final rawPrice = tierPricing[key];
      final parsedPrice = rawPrice is Map<String, dynamic>
          ? (_intValue(rawPrice['coin_amount']) > 0
                ? _intValue(rawPrice['coin_amount'])
                : _intValue(rawPrice['price_per_hour']))
          : _intValue(rawPrice);
      if (parsedPrice > 0) {
        prices[normalizedServiceType] = parsedPrice;
      }
    }
  }

  return prices;
}

String _normalizeServiceType(String rawType) {
  switch (rawType.trim().toLowerCase()) {
    case 'chat':
      return 'chat';
    case 'voice':
    case 'call':
    case 'voice_call':
    case 'audio':
      return 'voice';
    case 'video':
    case 'video_call':
      return 'video';
    case 'meet':
    case 'offline_meet':
    case 'offline':
    case 'meeting':
      return 'meet';
    default:
      return '';
  }
}
