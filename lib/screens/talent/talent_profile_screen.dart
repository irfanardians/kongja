// Flutter translation of cocoa/src/app/pages/TalentProfile.tsx
//
// Semua aksi dan input harus terhubung ke backend.
// Gunakan Provider/Bloc untuk state management dan koneksi API.
//
// Contoh endpoint:
// - GET /talent/profile/:id
// - PATCH /talent/profile
//
// Komponen reusable dibuat di folder components terpisah.

import '../shared/coin_text.dart';
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../shared/logout_flow.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/auth/auth_session.dart';
import '../../core/services/auth_service.dart';
import '../../core/services/review_service.dart';
import '../../core/services/talent_analytics_service.dart';
import '../shared/skeleton.dart';
import 'talent_analytics_widgets.dart' show formatCoins;
import '../../core/services/talent_payout_service.dart';
import '../../core/services/talent_availability_service.dart';
import '../../core/services/talent_profile_service.dart';
import '../../shared/demo_schedule_store.dart';
import '../shared/loading_splash.dart';
import '../shared/review_composer_sheet.dart';
import 'talent_portfolio_section.dart';
import 'talent_withdraw_widgets.dart';
import 'talent_ui_shared.dart';
import '../../core/l10n/app_language.dart';

class TalentProfileScreen extends StatefulWidget {
  const TalentProfileScreen({Key? key, this.showBottomNav = true})
    : super(key: key);

  final bool showBottomNav;

  @override
  State<TalentProfileScreen> createState() => _TalentProfileScreenState();
}

class _TalentProfileScreenState extends State<TalentProfileScreen> {
  // TODO: Ambil data profile talent dari backend
  static const int _maxPortfolioPhotos = 5;
  final ImagePicker _imagePicker = ImagePicker();
  List<_ReadyToReviewUser> _readyToReviewUsers = const [];
  bool isOnline = true;

  /// From the server; 0 until it answers.
  int coinBalance = 0;

  /// Reviews this talent received from users. Anonymous both ways.
  ReceivedReviews _receivedReviews = ReceivedReviews.empty;
  String _displayName = 'Talent';
  String _email = '-';

  /// No photo until the profile has one.
  _TalentPhoto profilePhoto = const _TalentPhoto.network('');
  List<_TalentPhoto> portfolioPhotos = const [];

  @override
  void initState() {
    super.initState();
    _loadReadyToReview();
    _loadReceivedReviews();
    _loadWallet();
    _loadStats();
    talentTabRouteNotifier.addListener(_onTabChanged);
    final cachedProfile = TalentProfileService.peekCachedMyProfile();
    if (cachedProfile != null) {
      _applyProfile(cachedProfile);
    }
    _loadProfile();
  }

  void _applyProfile(TalentProfileData profile) {
    final fullName = [
      profile.firstName,
      profile.lastName,
    ].where((part) => part.trim().isNotEmpty).join(' ').trim();

    isOnline = profile.isOnline;
    _displayName = fullName.isNotEmpty
        ? fullName
        : (profile.stageName.isNotEmpty ? profile.stageName : 'Talent');
    _email = profile.email.isNotEmpty ? profile.email : '-';
    if (profile.avatarUrl.isNotEmpty) {
      profilePhoto = _TalentPhoto.network(profile.avatarUrl);
    }
    portfolioPhotos = _mapPortfolioPhotos(profile.portfolioPhotos);
  }

