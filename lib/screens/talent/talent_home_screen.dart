// Flutter translation of cocoa/src/app/pages/TalentHome.tsx
//
// Semua komponen input/filter/list harus terhubung ke backend.
// Gunakan Provider/Bloc untuk state management dan koneksi API.
//
// Contoh endpoint:
// - GET /talent/home
//
// Komponen reusable dibuat di folder components terpisah.

import '../../core/services/chat_service.dart';
import 'dart:async';
import '../shared/tier_style.dart';
import '../shared/coin_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../shared/logout_flow.dart';

import '../../core/auth/auth_session.dart';
import '../../core/services/auth_service.dart';
import '../../core/services/talent_analytics_service.dart';
import '../../core/services/talent_availability_service.dart';
import '../../core/services/talent_profile_service.dart';
import '../../shared/demo_schedule_store.dart';
import '../../shared/meet_local_marks.dart';
import 'talent_analytics_widgets.dart';
import 'talent_ui_shared.dart';
import '../shared/background_permissions_sheet.dart';
import '../shared/decline_reason_dialog.dart';
import '../shared/meet_answer_buttons.dart';
import '../shared/meet_chat_link.dart';
import '../shared/report_problem_dialog.dart';
import '../../core/l10n/app_language.dart';
import '../shared/skeleton.dart';
import '../shared/coach_mark.dart';

class TalentHomeScreen extends StatefulWidget {
  const TalentHomeScreen({Key? key, this.showBottomNav = true})
    : super(key: key);

  final bool showBottomNav;

  @override
  State<TalentHomeScreen> createState() => _TalentHomeScreenState();
}

