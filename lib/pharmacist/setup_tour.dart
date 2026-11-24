import 'dart:async';
import 'package:flutter/material.dart';

import 'data/pharmacist_repo.dart';
import 'data/backend.dart';

enum PharmacistSetupStep {
  duty('Vào ca', 'Bật ca trực để nhận tư vấn tức thì.'),
  queue('Hàng đợi', 'Xem và phản hồi các yêu cầu tư vấn đang chờ.'),
  appointments('Lịch hẹn', 'Xem và quản lý các buổi tư vấn đã đặt lịch.'),
  earnings('Thu nhập', 'Theo dõi thu nhập và trạng thái chi trả.'),
  profile('Tôi', 'Quản lý hồ sơ và thông tin tài khoản.'),
  publicProfile('Hồ sơ công khai', 'Mở hồ sơ công khai để cài đặt phí tư vấn.'),
  fee('Phí tư vấn', 'Chọn phí tư vấn để hoàn tất thiết lập tài khoản.');

  const PharmacistSetupStep(this.title, this.description);
  final String title;
  final String description;
}

class PharmacistSetup extends ChangeNotifier {
  final _anchors = <PharmacistSetupStep, GlobalKey>{};
  bool workspace = false;
  bool editing = false;
  PharmacistSetupStep? step;

  static PharmacistSetup? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_SetupScope>()?.notifier;

  GlobalKey? anchor(PharmacistSetupStep target) =>
      step != target ? null : _anchors.putIfAbsent(target, GlobalKey.new);

  void begin() {
    step = PharmacistSetupStep.duty;
    notifyListeners();
  }

  void enterWorkspace() {
    if (workspace) return;
    workspace = true;
    notifyListeners();
  }

  void tap(PharmacistSetupStep target) {
    if (step != target) return;
    if (target == PharmacistSetupStep.fee) {
      editing = true;
    } else {
      step = PharmacistSetupStep.values[target.index + 1];
    }
    notifyListeners();
  }

  void finishEditing({required bool saved}) {
    if (step != PharmacistSetupStep.fee) return;
    editing = false;
    if (saved) step = null;
    notifyListeners();
  }
}

class _SetupScope extends InheritedNotifier<PharmacistSetup> {
  const _SetupScope({required PharmacistSetup setup, required super.child})
    : super(notifier: setup);
}

class PharmacistSetupHost extends StatefulWidget {
  const PharmacistSetupHost({super.key, required this.child, this.loadProfile});
  final Widget child;
  final Future<PharmProfile> Function()? loadProfile;

  @override
  State<PharmacistSetupHost> createState() => _PharmacistSetupHostState();
}

class _PharmacistSetupHostState extends State<PharmacistSetupHost> {
  final _setup = PharmacistSetup();
  final _stack = GlobalKey();
  Timer? _layoutTimer;
  Rect? _focus;
  bool _loading = true;
  bool _loadFailed = false;

  @override
  void initState() {
    super.initState();
    _setup.addListener(_syncTour);
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadFailed = false;
    });
    try {
      final profile = await (widget.loadProfile ?? PharmacistRepo.profile)();
      if (!mounted) return;
      if (!profile.consultationSetupComplete && !profile.suspended) {
        _setup.begin();
      }
    } on PharmError {
      if (mounted) _loadFailed = true;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _syncTour() {
    if (!mounted) return;
    setState(() => _focus = null);
    _layoutTimer?.cancel();
    if (_setup.step != null && _setup.workspace && !_setup.editing) {
      _layoutTimer = Timer.periodic(
        const Duration(milliseconds: 70),
        (_) => _measure(),
      );
    }
  }

  void _measure() {
    final step = _setup.step;
    if (!mounted || step == null) return;
    final anchor = _setup.anchor(step)?.currentContext;
    final target = anchor?.findRenderObject();
    final stack = _stack.currentContext?.findRenderObject();
    if (target is! RenderBox ||
        stack is! RenderBox ||
        !target.hasSize ||
        !stack.hasSize) {
      return;
    }
    final rect =
        target.localToGlobal(Offset.zero, ancestor: stack) & target.size;
    if (!rect.overlaps(Offset.zero & stack.size) || rect.isEmpty) {
      if (anchor != null && step == PharmacistSetupStep.publicProfile) {
        unawaited(Scrollable.ensureVisible(anchor, alignment: 0.5));
      }
      return;
    }
    if (_focus != rect) setState(() => _focus = rect);
  }

  @override
  void dispose() {
    _layoutTimer?.cancel();
    _setup.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final step = _setup.step;
    final focus = _focus;
    return _SetupScope(
      setup: _setup,
      child: Stack(
        key: _stack,
        fit: StackFit.expand,
        children: [
          widget.child,
          if (_setup.workspace && (_loading || _loadFailed))
            ColoredBox(
              color: Colors.black54,
              child: Center(
                child: _loadFailed
                    ? FilledButton(
                        onPressed: _load,
                        child: const Text('Thử tải lại hồ sơ'),
                      )
                    : const CircularProgressIndicator(),
              ),
            ),
          if (_setup.workspace && step != null && !_setup.editing)
            if (focus == null)
              const AbsorbPointer(child: ColoredBox(color: Colors.black54))
            else
              _Spotlight(step: step, focus: focus),
        ],
      ),
    );
  }
}

class _Spotlight extends StatelessWidget {
  const _Spotlight({required this.step, required this.focus});
  final PharmacistSetupStep step;
  final Rect focus;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final width = bounds.maxWidth;
      final height = bounds.maxHeight;
      final clipped = focus.intersect(Rect.fromLTWH(0, 0, width, height));
      final above = clipped.center.dy > height / 2;
      const margin = 16.0;
      Widget dim(double x, double y, double w, double h) => Positioned(
        left: x,
        top: y,
        width: w,
        height: h,
        child: const AbsorbPointer(child: ColoredBox(color: Colors.black54)),
      );
      return Stack(
        children: [
          dim(0, 0, width, clipped.top),
          dim(0, clipped.bottom, width, height - clipped.bottom),
          dim(0, clipped.top, clipped.left, clipped.height),
          dim(
            clipped.right,
            clipped.top,
            width - clipped.right,
            clipped.height,
          ),
          Positioned.fromRect(
            rect: clipped,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.white, width: 2),
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ),
          Positioned(
            left: margin,
            right: margin,
            top: above ? null : clipped.bottom + 26,
            bottom: above ? height - clipped.top + 26 : null,
            child: IgnorePointer(
              child: Material(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        step.title,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(step.description, textAlign: TextAlign.center),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: (clipped.center.dx - 12).clamp(0, width - 24).toDouble(),
            top: above ? null : clipped.bottom + 2,
            bottom: above ? height - clipped.top + 2 : null,
            child: IgnorePointer(
              child: Icon(
                above ? Icons.arrow_downward : Icons.arrow_upward,
                color: Colors.white,
              ),
            ),
          ),
        ],
      );
    },
  );
}