  Future<void> _loadProfile({bool forceRefresh = false}) async {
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

  Future<void> _loadWallet() async {
    try {
      final wallet = await TalentPayoutService.fetchWallet();
      if (mounted) {
        setState(() => coinBalance = wallet.available);
      }
    } catch (_) {
      // Keep the last known balance; the server checks it again anyway.
    }
  }

  /// The real all-time numbers for "Your Stats"; null while loading.
  TalentLifetimeStats? _stats;

  Future<void> _loadStats() async {
    try {
      final analytics = await TalentAnalyticsService.load();
      if (mounted) {
        setState(() => _stats = analytics.lifetime);
      }
    } catch (_) {
      // Keep the last numbers; a refresh tries again.
    }
  }

  /// The tabs stay alive, so reload the review lists each time this tab opens
  /// (a chat or call may have ended since the last visit).
  void _onTabChanged() {
    if (talentTabRouteNotifier.value == '/talent-profile') {
      _loadReadyToReview();
      _loadReceivedReviews();
    }
  }

  @override
  void dispose() {
    talentTabRouteNotifier.removeListener(_onTabChanged);
    super.dispose();
  }

  Future<void> _refreshProfileData() async {
    unawaited(_loadWallet());
    unawaited(_loadStats());
    unawaited(_loadReadyToReview());
    unawaited(_loadReceivedReviews());
    try {
      final profile = await TalentProfileService.refreshRelatedData();

      if (!mounted) {
        return;
      }

      setState(() {
        _applyProfile(profile);
      });
    } catch (_) {
      await _loadProfile(forceRefresh: true);
    }
  }

  List<_TalentPhoto> _mapPortfolioPhotos(List<TalentPortfolioPhoto> photos) {
    return photos
        .map((photo) => _TalentPhoto.network(photo.url, mediaId: photo.mediaId))
        .toList(growable: false);
  }

  Future<void> _pickPortfolioPhoto() async {
    final scaffoldMessenger = ScaffoldMessenger.of(context);

    if (portfolioPhotos.length >= _maxPortfolioPhotos) {
      scaffoldMessenger.showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Up to 5 portfolio photos. Delete a photo first to add a new one.',
              'Maksimal 5 foto portofolio. Hapus foto dulu untuk menambah foto baru.',
            ),
          ),
        ),
      );
      return;
    }

    final source = await _choosePortfolioSource(
      tr('Add portfolio photo', 'Tambah foto portofolio'),
    );
    if (source == null || !mounted) {
      return;
    }
    XFile? pickedFile;
    try {
      pickedFile = await _imagePicker.pickImage(
        source: source,
        imageQuality: 88,
        maxWidth: 2048,
        maxHeight: 2048,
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
                  'Gallery access is not available.',
                  'Akses galeri tidak tersedia.',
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
              'Could not open the gallery on this device.',
              'Gagal membuka galeri di perangkat ini.',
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
          title: Text(tr('Add Portfolio Photo', 'Tambah Foto Portofolio')),
          content: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: AspectRatio(
              aspectRatio: 1,
              child: Image.file(File(selectedFile.path), fit: BoxFit.cover),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(tr('Cancel', 'Batal')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(tr('Add', 'Tambahkan')),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) {
      return;
    }

    try {
      final profile = await AppLoadingOverlay.of(context)
          .run<TalentProfileData>(
            () => TalentProfileService.uploadPortfolioPhoto(selectedFile.path),
            message: tr(
              'Uploading the portfolio photo...',
              'Mengunggah foto portofolio...',
            ),
          );

      if (!mounted) {
        return;
      }

      setState(() {
        portfolioPhotos = _mapPortfolioPhotos(profile.portfolioPhotos);
      });

      scaffoldMessenger.showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Portfolio photo added.',
              'Foto portofolio berhasil ditambahkan.',
            ),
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
              'Failed to add the portfolio photo. Please try again.',
              'Gagal menambahkan foto portofolio. Coba lagi.',
            ),
          ),
        ),
      );
    }
  }

  /// Camera or gallery, for a portfolio photo.
  Future<ImageSource?> _choosePortfolioSource(String title) {
    return showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                ),
              ),
              const SizedBox(height: 8),
              ListTile(
                leading: const Icon(Icons.photo_library_outlined),
                title: Text(tr('Choose from gallery', 'Pilih dari galeri')),
                onTap: () => Navigator.pop(sheetContext, ImageSource.gallery),
              ),
              ListTile(
                leading: const Icon(Icons.photo_camera_outlined),
                title: Text(tr('Take a photo', 'Ambil foto')),
                onTap: () => Navigator.pop(sheetContext, ImageSource.camera),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Puts a new photo in the place of photo [index]. Returns whether it
  /// changed.
  Future<bool> _replacePortfolioPhotoAt(int index) async {
    if (index < 0 || index >= portfolioPhotos.length) {
      return false;
    }
    final scaffoldMessenger = ScaffoldMessenger.of(context);
    final photo = portfolioPhotos[index];
    if (photo.mediaId.isEmpty) {
      scaffoldMessenger.showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'This photo is not saved on the server yet.',
              'Foto ini belum tersimpan di server.',
            ),
          ),
        ),
      );
      return false;
    }

    final source = await _choosePortfolioSource(
      tr('Replace photo ${index + 1}', 'Ganti foto ${index + 1}'),
    );
    if (source == null || !mounted) {
      return false;
    }
    XFile? pickedFile;
    try {
      pickedFile = await _imagePicker.pickImage(
        source: source,
        imageQuality: 88,
        maxWidth: 2048,
        maxHeight: 2048,
      );
    } on PlatformException catch (error) {
      if (mounted) {
        scaffoldMessenger.showSnackBar(
          SnackBar(
            content: Text(
              error.message ??
                  tr(
                    'Photo access is not available.',
                    'Akses foto tidak tersedia.',
                  ),
            ),
          ),
        );
      }
      return false;
    } catch (_) {
      if (mounted) {
        scaffoldMessenger.showSnackBar(
          SnackBar(
            content: Text(
              tr(
                'Could not open photos on this device.',
                'Gagal membuka foto di perangkat ini.',
              ),
            ),
          ),
        );
      }
      return false;
    }
    if (pickedFile == null || !mounted) {
      return false;
    }

    final selectedFile = pickedFile;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr('Replace Portfolio Photo', 'Ganti Foto Portofolio')),
        content: Row(
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: AspectRatio(
                  aspectRatio: 1,
                  child: PortfolioImage(
                    photo: PortfolioPhotoItem(
                      source: photo.value,
                      isLocal: photo.isLocal,
                    ),
                  ),
                ),
              ),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 8),
              child: Icon(Icons.arrow_forward_rounded, color: Colors.black45),
            ),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: AspectRatio(
                  aspectRatio: 1,
                  child: Image.file(File(selectedFile.path), fit: BoxFit.cover),
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(tr('Cancel', 'Batal')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(tr('Replace', 'Ganti')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return false;
    }

    try {
      final profile = await AppLoadingOverlay.of(context)
          .run<TalentProfileData>(
            () => TalentProfileService.replacePortfolioPhoto(
              photo.mediaId,
              selectedFile.path,
            ),
            message: tr(
              'Replacing the portfolio photo...',
              'Mengganti foto portofolio...',
            ),
          );
      if (!mounted) {
        return false;
      }
      setState(() {
        portfolioPhotos = _mapPortfolioPhotos(profile.portfolioPhotos);
      });
      scaffoldMessenger.showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Portfolio photo replaced.',
              'Foto portofolio berhasil diganti.',
            ),
          ),
        ),
      );
      return true;
    } on AuthServiceException catch (error) {
      if (mounted) {
        scaffoldMessenger.showSnackBar(SnackBar(content: Text(error.message)));
      }
    } catch (_) {
      if (mounted) {
        scaffoldMessenger.showSnackBar(
          SnackBar(
            content: Text(
              tr(
                'Failed to replace the portfolio photo. Please try again.',
                'Gagal mengganti foto portofolio. Coba lagi.',
              ),
            ),
          ),
        );
      }
    }
    return false;
  }

  Future<bool> _deletePortfolioPhotoAt(int index) async {
    if (index < 0 || index >= portfolioPhotos.length) {
      return false;
    }

    final scaffoldMessenger = ScaffoldMessenger.of(context);
    final photo = portfolioPhotos[index];
    if (photo.mediaId.isEmpty) {
      scaffoldMessenger.showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'This photo has no media ID from the server yet.',
              'Foto ini belum memiliki media id dari server.',
            ),
          ),
        ),
      );
      return false;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(tr('Delete Portfolio Photo', 'Hapus Foto Portofolio')),
          content: Text(
            tr(
              'This photo will be removed from your profile and cannot be restored.',
              'Foto ini akan hilang dari profilmu dan tidak bisa dikembalikan.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(tr('Cancel', 'Batal')),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFD94841),
              ),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(tr('Delete', 'Hapus')),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) {
      return false;
    }

    try {
      final profile = await AppLoadingOverlay.of(context)
          .run<TalentProfileData>(
            () => TalentProfileService.deletePortfolioPhoto(photo.mediaId),
            message: tr(
              'Deleting the portfolio photo...',
              'Menghapus foto portofolio...',
            ),
          );

      if (!mounted) {
        return false;
      }

      setState(() {
        portfolioPhotos = _mapPortfolioPhotos(profile.portfolioPhotos);
      });

      scaffoldMessenger.showSnackBar(
        SnackBar(
          content: Text(
            tr('Portfolio photo deleted.', 'Foto portofolio berhasil dihapus.'),
          ),
        ),
      );
      return true;
    } on AuthServiceException catch (error) {
      if (!mounted) {
        return false;
      }
      scaffoldMessenger.showSnackBar(SnackBar(content: Text(error.message)));
    } catch (_) {
      if (!mounted) {
        return false;
      }
      scaffoldMessenger.showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Failed to delete the portfolio photo. Please try again.',
              'Gagal menghapus foto portofolio. Coba lagi.',
            ),
          ),
        ),
      );
    }

    return false;
  }

  Future<void> _pickProfilePhoto() async {
    final source = await _selectProfilePhotoSource();
    if (source == null || !mounted) {
      return;
    }

    await _pickProfilePhotoFromSource(source);
  }

  Future<ImageSource?> _selectProfilePhotoSource() {
    final showCameraOption = _supportsCameraOption();

    return showModalBottomSheet<ImageSource>(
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
  }

  Future<void> _pickProfilePhotoFromSource(ImageSource source) async {
    final scaffoldMessenger = ScaffoldMessenger.of(context);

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

    if (confirmed != true || !mounted) {
      return;
    }

    try {
      final profile = await AppLoadingOverlay.of(context)
          .run<TalentProfileData>(
            () => TalentProfileService.uploadAvatar(selectedFile.path),
            message: tr(
              'Uploading the profile photo...',
              'Mengunggah foto profil...',
            ),
          );

      if (!mounted) {
        return;
      }

      setState(() {
        profilePhoto = profile.avatarUrl.isNotEmpty
            ? _TalentPhoto.network(profile.avatarUrl)
            : _TalentPhoto.file(selectedFile.path);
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

    return Platform.isAndroid || Platform.isIOS;
  }

  Future<void> _openProfilePhotoPreview() async {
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
                      child: profilePhoto.buildImage(fit: BoxFit.contain),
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
                      await _pickProfilePhoto();
                    },
                    icon: const Icon(Icons.photo_camera_back_rounded),
                    label: Text(tr('Change Photo', 'Ganti Foto')),
                    style: FilledButton.styleFrom(
                      backgroundColor: talentAmber,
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

  Future<void> _openPortfolioPreview(int initialIndex) async {
    if (portfolioPhotos.isEmpty) {
      return;
    }

    final controller = PageController(initialPage: initialIndex);
    int currentIndex = initialIndex;

    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: tr('Portfolio preview', 'Pratinjau portofolio'),
      barrierColor: Colors.black.withValues(alpha: 0.94),
      pageBuilder: (context, _, __) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            final photoCount = portfolioPhotos.length;
            final currentPhoto = portfolioPhotos[currentIndex];

            return SafeArea(
              child: Stack(
                children: [
                  Center(
                    child: PageView.builder(
                      controller: controller,
                      itemCount: photoCount,
                      onPageChanged: (index) =>
                          setModalState(() => currentIndex = index),
                      itemBuilder: (context, index) {
                        final photo = portfolioPhotos[index];
                        return InteractiveViewer(
                          minScale: 1,
                          maxScale: 4,
                          child: Center(
                            child: PortfolioImage(
                              photo: PortfolioPhotoItem(
                                source: photo.value,
                                isLocal: photo.isLocal,
                              ),
                              fit: BoxFit.contain,
                              dark: true,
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
                            '${currentIndex + 1} / $photoCount',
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
                  Positioned(
                    right: 20,
                    bottom: 24,
                    left: 20,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Which photo this is, as dots.
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            for (var dot = 0; dot < photoCount; dot++)
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 200),
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 3,
                                ),
                                width: dot == currentIndex ? 18 : 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  color: dot == currentIndex
                                      ? Colors.white
                                      : Colors.white38,
                                  borderRadius: BorderRadius.circular(3),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: currentPhoto.mediaId.isEmpty
                                    ? null
                                    : () async {
                                        final changed =
                                            await _replacePortfolioPhotoAt(
                                              currentIndex,
                                            );
                                        if (changed && context.mounted) {
                                          Navigator.of(context).pop();
                                        }
                                      },
                                icon: const Icon(
                                  Icons.flip_camera_ios_outlined,
                                ),
                                label: Text(tr('Replace', 'Ganti')),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: Colors.white,
                                  side: BorderSide(
                                    color: Colors.white.withValues(alpha: 0.7),
                                  ),
                                  backgroundColor: Colors.white.withValues(
                                    alpha: 0.08,
                                  ),
                                  minimumSize: const Size.fromHeight(52),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: FilledButton.icon(
                                onPressed: currentPhoto.mediaId.isEmpty
                                    ? null
                                    : () async {
                                        final deleted =
                                            await _deletePortfolioPhotoAt(
                                              currentIndex,
                                            );
                                        if (deleted && context.mounted) {
                                          Navigator.of(context).pop();
                                        }
                                      },
                                icon: const Icon(Icons.delete_outline_rounded),
                                label: Text(tr('Delete', 'Hapus')),
                                style: FilledButton.styleFrom(
                                  backgroundColor: const Color(0xFFD94841),
                                  foregroundColor: Colors.white,
                                  disabledBackgroundColor: Colors.white24,
                                  disabledForegroundColor: Colors.white70,
                                  minimumSize: const Size.fromHeight(52),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16),
                                  ),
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
            );
          },
        );
      },
    );

    controller.dispose();
  }

  Future<void> _openReviewsSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _TalentReadyToReviewSheet(
        readyToReviewUsers: _readyToReviewUsers,
        onReviewTap: _submitUserReview,
      ),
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

  /// Users with a finished chat, call, video or meet that still need a review.
  Future<void> _loadReadyToReview() async {
    try {
      final items = await ReviewService.getReadyToReview();
      if (!mounted) {
        return;
      }
      setState(() {
        _readyToReviewUsers = [
          for (final item in items)
            _ReadyToReviewUser(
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

  Future<void> _submitUserReview(_ReadyToReviewUser user) async {
    final result = await showReviewComposerSheet(
      context: context,
      title: tr('Review User', 'Ulas Pengguna'),
      subtitle: tr(
        'Add your rating, write your review, and attach a photo if needed.',
        'Beri penilaian, tulis ulasan, dan lampirkan foto kalau perlu.',
      ),
      targetName: user.name,
      targetAvatar: user.avatarUrl,
      sessionLabel: user.sessionLabel,
      confirmLabel: tr('Confirm User Review', 'Konfirmasi Ulasan Pengguna'),
    );

    if (result == null || !mounted) {
      return;
    }

    try {
      await ReviewService.reviewUser(
        user.accountId,
        rating: result.rating,
        comment: result.comment,
        sessionId: user.sessionId,
        sessionType: user.sessionType,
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
      _readyToReviewUsers = _readyToReviewUsers
          .where((item) => item != user)
          .toList(growable: false);
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          tr(
            'Review for ${user.name} sent (${result.rating} stars).',
            'Ulasan untuk ${user.name} terkirim (${result.rating} bintang).',
          ),
        ),
      ),
    );
  }

  Future<void> _openReceivedReviewsSheet() async {
    await _loadReceivedReviews();
    if (!mounted) {
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _TalentReviewsSheet(reviews: _receivedReviews),
    );
  }

  Future<void> _loadSchedule() async {
    final accountId = AuthSession.instance.accountId;
    try {
      final (dates, _) = await (
        TalentAvailabilityService.getUnavailableDatesForTalent(accountId),
        demoScheduleStore.refresh(),
      ).wait;
      demoScheduleStore.setBackendUnavailableDates(
        talentAccountId: accountId,
        dates: dates,
      );
    } catch (_) {
      // Keep showing the last known schedule.
    }
  }

  Future<void> _openScheduleAvailabilitySheet() async {
    _loadSchedule();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _TalentMeetScheduleSheet(hostName: _displayName),
    );
  }

  Future<void> _openPaymentHistorySheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _TalentProfileSheetFrame(
        title: tr('Withdrawal History', 'Riwayat Penarikan'),
        subtitle: tr(
          'Status of coin withdrawals to your account',
          'Status pencairan koin ke rekening kamu',
        ),
        child: TalentWithdrawHistory(onChanged: _loadWallet),
      ),
    );
    await _loadWallet();
  }

  Future<void> _openWithdrawSheet() async {
    final result = await showModalBottomSheet<WithdrawRequestItem>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _TalentProfileSheetFrame(
        title: tr('Withdraw Coins', 'Penarikan Koin'),
        subtitle: tr(
          'Withdraw coins to your bank account or e-wallet.',
          'Cairkan koin ke rekening bank atau dompet digital kamu.',
        ),
        child: TalentWithdrawForm(availableCoins: coinBalance),
      ),
    );
    await _loadWallet();
    if (result == null || !mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          tr(
            'Withdrawal of ${_formatCoins(result.coinAmount)} coins to ${result.payoutAccount.providerName} is being processed.',
            'Penarikan ${_formatCoins(result.coinAmount)} koin ke '
                '${result.payoutAccount.providerName} sedang diproses.',
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFFF8E1),
      bottomNavigationBar: widget.showBottomNav
          ? const TalentBottomNav(currentRoute: '/talent-profile')
          : null,
      body: Stack(
        children: [
          SkeletonRefresh(
            skeleton: const SkeletonPage(),
            background: const Color(0xFFFFF8E1),
            onRefresh: _refreshProfileData,
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  // Header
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
                    padding: const EdgeInsets.fromLTRB(24, 48, 24, 48),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          tr('My Profile', 'Profil Saya'),
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.settings, color: Colors.white),
                          onPressed: () {
                            navigateToTalentTab(context, '/talent-settings');
                          },
                        ),
                      ],
                    ),
                  ),

                  // Profile Card
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Container(
                      transform: Matrix4.translationValues(0, -40, 0),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(24),
                        boxShadow: [
                          BoxShadow(color: Colors.black12, blurRadius: 8),
                        ],
                      ),
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Stack(
                                children: [
                                  GestureDetector(
                                    onTap: _openProfilePhotoPreview,
                                    child: CircleAvatar(
                                      radius: 40,
                                      backgroundImage: profilePhoto.provider,
                                      child: profilePhoto.isEmpty
                                          ? const Icon(
                                              Icons.person_rounded,
                                              size: 36,
                                            )
                                          : null,
                                    ),
                                  ),
                                  Positioned(
                                    bottom: 0,
                                    right: 0,
                                    child: InkWell(
                                      onTap: _pickProfilePhoto,
                                      borderRadius: BorderRadius.circular(20),
                                      child: Container(
                                        width: 32,
                                        height: 32,
                                        decoration: BoxDecoration(
                                          color: Colors.amber,
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: Colors.white,
                                            width: 3,
                                          ),
                                        ),
                                        child: const Icon(
                                          Icons.camera_alt,
                                          color: Colors.white,
                                          size: 18,
                                        ),
                                      ),
                                    ),
                                  ),
                                  Positioned(
                                    top: 0,
                                    left: 0,
                                    child: Container(
                                      width: 20,
                                      height: 20,
                                      decoration: BoxDecoration(
                                        color: isOnline
                                            ? Colors.green
                                            : Colors.grey,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: Colors.white,
                                          width: 3,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(width: 16),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            _displayName,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 20,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        IconButton(
                                          icon: const Icon(
                                            Icons.edit,
                                            color: Colors.amber,
                                          ),
                                          visualDensity: VisualDensity.compact,
                                          padding: EdgeInsets.zero,
                                          constraints: const BoxConstraints(
                                            minWidth: 28,
                                            minHeight: 28,
                                          ),
                                          onPressed: () {},
                                        ),
                                      ],
                                    ),
                                    Text(
                                      _email,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.black54,
                                        fontSize: 14,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Row(
                                      children: [
                                        const Icon(
                                          Icons.star,
                                          color: Colors.amber,
                                          size: 18,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          _receivedReviews.averageLabel,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        const Text(
                                          '•',
                                          style: TextStyle(
                                            color: Colors.black26,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          tr(
                                            '${_receivedReviews.reviewCount} review',
                                            '${_receivedReviews.reviewCount} ulasan',
                                          ),
                                          style: const TextStyle(
                                            color: Colors.black54,
                                            fontSize: 13,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),

                  // Stats Grid
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 8,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr('Your Stats', 'Statistik Kamu'),
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            _statCard(
                              Icons.account_balance_wallet,
                              tr('Total Earnings', 'Total Pendapatan'),
                              _stats == null
                                  ? null
                                  : '🪙 ${formatCoins(_stats!.totalEarnings)}',
                            ),
                            const SizedBox(width: 12),
                            _statCard(
                              Icons.access_time,
                              tr('Total Hours', 'Total Jam'),
                              _stats == null
                                  ? null
                                  : tr(
                                      '${_formatHours(_stats!.totalHours)} h',
                                      '${_formatHours(_stats!.totalHours)} jam',
                                    ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            _statCard(
                              Icons.chat_rounded,
                              tr('Total Chats', 'Total Chat'),
                              _count((stats) => stats.totalChats),
                            ),
                            const SizedBox(width: 12),
                            _statCard(
                              Icons.call_rounded,
                              tr('Total Calls', 'Total Telepon'),
                              _count((stats) => stats.totalCalls),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            _statCard(
                              Icons.videocam_rounded,
                              tr('Total Video Calls', 'Total Video Call'),
                              _count((stats) => stats.totalVideoCalls),
                            ),
                            const SizedBox(width: 12),
                            _statCard(
                              Icons.place_rounded,
                              tr('Total Meetups', 'Total Meetup'),
                              _count((stats) => stats.totalMeetups),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            _statCard(
                              Icons.event_available_rounded,
                              tr(
                                'Profile Booked (all services)',
                                'Profil Dipesan (semua layanan)',
                              ),
                              _stats == null
                                  ? null
                                  : tr(
                                      '${formatCoins(_stats!.timesBooked)}×',
                                      '${formatCoins(_stats!.timesBooked)} kali',
                                    ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  // Portfolio
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 8,
                    ),
                    child: TalentPortfolioSection(
                      photos: [
                        for (final photo in portfolioPhotos)
                          PortfolioPhotoItem(
                            source: photo.value,
                            isLocal: photo.isLocal,
                            mediaId: photo.mediaId,
                          ),
                      ],
                      maxPhotos: _maxPortfolioPhotos,
                      onAdd: _pickPortfolioPhoto,
                      onOpen: _openPortfolioPreview,
                      onReplace: _replacePortfolioPhotoAt,
                      onDelete: _deletePortfolioPhotoAt,
                    ),
                  ),

                  // Coin Balance
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 8,
                    ),
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF22C55E), Color(0xFF059669)],
                        ),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      padding: const EdgeInsets.all(20),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                tr('Available Balance', 'Saldo Tersedia'),
                                style: TextStyle(
                                  color: Colors.white70,
                                  fontSize: 13,
                                ),
                              ),
                              CoinText(
                                tr(
                                  '🪙 ${_formatCoins(coinBalance)} Coins',
                                  '🪙 ${_formatCoins(coinBalance)} Koin',
                                ),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 22,
                                ),
                              ),
                              const SizedBox(height: 8),
                              ElevatedButton(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.white,
                                  foregroundColor: Colors.green,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                onPressed: coinBalance <= 0
                                    ? null
                                    : _openWithdrawSheet,
                                child: Text(
                                  tr('Withdraw Earnings', 'Cairkan Pendapatan'),
                                ),
                              ),
                            ],
                          ),
                          const Icon(
                            Icons.account_balance_wallet,
                            color: Colors.white,
                            size: 40,
                          ),
                        ],
                      ),
                    ),
                  ),

                  // Menu Items
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 8,
                    ),
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        boxShadow: [
                          BoxShadow(color: Colors.black12, blurRadius: 4),
                        ],
                      ),
                      child: Column(
                        children: [
                          _menuTile(
                            Icons.rate_review_rounded,
                            tr(
                              'Ready to Review Users',
                              'Siap Mengulas Pengguna',
                            ),
                            _readyToReviewUsers.isEmpty
                                ? tr(
                                    'No users are waiting for a review right now',
                                    'Belum ada pengguna yang menunggu ulasanmu',
                                  )
                                : tr(
                                    '${_readyToReviewUsers.length} user${_readyToReviewUsers.length == 1 ? '' : 's'} waiting for your review',
                                    '${_readyToReviewUsers.length} pengguna menunggu ulasanmu',
                                  ),
                            badgeCount: _readyToReviewUsers.length,
                            onTap: _openReviewsSheet,
                          ),
                          _menuTile(
                            Icons.reviews_rounded,
                            tr('Reviews', 'Ulasan'),
                            tr(
                              'See reviews written by users about you',
                              'Lihat ulasan dari pengguna tentang kamu',
                            ),
                            onTap: _openReceivedReviewsSheet,
                          ),
                          _menuTile(
                            Icons.access_time,
                            tr(
                              'Schedule & Availability',
                              'Jadwal & Ketersediaan',
                            ),
                            tr(
                              'See meet schedules and availability',
                              'Lihat jadwal pertemuan dan ketersediaan',
                            ),
                            onTap: _openScheduleAvailabilitySheet,
                          ),
                          _menuTile(
                            Icons.account_balance_wallet,
                            tr('Withdrawal History', 'Riwayat Penarikan'),
                            tr(
                              'Status of coin withdrawals and destination accounts',
                              'Status pencairan koin dan rekening tujuan',
                            ),
                            onTap: _openPaymentHistorySheet,
                          ),
                          _menuTile(
                            Icons.settings,
                            tr('Settings', 'Pengaturan'),
                            tr('Privacy & preferences', 'Privasi & preferensi'),
                            onTap: () {
                              navigateToTalentTab(context, '/talent-settings');
                            },
                          ),
                        ],
                      ),
                    ),
                  ),

                  // Logout
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 24,
                    ),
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
  }

  String _formatHours(double hours) => hours == hours.roundToDouble()
      ? hours.toInt().toString()
      : hours.toStringAsFixed(1);

  /// [value] null: still loading, shown as a skeleton line.
  /// A finished-session count, or null (shimmer) while loading.
  String? _count(int Function(TalentLifetimeStats stats) pick) =>
      _stats == null ? null : formatCoins(pick(_stats!));

  Widget _statCard(IconData icon, String label, String? value) {
    return Expanded(
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [BoxShadow(color: Colors.black12, blurRadius: 2)],
        ),
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: Colors.amber[100],
                borderRadius: BorderRadius.circular(16),
              ),
              child: Icon(icon, color: Colors.amber[700], size: 18),
            ),
            const SizedBox(height: 8),
            Text(
              label,
              style: const TextStyle(fontSize: 13, color: Colors.black54),
            ),
            if (value == null)
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: SizedBox(
                  width: 70,
                  child: Shimmer(child: SkeletonBox(height: 16)),
                ),
              )
            else
              CoinText(
                value,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _menuTile(
    IconData icon,
    String title,
    String subtitle, {
    int badgeCount = 0,
    VoidCallback? onTap,
  }) {
    return ListTile(
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: Colors.amber[50],
          borderRadius: BorderRadius.circular(20),
        ),
        child: Icon(icon, color: Colors.amber[700]),
      ),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w500)),
      subtitle: Text(subtitle, style: const TextStyle(fontSize: 13)),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (badgeCount > 0)
            Container(
              constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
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
          const SizedBox(width: 8),
          const Icon(Icons.chevron_right, color: Colors.black38),
        ],
      ),
      onTap: onTap,
    );
  }
}

