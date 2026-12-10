// Flutter translation of cocoa/src/app/pages/TalentHome.tsx
//
// Semua komponen input/filter/list harus terhubung ke backend.
// Gunakan Provider/Bloc untuk state management dan koneksi API.
//
// Contoh endpoint:
// - GET /talent/home
//
// Komponen reusable dibuat di folder components terpisah.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../shared/logout_flow.dart';

import '../../core/auth/auth_session.dart';
import '../../core/services/auth_service.dart';
import '../../core/services/talent_analytics_service.dart';
import '../../core/services/talent_availability_service.dart';
import '../../core/services/talent_profile_service.dart';
import '../../shared/demo_schedule_store.dart';
import 'talent_analytics_widgets.dart';
import 'talent_ui_shared.dart';
import '../shared/background_permissions_sheet.dart';
import '../shared/decline_reason_dialog.dart';
import '../../core/l10n/app_language.dart';
import '../shared/skeleton.dart';

class TalentHomeScreen extends StatefulWidget {
  const TalentHomeScreen({Key? key, this.showBottomNav = true})
    : super(key: key);

  final bool showBottomNav;

  @override
  State<TalentHomeScreen> createState() => _TalentHomeScreenState();
}

class _TalentHomeScreenState extends State<TalentHomeScreen> {
  // TODO: Ambil data talent home dari backend
  // Gunakan Provider/Bloc untuk fetch data

  bool isOnline = true;
  double currentRating = 0;
  int todayEarnings = 0;
  int weeklyEarnings = 0;
  int monthlyEarnings = 0;
  bool showTierDetails = false;
  String _backendLevel = '';
  String _stageName = 'Talent';

  /// Empty until the profile has a photo.
  String _talentAvatarUrl = '';
  bool _isUpdatingOnlineStatus = false;

