// DFOI-335 · UC-69: tệp đính kèm của ghi chú yêu cầu/lịch hẹn và chat tư vấn (migration 085).
//
// Tệp lên thẳng Supabase Storage (bucket riêng tư `consultation-attachments`, `<uid>/<id>/<tên>`), rồi
// app ghi một dòng `consultation_attachments` của mình. Gắn tệp vào đâu thì không bao giờ do client tự làm:
// ghi chú qua `link_consultation_note_attachments` (sau checkout, trước khi mở cổng), tin nhắn qua
// `attachmentIds` của POST /messages. Người của phiên đọc bằng signed URL, RLS của storage quyết định.
import 'dart:io';
import 'dart:math';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../pharmacist/data/backend.dart';
import '../../prototype/design.dart';
import 'consultation_models.dart';

const maxAttachmentFiles = 5;
const maxAttachmentBytes = 50 * 1024 * 1024; // = file_size_limit của bucket
const attachmentBucket = 'consultation-attachments';

/// Đuôi tệp → MIME. Trùng `allowed_mime_types` của bucket (085); thêm một bên thì thêm cả bên kia.
const _mimeByExtension = {
  'jpg': 'image/jpeg', 'jpeg': 'image/jpeg', 'png': 'image/png', 'webp': 'image/webp',
  'gif': 'image/gif', 'heic': 'image/heic', 'heif': 'image/heif',
  'mp4': 'video/mp4', 'mov': 'video/quicktime', '3gp': 'video/3gpp', 'webm': 'video/webm',
  'pdf': 'application/pdf', 'txt': 'text/plain',
  'doc': 'application/msword',
  'docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  'xls': 'application/vnd.ms-excel',
  'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  'ppt': 'application/vnd.ms-powerpoint',
  'pptx': 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
};
const documentExtensions = ['pdf', 'doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx', 'txt'];

String? attachmentMime(String fileName) {
  final dot = fileName.lastIndexOf('.');
  return dot < 0 ? null : _mimeByExtension[fileName.substring(dot + 1).toLowerCase()];
}

enum AttachmentKind { image, video, document }

AttachmentKind attachmentKind(String mime) => mime.startsWith('image/')
    ? AttachmentKind.image
    : mime.startsWith('video/')
        ? AttachmentKind.video
        : AttachmentKind.document;

String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  final mb = bytes / (1024 * 1024);
  return '${mb.toStringAsFixed(mb < 10 ? 1 : 0)} MB';
}

/// Tệp đã lưu ở máy chủ (`private.consultation_attachment_dto`).
class ConsultationAttachment {
  final String id, path, name, mimeType;
  final int sizeBytes;
  const ConsultationAttachment(
      {required this.id, required this.path, required this.name, required this.mimeType, required this.sizeBytes});
  factory ConsultationAttachment.fromJson(Map<String, dynamic> j) => ConsultationAttachment(
        id: j['id'] as String,
        path: j['path'] as String,
        name: j['name'] as String,
        mimeType: j['mimeType'] as String,
        sizeBytes: (j['sizeBytes'] as num).toInt(),
      );
  static List<ConsultationAttachment> list(Object? j) => j is List
      ? [for (final e in j) ConsultationAttachment.fromJson(e as Map<String, dynamic>)]
      : const [];
  AttachmentKind get kind => attachmentKind(mimeType);
}

/// Tệp người dùng vừa chọn, chưa tải lên.
class PickedAttachment {
  final String path, name, mimeType;
  final int sizeBytes;
  const PickedAttachment({required this.path, required this.name, required this.mimeType, required this.sizeBytes});
  AttachmentKind get kind => attachmentKind(mimeType);
}

