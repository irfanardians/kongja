import 'package:flutter_test/flutter_test.dart';
import 'package:kongja/core/services/talent_public_profile_service.dart';

void main() {
  test('reads which services the talent tier closes, and why', () {
    final closed = TalentPublicProfileService.parseUnavailableServices({
      'services': {
        'chat': {'available': false, 'reason': 'not_offered'},
        'call': {'available': false, 'reason': 'quota_full'},
        'video': {'available': true, 'reason': null},
        'meet': {'available': false, 'reason': 'not_offered'},
      },
      'session_quota': {'limit': 20, 'used': 20, 'remaining': 0},
    });
    expect(closed, {
      'chat': 'not_offered',
      'voice': 'quota_full',
      'meet': 'not_offered',
    });
  });

  test('an older server that says nothing closes nothing', () {
    expect(TalentPublicProfileService.parseUnavailableServices(null), isNull);
  });
}