  @override
  void initState() {
    super.initState();
    // Once: ask what the phone must allow so calls and messages
    // arrive while the app is closed.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        offerBackgroundPermissionsOnce(context, receivesCalls: true);
      }
    });
    final cachedProfile = TalentProfileService.peekCachedMyProfile();
    if (cachedProfile != null) {
      _applyProfile(cachedProfile);
    }
    _loadTalentProfile();
    _loadBookings();
  }

  Future<void> _loadBookings() async {
    try {
      await demoScheduleStore.refresh();
    } catch (_) {
      // Keep showing the last known bookings.
    }
  }

  void _applyProfile(TalentProfileData profile) {
    if (profile.avatarUrl.isNotEmpty) {
      _talentAvatarUrl = profile.avatarUrl;
    }
    isOnline = profile.isOnline;
    if (profile.stageName.isNotEmpty) {
      _stageName = profile.stageName;
    }
    _backendLevel = profile.level;
    currentRating = profile.averageRating;
    todayEarnings = profile.todayCoinEarning;
    weeklyEarnings = profile.thisWeekCoinEarning;
    monthlyEarnings = profile.monthToDateCoinEarning;
  }

  Future<void> _loadTalentProfile({bool forceRefresh = false}) async {
    try {
      final profile = await TalentProfileService.getMyProfile(
        forceRefresh: forceRefresh,
      );
      if (!mounted) {
        return;
      }

      setState(() {
        _applyProfile(profile);
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
    }
  }

  Future<void> _setOnlineStatus(bool value) async {
    if (_isUpdatingOnlineStatus) {
      return;
    }

    final previousValue = isOnline;
    setState(() {
      isOnline = value;
      _isUpdatingOnlineStatus = true;
    });

    try {
      await TalentProfileService.updateOnlineStatus(value);
    } on AuthServiceException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        isOnline = previousValue;
        _isUpdatingOnlineStatus = false;
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
      return;
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        isOnline = previousValue;
        _isUpdatingOnlineStatus = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Failed to change online status. Please try again.',
              'Gagal mengubah status daring. Coba lagi.',
            ),
          ),
        ),
      );
      return;
    }

    if (!mounted) {
      return;
    }

    setState(() {
      _isUpdatingOnlineStatus = false;
    });
  }

  Future<void> _refreshHomeData() async {
    await _loadBookings();
    try {
      final profile = await TalentProfileService.refreshRelatedData();
      if (!mounted) {
        return;
      }

      setState(() {
        _applyProfile(profile);
      });
    } catch (_) {
      await _loadTalentProfile(forceRefresh: true);
    }
  }

  // Tier config mirip React
  final List<Map<String, dynamic>> tiers = [
    {
      'name': 'Bronze',
      'minCoins': 0,
      'maxCoins': 4999,
      'minRating': null,
      'color': Colors.amber,
      'bgGradient': [Color(0xFFF59E42), Color(0xFFB45309)],
      'badge': '🥉',
    },
    {
      'name': 'Silver',
      'minCoins': 5000,
      'maxCoins': 9999,
      'minRating': null,
      'color': Colors.grey,
      'bgGradient': [Color(0xFFD1D5DB), Color(0xFF6B7280)],
      'badge': '🥈',
    },
    {
      'name': 'Gold',
      'minCoins': 10000,
      'maxCoins': 19999,
      'minRating': null,
      'color': Colors.yellow,
      'bgGradient': [Color(0xFFFDE68A), Color(0xFFD97706)],
      'badge': '🥇',
    },
    {
      'name': 'Platinum',
      'minCoins': 20000,
      'maxCoins': 34999,
      'minRating': 4.7,
      'color': Colors.cyan,
      'bgGradient': [Color(0xFF67E8F9), Color(0xFF0891B2)],
      'badge': '💎',
    },
    {
      'name': 'Diamond',
      'minCoins': 35000,
      'maxCoins': null,
      'minRating': 4.7,
      'color': Colors.purple,
      'bgGradient': [Color(0xFFA78BFA), Color(0xFF6366F1)],
      'badge': '👑',
    },
  ];

  Map<String, dynamic> getCurrentTier() {
    final backendTier = _findTierByLevel(_backendLevel);
    if (backendTier != null) {
      return backendTier;
    }

    Map<String, dynamic> eligibleTier = tiers[0];
    for (final tier in tiers) {
      final meetsCoins =
          monthlyEarnings >= tier['minCoins'] &&
          (tier['maxCoins'] == null || monthlyEarnings <= tier['maxCoins']);
      if (meetsCoins) {
        if (tier['minRating'] != null) {
          if (currentRating >= tier['minRating']) {
            eligibleTier = tier;
          } else {
            final goldTier = tiers[2];
            if (monthlyEarnings >= goldTier['minCoins'])
              eligibleTier = goldTier;
            break;
          }
        } else {
          eligibleTier = tier;
        }
      }
    }
    return eligibleTier;
  }

  Map<String, dynamic>? _findTierByLevel(String level) {
    final normalized = level.trim().toLowerCase();
    if (normalized.isEmpty) {
      return null;
    }

    final aliases = <String, String>{'basic': 'bronze', 'vip': 'diamond'};
    final resolved = aliases[normalized] ?? normalized;

    for (final tier in tiers) {
      final tierName = (tier['name'] as String).trim().toLowerCase();
      if (tierName == resolved) {
        return tier;
      }
    }

    return null;
  }

  Map<String, dynamic>? getNextTier(Map<String, dynamic> currentTier) {
    final idx = tiers.indexOf(currentTier);
    if (idx == tiers.length - 1) return null;
    return tiers[idx + 1];
  }

  double getProgress(
    Map<String, dynamic> currentTier,
    Map<String, dynamic>? nextTier,
  ) {
    if (nextTier == null) return 100;
    final currentMin = currentTier['minCoins'];
    final nextMin = nextTier['minCoins'];
    final range = nextMin - currentMin;
    final progress = ((monthlyEarnings - currentMin) / range) * 100;
    return progress.clamp(0, 100);
  }

  String _formatCoinAmount(int amount) {
    final digits = amount.abs().toString();
    final buffer = StringBuffer();

    for (var index = 0; index < digits.length; index++) {
      final reverseIndex = digits.length - index;
      buffer.write(digits[index]);
      if (reverseIndex > 1 && reverseIndex % 3 == 1) {
        buffer.write(',');
      }
    }

    final formatted = buffer.toString();
    return amount < 0 ? '-$formatted' : formatted;
  }

  String? _tierAssetPath(String label) {
    switch (label.toLowerCase()) {
      case 'bronze':
      case 'basic':
        return 'lib/tier/bronze.PNG';
      case 'silver':
        return 'lib/tier/silver.PNG';
      case 'gold':
        return 'lib/tier/gold.PNG';
      case 'platinum':
        return 'lib/tier/platinum.PNG';
      case 'diamond':
      case 'vip':
        return 'lib/tier/diamond.PNG';
      default:
        return null;
    }
  }

  Widget _buildTierAssetBadge(String label, {double size = 28}) {
    final assetPath = _tierAssetPath(label);
    if (assetPath == null) {
      return const SizedBox.shrink();
    }

    return SizedBox(
      width: size,
      height: size,
      child: Image.asset(
        assetPath,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
      ),
    );
  }

  Future<void> _openScheduleSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => const _TalentScheduleSheet(),
    );
  }

  Future<void> _openAvailabilitySheet() async {
    final talentAccountId = AuthSession.instance.accountId;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _TalentAvailabilitySheet(
        hostName: _stageName,
        talentAccountId: talentAccountId,
      ),
    );
  }

  Future<void> _openAnalyticsSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => const _TalentAnalyticsSheet(),
    );
  }

  Future<void> _openAchievementsSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _TalentAchievementsSheet(
        tiers: tiers,
        currentTier: getCurrentTier(),
        nextTier: getNextTier(getCurrentTier()),
        progress: getProgress(getCurrentTier(), getNextTier(getCurrentTier())),
        currentRating: currentRating,
        monthlyEarnings: monthlyEarnings,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final currentTier = getCurrentTier();
    final nextTier = getNextTier(currentTier);
    final progress = getProgress(currentTier, nextTier);
    final headerTopPadding = MediaQuery.paddingOf(context).top + 20;

    return ValueListenableBuilder<List<DemoMeetRequest>>(
      valueListenable: demoScheduleStore,
      builder: (context, meetRequests, _) {
        final pendingRequests = meetRequests
            .where((request) => request.status == DemoMeetRequestStatus.pending)
            .toList();

        return Scaffold(
          backgroundColor: const Color(0xFFFFF8E1),
          bottomNavigationBar: widget.showBottomNav
              ? const TalentBottomNav(currentRoute: '/talent-home')
              : null,
          body: Stack(
            children: [
              SkeletonRefresh(
                skeleton: const SkeletonPage(),
                background: talentBg,
                onRefresh: _refreshHomeData,
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: [
                      // Header gradient, avatar, tier badge, online toggle
                      Container(
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            colors: [Color(0xFFB45309), Color(0xFFF59E42)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.vertical(
                            bottom: Radius.circular(32),
                          ),
                        ),
                        padding: EdgeInsets.fromLTRB(
                          24,
                          headerTopPadding,
                          24,
                          24,
                        ),
                        child: Column(
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.center,
                                    children: [
                                      Stack(
                                        children: [
                                          CircleAvatar(
                                            radius: 28,
                                            backgroundImage:
                                                _talentAvatarUrl.isEmpty
                                                ? null
                                                : NetworkImage(
                                                    _talentAvatarUrl,
                                                  ),
                                            child: _talentAvatarUrl.isEmpty
                                                ? const Icon(
                                                    Icons.person_rounded,
                                                  )
                                                : null,
                                          ),
                                          Positioned(
                                            bottom: 0,
                                            right: 0,
                                            child: Container(
                                              padding: const EdgeInsets.all(2),
                                              decoration: BoxDecoration(
                                                color: Colors.white,
                                                shape: BoxShape.circle,
                                              ),
                                              child: const Icon(
                                                Icons.flag,
                                                size: 16,
                                                color: Colors.orange,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Wrap(
                                              spacing: 8,
                                              runSpacing: 8,
                                              crossAxisAlignment:
                                                  WrapCrossAlignment.center,
                                              children: [
                                                Text(
                                                  tr(
                                                    'Welcome Back!',
                                                    'Selamat Datang Kembali!',
                                                  ),
                                                  style: const TextStyle(
                                                    fontSize: 18,
                                                    fontWeight: FontWeight.bold,
                                                    color: Colors.white,
                                                  ),
                                                ),
                                                Container(
                                                  decoration: BoxDecoration(
                                                    gradient: LinearGradient(
                                                      colors: List<Color>.from(
                                                        currentTier['bgGradient'],
                                                      ),
                                                    ),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          16,
                                                        ),
                                                    border: Border.all(
                                                      color: Colors.white30,
                                                    ),
                                                  ),
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 10,
                                                        vertical: 2,
                                                      ),
                                                  child: Row(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      _buildTierAssetBadge(
                                                        currentTier['name'],
                                                        size: 30,
                                                      ),
                                                      const SizedBox(width: 4),
                                                      Text(
                                                        currentTier['name'],
                                                        style: const TextStyle(
                                                          fontSize: 12,
                                                          fontWeight:
                                                              FontWeight.bold,
                                                          color: Colors.white,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 6),
                                            Text(
                                              _stageName,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                color: Color(0xFFFFF7D6),
                                                fontSize: 14,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Stack(
                                  children: [
                                    IconButton(
                                      icon: const Icon(
                                        Icons.notifications,
                                        color: Colors.white,
                                      ),
                                      onPressed: () {
                                        navigateToTalentTab(
                                          context,
                                          '/talent-messages',
                                        );
                                      },
                                    ),
                                    if (pendingRequests.isNotEmpty)
                                      Positioned(
                                        right: 8,
                                        top: 8,
                                        child: Container(
                                          width: 18,
                                          height: 18,
                                          decoration: const BoxDecoration(
                                            color: Colors.red,
                                            shape: BoxShape.circle,
                                          ),
                                          child: Center(
                                            child: Text(
                                              '${pendingRequests.length}',
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 10,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            Container(
                              decoration: BoxDecoration(
                                color: Colors.white.withOpacity(0.2),
                                borderRadius: BorderRadius.circular(24),
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 10,
                              ),
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        width: 10,
                                        height: 10,
                                        decoration: BoxDecoration(
                                          color: isOnline
                                              ? Colors.green
                                              : Colors.grey,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        isOnline
                                            ? tr(
                                                "You're Online",
                                                'Kamu Sedang Daring',
                                              )
                                            : tr(
                                                "You're Offline",
                                                'Kamu Sedang Luring',
                                              ),
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ],
                                  ),
                                  Switch(
                                    value: isOnline,
                                    onChanged: _isUpdatingOnlineStatus
                                        ? null
                                        : (val) => _setOnlineStatus(val),
                                    activeColor: Colors.green,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),

                      // Tier status card
                      Padding(
                        padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(Icons.emoji_events, color: Colors.amber),
                                SizedBox(width: 8),
                                Text(
                                  tr('Your Tier Status', 'Status Tingkat Kamu'),
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Container(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: List<Color>.from(
                                    currentTier['bgGradient'],
                                  ),
                                ),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              padding: const EdgeInsets.all(20),
                              child: Column(
                                children: [
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Row(
                                        children: [
                                          _buildTierAssetBadge(
                                            currentTier['name'],
                                            size: 62,
                                          ),
                                          const SizedBox(width: 10),
                                          Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                tr(
                                                  'Current Tier',
                                                  'Tingkat Saat Ini',
                                                ),
                                                style: TextStyle(
                                                  color: Colors.white70,
                                                  fontSize: 12,
                                                ),
                                              ),
                                              Text(
                                                currentTier['name'],
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 20,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                      IconButton(
                                        icon: Icon(
                                          showTierDetails
                                              ? Icons.keyboard_arrow_down
                                              : Icons.chevron_right,
                                          color: Colors.white,
                                        ),
                                        onPressed: () {
                                          setState(
                                            () => showTierDetails =
                                                !showTierDetails,
                                          );
                                        },
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 16),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Container(
                                          decoration: BoxDecoration(
                                            color: Colors.white.withOpacity(
                                              0.2,
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              12,
                                            ),
                                          ),
                                          padding: const EdgeInsets.all(12),
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                tr('This Month', 'Bulan Ini'),
                                                style: TextStyle(
                                                  color: Colors.white70,
                                                  fontSize: 12,
                                                ),
                                              ),
                                              Text(
                                                '🪙 ${monthlyEarnings.toString()}',
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 16,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Container(
                                          decoration: BoxDecoration(
                                            color: Colors.white.withOpacity(
                                              0.2,
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              12,
                                            ),
                                          ),
                                          padding: const EdgeInsets.all(12),
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                tr('Rating', 'Penilaian'),
                                                style: TextStyle(
                                                  color: Colors.white70,
                                                  fontSize: 12,
                                                ),
                                              ),
                                              Text(
                                                '⭐ $currentRating',
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 16,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (nextTier != null) ...[
                                    const SizedBox(height: 16),
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text(
                                          tr(
                                            'Progress to ${nextTier['name']}',
                                            'Progres ke ${nextTier['name']}',
                                          ),
                                          style: const TextStyle(
                                            color: Colors.white70,
                                            fontSize: 12,
                                          ),
                                        ),
                                        Text(
                                          '${progress.toStringAsFixed(0)}%',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(8),
                                      child: LinearProgressIndicator(
                                        value: progress / 100,
                                        minHeight: 8,
                                        backgroundColor: Colors.white30,
                                        valueColor:
                                            AlwaysStoppedAnimation<Color>(
                                              Colors.white,
                                            ),
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text(
                                          '🪙 $monthlyEarnings',
                                          style: const TextStyle(
                                            color: Colors.white70,
                                            fontSize: 12,
                                          ),
                                        ),
                                        Text(
                                          '🪙 ${nextTier['minCoins']}',
                                          style: const TextStyle(
                                            color: Colors.white70,
                                            fontSize: 12,
                                          ),
                                        ),
                                      ],
                                    ),
                                    if (nextTier['minRating'] != null &&
                                        currentRating < nextTier['minRating'])
                                      Container(
                                        margin: const EdgeInsets.only(top: 8),
                                        padding: const EdgeInsets.all(8),
                                        decoration: BoxDecoration(
                                          color: Colors.red.withOpacity(0.3),
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                        ),
                                        child: Text(
                                          tr(
                                            '⚠️ You need a minimum rating of ${nextTier['minRating']} to unlock ${nextTier['name']} tier. Current rating: $currentRating',
                                            '⚠️ Kamu butuh penilaian minimal ${nextTier['minRating']} untuk membuka tingkat ${nextTier['name']}. Penilaian sekarang: $currentRating',
                                          ),
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 12,
                                          ),
                                        ),
                                      ),
                                  ] else ...[
                                    const SizedBox(height: 16),
                                    Container(
                                      padding: const EdgeInsets.all(12),
                                      decoration: BoxDecoration(
                                        color: Colors.white.withOpacity(0.2),
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Center(
                                        child: Text(
                                          tr(
                                            '🎉 Congratulations! You\'ve reached the highest tier!',
                                            '🎉 Selamat! Kamu sudah di tingkat tertinggi!',
                                          ),
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 13,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            if (showTierDetails)
                              Container(
                                margin: const EdgeInsets.only(top: 16),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(16),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black12,
                                      blurRadius: 8,
                                    ),
                                  ],
                                ),
                                child: Column(
                                  children: tiers.map((tier) {
                                    final isCurrent =
                                        tier['name'] == currentTier['name'];
                                    return Container(
                                      padding: const EdgeInsets.all(12),
                                      decoration: BoxDecoration(
                                        color: isCurrent
                                            ? Colors.amber[50]
                                            : Colors.transparent,
                                        border: isCurrent
                                            ? Border(
                                                left: BorderSide(
                                                  color: Colors.amber,
                                                  width: 4,
                                                ),
                                              )
                                            : null,
                                      ),
                                      child: Row(
                                        children: [
                                          _buildTierAssetBadge(
                                            tier['name'],
                                            size: 44,
                                          ),
                                          const SizedBox(width: 10),
                                          Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                children: [
                                                  Text(
                                                    tier['name'],
                                                    style: TextStyle(
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      color: tier['color'],
                                                    ),
                                                  ),
                                                  if (isCurrent)
                                                    Container(
                                                      margin:
                                                          const EdgeInsets.only(
                                                            left: 8,
                                                          ),
                                                      padding:
                                                          const EdgeInsets.symmetric(
                                                            horizontal: 6,
                                                            vertical: 2,
                                                          ),
                                                      decoration: BoxDecoration(
                                                        color: Colors.amber,
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                              8,
                                                            ),
                                                      ),
                                                      child: Text(
                                                        tr(
                                                          'CURRENT',
                                                          'SAAT INI',
                                                        ),
                                                        style: TextStyle(
                                                          color: Colors.white,
                                                          fontSize: 10,
                                                        ),
                                                      ),
                                                    ),
                                                ],
                                              ),
                                              Text(
                                                tr(
                                                  '💰 Earn: 🪙 ${tier['minCoins']}${tier['maxCoins'] != null ? ' - ${tier['maxCoins']}' : '+'} / month',
                                                  '💰 Dapat: 🪙 ${tier['minCoins']}${tier['maxCoins'] != null ? ' - ${tier['maxCoins']}' : '+'} / bulan',
                                                ),
                                                style: const TextStyle(
                                                  fontSize: 12,
                                                  color: Colors.black54,
                                                ),
                                              ),
                                              if (tier['minRating'] != null)
                                                Text(
                                                  tr(
                                                    '⭐ Rating: Minimum ${tier['minRating']}',
                                                    '⭐ Penilaian: Minimal ${tier['minRating']}',
                                                  ),
                                                  style: const TextStyle(
                                                    fontSize: 12,
                                                    color: Colors.black54,
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    );
                                  }).toList(),
                                ),
                              ),
                          ],
                        ),
                      ),

                      // Statistik, quick actions, earnings, recent chats, schedule, logout
                      Padding(
                        padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
                        child: Row(
                          children: [
                            Expanded(
                              child: Container(
                                decoration: BoxDecoration(
                                  color: Colors.green[50],
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                padding: const EdgeInsets.all(16),
                                child: Column(
                                  children: [
                                    Icon(
                                      Icons.monetization_on,
                                      color: Colors.green,
                                    ),
                                    SizedBox(height: 8),
                                    Text(
                                      tr(
                                        "Today's Earnings",
                                        'Pendapatan Hari Ini',
                                      ),
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: Colors.black54,
                                      ),
                                    ),
                                    Text(
                                      '🪙 ${_formatCoinAmount(todayEarnings)}',
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 18,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Container(
                                decoration: BoxDecoration(
                                  color: Colors.blue[50],
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                padding: const EdgeInsets.all(16),
                                child: Column(
                                  children: [
                                    Icon(Icons.chat, color: Colors.blue),
                                    SizedBox(height: 8),
                                    Text(
                                      tr('Active Chats', 'Obrolan Aktif'),
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: Colors.black54,
                                      ),
                                    ),
                                    Text(
                                      '12',
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 18,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                      // Quick Actions
                      Padding(
                        padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              tr('Quick Actions', 'Aksi Cepat'),
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                _quickActionButton(
                                  Icons.calendar_today,
                                  tr('Schedule', 'Jadwal'),
                                  Colors.blue[100]!,
                                  Colors.blue,
                                  _openScheduleSheet,
                                ),
                                _quickActionButton(
                                  Icons.trending_up,
                                  tr('Analytics', 'Analitik'),
                                  Colors.purple[100]!,
                                  Colors.purple,
                                  _openAnalyticsSheet,
                                ),
                                _quickActionButton(
                                  Icons.emoji_events,
                                  tr('Achievements', 'Pencapaian'),
                                  Colors.amber[100]!,
                                  Colors.amber,
                                  _openAchievementsSheet,
                                ),
                                _quickActionButton(
                                  Icons.calendar_month,
                                  tr('Availability', 'Ketersediaan'),
                                  Colors.green[100]!,
                                  Colors.green,
                                  _openAvailabilitySheet,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),

                      // Earnings This Week
                      Padding(
                        padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
                        child: Container(
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFF22C55E), Color(0xFF059669)],
                            ),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          padding: const EdgeInsets.all(20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    tr(
                                      "This Week's Earnings",
                                      'Pendapatan Minggu Ini',
                                    ),
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  Icon(
                                    Icons.monetization_on,
                                    color: Colors.white,
                                  ),
                                ],
                              ),
                              SizedBox(height: 8),
                              Text(
                                tr(
                                  '🪙 ${_formatCoinAmount(weeklyEarnings)} Coins',
                                  '🪙 ${_formatCoinAmount(weeklyEarnings)} Koin',
                                ),
                                style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 22,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                      // Today's Schedule
                      Padding(
                        padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  tr("Today's Schedule", 'Jadwal Hari Ini'),
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16,
                                  ),
                                ),
                                if (pendingRequests.isNotEmpty)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFFFE4C7),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      tr(
                                        '${pendingRequests.length} new request',
                                        '${pendingRequests.length} permintaan baru',
                                      ),
                                      style: const TextStyle(
                                        color: Color(0xFFB45309),
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            if (pendingRequests.isEmpty)
                              Container(
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(16),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black12,
                                      blurRadius: 4,
                                    ),
                                  ],
                                ),
                                padding: const EdgeInsets.all(16),
                                child: Column(
                                  children: [
                                    Row(
                                      children: [
                                        Container(
                                          width: 40,
                                          height: 40,
                                          decoration: BoxDecoration(
                                            color: Colors.blue[100],
                                            borderRadius: BorderRadius.circular(
                                              20,
                                            ),
                                          ),
                                          child: const Icon(
                                            Icons.people,
                                            color: Colors.blue,
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                tr(
                                                  'No offline requests yet',
                                                  'Belum ada permintaan pertemuan',
                                                ),
                                                style: TextStyle(
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                              SizedBox(height: 2),
                                              Text(
                                                tr(
                                                  'Confirmed meet requests from users will appear here',
                                                  'Permintaan pertemuan dari pengguna akan muncul di sini',
                                                ),
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  color: Colors.black54,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 12),
                                    Container(
                                      decoration: BoxDecoration(
                                        color: Colors.blue[50],
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      padding: const EdgeInsets.all(12),
                                      child: Text(
                                        tr(
                                          'Once a user confirms Meet Offline from the profile screen, the schedule request will appear here as a pending request for the talent.',
                                          'Saat pengguna mengonfirmasi Pertemuan dari halaman profil, permintaannya muncul di sini sebagai permintaan yang menunggu jawabanmu.',
                                        ),
                                        style: TextStyle(
                                          color: Colors.blue,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              )
                            else
                              Column(
                                children: pendingRequests
                                    .take(3)
                                    .map(_scheduleRequestCard)
                                    .toList(),
                              ),
                          ],
                        ),
                      ),

                      // Logout
                      Padding(
                        padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
                        child: SizedBox(
                          width: double.infinity,
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.red[50],
                              foregroundColor: Colors.red,
                              padding: const EdgeInsets.symmetric(vertical: 16),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                            ),
                            icon: const Icon(Icons.logout),
                            label: Text(tr('Logout', 'Keluar')),
                            onPressed: () => confirmAndLogout(context),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _quickActionButton(
    IconData icon,
    String label,
    Color bg,
    Color fg,
    VoidCallback onTap,
  ) {
    return Column(
      children: [
        InkWell(
          onTap: onTap,
          child: Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(icon, color: fg),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          label,
          style: const TextStyle(fontSize: 12, color: Colors.black54),
        ),
      ],
    );
  }

  Widget _scheduleRequestCard(DemoMeetRequest request) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 5)],
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundImage: request.userAvatar.isEmpty
                      ? null
                      : NetworkImage(request.userAvatar),
                  radius: 24,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        request.userName,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
                      Text(
                        tr(
                          'Requested ${request.requestedAtLabel}',
                          'Diminta ${request.requestedAtLabel}',
                        ),
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.black54,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF1E3),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    tr('Pending', 'Menunggu'),
                    style: TextStyle(
                      color: Color(0xFFCA6C34),
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _scheduleTag(
                  Icons.auto_awesome_rounded,
                  eventTypeLabel(request.eventType),
                ),
                _scheduleTag(
                  Icons.monetization_on_outlined,
                  request.coinsLabel,
                ),
              ],
            ),
            const SizedBox(height: 14),
            _scheduleDetail(
              Icons.calendar_today_rounded,
              tr('Date', 'Tanggal'),
              request.dateLabel,
            ),
            _scheduleDetail(
              Icons.schedule_rounded,
              tr('Time', 'Jam'),
              '${request.startTimeLabel} - ${request.endTimeLabel} • ${request.durationLabel}',
            ),
            _scheduleDetail(
              Icons.location_on_outlined,
              tr('Location', 'Lokasi'),
              request.meetingAddress,
            ),
            _scheduleDetail(
              Icons.place_outlined,
              tr('Landmark', 'Patokan'),
              request.landmark,
            ),
            if (request.mapsUrl.isNotEmpty)
              _mapsLinkTile(context, request.mapsUrl),
            if (request.dressCode.isNotEmpty)
              _scheduleDetail(
                Icons.checkroom_outlined,
                tr('Dress code', 'Kode berpakaian'),
                request.dressCode,
              ),
            _scheduleDetail(
              Icons.directions_walk_rounded,
              tr('Transport', 'Transportasi'),
              tr(
                'You travel to the meeting point yourself; the user does not pick you up.',
                'Kamu berangkat sendiri ke titik temu; pengguna tidak menjemput.',
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _scheduleDetail(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: const Color(0xFFFFF3E0),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, size: 18, color: const Color(0xFFB45309)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(fontSize: 12, color: Colors.black45),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF221A14),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _scheduleTag(IconData icon, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF6EA),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: const Color(0xFFB45309)),
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: Color(0xFF7D4C16),
            ),
          ),
        ],
      ),
    );
  }
}

class _TalentScheduleSheet extends StatefulWidget {
  const _TalentScheduleSheet();

  @override
  State<_TalentScheduleSheet> createState() => _TalentScheduleSheetState();
}

class _TalentScheduleSheetState extends State<_TalentScheduleSheet> {
  String _activeTab = 'pending';
  final Set<String> _updatingIds = {};

  Future<void> _confirmDecline(DemoMeetRequest request) async {
    final reason = await askDeclineReason(
      context,
      title: tr('Why are you declining?', 'Kenapa kamu menolak?'),
      confirmLabel: tr('Decline', 'Tolak'),
      hint: tr(
        'The user will see your reason and get their coins back.',
        'Pengguna akan melihat alasanmu dan koinnya dikembalikan.',
      ),
    );
    if (reason != null && mounted) {
      await _respond(request, DemoMeetRequestStatus.rejected, reason: reason);
    }
  }

  Future<void> _confirmCancel(DemoMeetRequest request) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Cancel this booking?', 'Batalkan pemesanan ini?')),
        content: Text(
          tr(
            '${request.userName} • ${request.dateLabel}\n\n${request.coinsLabel} will be returned to the user. You will be asked for a reason next.',
            '${request.userName} • ${request.dateLabel}\n\n${request.coinsLabel} akan dikembalikan ke pengguna. Setelah ini kamu akan diminta alasannya.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Back', 'Kembali')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Continue', 'Lanjut')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    final reason = await askDeclineReason(
      context,
      title: tr('Why are you cancelling?', 'Kenapa kamu membatalkan?'),
      confirmLabel: tr('Cancel booking', 'Batalkan pemesanan'),
      hint: tr(
        'The user will see your reason.',
        'Pengguna akan melihat alasanmu.',
      ),
    );
    if (reason != null && mounted) {
      await _respond(request, DemoMeetRequestStatus.cancelled, reason: reason);
    }
  }

  Future<void> _confirmComplete(DemoMeetRequest request) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Finish the meetup?', 'Selesaikan pertemuan?')),
        content: Text(
          tr(
            '${request.coinsLabel} will go to your balance. Do this together with the user after the meetup is really over.',
            '${request.coinsLabel} akan masuk ke saldo kamu. Lakukan bersama '
                'pengguna setelah pertemuan benar-benar selesai.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Later', 'Nanti')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Finish', 'Selesai')),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await _respond(request, DemoMeetRequestStatus.completed);
    }
  }

  Future<void> _respond(
    DemoMeetRequest request,
    DemoMeetRequestStatus status, {
    DeclineReason? reason,
  }) async {
    setState(() => _updatingIds.add(request.id));
    String? errorMessage;
    try {
      await demoScheduleStore.changeStatus(
        request.id,
        status,
        reason: reason?.code,
        note: reason?.note ?? '',
      );
    } catch (error) {
      errorMessage = error is AuthServiceException
          ? error.message
          : tr(
              'Could not update the booking. Please try again.',
              'Pemesanan gagal diubah. Coba lagi.',
            );
      // The user may have cancelled in the meantime.
      demoScheduleStore.refresh().ignore();
    }
    if (!mounted) {
      return;
    }
    setState(() => _updatingIds.remove(request.id));

    if (errorMessage != null) {
      // A dialog, because a snackbar would be hidden behind this sheet.
      final message = errorMessage;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(tr('Booking not updated', 'Pemesanan tidak berubah')),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('OK', 'Oke')),
            ),
          ],
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return _TalentSheetFrame(
      title: tr('Booking Schedule', 'Jadwal Pemesanan'),
      subtitle: tr(
        'Manage booking requests and accepted sessions',
        'Kelola permintaan pemesanan dan sesi yang diterima',
      ),
      child: ValueListenableBuilder<List<DemoMeetRequest>>(
        valueListenable: demoScheduleStore,
        builder: (context, requests, _) {
          final filtered = requests.where((item) {
            switch (_activeTab) {
              case 'pending':
                return item.status == DemoMeetRequestStatus.pending;
              case 'upcoming':
                return item.status == DemoMeetRequestStatus.accepted;
              default:
                return item.status == DemoMeetRequestStatus.rejected ||
                    item.status == DemoMeetRequestStatus.cancelled ||
                    item.status == DemoMeetRequestStatus.completed;
            }
          }).toList();

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _scheduleTab(
                    'pending',
                    tr('Pending', 'Menunggu'),
                    requests
                        .where(
                          (item) =>
                              item.status == DemoMeetRequestStatus.pending,
                        )
                        .length,
                  ),
                  const SizedBox(width: 8),
                  _scheduleTab('upcoming', tr('Upcoming', 'Akan datang'), null),
                  const SizedBox(width: 8),
                  _scheduleTab('history', tr('History', 'Riwayat'), null),
                ],
              ),
              const SizedBox(height: 18),
              if (filtered.isEmpty)
                _EmptyTalentState(
                  icon: Icons.event_note_rounded,
                  title: tr(
                    'No bookings in this section',
                    'Belum ada pemesanan di bagian ini',
                  ),
                  subtitle: tr(
                    'New requests and session updates will appear here.',
                    'Permintaan baru dan pembaruan sesi akan muncul di sini.',
                  ),
                )
              else
                ...filtered.map(
                  (request) => _scheduleSheetCard(context, request),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _scheduleTab(String value, String label, int? badge) {
    final isActive = _activeTab == value;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _activeTab = value),
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
          decoration: BoxDecoration(
            color: isActive ? const Color(0xFFB45309) : const Color(0xFFF6ECE3),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: isActive ? Colors.white : const Color(0xFF6D5B4E),
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
              ),
              if (badge != null && badge > 0) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: isActive
                        ? Colors.white.withOpacity(0.22)
                        : const Color(0xFFE34A57),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '$badge',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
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

  Widget _scheduleSheetCard(BuildContext context, DemoMeetRequest request) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        boxShadow: const [
          BoxShadow(
            color: Color(0x12000000),
            blurRadius: 16,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                backgroundImage: request.userAvatar.isEmpty
                    ? null
                    : NetworkImage(request.userAvatar),
                radius: 24,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      request.userName,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      tr(
                        'Requested ${request.requestedAtLabel}',
                        'Diminta ${request.requestedAtLabel}',
                      ),
                      style: const TextStyle(
                        fontSize: 12,
                        color: Colors.black54,
                      ),
                    ),
                  ],
                ),
              ),
              _statusBadge(request.status),
            ],
          ),
          const SizedBox(height: 14),
          _detailRow(
            Icons.calendar_today_rounded,
            tr('Date', 'Tanggal'),
            request.dateLabel,
          ),
          _detailRow(
            Icons.schedule_rounded,
            tr('Time', 'Jam'),
            '${request.startTimeLabel} - ${request.endTimeLabel} • ${request.durationLabel}',
          ),
          _detailRow(
            Icons.location_on_outlined,
            tr('Location', 'Lokasi'),
            request.meetingAddress,
          ),
          _detailRow(
            Icons.place_outlined,
            tr('Landmark', 'Patokan'),
            request.landmark,
          ),
          if (request.mapsUrl.isNotEmpty)
            _mapsLinkTile(context, request.mapsUrl),
          if (request.dressCode.isNotEmpty)
            _detailRow(
              Icons.checkroom_outlined,
              tr('Dress code', 'Kode berpakaian'),
              request.dressCode,
            ),
          _detailRow(
            Icons.directions_walk_rounded,
            tr('Transport', 'Transportasi'),
            tr(
              'You travel to the meeting point yourself; the user does not pick you up.',
              'Kamu berangkat sendiri ke titik temu; pengguna tidak menjemput.',
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _pillTag(
                Icons.auto_awesome_rounded,
                eventTypeLabel(request.eventType),
              ),
              _pillTag(Icons.monetization_on_outlined, request.coinsLabel),
            ],
          ),
          if (request.status == DemoMeetRequestStatus.pending) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _updatingIds.contains(request.id)
                        ? null
                        : () =>
                              _respond(request, DemoMeetRequestStatus.accepted),
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF2BAE66),
                      foregroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(48),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    icon: const Icon(Icons.check_rounded),
                    label: const Text('Accept'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _updatingIds.contains(request.id)
                        ? null
                        : () => _confirmDecline(request),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFD54343),
                      side: const BorderSide(color: Color(0xFFF0B1B1)),
                      minimumSize: const Size.fromHeight(48),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    icon: const Icon(Icons.close_rounded),
                    label: Text(tr('Decline', 'Tolak')),
                  ),
                ),
              ],
            ),
          ],
          if (request.isUnderReview)
            Padding(
              padding: EdgeInsets.only(top: 12),
              child: Text(
                tr(
                  'Under review. Coins stay on hold until an admin decides.',
                  'Sedang ditinjau. Koin tetap ditahan sampai admin memutuskan.',
                ),
                style: TextStyle(fontSize: 12, color: Colors.black54),
              ),
            ),
          if (request.canCancelAccepted)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: _updatingIds.contains(request.id)
                    ? null
                    : () => _confirmCancel(request),
                child: Text(tr('Cancel booking', 'Batalkan pemesanan')),
              ),
            ),
          // Either side can finish it once the booked hours are over.
          if (request.canComplete)
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                onPressed: _updatingIds.contains(request.id)
                    ? null
                    : () => _confirmComplete(request),
                child: Text(tr('Finish', 'Selesai')),
              ),
            ),
        ],
      ),
    );
  }

  Widget _detailRow(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: const Color(0xFFFFF3E0),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, size: 18, color: const Color(0xFFB45309)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(fontSize: 12, color: Colors.black45),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF221A14),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _pillTag(IconData icon, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF6EA),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: const Color(0xFFB45309)),
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: Color(0xFF7D4C16),
            ),
          ),
        ],
      ),
    );
  }

  Widget _statusBadge(DemoMeetRequestStatus status) {
    late final Color bgColor;
    late final Color textColor;
    late final String label;
    switch (status) {
      case DemoMeetRequestStatus.pending:
        bgColor = const Color(0xFFFFF3D6);
        textColor = const Color(0xFFB7791F);
        label = tr('Pending', 'Menunggu');
        break;
      case DemoMeetRequestStatus.accepted:
        bgColor = const Color(0xFFE6F7EC);
        textColor = const Color(0xFF218C4F);
        label = tr('Accepted', 'Diterima');
        break;
      case DemoMeetRequestStatus.rejected:
        bgColor = const Color(0xFFFFE8E8);
        textColor = const Color(0xFFD54343);
        label = tr('Rejected', 'Ditolak');
        break;
      case DemoMeetRequestStatus.cancelled:
        bgColor = const Color(0xFFFFE8E8);
        textColor = const Color(0xFFD54343);
        label = tr('Cancelled', 'Dibatalkan');
        break;
      case DemoMeetRequestStatus.completed:
        bgColor = const Color(0xFFE8F1FF);
        textColor = const Color(0xFF356AC3);
        label = tr('Completed', 'Selesai');
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: textColor,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _TalentAvailabilitySheet extends StatefulWidget {
  const _TalentAvailabilitySheet({
    required this.hostName,
    required this.talentAccountId,
  });

  final String hostName;
  final String talentAccountId;

  @override
  State<_TalentAvailabilitySheet> createState() =>
      _TalentAvailabilitySheetState();
}

class _TalentAvailabilitySheetState extends State<_TalentAvailabilitySheet> {
  late DateTime _selectedMonth;
  bool _isSyncingAvailability = false;
  final Map<String, TalentAvailabilityStatus> _pendingDateStatusByKey = {};

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _selectedMonth = DateTime(now.year, now.month);
    _loadAvailabilityFromBackend();
  }

  Future<void> _loadAvailabilityFromBackend({bool forceRefresh = false}) async {
    final accountId = widget.talentAccountId.trim();
    if (accountId.isEmpty) {
      return;
    }

    setState(() => _isSyncingAvailability = true);
    try {
      final unavailableDates =
          await TalentAvailabilityService.getUnavailableDatesForTalent(
            accountId,
            forceRefresh: forceRefresh,
          );
      demoScheduleStore.setBackendUnavailableDates(
        talentAccountId: accountId,
        dates: unavailableDates,
      );
    } on AuthServiceException catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    } catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Failed to sync talent availability: $error',
              'Gagal sinkron ketersediaan talent: $error',
            ),
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isSyncingAvailability = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return _TalentSheetFrame(
      title: tr('Set Availability', 'Atur Ketersediaan'),
      subtitle: tr(
        'Mark green days as available and red days as holiday/offline.',
        'Tandai hari hijau sebagai tersedia dan merah sebagai libur/luring.',
      ),
      child: ValueListenableBuilder<List<DemoMeetRequest>>(
        valueListenable: demoScheduleStore,
        builder: (context, _, __) {
          final cells = _calendarCells();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_isSyncingAvailability)
                const Padding(
                  padding: EdgeInsets.only(bottom: 10),
                  child: SkeletonLines(lines: 1, lineHeight: 6),
                ),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFEAF4FF),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: const Color(0xFFD1E5FF)),
                ),
                child: Text(
                  tr(
                    'Tap multiple future dates to queue changes. Red dates are unavailable to users. Submit to sync all changes to backend. Dates with active bookings cannot be changed.',
                    'Ketuk beberapa tanggal ke depan untuk mengantre perubahan. Tanggal merah tidak bisa dipilih pengguna. Kirim untuk menyimpan semua perubahan. Tanggal yang sudah ada pemesanan aktif tidak bisa diubah.',
                  ),
                  style: TextStyle(color: Color(0xFF3A6EA5), height: 1.45),
                ),
              ),
              if (_pendingDateStatusByKey.isNotEmpty) ...[
                const SizedBox(height: 12),
                _pendingChangesCard(),
              ],
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton(
                    onPressed: () => setState(
                      () => _selectedMonth = DateTime(
                        _selectedMonth.year,
                        _selectedMonth.month - 1,
                      ),
                    ),
                    icon: const Icon(Icons.chevron_left_rounded),
                  ),
                  Text(
                    _monthLabel(_selectedMonth),
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  IconButton(
                    onPressed: () => setState(
                      () => _selectedMonth = DateTime(
                        _selectedMonth.year,
                        _selectedMonth.month + 1,
                      ),
                    ),
                    icon: const Icon(Icons.chevron_right_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _LegendDot(
                    color: Color(0xFF4CAF50),
                    label: tr('Available', 'Tersedia'),
                  ),
                  SizedBox(width: 16),
                  _LegendDot(
                    color: Color(0xFFE34A57),
                    label: tr('Holiday', 'Libur'),
                  ),
                  SizedBox(width: 16),
                  _LegendDot(
                    color: Color(0xFF8C95A2),
                    label: tr('Booked', 'Sudah dipesan'),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(child: Center(child: Text(tr('Sun', 'Min')))),
                  Expanded(child: Center(child: Text(tr('Mon', 'Sen')))),
                  Expanded(child: Center(child: Text(tr('Tue', 'Sel')))),
                  Expanded(child: Center(child: Text(tr('Wed', 'Rab')))),
                  Expanded(child: Center(child: Text(tr('Thu', 'Kam')))),
                  Expanded(child: Center(child: Text(tr('Fri', 'Jum')))),
                  Expanded(child: Center(child: Text(tr('Sat', 'Sab')))),
                ],
              ),
              const SizedBox(height: 10),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: cells.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 7,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  childAspectRatio: 0.9,
                ),
                itemBuilder: (context, index) {
                  final cell = cells[index];
                  return _availabilityCell(cell);
                },
              ),
            ],
          );
        },
      ),
    );
  }

  List<_AvailabilityCalendarCell> _calendarCells() {
    final firstDay = DateTime(_selectedMonth.year, _selectedMonth.month, 1);
    final leading = firstDay.weekday % 7;
    final cells = <_AvailabilityCalendarCell>[];
    final today = normalizeDemoDate(DateTime.now());

    for (var index = 0; index < 42; index++) {
      final date = DateTime(
        _selectedMonth.year,
        _selectedMonth.month,
        1 + index - leading,
      );
      final normalized = normalizeDemoDate(date);
      final isCurrentMonth = date.month == _selectedMonth.month;
      final isPast = normalized.isBefore(today);
      final isHoliday =
          isCurrentMonth &&
          demoScheduleStore.isTalentHoliday(
            hostName: widget.hostName,
            date: normalized,
            talentAccountId: widget.talentAccountId,
          );
      final isBooked =
          isCurrentMonth &&
          demoScheduleStore.hasActiveBookingOnDate(
            talentAccountId: widget.talentAccountId,
            date: normalized,
          );
      final canToggle =
          isCurrentMonth &&
          !isPast &&
          demoScheduleStore.canToggleHolidayDate(
            talentAccountId: widget.talentAccountId,
            date: normalized,
          );
      cells.add(
        _AvailabilityCalendarCell(
          date: normalized,
          day: date.day,
          isCurrentMonth: isCurrentMonth,
          isPast: isPast,
          isHoliday: isHoliday,
          isBooked: isBooked,
          canToggle: canToggle,
        ),
      );
    }
    return cells;
  }

  void _confirmAvailabilityToggle(_AvailabilityCalendarCell cell) {
    final key = _dateKey(cell.date);
    final currentStatus = cell.isHoliday
        ? TalentAvailabilityStatus.unavailable
        : TalentAvailabilityStatus.available;
    final baseStatus = _pendingDateStatusByKey[key] ?? currentStatus;
    final toggledStatus = baseStatus == TalentAvailabilityStatus.unavailable
        ? TalentAvailabilityStatus.available
        : TalentAvailabilityStatus.unavailable;

    setState(() {
      if (toggledStatus == currentStatus) {
        _pendingDateStatusByKey.remove(key);
      } else {
        _pendingDateStatusByKey[key] = toggledStatus;
      }
    });
  }

  Future<void> _submitAvailabilityChanges() async {
    if (_pendingDateStatusByKey.isEmpty || _isSyncingAvailability) {
      return;
    }

    final total = _pendingDateStatusByKey.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Text(
          tr('Submit availability changes?', 'Kirim perubahan ketersediaan?'),
        ),
        content: Text(
          tr(
            'You selected $total date${total == 1 ? '' : 's'}. This will update backend status for all selected dates.',
            'Kamu memilih $total tanggal. Status semua tanggal yang dipilih akan diperbarui.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Cancel', 'Batal')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF2B211C),
              foregroundColor: Colors.white,
            ),
            child: Text(tr('Submit', 'Kirim')),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) {
      return;
    }

    final accountId = widget.talentAccountId.trim();
    final pendingEntries = _pendingDateStatusByKey.entries.toList(
      growable: false,
    );
    final failedKeys = <String>[];

    setState(() => _isSyncingAvailability = true);
    try {
      for (final entry in pendingEntries) {
        final date = DateTime.tryParse(entry.key);
        if (date == null) {
          failedKeys.add(entry.key);
          continue;
        }

        if (accountId.isNotEmpty) {
          try {
            await TalentAvailabilityService.updateAvailabilityDateStatus(
              talentAccountId: accountId,
              date: date,
              status: entry.value,
            );
            demoScheduleStore.updateBackendUnavailableDate(
              talentAccountId: accountId,
              date: date,
              unavailable: entry.value == TalentAvailabilityStatus.unavailable,
            );
          } catch (_) {
            failedKeys.add(entry.key);
          }
          continue;
        }

        final currentlyHoliday = demoScheduleStore.isTalentHoliday(
          hostName: widget.hostName,
          date: date,
        );
        final wantHoliday = entry.value == TalentAvailabilityStatus.unavailable;
        if (currentlyHoliday != wantHoliday) {
          demoScheduleStore.toggleHolidayDate(
            hostName: widget.hostName,
            date: date,
          );
        }
      }

      if (!mounted) {
        return;
      }

      setState(() {
        for (final entry in pendingEntries) {
          if (!failedKeys.contains(entry.key)) {
            _pendingDateStatusByKey.remove(entry.key);
          }
        }
      });

      final successCount = pendingEntries.length - failedKeys.length;
      if (successCount > 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr(
                '$successCount date${successCount == 1 ? '' : 's'} updated successfully.',
                '$successCount tanggal berhasil diperbarui.',
              ),
            ),
          ),
        );
      }

      if (failedKeys.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr(
                '${failedKeys.length} date${failedKeys.length == 1 ? '' : 's'} failed to update. Please retry.',
                '${failedKeys.length} tanggal gagal diperbarui. Coba lagi.',
              ),
            ),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSyncingAvailability = false);
      }
    }
  }

  Widget _pendingChangesCard() {
    final closeCount = _pendingDateStatusByKey.values
        .where((status) => status == TalentAvailabilityStatus.unavailable)
        .length;
    final openCount = _pendingDateStatusByKey.length - closeCount;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF7ED),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFF6D7B5)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              tr(
                '${_pendingDateStatusByKey.length} selected • Close: $closeCount • Open: $openCount',
                '${_pendingDateStatusByKey.length} dipilih • Tutup: $closeCount • Buka: $openCount',
              ),
              style: const TextStyle(
                color: Color(0xFF8A4B16),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            onPressed: _isSyncingAvailability
                ? null
                : () => setState(() => _pendingDateStatusByKey.clear()),
            child: Text(tr('Clear', 'Hapus')),
          ),
          const SizedBox(width: 4),
          FilledButton(
            onPressed: _isSyncingAvailability
                ? null
                : _submitAvailabilityChanges,
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF2B211C),
              foregroundColor: Colors.white,
            ),
            child: Text(tr('Submit', 'Kirim')),
          ),
        ],
      ),
    );
  }

  String _dateKey(DateTime date) {
    final normalized = normalizeDemoDate(date);
    final year = normalized.year.toString().padLeft(4, '0');
    final month = normalized.month.toString().padLeft(2, '0');
    final day = normalized.day.toString().padLeft(2, '0');
    return '$year-$month-$day';
  }

  bool _hasPendingChange(_AvailabilityCalendarCell cell) {
    return _pendingDateStatusByKey.containsKey(_dateKey(cell.date));
  }

  bool _isPendingUnavailable(_AvailabilityCalendarCell cell) {
    final pending = _pendingDateStatusByKey[_dateKey(cell.date)];
    if (pending == null) {
      return cell.isHoliday;
    }
    return pending == TalentAvailabilityStatus.unavailable;
  }

  Widget _availabilityCell(_AvailabilityCalendarCell cell) {
    final hasPendingChange = _hasPendingChange(cell);
    final isHoliday = _isPendingUnavailable(cell);

    Color bg = const Color(0xFFE8F6EA);
    Color border = const Color(0xFF4CAF50);
    Color text = const Color(0xFF2F7D32);

    if (!cell.isCurrentMonth || cell.isPast) {
      bg = const Color(0xFFF6F0E9);
      border = const Color(0xFFE4D9CC);
      text = const Color(0xFFC4B8AC);
    } else if (cell.isBooked) {
      bg = const Color(0xFFF2F4F7);
      border = const Color(0xFF8C95A2);
      text = const Color(0xFF707B88);
    } else if (isHoliday) {
      bg = const Color(0xFFFFE8EB);
      border = const Color(0xFFE34A57);
      text = const Color(0xFFE34A57);
    }

    if (hasPendingChange &&
        !cell.isBooked &&
        cell.isCurrentMonth &&
        !cell.isPast) {
      border = const Color(0xFF1F2937);
    }

    return InkWell(
      onTap: cell.canToggle ? () => _confirmAvailabilityToggle(cell) : null,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: border, width: hasPendingChange ? 2 : 1),
        ),
        child: Stack(
          children: [
            Center(
              child: Text(
                '${cell.day}',
                style: TextStyle(fontWeight: FontWeight.w700, color: text),
              ),
            ),
            if (cell.isCurrentMonth && !cell.isPast)
              Positioned(
                top: 4,
                right: 4,
                child: Icon(
                  cell.isBooked
                      ? Icons.lock_rounded
                      : (isHoliday ? Icons.close_rounded : Icons.check_rounded),
                  size: 12,
                  color: text,
                ),
              ),
            if (hasPendingChange)
              const Positioned(
                left: 4,
                bottom: 4,
                child: Icon(
                  Icons.pending_rounded,
                  size: 11,
                  color: Color(0xFF1F2937),
                ),
              ),
          ],
        ),
      ),
    );
  }

  String _monthLabel(DateTime month) {
    final names = [
      tr('January', 'Januari'),
      tr('February', 'Februari'),
      tr('March', 'Maret'),
      tr('April', 'April'),
      tr('May', 'Mei'),
      tr('June', 'Juni'),
      tr('July', 'Juli'),
      tr('August', 'Agustus'),
      tr('September', 'September'),
      tr('October', 'Oktober'),
      tr('November', 'November'),
      tr('December', 'Desember'),
    ];
    return '${names[month.month - 1]} ${month.year}';
  }
}