/// Lọc tệp vừa chọn theo loại, dung lượng và tổng số. Tệp hợp lệ vẫn được nhận khi có tệp bị loại.
({List<PickedAttachment> files, String? error}) acceptAttachments(
    List<({String path, String name, int size})> raw, {required int already}) {
  final files = <PickedAttachment>[];
  String? error;
  for (final f in raw) {
    final mime = attachmentMime(f.name);
    if (mime == null) {
      error = '"${f.name}" không phải ảnh, video hay tài liệu được hỗ trợ.';
    } else if (f.size <= 0 || f.size > maxAttachmentBytes) {
      error = '"${f.name}" lớn hơn ${formatBytes(maxAttachmentBytes)}.';
    } else if (already + files.length >= maxAttachmentFiles) {
      error = 'Mỗi lần gửi tối đa $maxAttachmentFiles tệp.';
    } else {
      files.add(PickedAttachment(path: f.path, name: f.name, mimeType: mime, sizeBytes: f.size));
    }
  }
  return (files: files, error: error);
}

abstract interface class ConsultationAttachmentStore {
  /// Tải lên rồi ghi dòng của mình. Lỗi gì cũng là `ConsultationFailure(0, 4301)`.
  Future<ConsultationAttachment> upload(PickedAttachment file);
  Future<void> linkToPayment(String paymentId, List<String> ids);
  Future<List<ConsultationAttachment>> noteAttachments({String? sessionId, String? bookingId});
  Future<String> signedUrl(String path);
}

class SupabaseConsultationAttachments implements ConsultationAttachmentStore {
  final _urls = <String, (String, DateTime)>{};

  @override
  Future<ConsultationAttachment> upload(PickedAttachment file) async {
    final uid = Backend.uid;
    if (uid == null) throw const ConsultationFailure(401, 0);
    final id = newAttachmentId();
    final name = safeAttachmentName(file.name);
    final path = '$uid/$id/$name';
    try {
      await Backend.db.storage
          .from(attachmentBucket)
          .upload(path, File(file.path), fileOptions: FileOptions(contentType: file.mimeType));
      await Backend.db.from('consultation_attachments').insert({
        'id': id,
        'storage_path': path,
        'file_name': name,
        'mime_type': file.mimeType,
        'size_bytes': file.sizeBytes,
      });
    } catch (_) {
      throw const ConsultationFailure(0, 4301);
    }
    return ConsultationAttachment(id: id, path: path, name: name, mimeType: file.mimeType, sizeBytes: file.sizeBytes);
  }

  @override
  Future<void> linkToPayment(String paymentId, List<String> ids) async {
    try {
      await Backend.db.rpc('link_consultation_note_attachments', params: {'p_payment': paymentId, 'p_ids': ids});
    } catch (_) {
      throw const ConsultationFailure(0, 4302);
    }
  }

  @override
  Future<List<ConsultationAttachment>> noteAttachments({String? sessionId, String? bookingId}) async {
    // Chưa có Supabase (test widget, chạy không mạng lúc khởi động): coi như không có tệp.
    if (!Backend.ready) return const [];
    return ConsultationAttachment.list(await Backend.db
        .rpc('consultation_note_attachments', params: {'p_session': sessionId, 'p_booking': bookingId}));
  }

  @override
  Future<String> signedUrl(String path) async {
    final cached = _urls[path];
    if (cached != null && cached.$2.isAfter(DateTime.now())) return cached.$1;
    final url = await Backend.db.storage.from(attachmentBucket).createSignedUrl(path, 3600);
    _urls[path] = (url, DateTime.now().add(const Duration(minutes: 50)));
    return url;
  }
}

/// Đổi được trong test.
ConsultationAttachmentStore consultationAttachments = SupabaseConsultationAttachments();

