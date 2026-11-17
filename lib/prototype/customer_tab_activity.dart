import 'dart:async';
import 'package:flutter/material.dart';

final _visiblePharmacistHubs = <Object>{};
bool get customerPharmacistHubVisible => _visiblePharmacistHubs.isNotEmpty;

void setCustomerPharmacistHubVisible(Object owner, bool visible) {
  if (visible) {
    _visiblePharmacistHubs.add(owner);
  } else {
    _visiblePharmacistHubs.remove(owner);
  }
}

class CustomerTabActivity extends InheritedWidget {
  final bool active;
  const CustomerTabActivity({
    super.key,
    required this.active,
    required super.child,
  });
  static bool? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CustomerTabActivity>()?.active;
  @override
  bool updateShouldNotify(CustomerTabActivity oldWidget) =>
      active != oldWidget.active;
}

mixin CustomerTabRefresh<T extends StatefulWidget> on State<T> {
  Timer? _timer;
  bool? _active;
  Future<void>? _reading;
  bool get tabVisible => _active ?? true;

  /// Làm mới nền mỗi 5 giây khi tab đang mở. null = tab tự lo (S31 làm mới mọi thứ mỗi 5 giây khi đang hiện).
  Duration? get tabRefreshEvery => const Duration(seconds: 5);
  Future<void> refreshTab();
  void tabHidden() {}
  Future<void> refreshPage() {
    if (!mounted) return Future.value();
    if (_reading != null) return _reading!;
    final done = Completer<void>();
    _reading = done.future;
    _read(done);
    return done.future;
  }

  void _read(Completer<void> done) async {
    try {
      await refreshTab();
    } catch (_) {
      // Quiet refresh keeps the last successful content on screen.
    } finally {
      _reading = null;
      done.complete();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final active = CustomerTabActivity.of(context);
    if (active == null || active == _active) return;
    final cached = _active != null;
    _active = active;
    _timer?.cancel();
    if (active) {
      final every = tabRefreshEvery;
      if (every != null) _timer = Timer.periodic(every, (_) => refreshPage());
      if (cached) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && tabVisible) refreshPage();
        });
      }
    } else {
      tabHidden();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
