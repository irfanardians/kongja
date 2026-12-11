import 'dart:async';

import 'dart:math' as math;
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';

import '../../core/services/chat_service.dart';
import '../../core/services/talent_interest_service.dart';
import '../../core/services/telephone_session_service.dart';
import '../../core/l10n/app_language.dart';
import '../shared/coach_mark.dart';
import '../shared/tier_style.dart';

const Color userCreamBackground = Color(0xFFF5F1E8);
const Color userAmber = Color(0xFF9A654D);
const Color userAmberDark = Color(0xFF8B5A3C);
const Color userAmberLight = Color(0xFFD08D43);

const List<String> userTabRoutes = [
  '/home',
  '/messages',
  '/favorites',
  '/user-profile',
];

final ValueNotifier<String> userTabRouteNotifier = ValueNotifier<String>(
  '/home',
);

String normalizeUserTabRoute(String route) {
  if (userTabRoutes.contains(route)) {
    return route;
  }

  return '/home';
}

void navigateToUserTab(BuildContext context, String route) {
  final normalizedRoute = normalizeUserTabRoute(route);
  final currentRoute = ModalRoute.of(context)?.settings.name;

  userTabRouteNotifier.value = normalizedRoute;
  if (!userTabRoutes.contains(currentRoute)) {
    Navigator.pushReplacementNamed(context, normalizedRoute);
  }
}

class DemoUserHost {
  const DemoUserHost({
    required this.id,
    required this.name,
    required this.age,
    required this.city,
    required this.countryCode,
    required this.description,
    required this.imageUrl,
    required this.pricePerMin,
    required this.tierLabel,
    required this.rating,
    required this.reviewCount,
    required this.badges,
    required this.portfolio,
    required this.isOnline,
    required this.location,
    this.biography = '',
    this.accountId = '',
    this.languages = const [],
    this.specialties = const [],
    this.servicePrices = const {},
    this.gender = '',
  });

  final int id;
  final String name;
  final int age;
  final String city;
  final String countryCode;
  final String description;
  final String imageUrl;
  final int pricePerMin;
  final String tierLabel;
  final double rating;
  final int reviewCount;
  final List<String> badges;
  final List<String> portfolio;
  final bool isOnline;
  final String location;
  final String biography;
  final String accountId;

  /// `Male`, `Female`, `Other` or empty (not filled in).
  final String gender;
  final List<String> languages;
  final List<String> specialties;
  final Map<String, int> servicePrices;

  DemoUserHost withOnline(bool online) => DemoUserHost(
    id: id,
    name: name,
    age: age,
    city: city,
    countryCode: countryCode,
    description: description,
    imageUrl: imageUrl,
    pricePerMin: pricePerMin,
    tierLabel: tierLabel,
    rating: rating,
    reviewCount: reviewCount,
    badges: badges,
    portfolio: portfolio,
    isOnline: online,
    location: location,
    biography: biography,
    accountId: accountId,
    languages: languages,
    specialties: specialties,
    servicePrices: servicePrices,
    gender: gender,
  );
}

/// Shown only for a moment, before the real talent has loaded.
const DemoUserHost emptyUserHost = DemoUserHost(
  id: 0,
  name: '',
  age: 0,
  city: '',
  countryCode: '',
  description: '',
  imageUrl: '',
  pricePerMin: 0,
  tierLabel: '',
  rating: 0,
  reviewCount: 0,
  badges: [],
  portfolio: [],
  isOnline: false,
  location: '',
);

class UserBottomNav extends StatefulWidget {
  const UserBottomNav({super.key, required this.currentRoute});

  final String currentRoute;

  @override
  State<UserBottomNav> createState() => _UserBottomNavState();
}