class _TalentAnalyticsSheet extends StatefulWidget {
  const _TalentAnalyticsSheet();

  @override
  State<_TalentAnalyticsSheet> createState() => _TalentAnalyticsSheetState();
}

class _TalentAnalyticsSheetState extends State<_TalentAnalyticsSheet> {
  TalentAnalytics? _analytics;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      final analytics = await TalentAnalyticsService.load();
      if (mounted) {
        setState(() => _analytics = analytics);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _failed = true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final analytics = _analytics;
    return _TalentSheetFrame(
      title: tr('Analytics', 'Analitik'),
      subtitle: tr(
        'Track your coin earnings and tier progress',
        'Pantau pendapatan koin dan progres tingkat kamu',
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (analytics != null) ...[
            TalentCoinsCard(coins: analytics.coins),
            const SizedBox(height: 18),
          ],
          if (analytics != null) ...[
            TalentEarningsChart(analytics: analytics),
            const SizedBox(height: 18),
            TalentTierProgress(analytics: analytics),
          ] else
            Container(
              height: 160,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(22),
              ),
              child: _failed
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          tr(
                            'Failed to load analytics.',
                            'Gagal memuat analitik.',
                          ),
                          style: TextStyle(color: Colors.black54),
                        ),
                        TextButton(
                          onPressed: _load,
                          child: Text(tr('Try again', 'Coba lagi')),
                        ),
                      ],
                    )
                  : const SkeletonBlock(radius: 22),
            ),
        ],
      ),
    );
  }
}