class _TalentHomeScreenState extends State<TalentHomeScreen>
    with CoachTourStarter<TalentHomeScreen> {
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
  bool _permissionsOffered = false;

  @override
  String get coachTourId => CoachMarks.talentHomeTour;

  @override
  bool get coachTourReady =>
      _permissionsOffered &&
      (widget.showBottomNav ||
          normalizeTalentTabRoute(talentTabRouteNotifier.value) ==
              '/talent-home');

  @override
  List<CoachStep> buildCoachSteps() => [
    CoachStep(
      targetId: 'talent.online',
      gesture: CoachGesture.tap,
      title: tr('Go online', 'Status daring'),
      body: tr(
        'Turn this on so users see you online and can order. Turn it off when you cannot take sessions.',
        'Nyalakan agar user melihat kamu daring dan bisa memesan. Matikan saat kamu tidak bisa menerima sesi.',
      ),
    ),
    CoachStep(
      targetId: 'talent.notifications',
      title: tr('New requests', 'Permintaan baru'),
      body: tr(
        'The number of waiting requests shows here. Tap to open them.',
        'Jumlah permintaan yang menunggu tampil di sini. Ketuk untuk membukanya.',
      ),
    ),
    CoachStep(
      targetId: 'talent.tier',
      title: tr('Your tier', 'Tingkat kamu'),
      body: tr(
        'Your tier, from Bronze to Diamond, follows your earnings over the last 30 days and your rating. Higher tiers are shown higher to users.',
        'Tingkatmu, dari Bronze sampai Diamond, mengikuti pendapatan 30 hari terakhir dan rating. Tingkat yang lebih tinggi tampil lebih atas di daftar user.',
      ),
    ),
    CoachStep(
      targetId: 'talent.earnings',
      title: tr('Earnings', 'Pendapatan'),
      body: tr(
        'Coins you earned today and your active chats.',
        'Koin yang kamu dapat hari ini dan obrolan yang sedang aktif.',
      ),
    ),
    CoachStep(
      targetId: 'talent.quickActions',
      title: tr('Quick actions', 'Aksi cepat'),
      body: tr(
        'Your schedule, analytics with what the next tier needs, achievements and the hours you are available.',
        'Jadwal, analitik beserta syarat naik tingkat, pencapaian, dan jam ketersediaan kamu.',
      ),
    ),
    CoachStep(
      targetId: 'talent.nav./talent-messages',
      title: tr('Activity', 'Aktivitas'),
      body: tr(
        'Chats, calls and requests from users. Accept or decline them here.',
        'Chat, panggilan, dan permintaan dari user. Terima atau tolak di sini.',
      ),
    ),
    CoachStep(
      targetId: 'talent.nav./talent-profile',
      title: tr('Profile', 'Profil'),
      body: tr(
        'Your photos, portfolio and earnings. Withdraw your coins from here.',
        'Foto, portofolio, dan pendapatan kamu. Pencairan koin juga dari sini.',
      ),
    ),
    CoachStep(
      targetId: 'talent.nav./talent-settings',
      title: tr('Settings', 'Pengaturan'),
      body: tr(
        'Language, agency and account. You can replay this guide from here.',
        'Bahasa, agensi, dan akun. Panduan ini bisa diulang dari sini.',
      ),
    ),
  ];

  @override
  void initState() {
    super.initState();
    // Once: ask what the phone must allow so calls and messages
    // arrive while the app is closed.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (mounted) {
        await offerBackgroundPermissionsOnce(context, receivesCalls: true);
      }
      // The first-time guide waits for the permission sheet to close.
      _permissionsOffered = true;
      maybeStartCoachTour();
    });
    talentTabRouteNotifier.addListener(maybeStartCoachTour);
    final cachedProfile = TalentProfileService.peekCachedMyProfile();
    if (cachedProfile != null) {
      _applyProfile(cachedProfile);
    }
    _showLastKnownTier();
    _loadTalentProfile();
    _loadBookings();
    meetLocalMarks.load();
    _loadTierAnalytics();
    // An admin moved the talent to another tier: show it at once.
    _activitySub = ChatService.realtime.notificationActivityStream.listen((
      activity,
    ) {
      if (activity['type']?.toString() == 'talent_level_changed') {
        _reloadAfterTierChange();
        _loadTierAnalytics();
      }
    });
  }

  StreamSubscription<Map<String, dynamic>>? _activitySub;

  /// Reloads the tier; when it went up, the header has already faded to the
  /// new colours and a short congratulation follows.
  Future<void> _reloadAfterTierChange() async {
    final before = _tierRank(_backendLevel);
    await _loadTalentProfile(forceRefresh: true);
    if (!mounted) {
      return;
    }
    final after = _tierRank(_backendLevel);
    if (before >= 0 && after > before) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          key: const Key('talent-tier-up'),
          backgroundColor: _theme.icon,
          content: Text(
            tr(
              'Congratulations, you moved up to ${getCurrentTier()['name']}!',
              'Selamat, kamu naik ke ${getCurrentTier()['name']}!',
            ),
          ),
        ),
      );
    }
  }

  /// Position of a level in [tiers], or -1 when unknown.
  int _tierRank(String level) {
    final tier = _findTierByLevel(level);
    return tier == null ? -1 : tiers.indexOf(tier);
  }

  /// Tier rules, 30-day coins and rating from the server.
  TalentAnalytics? _tierAnalytics;

  Future<void> _loadTierAnalytics() async {
    try {
      final analytics = await TalentAnalyticsService.load();
      if (mounted) {
        setState(() => _tierAnalytics = analytics);
      }
    } catch (_) {
      // Keep the last numbers; a refresh tries again.
    }
  }

  /// Coins received in the last 30 days, the number the tier rules use.
  int get _coinsLast30Days =>
      _tierAnalytics?.coinsLast30Days ?? monthlyEarnings;

  String get _ratingLabel {
    final analytics = _tierAnalytics;
    final rating = analytics?.rating ?? currentRating;
    final count = analytics?.reviewCount;
    if (rating <= 0 || count == 0) {
      return tr('No reviews yet', 'Belum ada ulasan');
    }
    final value = '⭐ ${rating.toStringAsFixed(1)}';
    return count == null
        ? value
        : tr('$value ($count reviews)', '$value ($count ulasan)');
  }

  @override
  void dispose() {
    talentTabRouteNotifier.removeListener(maybeStartCoachTour);
    _activitySub?.cancel();
    super.dispose();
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
    TalentProfileService.rememberLevel(profile.level);
    currentRating = profile.averageRating;
    todayEarnings = profile.todayCoinEarning;
    weeklyEarnings = profile.thisWeekCoinEarning;
    monthlyEarnings = profile.monthToDateCoinEarning;
  }

  /// The tier saved on this phone, until the server answers; the server's
  /// tier always wins.
  Future<void> _showLastKnownTier() async {
    final level = await TalentProfileService.lastKnownLevel();
    if (mounted && _backendLevel.isEmpty && level.isNotEmpty) {
      setState(() => _backendLevel = level);
    }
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
    unawaited(_loadTierAnalytics());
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
      'color': TierStyle.bronze.accent,
      'bgGradient': TierStyle.bronze.gradient,
    },
    {
      'name': 'Silver',
      'color': TierStyle.silver.accent,
      'bgGradient': TierStyle.silver.gradient,
    },
    {
      'name': 'Gold',
      'color': TierStyle.gold.accent,
      'bgGradient': TierStyle.gold.gradient,
    },
    {
      'name': 'Platinum',
      'color': TierStyle.platinum.accent,
      'bgGradient': TierStyle.platinum.gradient,
    },
    {
      'name': 'Diamond',
      'color': TierStyle.diamond.accent,
      'bgGradient': TierStyle.diamond.gradient,
    },
    {
      'name': 'Star',
      'color': TierStyle.star.accent,
      'bgGradient': TierStyle.star.gradient,
    },
    {
      'name': 'Premium',
      'color': TierStyle.premium.accent,
      'bgGradient': TierStyle.premium.gradient,
    },
  ];

  /// The tier the server gave the talent; Bronze until it is known.
  Map<String, dynamic> getCurrentTier() =>
      _findTierByLevel(_backendLevel) ?? tiers.first;

  /// False until the profile has loaded: the tier shows as shimmer then,
  /// never as a Bronze that turns into the real tier a moment later.
  bool get _tierKnown => _findTierByLevel(_backendLevel) != null;

  /// The colours of the page: those of the talent's tier, or quiet greys
  /// while it loads.
  TierStyle get _theme => TierStyle.maybeOf(_backendLevel) ?? _loadingTheme;

  static const _loadingTheme = TierStyle(
    asset: '',
    gradient: [Color(0xFF6B7078), Color(0xFF3F434A)],
    accent: Color(0xFF5F6773),
    tint: Color(0xFFF1F3F6),
    header: [Color(0xFF4B4F57), Color(0xFF5E636B)],
    page: Color(0xFFF6F6F5),
    soft: Color(0xFFECEDEF),
    icon: Color(0xFF6B7078),
  );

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

  String? _tierAssetPath(String label) => TierStyle.maybeOf(label)?.asset;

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
    // Opening the list counts as having seen the waiting requests.
    meetLocalMarks.markSeen(
      demoScheduleStore.value
          .where((request) => request.status == DemoMeetRequestStatus.pending)
          .map((request) => request.id),
    );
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
        analytics: _tierAnalytics,
        coinsLast30Days: _coinsLast30Days,
        ratingLabel: _ratingLabel,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final currentTier = getCurrentTier();
    final headerTopPadding = MediaQuery.paddingOf(context).top + 20;

    return ValueListenableBuilder<List<DemoMeetRequest>>(
      valueListenable: demoScheduleStore,
      builder: (context, meetRequests, _) {
        final pendingRequests = meetRequests
            .where((request) => request.status == DemoMeetRequestStatus.pending)
            .toList();

        return Scaffold(
          backgroundColor: _theme.page,
          bottomNavigationBar: widget.showBottomNav
              ? const TalentBottomNav(currentRoute: '/talent-home')
              : null,
          body: Stack(
            children: [
              SkeletonRefresh(
                skeleton: const SkeletonPage(),
                background: _theme.page,
                onRefresh: _refreshHomeData,
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: [
                      // Header gradient, avatar, tier badge, online toggle
                      // The tier's colours; a new tier fades in.
                      AnimatedContainer(
                        key: const Key('talent-home-header'),
                        duration: const Duration(milliseconds: 700),
                        curve: Curves.easeInOut,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: _theme.header,
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: const BorderRadius.vertical(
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
                                              child: Icon(
                                                Icons.flag,
                                                size: 16,
                                                color: _theme.icon,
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
                                                if (!_tierKnown)
                                                  const Shimmer(
                                                    key: Key(
                                                      'talent-tier-badge-loading',
                                                    ),
                                                    dark: true,
                                                    child: SkeletonBox(
                                                      width: 86,
                                                      height: 30,
                                                      radius: 16,
                                                    ),
                                                  )
                                                else
                                                  Container(
                                                    key: const Key(
                                                      'talent-tier-badge',
                                                    ),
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
                                                        const SizedBox(
                                                          width: 4,
                                                        ),
                                                        Text(
                                                          currentTier['name'],
                                                          style:
                                                              const TextStyle(
                                                                fontSize: 12,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .bold,
                                                                color: Colors
                                                                    .white,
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
                                    CoachTarget(
                                      id: 'talent.notifications',
                                      child: IconButton(
                                        icon: const Icon(
                                          Icons.notifications,
                                          color: Colors.white,
                                        ),
                                        key: const Key(
                                          'talent-notifications-bell',
                                        ),
                                        // Waiting meetup requests are what
                                        // the red count shows, so they open
                                        // first; otherwise the chats.
                                        onPressed: () {
                                          if (pendingRequests.isNotEmpty) {
                                            _openScheduleSheet();
                                            return;
                                          }
                                          navigateToTalentTab(
                                            context,
                                            '/talent-messages',
                                          );
                                        },
                                      ),
                                    ),
                                    // Only requests not opened yet; the
                                    // list keeps them until answered.
                                    ListenableBuilder(
                                      listenable: meetLocalMarks,
                                      builder: (context, _) {
                                        final unseen = pendingRequests
                                            .where(
                                              (request) => !meetLocalMarks
                                                  .isSeen(request.id),
                                            )
                                            .length;
                                        if (unseen == 0) {
                                          return const SizedBox.shrink();
                                        }
                                        return Positioned(
                                          right: 8,
                                          top: 8,
                                          child: Container(
                                            key: const Key('talent-bell-count'),
                                            width: 18,
                                            height: 18,
                                            decoration: const BoxDecoration(
                                              color: Colors.red,
                                              shape: BoxShape.circle,
                                            ),
                                            child: Center(
                                              child: Text(
                                                '$unseen',
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            CoachTarget(
                              id: 'talent.online',
                              child: Container(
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
                            ),
                          ],
                        ),
                      ),

                      // Tier status card
                      CoachTarget(
                        id: 'talent.tier',
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(Icons.emoji_events, color: Colors.amber),
                                  SizedBox(width: 8),
                                  Text(
                                    tr(
                                      'Your Tier Status',
                                      'Status Tingkat Kamu',
                                    ),
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              if (!_tierKnown)
                                const SizedBox(
                                  key: Key('talent-tier-card-loading'),
                                  height: 204,
                                  child: SkeletonBlock(radius: 20),
                                )
                              else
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
                                                      fontWeight:
                                                          FontWeight.bold,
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
                                                borderRadius:
                                                    BorderRadius.circular(12),
                                              ),
                                              padding: const EdgeInsets.all(12),
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    tr(
                                                      'Monthly earnings',
                                                      'Pendapatan bulanan',
                                                    ),
                                                    style: TextStyle(
                                                      color: Colors.white70,
                                                      fontSize: 12,
                                                    ),
                                                  ),
                                                  CoinText(
                                                    '🪙 ${_formatCoinAmount(_coinsLast30Days)}',
                                                    style: const TextStyle(
                                                      color: Colors.white,
                                                      fontWeight:
                                                          FontWeight.bold,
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
                                                borderRadius:
                                                    BorderRadius.circular(12),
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
                                                    _ratingLabel,
                                                    style: const TextStyle(
                                                      color: Colors.white,
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      fontSize: 16,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        tr(
                                          'Last 30 days. See the requirements for the next tier below.',
                                          '30 hari terakhir. Syarat tingkat berikutnya ada di bawah.',
                                        ),
                                        style: const TextStyle(
                                          color: Colors.white70,
                                          fontSize: 11,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              if (showTierDetails && _tierKnown)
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
                                              ? TierStyle.of(tier['name']).tint
                                              : Colors.transparent,
                                          border: isCurrent
                                              ? Border(
                                                  left: BorderSide(
                                                    color: tier['color'],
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
                                            Expanded(
                                              child: Column(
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
                                                            color:
                                                                tier['color'],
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
                                                              color:
                                                                  Colors.white,
                                                              fontSize: 10,
                                                            ),
                                                          ),
                                                        ),
                                                    ],
                                                  ),
                                                  const SizedBox(height: 2),
                                                  _TierConditionLines(
                                                    isLowest:
                                                        tier == tiers.first,
                                                    loaded:
                                                        _tierAnalytics != null,
                                                    requirement: _tierAnalytics
                                                        ?.requirementFor(
                                                          tier['name'],
                                                        ),
                                                  ),
                                                ],
                                              ),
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
                      ),

                      // Statistik, quick actions, earnings, recent chats, schedule, logout
                      CoachTarget(
                        id: 'talent.earnings',
                        child: Padding(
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
                                      CoinIcon(size: 26),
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
                                      CoinText(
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
                      ),

                      // Quick Actions
                      CoachTarget(
                        id: 'talent.quickActions',
                        child: Padding(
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
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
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
                                  CoinIcon(size: 26),
                                ],
                              ),
                              SizedBox(height: 8),
                              CoinText(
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
                                      color: _theme.soft,
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      tr(
                                        '${pendingRequests.length} new request',
                                        '${pendingRequests.length} permintaan baru',
                                      ),
                                      style: TextStyle(
                                        color: _theme.icon,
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
                  request.coinsAmountLabel,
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
            const SizedBox(height: 14),
            MeetAnswerButtons(key: ValueKey(request.id), request: request),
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
              color: _theme.soft,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, size: 18, color: _theme.icon),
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
        color: _theme.soft,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          icon == Icons.monetization_on_outlined
              ? const CoinIcon(size: 15)
              : Icon(icon, size: 14, color: _theme.icon),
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

  /// Allowed until 24 hours before the start; the user gets every coin back.
  Future<void> _confirmCancel(DemoMeetRequest request) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Cancel this meetup?', 'Batalkan meetup ini?')),
        content: CoinText(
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

  Future<void> _report(DemoMeetRequest request) async {
    final sent = await showDialog<bool>(
      context: context,
      builder: (context) =>
          ReportProblemDialog(request: request, isUser: false),
    );
    if (sent == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Report sent. Coins are held until the admin decides.',
              'Laporan terkirim. Koin ditahan sampai admin memutuskan.',
            ),
          ),
        ),
      );
    }
  }

  Future<void> _confirmComplete(DemoMeetRequest request) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Finish the meetup?', 'Selesaikan pertemuan?')),
        content: CoinText(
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
              _pillTag(
                Icons.monetization_on_outlined,
                request.coinsAmountLabel,
              ),
            ],
          ),
          if (request.status == DemoMeetRequestStatus.pending) ...[
            const SizedBox(height: 14),
            MeetAnswerButtons(key: ValueKey(request.id), request: request),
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
          if (meetChatButton(context, request, isUser: false) case final chat?)
            Padding(padding: const EdgeInsets.only(top: 12), child: chat),
          // Cancelling is possible until 24 hours before the start; after
          // that, problems go through a report.
          if (request.status == DemoMeetRequestStatus.accepted &&
              request.canCancel(isUser: false))
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                key: ValueKey('talent-cancel-${request.id}'),
                onPressed: _updatingIds.contains(request.id)
                    ? null
                    : () => _confirmCancel(request),
                child: Text(tr('Cancel booking', 'Batalkan pemesanan')),
              ),
            ),
          if (request.canReport)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                key: ValueKey('talent-report-${request.id}'),
                onPressed: _updatingIds.contains(request.id)
                    ? null
                    : () => _report(request),
                child: Text(tr('Report a problem', 'Laporkan masalah')),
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
          icon == Icons.monetization_on_outlined
              ? const CoinIcon(size: 15)
              : Icon(icon, size: 14, color: const Color(0xFFB45309)),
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
    required this.analytics,
    required this.coinsLast30Days,
    required this.ratingLabel,
  });

  final List<Map<String, dynamic>> tiers;
  final Map<String, dynamic> currentTier;
  final TalentAnalytics? analytics;
  final int coinsLast30Days;
  final String ratingLabel;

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
                    TierLogo(level: currentTier['name'], size: 52),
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
                CoinText(
                  tr(
                    'Monthly earnings: 🪙 $coinsLast30Days (last 30 days)',
                    'Pendapatan bulanan: 🪙 $coinsLast30Days (30 hari terakhir)',
                  ),
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  tr('Rating: $ratingLabel', 'Penilaian: $ratingLabel'),
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                ),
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
                color: isCurrent
                    ? TierStyle.of(tier['name']).tint
                    : Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: isCurrent
                      ? TierStyle.of(tier['name']).accent
                      : const Color(0xFFF0E7DD),
                ),
              ),
              child: Row(
                children: [
                  TierLogo(level: tier['name'], size: 44),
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
                        _TierConditionLines(
                          isLowest: tier == tiers.first,
                          loaded: analytics != null,
                          requirement: analytics?.requirementFor(tier['name']),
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
                        color: TierStyle.of(tier['name']).accent,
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

/// What a tier asks for, as set by the admin: each condition with the
/// talent's current number. The lowest tier needs nothing.
class _TierConditionLines extends StatelessWidget {
  const _TierConditionLines({
    required this.isLowest,
    required this.loaded,
    required this.requirement,
  });

  final bool isLowest;
  final bool loaded;
  final TierRequirement? requirement;

  static const _style = TextStyle(fontSize: 12, color: Colors.black54);

  @override
  Widget build(BuildContext context) {
    if (isLowest) {
      return Text(tr('Starting tier', 'Tingkat awal'), style: _style);
    }
    final requirement = this.requirement;
    if (!loaded) {
      return Text(
        tr('Loading requirements...', 'Memuat syarat...'),
        style: _style,
      );
    }
    if (requirement == null || !requirement.decided) {
      return Text(
        tr('Requirements coming soon', 'Syarat segera diumumkan'),
        style: _style,
      );
    }
    final conditions = requirement.conditions;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (conditions.length > 1)
          Text(
            requirement.matchAll
                ? tr('All of these:', 'Semua syarat ini:')
                : tr('Any one of these:', 'Cukup salah satu:'),
            style: _style.copyWith(fontWeight: FontWeight.w600),
          ),
        for (final condition in conditions)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Icon(
                    condition.met
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded,
                    size: 14,
                    color: condition.met
                        ? const Color(0xFF2BAE66)
                        : Colors.black38,
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    '${condition.label} '
                    '(${_number(condition.current)}/${_number(condition.target)})',
                    style: _style,
                  ),
                ),
              ],
            ),
          ),
        if (requirement.reached)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              tr('Reached', 'Sudah dicapai'),
              style: _style.copyWith(
                color: const Color(0xFF2BAE66),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
      ],
    );
  }

  static String _number(num value) => value == value.roundToDouble()
      ? value.toInt().toString()
      : value.toStringAsFixed(1);
}
