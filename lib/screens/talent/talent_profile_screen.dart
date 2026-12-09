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
import '../../core/services/talent_payout_service.dart';
import '../../core/services/talent_availability_service.dart';
import '../../core/services/talent_profile_service.dart';
import '../../shared/demo_schedule_store.dart';
import '../shared/loading_splash.dart';
import '../shared/review_composer_sheet.dart';
import 'talent_portfolio_section.dart';
import 'talent_withdraw_widgets.dart';
import 'talent_ui_shared.dart';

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
  static const String _defaultTalentAvatarUrl =
      'https://images.unsplash.com/photo-1534528741775-53994a69daeb?w=200';
  final ImagePicker _imagePicker = ImagePicker();
  List<_ReadyToReviewUser> _readyToReviewUsers = const [];
  bool isOnline = true;
  /// From the server; 0 until it answers.
  int coinBalance = 0;

  /// Reviews this talent received from users. Anonymous both ways.
  ReceivedReviews _receivedReviews = ReceivedReviews.empty;
  String _displayName = 'Talent';
  String _email = '-';
  _TalentPhoto profilePhoto = const _TalentPhoto.network(
    _defaultTalentAvatarUrl,
  );
  List<_TalentPhoto> portfolioPhotos = const [];

  @override
  void initState() {
    super.initState();
    _loadReadyToReview();
    _loadReceivedReviews();
    _loadWallet();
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

  Future<void> _refreshProfileData() async {
    unawaited(_loadWallet());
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
        const SnackBar(
          content: Text(
            'Maksimal 5 foto portfolio. Hapus foto dulu untuk menambah foto baru.',
          ),
        ),
      );
      return;
    }

    final source = await _choosePortfolioSource('Tambah foto portfolio');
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
          content: Text(error.message ?? 'Akses galeri tidak tersedia.'),
        ),
      );
      return;
    } catch (_) {
      if (!mounted) {
        return;
      }
      scaffoldMessenger.showSnackBar(
        const SnackBar(content: Text('Gagal membuka galeri di perangkat ini.')),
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
          title: const Text('Tambah Foto Portfolio'),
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
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Tambahkan'),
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
            message: 'Mengunggah foto portfolio...',
          );

      if (!mounted) {
        return;
      }

      setState(() {
        portfolioPhotos = _mapPortfolioPhotos(profile.portfolioPhotos);
      });

      scaffoldMessenger.showSnackBar(
        const SnackBar(content: Text('Foto portfolio berhasil ditambahkan.')),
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
        const SnackBar(
          content: Text('Gagal menambahkan foto portfolio. Coba lagi.'),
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
                title: const Text('Pilih dari galeri'),
                onTap: () => Navigator.pop(sheetContext, ImageSource.gallery),
              ),
              ListTile(
                leading: const Icon(Icons.photo_camera_outlined),
                title: const Text('Ambil foto'),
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
        const SnackBar(content: Text('Foto ini belum tersimpan di server.')),
      );
      return false;
    }

    final source = await _choosePortfolioSource('Ganti foto ${index + 1}');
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
          SnackBar(content: Text(error.message ?? 'Akses foto tidak tersedia.')),
        );
      }
      return false;
    } catch (_) {
      if (mounted) {
        scaffoldMessenger.showSnackBar(
          const SnackBar(content: Text('Gagal membuka foto di perangkat ini.')),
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
        title: const Text('Ganti Foto Portfolio'),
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
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Ganti'),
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
            message: 'Mengganti foto portfolio...',
          );
      if (!mounted) {
        return false;
      }
      setState(() {
        portfolioPhotos = _mapPortfolioPhotos(profile.portfolioPhotos);
      });
      scaffoldMessenger.showSnackBar(
        const SnackBar(content: Text('Foto portfolio berhasil diganti.')),
      );
      return true;
    } on AuthServiceException catch (error) {
      if (mounted) {
        scaffoldMessenger.showSnackBar(SnackBar(content: Text(error.message)));
      }
    } catch (_) {
      if (mounted) {
        scaffoldMessenger.showSnackBar(
          const SnackBar(
            content: Text('Gagal mengganti foto portfolio. Coba lagi.'),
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
        const SnackBar(
          content: Text('Foto ini belum memiliki media id dari backend.'),
        ),
      );
      return false;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Hapus Foto Portfolio'),
          content: const Text(
            'Foto ini akan hilang dari profilmu dan tidak bisa dikembalikan.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFD94841),
              ),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Hapus'),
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
            message: 'Menghapus foto portfolio...',
          );

      if (!mounted) {
        return false;
      }

      setState(() {
        portfolioPhotos = _mapPortfolioPhotos(profile.portfolioPhotos);
      });

      scaffoldMessenger.showSnackBar(
        const SnackBar(content: Text('Foto portfolio berhasil dihapus.')),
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
        const SnackBar(
          content: Text('Gagal menghapus foto portfolio. Coba lagi.'),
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
                    title: const Text('Open Camera'),
                    subtitle: const Text('Take a new profile photo'),
                    onTap: () => Navigator.pop(context, ImageSource.camera),
                  )
                else
                  const ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      backgroundColor: Color(0xFFF2ECE4),
                      child: Icon(
                        Icons.photo_camera_rounded,
                        color: Color(0xFF9A8F82),
                      ),
                    ),
                    title: Text('Open Camera'),
                    subtitle: Text(
                      'Sementara hanya tersedia di Android atau perangkat fisik yang sudah diverifikasi.',
                    ),
                  ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const CircleAvatar(
                    backgroundColor: Color(0xFFFFF1E3),
                    child: Icon(Icons.photo_library_rounded),
                  ),
                  title: const Text('Get from Device'),
                  subtitle: const Text('Choose a photo from your device'),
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
            error.message ?? 'Akses kamera atau galeri tidak tersedia.',
          ),
        ),
      );
      return;
    } catch (_) {
      if (!mounted) {
        return;
      }
      scaffoldMessenger.showSnackBar(
        const SnackBar(
          content: Text('Gagal membuka kamera atau galeri di perangkat ini.'),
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
          title: const Text('Confirm Photo Upload'),
          content: const Text('Gunakan foto ini sebagai foto profil Anda?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Confirm'),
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
            message: 'Mengunggah foto profil...',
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
        const SnackBar(content: Text('Foto profil berhasil diperbarui.')),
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
        const SnackBar(
          content: Text('Gagal mengunggah foto profil. Coba lagi.'),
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
                    label: const Text('Change Photo'),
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
      barrierLabel: 'Portfolio preview',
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
                                label: const Text('Ganti'),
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
                                label: const Text('Hapus'),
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
      title: 'Review User',
      subtitle:
          'Add your rating, write your review, and attach a photo if needed.',
      targetName: user.name,
      targetAvatar: user.avatarUrl,
      sessionLabel: user.sessionLabel,
      confirmLabel: 'Confirm User Review',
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
          const SnackBar(content: Text('Gagal mengirim review. Coba lagi.')),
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
          'Review untuk ${user.name} terkirim (${result.rating} bintang).',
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
        title: 'Riwayat Withdraw',
        subtitle: 'Status pencairan koin ke rekening kamu',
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
        title: 'Withdraw Koin',
        subtitle: 'Cairkan koin ke rekening bank atau e-wallet kamu.',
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
          'Withdraw ${_formatCoins(result.coinAmount)} koin ke '
          '${result.payoutAccount.providerName} sedang diproses.',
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
          RefreshIndicator(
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
                        const Text(
                          'My Profile',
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
                                          '${_receivedReviews.reviewCount} review',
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
                        const Text(
                          'Your Stats',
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
                              'Total Earnings',
                              '🪙 45,230',
                            ),
                            const SizedBox(width: 12),
                            _statCard(Icons.access_time, 'Total Hours', '582h'),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            _statCard(Icons.chat, 'Total Chats', '1,234'),
                            const SizedBox(width: 12),
                            _statCard(
                              Icons.remove_red_eye,
                              'Profile Views',
                              '12.5k',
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
                              const Text(
                                'Available Balance',
                                style: TextStyle(
                                  color: Colors.white70,
                                  fontSize: 13,
                                ),
                              ),
                              Text(
                                '🪙 ${_formatCoins(coinBalance)} Coins',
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
                                child: const Text('Withdraw Earnings'),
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
                            'Ready to Review Users',
                            _readyToReviewUsers.isEmpty
                                ? 'No users are waiting for a review right now'
                                : '${_readyToReviewUsers.length} user${_readyToReviewUsers.length == 1 ? '' : 's'} waiting for your review',
                            badgeCount: _readyToReviewUsers.length,
                            onTap: _openReviewsSheet,
                          ),
                          _menuTile(
                            Icons.reviews_rounded,
                            'Reviews',
                            'See reviews written by users about you',
                            onTap: _openReceivedReviewsSheet,
                          ),
                          _menuTile(
                            Icons.access_time,
                            'Schedule & Availability',
                            'See meet schedules and availability',
                            onTap: _openScheduleAvailabilitySheet,
                          ),
                          _menuTile(
                            Icons.account_balance_wallet,
                            'Riwayat Withdraw',
                            'Status pencairan koin dan rekening tujuan',
                            onTap: _openPaymentHistorySheet,
                          ),
                          _menuTile(
                            Icons.settings,
                            'Settings',
                            'Privacy & preferences',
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
                        label: const Text('Logout'),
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

  Widget _statCard(IconData icon, String label, String value) {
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
            Text(
              value,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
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

  ImageProvider get provider {
    if (isLocal) {
      return FileImage(File(value));
    }
    return NetworkImage(value);
  }

  Widget buildImage({BoxFit fit = BoxFit.cover}) {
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
      title: 'Ready to Review Users',
      subtitle: 'Give a review after each completed session',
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
                          const Text(
                            'Ready to review',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 16,
                            ),
                          ),
                          Text(
                            readyToReviewUsers.isEmpty
                                ? 'No completed sessions are waiting for your rating.'
                                : '${readyToReviewUsers.length} completed session${readyToReviewUsers.length == 1 ? '' : 's'} need your review.',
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
                              child: const Text('Review'),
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
      title: 'Reviews',
      subtitle: 'Review dari user, ditampilkan tanpa nama dan foto',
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
                      '${reviews.reviewCount} review',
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
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(
                child: Text(
                  'Belum ada review dari user.',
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
                            const Text(
                              'Anonim',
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
      title: 'Schedule & Availability',
      subtitle: 'Meet schedules and holiday dates for offline sessions',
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
              const Text(
                'Meet Schedule',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              if (meetRequests.isEmpty)
                _profileEmptyState(
                  icon: Icons.event_busy_rounded,
                  title: 'No meet schedules yet',
                  subtitle:
                      'Offline meet requests accepted by users will appear here.',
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
                          'Landmark: ${request.landmark}',
                          style: const TextStyle(
                            color: Colors.black54,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 18),
              const Text(
                'Unavailable Dates',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              if (holidayDates.isEmpty)
                _profileEmptyState(
                  icon: Icons.calendar_today_rounded,
                  title: 'No closed dates yet',
                  subtitle:
                      'Dates closed from availability settings will be listed here.',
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
      label = 'Pending';
      break;
    case DemoMeetRequestStatus.accepted:
      bgColor = const Color(0xFFE6F7EC);
      textColor = const Color(0xFF218C4F);
      label = 'Accepted';
      break;
    case DemoMeetRequestStatus.rejected:
      bgColor = const Color(0xFFFFE8E8);
      textColor = const Color(0xFFD54343);
      label = 'Rejected';
      break;
    case DemoMeetRequestStatus.cancelled:
      bgColor = const Color(0xFFFFE8E8);
      textColor = const Color(0xFFD54343);
      label = 'Cancelled';
      break;
    case DemoMeetRequestStatus.completed:
      bgColor = const Color(0xFFE8F1FF);
      textColor = const Color(0xFF356AC3);
      label = 'Completed';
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

