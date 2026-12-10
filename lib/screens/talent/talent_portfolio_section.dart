import 'dart:io';

import 'package:flutter/material.dart';
import '../../core/l10n/app_language.dart';
import '../shared/skeleton.dart';

const _accent = Color(0xFFB45309);
const _soft = Color(0xFFFFF6EA);
const _softBorder = Color(0xFFF2DFC1);

/// One portfolio photo: a server photo (with its media id) or a local file.
class PortfolioPhotoItem {
  const PortfolioPhotoItem({
    required this.source,
    required this.isLocal,
    this.mediaId = '',
  });

  final String source;
  final bool isLocal;
  final String mediaId;
}

/// A portfolio photo that fades in, with a quiet placeholder while it loads
/// and a clear sign when it cannot be shown.
class PortfolioImage extends StatelessWidget {
  const PortfolioImage({
    super.key,
    required this.photo,
    this.fit = BoxFit.cover,
    this.dark = false,
  });

  final PortfolioPhotoItem photo;
  final BoxFit fit;

  /// On the black full-screen viewer.
  final bool dark;

  Widget _broken() => Container(
    color: dark ? Colors.transparent : const Color(0xFFF1ECE6),
    alignment: Alignment.center,
    child: Icon(
      Icons.broken_image_outlined,
      color: dark ? Colors.white54 : Colors.black38,
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (photo.isLocal) {
      return Image.file(
        File(photo.source),
        fit: fit,
        errorBuilder: (_, _, _) => _broken(),
      );
    }
    return Image.network(
      photo.source,
      fit: fit,
      frameBuilder: (context, child, frame, loadedAtOnce) => loadedAtOnce
          ? child
          : AnimatedOpacity(
              opacity: frame == null ? 0 : 1,
              duration: const Duration(milliseconds: 250),
              child: child,
            ),
      loadingBuilder: (context, child, progress) {
        if (progress == null) {
          return child;
        }
        return SkeletonBlock(dark: dark);
      },
      errorBuilder: (_, _, _) => _broken(),
    );
  }
}

/// The talent's own portfolio: one large photo and four small ones, with
/// empty places to add more. Tap a photo to view it; its menu changes or
/// deletes it.
class TalentPortfolioSection extends StatelessWidget {
  const TalentPortfolioSection({
    super.key,
    required this.photos,
    required this.maxPhotos,
    required this.onAdd,
    required this.onOpen,
    required this.onReplace,
    required this.onDelete,
  });

  final List<PortfolioPhotoItem> photos;
  final int maxPhotos;
  final VoidCallback onAdd;
  final ValueChanged<int> onOpen;
  final ValueChanged<int> onReplace;
  final ValueChanged<int> onDelete;

