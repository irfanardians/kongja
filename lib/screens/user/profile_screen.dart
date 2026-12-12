// Flutter translation of cocoa/src/app/pages/Profile.tsx
//
// Semua aksi (chat, voice, video, favorite, meet offline, payment) harus terhubung ke backend.
// Gunakan Provider/Bloc untuk state management dan koneksi API.
//
// Contoh endpoint:
// - GET /profile/:id
// - POST /favorite
// - POST /payment
//
// Komponen reusable (PhotoGallery, MeetOfflineModal, dsb) dibuat di folder components terpisah.
//
// Untuk pengembangan backend, pastikan response sesuai kebutuhan UI.

import '../shared/tier_style.dart';
import '../shared/coin_text.dart';
import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:kongja/core/utils/country_code.dart';
import 'package:flutter/material.dart';

import '../../core/services/review_service.dart';
import '../shared/talent_reviews_card.dart';

import '../../core/services/auth_service.dart';
import '../shared/session_billing.dart';
import '../../core/services/chat_room_clock.dart';
import '../../core/services/chat_service.dart';
import '../../core/services/meet_booking_service.dart';
import '../../core/services/talent_availability_service.dart';
import '../../core/services/telephone_session_service.dart';
import '../../core/services/talent_public_profile_service.dart';
import '../../core/services/user_wallet_service.dart';
import '../../core/services/video_session_service.dart';
import '../../shared/demo_schedule_store.dart';
import '../shared/loading_splash.dart';
import '../shared/telephone_session_screen.dart';
import '../shared/video_session_screen.dart';
import 'chat_screen.dart';
import 'user_ui_shared.dart';
import '../../core/services/favorite_service.dart';
import '../../core/l10n/app_language.dart';
import '../shared/skeleton.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({Key? key}) : super(key: key);

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  DemoUserHost? _host;
  String? _talentAccountId;
  bool _didReadRouteArguments = false;
  bool _isLoadingTalentProfile = false;
  int _currentBalance = 0;
  StreamSubscription<TalentPresenceChange>? _presenceSub;
  ReceivedReviews _reviews = ReceivedReviews.empty;
  bool _isLoadingReviews = false;

  /// Set while the talent cannot take a new session (another user, meetup).
  String? _sessionBlockReason;

  DemoUserHost get host => _host ?? emptyUserHost;

  @override
  void initState() {
    super.initState();
    // Keep this talent's online badge live while the profile is open.
    _presenceSub = ChatService.realtime.talentPresenceStream.listen((change) {
      if (change.accountId == _talentAccountId) {
        _loadTalentProfile(forceRefresh: true);
      }
    });
    FavoriteService.likedIds.addListener(_likesChanged);
    FavoriteService.loadIds().catchError((_) {});
  }

  void _likesChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  bool get isFavorite =>
      FavoriteService.isLiked(_talentAccountId ?? host.accountId);

  /// The heart: a like stays until it is tapped again.
  Future<void> _toggleFavorite() async {
    final liked = !isFavorite;
    try {
      await FavoriteService.setLiked(
        (_talentAccountId ?? host.accountId).trim(),
        liked,
      );
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 2),
            content: Text(
              liked
                  ? tr(
                      '${host.name} added to Favorites',
                      '${host.name} ditambahkan ke Favorit',
                    )
                  : tr(
                      '${host.name} removed from Favorites',
                      '${host.name} dihapus dari Favorit',
                    ),
            ),
          ),
        );
    } catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error is AuthServiceException
                ? error.message
                : tr(
                    'The like was not saved. Please try again.',
                    'Tanda suka belum tersimpan. Coba lagi.',
                  ),
          ),
        ),
      );
    }
  }

  @override
  void dispose() {
    _presenceSub?.cancel();
    FavoriteService.likedIds.removeListener(_likesChanged);
    super.dispose();
  }

  /// Badges beside the tier: never the tier or a language again (the card
  /// from Home carries both while the profile loads).
  List<String> get _extraBadges {
    final skip = {
      host.tierLabel.trim().toLowerCase(),
      for (final language in host.languages) language.trim().toLowerCase(),
    };
    return [
      for (final badge in host.badges)
        if (!skip.contains(badge.trim().toLowerCase())) badge,
    ];
  }

  /// Services the talent's tier closes (chat, voice, video, meet) and why,
  /// as the server says. Null until known.
  Map<String, String>? _closedServices;

  /// Why [service] cannot be ordered now, or null when it can.
  String? _closedReason(String service) => _closedServices?[service];

  String _closedLabel(String reason) => reason == 'quota_full'
      ? tr('Fully booked', 'Kuota penuh')
      : tr('Not available', 'Tidak tersedia');

  bool get _isMeetLocked {
    final closed = _closedServices;
    if (closed != null) {
      return closed.containsKey('meet');
    }
    // Before the server answers: Bronze has no meetups.
    final normalizedTier = host.tierLabel.trim().toLowerCase();
    return normalizedTier == 'bronze' || normalizedTier == 'basic';
  }

  /// Voice and video cards: the price, or why they are closed.
  String _mediaSubtitle(String service) {
    final reason = _closedReason(service);
    return reason == null ? _priceLabel(service) : _closedLabel(reason);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_didReadRouteArguments) {
      return;
    }
    _didReadRouteArguments = true;

    final routeHost = ModalRoute.of(context)?.settings.arguments;
    if (routeHost is DemoUserHost) {
      _host = routeHost;
      final accountId = routeHost.accountId.trim();
      if (accountId.isNotEmpty) {
        _talentAccountId = accountId;
        _loadTalentProfile();
        _loadReviews();
      }
    }

    final cachedBalance = UserWalletService.peekCachedAvailableCoinBalance();
    if (cachedBalance != null) {
      _currentBalance = cachedBalance;
    }
    _loadWalletBalance(forceRefresh: cachedBalance != null);
  }

  Future<void> _loadWalletBalance({bool forceRefresh = false}) async {
    try {
      final balance = await UserWalletService.getAvailableCoinBalance(
        forceRefresh: forceRefresh,
      );
      if (!mounted) {
        return;
      }

      setState(() {
        _currentBalance = balance;
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
    }
  }

  Future<void> _loadReviews() async {
    final accountId = _talentAccountId;
    if (accountId == null || accountId.isEmpty) {
      return;
    }
    setState(() => _isLoadingReviews = true);
    try {
      final reviews = await ReviewService.getTalentReviews(accountId);
      if (mounted) {
        setState(() => _reviews = reviews);
      }
    } catch (_) {
      // The rest of the profile still works; the card says there are none.
    } finally {
      if (mounted) {
        setState(() => _isLoadingReviews = false);
      }
    }
  }

  Future<void> _loadTalentProfile({bool forceRefresh = false}) async {
    final accountId = _talentAccountId;
    if (accountId == null || accountId.isEmpty || _isLoadingTalentProfile) {
      return;
    }

    setState(() => _isLoadingTalentProfile = true);
    try {
      final profile = await TalentPublicProfileService.getTalentProfile(
        accountId,
        forceRefresh: forceRefresh,
      );
      if (!mounted) {
        return;
      }

      setState(() {
        _host = _mapProfileToHost(profile, fallbackHost: _host);
        _closedServices = profile.unavailableServices;
        _isLoadingTalentProfile = false;
      });
      final blockReason =
          await TalentPublicProfileService.getSessionBlockReason(accountId);
      if (mounted) {
        setState(() => _sessionBlockReason = blockReason);
      }
    } on TalentPublicProfileException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _isLoadingTalentProfile = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _isLoadingTalentProfile = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Failed to load the talent profile: $error',
              'Gagal memuat profil talent: $error',
            ),
          ),
        ),
      );
    }
  }

  DemoUserHost _mapProfileToHost(
    TalentPublicProfileData profile, {
    DemoUserHost? fallbackHost,
  }) {
    final description = profile.bio.trim().isNotEmpty
        ? profile.bio.trim()
        : fallbackHost?.description ?? tr('Ready to connect', 'Siap terhubung');
    final tierLabel = _tierLabel(profile.level);
    final badges = _buildBadges(
      tierLabel: tierLabel,
      verificationStatus: profile.verificationStatus,
      specialties: profile.specialties,
      languages: profile.languages,
    );
    final portfolio = profile.portfolioUrls.isNotEmpty
        ? profile.portfolioUrls
        : fallbackHost?.portfolio ?? const [];
    final location = [
      profile.city,
      profile.country,
    ].where((item) => item.trim().isNotEmpty).join(', ');
    final servicePrices = profile.servicePrices.isNotEmpty
        ? profile.servicePrices
        : fallbackHost?.servicePrices ?? const {};

    return DemoUserHost(
      id: profile.accountId.hashCode,
      accountId: profile.accountId,
      name: profile.stageName.trim().isNotEmpty
          ? profile.stageName.trim()
          : profile.displayName,
      age: profile.age,
      city: profile.city,
      countryCode: countryCodeFor(
        code: profile.countryCode,
        country: profile.country,
      ),
      description: profile.specialties.isNotEmpty
          ? profile.specialties.take(2).join(' • ')
          : description,
      imageUrl: profile.avatarUrl.isNotEmpty
          ? profile.avatarUrl
          : (fallbackHost?.imageUrl ?? ''),
      pricePerMin: _priceForService('chat', servicePrices) ?? 0,
      tierLabel: tierLabel,
      rating: profile.rating,
      reviewCount: profile.reviewCount,
      badges: badges,
      portfolio: portfolio,
      isOnline: profile.isOnline,
      location: location.isNotEmpty
          ? location
          : (fallbackHost?.location ??
                tr('Unknown location', 'Lokasi tidak diketahui')),
      biography: profile.bio.trim().isNotEmpty
          ? profile.bio.trim()
          : (fallbackHost?.biography ?? description),
      languages: profile.languages,
      specialties: profile.specialties,
      servicePrices: servicePrices,
    );
  }

  List<String> _buildBadges({
    required String tierLabel,
    required String verificationStatus,
    required List<String> specialties,
    required List<String> languages,
  }) {
    // The tier has its own row above the languages, so it is not a badge.
    final badges = <String>[];
    if (verificationStatus.trim().isNotEmpty && verificationStatus != 'draft') {
      badges.add(_capitalize(verificationStatus));
    }
    return badges.toSet().toList(growable: false);
  }

  String _capitalize(String value) {
    if (value.isEmpty) {
      return value;
    }
    return '${value[0].toUpperCase()}${value.substring(1)}';
  }

  String _tierLabel(String level) {
    final normalized = level.trim();
    if (normalized.isEmpty) {
      return tr('Basic', 'Dasar');
    }
    return _capitalize(normalized);
  }

  /// The configured tier price, or null when the admin has not set one.
  int? _priceForService(String serviceType, Map<String, int> prices) {
    final amount = prices[serviceType.trim().toLowerCase()];
    return amount != null && amount > 0 ? amount : null;
  }

  String _priceLabel(String serviceType) {
    final amount = _priceForService(serviceType, host.servicePrices);
    return amount == null
        ? tr('No price set yet', 'Harga belum diatur')
        : tr('🪙 $amount / hour', '🪙 $amount / jam');
  }

  String _formatCoinBalance(int value) {
    final digits = value.abs().toString();
    final buffer = StringBuffer();

    for (var index = 0; index < digits.length; index += 1) {
      final remaining = digits.length - index;
      buffer.write(digits[index]);
      if (remaining > 1 && remaining % 3 == 1) {
        buffer.write(',');
      }
    }

    final formatted = buffer.toString();
    return value < 0 ? '-$formatted' : formatted;
  }

  Future<void> _openPhotoGallery(int initialIndex) async {
    final pageController = PageController(initialPage: initialIndex);
    int currentIndex = initialIndex;

    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: tr('Photo gallery', 'Galeri foto'),
      barrierColor: Colors.black.withValues(alpha: 0.94),
      pageBuilder: (context, _, __) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return SafeArea(
              child: Stack(
                children: [
                  Center(
                    child: PageView.builder(
                      controller: pageController,
                      itemCount: host.portfolio.length,
                      onPageChanged: (index) =>
                          setModalState(() => currentIndex = index),
                      itemBuilder: (context, index) {
                        return InteractiveViewer(
                          minScale: 1,
                          maxScale: 4,
                          child: Center(
                            child: Image.network(
                              host.portfolio[index],
                              fit: BoxFit.contain,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  Positioned(
                    top: 12,
                    left: 16,
                    right: 16,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '${currentIndex + 1} / ${host.portfolio.length}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.pop(context),
                          icon: const Icon(
                            Icons.close_rounded,
                            color: Colors.white,
                            size: 30,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );

    pageController.dispose();
  }

  /// Before ordering a chat, checks for an open chat with this talent and
  /// lets the user continue it or end it first.
  Future<void> _startChatSession() async {
    final talentAccountId = (_talentAccountId ?? host.accountId).trim();
    ChatSessionSummary? open;
    ChatRoomClock? clock;

    if (talentAccountId.isNotEmpty) {
      try {
        await AppLoadingOverlay.of(context).run(() async {
          final sessions = await ChatService.getChatSessions(
            forceRefresh: true,
          );
          for (final session in sessions) {
            if (session.counterpartAccountId != talentAccountId) {
              continue;
            }
            final status = session.status.toLowerCase();
            if (status == 'pending' ||
                (status == 'confirmed' && session.isActiveNow)) {
              open = session;
              break;
            }
          }
          if (open != null) {
            await ChatService.refreshRoom(open!.roomId);
            clock = ChatService.roomClock(open!.roomId).value;
          }
        }, message: tr('Checking sessions...', 'Memeriksa sesi...'));
      } catch (_) {
        // Could not check: carry on, the server still guards the order.
      }
    }
    if (!mounted) {
      return;
    }
    final openChat = open;
    if (openChat == null || clock?.isClosed == true) {
      await _showPaymentSheet('chat');
      return;
    }

    final canFinish = clock?.canFinish == true;
    final choice = await showDialog<OpenPackageChoice>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Chat still open', 'Obrolan masih berjalan')),
        content: Text(
          canFinish
              ? tr(
                  'You still have an open chat with ${host.name}. Continue it, or end it first and start a new paid session.',
                  'Anda masih punya obrolan yang berjalan dengan ${host.name}. Lanjutkan obrolan itu, atau akhiri dulu lalu mulai sesi berbayar baru.',
                )
              : tr(
                  'You still have an open chat with ${host.name}. Continue it first.',
                  'Anda masih punya obrolan yang berjalan dengan ${host.name}. Lanjutkan obrolan itu dulu.',
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('Cancel', 'Batal')),
          ),
          if (canFinish)
            TextButton(
              onPressed: () =>
                  Navigator.pop(context, OpenPackageChoice.endAndStartNew),
              child: Text(tr('End & start new', 'Akhiri & mulai baru')),
            ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(context, OpenPackageChoice.continueSession),
            child: Text(tr('Continue', 'Lanjutkan')),
          ),
        ],
      ),
    );
    if (!mounted || choice == null) {
      return;
    }

    if (choice == OpenPackageChoice.continueSession) {
      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: '/chat-session'),
          builder: (context) => ChatScreen(host: host, session: openChat),
        ),
      );
      return;
    }

    try {
      await AppLoadingOverlay.of(context).run(
        () => ChatService.finishChat(openChat.roomId),
        message: tr(
          'Ending the previous session...',
          'Mengakhiri sesi sebelumnya...',
        ),
      );
    } on AuthServiceException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.message)));
      }
      return;
    }
    if (mounted) {
      await _showPaymentSheet('chat');
    }
  }

  /// Before showing a price, checks for a package with time left with this
  /// talent and lets the user continue it or finish it first.
  Future<void> _startMediaSession(String type) async {
    final isVideo = type == 'video';
    final talentAccountId = (_talentAccountId ?? host.accountId).trim();
    TelephoneSessionListItem? open;

    if (talentAccountId.isNotEmpty) {
      try {
        final sessions = await AppLoadingOverlay.of(context).run(
          () => isVideo
              ? VideoSessionService.getVideoSessions(forceRefresh: true)
              : TelephoneSessionService.getSessions(forceRefresh: true),
          message: tr('Checking sessions...', 'Memeriksa sesi...'),
        );
        open = findOpenPackage(sessions, talentAccountId);
      } catch (_) {
        // Could not check: carry on, the server still reuses an open session.
      }
    }
    if (!mounted) {
      return;
    }
    if (open == null) {
      await _showPaymentSheet(type);
      return;
    }

    final choice = await askAboutOpenPackage(
      context,
      session: open,
      isVideo: isVideo,
    );
    if (!mounted || choice == null) {
      return;
    }

    if (choice == OpenPackageChoice.continueSession) {
      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (context) => isVideo
              ? VideoSessionScreen(
                  roomId: open!.roomId,
                  fallbackPeerName: host.name,
                  fallbackPeerAvatar: host.imageUrl,
                )
              : TelephoneSessionScreen(
                  roomId: open!.roomId,
                  fallbackPeerName: host.name,
                  fallbackPeerAvatar: host.imageUrl,
                ),
        ),
      );
      return;
    }

    final roomId = open.roomId;
    try {
      await AppLoadingOverlay.of(context).run(
        () => isVideo
            ? VideoSessionService.endTransaction(roomId)
            : TelephoneSessionService.endTransaction(roomId),
        message: tr(
          'Ending the previous session...',
          'Mengakhiri sesi sebelumnya...',
        ),
      );
    } on NotEnoughCoinsException {
      if (mounted) {
        await showNotEnoughCoinsDialog(context);
      }
    } on AuthServiceException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.message)));
      }
      return;
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr(
                'Failed to end the session: $error',
                'Gagal mengakhiri sesi: $error',
              ),
            ),
          ),
        );
      }
      return;
    }
    if (mounted) {
      await _showPaymentSheet(type);
    }
  }

  Future<void> _showPaymentSheet(String type) async {
    // Always the real balance from the server, never a stale one.
    await AppLoadingOverlay.of(context).run(
      () => _loadWalletBalance(forceRefresh: true),
      message: tr('Checking your balance...', 'Memeriksa saldo...'),
    );
    if (!mounted) {
      return;
    }
    final servicePrice = _priceForService(type, host.servicePrices);
    final notEnoughCoins =
        !UserWalletService.isFreeCoinMode &&
        servicePrice != null &&
        _currentBalance < servicePrice;
    final title = type == 'chat'
        ? tr('Start Chat', 'Mulai Obrolan')
        : type == 'voice'
        ? tr('Start Voice Call', 'Mulai Telepon')
        : type == 'video'
        ? tr('Start Video Call', 'Mulai Panggilan video')
        : tr('Start Meet', 'Mulai Pertemuan');

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (context) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                type == 'chat'
                    ? tr(
                        'You will be charged based on the talent chat tier pricing',
                        'Biaya mengikuti harga obrolan sesuai tingkat talent',
                      )
                    : type == 'voice'
                    ? tr(
                        'You will be charged based on the talent voice tier pricing',
                        'Biaya mengikuti harga telepon sesuai tingkat talent',
                      )
                    : type == 'video'
                    ? tr(
                        'You will be charged based on the talent video tier pricing',
                        'Biaya mengikuti harga panggilan video sesuai tingkat talent',
                      )
                    : tr(
                        'You will be charged based on the talent meet tier pricing',
                        'Biaya mengikuti harga pertemuan sesuai tingkat talent',
                      ),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Color(0xFF817A74)),
              ),
              const SizedBox(height: 18),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFFFFF6EA), Color(0xFFFFEBD9)],
                  ),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Column(
                  children: [
                    Text(
                      tr('Current Balance', 'Saldo Saat Ini'),
                      style: TextStyle(color: Color(0xFF817A74)),
                    ),
                    const SizedBox(height: 4),
                    CoinText(
                      '🪙 ${_formatCoinBalance(_currentBalance)}',
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 12),
                    CoinText(
                      servicePrice == null
                          ? tr('No price set yet', 'Harga belum diatur')
                          : tr(
                              'Rate: 🪙 $servicePrice / hour',
                              'Tarif: 🪙 $servicePrice / jam',
                            ),
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: userAmberDark,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              if (notEnoughCoins) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFDECEC),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.error_outline_rounded,
                        color: Color(0xFFD54343),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: CoinText(
                          tr(
                            'Not enough coins. You need 🪙 ${servicePrice - _currentBalance} more to start.',
                            'Koin tidak cukup. Kamu butuh 🪙 ${servicePrice - _currentBalance} lagi untuk memulai.',
                          ),
                          style: const TextStyle(
                            color: Color(0xFFB33636),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () async {
                      Navigator.pop(context);
                      await Navigator.pushNamed(this.context, '/topup');
                      await _loadWalletBalance(forceRefresh: true);
                    },
                    icon: const Icon(Icons.add_circle_outline_rounded),
                    label: Text(tr('Top Up Coins', 'Isi Ulang Koin')),
                  ),
                ),
              ] else
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () async {
                      Navigator.pop(context);
                      if (type == 'chat') {
                        final talentAccountId =
                            (_talentAccountId ?? host.accountId).trim();
                        if (talentAccountId.isEmpty) {
                          ScaffoldMessenger.of(this.context).showSnackBar(
                            SnackBar(
                              content: Text(
                                tr(
                                  'Talent ID not found. Try opening this talent\'s profile again.',
                                  'ID talent tidak ditemukan. Coba buka ulang profil talent ini.',
                                ),
                              ),
                            ),
                          );
                          return;
                        }

                        try {
                          final session =
                              await AppLoadingOverlay.of(this.context).run(
                                () => ChatService.createChatRoom(
                                  talentAccountId: talentAccountId,
                                  expectedCoinAmount: servicePrice,
                                ),
                                message: tr(
                                  'Creating the chat room...',
                                  'Membuat ruang obrolan...',
                                ),
                              );
                          if (!mounted) {
                            return;
                          }

                          await Navigator.push(
                            this.context,
                            MaterialPageRoute<void>(
                              builder: (context) =>
                                  ChatScreen(host: host, session: session),
                            ),
                          );
                        } on NotEnoughCoinsException {
                          if (mounted) {
                            await showNotEnoughCoinsDialog(this.context);
                          }
                        } on AuthServiceException catch (error) {
                          if (!mounted) {
                            return;
                          }
                          ScaffoldMessenger.of(this.context).showSnackBar(
                            SnackBar(content: Text(error.message)),
                          );
                        } catch (error) {
                          if (!mounted) {
                            return;
                          }
                          ScaffoldMessenger.of(this.context).showSnackBar(
                            SnackBar(
                              content: Text(
                                tr(
                                  'Failed to create the chat room: $error',
                                  'Gagal membuat ruang obrolan: $error',
                                ),
                              ),
                            ),
                          );
                        }
                      } else if (type == 'voice') {
                        final talentAccountId =
                            (_talentAccountId ?? host.accountId).trim();
                        if (talentAccountId.isEmpty) {
                          ScaffoldMessenger.of(this.context).showSnackBar(
                            SnackBar(
                              content: Text(
                                tr(
                                  'Talent ID not found. Try opening this talent\'s profile again.',
                                  'ID talent tidak ditemukan. Coba buka ulang profil talent ini.',
                                ),
                              ),
                            ),
                          );
                          return;
                        }

                        try {
                          final session =
                              await AppLoadingOverlay.of(this.context).run(
                                () =>
                                    TelephoneSessionService.createOrReuseSession(
                                      talentAccountId: talentAccountId,
                                    ),
                                message: tr(
                                  'Creating the call session...',
                                  'Membuat sesi telepon...',
                                ),
                              );
                          if (!mounted) {
                            return;
                          }

                          final peerName =
                              session.counterpartName.trim().isNotEmpty
                              ? session.counterpartName
                              : host.name;
                          final peerAvatar =
                              session.counterpartAvatarUrl.trim().isNotEmpty
                              ? session.counterpartAvatarUrl
                              : host.imageUrl;

                          await Navigator.push(
                            this.context,
                            MaterialPageRoute<void>(
                              builder: (context) => TelephoneSessionScreen(
                                roomId: session.roomId,
                                fallbackPeerName: peerName,
                                fallbackPeerAvatar: peerAvatar,
                              ),
                            ),
                          );
                        } on NotEnoughCoinsException {
                          if (mounted) {
                            await showNotEnoughCoinsDialog(this.context);
                          }
                        } on AuthServiceException catch (error) {
                          if (!mounted) {
                            return;
                          }
                          ScaffoldMessenger.of(this.context).showSnackBar(
                            SnackBar(content: Text(error.message)),
                          );
                        } catch (error) {
                          if (!mounted) {
                            return;
                          }
                          ScaffoldMessenger.of(this.context).showSnackBar(
                            SnackBar(
                              content: Text(
                                tr(
                                  'Failed to create the call session: $error',
                                  'Gagal membuat sesi telepon: $error',
                                ),
                              ),
                            ),
                          );
                        }
                      } else if (type == 'video') {
                        final talentAccountId =
                            (_talentAccountId ?? host.accountId).trim();
                        if (talentAccountId.isEmpty) {
                          ScaffoldMessenger.of(this.context).showSnackBar(
                            SnackBar(
                              content: Text(
                                tr(
                                  'Talent ID not found. Try opening this talent\'s profile again.',
                                  'ID talent tidak ditemukan. Coba buka ulang profil talent ini.',
                                ),
                              ),
                            ),
                          );
                          return;
                        }

                        try {
                          final session =
                              await AppLoadingOverlay.of(this.context).run(
                                () => VideoSessionService.createSession(
                                  talentAccountId: talentAccountId,
                                ),
                                message: tr(
                                  'Creating the video session...',
                                  'Membuat sesi video...',
                                ),
                              );
                          if (!mounted) {
                            return;
                          }

                          final peerName =
                              session.counterpartName.trim().isNotEmpty
                              ? session.counterpartName
                              : host.name;
                          final peerAvatar =
                              session.counterpartAvatarUrl.trim().isNotEmpty
                              ? session.counterpartAvatarUrl
                              : host.imageUrl;

                          await Navigator.push(
                            this.context,
                            MaterialPageRoute<void>(
                              builder: (context) => VideoSessionScreen(
                                roomId: session.roomId,
                                fallbackPeerName: peerName,
                                fallbackPeerAvatar: peerAvatar,
                              ),
                            ),
                          );
                        } on NotEnoughCoinsException {
                          if (mounted) {
                            await showNotEnoughCoinsDialog(this.context);
                          }
                        } on AuthServiceException catch (error) {
                          if (!mounted) {
                            return;
                          }
                          ScaffoldMessenger.of(this.context).showSnackBar(
                            SnackBar(content: Text(error.message)),
                          );
                        } catch (error) {
                          if (!mounted) {
                            return;
                          }
                          ScaffoldMessenger.of(this.context).showSnackBar(
                            SnackBar(
                              content: Text(
                                tr(
                                  'Failed to create the video session: $error',
                                  'Gagal membuat sesi video: $error',
                                ),
                              ),
                            ),
                          );
                        }
                      } else {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              tr(
                                '$title started with ${host.name} (${type.toLowerCase()})',
                                '$title dimulai dengan ${host.name} (${type.toLowerCase()})',
                              ),
                            ),
                          ),
                        );
                      }
                    },
                    style: FilledButton.styleFrom(
                      backgroundColor: userAmberDark,
                      foregroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(52),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                      ),
                    ),
                    child: Text(tr('Confirm', 'Konfirmasi')),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _handleMeet() async {
    if (_isMeetLocked) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Meetups are closed for Bronze talents. The talent must reach the Silver tier to unlock meetups.',
              'Fitur pertemuan ditutup untuk talent Bronze. Talent harus naik ke tingkat Silver agar fitur pertemuan bisa diakses.',
            ),
          ),
        ),
      );
      return;
    }

    final request = await showModalBottomSheet<DemoMeetRequest>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _MeetOfflineSheet(
        hostName: host.name,
        talentAccountId: (_talentAccountId ?? host.accountId).trim(),
        hostLocation: host.location,
      ),
    );

    if (request == null || !mounted) {
      return;
    }

    demoScheduleStore.addRequest(request);
    _loadWalletBalance(forceRefresh: true);

    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Text(tr('Schedule Request Sent', 'Permintaan Jadwal Terkirim')),
        content: Text(
          tr(
            'Your schedule request has been sent to the talent. Please wait for their response to see whether they accept or decline it.',
            'Permintaan jadwalmu sudah dikirim ke talent. Tunggu jawabannya untuk tahu diterima atau ditolak.',
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            style: FilledButton.styleFrom(backgroundColor: userAmberDark),
            child: Text(tr('OK', 'Oke')),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(child: ProfilePhotoImage(url: host.imageUrl)),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Colors.black.withValues(alpha: 0.25),
                    Colors.transparent,
                    Colors.black.withValues(alpha: 0.55),
                    const Color(0xFF171717),
                  ],
                  stops: const [0, 0.22, 0.5, 0.78],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
              ),
            ),
          ),
          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _glassButton(
                        Icons.chevron_left_rounded,
                        () => Navigator.pop(context),
                      ),
                      Row(
                        children: [
                          _glassButton(
                            isFavorite
                                ? Icons.favorite_rounded
                                : Icons.favorite_border_rounded,
                            _toggleFavorite,
                            active: isFavorite,
                          ),
                          const SizedBox(width: 10),
                          Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              color: host.isOnline
                                  ? const Color(0xFF2FA655)
                                  : const Color(0xFF8C857E),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Center(
                              child: Icon(
                                Icons.circle,
                                size: 14,
                                color: host.isOnline
                                    ? Colors.white
                                    : const Color(0xFFE7E0D7),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // The name sits just below the photo's main part on
                        // every phone; the buttons below stay where they were.
                        SizedBox(
                          height: (MediaQuery.sizeOf(context).height * 0.22)
                              .clamp(120.0, 220.0),
                        ),
                        if (_sessionBlockReason != null)
                          _SessionBusyBanner(message: _sessionBlockReason!),
                        Text(
                          host.age > 0
                              ? '${host.name}, ${host.age}'
                              : host.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: _nameFontSize(host.name),
                            fontWeight: FontWeight.w800,
                            height: 1.15,
                            shadows: _textShadow,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          host.description,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFFF1ECE6),
                            fontSize: 16,
                            height: 1.4,
                            shadows: _textShadow,
                          ),
                        ),
                        // Loading below the name, so the name never jumps.
                        if (_isLoadingTalentProfile)
                          const Padding(
                            padding: EdgeInsets.only(top: 12),
                            child: SkeletonLines(lines: 2, dark: true),
                          ),
                        const SizedBox(height: 16),
                        if (host.tierLabel.trim().isNotEmpty ||
                            host.languages.isNotEmpty ||
                            _extraBadges.isNotEmpty ||
                            host.biography.trim().isNotEmpty)
                          _FrostedPanel(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (host.tierLabel.trim().isNotEmpty ||
                                    _extraBadges.isNotEmpty) ...[
                                  _panelLabel(
                                    Icons.workspace_premium_rounded,
                                    tr('Tier', 'Tingkat'),
                                  ),
                                  const SizedBox(height: 10),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      if (host.tierLabel.trim().isNotEmpty)
                                        _TierChip(level: host.tierLabel),
                                      for (final badge in _extraBadges)
                                        _InfoChip(label: badge, accent: true),
                                    ],
                                  ),
                                ],
                                if (host.languages.isNotEmpty) ...[
                                  if (host.tierLabel.trim().isNotEmpty ||
                                      _extraBadges.isNotEmpty)
                                    const SizedBox(height: 14),
                                  _panelLabel(
                                    Icons.translate_rounded,
                                    tr('Languages', 'Bahasa'),
                                  ),
                                  const SizedBox(height: 10),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: [
                                      for (final language in host.languages)
                                        _InfoChip(label: language),
                                    ],
                                  ),
                                ],
                                if (host.biography.trim().isNotEmpty) ...[
                                  if (host.tierLabel.trim().isNotEmpty ||
                                      host.languages.isNotEmpty ||
                                      _extraBadges.isNotEmpty)
                                    const Padding(
                                      padding: EdgeInsets.symmetric(
                                        vertical: 14,
                                      ),
                                      child: Divider(
                                        height: 1,
                                        color: Color(0x33FFFFFF),
                                      ),
                                    ),
                                  _panelLabel(
                                    Icons.person_outline_rounded,
                                    tr('Biography', 'Biografi'),
                                  ),
                                  const SizedBox(height: 8),
                                  _ExpandableText(text: host.biography.trim()),
                                ],
                              ],
                            ),
                          ),
                        const SizedBox(height: 18),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            onPressed: _closedReason('chat') == null
                                ? _startChatSession
                                : null,
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFFCA6C34),
                              foregroundColor: Colors.white,
                              minimumSize: const Size.fromHeight(54),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(999),
                              ),
                            ),
                            child: CoinText(
                              _closedReason('chat') != null
                                  ? tr(
                                      'Chat • ${_closedLabel(_closedReason('chat')!)}',
                                      'Obrolan • ${_closedLabel(_closedReason('chat')!)}',
                                    )
                                  : _priceForService(
                                          'chat',
                                          host.servicePrices,
                                        ) ==
                                        null
                                  ? tr('Chat Now', 'Obrolan Sekarang')
                                  : tr(
                                      'Chat Now • ${_priceLabel('chat')}',
                                      'Obrolan Sekarang • ${_priceLabel('chat')}',
                                    ),
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 18),
                        Container(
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
                                  const Icon(
                                    Icons.photo_library_outlined,
                                    color: Colors.white,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    tr('Photos', 'Foto'),
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 16,
                                    ),
                                  ),
                                  const Spacer(),
                                  Text(
                                    tr(
                                      '${host.portfolio.length} photos',
                                      '${host.portfolio.length} foto',
                                    ),
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 14),
                              GridView.builder(
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                itemCount: host.portfolio.length,
                                gridDelegate:
                                    const SliverGridDelegateWithFixedCrossAxisCount(
                                      crossAxisCount: 4,
                                      mainAxisSpacing: 8,
                                      crossAxisSpacing: 8,
                                    ),
                                itemBuilder: (context, index) => InkWell(
                                  onTap: () => _openPhotoGallery(index),
                                  borderRadius: BorderRadius.circular(12),
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(12),
                                        child: Image.network(
                                          host.portfolio[index],
                                          fit: BoxFit.cover,
                                        ),
                                      ),
                                      if (index == 0)
                                        Positioned(
                                          right: 6,
                                          bottom: 6,
                                          child: Container(
                                            padding: const EdgeInsets.all(4),
                                            decoration: BoxDecoration(
                                              color: Colors.black.withValues(
                                                alpha: 0.42,
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(999),
                                            ),
                                            child: const Icon(
                                              Icons.zoom_in_rounded,
                                              color: Colors.white,
                                              size: 14,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 18),
                        Row(
                          children: [
                            Flexible(
                              child: AspectRatio(
                                aspectRatio: 0.78,
                                child: _actionCard(
                                  Icons.call_rounded,
                                  tr('Voice', 'Telepon'),
                                  _mediaSubtitle('voice'),
                                  const Color(0xFF31B56A),
                                  () => _startMediaSession('voice'),
                                  showWarning: _closedReason('voice') != null,
                                  disabled: _closedReason('voice') != null,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Flexible(
                              child: AspectRatio(
                                aspectRatio: 0.78,
                                child: _actionCard(
                                  Icons.videocam_rounded,
                                  'Video',
                                  _mediaSubtitle('video'),
                                  const Color(0xFF7A5AF8),
                                  () => _startMediaSession('video'),
                                  showWarning: _closedReason('video') != null,
                                  disabled: _closedReason('video') != null,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Flexible(
                              child: AspectRatio(
                                aspectRatio: 0.78,
                                child: _actionCard(
                                  Icons.location_on_rounded,
                                  tr('Meet', 'Pertemuan'),
                                  _closedReason('meet') != null
                                      ? _closedLabel(_closedReason('meet')!)
                                      : _isMeetLocked
                                      ? tr(
                                          'Silver tier only',
                                          'Khusus tingkat Silver',
                                        )
                                      : _priceLabel('meet'),
                                  const Color(0xFFCA6C34),
                                  _handleMeet,
                                  showWarning: _isMeetLocked,
                                  disabled: _isMeetLocked,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        TalentReviewsCard(
                          reviews: _reviews,
                          isLoading: _isLoadingReviews,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Long names get smaller letters, so most fit on one or two lines.
  double _nameFontSize(String name) {
    final length = name.trim().length;
    if (length <= 14) {
      return 34;
    }
    if (length <= 22) {
      return 29;
    }
    return 25;
  }

  Widget _panelLabel(IconData icon, String text) => Row(
    children: [
      Icon(icon, size: 16, color: const Color(0xFFF3C892)),
      const SizedBox(width: 6),
      Text(
        text,
        style: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w700,
          fontSize: 15,
        ),
      ),
    ],
  );

  Widget _glassButton(
    IconData icon,
    VoidCallback onTap, {
    bool active = false,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.18),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Icon(
          icon,
          color: active ? const Color(0xFFE95A69) : Colors.white,
        ),
      ),
    );
  }

  Widget _actionCard(
    IconData icon,
    String label,
    String subtitle,
    Color accentColor,
    VoidCallback onTap, {
    bool showWarning = false,
    bool disabled = false,
  }) {
    return InkWell(
      onTap: disabled ? null : onTap,
      borderRadius: BorderRadius.circular(18),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Opacity(
            opacity: disabled ? 0.45 : 1,
            child: SizedBox(
              height: 184,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 16,
                ),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      accentColor.withValues(alpha: 0.30),
                      Colors.white.withValues(alpha: 0.10),
                    ],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  ),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.18),
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(icon, color: Colors.white),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      label,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    CoinText(
                      subtitle,
                      textAlign: TextAlign.center,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 11,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (showWarning)
            Positioned(
              top: -4,
              right: -4,
              child: Container(
                width: 18,
                height: 18,
                decoration: const BoxDecoration(
                  color: Color(0xFFE34A57),
                  shape: BoxShape.circle,
                ),
                child: const Center(
                  child: Text(
                    '!',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// "Sedang sesi": the talent is with another user or has a meetup, so new
/// chat, telephone and video orders are refused for now.
class _SessionBusyBanner extends StatelessWidget {
  const _SessionBusyBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFC542).withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: const Color(0xFFFFC542).withValues(alpha: 0.6),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.hourglass_top_rounded,
            color: Color(0xFFFFC542),
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('In a session', 'Sedang sesi'),
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  message,
                  style: const TextStyle(color: Colors.white70, height: 1.3),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MeetOfflineSheet extends StatefulWidget {
  const _MeetOfflineSheet({
    required this.hostName,
    required this.talentAccountId,
    required this.hostLocation,
  });

  final String hostName;
  final String talentAccountId;
  final String hostLocation;

  @override
  State<_MeetOfflineSheet> createState() => _MeetOfflineSheetState();
}

class _MeetOfflineSheetState extends State<_MeetOfflineSheet> {
  static const List<String> _eventTypes = [
    'Date',
    'Kondangan',
    'Acara Keluarga',
    'Reuni',
    'Other',
  ];
  static List<String> get _weekdayLabels => weekdayNamesShortSundayFirst;

  final TextEditingController _meetingAddressController =
      TextEditingController();
  final TextEditingController _landmarkController = TextEditingController();
  final TextEditingController _dressCodeController = TextEditingController();
  final TextEditingController _dressColorController = TextEditingController();
  final TextEditingController _mapsUrlController = TextEditingController();

  /// casual, semi_formal or formal; null until chosen.
  String? _dressStyle;

  String _selectedEventType = _eventTypes.first;
  late DateTime _selectedDate;
  late DateTime _visibleMonth;
  int? _selectedStartHour;
  int? _selectedDuration;
  bool _isLoadingAvailability = false;
  bool _isSubmitting = false;
  bool _noPickupAccepted = false;
  // Hours to coins. Null until loaded.
  Map<int, int>? _prices;

  @override
  void initState() {
    super.initState();
    final earliest = _firstBookableDate;
    _selectedDate =
        demoScheduleStore.firstAvailableDateForHost(
          hostName: widget.hostName,
          talentAccountId: widget.talentAccountId,
          start: earliest,
        ) ??
        earliest;
    _visibleMonth = DateTime(_selectedDate.year, _selectedDate.month);
    _meetingAddressController.text = widget.hostLocation;
    _loadAvailabilityFromBackend();
  }

  Future<void> _loadAvailabilityFromBackend({bool forceRefresh = false}) async {
    final accountId = widget.talentAccountId.trim();
    if (accountId.isEmpty) {
      return;
    }

    setState(() => _isLoadingAvailability = true);
    try {
      final (unavailableDates, prices, _, _) = await (
        TalentAvailabilityService.getUnavailableDatesForTalent(
          accountId,
          forceRefresh: forceRefresh,
        ),
        MeetBookingService.getMeetPrices(accountId),
        demoScheduleStore.loadBookedDates(accountId),
        demoScheduleStore.refresh(),
      ).wait;
      _prices = prices;
      demoScheduleStore.setBackendUnavailableDates(
        talentAccountId: accountId,
        dates: unavailableDates,
      );

      final firstAvailable = demoScheduleStore.firstAvailableDateForHost(
        hostName: widget.hostName,
        talentAccountId: accountId,
        start: _firstBookableDate,
      );
      if (!mounted) {
        return;
      }

      if (firstAvailable != null &&
          demoScheduleStore.isDateLockedForHost(
            hostName: widget.hostName,
            talentAccountId: accountId,
            date: _selectedDate,
          )) {
        setState(() {
          _selectedDate = firstAvailable;
          _visibleMonth = DateTime(firstAvailable.year, firstAvailable.month);
        });
      }
    } catch (_) {
      if (!mounted) {
        return;
      }
    } finally {
      if (mounted) {
        setState(() => _isLoadingAvailability = false);
      }
    }
  }

  @override
  void dispose() {
    _meetingAddressController.dispose();
    _landmarkController.dispose();
    _dressCodeController.dispose();
    _dressColorController.dispose();
    _mapsUrlController.dispose();
    super.dispose();
  }

  List<int> _availableStartHours() {
    if (demoScheduleStore.isDateLockedForHost(
      hostName: widget.hostName,
      talentAccountId: widget.talentAccountId,
      date: _selectedDate,
    )) {
      return const [];
    }

    final hours = <int>[];
    for (var hour = 10; hour <= 17; hour++) {
      if (isMeetStartBookable(_selectedDate, hour) &&
          !demoScheduleStore.hasTimeConflict(
            date: _selectedDate,
            startHour: hour,
            durationHours: 3,
          )) {
        hours.add(hour);
      }
    }
    return hours;
  }

  List<int> _availableDurations() {
    final startHour = _selectedStartHour;
    if (startHour == null) {
      return const [];
    }
    final maxDuration = startHour <= 13 ? 8 : 4;
    return [
      for (var hours = 3; hours <= maxDuration; hours++)
        if ((_prices?.containsKey(hours) ?? false) &&
            !demoScheduleStore.hasTimeConflict(
              date: _selectedDate,
              startHour: startHour,
              durationHours: hours,
            ))
          hours,
    ];
  }

  /// Today while its last start (17:00 WIB) is still 6 hours away, else
  /// tomorrow.
  DateTime get _firstBookableDate {
    final today = normalizeDemoDate(DateTime.now());
    return isMeetStartBookable(today, 17)
        ? today
        : today.add(const Duration(days: 1));
  }

  DateTime get _lastBookableDate =>
      normalizeDemoDate(DateTime.now().add(const Duration(days: 90)));

  bool _canGoToPreviousMonth() {
    final previousMonth = DateTime(_visibleMonth.year, _visibleMonth.month - 1);
    return !previousMonth.isBefore(
      DateTime(_firstBookableDate.year, _firstBookableDate.month),
    );
  }

  bool _canGoToNextMonth() {
    final nextMonth = DateTime(_visibleMonth.year, _visibleMonth.month + 1);
    return !nextMonth.isAfter(
      DateTime(_lastBookableDate.year, _lastBookableDate.month),
    );
  }

  List<_CalendarDayCell> _calendarCells() {
    final firstDayOfMonth = DateTime(
      _visibleMonth.year,
      _visibleMonth.month,
      1,
    );
    final leadingEmptyDays = firstDayOfMonth.weekday % 7;
    final cells = <_CalendarDayCell>[];

    for (var index = 0; index < 42; index++) {
      final dayOffset = index - leadingEmptyDays;
      final date = DateTime(
        _visibleMonth.year,
        _visibleMonth.month,
        1 + dayOffset,
      );
      final normalizedDate = normalizeDemoDate(date);
      final isCurrentMonth = date.month == _visibleMonth.month;
      final isOutOfRange =
          normalizedDate.isBefore(_firstBookableDate) ||
          normalizedDate.isAfter(_lastBookableDate);
      final isHoliday =
          isCurrentMonth &&
          demoScheduleStore.isTalentHoliday(
            hostName: widget.hostName,
            date: normalizedDate,
            talentAccountId: widget.talentAccountId,
          );
      final isBooked =
          isCurrentMonth &&
          !isHoliday &&
          demoScheduleStore.hasActiveBookingOnDate(
            talentAccountId: widget.talentAccountId,
            date: normalizedDate,
          );
      final isSelectable =
          isCurrentMonth && !isOutOfRange && !isHoliday && !isBooked;

      cells.add(
        _CalendarDayCell(
          date: normalizedDate,
          dayNumber: date.day,
          isCurrentMonth: isCurrentMonth,
          isSelectable: isSelectable,
          isHoliday: isHoliday,
          isBooked: isBooked,
          isSelected:
              isCurrentMonth && isSameDemoDate(_selectedDate, normalizedDate),
        ),
      );
    }

    return cells;
  }

  void _selectDate(DateTime date) {
    if (demoScheduleStore.isDateLockedForHost(
      hostName: widget.hostName,
      talentAccountId: widget.talentAccountId,
      date: date,
    )) {
      return;
    }
    setState(() {
      _selectedDate = date;
      _selectedStartHour = null;
      _selectedDuration = null;
    });
  }

  Future<void> _confirmRequest() async {
    if (!_noPickupAccepted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Please confirm that the talent will come to the meeting point by themselves.',
              'Pastikan talent datang sendiri ke titik temu.',
            ),
          ),
        ),
      );
      return;
    }

    if (_meetingAddressController.text.trim().isEmpty ||
        _landmarkController.text.trim().isEmpty ||
        _selectedStartHour == null ||
        _selectedDuration == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Please complete the event type, address, landmark, date, time, and duration first.',
              'Lengkapi dulu jenis acara, alamat, patokan, tanggal, jam dan durasi.',
            ),
          ),
        ),
      );
      return;
    }

    final mapsProblem = meetMapsLinkProblem(_mapsUrlController.text);
    final dressProblem = _dressStyle == null
        ? tr('Choose the type of clothing.', 'Pilih jenis pakaian.')
        : _dressColorController.text.trim().isEmpty
        ? tr(
            'Fill in the dress code colour (write "None" if any colour is fine).',
            'Isi warna dress code (tulis "Tidak ada" jika bebas).',
          )
        : _dressCodeController.text.trim().isEmpty
        ? tr(
            'Fill in the dress code details (write "None" if there are none).',
            'Isi detail dress code (tulis "Tidak ada" jika tidak ada).',
          )
        : null;
    if (mapsProblem != null || dressProblem != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text((mapsProblem ?? dressProblem)!)));
      return;
    }

    if (demoScheduleStore.isDateLockedForHost(
      hostName: widget.hostName,
      talentAccountId: widget.talentAccountId,
      date: _selectedDate,
    )) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'This date is unavailable because the talent is on holiday or another user has already booked it. Please choose a different date.',
              'Tanggal ini tidak tersedia karena talent sedang libur atau sudah dipesan pengguna lain. Silakan pilih tanggal lain.',
            ),
          ),
        ),
      );
      return;
    }

    setState(() => _isSubmitting = true);
    // Real balance check before booking: the server holds the coins at once.
    try {
      final balance = await UserWalletService.getAvailableCoinBalance(
        forceRefresh: true,
      );
      if (!UserWalletService.isFreeCoinMode &&
          balance < _prices![_selectedDuration!]!) {
        if (mounted) {
          setState(() => _isSubmitting = false);
          await showNotEnoughCoinsDialog(context);
        }
        return;
      }
    } catch (_) {
      // Could not read the balance: the server still refuses if it is short.
    }
    if (!mounted) {
      return;
    }
    try {
      final request = await MeetBookingService.create(
        talentAccountId: widget.talentAccountId,
        eventType: _selectedEventType,
        meetingAddress: _meetingAddressController.text.trim(),
        landmark: _landmarkController.text.trim(),
        dressStyle: _dressStyle!,
        dressColor: _dressColorController.text.trim(),
        dressCode: _dressCodeController.text.trim(),
        mapsUrl: _mapsUrlController.text.trim(),
        date: _selectedDate,
        startHour: _selectedStartHour!,
        durationHours: _selectedDuration!,
        expectedCoinAmount: _prices![_selectedDuration!]!,
      );
      if (mounted) {
        Navigator.pop(context, request);
      } else {
        demoScheduleStore.addRequest(request);
      }
    } on NotEnoughCoinsException {
      if (mounted) {
        setState(() => _isSubmitting = false);
        await showNotEnoughCoinsDialog(context);
      }
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _isSubmitting = false);
      // A dialog, because a snackbar would be hidden behind this sheet.
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(tr('Booking failed', 'Pemesanan gagal')),
          content: Text(
            error is AuthServiceException
                ? error.message
                : tr(
                    'Could not reach the server. Please check My Schedule before trying again.',
                    'Server tidak bisa dihubungi. Cek Jadwal Saya dulu sebelum mencoba lagi.',
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('OK', 'Oke')),
            ),
          ],
        ),
      );
      // Show what changed, for example a date someone else just booked.
      if (mounted) {
        await _loadAvailabilityFromBackend(forceRefresh: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final availableStartHours = _availableStartHours();
    final availableDurations = _availableDurations();
    final calendarCells = _calendarCells();
    final monthLabel = _monthLabel(_visibleMonth);

    if (_selectedStartHour != null &&
        !availableStartHours.contains(_selectedStartHour)) {
      _selectedStartHour = null;
      _selectedDuration = null;
    }
    if (_selectedDuration != null &&
        !availableDurations.contains(_selectedDuration)) {
      _selectedDuration = null;
    }

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(bottom: bottomInset),
        child: DraggableScrollableSheet(
          initialChildSize: 0.92,
          minChildSize: 0.72,
          maxChildSize: 0.96,
          expand: false,
          builder: (context, scrollController) {
            return Container(
              decoration: const BoxDecoration(
                color: Color(0xFFFFFBF6),
                borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
              ),
              child: Column(
                children: [
                  const SizedBox(height: 12),
                  Container(
                    width: 56,
                    height: 5,
                    decoration: BoxDecoration(
                      color: const Color(0xFFD7C9B8),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      controller: scrollController,
                      padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    tr('Meet Offline', 'Pertemuan Luring'),
                                    style: TextStyle(
                                      fontSize: 24,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF221A14),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    tr(
                                      'Book a date with ${widget.hostName}',
                                      'Atur jadwal bertemu dengan ${widget.hostName}',
                                    ),
                                    style: const TextStyle(
                                      color: Color(0xFF7D6F64),
                                    ),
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
                        if (_isLoadingAvailability) ...[
                          const SizedBox(height: 12),
                          const SkeletonLines(lines: 2),
                        ],
                        const SizedBox(height: 18),
                        _sheetSectionTitle(
                          Icons.auto_awesome_rounded,
                          tr('Event Type', 'Jenis Acara'),
                        ),
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: const Color(0xFFE8DCCF)),
                          ),
                          child: DropdownButtonHideUnderline(
                            child: DropdownButton<String>(
                              value: _selectedEventType,
                              isExpanded: true,
                              borderRadius: BorderRadius.circular(18),
                              items: _eventTypes
                                  .map(
                                    (type) => DropdownMenuItem<String>(
                                      value: type,
                                      child: Text(
                                        eventTypeLabel(type),
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (value) {
                                if (value == null) {
                                  return;
                                }
                                setState(() => _selectedEventType = value);
                              },
                            ),
                          ),
                        ),
                        const SizedBox(height: 18),
                        _sheetSectionTitle(
                          Icons.location_on_outlined,
                          tr('Meeting Location', 'Lokasi Bertemu'),
                        ),
                        const SizedBox(height: 10),
                        _sheetField(
                          controller: _meetingAddressController,
                          label: tr('Meeting address', 'Alamat pertemuan'),
                          hint: tr(
                            'Enter the full address for the meetup',
                            'Masukkan alamat lengkap untuk pertemuan',
                          ),
                          maxLines: 2,
                        ),
                        const SizedBox(height: 12),
                        _sheetField(
                          controller: _landmarkController,
                          label: tr('Landmark', 'Patokan'),
                          hint: tr(
                            'Example: main lobby entrance or next to the coffee shop',
                            'Contoh: pintu masuk lobi utama atau di samping kedai kopi',
                          ),
                        ),
                        const SizedBox(height: 12),
                        _sheetField(
                          key: const ValueKey('meet-maps-url'),
                          controller: _mapsUrlController,
                          label: tr(
                            'Map location link (required)',
                            'Link lokasi maps (wajib)',
                          ),
                          hint: tr(
                            'Paste a Google Maps link to the meeting point',
                            'Tempel tautan Google Maps ke titik temu',
                          ),
                        ),
                        const SizedBox(height: 12),
                        const SizedBox(height: 6),
                        _sheetSectionTitle(
                          Icons.checkroom_rounded,
                          tr('Dress Code', 'Dress Code'),
                        ),
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: const Color(0xFFE8DCCF)),
                          ),
                          child: DropdownButtonHideUnderline(
                            child: DropdownButton<String>(
                              key: const ValueKey('meet-dress-style'),
                              value: _dressStyle,
                              isExpanded: true,
                              borderRadius: BorderRadius.circular(18),
                              hint: Text(
                                tr(
                                  'Type of clothing (required)',
                                  'Jenis pakaian (wajib)',
                                ),
                              ),
                              items: meetDressStyles
                                  .map(
                                    (style) => DropdownMenuItem<String>(
                                      value: style,
                                      child: Text(
                                        dressStyleLabel(style),
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (value) =>
                                  setState(() => _dressStyle = value),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        _sheetField(
                          key: const ValueKey('meet-dress-color'),
                          controller: _dressColorController,
                          label: tr(
                            'Dress code colour (required)',
                            'Warna dress code (wajib)',
                          ),
                          hint: tr(
                            'Example: black, pastel. Write "None" if any colour is fine.',
                            'Contoh: hitam, pastel. Tulis "Tidak ada" jika bebas.',
                          ),
                        ),
                        const SizedBox(height: 12),
                        _sheetField(
                          key: const ValueKey('meet-dress-detail'),
                          controller: _dressCodeController,
                          label: tr(
                            'Dress code details (required)',
                            'Detail dress code (wajib)',
                          ),
                          hint: tr(
                            'Example: long-sleeved batik, flat shoes. Write "None" if there are none. The talent may decline.',
                            'Contoh: batik lengan panjang, sepatu flat. Tulis "Tidak ada" jika tidak ada. Talent boleh menolak.',
                          ),
                          maxLines: 2,
                        ),
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFF4E5),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: const Color(0xFFF2D4A8)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                tr(
                                  'Choose a public meeting point or the event venue, such as a cafe, restaurant, or the wedding hall. You may not pick the talent up: the talent travels to the meeting point by themselves.',
                                  'Pilih titik temu di tempat umum atau lokasi acara, misalnya kafe, restoran, atau gedung resepsi. Kamu tidak boleh menjemput talent: talent datang sendiri ke titik temu.',
                                ),
                                style: TextStyle(fontSize: 12, height: 1.4),
                              ),
                              CheckboxListTile(
                                value: _noPickupAccepted,
                                onChanged: (value) => setState(
                                  () => _noPickupAccepted = value ?? false,
                                ),
                                contentPadding: EdgeInsets.zero,
                                controlAffinity:
                                    ListTileControlAffinity.leading,
                                dense: true,
                                title: Text(
                                  tr(
                                    'I understand and will not pick the talent up.',
                                    'Saya mengerti dan tidak akan menjemput talent.',
                                  ),
                                  style: TextStyle(fontSize: 12),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 18),
                        _sheetSectionTitle(
                          Icons.calendar_today_rounded,
                          tr('Meeting Calendar', 'Kalender Pertemuan'),
                        ),
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(22),
                            border: Border.all(color: const Color(0xFFE8DCCF)),
                          ),
                          child: Column(
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  IconButton(
                                    onPressed: _canGoToPreviousMonth()
                                        ? () => setState(
                                            () => _visibleMonth = DateTime(
                                              _visibleMonth.year,
                                              _visibleMonth.month - 1,
                                            ),
                                          )
                                        : null,
                                    icon: const Icon(
                                      Icons.chevron_left_rounded,
                                    ),
                                  ),
                                  Text(
                                    monthLabel,
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF2C2018),
                                    ),
                                  ),
                                  IconButton(
                                    onPressed: _canGoToNextMonth()
                                        ? () => setState(
                                            () => _visibleMonth = DateTime(
                                              _visibleMonth.year,
                                              _visibleMonth.month + 1,
                                            ),
                                          )
                                        : null,
                                    icon: const Icon(
                                      Icons.chevron_right_rounded,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 12,
                                runSpacing: 8,
                                alignment: WrapAlignment.center,
                                children: [
                                  _calendarLegend(
                                    const Color(0xFFCA6C34),
                                    tr('Selected', 'Dipilih'),
                                  ),
                                  _calendarLegend(
                                    const Color(0xFFE34A57),
                                    tr('Holiday', 'Libur'),
                                  ),
                                  _calendarLegend(
                                    const Color(0xFFB0B7C3),
                                    tr('Booked', 'Sudah dipesan'),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 14),
                              Row(
                                children: _weekdayLabels
                                    .map(
                                      (label) => Expanded(
                                        child: Center(
                                          child: Text(
                                            label,
                                            style: const TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                              color: Color(0xFF8A7C70),
                                            ),
                                          ),
                                        ),
                                      ),
                                    )
                                    .toList(),
                              ),
                              const SizedBox(height: 10),
                              GridView.builder(
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                itemCount: calendarCells.length,
                                gridDelegate:
                                    const SliverGridDelegateWithFixedCrossAxisCount(
                                      crossAxisCount: 7,
                                      mainAxisSpacing: 8,
                                      crossAxisSpacing: 8,
                                      childAspectRatio: 0.9,
                                    ),
                                itemBuilder: (context, index) {
                                  final cell = calendarCells[index];
                                  return _calendarDayCell(cell);
                                },
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 18),
                        _sheetSectionTitle(
                          Icons.schedule_rounded,
                          tr('Meeting Time', 'Waktu Pertemuan'),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          tr(
                            'Duration rules: the minimum is 3 hours. If you choose a start time after 01:00 PM, the maximum duration is 4 hours. If you choose 01:00 PM or earlier, the duration can be 3 to 8 hours.',
                            'Aturan durasi: minimal 3 jam. Jika jam mulai setelah 13.00, durasi maksimal 4 jam. Jika jam mulai 13.00 atau lebih awal, durasi bisa 3 sampai 8 jam.',
                          ),
                          style: TextStyle(
                            fontSize: 12,
                            color: Color(0xFF7D6F64),
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 12),
                        if (availableStartHours.isEmpty)
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFF1E3),
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Text(
                              demoScheduleStore.isTalentHoliday(
                                    hostName: widget.hostName,
                                    date: _selectedDate,
                                  )
                                  ? tr(
                                      'This date has been marked as a holiday by the talent and cannot be selected.',
                                      'Tanggal ini ditandai libur oleh talent dan tidak bisa dipilih.',
                                    )
                                  : tr(
                                      'This date has already been booked by another user. A talent can only take one booking per date unless that booking is cancelled by the talent.',
                                      'Tanggal ini sudah dipesan pengguna lain. Talent hanya bisa menerima satu pemesanan per tanggal, kecuali pemesanan itu dibatalkan oleh talent.',
                                    ),
                              style: TextStyle(
                                color: userAmberDark,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          )
                        else
                          Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            children: availableStartHours
                                .map(
                                  (hour) => _choiceChip(
                                    label: formatDemoHour(hour),
                                    selected: _selectedStartHour == hour,
                                    onTap: () {
                                      setState(() {
                                        _selectedStartHour = hour;
                                        _selectedDuration = null;
                                      });
                                    },
                                  ),
                                )
                                .toList(),
                          ),
                        const SizedBox(height: 16),
                        _sheetSectionTitle(
                          Icons.timelapse_rounded,
                          tr('Duration', 'Durasi'),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: availableDurations
                              .map(
                                (duration) => _choiceChip(
                                  label: tr('$duration hours', '$duration jam'),
                                  selected: _selectedDuration == duration,
                                  onTap: () => setState(
                                    () => _selectedDuration = duration,
                                  ),
                                ),
                              )
                              .toList(),
                        ),
                        if (!_isLoadingAvailability && _prices == null)
                          TextButton.icon(
                            onPressed: () => _loadAvailabilityFromBackend(
                              forceRefresh: true,
                            ),
                            icon: const Icon(Icons.refresh_rounded),
                            label: Text(
                              tr(
                                'Could not load schedule and prices. Try again',
                                'Jadwal dan harga gagal dimuat. Coba lagi',
                              ),
                            ),
                          )
                        else if (_prices?.isEmpty ?? false)
                          Text(
                            tr(
                              'This talent has no meet price yet, so they cannot be booked.',
                              'Talent ini belum punya harga pertemuan, jadi belum bisa dipesan.',
                            ),
                          ),
                        if (_selectedStartHour != null &&
                            _selectedDuration != null) ...[
                          const SizedBox(height: 18),
                          Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [Color(0xFFFFF5E7), Color(0xFFFFE8CF)],
                              ),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  tr('Request Summary', 'Ringkasan Permintaan'),
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF2C2018),
                                  ),
                                ),
                                const SizedBox(height: 10),
                                _summaryRow(
                                  tr('Event', 'Acara'),
                                  eventTypeLabel(_selectedEventType),
                                ),
                                _summaryRow(
                                  tr('Date', 'Tanggal'),
                                  formatDemoDate(_selectedDate),
                                ),
                                _summaryRow(
                                  tr('Time', 'Jam'),
                                  '${formatDemoHour(_selectedStartHour!)} - ${formatDemoHour(_selectedStartHour! + _selectedDuration!)}',
                                ),
                                _summaryRow(
                                  tr('Duration', 'Durasi'),
                                  tr(
                                    '$_selectedDuration hours',
                                    '$_selectedDuration jam',
                                  ),
                                ),
                                _summaryRow(
                                  tr('Price', 'Harga'),
                                  tr(
                                    '🪙 ${_prices![_selectedDuration!]} coins',
                                    '🪙 ${_prices![_selectedDuration!]} koin',
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  tr(
                                    'Coins are held when you send this request. You get them all back if the talent declines or does not answer within 1 hour, or if an accepted booking is cancelled more than 2 hours before it starts. If you cancel less than 2 hours before the start, all the coins go to the talent, who may already be on the way (if the talent cancels, you always get them back). Otherwise, they go to the talent when you or the talent tap Finish once the booked time is over, or automatically at 00:00 the next day. If something goes wrong, tap Report a problem before 00:00 the next day and the coins stay on hold until an admin decides. Times are in WIB.',
                                    'Koin ditahan saat kamu mengirim permintaan ini. Koin kembali penuh jika talent menolak atau tidak menjawab dalam 1 jam, atau jika pemesanan yang sudah diterima dibatalkan lebih dari 2 jam sebelum mulai. Jika kamu membatalkan kurang dari 2 jam sebelum mulai, semua koin masuk ke talent yang mungkin sudah dalam perjalanan (jika talent yang membatalkan, koin selalu kembali). Selain itu, koin masuk ke talent saat kamu atau talent menekan Selesai setelah waktu pertemuan berakhir, atau otomatis pukul 00.00 keesokan harinya. Jika ada masalah, tekan Laporkan masalah sebelum pukul 00.00 keesokan harinya dan koin tetap ditahan sampai admin memutuskan. Waktu dalam WIB.',
                                  ),
                                  style: TextStyle(fontSize: 12, height: 1.4),
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 22),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            onPressed: _isSubmitting ? null : _confirmRequest,
                            style: FilledButton.styleFrom(
                              backgroundColor: userAmberDark,
                              foregroundColor: Colors.white,
                              minimumSize: const Size.fromHeight(56),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(18),
                              ),
                            ),
                            child: Text(
                              tr(
                                'Confirm Meet Request',
                                'Konfirmasi Permintaan Pertemuan',
                              ),
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _sheetSectionTitle(IconData icon, String title) {
    return Row(
      children: [
        Icon(icon, size: 18, color: const Color(0xFF4C3A2E)),
        const SizedBox(width: 8),
        Text(
          title,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: Color(0xFF221A14),
          ),
        ),
      ],
    );
  }

  Widget _calendarLegend(Color color, String label) {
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
            color: Color(0xFF7D6F64),
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }

  Widget _calendarDayCell(_CalendarDayCell cell) {
    final Color backgroundColor;
    final Color borderColor;
    final Color textColor;

    if (!cell.isCurrentMonth) {
      backgroundColor = const Color(0xFFF8F4EF);
      borderColor = Colors.transparent;
      textColor = const Color(0xFFD1C6BB);
    } else if (cell.isSelected) {
      backgroundColor = userAmberDark;
      borderColor = userAmberDark;
      textColor = Colors.white;
    } else if (cell.isHoliday) {
      backgroundColor = const Color(0xFFFFE6EA);
      borderColor = const Color(0xFFE34A57);
      textColor = const Color(0xFFE34A57);
    } else if (cell.isBooked) {
      backgroundColor = const Color(0xFFF2F4F7);
      borderColor = const Color(0xFFB0B7C3);
      textColor = const Color(0xFF7F8793);
    } else if (!cell.isSelectable) {
      backgroundColor = const Color(0xFFF8F4EF);
      borderColor = const Color(0xFFE8DCCF);
      textColor = const Color(0xFFC4B8AC);
    } else {
      backgroundColor = Colors.white;
      borderColor = const Color(0xFFE8DCCF);
      textColor = const Color(0xFF2C2018);
    }

    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: cell.isSelectable ? () => _selectDate(cell.date) : null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        decoration: BoxDecoration(
          color: backgroundColor,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: borderColor),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              '${cell.dayNumber}',
              style: TextStyle(fontWeight: FontWeight.w800, color: textColor),
            ),
            const SizedBox(height: 4),
            if (cell.isHoliday)
              const _CalendarStatusDot(color: Color(0xFFE34A57))
            else if (cell.isBooked)
              const _CalendarStatusDot(color: Color(0xFF8C95A2))
            else if (cell.isSelected)
              const _CalendarStatusDot(color: Colors.white)
            else
              const SizedBox(height: 6),
          ],
        ),
      ),
    );
  }

  Widget _sheetField({
    Key? key,
    required TextEditingController controller,
    required String label,
    required String hint,
    int maxLines = 1,
  }) {
    return TextField(
      key: key,
      controller: controller,
      maxLines: maxLines,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: Color(0xFFE8DCCF)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: Color(0xFFE8DCCF)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: userAmberDark, width: 1.4),
        ),
      ),
    );
  }

  Widget _choiceChip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: selected ? userAmberDark : Colors.white,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected ? userAmberDark : const Color(0xFFE8DCCF),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.white : const Color(0xFF5B4B3F),
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  Widget _summaryRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          SizedBox(
            width: 92,
            child: Text(
              label,
              style: const TextStyle(color: Color(0xFF7D6F64)),
            ),
          ),
          Expanded(
            child: CoinText(
              value,
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                color: Color(0xFF2C2018),
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _monthLabel(DateTime month) {
    final monthNames = monthNamesFull;
    return '${monthNames[month.month - 1]} ${month.year}';
  }
}

class _CalendarDayCell {
  const _CalendarDayCell({
    required this.date,
    required this.dayNumber,
    required this.isCurrentMonth,
    required this.isSelectable,
    required this.isHoliday,
    required this.isBooked,
    required this.isSelected,
  });

  final DateTime date;
  final int dayNumber;
  final bool isCurrentMonth;
  final bool isSelectable;
  final bool isHoliday;
  final bool isBooked;
  final bool isSelected;
}

class _CalendarStatusDot extends StatelessWidget {
  const _CalendarStatusDot({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 6,
      height: 6,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}

const List<Shadow> _textShadow = [
  Shadow(color: Color(0x99000000), blurRadius: 12, offset: Offset(0, 2)),
];

/// Dark frosted glass: the photo shows through blurred, and text on it stays
/// readable on any photo, bright or dark.
class _FrostedPanel extends StatelessWidget {
  const _FrostedPanel({required this.child});

  final Widget child;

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
          child: child,
        ),
      ),
    );
  }
}

/// The talent's tier: its logo and name on the tier's own colours.
class _TierChip extends StatelessWidget {
  const _TierChip({required this.level});

  final String level;

  @override
  Widget build(BuildContext context) {
    final style = TierStyle.of(level);
    final normalized = level.trim().toLowerCase();
    // Old accounts say "basic": that is Bronze today.
    final name = const {'', 'basic', 'dasar', 'bronze'}.contains(normalized)
        ? 'Bronze'
        : '${normalized[0].toUpperCase()}${normalized.substring(1)}';
    return Container(
      padding: const EdgeInsets.fromLTRB(6, 4, 14, 4),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: style.gradient),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          TierLogo(level: level, size: 26),
          const SizedBox(width: 6),
          Text(
            name,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

/// A language or badge: solid enough to read, never see-through.
class _InfoChip extends StatelessWidget {
  const _InfoChip({required this.label, this.accent = false});

  final String label;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: accent
            ? const Color(0xFFCA6C34).withValues(alpha: 0.9)
            : const Color(0xFFF4E7D4),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: accent ? Colors.white : const Color(0xFF5A3A24),
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// A long biography shows 4 lines first, with "Read more".
class _ExpandableText extends StatefulWidget {
  const _ExpandableText({required this.text});

  final String text;

  @override
  State<_ExpandableText> createState() => _ExpandableTextState();
}

class _ExpandableTextState extends State<_ExpandableText> {
  static const int _lines = 4;
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(
      color: Color(0xFFEDE6DE),
      fontSize: 15,
      height: 1.6,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: TextSpan(text: widget.text, style: style),
          maxLines: _lines,
          textDirection: Directionality.of(context),
        )..layout(maxWidth: constraints.maxWidth);
        final isLong = painter.didExceedMaxLines;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.text,
              style: style,
              maxLines: _expanded ? null : _lines,
              overflow: _expanded ? null : TextOverflow.ellipsis,
            ),
            if (isLong)
              GestureDetector(
                onTap: () => setState(() => _expanded = !_expanded),
                child: Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    _expanded
                        ? tr('Show less', 'Tampilkan lebih sedikit')
                        : tr('Read more', 'Baca selengkapnya'),
                    style: const TextStyle(
                      color: Color(0xFFF3C892),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
