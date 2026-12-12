import 'api_client.dart';

/// Coins a talent received on one WIB day.
class DailyEarning {
  const DailyEarning(this.date, this.coins);

  final DateTime date;
  final int coins;
}

/// One condition of a tier, written by the server: new kinds of conditions
/// show up here without an app update.
class TierCondition {
  const TierCondition({
    required this.key,
    required this.label,
    required this.current,
    required this.target,
    required this.unit,
    required this.met,
  });

  final String key;
  final String label;
  final num current;
  final num target;
  final String unit;
  final bool met;

  static TierCondition? tryParse(Object? json) {
    if (json is! Map) {
      return null;
    }
    final label = json['label']?.toString() ?? '';
    if (label.isEmpty) {
      return null;
    }
    return TierCondition(
      key: json['key']?.toString() ?? '',
      label: label,
      current: (json['current'] as num?) ?? 0,
      target: (json['target'] as num?) ?? 0,
      unit: json['unit']?.toString() ?? '',
      met: json['met'] == true,
    );
  }
}

/// What a talent needs for one tier. [matchAll]: every condition, otherwise
/// any one is enough. Not [decided] yet: no conditions.
class TierRequirement {
  const TierRequirement({
    required this.level,
    required this.decided,
    required this.reached,
    required this.met,
    this.memberDays,
    this.coinsLast30Days,
    this.conditions = const [],
    this.matchAll = false,
    this.note,
  });

  /// From the server. Empty from an older server: use the two fields above.
  final List<TierCondition> conditions;
  final bool matchAll;
  final String? note;

  final String level;
  final bool decided;

  /// The talent is already at this tier or above.
  final bool reached;
  final bool met;
  final int? memberDays;
  final int? coinsLast30Days;

  factory TierRequirement.fromJson(Map<String, dynamic> json) =>
      TierRequirement(
        level: json['level']?.toString() ?? '',
        decided: json['decided'] == true,
        reached: json['reached'] == true,
        met: json['met'] == true,
        memberDays: (json['member_days'] as num?)?.toInt(),
        coinsLast30Days: (json['coins_last_30_days'] as num?)?.toInt(),
        conditions: [
          for (final item in (json['conditions'] as List? ?? const []))
            ?TierCondition.tryParse(item),
        ],
        matchAll: json['match'] == 'all',
        note: switch (json['note']?.toString().trim()) {
          final String text when text.isNotEmpty => text,
          _ => null,
        },
      );
}

/// Whose coins they are: the talent's own, and what went to its agency.
class TalentCoins {
  const TalentCoins({
    this.personalBalance = 0,
    this.pendingWithdraw = 0,
    this.personalLast30Days = 0,
    this.agencyLast30Days = 0,
    this.agencyName,
  });

  /// The talent's own coins, theirs to withdraw.
  final int personalBalance;
  final int pendingWithdraw;
  final int personalLast30Days;

  /// Earned in the last 30 days but paid to the agency.
  final int agencyLast30Days;

  /// Null: a personal talent.
  final String? agencyName;

  bool get inAgency => agencyName != null;

  factory TalentCoins.fromJson(Object? json) {
    if (json is! Map) {
      return const TalentCoins();
    }
    final agency = json['agency'];
    final name = agency is Map ? agency['agency_name']?.toString() : null;
    int number(Object? value) => (value as num?)?.toInt() ?? 0;
    return TalentCoins(
      personalBalance: number(json['personal_balance']),
      pendingWithdraw: number(json['pending_withdraw']),
      personalLast30Days: number(json['personal_last_30_days']),
      agencyLast30Days: number(json['agency_last_30_days']),
      agencyName: name == null || name.trim().isEmpty ? null : name,
    );
  }
}

/// All-time numbers for the talent's own profile.
class TalentLifetimeStats {
  const TalentLifetimeStats({
    this.totalEarnings = 0,
    this.totalHours = 0,
    this.totalChats = 0,
    this.totalCalls = 0,
    this.totalVideoCalls = 0,
    this.totalMeetups = 0,
    this.timesBooked = 0,
  });

  /// Coins received from users, ever.
  final int totalEarnings;

  /// Hours of paid sessions and meetups.
  final double totalHours;

  /// Finished chats the talent answered (the free meetup chat excluded).
  final int totalChats;

