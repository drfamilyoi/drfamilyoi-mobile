/// DFOI-421: link mời gia đình (`https://<inviteHost>/invite/<token>`) mở S99. Vào nhóm không
/// bao giờ tự động: S99 chỉ điền sẵn mã, người dùng chọn quan hệ rồi bấm "Tham gia".
library;

import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/material.dart';

import '../../core/network/mobile_offline_pages.dart' show customerConnectionPage;
import '../../mode_switch.dart' show canOpenInvite, rootNavigatorKey;
import '../../prototype/screens/screens_profile.dart' show S99;
import 'invite_link.dart';

/// Mã từ link chưa mở được (chưa đăng nhập, đang ở cửa đăng nhập/wizard, khởi động, chế độ
/// dược sĩ). [openPendingInvite] tiêu nó khi [goHome] đưa người dùng vào S14.
///
/// ponytail: chỉ giữ trong bộ nhớ — app bị giết giữa chừng thì mở lại link. Lưu
/// SharedPreferences khi nào có người cần.
String? pendingInviteToken;

StreamSubscription<Uri>? _links;

/// Gọi một lần lúc khởi động (main.dart). app_links phát cả link mở app lúc cold start.
void listenForInviteLinks() {
  _links ??= AppLinks().uriLinkStream.listen(handleInviteLink);
}

void handleInviteLink(Uri uri) {
  final token = inviteTokenFrom(uri.toString());
  if (token == null) return;
  final nav = rootNavigatorKey.currentState;
  if (nav == null || !canOpenInvite()) {
    pendingInviteToken = token;
    return;
  }
  showInvite(nav, token);
}

/// Gọi từ [goHome] sau khi S14 đã lên.
void openPendingInvite() {
  final token = pendingInviteToken;
  final nav = rootNavigatorKey.currentState;
  if (token == null || nav == null || !canOpenInvite()) return;
  pendingInviteToken = null;
  showInvite(nav, token);
}

/// Mở S99 với [token]; S99 đang ở trên cùng thì thay nó (AC7: không chồng hai màn).
///
/// ponytail: chỉ gỡ S99 nằm trên cùng — S99 đang mở máy quét bên trên thì vẫn chồng.
@visibleForTesting
void showInvite(NavigatorState nav, String token, {Widget Function(String token)? page}) {
  nav.popUntil((r) => r.settings.name != 's99');
  nav.push(MaterialPageRoute<void>(
    settings: RouteSettings(name: 's99', arguments: token),
    builder: (_) => page?.call(token) ?? customerConnectionPage('s99', S99(key: ValueKey(token), initialToken: token)),
  ));
}
