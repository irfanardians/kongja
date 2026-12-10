import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kongja/core/auth/auth_session.dart';
import 'package:kongja/core/services/auth_service.dart';
import 'package:kongja/core/services/review_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    AuthSession.instance.saveLogin(
      const LoginResult(role: 'user', accessToken: 't', accountId: 'user-a'),
    );
  });

  test(
    'reads who is ready to review and labels the finished service',
    () async {
      final items = await http.runWithClient(
        ReviewService.getReadyToReview,
        () => MockClient(
          (_) async => http.Response(
            jsonEncode({
              'success': true,
              'data': [
                {
                  'account_id': 'talent-b',
                  'role': 'talent',
                  'display_name': 'Nara',
                  'avatar_url': null,
                  'services': ['chat', 'telephone'],
                  'last_finished_at': '2030-01-01T05:00:00.000Z',
                },
              ],
            }),
            200,
          ),
        ),
      );

      expect(items.single.accountId, 'talent-b');
      expect(items.single.displayName, 'Nara');
      expect(items.single.avatarUrl, '');
      expect(items.single.sessionLabel, 'Obrolan & Telepon selesai');
      final finished = items.single.lastFinishedAt!;
      expect(items.single.dateLabel(now: finished), 'Selesai hari ini');
      expect(
        items.single.dateLabel(now: finished.add(const Duration(days: 1))),
        'Selesai kemarin',
      );
      expect(
        items.single.dateLabel(now: finished.add(const Duration(days: 3))),
        'Selesai 3 hari lalu',
      );
    },
  );

  test('sends the rating and note to the right side', () async {
    final sent = <String, Object?>{};
    final tokens = <String?>[];
    await http.runWithClient(
      () async {
        await ReviewService.reviewTalent(
          'talent-b',
          rating: 5,
          comment: ' Ramah ',
        );
        await ReviewService.reviewUser('user-c', rating: 4);
      },
      () => MockClient((request) async {
        sent[request.url.path] = jsonDecode(request.body);
        tokens.add(request.headers['Authorization']);
        return http.Response(jsonEncode({'success': true, 'data': {}}), 201);
      }),
    );

    expect(sent['/api/v1/talents/talent-b/reviews'], {
      'rating': 5,
      'review': 'Ramah',
    });
    expect(sent['/api/v1/users/user-c/reviews'], {'rating': 4});
    // Both requests carry the login token, or the server refuses them.
    expect(tokens, ['Bearer t', 'Bearer t']);
  });

  test('shows why a review was refused', () async {
    await expectLater(
      http.runWithClient(
        () => ReviewService.reviewTalent('talent-b', rating: 5),
        () => MockClient(
          (_) async => http.Response(
            jsonEncode({
              'message':
                  'You can review this talent after finishing a service with them',
            }),
            403,
          ),
        ),
      ),
      throwsA(
        isA<AuthServiceException>().having(
          (error) => error.message,
          'message',
          contains('after finishing'),
        ),
      ),
    );
  });

  test(
    'reads received reviews with their summary, without reviewers',
    () async {
      final received = await http.runWithClient(
        ReviewService.getReceivedReviews,
        () => MockClient(
          (_) async => http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'summary': {
                  'average_rating': 4.5,
                  'review_count': 2,
                  'rating_breakdown': {'5': 1, '4': 1, '3': 0, '2': 0, '1': 0},
                },
                'reviews': [
                  {
                    'id': 'r1',
                    'rating': 5,
                    'review': 'Ramah',
                    'created_at': '2030-01-01T05:00:00.000Z',
                  },
                  {
                    'id': 'r2',
                    'rating': 4,
                    'review': null,
                    'created_at': '2030-01-01T05:00:00.000Z',
                  },
                ],
              },
            }),
            200,
          ),
        ),
      );

      expect(received.averageLabel, '4.5');
      expect(received.reviewCount, 2);
      expect(received.breakdown, {1: 0, 2: 0, 3: 0, 4: 1, 5: 1});
      expect(received.reviews.map((review) => review.comment), ['Ramah', '']);
      final at = received.reviews.first.createdAt!;
      expect(received.reviews.first.ageLabel(now: at), 'Hari ini');
      expect(
        received.reviews.first.ageLabel(now: at.add(const Duration(days: 14))),
        '2 minggu lalu',
      );
      // The same review keeps the same animal.
      expect(received.reviews.first.emoji, received.reviews.first.emoji);

      expect(ReceivedReviews.empty.averageLabel, '-');
    },
  );

  test('talent profile reviews: summary from the list, anonymous', () {
    final reviews = ReviewService.talentReviewsFromJson(
      [
        {
          'id': 'a',
          'rating': 5,
          'review': 'Seru',
          'reviewer_display_name': 'Anonim',
        },
        {'id': 'b', 'rating': 4, 'review': ''},
        {'id': 'c', 'rating': 4},
      ],
      {'average_rating': '1.0', 'review_count': 99},
    );
    expect(reviews.reviewCount, 3);
    expect(reviews.averageLabel, '4.3');
    expect(reviews.breakdown[4], 2);
    expect(reviews.breakdown[5], 1);
    expect(reviews.reviews.first.comment, 'Seru');
  });

  test('sends which finished session a review is for', () async {
    final items = await http.runWithClient(
      ReviewService.getReadyToReview,
      () => MockClient(
        (_) async => http.Response(
          jsonEncode({
            'success': true,
            'data': [
              {
                'account_id': 'talent-b',
                'session_id': 'room-1',
                'session_type': 'telephone',
                'services': ['telephone'],
              },
            ],
          }),
          200,
        ),
      ),
    );
    expect(items.single.sessionId, 'room-1');
    expect(items.single.sessionType, 'telephone');

    Map<String, dynamic>? sent;
    await http.runWithClient(
      () => ReviewService.reviewTalent(
        'talent-b',
        rating: 1,
        sessionId: items.single.sessionId,
        sessionType: items.single.sessionType,
      ),
      () => MockClient((request) async {
        sent = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(jsonEncode({'success': true, 'data': {}}), 201);
      }),
    );
    expect(sent, {
      'rating': 1,
      'session_id': 'room-1',
      'session_type': 'telephone',
    });
    // An older backend sends no session: the newest one is taken there.
    expect(ReviewService.reviewBody(5, ' ', '', ''), {'rating': 5});
  });
}