class _UserBottomNavState extends State<UserBottomNav> {
  StreamSubscription<void>? _sessionSubscription;
  Timer? _refreshTimer;
  int _notificationCount = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(_lifecycleObserver);
    _loadNotificationCount();
    _sessionSubscription = ChatService.realtime.sessionStream.listen((_) {
      if (!mounted) {
        return;
      }
      _loadNotificationCount(forceRefresh: true);
    });
    _refreshTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (!mounted) {
        return;
      }
      _loadNotificationCount(forceRefresh: true);
    });
    unawaited(ChatService.realtime.connect());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(_lifecycleObserver);
    _sessionSubscription?.cancel();
    _refreshTimer?.cancel();
    super.dispose();
  }

  late final WidgetsBindingObserver _lifecycleObserver =
      _UserBottomNavLifecycleObserver(
        onResumed: () {
          if (!mounted) {
            return;
          }
          _loadNotificationCount(forceRefresh: true);
        },
      );

  Future<void> _loadNotificationCount({bool forceRefresh = false}) async {
    try {
      final results = await Future.wait<dynamic>([
        ChatService.getChatSessions(forceRefresh: forceRefresh),
        TelephoneSessionService.getSessions(forceRefresh: forceRefresh),
      ]);
      final sessions = results[0] as List<ChatSessionSummary>;
      final telephoneSessions = results[1] as List<TelephoneSessionListItem>;
      if (!mounted) {
        return;
      }

      final unreadMessages = sessions.fold<int>(
        0,
        (sum, session) => sum + session.unreadCount,
      );
      final pendingRooms = sessions.where((session) {
        final status = session.status.trim().toLowerCase();
        return status == 'pending' && session.unreadCount == 0;
      }).length;

      final telephonePending = telephoneSessions.where((session) {
        final status = session.status.trim().toLowerCase();
        final callStatus = session.callStatus.trim().toLowerCase();
        final isExpired =
            session.validUntil != null &&
            DateTime.now().isAfter(session.validUntil!);
        final isCompleted =
            status == 'completed' ||
            status == 'cancelled' ||
            session.closedReason.trim().toLowerCase() ==
                'manual_end_transaction';
        if (isExpired || isCompleted) {
          return false;
        }
        return status == 'pending' ||
            callStatus == 'ringing' ||
            callStatus == 'ongoing';
      }).length;

      setState(() {
        _notificationCount = unreadMessages + pendingRooms + telephonePending;
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = [
      _BottomNavItem(
        icon: Icons.home_rounded,
        label: tr('Home', 'Beranda'),
        route: '/home',
      ),
      _BottomNavItem(
        icon: Icons.local_activity_rounded,
        label: tr('Activity', 'Aktivitas'),
        route: '/messages',
      ),
      _BottomNavItem(
        icon: Icons.favorite_rounded,
        label: tr('Favorites', 'Favorit'),
        route: '/favorites',
      ),
      _BottomNavItem(
        icon: Icons.person_rounded,
        label: tr('Profile', 'Profil'),
        route: '/user-profile',
      ),
    ];

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: Color(0xFFE8E1D8))),
        boxShadow: [
          BoxShadow(
            color: Color(0x14000000),
            blurRadius: 20,
            offset: Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.only(bottom: 4),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: items.map((item) {
            final isActive = widget.currentRoute == item.route;
            final showNotification =
                item.route == '/messages' && _notificationCount > 0;
            return CoachTarget(
              id: 'user.nav.${item.route}',
              child: InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () {
                  if (!isActive) {
                    navigateToUserTab(context, item.route);
                  }
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (showNotification)
                        Container(
                          margin: const EdgeInsets.only(bottom: 4),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF9E7D8),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            tr('Activity', 'Aktivitas'),
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: isActive
                                  ? userAmberDark
                                  : const Color(0xFF8B5A3C),
                            ),
                          ),
                        ),
                      Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: isActive
                                  ? userAmberDark
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Icon(
                              item.icon,
                              size: 20,
                              color: isActive
                                  ? Colors.white
                                  : const Color(0xFF7F7A75),
                            ),
                          ),
                          if (showNotification)
                            Positioned(
                              top: -4,
                              right: -4,
                              child: Container(
                                constraints: const BoxConstraints(
                                  minWidth: 18,
                                  minHeight: 18,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                ),
                                decoration: const BoxDecoration(
                                  color: Color(0xFFE34B57),
                                  shape: BoxShape.circle,
                                ),
                                child: Center(
                                  child: Text(
                                    _notificationCount > 99
                                        ? '99+'
                                        : '$_notificationCount',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 9,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        item.label,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: isActive
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: isActive
                              ? userAmberDark
                              : const Color(0xFF7F7A75),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }
}

class _UserBottomNavLifecycleObserver with WidgetsBindingObserver {
  _UserBottomNavLifecycleObserver({required this.onResumed});

  final VoidCallback onResumed;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      onResumed();
    }
  }
}

class UserFlagBadge extends StatelessWidget {
  const UserFlagBadge({
    super.key,
    required this.countryCode,
    this.size = 42,
    this.borderWidth = 3,
    this.innerPadding = 4,
  });

  final String countryCode;
  final double size;
  final double borderWidth;
  final double innerPadding;

  @override
  Widget build(BuildContext context) {
    final normalizedCode = countryCode.trim().toLowerCase();
    final flagUrl = normalizedCode.length == 2
        ? 'https://flagcdn.com/w80/$normalizedCode.png'
        : null;

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: borderWidth),
        boxShadow: const [
          BoxShadow(
            color: Color(0x26000000),
            blurRadius: 12,
            offset: Offset(0, 5),
          ),
        ],
      ),
      child: Padding(
        padding: EdgeInsets.all(innerPadding),
        child: ClipOval(
          child: flagUrl == null
              ? _FlagCodeFallback(countryCode: countryCode)
              : Image.network(
                  flagUrl,
                  fit: BoxFit.cover,
                  errorBuilder: (context, error, stackTrace) {
                    return _FlagCodeFallback(countryCode: countryCode);
                  },
                ),
        ),
      ),
    );
  }
}

/// A talent on Home and Favorites: the photo fills the card, with online
/// status and gender top left, the flag top right, the tier bottom right
/// and the name, age and city at the bottom. A long press shows a bigger
/// card with more of the name.
class UserHostCard extends StatelessWidget {
  const UserHostCard({super.key, required this.host, this.onTap});

  final DemoUserHost host;
  final VoidCallback? onTap;

  /// Characters of the name on the card and on the bigger card.
  static const int nameLimit = 7;
  static const int previewNameLimit = 25;

  /// [name] cut to [limit] characters, with "…" when it was longer.
  static String shortName(String name, int limit) {
    final text = name.trim().characters;
    return text.length <= limit
        ? text.toString()
        : '${text.take(limit).toString().trimRight()}…';
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: host.name,
      child: GestureDetector(
        onTap: onTap,
        onLongPress: () {
          HapticFeedback.mediumImpact();
          TalentInterestService.preview(host.accountId);
          showUserHostPreview(context, host, onOpen: onTap);
        },
        child: _HostCardFace(host: host, nameLimit: nameLimit),
      ),
    );
  }
}

