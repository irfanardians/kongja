import 'package:flutter_test/flutter_test.dart';
import 'package:kongja/core/services/chat_service.dart';
import 'package:kongja/screens/user/user_ui_shared.dart';

void main() {
  test('reads the online switch from the broadcast', () {
    final change = TalentPresenceChange.tryParse({
      'account_id': 'talent-1',
      'is_online': true,
      'is_online_setting': false,
    })!;
    expect(change.accountId, 'talent-1');
    // The list shows the talent's own switch.
    expect(change.isOnline, isFalse);

    expect(
      TalentPresenceChange.tryParse({
        'account_id': 't',
        'is_online': true,
      })!.isOnline,
      isTrue,
    );
    expect(TalentPresenceChange.tryParse({'is_online': true}), isNull);
    expect(TalentPresenceChange.tryParse({'account_id': 't'}), isNull);
    expect(TalentPresenceChange.tryParse('nope'), isNull);
  });

  test('withOnline changes only the online flag', () {
    const host = DemoUserHost(
      id: 1,
      name: 'Nara',
      age: 24,
      city: 'Bandung',
      countryCode: 'ID',
      description: '',
      imageUrl: '',
      pricePerMin: 100,
      tierLabel: 'Silver',
      rating: 4.5,
      reviewCount: 3,
      badges: [],
      portfolio: [],
      isOnline: false,
      location: 'Bandung',
      accountId: 'talent-1',
      servicePrices: {'chat': 100},
    );
    final flipped = host.withOnline(!host.isOnline);
    expect(flipped.isOnline, !host.isOnline);
    expect(flipped.accountId, host.accountId);
    expect(flipped.name, host.name);
    expect(flipped.servicePrices, host.servicePrices);
  });
}
