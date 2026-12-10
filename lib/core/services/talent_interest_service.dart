import 'dart:async';

import 'api_client.dart';

/// Tells the server what the user looks at or for, so Home lists talents
/// to their taste. Never blocks or fails the screen: a lost sign only makes
/// the order a little less personal.
class TalentInterestService {
  TalentInterestService._();

  /// A long press on a talent card.
  static void preview(String talentAccountId) {
    if (talentAccountId.trim().isNotEmpty) {
      _send({'kind': 'preview', 'talent_account_id': talentAccountId});
    }
  }

  /// The user filtered Home by a city.
  static void searchCity(String city) {
    if (city.trim().isNotEmpty) {
      _send({'kind': 'search', 'city': city.trim()});
    }
  }

  static void _send(Map<String, dynamic> body) {
    unawaited(
      ApiClient.postJson(
        '/talent-interest',
        body: body,
        authorized: true,
      ).then((_) {}, onError: (Object _) {}),
    );
  }
}
