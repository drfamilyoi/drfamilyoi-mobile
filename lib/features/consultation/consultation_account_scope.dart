import 'dart:async';
import 'package:flutter/widgets.dart';
import '../../pharmacist/data/backend.dart';

/// Screen-local generation also invalidates work on logout -> login of the same ID.
mixin ConsultationAccountScope<T extends StatefulWidget> on State<T> {
  String? get currentAccountId;
  void accountChanged();
  StreamSubscription<dynamic>? _auth;
  String? _account;
  int _generation = 0;
  (String?, int) get accountTicket => (_account, _generation);

  @override
  void initState() {
    super.initState();
    _account = currentAccountId;
    if (Backend.ready) {
      _auth = Backend.auth.onAuthStateChange.listen((_) => syncAccount());
    }
  }

  void syncAccount() {
    if (!mounted || currentAccountId == _account) return;
    _account = currentAccountId;
    _generation++;
    accountChanged();
  }

  bool ownsTicket((String?, int) ticket) {
    if (!mounted) return false;
    syncAccount();
    return ticket == accountTicket;
  }

  @override
  void dispose() {
    _generation++;
    _auth?.cancel();
    super.dispose();
  }
}
