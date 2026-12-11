import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kongja/screens/user/user_ui_shared.dart';

void main() {
  test('men get the blue photo, women the pink one, others none', () {
    expect(DefaultProfilePhoto.assetFor('male'), DefaultProfilePhoto.male);
    expect(DefaultProfilePhoto.assetFor(' Female '), DefaultProfilePhoto.female);
    expect(DefaultProfilePhoto.assetFor(''), isNull);
    expect(DefaultProfilePhoto.assetFor('other'), isNull);
  });

  testWidgets('no photo shows the default photo for the gender', (
    tester,
  ) async {
    for (final (gender, asset) in [
      ('male', DefaultProfilePhoto.male),
      ('female', DefaultProfilePhoto.female),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 170,
            height: 236,
            child: ProfilePhotoImage(url: '', gender: gender),
          ),
        ),
      );
      expect(find.byKey(ValueKey(asset)), findsOneWidget);
    }
  });
}