class _TalentAchievementsSheet extends StatelessWidget {
  const _TalentAchievementsSheet({
    required this.tiers,
    required this.currentTier,
    required this.nextTier,
    required this.progress,
    required this.currentRating,
    required this.monthlyEarnings,
  });

  final List<Map<String, dynamic>> tiers;
  final Map<String, dynamic> currentTier;
  final Map<String, dynamic>? nextTier;
  final double progress;
  final double currentRating;
  final int monthlyEarnings;

  @override
  Widget build(BuildContext context) {
    return _TalentSheetFrame(
      title: tr('Achievements', 'Pencapaian'),
      subtitle: tr(
        'View your tier progress, unlocked badges, and next rewards',
        'Lihat progres tingkat, lencana yang sudah terbuka, dan hadiah berikutnya',
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: List<Color>.from(currentTier['bgGradient']),
              ),
              borderRadius: BorderRadius.circular(24),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      currentTier['badge'],
                      style: const TextStyle(fontSize: 34),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tr('Current Tier', 'Tingkat Saat Ini'),
                            style: TextStyle(color: Colors.white70),
                          ),
                          Text(
                            currentTier['name'],
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  tr(
                    'Monthly Earnings: 🪙 $monthlyEarnings',
                    'Pendapatan Bulanan: 🪙 $monthlyEarnings',
                  ),
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  tr('Rating: ⭐ $currentRating', 'Penilaian: ⭐ $currentRating'),
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (nextTier != null) ...[
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        tr(
                          'Progress to ${nextTier!['name']}',
                          'Progres ke ${nextTier!['name']}',
                        ),
                        style: const TextStyle(color: Colors.white70),
                      ),
                      Text(
                        '${progress.toStringAsFixed(0)}%',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      minHeight: 10,
                      value: progress / 100,
                      backgroundColor: Colors.white24,
                      valueColor: const AlwaysStoppedAnimation<Color>(
                        Colors.white,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 18),
          Text(
            tr('Tier Ladder', 'Tangga Tingkat'),
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 12),
          ...tiers.map((tier) {
            final isCurrent = tier['name'] == currentTier['name'];
            return Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: isCurrent ? const Color(0xFFFFF7E8) : Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: isCurrent
                      ? const Color(0xFFE0A100)
                      : const Color(0xFFF0E7DD),
                ),
              ),
              child: Row(
                children: [
                  Text(tier['badge'], style: const TextStyle(fontSize: 28)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tier['name'],
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 16,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          tr(
                            'Earn 🪙 ${tier['minCoins']}${tier['maxCoins'] != null ? ' - ${tier['maxCoins']}' : '+'} per month',
                            'Dapat 🪙 ${tier['minCoins']}${tier['maxCoins'] != null ? ' - ${tier['maxCoins']}' : '+'} per bulan',
                          ),
                          style: const TextStyle(color: Colors.black54),
                        ),
                        if (tier['minRating'] != null)
                          Text(
                            tr(
                              'Requires minimum ⭐ ${tier['minRating']}',
                              'Butuh minimal ⭐ ${tier['minRating']}',
                            ),
                            style: const TextStyle(color: Colors.black54),
                          ),
                      ],
                    ),
                  ),
                  if (isCurrent)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE0A100),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        tr('CURRENT', 'SAAT INI'),
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }
}

