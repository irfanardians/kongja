import 'package:flutter/material.dart';

import '../../core/services/review_service.dart';

const Color _gold = Color(0xFFF1B62D);

/// Stars for a rating, half stars included.
class _Stars extends StatelessWidget {
  const _Stars({required this.rating, this.size = 16});

  final double rating;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 1; i <= 5; i++)
          Icon(
            rating >= i
                ? Icons.star_rounded
                : rating >= i - 0.5
                ? Icons.star_half_rounded
                : Icons.star_outline_rounded,
            size: size,
            color: _gold,
          ),
      ],
    );
  }
}

/// One review. The writer stays anonymous: an animal instead of a photo.
class _ReviewTile extends StatelessWidget {
  const _ReviewTile({required this.review, required this.onDark});

  final ReceivedReview review;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final strong = onDark ? Colors.white : const Color(0xFF1F1A17);
    final soft = onDark ? Colors.white70 : const Color(0xFF6B5E55);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CircleAvatar(
          radius: 20,
          backgroundColor: onDark
              ? Colors.white.withValues(alpha: 0.16)
              : const Color(0xFFF4EDE4),
          child: Text(review.emoji, style: const TextStyle(fontSize: 20)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    'Anonim',
                    style: TextStyle(
                      color: strong,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 8),
                  _Stars(rating: review.rating.toDouble(), size: 14),
                  const Spacer(),
                  Text(
                    review.ageLabel(),
                    style: TextStyle(color: soft, fontSize: 12),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                review.comment.isEmpty ? 'Tanpa komentar' : review.comment,
                style: TextStyle(
                  color: soft,
                  fontStyle: review.comment.isEmpty
                      ? FontStyle.italic
                      : FontStyle.normal,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The reviews block on a talent's profile, as a user sees it: the summary
/// and the latest reviews, all anonymous.
class TalentReviewsCard extends StatelessWidget {
  const TalentReviewsCard({
    super.key,
    required this.reviews,
    required this.isLoading,
  });

  final ReceivedReviews reviews;
  final bool isLoading;

  static const int _preview = 2;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                'Ulasan',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                ),
              ),
              const SizedBox(width: 8),
              _Stars(rating: reviews.averageRating),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  reviews.reviewCount == 0
                      ? 'Belum ada ulasan'
                      : '${reviews.averageLabel} (${reviews.reviewCount} ulasan)',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white70, fontSize: 13),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (isLoading && reviews.reviewCount == 0)
            const Center(
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white70,
                ),
              ),
            )
          else if (reviews.reviewCount == 0)
            const Text(
              'Talent ini belum punya ulasan. Ulasan muncul setelah user '
              'menyelesaikan chat, telepon, video call atau meet.',
              style: TextStyle(color: Colors.white70, height: 1.4),
            )
          else ...[
            for (final review in reviews.reviews.take(_preview)) ...[
              _ReviewTile(review: review, onDark: true),
              const SizedBox(height: 12),
            ],
            InkWell(
              onTap: () => showTalentReviewsSheet(context, reviews),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(
                  reviews.reviewCount > _preview
                      ? 'Lihat semua ${reviews.reviewCount} ulasan'
                      : 'Lihat ringkasan ulasan',
                  style: const TextStyle(
                    color: _gold,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// All reviews with the star breakdown.
Future<void> showTalentReviewsSheet(
  BuildContext context,
  ReceivedReviews reviews,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (context) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      maxChildSize: 0.95,
      builder: (context, controller) => ListView(
        controller: controller,
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: const Color(0xFFE0D8CF),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Text(
                reviews.averageLabel,
                style: const TextStyle(
                  fontSize: 40,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF1F1A17),
                ),
              ),
              const SizedBox(width: 14),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _Stars(rating: reviews.averageRating, size: 20),
                  const SizedBox(height: 4),
                  Text(
                    '${reviews.reviewCount} ulasan · nama pengulas disembunyikan',
                    style: const TextStyle(color: Color(0xFF6B5E55)),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),
          for (var stars = 5; stars >= 1; stars--)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  SizedBox(
                    width: 22,
                    child: Text(
                      '$stars',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  const Icon(Icons.star_rounded, size: 14, color: _gold),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: reviews.reviewCount == 0
                            ? 0
                            : (reviews.breakdown[stars] ?? 0) /
                                  reviews.reviewCount,
                        minHeight: 8,
                        backgroundColor: const Color(0xFFF1ECE5),
                        color: _gold,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 28,
                    child: Text(
                      '${reviews.breakdown[stars] ?? 0}',
                      textAlign: TextAlign.end,
                      style: const TextStyle(color: Color(0xFF6B5E55)),
                    ),
                  ),
                ],
              ),
            ),
          const Divider(height: 32),
          for (final review in reviews.reviews) ...[
            _ReviewTile(review: review, onDark: false),
            const SizedBox(height: 16),
          ],
        ],
      ),
    ),
  );
}
