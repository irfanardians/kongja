// Flutter translation of cocoa/src/app/pages/UserProfile.tsx
//
// Semua aksi dan input harus terhubung ke backend.
// Gunakan Provider/Bloc untuk state management dan koneksi API.
//
// Contoh endpoint:
// - GET/PATCH /user
// - POST /logout
//
// Komponen reusable dibuat di folder components terpisah.

import '../shared/coin_text.dart';
import 'package:kongja/core/utils/country_code.dart';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../shared/meet_booking_detail.dart';

import '../shared/logout_flow.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/services/auth_service.dart';
import '../../core/services/user_profile_service.dart';
import '../../core/services/user_wallet_service.dart';
import '../../shared/demo_schedule_store.dart';
import '../shared/loading_splash.dart';
import '../shared/report_problem_dialog.dart';
import '../shared/review_composer_sheet.dart';
import '../../core/services/review_service.dart';
import 'user_ui_shared.dart';
import '../../core/l10n/app_language.dart';
import '../shared/background_permissions_sheet.dart';

class UserProfileScreen extends StatefulWidget {
  const UserProfileScreen({super.key, this.showBottomNav = true});

  final bool showBottomNav;

  @override
  State<UserProfileScreen> createState() => _UserProfileScreenState();
}

class _UserProfileScreenState extends State<UserProfileScreen> {
  /// Reviews this user received from talents. Anonymous both ways.
  ReceivedReviews _receivedReviews = ReceivedReviews.empty;

  List<_AnonymousTalentReview> get _anonymousTalentReviews => [
    for (final review in _receivedReviews.reviews)
      _AnonymousTalentReview(
        animalEmoji: review.emoji,
        alias: tr('Anonymous', 'Anonim'),
        tierLabel: 'Talent',
        rating: review.rating,
        dateLabel: review.ageLabel(),
        comment: review.comment,
      ),
  ];

  List<_ReadyToReviewTalent> _readyToReviewTalents = const [];
  final ImagePicker _imagePicker = ImagePicker();
  UserProfileData? _profile;
  bool _isLoadingProfile = false;
  int _availableCoinBalance = 0;
  int _heldCoinBalance = 0;

  @override
  void initState() {
    super.initState();
    _loadReadyToReview();
    _loadReceivedReviews();
    final cachedBalance = UserWalletService.peekCachedAvailableCoinBalance();
    if (cachedBalance != null) {
      _availableCoinBalance = cachedBalance;
    }
    _heldCoinBalance = UserWalletService.peekCachedHeldCoinBalance() ?? 0;
    _loadProfile();
    _loadWalletBalance();
    demoScheduleStore.coinChanges.addListener(_reloadWalletBalance);
    userTabRouteNotifier.addListener(_onTabChanged);
  }

  void _reloadWalletBalance() => _loadWalletBalance(forceRefresh: true);

  /// The tabs stay alive, so reload the review lists each time this tab opens
  /// (a chat or call may have ended since the last visit).
  void _onTabChanged() {
    if (userTabRouteNotifier.value == '/user-profile') {
      _loadReadyToReview();
      _loadReceivedReviews();
    }
  }

  @override
  void dispose() {
    demoScheduleStore.coinChanges.removeListener(_reloadWalletBalance);
    userTabRouteNotifier.removeListener(_onTabChanged);
    super.dispose();
  }

  Future<void> _loadProfile({bool forceRefresh = false}) async {
    if (_profile == null) {
      setState(() {
        _isLoadingProfile = true;
      });
    }

    try {
      final profile = await UserProfileService.getMyProfile(
        forceRefresh: forceRefresh,
      );
      if (!mounted) {
        return;
      }

      setState(() {
        _profile = profile;
        _isLoadingProfile = false;
      });
    } catch (_) {
      if (!mounted) {
        return;
      }

      setState(() {
        _isLoadingProfile = false;
      });
    }
  }