  Future<void> _openMenu(BuildContext context, int index) async {
    final action = await showModalBottomSheet<String>(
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
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  tr(
                    'Photo ${index + 1} of ${photos.length}',
                    'Foto ${index + 1} dari ${photos.length}',
                  ),
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                  ),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.zoom_out_map_rounded),
                title: Text(tr('View photo', 'Lihat foto')),
                onTap: () => Navigator.pop(sheetContext, 'view'),
              ),
              ListTile(
                leading: const Icon(Icons.flip_camera_ios_outlined),
                title: Text(tr('Replace photo', 'Ganti foto')),
                subtitle: Text(
                  tr(
                    'The new photo takes the same position',
                    'Foto baru menempati posisi yang sama',
                  ),
                ),
                onTap: () => Navigator.pop(sheetContext, 'replace'),
              ),
              ListTile(
                leading: const Icon(
                  Icons.delete_outline_rounded,
                  color: Color(0xFFD94841),
                ),
                title: Text(
                  tr('Delete photo', 'Hapus foto'),
                  style: TextStyle(color: Color(0xFFD94841)),
                ),
                onTap: () => Navigator.pop(sheetContext, 'delete'),
              ),
            ],
          ),
        ),
      ),
    );
    switch (action) {
      case 'view':
        onOpen(index);
      case 'replace':
        onReplace(index);
      case 'delete':
        onDelete(index);
    }
  }

  Widget _slot(BuildContext context, int index, {bool large = false}) {
    if (index >= photos.length) {
      return _EmptySlot(
        large: large,
        // Only the next free place is a button; the rest just show room.
        isNext: index == photos.length,
        onTap: onAdd,
      );
    }
    return _PhotoSlot(
      photo: photos[index],
      index: index,
      large: large,
      onTap: () => onOpen(index),
      onMenu: () => _openMenu(context, index),
    );
  }

  @override
  Widget build(BuildContext context) {
    final count = photos.length;
    final isFull = count >= maxPhotos;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 4)],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.photo_library_rounded, color: _accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  tr('Portfolio Photos', 'Foto Portofolio'),
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: isFull ? const Color(0xFFEAF8EF) : _soft,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '$count / $maxPhotos',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: isFull ? const Color(0xFF1E7A48) : _accent,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            isFull
                ? tr(
                    'Portfolio is full. Tap a photo to view, replace or delete it.',
                    'Portofolio penuh. Ketuk foto untuk melihat, mengganti, atau menghapus.',
                  )
                : tr(
                    'Users see these photos on your profile. Tap a photo to view, replace or delete it.',
                    'Foto ini dilihat pengguna di profilmu. Ketuk foto untuk melihat, mengganti, atau menghapus.',
                  ),
            style: const TextStyle(fontSize: 12, color: Colors.black54),
          ),
          const SizedBox(height: 12),
          // One large photo on the left, four small ones in a 2x2 grid.
          LayoutBuilder(
            builder: (context, constraints) {
              const gap = 8.0;
              final small = (constraints.maxWidth - gap * 2) / 4;
              final large = small * 2 + gap;
              return SizedBox(
                height: large,
                child: Row(
                  children: [
                    SizedBox(
                      width: large,
                      height: large,
                      child: _slot(context, 0, large: true),
                    ),
                    const SizedBox(width: gap),
                    Expanded(
                      child: Column(
                        children: [
                          for (final row in const [1, 3]) ...[
                            if (row == 3) const SizedBox(height: gap),
                            Expanded(
                              child: Row(
                                children: [
                                  Expanded(child: _slot(context, row)),
                                  const SizedBox(width: gap),
                                  Expanded(child: _slot(context, row + 1)),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _PhotoSlot extends StatelessWidget {
  const _PhotoSlot({
    required this.photo,
    required this.index,
    required this.large,
    required this.onTap,
    required this.onMenu,
  });

  final PortfolioPhotoItem photo;
  final int index;
  final bool large;
  final VoidCallback onTap;
  final VoidCallback onMenu;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(large ? 18 : 14),
      child: Stack(
        fit: StackFit.expand,
        children: [
          PortfolioImage(photo: photo),
          Material(
            color: Colors.transparent,
            child: InkWell(onTap: onTap, onLongPress: onMenu),
          ),
          Positioned(
            top: 4,
            right: 4,
            child: Semantics(
              button: true,
              label: tr(
                'Photo options ${index + 1}',
                'Pilihan foto ${index + 1}',
              ),
              child: InkResponse(
                onTap: onMenu,
                radius: 22,
                child: Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.45),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.more_vert_rounded,
                    color: Colors.white,
                    size: 18,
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

class _EmptySlot extends StatelessWidget {
  const _EmptySlot({
    required this.large,
    required this.isNext,
    required this.onTap,
  });

  final bool large;
  final bool isNext;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(large ? 18 : 14);
    return Material(
      color: isNext ? _soft : const Color(0xFFFBF8F4),
      borderRadius: radius,
      child: InkWell(
        borderRadius: radius,
        onTap: isNext ? onTap : null,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(
              color: isNext ? _softBorder : const Color(0xFFF0EBE4),
            ),
          ),
          alignment: Alignment.center,
          child: isNext
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.add_photo_alternate_outlined,
                      color: _accent,
                      size: large ? 32 : 24,
                    ),
                    if (large) ...[
                      const SizedBox(height: 6),
                      Text(
                        tr('Add photo', 'Tambah foto'),
                        style: TextStyle(
                          color: _accent,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ],
                )
              : const Icon(Icons.add_rounded, color: Color(0xFFE2D8CC)),
        ),
      ),
    );
  }
}
