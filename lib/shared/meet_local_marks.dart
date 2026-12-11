import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/auth/auth_session.dart';
import 'demo_schedule_store.dart';

/// Meetup news already seen on this phone, per account, so the bell count
/// goes away once it is opened: new requests for a talent, and the talent's
/// answers for a user. The items themselves stay listed.
class MeetLocalMarks extends ChangeNotifier {
  Set<String> _seen = {};
  String? _accountId;

  static String _seenKey(String account) => 'meet_seen.$account';

  /// Reads the marks of the signed-in account; again after a switch.
  Future<void> load() async {
    final account = AuthSession.instance.accountId;
    if (account == _accountId) {
      return;
    }
    final preferences = await SharedPreferences.getInstance();
    _accountId = account;
    _seen = (preferences.getStringList(_seenKey(account)) ?? const []).toSet();
    notifyListeners();
  }

  bool isSeen(String bookingId) => _seen.contains(bookingId);

  Future<void> markSeen(Iterable<String> bookingIds) async {
    await load();
    final before = _seen.length;
    _seen.addAll(bookingIds);
    if (_seen.length == before) {
      return;
    }
    notifyListeners();
    final preferences = await SharedPreferences.getInstance();
    await preferences.setStringList(_seenKey(_accountId!), _seen.toList());
  }

  @visibleForTesting
  void reset() {
    _seen = {};
    _accountId = null;
  }
}

final meetLocalMarks = MeetLocalMarks();

/// A user's update is the booking in its current state, so a later change
/// of the same booking counts as news again.
String meetUpdateMark(DemoMeetRequest request) =>
    '${request.id}:${request.status.name}';
