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
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../pharmacist/data/backend.dart';
import '../../prototype/design.dart';
import 'attachment_downloads.dart';
import 'attachment_viewers.dart';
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
    } finally {
      _deleteTempUploadFile(file.path);
    }
    return ConsultationAttachment(id: id, path: path, name: name, mimeType: file.mimeType, sizeBytes: file.sizeBytes);
  }

  /// Removes temporary picker copies stored under app cache/tmp without touching user gallery files.
  static void _deleteTempUploadFile(String path) {
    final lower = path.toLowerCase();
    if (!lower.contains('/cache/') && !lower.contains('\\cache\\') && !lower.contains('/tmp/')) {
      return;
    }
    try {
      final f = File(path);
      if (f.existsSync()) f.deleteSync();
    } catch (_) {}
  }

  void clearCache() => _urls.clear();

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
    // Short 5-minute TTL reduces bearer-URL exposure window while keeping viewers smooth.
    final url = await Backend.db.storage.from(attachmentBucket).createSignedUrl(path, 300);
    _urls[path] = (url, DateTime.now().add(const Duration(minutes: 4)));
    return url;
  }
}

/// Đổi được trong test.
ConsultationAttachmentStore consultationAttachments = SupabaseConsultationAttachments();

/// A checkout cannot reuse an attachment already linked to an earlier request or payment.
Future<List<String>> copyConsultationAttachmentsForRetry(List<String> ids) async {
  final uid = Backend.uid;
  if (uid == null) throw const ConsultationFailure(401, 0);
  try {
    final table = Backend.db.from('consultation_attachments');
    final originals = await table
        .select('id,storage_path,file_name,mime_type,size_bytes')
        .eq('owner_id', uid)
        .inFilter('id', ids);
    final byId = {for (final file in originals) file['id']: file};
    final copies = <String>[];
    final bucket = Backend.db.storage.from(attachmentBucket);
    if (!ids.every(byId.containsKey)) throw const ConsultationFailure(0, 4301);
    for (final id in ids) {
      final file = byId[id]!;
      final copyId = newAttachmentId();
      final name = safeAttachmentName(file['file_name'] as String);
      final path = '$uid/$copyId/$name';
      await bucket.copy(file['storage_path'] as String, path);
      await table.insert({
        'id': copyId,
        'storage_path': path,
        'file_name': name,
        'mime_type': file['mime_type'],
        'size_bytes': file['size_bytes'],
      });
      copies.add(copyId);
    }
    return copies;
  } catch (_) {
    throw const ConsultationFailure(0, 4301);
  }
}

