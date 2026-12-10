import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../../core/services/review_service.dart';
import '../../core/l10n/app_language.dart';
import 'skeleton.dart';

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
                    tr('Anonymous', 'Anonim'),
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
                review.comment.isEmpty
                    ? tr('No comment', 'Tanpa komentar')
                    : review.comment,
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
/// and the 4 newest reviews, all anonymous. The rest are one tap away.
class TalentReviewsCard extends StatelessWidget {
  const TalentReviewsCard({
    super.key,
    required this.reviews,
    required this.isLoading,
  });

  final ReceivedReviews reviews;
  final bool isLoading;

  static const int preview = 4;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFF1E1A17).withValues(alpha: 0.62),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    tr('Reviews', 'Ulasan'),
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                    ),
                  ),
                  const Spacer(),
                  if (reviews.reviewCount > 0) ...[
                    const Icon(Icons.star_rounded, size: 18, color: _gold),
                    const SizedBox(width: 4),
                    Text(
                      reviews.averageLabel,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      tr(
                        '(${reviews.reviewCount})',
                        '(${reviews.reviewCount})',
                      ),
                      style: const TextStyle(
                        color: Color(0xFFCFC6BD),
                        fontSize: 13,
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 14),
              if (isLoading && reviews.reviewCount == 0)
                const SkeletonLines(lines: 3, dark: true)
              else if (reviews.reviewCount == 0)
                Text(
                  tr(
                    'This talent has no reviews yet. Reviews appear after a user finishes a chat, call, video call or meetup.',
                    'Talent ini belum punya ulasan. Ulasan muncul setelah pengguna '
                        'menyelesaikan obrolan, telepon, panggilan video atau pertemuan.',
                  ),
                  style: const TextStyle(color: Color(0xFFEDE6DE), height: 1.4),
                )
              else ...[
                for (final (index, review)
                    in reviews.reviews.take(preview).indexed) ...[
                  if (index > 0)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Divider(height: 1, color: Color(0x26FFFFFF)),
                    ),
                  _ReviewTile(review: review, onDark: true),
                ],
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => TalentReviewsScreen(reviews: reviews),
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Color(0x66FFFFFF)),
                      minimumSize: const Size.fromHeight(44),
                      shape: const StadiumBorder(),
                    ),
                    child: Text(
                      tr(
                        'See all ${reviews.reviewCount} reviews',
                        'Lihat semua ${reviews.reviewCount} ulasan',
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// All reviews of a talent: the star breakdown and every review, filterable
/// by stars.
class TalentReviewsScreen extends StatefulWidget {
  const TalentReviewsScreen({super.key, required this.reviews});

  final ReceivedReviews reviews;

  @override
  State<TalentReviewsScreen> createState() => _TalentReviewsScreenState();
}

class _TalentReviewsScreenState extends State<TalentReviewsScreen> {
  /// Stars to show, or null for all.
  int? _stars;

  @override
  Widget build(BuildContext context) {
    final reviews = widget.reviews;
    final shown = _stars == null
        ? reviews.reviews
        : reviews.reviews.where((review) => review.rating == _stars).toList();
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: Text(tr('All reviews', 'Semua Ulasan')),
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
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
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _Stars(rating: reviews.averageRating, size: 20),
                    const SizedBox(height: 4),
                    Text(
                      tr(
                        '${reviews.reviewCount} reviews · reviewer names hidden',
                        '${reviews.reviewCount} ulasan · nama pengulas disembunyikan',
                      ),
                      style: const TextStyle(color: Color(0xFF6B5E55)),
                    ),
                  ],
                ),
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
          const SizedBox(height: 16),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _filterChip(null, tr('All', 'Semua')),
                for (var stars = 5; stars >= 1; stars--)
                  _filterChip(stars, '$stars ★'),
              ],
            ),
          ),
          const Divider(height: 28),
          if (shown.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 24),
              child: Center(
                child: Text(
                  tr(
                    'No reviews with these stars.',
                    'Belum ada ulasan dengan bintang ini.',
                  ),
                  style: const TextStyle(color: Color(0xFF8D8781)),
                ),
              ),
            ),
          for (final review in shown) ...[
            _ReviewTile(review: review, onDark: false),
            const SizedBox(height: 16),
          ],
        ],
      ),
    );
  }

  Widget _filterChip(int? stars, String label) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: ChoiceChip(
      label: Text(label),
      selected: _stars == stars,
      onSelected: (_) => setState(() => _stars = stars),
      selectedColor: const Color(0xFFFFF0D2),
      side: const BorderSide(color: Color(0xFFE9DFD3)),
      showCheckmark: false,
    ),
  );
}