  Future<void> _loadWalletBalance({bool forceRefresh = false}) async {
    try {
      final balance = await UserWalletService.getAvailableCoinBalance(
        forceRefresh: forceRefresh,
      );
      // Same cached response, so this costs no extra request.
      final heldBalance = await UserWalletService.getHeldCoinBalance();

      if (!mounted) {
        return;
      }

      setState(() {
        _availableCoinBalance = balance;
        _heldCoinBalance = heldBalance;
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
    }
  }

  Future<void> _editProfilePhoto() async {
    final overlayController = AppLoadingOverlay.of(context);
    final scaffoldMessenger = ScaffoldMessenger.of(context);
    final showCameraOption = _supportsCameraOption();

    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) {
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (showCameraOption)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const CircleAvatar(
                      backgroundColor: Color(0xFFFFF1E3),
                      child: Icon(Icons.photo_camera_rounded),
                    ),
                    title: Text(tr('Open Camera', 'Buka Kamera')),
                    subtitle: Text(
                      tr('Take a new profile photo', 'Ambil foto profil baru'),
                    ),
                    onTap: () => Navigator.pop(context, ImageSource.camera),
                  )
                else
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      backgroundColor: Color(0xFFF2ECE4),
                      child: Icon(
                        Icons.photo_camera_rounded,
                        color: Color(0xFF9A8F82),
                      ),
                    ),
                    title: Text(tr('Open Camera', 'Buka Kamera')),
                    subtitle: Text(
                      tr(
                        'For now only available on Android or verified physical devices.',
                        'Sementara hanya tersedia di Android atau perangkat fisik yang sudah diverifikasi.',
                      ),
                    ),
                  ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const CircleAvatar(
                    backgroundColor: Color(0xFFFFF1E3),
                    child: Icon(Icons.photo_library_rounded),
                  ),
                  title: Text(tr('Get from Device', 'Ambil dari Perangkat')),
                  subtitle: Text(
                    tr(
                      'Choose a photo from your device',
                      'Pilih foto dari perangkatmu',
                    ),
                  ),
                  onTap: () => Navigator.pop(context, ImageSource.gallery),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (source == null) {
      return;
    }

    XFile? pickedFile;
    try {
      pickedFile = await _imagePicker.pickImage(
        source: source,
        imageQuality: 88,
      );
    } on PlatformException catch (error) {
      if (!mounted) {
        return;
      }
      scaffoldMessenger.showSnackBar(
        SnackBar(
          content: Text(
            error.message ??
                tr(
                  'Camera or gallery access is not available.',
                  'Akses kamera atau galeri tidak tersedia.',
                ),
          ),
        ),
      );
      return;
    } catch (_) {
      if (!mounted) {
        return;
      }
      scaffoldMessenger.showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Could not open the camera or gallery on this device.',
              'Gagal membuka kamera atau galeri di perangkat ini.',
            ),
          ),
        ),
      );
      return;
    }

    if (pickedFile == null || !mounted) {
      return;
    }

    final selectedFile = pickedFile;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(tr('Confirm Photo Upload', 'Konfirmasi Unggah Foto')),
          content: Text(
            tr(
              'Use this photo as your profile photo?',
              'Gunakan foto ini sebagai foto profil Anda?',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(tr('Cancel', 'Batal')),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(tr('Confirm', 'Konfirmasi')),
            ),
          ],
        );
      },
    );

    if (confirmed != true) {
      return;
    }

    try {
      final updatedProfile = await overlayController.run(
        () => UserProfileService.uploadAvatar(selectedFile.path),
        message: tr(
          'Uploading the profile photo...',
          'Mengunggah foto profil...',
        ),
      );

      if (!mounted) {
        return;
      }

      setState(() {
        _profile = updatedProfile;
      });

      scaffoldMessenger.showSnackBar(
        SnackBar(
          content: Text(
            tr('Profile photo updated.', 'Foto profil berhasil diperbarui.'),
          ),
        ),
      );
    } on AuthServiceException catch (error) {
      if (!mounted) {
        return;
      }
      scaffoldMessenger.showSnackBar(SnackBar(content: Text(error.message)));
    } catch (_) {
      if (!mounted) {
        return;
      }
      scaffoldMessenger.showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Failed to upload the profile photo. Please try again.',
              'Gagal mengunggah foto profil. Coba lagi.',
            ),
          ),
        ),
      );
    }
  }

  bool _supportsCameraOption() {
    if (kIsWeb) {
      return false;
    }

    if (Platform.isAndroid || Platform.isIOS) {
      return true;
    }

    return false;
  }

  Future<void> _openProfilePhotoPreview({required String displayName}) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierColor: Colors.black.withValues(alpha: 0.92),
      builder: (dialogContext) {
        return Dialog.fullscreen(
          backgroundColor: Colors.black,
          child: SafeArea(
            child: Stack(
              children: [
                Center(
                  child: InteractiveViewer(
                    minScale: 1,
                    maxScale: 4,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: _ProfilePhotoFullscreenImage(
                        imageUrl: _profile?.avatarUrl,
                        displayName: displayName,
                        isLoading: _isLoadingProfile,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 12,
                  left: 12,
                  child: IconButton(
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    icon: const Icon(
                      Icons.close_rounded,
                      color: Colors.white,
                      size: 30,
                    ),
                  ),
                ),
                Positioned(
                  right: 24,
                  bottom: 28,
                  left: 24,
                  child: FilledButton.icon(
                    onPressed: () async {
                      Navigator.of(dialogContext).pop();
                      await _editProfilePhoto();
                    },
                    icon: const Icon(Icons.photo_camera_back_rounded),
                    label: Text(tr('Change Photo', 'Ganti Foto')),
                    style: FilledButton.styleFrom(
                      backgroundColor: userAmberDark,
                      foregroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(54),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _handleLogout() => confirmAndLogout(context);

  Future<void> _openTalentReviews() async {
    await _loadReceivedReviews();
    if (!mounted) {
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        final averageRating = _receivedReviews.averageLabel;
        final reviewCount = _receivedReviews.reviewCount;

        return DraggableScrollableSheet(
          initialChildSize: 0.88,
          minChildSize: 0.65,
          maxChildSize: 0.94,
          expand: false,
          builder: (context, scrollController) {
            return Container(
              decoration: const BoxDecoration(
                color: Color(0xFFFFFBF7),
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
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              tr('Talent Reviews', 'Ulasan dari Talent'),
                              style: TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF241B15),
                              ),
                            ),
                            SizedBox(height: 4),
                            Text(
                              tr(
                                'Reviews written by talents are shown anonymously.',
                                'Ulasan dari talent ditampilkan tanpa nama.',
                              ),
                              style: TextStyle(color: Color(0xFF887F79)),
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
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFFFFF3E6), Color(0xFFFFE8D4)],
                      ),
                      borderRadius: BorderRadius.circular(22),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                tr('Average Rating', 'Penilaian Rata-rata'),
                                style: TextStyle(color: Color(0xFF806B57)),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                averageRating,
                                style: const TextStyle(
                                  fontSize: 34,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF2B1F18),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Row(
                                children: List.generate(
                                  5,
                                  (index) => Padding(
                                    padding: const EdgeInsets.only(right: 2),
                                    child: Icon(
                                      Icons.star_rounded,
                                      size: 18,
                                      color:
                                          index <
                                              _receivedReviews.averageRating
                                                  .round()
                                          ? const Color(0xFFF1B62D)
                                          : const Color(0xFFE2D9D1),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                tr(
                                  '$reviewCount review',
                                  '$reviewCount ulasan',
                                ),
                                style: const TextStyle(
                                  color: Color(0xFF806B57),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          width: 82,
                          height: 82,
                          decoration: const BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                          ),
                          child: const Center(
                            child: Text('🐾', style: TextStyle(fontSize: 38)),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  if (reviewCount == 0)
                    Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: Text(
                        tr(
                          'No reviews from talents yet.',
                          'Belum ada ulasan dari talent.',
                        ),
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Color(0xFF887F79)),
                      ),
                    ),
                  ..._anonymousTalentReviews.map(_reviewCard),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _loadReceivedReviews() async {
    try {
      final reviews = await ReviewService.getReceivedReviews();
      if (mounted) {
        setState(() => _receivedReviews = reviews);
      }
    } catch (_) {
      // Keep the last summary; it is loaded again next time.
    }
  }

  /// Talents with a finished chat, call, video or meet that still need a review.
  Future<void> _loadReadyToReview() async {
    try {
      final items = await ReviewService.getReadyToReview();
      if (!mounted) {
        return;
      }
      setState(() {
        _readyToReviewTalents = [
          for (final item in items)
            _ReadyToReviewTalent(
              accountId: item.accountId,
              sessionId: item.sessionId,
              sessionType: item.sessionType,
              name: item.displayName,
              avatarUrl: item.avatarUrl,
              sessionLabel: item.sessionLabel,
              dateLabel: item.dateLabel(),
            ),
        ];
      });
    } catch (_) {
      // Keep the last list; it is loaded again next time.
    }
  }

  Future<void> _submitTalentReview(_ReadyToReviewTalent talent) async {
    final result = await showReviewComposerSheet(
      context: context,
      title: tr('Review Talent', 'Ulas Talent'),
      subtitle: tr(
        'Add your rating, write an optional note, and attach a photo if needed.',
        'Beri penilaian, tulis catatan (opsional), dan lampirkan foto jika perlu.',
      ),
      targetName: talent.name,
      targetAvatar: talent.avatarUrl,
      sessionLabel: talent.sessionLabel,
      confirmLabel: tr('Confirm Talent Review', 'Konfirmasi Ulasan Talent'),
    );

    if (result == null || !mounted) {
      return;
    }

    try {
      await ReviewService.reviewTalent(
        talent.accountId,
        rating: result.rating,
        comment: result.comment,
        sessionId: talent.sessionId,
        sessionType: talent.sessionType,
      );
    } on AuthServiceException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.message)));
      }
      return;
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr(
                'Failed to send the review. Please try again.',
                'Gagal mengirim ulasan. Coba lagi.',
              ),
            ),
          ),
        );
      }
      return;
    }
    if (!mounted) {
      return;
    }

    setState(() {
      _readyToReviewTalents = _readyToReviewTalents
          .where((item) => item != talent)
          .toList(growable: false);
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          tr(
            'Review for ${talent.name} sent (${result.rating} stars).',
            'Ulasan untuk ${talent.name} terkirim (${result.rating} bintang).',
          ),
        ),
      ),
    );
  }

  Future<void> _openReadyToReviewTalents() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _ReadyToReviewTalentSheet(
        readyToReviewTalents: _readyToReviewTalents,
        onReviewTap: _submitTalentReview,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final profile = _profile;
    final displayName = profile?.displayName ?? '';
    final locationLabel = profile?.locationLabel.isNotEmpty == true
        ? profile!.locationLabel
        : tr('Profile data loading...', 'Memuat data profil...');
    final countryCode = countryCodeFor(country: profile?.country);

    return Scaffold(
      backgroundColor: userCreamBackground,
      bottomNavigationBar: widget.showBottomNav
          ? const UserBottomNav(currentRoute: '/user-profile')
          : null,
      body: SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          child: Column(
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(24, 24, 24, 84),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Color(0xFF9E683B), Color(0xFFC67C42)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      tr('Profile', 'Profil'),
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 28,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    IconButton(
                      onPressed: () =>
                          Navigator.pushNamed(context, '/settings'),
                      icon: const Icon(
                        Icons.settings_rounded,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
              Transform.translate(
                offset: const Offset(0, -52),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Column(
                    children: [
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(24),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(24),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x14000000),
                              blurRadius: 20,
                              offset: Offset(0, 10),
                            ),
                          ],
                        ),
                        child: Column(
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Stack(
                                  children: [
                                    InkWell(
                                      onTap: () => _openProfilePhotoPreview(
                                        displayName: displayName,
                                      ),
                                      borderRadius: BorderRadius.circular(999),
                                      child: _UserProfileAvatar(
                                        radius: 40,
                                        imageUrl: profile?.avatarUrl,
                                        isLoading: _isLoadingProfile,
                                        initials: displayName,
                                      ),
                                    ),
                                    Positioned(
                                      right: -4,
                                      top: -4,
                                      child: UserFlagBadge(
                                        countryCode: countryCode,
                                        size: 28,
                                        borderWidth: 2,
                                        innerPadding: 3,
                                      ),
                                    ),
                                    Positioned(
                                      right: 0,
                                      bottom: 0,
                                      child: InkWell(
                                        onTap: _editProfilePhoto,
                                        borderRadius: BorderRadius.circular(20),
                                        child: Container(
                                          width: 28,
                                          height: 28,
                                          decoration: BoxDecoration(
                                            color: userAmberDark,
                                            shape: BoxShape.circle,
                                            border: Border.all(
                                              color: Colors.white,
                                              width: 2,
                                            ),
                                          ),
                                          child: const Icon(
                                            Icons.edit,
                                            size: 14,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(width: 16),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        displayName,
                                        style: TextStyle(
                                          fontSize: 22,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        locationLabel,
                                        style: const TextStyle(
                                          color: Color(0xFF86807B),
                                          fontSize: 14,
                                        ),
                                      ),
                                      const SizedBox(height: 8),
                                      Row(
                                        children: [
                                          const Icon(
                                            Icons.star_rounded,
                                            size: 18,
                                            color: Color(0xFFF1B62D),
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            _receivedReviews.averageLabel,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            tr(
                                              '(${_receivedReviews.reviewCount} review)',
                                              '(${_receivedReviews.reviewCount} ulasan)',
                                            ),
                                            style: const TextStyle(
                                              color: Color(0xFFAAA39C),
                                              fontSize: 12,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 18),
                            Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(
                                  colors: [
                                    Color(0xFFFFF3E4),
                                    Color(0xFFFFEEDF),
                                  ],
                                ),
                                borderRadius: BorderRadius.circular(18),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 44,
                                    height: 44,
                                    decoration: const BoxDecoration(
                                      color: userAmberDark,
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.account_balance_wallet_rounded,
                                      color: Colors.white,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          tr('Coin Balance', 'Saldo Koin'),
                                          style: TextStyle(
                                            fontSize: 13,
                                            color: Color(0xFF7B746E),
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        CoinText(
                                          '🪙 ${_formatCoinBalance(_availableCoinBalance)}',
                                          style: const TextStyle(
                                            fontSize: 22,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        if (_heldCoinBalance > 0) ...[
                                          const SizedBox(height: 2),
                                          Text(
                                            tr(
                                              'Coins held: ${_formatCoinBalance(_heldCoinBalance)}',
                                              'Koin ditahan: ${_formatCoinBalance(_heldCoinBalance)}',
                                            ),
                                            style: const TextStyle(
                                              fontSize: 12,
                                              color: Color(0xFF7B746E),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                  FilledButton(
                                    onPressed: () =>
                                        Navigator.pushNamed(context, '/topup'),
                                    style: FilledButton.styleFrom(
                                      backgroundColor: userAmberDark,
                                      foregroundColor: Colors.white,
                                      shape: const StadiumBorder(),
                                    ),
                                    child: Text(tr('Top Up', 'Isi Ulang')),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      ValueListenableBuilder<List<DemoMeetRequest>>(
                        valueListenable: demoScheduleStore,
                        builder: (context, value, child) {
                          final userSchedules = [...value]
                            ..sort(
                              (left, right) => right.date.compareTo(left.date),
                            );
                          // Open bookings need an action, so always show them
                          // all, soonest first. Fill up to 3 with history.
                          final openSchedules = userSchedules.reversed
                              .where((request) => request.isOpen)
                              .toList();
                          final shownSchedules = [
                            ...openSchedules,
                            ...userSchedules
                                .where((request) => !request.isOpen)
                                .take(math.max(0, 3 - openSchedules.length)),
                          ];

                          return Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(18),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(24),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  tr('My Schedule', 'Jadwal Saya'),
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 17,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  tr(
                                    'See your submitted schedules and the talent\'s decisions here.',
                                    'Lihat kirim jadwal dan keputusan talent di sini.',
                                  ),
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: Color(0xFF8D8781),
                                  ),
                                ),
                                const SizedBox(height: 14),
                                if (userSchedules.isEmpty)
                                  Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.all(16),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFFFF7EE),
                                      borderRadius: BorderRadius.circular(18),
                                    ),
                                    child: Text(
                                      tr(
                                        'No schedules submitted yet.',
                                        'Belum ada jadwal yang diajukan.',
                                      ),
                                      style: TextStyle(
                                        color: Color(0xFF6A625B),
                                      ),
                                    ),
                                  )
                                else
                                  ...shownSchedules.map(
                                    (request) => GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onTap: () => _openBookingDetail(request),
                                      child: Container(
                                        margin: const EdgeInsets.only(
                                          bottom: 12,
                                        ),
                                        padding: const EdgeInsets.all(14),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFFFFBF7),
                                          borderRadius: BorderRadius.circular(
                                            18,
                                          ),
                                          border: Border.all(
                                            color: const Color(0xFFF0E6DA),
                                          ),
                                        ),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    request.hostName,
                                                    style: const TextStyle(
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      fontSize: 15,
                                                    ),
                                                  ),
                                                ),
                                                _scheduleStatusBadge(
                                                  request.status,
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 6),
                                            Text(
                                              '${eventTypeLabel(request.eventType)} • ${request.dateLabel} • ${request.startTimeLabel}',
                                              style: const TextStyle(
                                                color: Color(0xFF665E58),
                                                fontSize: 13,
                                              ),
                                            ),
                                            const SizedBox(height: 6),
                                            Text(
                                              tr(
                                                'Meet at the public meeting point. The talent comes by themselves; no pick-up.',
                                                'Bertemu di titik temu tempat umum. Talent datang sendiri; tidak dijemput.',
                                              ),
                                              style: TextStyle(
                                                color: Color(0xFF665E58),
                                                fontSize: 12,
                                              ),
                                            ),
                                            const SizedBox(height: 6),
                                            Text(
                                              meetBookingAnswerText(request),
                                              style: const TextStyle(
                                                color: Color(0xFF665E58),
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              request.statusDescription,
                                              style: const TextStyle(
                                                color: Color(0xFF8D8781),
                                                fontSize: 12,
                                              ),
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              tr(
                                                'Tap to see the details',
                                                'Ketuk untuk melihat detail',
                                              ),
                                              style: const TextStyle(
                                                color: Color(0xFFB7791F),
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                            if (request.canUserCancel)
                                              Align(
                                                alignment:
                                                    Alignment.centerRight,
                                                child: TextButton(
                                                  onPressed: () =>
                                                      _cancelBooking(request),
                                                  child: Text(
                                                    tr(
                                                      'Cancel booking',
                                                      'Batalkan pemesanan',
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            if (request.canUserReport)
                                              Align(
                                                alignment:
                                                    Alignment.centerRight,
                                                child: TextButton(
                                                  onPressed: () =>
                                                      _reportBooking(request),
                                                  child: Text(
                                                    tr(
                                                      'Report a problem',
                                                      'Laporkan masalah',
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            if (request.canUserComplete)
                                              Align(
                                                alignment:
                                                    Alignment.centerRight,
                                                child: FilledButton(
                                                  onPressed: () =>
                                                      _completeBooking(request),
                                                  child: Text(
                                                    tr('Finish', 'Selesai'),
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                if (userSchedules.isNotEmpty)
                                  Align(
                                    alignment: Alignment.centerRight,
                                    child: TextButton.icon(
                                      onPressed: _openAllBookings,
                                      icon: const Icon(
                                        Icons.chevron_right_rounded,
                                      ),
                                      label: Text(
                                        tr(
                                          'See all (${userSchedules.length})',
                                          'Lihat semua (${userSchedules.length})',
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 8),
                      Container(
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(24),
                        ),
                        child: Column(
                          children: [
                            _menuTile(
                              icon: Icons.rate_review_rounded,
                              iconBg: const Color(0xFFFFECEE),
                              iconColor: const Color(0xFFE34B57),
                              title: tr(
                                'Ready to Review Talent',
                                'Siap Diulas',
                              ),
                              subtitle: _readyToReviewTalents.isEmpty
                                  ? tr(
                                      'No talents are waiting for your review',
                                      'Belum ada talent yang menunggu ulasanmu',
                                    )
                                  : tr(
                                      '${_readyToReviewTalents.length} completed or archived transaction${_readyToReviewTalents.length == 1 ? '' : 's'} waiting for review',
                                      '${_readyToReviewTalents.length} transaksi selesai menunggu ulasan',
                                    ),
                              badgeCount: _readyToReviewTalents.length,
                              onTap: _openReadyToReviewTalents,
                            ),
                            _divider(),
                            _menuTile(
                              icon: Icons.rate_review_rounded,
                              iconBg: const Color(0xFFF2E8FF),
                              iconColor: const Color(0xFF7C4DFF),
                              title: tr('Talent Reviews', 'Ulasan dari Talent'),
                              subtitle: tr(
                                'Read anonymous reviews from talents',
                                'Baca ulasan anonim dari talent',
                              ),
                              onTap: _openTalentReviews,
                            ),
                            _divider(),
                            _menuTile(
                              icon: Icons.history_rounded,
                              iconBg: const Color(0xFFFFF0D6),
                              iconColor: userAmberDark,
                              title: tr(
                                'Transaction History',
                                'Riwayat Transaksi',
                              ),
                              subtitle: tr(
                                'View purchases & top ups',
                                'Lihat pembelian & top up',
                              ),
                              onTap: () =>
                                  Navigator.pushNamed(context, '/transactions'),
                            ),
                            _divider(),
                            _menuTile(
                              icon: Icons.workspace_premium_rounded,
                              iconBg: const Color(0xFFFFF8D9),
                              iconColor: const Color(0xFFE0A100),
                              title: 'Membership',
                              subtitle: tr('Upgrade to VIP', 'Upgrade ke VIP'),
                              onTap: () {},
                            ),
                            _divider(),
                            _menuTile(
                              icon: Icons.notifications_active_rounded,
                              iconBg: const Color(0xFFE3F2FD),
                              iconColor: const Color(0xFF3A7BD5),
                              title: tr(
                                'Phone Notifications',
                                'Notifikasi di HP',
                              ),
                              subtitle: tr(
                                'Get messages even when the app is closed',
                                'Agar pesan masuk walau aplikasi ditutup',
                              ),
                              onTap: () => showBackgroundPermissionsSheet(
                                context,
                                receivesCalls: false,
                              ),
                            ),
                            _divider(),
                            _menuTile(
                              icon: Icons.logout_rounded,
                              iconBg: const Color(0xFFFFE4E4),
                              iconColor: const Color(0xFFD54343),
                              title: tr('Logout', 'Keluar'),
                              subtitle: tr(
                                'Sign out of your account',
                                'Keluar dari akunmu',
                              ),
                              onTap: _handleLogout,
                            ),
                          ],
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
    );
  }

  Widget _divider() => const Divider(
    height: 1,
    indent: 68,
    endIndent: 20,
    color: Color(0xFFF1ECE6),
  );

  Widget _menuTile({
    required IconData icon,
    required Color iconBg,
    required Color iconColor,
    required String title,
    required String subtitle,
    int badgeCount = 0,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(color: iconBg, shape: BoxShape.circle),
              child: Icon(icon, color: iconColor),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 13,
                      color: Color(0xFF8D8781),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (badgeCount > 0)
                  Container(
                    constraints: const BoxConstraints(
                      minWidth: 20,
                      minHeight: 20,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: const BoxDecoration(
                      color: Color(0xFFE34B57),
                      shape: BoxShape.circle,
                    ),
                    child: Center(
                      child: Text(
                        '$badgeCount',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                if (badgeCount > 0) const SizedBox(width: 8),
                const Icon(
                  Icons.chevron_right_rounded,
                  color: Color(0xFFB8B0A8),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _reviewCard(_AnonymousTalentReview review) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        boxShadow: const [
          BoxShadow(
            color: Color(0x12000000),
            blurRadius: 18,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFFFFE9D5), Color(0xFFFFF5E8)],
                  ),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Center(
                  child: Text(
                    review.animalEmoji,
                    style: const TextStyle(fontSize: 28),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      review.alias,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      review.tierLabel,
                      style: const TextStyle(
                        color: Color(0xFF8C837C),
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                review.dateLabel,
                style: const TextStyle(color: Color(0xFFAAA39C), fontSize: 12),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: List.generate(
              5,
              (index) => Icon(
                Icons.star_rounded,
                size: 18,
                color: index < review.rating
                    ? const Color(0xFFF1B62D)
                    : const Color(0xFFE2D9D1),
              ),
            ),
          ),
          if (review.comment.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              review.comment,
              style: const TextStyle(color: Color(0xFF5F5751), height: 1.5),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _cancelBooking(DemoMeetRequest request) => _changeBooking(
    request,
    status: DemoMeetRequestStatus.cancelled,
    title:
        request.isLateCancel && request.status == DemoMeetRequestStatus.accepted
        ? tr('Cancel without a refund?', 'Batalkan tanpa pengembalian koin?')
        : tr('Cancel this booking?', 'Batalkan pemesanan ini?'),
    details:
        request.isLateCancel && request.status == DemoMeetRequestStatus.accepted
        ? tr(
            'The meetup starts in less than 2 hours and the talent may already be on the way. If you cancel now, ${request.coinsLabel} will NOT be refunded: it goes to the talent.',
            'Pertemuan dimulai kurang dari 2 jam lagi dan talent mungkin sudah dalam perjalanan. Jika kamu membatalkan sekarang, ${request.coinsLabel} TIDAK dikembalikan: koin masuk ke talent.',
          )
        : tr(
            '${request.coinsLabel} will be returned to your balance.',
            '${request.coinsLabel} akan dikembalikan ke saldomu.',
          ),
    confirmLabel:
        request.isLateCancel && request.status == DemoMeetRequestStatus.accepted
        ? tr('Cancel, no refund', 'Batalkan, tanpa pengembalian')
        : tr('Cancel booking', 'Batalkan pemesanan'),
    successMessage:
        request.isLateCancel && request.status == DemoMeetRequestStatus.accepted
        ? tr(
            'Booking cancelled. The coins went to the talent.',
            'Pemesanan dibatalkan. Koin masuk ke talent.',
          )
        : tr(
            'Booking cancelled. Your coins were returned.',
            'Pemesanan dibatalkan. Koinmu sudah dikembalikan.',
          ),
  );

  Future<void> _completeBooking(DemoMeetRequest request) => _changeBooking(
    request,
    status: DemoMeetRequestStatus.completed,
    title: tr('Finish this booking?', 'Selesaikan pemesanan ini?'),
    details: tr(
      '${request.coinsLabel} will be paid to ${request.hostName}. This cannot be undone.',
      '${request.coinsLabel} akan dibayarkan ke ${request.hostName}. Ini tidak bisa dibatalkan.',
    ),
    confirmLabel: tr('Finish', 'Selesai'),
    successMessage: tr('Booking completed.', 'Pemesanan selesai.'),
  );

  Future<void> _reportBooking(DemoMeetRequest request) async {
    final sent = await showDialog<bool>(
      context: context,
      builder: (context) => ReportProblemDialog(request: request),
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

  Future<void> _changeBooking(
    DemoMeetRequest request, {
    required DemoMeetRequestStatus status,
    required String title,
    required String details,
    required String confirmLabel,
    required String successMessage,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: CoinText(
          '${request.hostName} • ${request.dateLabel}\n\n$details',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Back', 'Kembali')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    if (confirmed != true) {
      return;
    }

    var message = successMessage;
    try {
      await demoScheduleStore.changeStatus(request.id, status);
    } catch (error) {
      message = error is AuthServiceException
          ? error.message
          : tr(
              'Could not update the booking. Please try again.',
              'Pemesanan gagal diubah. Coba lagi.',
            );
      // The booking may have changed in the meantime.
      demoScheduleStore.refresh().ignore();
    }
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  /// Cancel, report or finish, also offered on the detail screen.
  List<Widget> _bookingActions(BuildContext context, DemoMeetRequest request) =>
      [
        if (request.canUserCancel)
          TextButton(
            onPressed: () => _cancelBooking(request),
            child: Text(tr('Cancel booking', 'Batalkan pemesanan')),
          ),
        if (request.canUserReport)
          TextButton(
            onPressed: () => _reportBooking(request),
            child: Text(tr('Report a problem', 'Laporkan masalah')),
          ),
        if (request.canUserComplete)
          FilledButton(
            onPressed: () => _completeBooking(request),
            child: Text(tr('Finish', 'Selesai')),
          ),
      ];

  void _openBookingDetail(DemoMeetRequest request) {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: '/meet-booking'),
        builder: (_) => MeetBookingDetailScreen(
          bookingId: request.id,
          initial: request,
          actions: _bookingActions,
        ),
      ),
    );
  }

  void _openAllBookings() {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: '/meet-bookings'),
        builder: (_) => MeetBookingListScreen(actions: _bookingActions),
      ),
    );
  }

  Widget _scheduleStatusBadge(DemoMeetRequestStatus status) {
    late final Color bgColor;
    late final Color textColor;
    late final String label;

    switch (status) {
      case DemoMeetRequestStatus.pending:
        bgColor = const Color(0xFFFFF3D6);
        textColor = const Color(0xFFB7791F);
        label = tr('Submitted', 'Terkirim');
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
        bgColor = const Color(0xFFF0ECE8);
        textColor = const Color(0xFF8D8781);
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
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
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
}

class _UserProfileAvatar extends StatelessWidget {
  const _UserProfileAvatar({
    required this.radius,
    required this.imageUrl,
    required this.isLoading,
    required this.initials,
  });

  final double radius;
  final String? imageUrl;
  final bool isLoading;
  final String initials;

  @override
  Widget build(BuildContext context) {
    final trimmedUrl = imageUrl?.trim() ?? '';
    if (trimmedUrl.isNotEmpty) {
      return CircleAvatar(
        radius: radius,
        backgroundImage: NetworkImage(trimmedUrl),
      );
    }

    final label = initials.trim().isEmpty
        ? 'U'
        : initials.trim().substring(0, 1).toUpperCase();

    return CircleAvatar(
      radius: radius,
      backgroundColor: const Color(0xFFFFECDD),
      child: isLoading
          ? const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Text(
              label,
              style: const TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w700,
                color: Color(0xFF8B5A3C),
              ),
            ),
    );
  }
}

class _ProfilePhotoFullscreenImage extends StatelessWidget {
  const _ProfilePhotoFullscreenImage({
    required this.imageUrl,
    required this.displayName,
    required this.isLoading,
  });

  final String? imageUrl;
  final String displayName;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    final trimmedUrl = imageUrl?.trim() ?? '';
    if (trimmedUrl.isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: Image.network(
          trimmedUrl,
          fit: BoxFit.contain,
          errorBuilder: (context, error, stackTrace) {
            return _FullscreenAvatarFallback(
              displayName: displayName,
              isLoading: isLoading,
            );
          },
        ),
      );
    }

    return _FullscreenAvatarFallback(
      displayName: displayName,
      isLoading: isLoading,
    );
  }
}

class _FullscreenAvatarFallback extends StatelessWidget {
  const _FullscreenAvatarFallback({
    required this.displayName,
    required this.isLoading,
  });

  final String displayName;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 260,
      height: 260,
      decoration: BoxDecoration(
        color: const Color(0xFFFFECDD),
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white24, width: 2),
      ),
      child: Center(
        child: isLoading
            ? const SizedBox(
                width: 36,
                height: 36,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: Colors.white,
                ),
              )
            : Text(
                displayName.trim().isEmpty
                    ? 'U'
                    : displayName.trim().substring(0, 1).toUpperCase(),
                style: const TextStyle(
                  fontSize: 88,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF8B5A3C),
                ),
              ),
      ),
    );
  }
}

class _ReadyToReviewTalent {
  const _ReadyToReviewTalent({
    required this.accountId,
    this.sessionId = '',
    this.sessionType = '',
    required this.name,
    required this.avatarUrl,
    required this.sessionLabel,
    required this.dateLabel,
  });

  final String accountId;
  final String sessionId;
  final String sessionType;
  final String name;
  final String avatarUrl;
  final String sessionLabel;
  final String dateLabel;
}

class _ReadyToReviewTalentSheet extends StatelessWidget {
  const _ReadyToReviewTalentSheet({
    required this.readyToReviewTalents,
    required this.onReviewTap,
  });

  final List<_ReadyToReviewTalent> readyToReviewTalents;
  final Future<void> Function(_ReadyToReviewTalent talent) onReviewTap;

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.88,
      minChildSize: 0.68,
      maxChildSize: 0.94,
      expand: false,
      builder: (context, scrollController) {
        return Container(
          decoration: const BoxDecoration(
            color: Color(0xFFFFFBF7),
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
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr('Ready To Review', 'Siap Diulas'),
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF241B15),
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          tr(
                            'Share feedback for your finished sessions.',
                            'Beri masukan untuk sesi yang sudah selesai.',
                          ),
                          style: TextStyle(
                            color: Color(0xFF817A74),
                            fontSize: 13,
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
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF3F3),
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: const Color(0xFFF4C5CB)),
                ),
                child: Text(
                  readyToReviewTalents.isEmpty
                      ? tr(
                          'No talents are waiting for your review right now.',
                          'Belum ada talent yang menunggu ulasanmu saat ini.',
                        )
                      : tr(
                          '${readyToReviewTalents.length} talent${readyToReviewTalents.length == 1 ? '' : 's'} still need your review.',
                          '${readyToReviewTalents.length} talent masih menunggu ulasanmu.',
                        ),
                  style: const TextStyle(
                    color: Color(0xFF8B6F70),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              if (readyToReviewTalents.isEmpty)
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Text(
                    tr(
                      'All completed sessions have been reviewed.',
                      'Semua sesi yang selesai sudah diulas.',
                    ),
                    style: TextStyle(color: Color(0xFF6A625B)),
                  ),
                )
              else
                ...readyToReviewTalents.map(
                  (talent) => Container(
                    margin: const EdgeInsets.only(bottom: 14),
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(22),
                    ),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 26,
                          backgroundImage: talent.avatarUrl.isEmpty
                              ? null
                              : NetworkImage(talent.avatarUrl),
                          child: talent.avatarUrl.isEmpty
                              ? const Icon(Icons.person_rounded)
                              : null,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                talent.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 15,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                talent.sessionLabel,
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: Color(0xFF7F756D),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                talent.dateLabel,
                                style: const TextStyle(
                                  color: Color(0xFFE34B57),
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                        FilledButton(
                          onPressed: () async {
                            Navigator.pop(context);
                            WidgetsBinding.instance.addPostFrameCallback((_) {
                              onReviewTap(talent);
                            });
                          },
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF2B211C),
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: Text(tr('Review', 'Ulas')),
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
}

class _AnonymousTalentReview {
  const _AnonymousTalentReview({
    required this.animalEmoji,
    required this.alias,
    required this.tierLabel,
    required this.rating,
    required this.dateLabel,
    required this.comment,
  });

  final String animalEmoji;
  final String alias;
  final String tierLabel;
  final int rating;
  final String dateLabel;
  final String comment;
}
