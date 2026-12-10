import 'package:flutter/foundation.dart';

import 'api_client.dart';
import 'auth_service.dart';
import '../l10n/app_language.dart';

/// The hearts on talent pages. One shared set of liked talents, so the heart
/// and the Favorites tab always agree.
class FavoriteService {
  FavoriteService._();

  /// Account ids of the liked talents.
  static final ValueNotifier<Set<String>> likedIds = ValueNotifier<Set<String>>(
    const <String>{},
  );

  /// Goes up each time the server has saved a like or unlike, so the
  /// Favorites tab reloads only once the change is really there.
  static final ValueNotifier<int> savedChanges = ValueNotifier<int>(0);

  static bool _loaded = false;

  /// Likes still on their way to the server.
  static int _saving = 0;

  static bool isLiked(String talentAccountId) =>
      likedIds.value.contains(talentAccountId.trim());

  /// Reads the liked ids once (or again with [force]).
  static Future<void> loadIds({bool force = false}) async {
    if (_loaded && !force) {
      return;
    }
    final decoded = await ApiClient.getJson('/favorites/ids');
    final rows = decoded is Map ? decoded['data'] : null;
    likedIds.value = {
      if (rows is List)
        for (final id in rows)
          if (id.toString().trim().isNotEmpty) id.toString().trim(),
    };
    _loaded = true;
  }

  /// Likes or unlikes. The heart changes at once; if the server refuses, it
  /// changes back and the error is thrown.
  static Future<void> setLiked(String talentAccountId, bool liked) async {
    final id = talentAccountId.trim();
    if (id.isEmpty) {
      throw AuthServiceException(
        tr('Talent ID not found.', 'ID talent tidak ditemukan.'),
      );
    }
    final before = likedIds.value;
    likedIds.value = liked ? {...before, id} : ({...before}..remove(id));
    _saving++;
    try {
      final response = liked
          ? await ApiClient.putJson('/favorites/$id')
          : await ApiClient.delete('/favorites/$id');
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw AuthServiceException(
          liked
              ? tr('Failed to save the like.', 'Gagal menyimpan tanda suka.')
              : tr('Failed to remove the like.', 'Gagal menghapus tanda suka.'),
        );
      }
      savedChanges.value++;
    } catch (error) {
      // Undo only this talent: other hearts may have changed meanwhile.
      final current = {...likedIds.value};
      if (before.contains(id)) {
        current.add(id);
      } else {
        current.remove(id);
      }
      likedIds.value = current;
      rethrow;
    } finally {
      _saving--;
    }
  }

  /// The liked talents, last liked first, in the `/talents` shape.
  static Future<List<Map<String, dynamic>>> getFavorites() async {
    final decoded = await ApiClient.getJson('/favorites');
    final rows = decoded is Map ? decoded['data'] : null;
    final talents = [
      if (rows is List)
        for (final row in rows)
          if (row is Map) Map<String, dynamic>.from(row),
    ];
    // While a heart is still saving, the server's list is older than the
    // screen; keep the hearts as they are then.
    if (_saving == 0) {
      likedIds.value = {
        for (final talent in talents) talent['account_id'].toString(),
      };
      _loaded = true;
    }
    return talents;
  }

  /// On logout: the next account has its own likes.
  static void clear() {
    likedIds.value = const <String>{};
    _loaded = false;
    savedChanges.value = 0;
  }
}