String newAttachmentId() {
  final random = Random.secure();
  final b = List.generate(16, (_) => random.nextInt(256));
  b[6] = (b[6] & 15) | 64;
  b[8] = (b[8] & 63) | 128;
  final h = b.map((v) => v.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

/// Tên tệp làm segment cuối của đường dẫn: bỏ `/` `\` và ký tự điều khiển, tối đa 200 ký tự, giữ đuôi.
String safeAttachmentName(String name) {
  var s = name.replaceAll(RegExp(r'[\\/\x00-\x1f]'), '_').trim();
  if (s.isEmpty) s = 'tep';
  if (s.length <= 200) return s;
  final dot = s.lastIndexOf('.');
  final ext = dot > 0 && s.length - dot <= 10 ? s.substring(dot) : '';
  return s.substring(0, 200 - ext.length) + ext;
}

/// Bảng chọn nguồn: chụp ảnh, quay video, thư viện, tài liệu. Trả tệp hợp lệ (có thể rỗng);
/// tệp bị loại thì báo bằng SnackBar.
Future<List<PickedAttachment>> pickConsultationAttachments(BuildContext context, {required int already}) async {
  if (already >= maxAttachmentFiles) {
    _snack(context, 'Mỗi lần gửi tối đa $maxAttachmentFiles tệp.');
    return const [];
  }
  final source = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        for (final (key, icon, label) in [
          ('camera', PhosphorIconsDuotone.camera, 'Chụp ảnh'),
          ('video', PhosphorIconsDuotone.videoCamera, 'Quay video'),
          ('gallery', PhosphorIconsDuotone.images, 'Ảnh hoặc video trong máy'),
          ('document', PhosphorIconsDuotone.fileText, 'Tài liệu (PDF, Word, Excel…)'),
        ])
          ListTile(
            key: ValueKey('attach-$key'),
            leading: PhosphorIcon(icon, color: T.green),
            title: Text(label, style: serif(15)),
            onTap: () => Navigator.pop(context, key),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: Text('Tối đa $maxAttachmentFiles tệp, mỗi tệp ≤ ${formatBytes(maxAttachmentBytes)}.',
              style: serif(12, color: T.n700)),
        ),
      ]),
    ),
  );
  if (source == null) return const [];
  final raw = <({String path, String name, int size})>[];
  try {
    final picker = ImagePicker();
    Future<void> addX(XFile? x) async {
      if (x != null) raw.add((path: x.path, name: x.name, size: await x.length()));
    }

    switch (source) {
      case 'camera':
        await addX(await picker.pickImage(source: ImageSource.camera, imageQuality: 85));
      case 'video':
        await addX(await picker.pickVideo(source: ImageSource.camera, maxDuration: const Duration(minutes: 3)));
      case 'gallery':
        final left = maxAttachmentFiles - already;
        final picked = left > 1
            ? await picker.pickMultipleMedia(imageQuality: 85, limit: left)
            : [?await picker.pickMedia(imageQuality: 85)];
        for (final x in picked) {
          await addX(x);
        }
      case 'document':
        final result = await FilePicker.platform.pickFiles(
            type: FileType.custom, allowedExtensions: documentExtensions, allowMultiple: true);
        for (final f in result?.files ?? const <PlatformFile>[]) {
          if (f.path != null) raw.add((path: f.path!, name: f.name, size: f.size));
        }
    }
  } catch (_) {
    if (context.mounted) _snack(context, 'Không mở được ${source == 'document' ? 'tài liệu' : 'ảnh/video'}. Kiểm tra quyền truy cập.');
    return const [];
  }
  final accepted = acceptAttachments(raw, already: already);
  if (accepted.error != null && context.mounted) _snack(context, accepted.error!);
  return accepted.files;
}

void _snack(BuildContext context, String text) =>
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(text)));

PhosphorDuotoneIconData _icon(AttachmentKind kind, String mime) => switch (kind) {
      AttachmentKind.image => PhosphorIconsDuotone.image,
      AttachmentKind.video => PhosphorIconsDuotone.filmStrip,
      AttachmentKind.document => mime == 'application/pdf' ? PhosphorIconsDuotone.filePdf : PhosphorIconsDuotone.fileText,
    };

/// Tệp đã chọn, chưa gửi: tên, dung lượng, nút bỏ.
class AttachmentDraftStrip extends StatelessWidget {
  final List<PickedAttachment> files;
  final void Function(int index)? onRemove;
  const AttachmentDraftStrip({super.key, required this.files, this.onRemove});
  @override
  Widget build(BuildContext context) {
    if (files.isEmpty) return const SizedBox.shrink();
    return Wrap(spacing: 6, runSpacing: 6, children: [
      for (var i = 0; i < files.length; i++)
        Container(
          key: ValueKey('attachment-draft-$i'),
          constraints: const BoxConstraints(maxWidth: 240),
          padding: const EdgeInsets.fromLTRB(8, 4, 2, 4),
          decoration: BoxDecoration(color: T.greenTint, borderRadius: BorderRadius.circular(6)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            PhosphorIcon(_icon(files[i].kind, files[i].mimeType), size: 16, color: T.green),
            const SizedBox(width: 6),
            Flexible(
              child: Text('${files[i].name} · ${formatBytes(files[i].sizeBytes)}',
                  overflow: TextOverflow.ellipsis, style: serif(12.5)),
            ),
            if (onRemove != null)
              IconButton(
                tooltip: 'Bỏ tệp',
                visualDensity: VisualDensity.compact,
                iconSize: 16,
                onPressed: () => onRemove!(i),
                icon: const PhosphorIcon(PhosphorIconsBold.x),
              )
            else
              const SizedBox(width: 6),
          ]),
        ),
    ]);
  }
}