/// Clears cached signed URLs on logout or account switch.
void clearConsultationAttachmentCache() {
  final store = consultationAttachments;
  if (store is SupabaseConsultationAttachments) store.clearCache();
}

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
  var s = name.replaceAll(RegExp(r'[\\/\x00-\x1f]'), '_').replaceAll('..', '_').trim();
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
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) => ClinicalChoiceSheet(
      title: 'Đính kèm tệp',
      description: 'Tối đa $maxAttachmentFiles tệp. Mỗi tệp không quá ${formatBytes(maxAttachmentBytes)}.',
      children: [
        for (final (key, icon, label) in [
          ('camera', PhosphorIconsRegular.camera, 'Chụp ảnh'),
          ('video', PhosphorIconsRegular.videoCamera, 'Quay video'),
          ('gallery', PhosphorIconsRegular.images, 'Ảnh hoặc video trong máy'),
          ('document', PhosphorIconsRegular.fileText, 'Tài liệu (PDF, Word, Excel…)'),
        ])
          ClinicalChoiceRow(
            key: ValueKey('attach-$key'),
            icon: icon,
            title: label,
            onTap: () => Navigator.pop(context, key),
          ),
      ],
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

/// Dưới ô ghi chú của S31/S55: mỗi tệp một ô vuông (ảnh hiện thumbnail, video có nút play, tài liệu có
/// biểu tượng), thêm ô "+" khi còn chỗ. [showBlocker]: người dùng vừa bấm gửi lúc chưa xong — hiện lý do
/// tới khi hết lý do.
class NoteAttachmentPicker extends StatelessWidget {
  final NoteAttachmentUploads uploads;
  final bool enabled;
  final bool showBlocker;
  final bool compact;
  const NoteAttachmentPicker({
    super.key,
    required this.uploads,
    this.enabled = true,
    this.showBlocker = false,
    this.compact = false,
  });

  static const tile = 76.0;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: uploads,
        builder: (context, _) {
          final items = uploads.items;
          final VoidCallback? add = !enabled
              ? null
              : () async {
                  final picked = await pickConsultationAttachments(context, already: items.length);
                  if (picked.isNotEmpty) uploads.add(picked);
                };
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              '${compact ? 'Tệp đính kèm' : 'ĐÍNH KÈM'} · ${items.length}/$maxAttachmentFiles',
              style: compact
                  ? serif(14, weight: FontWeight.w600)
                  : serif(10.5, weight: FontWeight.w600, color: T.n700, spacing: 1.6),
            ),
            if (items.isNotEmpty || !compact) ...[
              const SizedBox(height: 10),
              // Chừa chỗ cho nút bỏ tệp nằm lấn ra ngoài góc ô.
              Padding(
                padding: const EdgeInsets.only(top: 6, right: 6),
                child: Wrap(spacing: 10, runSpacing: 12, children: [
                  for (var i = 0; i < items.length; i++)
                    _UploadTile(items[i], index: i, enabled: enabled, uploads: uploads),
                  if (!compact && items.length < maxAttachmentFiles)
                    _AddTile(onTap: add),
                ]),
              ),
            ],
            if (compact && items.length < maxAttachmentFiles)
              OutlinedButton.icon(
                key: const ValueKey('note-attach'),
                onPressed: add,
                style: OutlinedButton.styleFrom(
                  foregroundColor: T.green,
                  side: const BorderSide(color: T.greenMid2),
                  minimumSize: const Size(0, 48),
                  visualDensity: VisualDensity.standard,
                ),
                icon: const Icon(PhosphorIconsRegular.paperclip, size: 18),
                label: const Text('Thêm tệp'),
              ),
            const SizedBox(height: 6),
            Text(
              'Ảnh, video, tài liệu · mỗi tệp tối đa ${formatBytes(maxAttachmentBytes)}',
              style: serif(12, color: T.n600),
            ),
            if (showBlocker && uploads.blocker != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(uploads.blocker!, style: serif(13, color: T.red)),
              ),
          ]);
        },
      );
}

class _AddTile extends StatelessWidget {
  final VoidCallback? onTap;
  const _AddTile({required this.onTap});
  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        enabled: onTap != null,
        label: 'Đính kèm ảnh, video, tài liệu',
        child: InkWell(
          key: const ValueKey('note-attach'),
          onTap: onTap,
          borderRadius: BorderRadius.circular(6),
          child: Container(
            width: NoteAttachmentPicker.tile,
            height: NoteAttachmentPicker.tile,
            decoration: BoxDecoration(
              color: T.greenTint,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: onTap == null ? T.n300 : T.greenMid2, width: 1.2),
            ),
            child: PhosphorIcon(PhosphorIconsBold.plus, size: 26, color: onTap == null ? T.n500 : T.green),
          ),
        ),
      );
}

/// Xem trước một tệp trên máy, lấp đầy ô vuông: ảnh là thumbnail, video có nút play, tài liệu có biểu tượng,
/// đuôi và tên tệp. Dùng chung cho ô ghi chú (S31/S55) và ô soạn tin của chat.
Widget localAttachmentPreview(PickedAttachment f) {
  final dot = f.name.lastIndexOf('.');
  final ext = dot < 0 ? '' : f.name.substring(dot + 1).toUpperCase();
  return switch (f.kind) {
    AttachmentKind.image => Image.file(
        File(f.path),
        fit: BoxFit.cover,
        cacheWidth: 200,
        errorBuilder: (_, _, _) =>
            const Center(child: PhosphorIcon(PhosphorIconsDuotone.image, size: 28, color: T.n600)),
      ),
    AttachmentKind.video => Container(
        color: T.ink,
        alignment: Alignment.center,
        child: const PhosphorIcon(PhosphorIconsFill.playCircle, size: 34, color: Colors.white),
      ),
    AttachmentKind.document => Container(
        color: T.n200,
        padding: const EdgeInsets.fromLTRB(6, 8, 6, 6),
        // Chữ hệ thống phóng to thì thu cả khối lại cho vừa ô, không tràn.
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: SizedBox(
            width: NoteAttachmentPicker.tile - 12, // FittedBox thu lại cho ô nhỏ hơn
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              PhosphorIcon(_icon(f.kind, f.mimeType), size: 28, color: T.green),
              const SizedBox(height: 4),
              Text(ext, maxLines: 1, style: serif(10, weight: FontWeight.w600, color: T.green, spacing: 0.8)),
              Text(f.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: serif(9.5, color: T.n700)),
            ]),
          ),
        ),
      ),
  };
}

