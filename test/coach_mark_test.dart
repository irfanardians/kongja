import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kongja/screens/shared/coach_mark.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _tour = 'test_tour';

const _steps = [
  CoachStep(targetId: 'a', title: 'Step A', body: 'About A'),
  CoachStep(targetId: 'missing', title: 'Step Missing', body: 'Not on screen'),
  CoachStep(
    targetId: 'b',
    title: 'Step B',
    body: 'About B',
    gesture: CoachGesture.longPress,
  ),
];

Widget _app() {
  return MaterialApp(
    home: Builder(
      builder: (context) => Scaffold(
        body: Column(
          children: [
            const CoachTarget(id: 'a', child: Text('Target A')),
            const CoachTarget(id: 'b', child: Text('Target B')),
            ElevatedButton(
              onPressed: () =>
                  CoachMarks.showOnce(context, tourId: _tour, steps: _steps),
              child: const Text('start'),
            ),
          ],
        ),
      ),
    ),
  );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('walks the steps on screen, skipping missing targets', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await tester.tap(find.text('start'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    expect(find.text('Step A'), findsOneWidget);
    expect(find.text('1/2'), findsOneWidget);

    await tester.tap(find.text('Lanjut'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Step B'), findsOneWidget);
    expect(find.text('Step Missing'), findsNothing);
    expect(find.text('Tahan'), findsOneWidget);
    // Last step: no Skip, just close.
    expect(find.text('Lewati'), findsNothing);

    await tester.tap(find.text('Mengerti'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Step B'), findsNothing);
    expect(await CoachMarks.isDone(_tour), isTrue);
  });

  testWidgets('skip closes the tour and it is not shown again', (tester) async {
    await tester.pumpWidget(_app());
    await tester.tap(find.text('start'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text('Step A'), findsOneWidget);

    await tester.tap(find.text('Lewati'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text('Step A'), findsNothing);

    await tester.tap(find.text('start'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text('Step A'), findsNothing);

    // Asked again from Settings: shown once more.
    await CoachMarks.replay(_tour);
    await tester.tap(find.text('start'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Step A'), findsOneWidget);
  });
}