enum NoteUploadState { uploading, done, failed }

class NoteUpload {
  final PickedAttachment file;
  NoteUploadState state = NoteUploadState.uploading;
  ConsultationAttachment? saved;
  NoteUpload(this.file);
}

/// Tệp kèm ghi chú của S31/S55: tải lên ngay khi chọn, còn ở màn tư vấn, nên người dùng thấy trạng thái
/// từng tệp và thử lại tại chỗ. Màn thanh toán chỉ nhận [ids] đã xong để gắn vào thanh toán.
class NoteAttachmentUploads extends ChangeNotifier {
  final ConsultationAttachmentStore? _store;
  NoteAttachmentUploads({ConsultationAttachmentStore? store}) : _store = store;
  ConsultationAttachmentStore get store => _store ?? consultationAttachments;

  final items = <NoteUpload>[];
  bool _disposed = false;

  bool get uploading => items.any((u) => u.state == NoteUploadState.uploading);
  bool get hasFailed => items.any((u) => u.state == NoteUploadState.failed);
  List<String> get ids => [for (final u in items) if (u.saved != null) u.saved!.id];

  /// Lý do chưa gửi được, hoặc null khi mọi tệp đã lên.
  String? get blocker => uploading
      ? 'Đang tải tệp lên, vui lòng chờ xong rồi gửi.'
      : hasFailed
          ? 'Có tệp chưa tải lên được. Bấm "Thử lại" hoặc bỏ tệp đó.'
          : null;

  void add(List<PickedAttachment> files) {
    for (final f in files.take(maxAttachmentFiles - items.length)) {
      final u = NoteUpload(f);
      items.add(u);
      _run(u);
    }
    _notify();
  }

  void retry(NoteUpload u) {
    if (u.state != NoteUploadState.failed || !items.contains(u)) return;
    u.state = NoteUploadState.uploading;
    _notify();
    _run(u);
  }

  /// Tệp đã lên mà bị bỏ vẫn nằm trong thư mục của mình, chưa gắn vào đâu nên không ai khác đọc được.
  void remove(NoteUpload u) {
    items.remove(u);
    _notify();
  }

  void clear() {
    items.clear();
    _notify();
  }

  Future<void> _run(NoteUpload u) async {
    try {
      final saved = await store.upload(u.file);
      u
        ..saved = saved
        ..state = NoteUploadState.done;
    } catch (_) {
      u.state = NoteUploadState.failed;
    }
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Dưới ô ghi chú của S31/S55: nút đính kèm, từng tệp kèm trạng thái tải lên. [showBlocker]: người dùng
/// vừa bấm gửi lúc chưa xong — hiện lý do tới khi hết lý do.
class NoteAttachmentPicker extends StatelessWidget {
  final NoteAttachmentUploads uploads;
  final bool enabled;
  final bool showBlocker;
  const NoteAttachmentPicker({super.key, required this.uploads, this.enabled = true, this.showBlocker = false});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: uploads,
        builder: (context, _) {
          final items = uploads.items;
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextButton.icon(
              key: const ValueKey('note-attach'),
              style: TextButton.styleFrom(foregroundColor: T.green, padding: EdgeInsets.zero),
              onPressed: enabled && items.length < maxAttachmentFiles
                  ? () async {
                      final picked = await pickConsultationAttachments(context, already: items.length);
                      if (picked.isNotEmpty) uploads.add(picked);
                    }
                  : null,
              icon: const PhosphorIcon(PhosphorIconsDuotone.paperclip, size: 18),
              label: Text(
                items.isEmpty ? 'Đính kèm ảnh, video, tài liệu' : 'Thêm tệp (${items.length}/$maxAttachmentFiles)',
                style: serif(14, weight: FontWeight.w600, color: enabled ? T.green : T.n600),
              ),
            ),
            for (final u in items) _UploadRow(u, enabled: enabled, uploads: uploads),
            if (showBlocker && uploads.blocker != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(uploads.blocker!, style: serif(13, color: T.red)),
              ),
          ]);
        },
      );
}