class _TalentSheetFrame extends StatelessWidget {
  const _TalentSheetFrame({
    required this.title,
    required this.subtitle,
    required this.child,
  });

  final String title;
  final String subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.9,
      minChildSize: 0.68,
      maxChildSize: 0.96,
      expand: false,
      builder: (context, scrollController) {
        return Container(
          decoration: const BoxDecoration(
            color: Color(0xFFFFFBF6),
            borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
          ),
          child: ListView(
            controller: scrollController,
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
            children: [
              Center(
                child: Container(
                  width: 54,
                  height: 5,
                  decoration: BoxDecoration(
                    color: const Color(0xFFD8CCC0),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Builder(
                builder: (context) => Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: const TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF241B15),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            subtitle,
                            style: const TextStyle(color: Color(0xFF887F79)),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              child,
            ],
          ),
        );
      },
    );
  }
}

class _EmptyTalentState extends StatelessWidget {
  const _EmptyTalentState({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        children: [
          Container(
            width: 72,
            height: 72,
            decoration: const BoxDecoration(
              color: Color(0xFFFFF1E3),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 34, color: Color(0xFFB45309)),
          ),
          const SizedBox(height: 14),
          Text(
            title,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.black54, height: 1.5),
          ),
        ],
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: const TextStyle(
            fontSize: 12,
            color: Color(0xFF7A6E63),
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

class _AvailabilityCalendarCell {
  const _AvailabilityCalendarCell({
    required this.date,
    required this.day,
    required this.isCurrentMonth,
    required this.isPast,
    required this.isHoliday,
    required this.isBooked,
    required this.canToggle,
  });

  final DateTime date;
  final int day;
  final bool isCurrentMonth;
  final bool isPast;
  final bool isHoliday;
  final bool isBooked;
  final bool canToggle;
}

/// The map link, with a button to copy it into a maps app.
Widget _mapsLinkTile(BuildContext context, String url) {
  return Padding(
    padding: const EdgeInsets.only(top: 4, bottom: 4),
    child: Row(
      children: [
        const Icon(Icons.map_outlined, size: 18, color: Colors.black54),
        const SizedBox(width: 8),
        Expanded(
          child: SelectableText(
            url,
            style: const TextStyle(fontSize: 12, color: Color(0xFF2B6CB0)),
          ),
        ),
        IconButton(
          tooltip: tr('Copy map link', 'Salin tautan peta'),
          icon: const Icon(Icons.copy_rounded, size: 18),
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: url));
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(tr('Map link copied', 'Tautan peta disalin')),
                ),
              );
            }
          },
        ),
      ],
    ),
  );
}
