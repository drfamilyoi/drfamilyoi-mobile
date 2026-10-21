import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Android's login screen is an exit boundary, never a route back to onboarding.
class DoubleBackToExit extends StatefulWidget {
  final Widget child;
  const DoubleBackToExit({super.key, required this.child});

  @override
  State<DoubleBackToExit> createState() => _DoubleBackToExitState();
}

class _DoubleBackToExitState extends State<DoubleBackToExit>
    with WidgetsBindingObserver {
  static const _window = Duration(seconds: 2);
  Timer? _timer;
  bool _armed = false;

  void _reset() {
    _armed = false;
    _timer?.cancel();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ModalRoute.of(context)?.isCurrent == false) _reset();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _reset();
  }

  void _back(bool didPop, Object? result) {
    if (didPop || ModalRoute.of(context)?.isCurrent == false) return;
    if (MediaQuery.viewInsetsOf(context).bottom > 0) {
      FocusManager.instance.primaryFocus?.unfocus();
      _reset();
      return;
    }
    if (_armed) {
      _reset();
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      SystemNavigator.pop();
      return;
    }
    _armed = true;
    _timer = Timer(_window, _reset);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Nhấn quay lại lần nữa để thoát ứng dụng.'),
          duration: _window,
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  @override
  void dispose() {
    _reset();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // iOS does not support quitting the application with a Back gesture.
    if (Theme.of(context).platform != TargetPlatform.android) {
      return widget.child;
    }
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: _back,
      child: widget.child,
    );
  }
}