class _ReadyToReviewUser {
  const _ReadyToReviewUser({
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

class _TalentPhoto {
  const _TalentPhoto.network(this.value, {this.mediaId = ''}) : isLocal = false;

  const _TalentPhoto.file(this.value) : isLocal = true, mediaId = '';

  final String value;
  final bool isLocal;
  final String mediaId;

  bool get isEmpty => !isLocal && value.isEmpty;

  /// Null when there is no photo yet.
  ImageProvider? get provider {
    if (isEmpty) {
      return null;
    }
    if (isLocal) {
      return FileImage(File(value));
    }
    return NetworkImage(value);
  }

  Widget buildImage({BoxFit fit = BoxFit.cover}) {
    if (isEmpty) {
      return const Icon(Icons.person_rounded, size: 96, color: Colors.white70);
    }
    if (isLocal) {
      return Image.file(File(value), fit: fit);
    }
    return Image.network(value, fit: fit);
  }
}

class _TalentProfileSheetFrame extends StatelessWidget {
  const _TalentProfileSheetFrame({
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
              Row(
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
              const SizedBox(height: 18),
              child,
            ],
          ),
        );
      },
    );
  }
}

class _TalentReadyToReviewSheet extends StatelessWidget {
  const _TalentReadyToReviewSheet({
    required this.readyToReviewUsers,
    required this.onReviewTap,
  });

