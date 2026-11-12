// DFOI-335 · Xem ảnh và phát video đính kèm ngay trong app, như các app nhắn tin: không cần trình duyệt
// hay ứng dụng ngoài (máy thử không có trình duyệt — xem DFOI-330). Tệp đọc bằng signed URL của
// `consultationAttachments`, RLS của storage quyết định ai đọc được.
import 'dart:async';

import 'package:flutter/material.dart';
import '../../core/network/page_connection.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:photo_view/photo_view.dart';
import 'package:photo_view/photo_view_gallery.dart';
import 'package:video_player/video_player.dart';

import '../../prototype/design.dart';
import 'consultation_attachments.dart';

Future<void> openPhotoViewer(BuildContext context, List<ConsultationAttachment> images, int index) =>
    Navigator.of(context).push(PageRouteBuilder<void>(
      opaque: false,
      barrierColor: Colors.black,
      transitionDuration: const Duration(milliseconds: 220),
      reverseTransitionDuration: const Duration(milliseconds: 180),
      pageBuilder: (_, _, _) => ConnectedPage(
        offlineMessage: 'Kết nối Internet để tải ảnh đính kèm chưa có trên máy.',
        child: AttachmentPhotoViewer(images: images, initialIndex: index),
      ),
      transitionsBuilder: (_, animation, _, child) => FadeTransition(opacity: animation, child: child),
    ));

Future<void> openVideoPlayer(BuildContext context, ConsultationAttachment video) =>
    Navigator.of(context).push(ConnectedMaterialPageRoute<void>(
      requiresConnection: true,
      title: 'Video đính kèm',
      offlineMessage: 'Kết nối Internet để tải video đính kèm.',
      builder: (_) => AttachmentVideoPlayer(video: video),
    ));

/// Vuốt ngang qua các ảnh của cùng một tin; chụm hai ngón hoặc chạm đúp để phóng; chạm một lần để
/// ẩn/hiện thanh trên.
class AttachmentPhotoViewer extends StatefulWidget {
  final List<ConsultationAttachment> images;
  final int initialIndex;
  const AttachmentPhotoViewer({super.key, required this.images, this.initialIndex = 0});
  @override
  State<AttachmentPhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends State<AttachmentPhotoViewer> {
  late final _pages = PageController(initialPage: widget.initialIndex);
  late int _index = widget.initialIndex;
  late Future<List<String>> _urls = _sign();
  bool _chrome = true;

  Future<List<String>> _sign() =>
      Future.wait([for (final a in widget.images) consultationAttachments.signedUrl(a.path)]);

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.images.length;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(children: [
        FutureBuilder<List<String>>(
          future: _urls,
          builder: (context, snap) {
            if (snap.hasError) {
              return _ViewerError('Không tải được ảnh.', onRetry: () => setState(() => _urls = _sign()));
            }
            if (!snap.hasData) return const _ViewerLoading();
            final urls = snap.data!;
            return PhotoViewGallery.builder(
              pageController: _pages,
              itemCount: count,
              backgroundDecoration: const BoxDecoration(color: Colors.black),
              onPageChanged: (i) => setState(() => _index = i),
              loadingBuilder: (_, _) => const _ViewerLoading(),
              builder: (context, i) => PhotoViewGalleryPageOptions(
                key: ValueKey('photo-${widget.images[i].id}'),
                imageProvider: NetworkImage(urls[i]),
                minScale: PhotoViewComputedScale.contained,
                initialScale: PhotoViewComputedScale.contained,
                maxScale: PhotoViewComputedScale.covered * 4,
                onTapUp: (_, _, _) => setState(() => _chrome = !_chrome),
                errorBuilder: (_, _, _) => const _ViewerError('Không tải được ảnh.'),
              ),
            );
          },
        ),
        AnimatedOpacity(
          opacity: _chrome ? 1 : 0,
          duration: const Duration(milliseconds: 150),
          child: IgnorePointer(
            ignoring: !_chrome,
            child: _TopBar(trailing: count > 1 ? '${_index + 1}/$count' : null),
          ),
        ),
      ]),
    );
  }
}

/// Phát video bằng trình phát của app: play/pause ở giữa, thanh tua và thời gian ở dưới; điều khiển tự
/// ẩn sau 3 giây khi đang phát, chạm màn hình để hiện lại.
class AttachmentVideoPlayer extends StatefulWidget {
  final ConsultationAttachment video;

  /// Chỉ test truyền vào.
  final VideoPlayerController Function(Uri url)? controllerFor;
  const AttachmentVideoPlayer({super.key, required this.video, this.controllerFor});
  @override
  State<AttachmentVideoPlayer> createState() => _VideoPlayerState();
}

