import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/auth/auth_session.dart';
import '../../core/l10n/app_language.dart';
import '../../core/services/auth_service.dart';
import '../../shared/demo_schedule_store.dart';
import 'coin_text.dart';

/// At most this many photos and videos go with one report.
const reportMaxPhotos = 2;
const reportMaxVideoSeconds = 15;

/// Picks evidence files; replaced in tests.
abstract class EvidencePicker {
  Future<String?> photo(ImageSource source);
  Future<String?> video(ImageSource source);
}

class _DeviceEvidencePicker implements EvidencePicker {
  final _picker = ImagePicker();

  // No resizing or quality setting: the original file is sent, as evidence.
  @override
  Future<String?> photo(ImageSource source) async =>
      (await _picker.pickImage(source: source))?.path;

  @override
  Future<String?> video(ImageSource source) async => (await _picker.pickVideo(
    source: source,
    maxDuration: const Duration(seconds: reportMaxVideoSeconds),
  ))?.path;
}

/// Reports a problem with a meetup, by the user or the talent, with up to
/// 2 photos and a 15-second video. Closes with `true` once it is sent.
class ReportProblemDialog extends StatefulWidget {
  const ReportProblemDialog({
    super.key,
    required this.request,
    this.isUser,
    this.picker,
  });

  final DemoMeetRequest request;

  /// Who reports; by default worked out from the signed-in account.
  final bool? isUser;
  final EvidencePicker? picker;

  @override
  State<ReportProblemDialog> createState() => _ReportProblemDialogState();
}

class _ReportProblemDialogState extends State<ReportProblemDialog> {
  final _formKey = GlobalKey<FormState>();
  final _detailsController = TextEditingController();
  late final EvidencePicker _picker = widget.picker ?? _DeviceEvidencePicker();
  BookingReportReason? _reason;
  final List<String> _photos = [];
  String? _video;
  bool _isSending = false;
  String? _errorMessage;

  bool get _isUser =>
      widget.isUser ??
      AuthSession.instance.accountId == widget.request.userAccountId;

  @override
  void dispose() {
    _detailsController.dispose();
    super.dispose();
  }

