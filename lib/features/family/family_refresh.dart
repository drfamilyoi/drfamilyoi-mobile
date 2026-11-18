import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'family_service.dart';

/// Invalidate sensitive family screens on account, membership and resume changes.
/// Polling also catches removal by a host on another device.
class _FamilyObserver extends WidgetsBindingObserver {
  final VoidCallback refresh;
  _FamilyObserver(this.refresh);
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) refresh();
  }
}

mixin FamilyRefresh<T extends StatefulWidget> on State<T> {
  late final _FamilyObserver _observer;
  StreamSubscription<AuthState>? _auth;
  StreamSubscription<void>? _changes;
  Timer? _poll;
  String? _account;
  bool get familyPollingEnabled => familyClientAvailable;
  void familyChanged();
  void familyAccountChanged() => familyChanged();
  void familyMembershipChanged() => familyChanged();
  /// Gọi mỗi 5 giây. Mặc định như familyChanged(); màn nào hiện vòng chờ khi đọc lại
  /// thì ghi đè bằng một lần đọc êm (giữ nội dung tới khi bản mới về) để không nháy.
  void familyPolled() => familyChanged();

  @override
  void initState() {
    super.initState();
    _observer = _FamilyObserver(() { if (mounted) familyChanged(); });
    WidgetsBinding.instance.addObserver(_observer);
    if (familyClientAvailable) {
      _account = familyAccountId;
      _auth = Supabase.instance.client.auth.onAuthStateChange.listen((_) {
        if (_account == familyAccountId) return;
        _account = familyAccountId;
        resetFamilyContext();
        if (mounted) familyAccountChanged();
      });
    }
    _changes = familyChanges.listen((_) { if (mounted) familyMembershipChanged(); });
    if (familyPollingEnabled) {
      _poll = Timer.periodic(const Duration(seconds: 5), (_) {
        if (mounted) familyPolled();
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(_observer);
    _auth?.cancel();
    _changes?.cancel();
    _poll?.cancel();
    super.dispose();
  }
}