/// Ô soạn tin của chat (bệnh nhân và p19): tệp đã chọn, chưa gửi, mỗi tệp một ô vuông có thumbnail và nút ×.
class ComposerAttachmentTiles extends StatelessWidget {
  final List<PickedAttachment> files;
  final void Function(int index)? onRemove;
  const ComposerAttachmentTiles({super.key, required this.files, this.onRemove});

  static const tile = 64.0;

  @override
  Widget build(BuildContext context) {
    if (files.isEmpty) return const SizedBox.shrink();
    // Chừa 6px phía trên/phải cho nút × nằm lấn ra ngoài góc ô.
    return Padding(
      padding: const EdgeInsets.only(top: 6, right: 6),
      child: Wrap(spacing: 10, runSpacing: 10, children: [
        for (var i = 0; i < files.length; i++)
          SizedBox(
            key: ValueKey('attachment-draft-$i'),
            width: tile,
            height: tile,
            child: Stack(clipBehavior: Clip.none, children: [
              Positioned.fill(
                child: Semantics(
                  label: files[i].name,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: localAttachmentPreview(files[i]),
                  ),
                ),
              ),
              if (onRemove != null)
                Positioned(
                  top: -6,
                  right: -6,
                  child: Semantics(
                    button: true,
                    label: 'Bỏ ${files[i].name}',
                    child: GestureDetector(
                      key: ValueKey('attachment-draft-remove-$i'),
                      onTap: () => onRemove!(i),
                      child: Container(
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(
                          color: T.ink,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 1.5),
                        ),
                        child: const PhosphorIcon(PhosphorIconsBold.x, size: 11, color: Colors.white),
                      ),
                    ),
                  ),
                ),
            ]),
          ),
      ]),
    );
  }
}

/// Một tệp đã chọn: ảnh hiện thumbnail, video có nút play, tài liệu có biểu tượng và đuôi tệp. Đang tải thì
/// phủ mờ kèm vòng quay; lỗi thì phủ đỏ, chạm để thử lại. Nút × ở góc để bỏ tệp.
class _UploadTile extends StatelessWidget {
  final NoteUpload u;
  final int index;
  final bool enabled;
  final NoteAttachmentUploads uploads;
  const _UploadTile(this.u, {required this.index, required this.enabled, required this.uploads});

  Widget _preview() => localAttachmentPreview(u.file);

  @override
  Widget build(BuildContext context) {
    final failed = u.state == NoteUploadState.failed;
    final state = switch (u.state) {
      NoteUploadState.uploading => 'đang tải lên',
      NoteUploadState.done => 'đã tải lên',
      NoteUploadState.failed => 'chưa tải lên được, chạm để thử lại',
    };
    return SizedBox(
      key: ValueKey('note-upload-$index'),
      width: NoteAttachmentPicker.tile,
      height: NoteAttachmentPicker.tile,
      child: Stack(clipBehavior: Clip.none, children: [
        Positioned.fill(
          child: Semantics(
            label: '${u.file.name}, $state',
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Stack(fit: StackFit.expand, children: [
                _preview(),
                if (u.state == NoteUploadState.uploading)
                  Container(
                    key: ValueKey('note-upload-busy-$index'),
                    color: Colors.black38,
                    alignment: Alignment.center,
                    child: const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white),
                    ),
                  ),
                if (failed)
                  Material(
                    color: T.red.withValues(alpha: .75),
                    child: InkWell(
                      key: ValueKey('note-upload-retry-$index'),
                      onTap: enabled ? () => uploads.retry(u) : null,
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        const PhosphorIcon(PhosphorIconsBold.arrowClockwise, size: 20, color: Colors.white),
                        const SizedBox(height: 2),
                        Text('Thử lại', style: serif(11, weight: FontWeight.w600, color: Colors.white)),
                      ]),
                    ),
                  ),
              ]),
            ),
          ),
        ),
        Positioned(
          top: -6,
          right: -6,
          child: Semantics(
            button: true,
            label: 'Bỏ ${u.file.name}',
            child: GestureDetector(
              key: ValueKey('note-upload-remove-$index'),
              onTap: enabled ? () => uploads.remove(u) : null,
              child: Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: T.ink,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 1.5),
                ),
                child: const PhosphorIcon(PhosphorIconsBold.x, size: 11, color: Colors.white),
              ),
            ),
          ),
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

