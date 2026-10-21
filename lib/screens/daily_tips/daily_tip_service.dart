import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/models/daily_tips_model.dart';
import 'daily_tip_repository.dart';

typedef DailyTipClock = DateTime Function();

class CachedDailyTip {
  const CachedDailyTip({required this.dateKey, required this.tip});

  final String dateKey;
  final DailyTipsModel tip;

  Map<String, dynamic> toJson() => {'date': dateKey, 'tip': tip.toJson()};

  factory CachedDailyTip.fromJson(Map<String, dynamic> json) => CachedDailyTip(
    dateKey: json['date'] as String,
    tip: DailyTipsModel.fromJson(Map<String, dynamic>.from(json['tip'] as Map)),
  );
}

abstract interface class DailyTipCache {
  Future<CachedDailyTip?> read();
  Future<void> write(CachedDailyTip selection);
}

class SharedPreferencesDailyTipCache implements DailyTipCache {
  static const cacheKey = 'daily_tip_selection_v1';

  @override
  Future<CachedDailyTip?> read() async {
    final value = (await SharedPreferences.getInstance()).getString(cacheKey);
    if (value == null) return null;
    try {
      return CachedDailyTip.fromJson(
        Map<String, dynamic>.from(jsonDecode(value) as Map),
      );
    } on Object {
      return null;
    }
  }

  @override
  Future<void> write(CachedDailyTip selection) async {
    await (await SharedPreferences.getInstance()).setString(
      cacheKey,
      jsonEncode(selection.toJson()),
    );
  }
}

class DailyTipService {
  DailyTipService({
    required this.repository,
    required this.cache,
    DailyTipClock? clock,
  }) : clock = clock ?? DateTime.now;

  final DailyTipRepository repository;
  final DailyTipCache cache;
  final DailyTipClock clock;

  DateTime get localDate {
    final now = clock().toLocal();
    return DateTime(now.year, now.month, now.day);
  }

  String get currentDateKey => dateKey(localDate);

  static String dateKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  static int dayNumber(DateTime date) => DateTime.utc(
    date.year,
    date.month,
    date.day,
  ).difference(DateTime.utc(1970)).inDays;

  Future<DailyTipsModel?> resolveToday() async {
    final date = localDate;
    final todayKey = dateKey(date);
    final cached = await cache.read();
    if (cached?.dateKey == todayKey) return cached!.tip;

    final tips = await repository.fetchActiveTips();
    if (tips.isEmpty) return null;

    final selected = tips[dayNumber(date) % tips.length];
    await cache.write(CachedDailyTip(dateKey: todayKey, tip: selected));
    return selected;
  }
}

enum DailyTipStatus { loading, success, empty, error }

class DailyTipController extends ChangeNotifier {
  DailyTipController(this.service);

  final DailyTipService service;
  DailyTipStatus status = DailyTipStatus.loading;
  DailyTipsModel? tip;
  String? resolvedDateKey;
  DateTime? resolvedDate;
  Object? error;
  bool _disposed = false;

  DateTime get displayDate => resolvedDate ?? service.localDate;

  Future<void> load({bool quiet = false}) async {
    if (!quiet) status = DailyTipStatus.loading;
    error = null;
    if (!quiet) _notify();
    final attemptedDate = service.localDate;
    final attemptedDateKey = DailyTipService.dateKey(attemptedDate);
    try {
      final result = await service.resolveToday();
      if (_disposed) return;
      resolvedDateKey = attemptedDateKey;
      resolvedDate = attemptedDate;
      tip = result;
      status = result == null ? DailyTipStatus.empty : DailyTipStatus.success;
    } on Object catch (caught) {
      if (_disposed) return;
      if (quiet && resolvedDateKey == attemptedDateKey && tip != null) return;
      resolvedDateKey = attemptedDateKey;
      resolvedDate = attemptedDate;
      tip = null;
      error = caught;
      status = DailyTipStatus.error;
    }
    _notify();
  }

  Future<void> onAppResumed() async {
    if (resolvedDateKey != service.currentDateKey) await load();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
