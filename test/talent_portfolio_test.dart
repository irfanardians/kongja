import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kongja/screens/talent/talent_portfolio_section.dart';

void main() {
  Future<List<String>> pumpSection(WidgetTester tester, int count) async {
    final calls = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: TalentPortfolioSection(
              photos: [
                for (var i = 0; i < count; i++)
                  PortfolioPhotoItem(
                    source: '/missing/p$i.png',
                    isLocal: true,
                    mediaId: 'm$i',
                  ),
              ],
              maxPhotos: 5,
              onAdd: () => calls.add('add'),
              onOpen: (index) => calls.add('open $index'),
              onReplace: (index) => calls.add('replace $index'),
              onDelete: (index) => calls.add('delete $index'),
            ),
          ),
        ),
      ),
    );
    return calls;
  }

  testWidgets('shows the count, one add place and a menu per photo', (
    tester,
  ) async {
    final calls = await pumpSection(tester, 2);

    expect(find.text('2 / 5'), findsOneWidget);
    expect(find.byIcon(Icons.more_vert_rounded), findsNWidgets(2));
    // Only the next free place adds; the other empty places just show room.
    expect(find.byIcon(Icons.add_photo_alternate_outlined), findsOneWidget);
    expect(find.byIcon(Icons.add_rounded), findsNWidgets(2));

    await tester.tap(find.byIcon(Icons.add_photo_alternate_outlined));
    await tester.tap(find.byIcon(Icons.add_rounded).first);
    expect(calls, ['add']);
  });

  testWidgets('the photo menu views, replaces or deletes that photo', (
    tester,
  ) async {
    final calls = await pumpSection(tester, 3);

    for (final (label, call) in [
      ('Lihat foto', 'open 1'),
      ('Ganti foto', 'replace 1'),
      ('Hapus foto', 'delete 1'),
    ]) {
      await tester.tap(find.byIcon(Icons.more_vert_rounded).at(1));
      await tester.pumpAndSettle();
      expect(find.text('Foto 2 dari 3'), findsOneWidget);
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(calls.last, call);
    }
  });

  testWidgets('a full portfolio has no add place', (tester) async {
    await pumpSection(tester, 5);
    expect(find.text('5 / 5'), findsOneWidget);
    expect(find.byIcon(Icons.add_photo_alternate_outlined), findsNothing);
    expect(find.textContaining('Portofolio penuh'), findsOneWidget);
  });
}
