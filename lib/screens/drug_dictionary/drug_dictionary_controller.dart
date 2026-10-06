import 'dart:async';
import 'package:flutter/foundation.dart';
import 'drug_dictionary_repository.dart';

class DrugDictionaryController extends ChangeNotifier {
  final DrugDictionaryRepository repository;
  final int pageSize;
  DrugDictionaryController(this.repository, {this.pageSize = 20});
  Timer? _debounce;
  int _generation = 0;
  bool _disposed = false;
  String query = '';
  List<DrugEntry> entries = [];
  bool loading = false;
  bool loadingMore = false;
  bool hasMore = false;
  String? error;
  int total = 0;
  int _offset = 0;

  void setQuery(String value) {
    _debounce?.cancel();
    final generation = ++_generation;
    query = value.trim();
    entries = [];
    total = _offset = 0;
    hasMore = loadingMore = false;
    error = null;
    loading = query.runes.length >= 2;
    notifyListeners();
    if (loading) {
      _debounce = Timer(
        const Duration(milliseconds: 300),
        () => _load(generation, more: false),
      );
    }
  }

  Future<void> retry() async {
    _debounce?.cancel();
    if (query.runes.length < 2) return;
    await _load(_generation, more: entries.isNotEmpty);
  }

  Future<void> submit() async {
    _debounce?.cancel();
    if (query.runes.length < 2) return;
    await _load(_generation, more: false);
  }

  Future<void> loadMore() async {
    if (loading || loadingMore || !hasMore || error != null) return;
    await _load(_generation, more: true);
  }

  Future<void> _load(int generation, {required bool more}) async {
    if (_disposed) return;
    if (more) {
      loadingMore = true;
    } else {
      loading = true;
    }
    error = null;
    notifyListeners();
    try {
      final page = await repository.search(
        query,
        limit: pageSize,
        offset: more ? _offset : 0,
      );
      if (_disposed || generation != _generation) return;
      final unique = <String, DrugEntry>{
        if (more)
          for (final entry in entries) entry.id: entry,
      };
      for (final entry in page.entries) {
        unique.putIfAbsent(entry.id, () => entry);
      }
      entries = unique.values.toList();
      total = page.total;
      _offset = page.nextOffset;
      hasMore = page.hasMore && page.entries.isNotEmpty;
    } catch (failure) {
      if (_disposed || generation != _generation) return;
      error = DrugDictionaryFailure.from(failure).message;
    } finally {
      if (!_disposed && generation == _generation) {
        loading = loadingMore = false;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    ++_generation;
    _debounce?.cancel();
    super.dispose();
  }
}
