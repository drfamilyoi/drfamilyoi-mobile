import 'dart:async';
import 'package:flutter/material.dart';
import '../widgets/page_refresh_gesture.dart';
import 'setup_tour.dart';

const pharmacistTabRoutes = {'p11', 'p17', 'p46', 'p29', 'p07'};

final _visibleMessageLists = <Object>{};

/// Cached or covered tabs must not silence messages while another page is visible.
bool get pharmacistMessageListVisible => _visibleMessageLists.isNotEmpty;

class PharmacistTabScope extends InheritedWidget {
  final void Function(String) select;
  final bool fixedNavigation;
  const PharmacistTabScope({
    super.key,
    required this.select,
    this.fixedNavigation = false,
    required super.child,
  });
  static PharmacistTabScope? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<PharmacistTabScope>();
  @override
  bool updateShouldNotify(PharmacistTabScope oldWidget) => false;
}

class PharmacistTabActivity extends InheritedWidget {
  final bool active;
  const PharmacistTabActivity({
    super.key,
    required this.active,
    required super.child,
  });
  static bool? of(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<PharmacistTabActivity>()
      ?.active;
  @override
  bool updateShouldNotify(PharmacistTabActivity oldWidget) =>
      active != oldWidget.active;
}

/// Lazy, memory-only pages. Each visited tab keeps its State and scroll position.
class PharmacistTabShell extends StatefulWidget {
  final String initialRoute;
  final WidgetBuilder Function(String) builderFor;
  final RouteObserver<ModalRoute<dynamic>> observer;
  final Widget Function(BuildContext, String)? bottomNavigationBuilder;
  const PharmacistTabShell({
    super.key,
    required this.initialRoute,
    required this.builderFor,
    required this.observer,
    this.bottomNavigationBuilder,
  });
  @override
  State<PharmacistTabShell> createState() => _PharmacistTabShellState();
}

class _PharmacistTabShellState extends State<PharmacistTabShell>
    with WidgetsBindingObserver, RouteAware {
  late String _selected = widget.initialRoute;
  final _pages = <String, Widget>{};
  final _refreshSlots = {
    for (final route in pharmacistTabRoutes) route: PageRefreshSlot(),
  };
  late final _controller = PageController(
    initialPage: pharmacistTabRoutes.toList().indexOf(widget.initialRoute),
  );
  ModalRoute<dynamic>? _route;
  bool _foreground = true, _visible = true;

  void _publishMessageVisibility() {
    if (_foreground && _visible && (_selected == 'p11' || _selected == 'p17')) {
      _visibleMessageLists.add(this);
    } else {
      _visibleMessageLists.remove(this);
    }
  }

  /// Như `_go` của TabShell bên người dùng: viên nang trên thanh tab đổi ngay khi
  /// chạm, trang bên cạnh trượt sang; xa hơn một tab thì nhảy thẳng, không cho các tab
  /// ở giữa lần lượt bật lên (tải dữ liệu, thanh nhảy từng nấc).
  void _select(String route) {
    if (!pharmacistTabRoutes.contains(route) || route == _selected) return;
    FocusScope.of(context).unfocus();
    final routes = pharmacistTabRoutes.toList();
    final i = routes.indexOf(route);
    final far = (i - (_controller.page ?? routes.indexOf(_selected))).abs() > 1;
    setState(() => _selected = route);
    _publishMessageVisibility();
    if (far) return _controller.jumpToPage(i);
    _controller.animateToPage(
      i,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void initState() {
    super.initState();
    _foreground =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != null && route != _route) {
      widget.observer.unsubscribe(this);
      _route = route;
      _visible = route.isCurrent;
      widget.observer.subscribe(this, route);
    }
    _publishMessageVisibility();
  }

  void _show(bool visible) {
    if (mounted) setState(() => _visible = visible);
    _publishMessageVisibility();
  }

  @override
  void didPush() => _show(true);
  @override
  void didPopNext() => _show(true);
  @override
  void didPushNext() => _show(false);
  @override
  void didPop() => _show(false);
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (mounted) {
      setState(() => _foreground = state == AppLifecycleState.resumed);
      _publishMessageVisibility();
    }
  }

  @override
  void dispose() {
    _visibleMessageLists.remove(this);
    _controller.dispose();
    widget.observer.unsubscribe(this);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final setup = PharmacistSetup.of(context);
    if (setup != null && _visible) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setup.enterWorkspace();
        if (setup.step == PharmacistSetupStep.duty && _selected != 'p11') _select('p11');
      });
    }
    return PharmacistTabScope(
      select: _select,
      fixedNavigation: widget.bottomNavigationBuilder != null,
      // Thanh tab nổi đè lên trang; mỗi trang tự chừa chỗ dưới (PScreen).
      child: Stack(
        children: [
          Positioned.fill(
            child: PageView(
              controller: _controller,
              physics: setup?.step == null ? null : const NeverScrollableScrollPhysics(),
              onPageChanged: (index) {
                FocusScope.of(context).unfocus();
                setState(
                  () => _selected = pharmacistTabRoutes.elementAt(index),
                );
                _publishMessageVisibility();
              },
              children: [
                for (final route in pharmacistTabRoutes)
                  _KeptPharmacistTab(
                    key: ValueKey(route),
                    child: PharmacistTabActivity(
                      active: route == _selected && _visible && _foreground,
                      child: PageRefreshTarget(
                        slot: _refreshSlots[route]!,
                        child: TickerMode(
                          enabled:
                              route == _selected && _visible && _foreground,
                          child: _pages.putIfAbsent(
                            route,
                            () => Builder(builder: widget.builderFor(route)),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (widget.bottomNavigationBuilder != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onVerticalDragStart: (details) =>
                    _refreshSlots[_selected]!.current?.start(details),
                onVerticalDragUpdate: (details) =>
                    _refreshSlots[_selected]!.current?.update(details),
                onVerticalDragEnd: (details) =>
                    _refreshSlots[_selected]!.current?.end(details),
                onVerticalDragCancel: () =>
                    _refreshSlots[_selected]!.current?.cancel(),
                child: Material(
                  type: MaterialType.transparency,
                  child: Builder(
                    builder: (context) =>
                        widget.bottomNavigationBuilder!(context, _selected),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _KeptPharmacistTab extends StatefulWidget {
  final Widget child;
  const _KeptPharmacistTab({super.key, required this.child});
  @override
  State<_KeptPharmacistTab> createState() => _KeptPharmacistTabState();
}

class _KeptPharmacistTabState extends State<_KeptPharmacistTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

/// Quiet checks on tab reveal/resume and every [tabRefreshEvery] (5 s) while visible.
/// Initial loads remain owned by the screen. Hidden pages do not poll.
mixin PharmacistTabRefresh<T extends StatefulWidget> on State<T> {
  Timer? _tabTimer;
  bool? _tabActive;
  Future<void>? _tabRead;
  Future<void> refreshTab();

  /// Khoảng làm mới nền khi tab đang hiện.
  Duration get tabRefreshEvery => const Duration(seconds: 5);

  /// Việc của mỗi lần làm mới nền; mặc định như kéo làm mới. Màn có phần tự hỏi riêng (Ca trực) bỏ phần đó ra.
  Future<void> refreshTick() => refreshTab();

  Future<void> refreshPage() => _run(refreshTab);

  Future<void> _run(Future<void> Function() read) {
    if (!mounted) return Future.value();
    if (_tabRead != null) return _tabRead!;
    final done = Completer<void>();
    _tabRead = done.future;
    _readTab(done, read);
    return done.future;
  }

  void _readTab(Completer<void> done, Future<void> Function() read) async {
    try {
      await read();
    } catch (_) {
      // A background check must not replace the cached page with a loader.
    } finally {
      _tabRead = null;
      done.complete();
    }
  }

  void _check() {
    if (mounted && _tabActive == true) _run(refreshTick);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final active = PharmacistTabActivity.of(context);
    if (active == null || active == _tabActive) return;
    final previouslyMounted = _tabActive != null;
    _tabActive = active;
    _tabTimer?.cancel();
    if (active) {
      _tabTimer = Timer.periodic(tabRefreshEvery, (_) => _check());
      if (previouslyMounted) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _check());
      }
    }
  }

  @override
  void dispose() {
    _tabTimer?.cancel();
    super.dispose();
  }
}
