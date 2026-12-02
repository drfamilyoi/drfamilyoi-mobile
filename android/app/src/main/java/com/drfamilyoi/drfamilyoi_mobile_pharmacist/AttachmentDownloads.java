package com.drfamilyoi.drfamilyoi_mobile_pharmacist;

import android.Manifest;
import android.app.DownloadManager;
import android.content.Context;
import android.content.pm.PackageManager;
import android.database.Cursor;
import android.net.Uri;
import android.os.Build;
import android.os.Environment;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * DFOI-335: lưu tệp đính kèm tư vấn về máy bằng DownloadManager của hệ thống. Tải chạy ở tiến trình
 * của hệ thống nên tiếp tục khi app ra nền hoặc bị tắt, và thông báo có thanh tiến trình là của hệ
 * thống, app không cần dịch vụ nền riêng. Dart (`attachment_downloads.dart`) hỏi tiến trình qua
 * [query] để vẽ thanh tiến trình trên bong bóng chat.
 *
 * Ảnh vào Pictures/DrFamilyOi, video vào Movies/DrFamilyOi, tài liệu vào Download/DrFamilyOi.
 * Trùng tên thì DownloadManager tự thêm hậu tố.
 */
final class AttachmentDownloads {
    private AttachmentDownloads() {}

    static final String FOLDER = "DrFamilyOi";

    /** Android 9 trở xuống mới cần quyền ghi bộ nhớ để ghi vào thư mục công khai. */
    static boolean needsStoragePermission(Context context) {
        return Build.VERSION.SDK_INT < Build.VERSION_CODES.Q
                && context.checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE)
                        != PackageManager.PERMISSION_GRANTED;
    }

    /** Strips directory traversal sequences, path separators, and control characters natively. */
    static String sanitizeFileName(String raw) {
        if (raw == null) return "tep";
        String cleaned = raw.replace('\\', '/');
        int slash = cleaned.lastIndexOf('/');
        if (slash >= 0) cleaned = cleaned.substring(slash + 1);
        cleaned = cleaned.replace("..", "_").replaceAll("[\\x00-\\x1f\\x7f]", "_").trim();
        while (cleaned.startsWith(".")) cleaned = cleaned.substring(1);
        if (cleaned.isEmpty()) return "tep";
        return cleaned.length() > 180 ? cleaned.substring(0, 180) : cleaned;
    }

    static long enqueue(Context context, String url, String name, String mime, String kind) {
        DownloadManager dm = manager(context);
        Uri uri = Uri.parse(url);
        if (!"https".equalsIgnoreCase(uri.getScheme())) {
            throw new IllegalArgumentException("Only HTTPS attachment downloads are allowed");
        }
        String safeName = sanitizeFileName(name);
        String dir;
        switch (kind) {
            case "image": dir = Environment.DIRECTORY_PICTURES; break;
            case "video": dir = Environment.DIRECTORY_MOVIES; break;
            default: dir = Environment.DIRECTORY_DOWNLOADS;
        }
        DownloadManager.Request request = new DownloadManager.Request(uri)
                .setTitle(safeName)
                .setDescription("Đang lưu từ DrFamilyOi")
                .setMimeType(mime)
                .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED)
                .setAllowedOverMetered(true)
                .setAllowedOverRoaming(true)
                .setDestinationInExternalPublicDir(dir, FOLDER + "/" + safeName);
        return dm.enqueue(request);
    }

    /** Mỗi id một dòng: status (pending/running/paused/done/failed), downloaded, total. Id đã bị huỷ thì không có dòng. */
    static List<Map<String, Object>> query(Context context, List<Number> ids) {
        List<Map<String, Object>> rows = new ArrayList<>();
        if (ids.isEmpty()) return rows;
        long[] raw = new long[ids.size()];
        for (int i = 0; i < raw.length; i++) raw[i] = ids.get(i).longValue();
        try (Cursor c = manager(context).query(new DownloadManager.Query().setFilterById(raw))) {
            if (c == null) return rows;
            int id = c.getColumnIndexOrThrow(DownloadManager.COLUMN_ID);
            int status = c.getColumnIndexOrThrow(DownloadManager.COLUMN_STATUS);
            int done = c.getColumnIndexOrThrow(DownloadManager.COLUMN_BYTES_DOWNLOADED_SO_FAR);
            int total = c.getColumnIndexOrThrow(DownloadManager.COLUMN_TOTAL_SIZE_BYTES);
            while (c.moveToNext()) {
                Map<String, Object> row = new HashMap<>();
                row.put("id", c.getLong(id));
                row.put("status", status(c.getInt(status)));
                row.put("downloaded", c.getLong(done));
                row.put("total", c.getLong(total));
                rows.add(row);
            }
        }
        return rows;
    }

    static void cancel(Context context, long id) {
        manager(context).remove(id);
    }

    private static String status(int s) {
        switch (s) {
            case DownloadManager.STATUS_PENDING: return "pending";
            case DownloadManager.STATUS_RUNNING: return "running";
            case DownloadManager.STATUS_PAUSED: return "paused";
            case DownloadManager.STATUS_SUCCESSFUL: return "done";
            default: return "failed";
        }
    }

    private static DownloadManager manager(Context context) {
        DownloadManager dm = (DownloadManager) context.getSystemService(Context.DOWNLOAD_SERVICE);
        if (dm == null) throw new IllegalStateException("DownloadManager unavailable");
        return dm;
    }
}