  final List<_ReadyToReviewUser> readyToReviewUsers;
  final Future<void> Function(_ReadyToReviewUser user) onReviewTap;

  @override
  Widget build(BuildContext context) {
    return _TalentProfileSheetFrame(
      title: tr('Ready to Review Users', 'Siap Mengulas Pengguna'),
      subtitle: tr(
        'Give a review after each completed session',
        'Beri ulasan setelah setiap sesi selesai',
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF3F3),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: const Color(0xFFF4C5CB)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: const Color(0xFFE34B57).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(
                        Icons.notification_important_rounded,
                        color: Color(0xFFE34B57),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tr('Ready to review', 'Siap diulas'),
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 16,
                            ),
                          ),
                          Text(
                            readyToReviewUsers.isEmpty
                                ? tr(
                                    'No completed sessions are waiting for your rating.',
                                    'Belum ada sesi selesai yang menunggu penilaian darimu.',
                                  )
                                : tr(
                                    '${readyToReviewUsers.length} completed session${readyToReviewUsers.length == 1 ? '' : 's'} need your review.',
                                    '${readyToReviewUsers.length} sesi selesai menunggu ulasanmu.',
                                  ),
                            style: const TextStyle(color: Color(0xFF8B6F70)),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (readyToReviewUsers.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  ...readyToReviewUsers.map(
                    (user) => Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 24,
                              backgroundImage: user.avatarUrl.isEmpty
                                  ? null
                                  : NetworkImage(user.avatarUrl),
                              child: user.avatarUrl.isEmpty
                                  ? const Icon(Icons.person_rounded)
                                  : null,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    user.name,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 15,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    user.sessionLabel,
                                    style: const TextStyle(
                                      color: Color(0xFF7E746E),
                                      fontSize: 13,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    user.dateLabel,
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
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF2B211C),
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                              onPressed: () {
                                Navigator.pop(context);
                                WidgetsBinding.instance.addPostFrameCallback((
                                  _,
                                ) {
                                  onReviewTap(user);
                                });
                              },
                              child: Text(tr('Review', 'Ulas')),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TalentReviewsSheet extends StatelessWidget {
  const _TalentReviewsSheet({required this.reviews});

  final ReceivedReviews reviews;

  @override
  Widget build(BuildContext context) {
    return _TalentProfileSheetFrame(
      title: tr('Reviews', 'Ulasan'),
      subtitle: tr(
        'Reviews from users, shown without names or photos',
        'Ulasan dari pengguna, ditampilkan tanpa nama dan foto',
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Row(
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      reviews.averageLabel,
                      style: const TextStyle(
                        fontSize: 36,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: List.generate(
                        5,
                        (index) => Icon(
                          Icons.star_rounded,
                          size: 18,
                          color: index < reviews.averageRating.round()
                              ? const Color(0xFFF1B62D)
                              : const Color(0xFFE1D8CF),
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      tr(
                        '${reviews.reviewCount} review',
                        '${reviews.reviewCount} ulasan',
                      ),
                      style: const TextStyle(color: Colors.black54),
                    ),
                  ],
                ),
                const SizedBox(width: 20),
                Expanded(
                  child: Column(
                    children: [
                      for (var stars = 5; stars >= 1; stars--)
                        _ratingBar(stars, reviews.breakdown[stars] ?? 0),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (reviews.reviewCount == 0)
            Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(
                child: Text(
                  tr(
                    'No reviews from users yet.',
                    'Belum ada ulasan dari pengguna.',
                  ),
                  style: TextStyle(color: Colors.black54),
                ),
              ),
            ),
          ...reviews.reviews.map(
            (review) => Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      CircleAvatar(
                        radius: 22,
                        backgroundColor: const Color(0xFFFFF1E2),
                        child: Text(
                          review.emoji,
                          style: const TextStyle(fontSize: 22),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              tr('Anonymous', 'Anonim'),
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                              ),
                            ),
                            Text(
                              review.ageLabel(),
                              style: const TextStyle(
                                color: Colors.black54,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: List.generate(
                      5,
                      (index) => Icon(
                        Icons.star_rounded,
                        size: 18,
                        color: index < review.rating
                            ? const Color(0xFFF1B62D)
                            : const Color(0xFFE1D8CF),
                      ),
                    ),
                  ),
                  if (review.comment.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      review.comment,
                      style: const TextStyle(
                        color: Colors.black87,
                        height: 1.45,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _ratingBar(int stars, int count) {
    final share = reviews.reviewCount == 0 ? 0.0 : count / reviews.reviewCount;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          SizedBox(
            width: 14,
            child: Text('$stars', style: const TextStyle(fontSize: 12)),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: share,
                minHeight: 6,
                backgroundColor: const Color(0xFFF1EAE2),
                color: const Color(0xFFF1B62D),
              ),
            ),
          ),
          const SizedBox(width: 6),
          SizedBox(
            width: 22,
            child: Text(
              '$count',
              textAlign: TextAlign.right,
              style: const TextStyle(fontSize: 12, color: Colors.black54),
            ),
          ),
        ],
      ),
    );
  }
}

class _TalentMeetScheduleSheet extends StatelessWidget {
  const _TalentMeetScheduleSheet({required this.hostName});

  final String hostName;

  @override
  Widget build(BuildContext context) {
    return _TalentProfileSheetFrame(
      title: tr('Schedule & Availability', 'Jadwal & Ketersediaan'),
      subtitle: tr(
        'Meet schedules and holiday dates for offline sessions',
        'Jadwal pertemuan dan tanggal libur untuk sesi luring',
      ),
      child: ValueListenableBuilder<List<DemoMeetRequest>>(
        valueListenable: demoScheduleStore,
        builder: (context, _, __) {
          final meetRequests = demoScheduleStore.value;
          final holidayDates = demoScheduleStore.holidayDatesForHost(
            hostName,
            talentAccountId: AuthSession.instance.accountId,
          );

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr('Meet Schedule', 'Jadwal Pertemuan'),
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              if (meetRequests.isEmpty)
                _profileEmptyState(
                  icon: Icons.event_busy_rounded,
                  title: tr(
                    'No meet schedules yet',
                    'Belum ada jadwal pertemuan',
                  ),
                  subtitle: tr(
                    'Offline meet requests accepted by users will appear here.',
                    'Permintaan pertemuan luring yang sudah diterima akan muncul di sini.',
                  ),
                )
              else
                ...meetRequests.map(
                  (request) => Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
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
                              radius: 22,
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
                                    ),
                                  ),
                                  Text(
                                    request.dateLabel,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: Colors.black54,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            _meetStatusBadge(request.status),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text(
                          '${request.startTimeLabel} - ${request.endTimeLabel} • ${request.durationLabel}',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          request.meetingAddress,
                          style: const TextStyle(color: Colors.black87),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          tr(
                            'Landmark: ${request.landmark}',
                            'Patokan: ${request.landmark}',
                          ),
                          style: const TextStyle(
                            color: Colors.black54,
                            fontSize: 12,
                          ),
                        ),
                        if (request.mapsUrl.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          SelectableText(
                            tr(
                              'Map: ${request.mapsUrl}',
                              'Peta: ${request.mapsUrl}',
                            ),
                            style: const TextStyle(
                              color: Color(0xFF2B6CB0),
                              fontSize: 12,
                            ),
                          ),
                        ],
                        if (request.dressCode.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            tr(
                              'Dress code: ${request.dressCode}',
                              'Kode berpakaian: ${request.dressCode}',
                            ),
                            style: const TextStyle(
                              color: Colors.black54,
                              fontSize: 12,
                            ),
                          ),
                        ],
                        const SizedBox(height: 4),
                        Text(
                          tr(
                            'You travel to the meeting point yourself; the user does not pick you up.',
                            'Kamu berangkat sendiri ke titik temu; pengguna tidak menjemput.',
                          ),
                          style: TextStyle(color: Colors.black54, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 18),
              Text(
                tr('Unavailable Dates', 'Tanggal Tidak Tersedia'),
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              if (holidayDates.isEmpty)
                _profileEmptyState(
                  icon: Icons.calendar_today_rounded,
                  title: tr(
                    'No closed dates yet',
                    'Belum ada tanggal yang ditutup',
                  ),
                  subtitle: tr(
                    'Dates closed from availability settings will be listed here.',
                    'Tanggal yang ditutup dari pengaturan ketersediaan akan muncul di sini.',
                  ),
                )
              else
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: holidayDates
                      .map(
                        (date) => Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFE8EB),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            formatDemoDate(date),
                            style: const TextStyle(
                              color: Color(0xFFE34A57),
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      )
                      .toList(),
                ),
            ],
          );
        },
      ),
    );
  }
}

Widget _profileEmptyState({
  required IconData icon,
  required String title,
  required String subtitle,
}) {
  return Container(
    padding: const EdgeInsets.all(24),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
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

Widget _meetStatusBadge(DemoMeetRequestStatus status) {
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

String _formatCoins(int value) {
  final digits = value.toString();
  final buffer = StringBuffer();
  for (var index = 0; index < digits.length; index++) {
    final reverseIndex = digits.length - index;
    buffer.write(digits[index]);
    if (reverseIndex > 1 && reverseIndex % 3 == 1) {
      buffer.write(',');
    }
  }
  return buffer.toString();
}