  /// Finished calls and video calls the talent answered.
  final int totalCalls;
  final int totalVideoCalls;

  /// Completed meetups.
  final int totalMeetups;

  /// Every finished order: chats, calls, video calls and meetups.
  final int timesBooked;

  factory TalentLifetimeStats.fromJson(Object? json) {
    if (json is! Map) {
      return const TalentLifetimeStats();
    }
    return TalentLifetimeStats(
      totalEarnings: (json['total_earnings'] as num?)?.toInt() ?? 0,
      totalHours: (json['total_hours'] as num?)?.toDouble() ?? 0,
      totalChats: (json['total_chats'] as num?)?.toInt() ?? 0,
      totalCalls: (json['total_calls'] as num?)?.toInt() ?? 0,
      totalVideoCalls: (json['total_video_calls'] as num?)?.toInt() ?? 0,
      totalMeetups: (json['total_meetups'] as num?)?.toInt() ?? 0,
      timesBooked: (json['times_booked'] as num?)?.toInt() ?? 0,
    );
  }
}

class TalentAnalytics {
  const TalentAnalytics({
    this.coins = const TalentCoins(),
    this.lifetime = const TalentLifetimeStats(),
    required this.week,
    required this.month,
    required this.currentLevel,
    required this.memberDays,
    required this.coinsLast30Days,
    required this.requirements,
    this.keep,
    this.rating = 0,
    this.reviewCount = 0,
  });

  /// Average review score and how many reviews it is from.
  final double rating;
  final int reviewCount;

  /// The conditions of [level], or null for the lowest tier.
  TierRequirement? requirementFor(String level) {
    final wanted = level.trim().toLowerCase();
    for (final requirement in requirements) {
      if (requirement.level.toLowerCase() == wanted) {
        return requirement;
      }
    }
    return null;
  }

  /// What it takes to stay in the current tier. Null: it never drops.
  final TierCondition? keep;

  /// The last 7 and 30 days, oldest first; today is last.
  final List<DailyEarning> week;
  final List<DailyEarning> month;
  final String currentLevel;
  final int memberDays;
  final int coinsLast30Days;
  final List<TierRequirement> requirements;
  final TalentCoins coins;
  final TalentLifetimeStats lifetime;

  int get weekTotal => week.fold(0, (sum, day) => sum + day.coins);
  int get monthTotal => month.fold(0, (sum, day) => sum + day.coins);

  factory TalentAnalytics.fromJson(Map<String, dynamic> json) {
    final earnings = json['earnings'] is Map<String, dynamic>
        ? json['earnings'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final tier = json['tier'] is Map<String, dynamic>
        ? json['tier'] as Map<String, dynamic>
        : const <String, dynamic>{};
    List<DailyEarning> days(Object? list) => [
      for (final item in (list as List? ?? const []))
        if (item is Map && DateTime.tryParse('${item['date']}') != null)
          DailyEarning(
            DateTime.parse('${item['date']}'),
            (item['coins'] as num?)?.toInt() ?? 0,
          ),
    ];
    return TalentAnalytics(
      coins: TalentCoins.fromJson(json['coins']),
      lifetime: TalentLifetimeStats.fromJson(json['lifetime']),
      week: days(earnings['week']),
      month: days(earnings['month']),
      currentLevel: tier['current_level']?.toString() ?? 'bronze',
      memberDays: (tier['member_days'] as num?)?.toInt() ?? 0,
      coinsLast30Days: (tier['coins_last_30_days'] as num?)?.toInt() ?? 0,
      requirements: [
        for (final item in (tier['requirements'] as List? ?? const []))
          if (item is Map<String, dynamic>) TierRequirement.fromJson(item),
      ],
      keep: TierCondition.tryParse(tier['keep']),
      rating: (tier['rating'] as num?)?.toDouble() ?? 0,
      reviewCount: (tier['review_count'] as num?)?.toInt() ?? 0,
    );
  }
}

class TalentAnalyticsService {
  TalentAnalyticsService._();

  static Future<TalentAnalytics> load() async {
    final decoded = await ApiClient.getJson('/wallets/talent/analytics');
    final data = decoded is Map<String, dynamic> ? decoded['data'] : null;
    if (data is! Map<String, dynamic>) {
      throw const FormatException('Analytics tidak terbaca');
    }
    return TalentAnalytics.fromJson(data);
  }
}
