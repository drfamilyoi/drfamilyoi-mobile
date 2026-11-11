// 62 · Quyền dùng gói của nhóm (DFOI-378). Chỉ chủ nhóm mở được (từ S52). Số đếm và ngày, không nội dung.
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/family/plan_sharing.dart';
import '../../prototype/design.dart';

class S62PlanSharing extends StatefulWidget {
  final PlanSharingApi? api;
  const S62PlanSharing({super.key, this.api});
  @override
  State<S62PlanSharing> createState() => _S62State();
}

class _S62State extends State<S62PlanSharing> {
  PlanSharingApi get _api => widget.api ?? const SupabasePlanSharingApi();
  PlanSharing? _data;
  String? _error;
  int _gen = 0;
  final _pending = <String, bool>{}; // "member-feature" → giá trị đang hiện trong lúc lưu

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final g = ++_gen;
    try {
      final d = await _api.overview();
      if (mounted && g == _gen) setState(() { _data = d; _error = null; });
    } on PostgrestException catch (e) {
      if (mounted && g == _gen) {
        setState(() => _error = e.code == '42501'
            ? 'Chỉ chủ nhóm xem được trang này.'
            : 'Chưa tải được. Kéo xuống để thử lại.');
      }
    } catch (_) {
      if (mounted && g == _gen) setState(() => _error = 'Chưa tải được. Kéo xuống để thử lại.');
    }
  }

  Future<void> _toggle(PlanSharingMember m, PlanFeature f, bool on) async {
    final key = '${m.id}-${f.name}';
    setState(() => _pending[key] = on);
    try {
      await _api.set(m.id, f, on);
      final d = _data;
      if (mounted && d != null) {
        final patched = f == PlanFeature.aiChat ? m.copyWith(aiChat: on) : m.copyWith(planCalls: on);
        setState(() => _data = d.withMember(patched));
      }
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(
              content: Text(e is PostgrestException && e.code == '42501'
                  ? 'Thành viên này không còn trong nhóm của bạn.'
                  : 'Chưa lưu được. Thử lại.')));
      }
      await _load();
    } finally {
      if (mounted) setState(() => _pending.remove(key));
    }
  }

  Widget _switch(PlanSharingMember m, PlanFeature f, String label, {bool enabled = true}) {
    final key = '${m.id}-${f.name}';
    final value = _pending[key] ?? (f == PlanFeature.aiChat ? m.aiChat : m.planCalls);
    return SwitchListTile(
      key: ValueKey('switch-$key'),
      contentPadding: EdgeInsets.zero,
      title: Text(label, style: serif(14)),
      value: value,
      onChanged: !enabled || _pending.containsKey(key) ? null : (v) => _toggle(m, f, v),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = _data;
    String two(int n) => n.toString().padLeft(2, '0');
    final end = d?.cycleEndsAt;
    final free = d != null && d.aiRemaining == null;
    return Scaffold(
      appBar: AppBar(title: const Text('Quyền dùng gói')),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_error != null) Text(_error!, style: serif(13, color: T.red)),
            if (d == null && _error == null) const Center(child: CircularProgressIndicator()),
            if (d != null) ...[
              if (free)
                Text('Gói Miễn phí không có lượt gọi và trợ lý AI dùng chung. Nâng cấp gói để chia sẻ với thành viên.',
                    style: serif(14, color: T.n700))
              else ...[
                Text('Nhóm còn ${d.callsRemaining} lượt gọi', style: serif(18, weight: FontWeight.w600)),
                if (end != null) Text('Chu kỳ hết ngày ${two(end.day)}/${two(end.month)}', style: serif(13, color: T.n700)),
                Text('Trợ lý AI nhóm còn ${d.aiRemaining}/${d.aiLimit} tin hôm nay', style: serif(14)),
              ],
              const SizedBox(height: 8),
              Text('Tắt một quyền chỉ ngừng phần dùng chung của nhóm. Gói riêng và lượt gọi thử của thành viên vẫn giữ.',
                  style: serif(12.5, color: T.n600, height: 1.45)),
              const Divider(height: 28),
              if (d.members.isEmpty) Text('Nhóm chưa có thành viên.', style: serif(14, color: T.n700)),
              for (final m in d.members) ...[
                Text(m.name, style: serif(16, weight: FontWeight.w600)),
                Text(m.usageLine, style: serif(13, color: T.n700)),
                if (m.locked) Text('Đang tạm khoá do vượt số người của gói.', style: serif(12.5, color: T.n600)),
                _switch(m, PlanFeature.planCalls, 'Dùng lượt gọi dược sĩ của nhóm', enabled: !free),
                _switch(m, PlanFeature.aiChat, 'Dùng trợ lý AI của nhóm', enabled: !free),
                const Divider(height: 24),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