class _VideoPlayerState extends State<AttachmentVideoPlayer> {
  VideoPlayerController? _video;
  bool _failed = false, _controls = true;
  Timer? _hide;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    final old = _video;
    _video = null;
    await old?.dispose();
    try {
      final url = Uri.parse(await consultationAttachments.signedUrl(widget.video.path));
      final c = (widget.controllerFor ?? VideoPlayerController.networkUrl)(url);
      c.addListener(_changed);
      await c.initialize();
      if (!mounted) {
        await c.dispose();
        return;
      }
      setState(() => _video = c);
      await c.play();
      _scheduleHide();
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _changed() {
    final c = _video;
    if (c == null || !mounted) return;
    if (c.value.hasError) {
      setState(() => _failed = true);
      return;
    }
    // Hết video: hiện điều khiển để phát lại.
    if (c.value.isCompleted && !_controls) setState(() => _controls = true);
    setState(() {});
  }

  void _scheduleHide() {
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 3), () {
      if (mounted && (_video?.value.isPlaying ?? false)) setState(() => _controls = false);
    });
  }

  void _toggleControls() {
    setState(() => _controls = !_controls);
    if (_controls) _scheduleHide();
  }

  Future<void> _playPause() async {
    final c = _video;
    if (c == null) return;
    if (c.value.isPlaying) {
      await c.pause();
      _hide?.cancel();
    } else {
      if (c.value.isCompleted) await c.seekTo(Duration.zero);
      await c.play();
      _scheduleHide();
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _hide?.cancel();
    _video?.removeListener(_changed);
    _video?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _video;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(fit: StackFit.expand, children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: c == null ? null : _toggleControls,
          child: _failed
              ? _ViewerError('Không phát được video.', onRetry: _load)
              : c == null
                  ? const _ViewerLoading()
                  : Center(
                      child: AspectRatio(
                        aspectRatio: c.value.aspectRatio > 0 ? c.value.aspectRatio : 16 / 9,
                        child: VideoPlayer(c),
                      ),
                    ),
        ),
        if (c != null && !_failed)
          AnimatedOpacity(
            opacity: _controls ? 1 : 0,
            duration: const Duration(milliseconds: 150),
            child: IgnorePointer(
              ignoring: !_controls,
              child: Stack(fit: StackFit.expand, children: [
                Center(
                  child: IconButton(
                    key: const ValueKey('video-play-pause'),
                    tooltip: c.value.isPlaying ? 'Tạm dừng' : 'Phát',
                    iconSize: 64,
                    onPressed: _playPause,
                    icon: PhosphorIcon(
                      c.value.isPlaying ? PhosphorIconsFill.pauseCircle : PhosphorIconsFill.playCircle,
                      color: Colors.white,
                    ),
                  ),
                ),
                Align(alignment: Alignment.bottomCenter, child: _VideoBar(c, onSeekStart: _hide?.cancel, onSeekEnd: _scheduleHide)),
              ]),
            ),
          ),
        AnimatedOpacity(
          opacity: _controls || c == null || _failed ? 1 : 0,
          duration: const Duration(milliseconds: 150),
          child: const _TopBar(),
        ),
      ]),
    );
  }
}

String _clock(Duration d) {
  final m = d.inMinutes, s = d.inSeconds % 60;
  return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
}

class _VideoBar extends StatelessWidget {
  final VideoPlayerController video;
  final VoidCallback? onSeekStart, onSeekEnd;
  const _VideoBar(this.video, {this.onSeekStart, this.onSeekEnd});
  @override
  Widget build(BuildContext context) {
    final v = video.value;
    return Container(
      padding: EdgeInsets.fromLTRB(16, 12, 16, 12 + MediaQuery.paddingOf(context).bottom),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [Colors.black87, Colors.transparent],
        ),
      ),
      child: Row(children: [
        Text(_clock(v.position), style: serif(12.5, color: Colors.white)),
        const SizedBox(width: 10),
        Expanded(
          child: GestureDetector(
            onHorizontalDragStart: (_) => onSeekStart?.call(),
            onHorizontalDragEnd: (_) => onSeekEnd?.call(),
            child: VideoProgressIndicator(
              video,
              allowScrubbing: true,
              padding: const EdgeInsets.symmetric(vertical: 10),
              colors: const VideoProgressColors(
                playedColor: Colors.white,
                bufferedColor: Colors.white38,
                backgroundColor: Colors.white12,
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Text(_clock(v.duration), style: serif(12.5, color: Colors.white)),
      ]),
    );
  }
}

/// Không hiện tên tệp, như các app nhắn tin: chỉ nút đóng và bộ đếm ảnh.
class _TopBar extends StatelessWidget {
  final String? trailing;
  const _TopBar({this.trailing});
  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.topCenter,
        child: Container(
          padding: EdgeInsets.fromLTRB(4, MediaQuery.paddingOf(context).top + 4, 16, 12),
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.black87, Colors.transparent],
            ),
          ),
          child: Row(children: [
            IconButton(
              key: const ValueKey('viewer-close'),
              tooltip: 'Đóng',
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const PhosphorIcon(PhosphorIconsBold.x, color: Colors.white),
            ),
            const Spacer(),
            if (trailing != null) Text(trailing!, style: serif(14, weight: FontWeight.w600, color: Colors.white)),
          ]),
        ),
      );
}

class _ViewerLoading extends StatelessWidget {
  const _ViewerLoading();
  @override
  Widget build(BuildContext context) => const Center(
        child: SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white)),
      );
}

class _ViewerError extends StatelessWidget {
  final String text;
  final VoidCallback? onRetry;
  const _ViewerError(this.text, {this.onRetry});
  @override
  Widget build(BuildContext context) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const PhosphorIcon(PhosphorIconsDuotone.warningCircle, size: 40, color: Colors.white70),
          const SizedBox(height: 10),
          Text(text, style: serif(15, color: Colors.white)),
          if (onRetry != null)
            TextButton(
              onPressed: onRetry,
              style: TextButton.styleFrom(foregroundColor: Colors.white),
              child: const Text('Thử lại'),
            ),
        ]),
      );
}