/// Cạnh ô vuông ảnh/video trong chat: một tệp thì lớn, nhiều tệp thì lưới nhỏ.
double mediaTileSize(int count) => count == 1 ? 180 : 96;

/// Ô vuông nền tối có nút play: chưa trích khung hình video nên mọi video hiện cùng một kiểu.
Widget _videoSquare({String? label}) => Container(
      color: T.ink,
      alignment: Alignment.center,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const PhosphorIcon(PhosphorIconsFill.playCircle, size: 36, color: Colors.white),
        if (label != null) ...[
          const SizedBox(height: 4),
          Text(label, style: serif(11, color: Colors.white70)),
        ],
      ]),
    );

/// [saving]: tệp đã lưu trên máy chủ — nhấn giữ để lưu về máy, ô vẽ tiến trình lưu.
Widget _square(double size, Widget child,
        {Key? key, VoidCallback? onTap, String? label, ConsultationAttachment? saving}) =>
    Builder(
      builder: (context) => Semantics(
        label: label,
        button: onTap != null,
        child: GestureDetector(
          key: key,
          onTap: onTap,
          onLongPress: saving == null ? null : () => showAttachmentActions(context, saving),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              width: size,
              height: size,
              child: ColoredBox(
                color: T.n200,
                child: saving == null ? child : _SaveOverlay(saving, compact: size < 120, child: child),
              ),
            ),
          ),
        ),
      ),
    );

/// Nhấn giữ một tệp đã gửi: lưu về máy, hoặc huỷ khi đang lưu.
Future<void> showAttachmentActions(
  BuildContext context,
  ConsultationAttachment a,
) {
  HapticFeedback.mediumImpact();
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheet) => ListenableBuilder(
      listenable: attachmentDownloads,
      builder: (_, _) {
        final progress = attachmentDownloads.of(a.id);
        return ClinicalChoiceSheet(
          title: 'Tệp đính kèm',
          description: '${a.name} · ${formatBytes(a.sizeBytes)}',
          children: [
            if (progress?.active ?? false)
              ClinicalChoiceRow(
                key: const ValueKey('attachment-save-cancel'),
                icon: PhosphorIconsRegular.x,
                title: 'Hủy lưu',
                onTap: () {
                  Navigator.of(sheet).pop();
                  attachmentDownloads.cancel(a);
                },
              )
            else
              ClinicalChoiceRow(
                key: const ValueKey('attachment-save'),
                icon: PhosphorIconsRegular.downloadSimple,
                title: progress?.state == SaveState.saved
                    ? 'Lưu thêm một bản về máy'
                    : 'Lưu về máy',
                description: 'Vào ${savedFolder(a.kind)}',
                onTap: () async {
                  Navigator.of(sheet).pop();
                  final confirmed = await showClinicalConfirmation(
                    context,
                    ClinicalConfirmation(
                      title: 'Lưu tệp y tế ra bộ nhớ công khai?',
                      message:
                          'Tệp "${a.name}" sẽ được lưu vào ${savedFolder(a.kind)} — '
                          'các ứng dụng khác và sao lưu ảnh đám mây trên thiết bị có thể nhìn thấy tệp này.',
                      confirmLabel: 'Vẫn lưu',
                    ),
                  );
                  if (confirmed == true) attachmentDownloads.save(a);
                },
              ),
          ],
        );
      },
    ),
  );
}