/// The bigger card from a long press: same data, more of the name, and a
/// button to the profile.
Future<void> showUserHostPreview(
  BuildContext context,
  DemoUserHost host, {
  VoidCallback? onOpen,
}) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black54,
    builder: (dialogContext) {
      final width = math.min(
        MediaQuery.sizeOf(dialogContext).width * 0.8,
        340.0,
      );
      return Center(
        child: SizedBox(
          width: width,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              GestureDetector(
                onTap: () {
                  Navigator.pop(dialogContext);
                  onOpen?.call();
                },
                child: _HostPreviewFace(host: host),
              ),
              if (onOpen != null) ...[
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: userAmber,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    onPressed: () {
                      Navigator.pop(dialogContext);
                      onOpen();
                    },
                    child: Text(tr('View profile', 'Lihat profil')),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    },
  );
}

/// The long-press card: only the photo, the name (up to 25 characters, on
/// two lines if needed), the age and the city, in a calm, readable size.
class _HostPreviewFace extends StatelessWidget {
  const _HostPreviewFace({required this.host});

  final DemoUserHost host;

  @override
  Widget build(BuildContext context) {
    final name = UserHostCard.shortName(
      host.name,
      UserHostCard.previewNameLimit,
    );
    return AspectRatio(
      aspectRatio: 0.8,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: Stack(
          fit: StackFit.expand,
          children: [
            ProfilePhotoImage(url: host.imageUrl, gender: host.gender),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: [0.5, 1],
                  colors: [Color(0x00000000), Color(0xCC000000)],
                ),
              ),
            ),
            Positioned(
              left: 18,
              right: 18,
              bottom: 18,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      height: 1.2,
                    ),
                  ),
                  if (host.age > 0) ...[
                    const SizedBox(height: 4),
                    Text(
                      tr('${host.age} years', '${host.age} tahun'),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      const Icon(
                        Icons.location_on_outlined,
                        size: 15,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 3),
                      Flexible(
                        child: Text(
                          host.city,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HostCardFace extends StatelessWidget {
  const _HostCardFace({required this.host, required this.nameLimit});

  final DemoUserHost host;
  final int nameLimit;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // Everything grows and shrinks with the card: 170 wide is 1.0.
        final scale = (constraints.maxWidth / 170).clamp(0.62, 2.0);
        final name = UserHostCard.shortName(host.name, nameLimit);
        final titleStyle = TextStyle(
          color: Colors.white,
          fontSize: 19 * scale,
          fontWeight: FontWeight.w800,
          height: 1.15,
          shadows: const [Shadow(color: Color(0x66000000), blurRadius: 6)],
        );
        final inset = 10 * scale;
        return AspectRatio(
          aspectRatio: 0.72,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22 * scale),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x1F000000),
                  blurRadius: 12,
                  offset: Offset(0, 6),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(22 * scale),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // No photo yet, or it fails to load: a soft placeholder.
                  ProfilePhotoImage(url: host.imageUrl, gender: host.gender),
                  // Shades so white text and badges read on any photo.
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: [0, 0.28, 0.55, 1],
                        colors: [
                          Color(0x59000000),
                          Color(0x00000000),
                          Color(0x00000000),
                          Color(0xB3000000),
                        ],
                      ),
                    ),
                  ),
                  Positioned(
                    top: inset,
                    left: inset,
                    right: inset + 40 * scale,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _OnlinePill(online: host.isOnline, scale: scale),
                            if (UserGenderBadge.hasIcon(host.gender)) ...[
                              SizedBox(width: 6 * scale),
                              UserGenderBadge(
                                gender: host.gender,
                                size: 30 * scale,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    top: inset,
                    right: inset,
                    child: UserFlagBadge(
                      countryCode: host.countryCode,
                      size: 36 * scale,
                      borderWidth: 2.5 * scale,
                      innerPadding: 0,
                    ),
                  ),
                  Positioned(
                    left: inset + 2 * scale,
                    right: inset + 50 * scale,
                    bottom: inset + 2 * scale,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // The age stays whole; only the name may shrink.
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: titleStyle,
                              ),
                            ),
                            if (host.age > 0)
                              Text(', ${host.age}', style: titleStyle),
                          ],
                        ),
                        SizedBox(height: 3 * scale),
                        Row(
                          children: [
                            Icon(
                              Icons.location_on_outlined,
                              size: 14 * scale,
                              color: Colors.white,
                            ),
                            SizedBox(width: 3 * scale),
                            Flexible(
                              child: Text(
                                host.city,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.92),
                                  fontSize: 13 * scale,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Positioned(
                    right: inset - 2 * scale,
                    bottom: inset - 2 * scale,
                    child: _UserTierBadge(
                      label: host.tierLabel,
                      size: 50 * scale,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// "Online" or "Offline" on a dark pill; follows the talent's status live.
class _OnlinePill extends StatelessWidget {
  const _OnlinePill({required this.online, required this.scale});

  final bool online;
  final double scale;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: 10 * scale,
        vertical: 5 * scale,
      ),
      decoration: BoxDecoration(
        color: const Color(0x8C2A211C),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8 * scale,
            height: 8 * scale,
            decoration: BoxDecoration(
              color: online ? const Color(0xFF4ADE80) : const Color(0xFFB8B0A8),
              shape: BoxShape.circle,
            ),
          ),
          SizedBox(width: 5 * scale),
          Text(
            online ? 'Online' : 'Offline',
            style: TextStyle(
              color: Colors.white,
              fontSize: 13 * scale,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

/// A male or female symbol on a soft coloured circle.
class UserGenderBadge extends StatelessWidget {
  const UserGenderBadge({super.key, required this.gender, this.size = 30});

  final String gender;
  final double size;

  static bool _isMale(String gender) => gender.trim().toLowerCase() == 'male';
  static bool _isFemale(String gender) =>
      gender.trim().toLowerCase() == 'female';

  /// Only male and female get a symbol; other or empty shows nothing.
  static bool hasIcon(String gender) => _isMale(gender) || _isFemale(gender);

  @override
  Widget build(BuildContext context) {
    final isMale = _isMale(gender);
    return Semantics(
      label: isMale ? tr('Male', 'Pria') : tr('Female', 'Wanita'),
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: isMale ? const Color(0xE65B9BE0) : const Color(0xE6D9779F),
          shape: BoxShape.circle,
        ),
        child: Icon(
          isMale ? Icons.male_rounded : Icons.female_rounded,
          size: size * 0.62,
          color: Colors.white,
        ),
      ),
    );
  }
}

class _BottomNavItem {
  const _BottomNavItem({
    required this.icon,
    required this.label,
    required this.route,
  });

  final IconData icon;
  final String label;
  final String route;
}

class _UserTierBadge extends StatelessWidget {
  const _UserTierBadge({required this.label, this.size = 64});

  final String label;
  final double size;

  @override
  Widget build(BuildContext context) {
    final assetPath = _TierAssetResolver.assetPathFor(label);
    if (assetPath == null) {
      return const SizedBox.shrink();
    }

    return SizedBox(
      width: size,
      height: size,
      child: Image.asset(
        assetPath,
        fit: BoxFit.contain,
        alignment: Alignment.center,
        filterQuality: FilterQuality.high,
        gaplessPlayback: true,
      ),
    );
  }
}

class _FlagCodeFallback extends StatelessWidget {
  const _FlagCodeFallback({required this.countryCode});

  final String countryCode;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0xFFF4EFE7),
      child: Center(
        // Unknown country: a neutral globe instead of a guessed flag.
        child: countryCode.trim().isEmpty
            ? const Icon(Icons.public_rounded, color: Color(0xFF8E8780))
            : Text(
                countryCode.trim().toUpperCase(),
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF5F554B),
                ),
              ),
      ),
    );
  }
}

class _TierAssetResolver {
  static String? assetPathFor(String label) => TierStyle.maybeOf(label)?.asset;
}

/// The default photo for someone without one: blue for men, pink for
/// women. Anyone else keeps the soft brown placeholder.
class DefaultProfilePhoto {
  DefaultProfilePhoto._();

  static const male = 'assets/avatars/default_male.jpg';
  static const female = 'assets/avatars/default_female.jpg';

  static String? assetFor(String gender) =>
      switch (gender.trim().toLowerCase()) {
        'male' || 'pria' || 'laki-laki' || 'm' => male,
        'female' || 'wanita' || 'perempuan' || 'f' => female,
        _ => null,
      };
}

/// [url] filled in, or the default photo for [gender] when there is none or
/// it cannot be loaded.
class ProfilePhotoImage extends StatelessWidget {
  const ProfilePhotoImage({super.key, required this.url, this.gender = ''});

  final String url;
  final String gender;

  @override
  Widget build(BuildContext context) {
    final placeholder = _HostPhotoPlaceholder(gender: gender);
    if (url.trim().isEmpty) {
      return placeholder;
    }
    return Image.network(
      url,
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      errorBuilder: (_, _, _) => placeholder,
    );
  }
}

class _HostPhotoPlaceholder extends StatelessWidget {
  const _HostPhotoPlaceholder({this.gender = ''});

  final String gender;

  @override
  Widget build(BuildContext context) {
    final asset = DefaultProfilePhoto.assetFor(gender);
    if (asset != null) {
      return Image.asset(
        asset,
        key: ValueKey(asset),
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
      );
    }
    return const DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFCDB091), Color(0xFF8E6E53)],
        ),
      ),
      child: FractionallySizedBox(
        widthFactor: 0.9,
        alignment: Alignment.bottomCenter,
        child: FittedBox(
          fit: BoxFit.contain,
          alignment: Alignment.bottomCenter,
          child: Icon(Icons.person_rounded, color: Color(0x66F3E6D6)),
        ),
      ),
    );
  }
}