class _UploadRow extends StatelessWidget {
  final NoteUpload u;
  final bool enabled;
  final NoteAttachmentUploads uploads;
  const _UploadRow(this.u, {required this.enabled, required this.uploads});
  @override
  Widget build(BuildContext context) {
    final failed = u.state == NoteUploadState.failed;
    return Container(
      key: ValueKey('note-upload-${uploads.items.indexOf(u)}'),
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.fromLTRB(10, 6, 2, 6),
      decoration: BoxDecoration(
        color: failed ? T.redTint : T.greenTint,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(children: [
        PhosphorIcon(_icon(u.file.kind, u.file.mimeType), size: 18, color: failed ? T.red : T.green),
        const SizedBox(width: 8),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(u.file.name, overflow: TextOverflow.ellipsis, style: serif(13.5)),
            Text(
              switch (u.state) {
                NoteUploadState.uploading => 'Đang tải lên… · ${formatBytes(u.file.sizeBytes)}',
                NoteUploadState.done => 'Đã tải lên · ${formatBytes(u.file.sizeBytes)}',
                NoteUploadState.failed => 'Chưa tải lên được',
              },
              style: serif(12, color: failed ? T.red : T.n700),
            ),
          ]),
        ),
        switch (u.state) {
          NoteUploadState.uploading => const Padding(
              padding: EdgeInsets.symmetric(horizontal: 10),
              child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: T.green)),
            ),
          NoteUploadState.done => const Padding(
              padding: EdgeInsets.symmetric(horizontal: 4),
              child: PhosphorIcon(PhosphorIconsBold.check, size: 16, color: T.green),
            ),
          NoteUploadState.failed => TextButton(
              onPressed: enabled ? () => uploads.retry(u) : null,
              style: TextButton.styleFrom(foregroundColor: T.red),
              child: const Text('Thử lại'),
            ),
        },
        IconButton(
          tooltip: 'Bỏ tệp',
          visualDensity: VisualDensity.compact,
          iconSize: 16,
          onPressed: enabled ? () => uploads.remove(u) : null,
          icon: const PhosphorIcon(PhosphorIconsBold.x),
        ),
      ]),
    );
  }
}

/// Nút kẹp giấy mở [pickConsultationAttachments].
class AttachButton extends StatelessWidget {
  final VoidCallback? onPressed;
  const AttachButton({super.key, required this.onPressed});
  @override
  Widget build(BuildContext context) => IconButton(
        key: const ValueKey('consultation-attach'),
        tooltip: 'Đính kèm ảnh, video, tài liệu',
        onPressed: onPressed,
        icon: const PhosphorIcon(PhosphorIconsDuotone.paperclip),
      );
}

/// Tệp đã lưu: ảnh hiện ngay, video/tài liệu là một dòng bấm để mở bằng ứng dụng khác.
class AttachmentGallery extends StatelessWidget {
  final List<ConsultationAttachment> attachments;
  final Color foreground;
  const AttachmentGallery({super.key, required this.attachments, this.foreground = T.ink});
  @override
  Widget build(BuildContext context) {
    final images = attachments.where((a) => a.kind == AttachmentKind.image).toList();
    final others = attachments.where((a) => a.kind != AttachmentKind.image).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      if (images.isNotEmpty)
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final a in images) _Thumb(a, size: images.length == 1 ? 200 : 96),
        ]),
      if (images.isNotEmpty && others.isNotEmpty) const SizedBox(height: 6),
      for (final a in others) _FileRow(a, foreground: foreground),
    ]);
  }
}