  Future<ImageSource?> _askSource({required bool video}) {
    return showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(
                video ? Icons.videocam_outlined : Icons.photo_camera_outlined,
              ),
              title: Text(
                video
                    ? tr('Record a video', 'Rekam video')
                    : tr('Take a photo', 'Ambil foto'),
              ),
              onTap: () => Navigator.pop(context, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: Text(tr('Choose from gallery', 'Pilih dari galeri')),
              onTap: () => Navigator.pop(context, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _addPhoto() async {
    final source = await _askSource(video: false);
    if (source == null) {
      return;
    }
    final path = await _picker.photo(source);
    if (path != null && mounted && _photos.length < reportMaxPhotos) {
      setState(() => _photos.add(path));
    }
  }

  Future<void> _addVideo() async {
    final source = await _askSource(video: true);
    if (source == null) {
      return;
    }
    final path = await _picker.video(source);
    if (path != null && mounted) {
      setState(() => _video = path);
    }
  }

  Future<void> _send() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    setState(() {
      _isSending = true;
      _errorMessage = null;
    });
    try {
      await demoScheduleStore.report(
        widget.request.id,
        reason: _reason!,
        details: _detailsController.text.trim(),
        photoPaths: List.of(_photos),
        videoPath: _video,
      );
      if (mounted) {
        Navigator.pop(context, true);
      }
    } catch (error) {
      // The booking may have changed, or the report may have arrived anyway.
      demoScheduleStore.refresh().ignore();
      if (mounted) {
        setState(() {
          _isSending = false;
          _errorMessage = error is AuthServiceException
              ? error.message
              : tr(
                  'The report could not be sent. Check your connection, then try again.',
                  'Laporan gagal dikirim. Periksa koneksi, lalu coba lagi.',
                );
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final request = widget.request;
    final reasons = request.reportReasonsFor(isUser: _isUser);
    final otherName = _isUser ? request.hostName : request.userName;
    return AlertDialog(
      title: Text(tr('Report a problem', 'Laporkan masalah')),
      scrollable: true,
      content: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('$otherName • ${request.dateLabel}'),
            const SizedBox(height: 16),
            DropdownButtonFormField<BookingReportReason>(
              key: const ValueKey('report-reason'),
              isExpanded: true,
              decoration: InputDecoration(
                labelText: tr('Problem', 'Masalah'),
                border: const OutlineInputBorder(),
              ),
              items: [
                for (final reason in reasons)
                  DropdownMenuItem(
                    value: reason,
                    child: Text(reason.label, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: _isSending
                  ? null
                  : (reason) => setState(() => _reason = reason),
              validator: (reason) => reason == null
                  ? tr('Choose the problem first', 'Pilih masalahnya dulu')
                  : null,
            ),
            if (!request.hasStarted) ...[
              const SizedBox(height: 6),
              Text(
                tr(
                  '"Did not come" can be reported once the meetup has started.',
                  '"Tidak datang" bisa dilaporkan setelah jam mulai meetup.',
                ),
                style: const TextStyle(fontSize: 12, color: Colors.black54),
              ),
            ],
            const SizedBox(height: 12),
            TextFormField(
              controller: _detailsController,
              enabled: !_isSending,
              maxLength: 1000,
              minLines: 2,
              maxLines: 4,
              decoration: InputDecoration(
                labelText: _reason == BookingReportReason.other
                    ? tr('Explanation (required)', 'Penjelasan (wajib)')
                    : tr('Explanation (optional)', 'Penjelasan (opsional)'),
                border: const OutlineInputBorder(),
              ),
              validator: (details) =>
                  _reason == BookingReportReason.other &&
                      (details ?? '').trim().isEmpty
                  ? tr('Describe the problem', 'Jelaskan masalahnya')
                  : null,
            ),
            Text(
              tr(
                'Evidence (optional): up to 2 photos and 1 video of 15 seconds',
                'Bukti (opsional): maks 2 foto dan 1 video 15 detik',
              ),
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (index, path) in _photos.indexed)
                  _EvidenceTile(
                    key: ValueKey('report-photo-$index'),
                    preview: _PhotoPreview(path),
                    onRemove: _isSending
                        ? null
                        : () => setState(() => _photos.removeAt(index)),
                  ),
                if (_video != null)
                  _EvidenceTile(
                    key: const ValueKey('report-video'),
                    preview: const ColoredBox(
                      color: Color(0xFF1F2937),
                      child: Center(
                        child: Icon(
                          Icons.play_circle_outline_rounded,
                          color: Colors.white,
                          size: 30,
                        ),
                      ),
                    ),
                    onRemove: _isSending
                        ? null
                        : () => setState(() => _video = null),
                  ),
                if (_photos.length < reportMaxPhotos)
                  _AddEvidenceButton(
                    key: const ValueKey('report-add-photo'),
                    icon: Icons.add_a_photo_outlined,
                    label: tr('Photo', 'Foto'),
                    onTap: _isSending ? null : _addPhoto,
                  ),
                if (_video == null)
                  _AddEvidenceButton(
                    key: const ValueKey('report-add-video'),
                    icon: Icons.videocam_outlined,
                    label: tr('Video', 'Video'),
                    onTap: _isSending ? null : _addVideo,
                  ),
              ],
            ),
            const SizedBox(height: 12),
            CoinText(
              _isUser
                  ? tr(
                      '${request.coinsLabel} stay held until the admin decides. The talent does not see your reason, explanation or evidence. A report cannot be withdrawn.',
                      '${request.coinsLabel} tetap ditahan sampai admin memutuskan. Talent tidak melihat alasan, penjelasan, maupun buktimu. Laporan tidak bisa ditarik kembali.',
                    )
                  : tr(
                      'The coins stay held until the admin decides. The user does not see your reason, explanation or evidence. A report cannot be withdrawn.',
                      'Koin tetap ditahan sampai admin memutuskan. User tidak melihat alasan, penjelasan, maupun buktimu. Laporan tidak bisa ditarik kembali.',
                    ),
              style: const TextStyle(fontSize: 12, height: 1.4),
            ),
            if (_errorMessage != null) ...[
              const SizedBox(height: 8),
              Text(
                _errorMessage!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSending ? null : () => Navigator.pop(context, false),
          child: Text(tr('Back', 'Kembali')),
        ),
        FilledButton(
          key: const ValueKey('report-send'),
          onPressed: _isSending ? null : _send,
          child: _isSending
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : Text(tr('Send report', 'Kirim laporan')),
        ),
      ],
    );
  }
}

class _PhotoPreview extends StatelessWidget {
  const _PhotoPreview(this.path);

  final String path;

  @override
  Widget build(BuildContext context) {
    return Image.file(
      File(path),
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => const ColoredBox(
        color: Color(0xFFE5E7EB),
        child: Icon(Icons.image_outlined, color: Colors.black45),
      ),
    );
  }
}

class _EvidenceTile extends StatelessWidget {
  const _EvidenceTile({super.key, required this.preview, this.onRemove});

  final Widget preview;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 64,
      height: 64,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ClipRRect(borderRadius: BorderRadius.circular(10), child: preview),
          Positioned(
            top: 2,
            right: 2,
            child: InkWell(
              onTap: onRemove,
              customBorder: const CircleBorder(),
              child: Container(
                padding: const EdgeInsets.all(2),
                decoration: const BoxDecoration(
                  color: Color(0x99000000),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.close, size: 14, color: Colors.white),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AddEvidenceButton extends StatelessWidget {
  const _AddEvidenceButton({
    super.key,
    required this.icon,
    required this.label,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: 64,
        height: 64,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFFD6CCC2)),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 22, color: const Color(0xFF8B5A3C)),
            const SizedBox(height: 2),
            Text(label, style: const TextStyle(fontSize: 11)),
          ],
        ),
      ),
    );
  }
}
