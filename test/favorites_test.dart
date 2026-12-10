import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kongja/core/services/favorite_service.dart';
import 'package:kongja/screens/user/favorites_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> talent(String id, String name) => {
  'account_id': id,
  'stage_name': name,
  'city': 'Jakarta',
  'country': 'Indonesia',
  'level': 'gold',
};

/// A fake server that remembers likes, like the real one.
class FakeFavorites {
  final List<String> liked = ['t2', 't1'];
  final names = {'t1': 'Nara', 't2': 'Clara', 't3': 'Sora'};
  bool failWrites = false;

  Future<http.Response> handle(http.Request request) async {
    final path = request.url.path;
    http.Response json(Object body, [int status = 200]) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
    if (path.endsWith('/favorites/ids')) {
      return json({'data': liked});
    }
    if (path.endsWith('/favorites')) {
      return json({
        'data': [for (final id in liked) talent(id, names[id]!)],
      });
    }
    final id = path.split('/').last;
    if (failWrites) {
      return json({'message': 'down'}, 500);
    }
    if (request.method == 'PUT') {
      liked
        ..remove(id)
        ..insert(0, id);
    } else if (request.method == 'DELETE') {
      liked.remove(id);
    }
    return json({
      'data': {'talent_account_id': id, 'is_favorite': request.method == 'PUT'},
    });
  }
}

void main() {
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    FavoriteService.clear();
  });

  test('a like stays until unliked, and a failed one is undone', () async {
    final server = FakeFavorites();
    await http.runWithClient(() async {
      await FavoriteService.loadIds();
      expect(FavoriteService.likedIds.value, {'t1', 't2'});

      await FavoriteService.setLiked('t3', true);
      expect(FavoriteService.isLiked('t3'), isTrue);
      expect(server.liked.first, 't3');

      await FavoriteService.setLiked('t1', false);
      expect(FavoriteService.isLiked('t1'), isFalse);
      expect(server.liked, ['t3', 't2']);

      server.failWrites = true;
      await expectLater(FavoriteService.setLiked('t2', false), throwsException);
      // The heart goes back to liked.
      expect(FavoriteService.isLiked('t2'), isTrue);
    }, () => MockClient(server.handle));
  });

  testWidgets('the Favorites tab lists likes and drops an unlike at once', (
    tester,
  ) async {
    final server = FakeFavorites();
    await http.runWithClient(() async {
      await tester.pumpWidget(
        const MaterialApp(home: FavoritesScreen(showBottomNav: false)),
      );
      await tester.pumpAndSettle();
      expect(find.text('2 talent yang kamu sukai'), findsOneWidget);
      expect(find.textContaining('Clara'), findsWidgets);
      expect(find.textContaining('Nara'), findsWidgets);

      // Unliked on the talent's page.
      await FavoriteService.setLiked('t1', false);
      await tester.pumpAndSettle();
      expect(find.textContaining('Nara'), findsNothing);
      expect(find.text('1 talent yang kamu sukai'), findsOneWidget);
    }, () => MockClient(server.handle));
  });

  testWidgets('a new like shows in the open Favorites tab and stays liked', (
    tester,
  ) async {
    final server = FakeFavorites();
    await http.runWithClient(() async {
      await tester.pumpWidget(
        const MaterialApp(home: FavoritesScreen(showBottomNav: false)),
      );
      await tester.pumpAndSettle();
      expect(find.text('2 talent yang kamu sukai'), findsOneWidget);

      // Liked on the talent's page while the tab stays open.
      await FavoriteService.setLiked('t3', true);
      await tester.pumpAndSettle();
      expect(find.textContaining('Sora'), findsWidgets);
      expect(find.text('3 talent yang kamu sukai'), findsOneWidget);
      // The heart on the talent's page is still liked.
      expect(FavoriteService.isLiked('t3'), isTrue);
    }, () => MockClient(server.handle));
  });

  testWidgets('no likes yet explains how to like', (tester) async {
    final server = FakeFavorites()..liked.clear();
    await http.runWithClient(() async {
      await tester.pumpWidget(
        const MaterialApp(home: FavoritesScreen(showBottomNav: false)),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('ketuk ikon hati'), findsOneWidget);
    }, () => MockClient(server.handle));
  });
}