class _Thumb extends StatelessWidget {
  final ConsultationAttachment a;
  final double size;
  const _Thumb(this.a, {required this.size});
  @override
  Widget build(BuildContext context) => FutureBuilder<String>(
        future: consultationAttachments.signedUrl(a.path),
        builder: (context, snap) => GestureDetector(
          key: ValueKey('attachment-${a.id}'),
          onTap: snap.data == null
              ? null
              : () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => _ImageViewer(url: snap.data!, title: a.name),
                  )),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: Container(
              width: size,
              height: size,
              color: T.n200,
              child: snap.data == null
                  ? Center(
                      child: snap.hasError
                          ? const PhosphorIcon(PhosphorIconsDuotone.image, color: T.n600)
                          : const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)))
                  : Image.network(snap.data!,
                      fit: BoxFit.cover,
                      semanticLabel: a.name,
                      errorBuilder: (_, _, _) =>
                          const Center(child: PhosphorIcon(PhosphorIconsDuotone.image, color: T.n600))),
            ),
          ),
        ),
      );
}

class _FileRow extends StatelessWidget {
  final ConsultationAttachment a;
  final Color foreground;
  const _FileRow(this.a, {required this.foreground});
  @override
  Widget build(BuildContext context) => InkWell(
        key: ValueKey('attachment-${a.id}'),
        onTap: () async {
          try {
            final url = await consultationAttachments.signedUrl(a.path);
            if (!await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication)) throw StateError('launch');
          } catch (_) {
            if (context.mounted) _snack(context, 'Không mở được "${a.name}". Thử lại sau.');
          }
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            PhosphorIcon(a.kind == AttachmentKind.video ? PhosphorIconsDuotone.playCircle : _icon(a.kind, a.mimeType),
                size: 26, color: foreground),
            const SizedBox(width: 8),
            Flexible(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(a.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: serif(14, weight: FontWeight.w600, color: foreground)),
                Text('${a.kind == AttachmentKind.video ? 'Video' : 'Tài liệu'} · ${formatBytes(a.sizeBytes)}',
                    style: serif(12, color: foreground)),
              ]),
            ),
          ]),
        ),
      );
}

class _ImageViewer extends StatelessWidget {
  final String url, title;
  const _ImageViewer({required this.url, required this.title});
  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          title: Text(title, overflow: TextOverflow.ellipsis, style: serif(15, color: Colors.white)),
          actions: [
            IconButton(
              tooltip: 'Mở bằng ứng dụng khác',
              onPressed: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
              icon: const PhosphorIcon(PhosphorIconsBold.arrowSquareOut, color: Colors.white),
            ),
          ],
        ),
        body: Center(child: InteractiveViewer(maxScale: 5, child: Image.network(url))),
      );
}

/// Tệp kèm ghi chú của một phiên hoặc lịch hẹn. Không có tệp thì không chiếm chỗ.
class NoteAttachments extends StatefulWidget {
  final String? sessionId, bookingId;
  const NoteAttachments({super.key, this.sessionId, this.bookingId});
  @override
  State<NoteAttachments> createState() => _NoteAttachmentsState();
}

class _NoteAttachmentsState extends State<NoteAttachments> {
  late Future<List<ConsultationAttachment>> _load = _read();
  Future<List<ConsultationAttachment>> _read() =>
      consultationAttachments.noteAttachments(sessionId: widget.sessionId, bookingId: widget.bookingId);

  @override
  void didUpdateWidget(NoteAttachments old) {
    super.didUpdateWidget(old);
    if (old.sessionId != widget.sessionId || old.bookingId != widget.bookingId) _load = _read();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<ConsultationAttachment>>(
        future: _load,
        builder: (context, snap) {
          if (snap.hasError) {
            return TextButton.icon(
              onPressed: () => setState(() => _load = _read()),
              icon: const PhosphorIcon(PhosphorIconsDuotone.paperclip, size: 16),
              label: const Text('Chưa tải được tệp đính kèm. Thử lại'),
            );
          }
          final files = snap.data ?? const [];
          if (files.isEmpty) return const SizedBox.shrink();
          return Padding(
            key: const ValueKey('note-attachments'),
            padding: const EdgeInsets.only(top: 8),
            child: AttachmentGallery(attachments: files),
          );
        },
      );
}