String _savingLabel(SaveProgress p) {
  if (p.state == SaveState.waitingForNetwork) return 'Chờ mạng';
  final f = p.fraction;
  return f == null ? 'Đang lưu' : '${(f * 100).round()}%';
}

/// Tiến trình lưu trên ô vuông: thanh ở đáy khi đang lưu, dấu ✓ hoặc ! ở góc khi xong.
class _SaveOverlay extends StatelessWidget {
  final ConsultationAttachment a;
  final bool compact;
  final Widget child;
  const _SaveOverlay(this.a, {required this.compact, required this.child});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: attachmentDownloads,
        child: child,
        builder: (context, child) {
          final p = attachmentDownloads.of(a.id);
          return Stack(fit: StackFit.expand, children: [
            child!,
            if (p != null && p.active)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  key: ValueKey('save-progress-${a.id}'),
                  color: Colors.black54,
                  padding: EdgeInsets.fromLTRB(6, compact ? 3 : 5, 6, 6),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Text(_savingLabel(p), style: serif(compact ? 10.5 : 12, color: Colors.white)),
                    const SizedBox(height: 3),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: LinearProgressIndicator(
                        value: p.fraction,
                        minHeight: 3,
                        color: Colors.white,
                        backgroundColor: Colors.white24,
                      ),
                    ),
                  ]),
                ),
              )
            else if (p != null)
              Positioned(top: 5, right: 5, child: _SavedBadge(a.id, p.state == SaveState.saved)),
          ]);
        },
      );
}

class _SavedBadge extends StatelessWidget {
  final String id;
  final bool saved;
  const _SavedBadge(this.id, this.saved);
  @override
  Widget build(BuildContext context) => Container(
        key: ValueKey(saved ? 'save-done-$id' : 'save-failed-$id'),
        width: 22,
        height: 22,
        decoration: BoxDecoration(
          color: saved ? T.green : T.red,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 1.5),
        ),
        child: PhosphorIcon(saved ? PhosphorIconsBold.check : PhosphorIconsBold.exclamationMark,
            size: 12, color: Colors.white),
      );
}

/// Tệp đã lưu: ảnh và video là ô vuông (ảnh có thumbnail, video có nút play), tài liệu là một dòng.
/// Chạm ảnh mở màn xem ảnh của app (vuốt qua các ảnh cùng tin), chạm video mở trình phát của app;
/// tài liệu mở bằng ứng dụng khác. Nhấn giữ tệp nào để lưu tệp đó về máy ([showAttachmentActions]).
class AttachmentGallery extends StatelessWidget {
  final List<ConsultationAttachment> attachments;
  final Color foreground;
  const AttachmentGallery({super.key, required this.attachments, this.foreground = T.ink});
  @override
  Widget build(BuildContext context) {
    final media = attachments.where((a) => a.kind != AttachmentKind.document).toList();
    final docs = attachments.where((a) => a.kind == AttachmentKind.document).toList();
    final images = media.where((a) => a.kind == AttachmentKind.image).toList();
    final size = mediaTileSize(media.length);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      if (media.isNotEmpty)
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final a in media)
            a.kind == AttachmentKind.image
                ? _Thumb(a, size: size, onTap: () => openPhotoViewer(context, images, images.indexOf(a)))
                : _square(size, _videoSquare(label: size > 100 ? formatBytes(a.sizeBytes) : null),
                    key: ValueKey('attachment-${a.id}'),
                    label: 'Video ${a.name}',
                    saving: a,
                    onTap: () => openVideoPlayer(context, a)),
        ]),
      if (media.isNotEmpty && docs.isNotEmpty) const SizedBox(height: 6),
      for (final a in docs) _FileRow(a, foreground: foreground),
    ]);
  }
}

Future<void> _openExternal(BuildContext context, ConsultationAttachment a) async {
  try {
    final url = await consultationAttachments.signedUrl(a.path);
    if (!await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication)) throw StateError('launch');
  } catch (_) {
    if (context.mounted) _snack(context, 'Không mở được "${a.name}". Thử lại sau.');
  }
}

