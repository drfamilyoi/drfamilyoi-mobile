// Nút nổi kiểu AssistiveTouch của iOS (mặc định bật; tắt ở S44 → Ứng dụng): kéo đi đâu cũng được, thả ra thì
// dạt về mép gần nhất, chạm thì mở Trợ lý với cuộc trò chuyện mới. Chỉ hiện khi đang ở app
// người dùng — ẩn ở cửa đăng nhập, chế độ dược sĩ, và khi sheet/dialog đang mở.
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../mode_switch.dart' show canOpenUserScreen, rootNavigatorKey, rootRouteObserver;
import '../../prototype/design.dart' show T;
import '../../prototype_v2/today.dart' show showAssistant;
import 'ai_chat_controller.dart' show aiChat;

// Mặc định bật (Khoa 06/12/2026); ai đã tắt ở S44 thì khoá đã lưu giữ lựa chọn đó.
final assistiveTouch = ValueNotifier<bool>(true);
const _prefKey = 'assistive_touch_v1';

Future<void> setAssistiveTouch(bool on) async {
  assistiveTouch.value = on;
  try {
    await (await SharedPreferences.getInstance()).setBool(_prefKey, on);
  } catch (_) {} // không lưu được thì chỉ mất lựa chọn ở lần mở app sau
}

/// Đặt ở `MaterialApp.builder`, bọc Navigator gốc.
class AssistiveTouchLayer extends StatefulWidget {
  final Widget child;
  const AssistiveTouchLayer({super.key, required this.child});
  @override
  State<AssistiveTouchLayer> createState() => _AssistiveTouchLayerState();
}

class _AssistiveTouchLayerState extends State<AssistiveTouchLayer> {
  static const _size = 56.0, _margin = 8.0;
  Offset? _pos; // null = chưa kéo lần nào: mép phải, trên thanh tab
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    assistiveTouch.addListener(_refresh);
    rootRouteObserver.addListener(_refresh);
    SharedPreferences.getInstance().then((p) {
      assistiveTouch.value = p.getBool(_prefKey) ?? true;
    }, onError: (Object _) {});
  }

  @override
  void dispose() {
    assistiveTouch.removeListener(_refresh);
    rootRouteObserver.removeListener(_refresh);
    super.dispose();
  }

  // Navigator báo đổi route ngay trong lúc nó build; dựng lại layer bên trên thì phải chờ hết khung hình.
  void _refresh() {
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    } else if (mounted) {
      setState(() {});
    }
  }

  Offset _clamp(Offset p, Size screen, EdgeInsets pad) => Offset(
        p.dx.clamp(_margin, screen.width - _size - _margin),
        p.dy.clamp(pad.top + _margin, screen.height - pad.bottom - _size - _margin),
      );

  // Nút ẩn khi màn Trợ lý đang mở, nên chạm vào luôn là từ ngoài màn chat: mở cuộc mới.
  // Phiên cũ vẫn trong S50; đang gửi dở thì newSession tự bỏ qua, giữ phiên đó.
  void _open() {
    final ctx = rootNavigatorKey.currentContext;
    if (ctx == null) return;
    aiChat.newSession();
    showAssistant(ctx);
  }

  @override
  Widget build(BuildContext context) {
    final show = assistiveTouch.value && canOpenUserScreen() && rootRouteObserver.top?.settings.name != 's28';
    final screen = MediaQuery.sizeOf(context);
    final pad = MediaQuery.paddingOf(context);
    final pos = _clamp(_pos ?? Offset(screen.width, screen.height * .62), screen, pad);
    // Navigator luôn là con đầu của Stack: bật/tắt nút không được làm nó dựng lại.
    return Stack(children: [
      widget.child,
      if (show)
        AnimatedPositioned(
          duration: _dragging ? Duration.zero : const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          left: pos.dx,
          top: pos.dy,
          child: Semantics(
            button: true,
            label: 'Trợ lý AI',
            child: GestureDetector(
              key: const Key('assistive-touch'),
              onTap: _open,
              onPanStart: (_) => setState(() {
                _dragging = true;
                _pos = pos;
              }),
              onPanUpdate: (d) => setState(() => _pos = _clamp(_pos! + d.delta, screen, pad)),
              onPanEnd: (_) => setState(() {
                _dragging = false;
                _pos = Offset(pos.dx + _size / 2 < screen.width / 2 ? 0 : screen.width, pos.dy);
              }),
              child: AnimatedOpacity(
                opacity: _dragging ? 1 : .8,
                duration: const Duration(milliseconds: 150),
                // Vòng trắng, logo DrFamilyOi ở giữa (ảnh nền trắng nên cắt tròn cho khỏi lộ góc).
                child: Container(
                  width: _size,
                  height: _size,
                  padding: const EdgeInsets.all(6),
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: T.shell,
                    shape: BoxShape.circle,
                    boxShadow: [BoxShadow(color: T.green.withValues(alpha: .25), blurRadius: 12, offset: const Offset(0, 4))],
                  ),
                  child: Image.asset('assets/images/logo.png'),
                ),
              ),
            ),
          ),
        ),
    ]);
  }
}