/// Tin đang gửi: ảnh/video lấy từ tệp trên máy, cùng ô vuông như khi đã lưu; tài liệu là thẻ tên tệp.
class LocalAttachmentPreview extends StatelessWidget {
  final List<PickedAttachment> files;
  const LocalAttachmentPreview({super.key, required this.files});
  @override
  Widget build(BuildContext context) {
    final media = files.where((f) => f.kind != AttachmentKind.document).toList();
    final docs = files.where((f) => f.kind == AttachmentKind.document).toList();
    final size = mediaTileSize(media.length);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      if (media.isNotEmpty)
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final f in media)
            _square(
              size,
              f.kind == AttachmentKind.image
                  ? Image.file(File(f.path),
                      fit: BoxFit.cover,
                      cacheWidth: 360,
                      errorBuilder: (_, _, _) =>
                          const Center(child: PhosphorIcon(PhosphorIconsDuotone.image, color: T.n600)))
                  : _videoSquare(),
              label: f.name,
            ),
        ]),
      if (media.isNotEmpty && docs.isNotEmpty) const SizedBox(height: 6),
      AttachmentDraftStrip(files: docs),
    ]);
  }
}

class _Thumb extends StatelessWidget {
  final ConsultationAttachment a;
  final double size;
  final VoidCallback onTap;
  const _Thumb(this.a, {required this.size, required this.onTap});
  @override
  Widget build(BuildContext context) => FutureBuilder<String>(
        future: consultationAttachments.signedUrl(a.path),
        builder: (context, snap) => _square(
          size,
          snap.data == null
              ? Center(
                  child: snap.hasError
                      ? const PhosphorIcon(PhosphorIconsDuotone.image, color: T.n600)
                      : const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)))
              : Image.network(snap.data!,
                  fit: BoxFit.cover,
                  cacheWidth: 360,
                  errorBuilder: (_, _, _) =>
                      const Center(child: PhosphorIcon(PhosphorIconsDuotone.image, color: T.n600))),
          key: ValueKey('attachment-${a.id}'),
          label: 'Ảnh ${a.name}',
          saving: a,
          onTap: snap.data == null ? null : onTap,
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
        onTap: () => _openExternal(context, a),
        onLongPress: () => showAttachmentActions(context, a),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            PhosphorIcon(_icon(a.kind, a.mimeType), size: 26, color: foreground),
            const SizedBox(width: 8),
            Flexible(
              child: ListenableBuilder(
                listenable: attachmentDownloads,
                builder: (context, _) {
                  final p = attachmentDownloads.of(a.id);
                  final status = switch (p?.state) {
                    null => 'Tài liệu · ${formatBytes(a.sizeBytes)}',
                    SaveState.saved => 'Đã lưu về máy · ${formatBytes(a.sizeBytes)}',
                    SaveState.failed => 'Chưa lưu được · nhấn giữ để thử lại',
                    _ => 'Đang lưu · ${_savingLabel(p!)}',
                  };
                  return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Text(a.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: serif(14, weight: FontWeight.w600, color: foreground)),
                    Text(status, style: serif(12, color: foreground)),
                    if (p != null && p.active)
                      Padding(
                        key: ValueKey('save-progress-${a.id}'),
                        padding: const EdgeInsets.only(top: 4),
                        child: SizedBox(
                          width: 160,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(2),
                            child: LinearProgressIndicator(
                              value: p.fraction,
                              minHeight: 3,
                              color: foreground,
                              backgroundColor: foreground.withValues(alpha: .2),
                            ),
                          ),
                        ),
                      ),
                  ]);
                },
              ),
            ),
          ]),
        ),
      );
}

/// Tệp kèm ghi chú của một phiên hoặc lịch hẹn. Không có tệp thì không chiếm chỗ.
class NoteAttachments extends StatefulWidget {
  final String? sessionId, bookingId;

  /// Chỉ hiện số tệp (danh sách ca chờ), không hiện ảnh.
  final Widget Function(int count)? countBuilder;
  const NoteAttachments({super.key, this.sessionId, this.bookingId, this.countBuilder});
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
          if (widget.countBuilder case final count?) {
            return snap.connectionState == ConnectionState.done ? count(files.length) : const SizedBox.shrink();
          }
          if (files.isEmpty) return const SizedBox.shrink();
          return Padding(
            key: const ValueKey('note-attachments'),
            padding: const EdgeInsets.only(top: 8),
            child: AttachmentGallery(attachments: files),
          );
        },
      );
}
