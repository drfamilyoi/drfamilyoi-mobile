import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' show ClientException;
import 'package:supabase_flutter/supabase_flutter.dart';

const unavailableDrugSection =
    'Chưa có dữ liệu cho mục này. Vui lòng xem tờ hướng dẫn sử dụng hoặc hỏi bác sĩ/dược sĩ.';
const drugDisclaimer =
    'Thông tin chỉ để tham khảo, không thay thế tư vấn của bác sĩ/dược sĩ. Không tự dùng thuốc hoặc thay đổi liều dùng.';
const drugConnectionMessage =
    'Không thể kết nối Internet. Vui lòng kiểm tra Wi-Fi hoặc dữ liệu di động và thử lại.';
const drugServerMessage =
    'Không thể kết nối đến dịch vụ tra cứu thuốc lúc này. Vui lòng thử lại sau.';
const drugTimeoutMessage =
    'Kết nối bị gián đoạn hoặc phản hồi quá chậm. Vui lòng kiểm tra Internet và thử lại.';

String? drugText(Object? value) {
  final text = value is String ? value.trim() : '';
  return text.isEmpty ? null : text;
}

class DrugEntry {
  final Map<String, dynamic> data;
  DrugEntry(Map<String, dynamic> data) : data = Map.unmodifiable(data) {
    if (drugText(data['id']) == null || drugText(data['ten_thuoc']) == null) {
      throw const FormatException('Invalid dictionary entry');
    }
  }

  String get id => data['id'] as String;
  String get name => data['ten_thuoc'] as String;
  String field(String key) => drugText(data[key]) ?? 'Chưa xác định';
  bool get withdrawn => data['is_da_rut_so_dang_ky'] == true;
  bool get expired => data['is_het_han'] == true;
  List<Map<String, dynamic>> get monographs =>
      (data['monographs'] as List? ?? [])
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList();

  /// Preserve each ingredient's label; never imply a combination has its own
  /// product instructions when only ingredient monographs are available.
  String section(String key) {
    final productText = drugText(data[key]);
    if (productText != null) return productText;
    final entries = monographs;
    if (!entries.any((m) => drugText(m[key]) != null)) {
      return unavailableDrugSection;
    }
    return entries
        .map(
          (m) =>
              '${drugText(m['active_ingredient_name']) ?? 'Hoạt chất'} (chuyên luận):\n${drugText(m[key]) ?? unavailableDrugSection}',
        )
        .join('\n\n');
  }

  String sectionSource(String key) {
    if (drugText(data[key]) != null) {
      return drugText(data['source_url']) ?? 'Dữ liệu riêng của sản phẩm';
    }
    if (monographs.any((m) => drugText(m[key]) != null)) {
      return 'Chuyên luận hoạt chất · clinical_monographs';
    }
    return unavailableDrugSection;
  }
}

class DrugPage {
  final List<DrugEntry> entries;
  final int total;
  final int nextOffset;
  const DrugPage(this.entries, this.total, this.nextOffset);
  bool get hasMore => nextOffset < total;
}

class DrugDictionaryFailure implements Exception {
  final String message;
  const DrugDictionaryFailure(this.message);
  factory DrugDictionaryFailure.from(Object error) {
    if (error is DrugDictionaryFailure) return error;
    if (error is SocketException || error is ClientException) {
      return const DrugDictionaryFailure(drugConnectionMessage);
    }
    if (error is TimeoutException) {
      return const DrugDictionaryFailure(drugTimeoutMessage);
    }
    if (error is PostgrestException) {
      return const DrugDictionaryFailure(drugServerMessage);
    }
    return const DrugDictionaryFailure(
      'Chưa thể tải dược thư lúc này. Vui lòng thử lại sau.',
    );
  }
}

abstract interface class DrugDictionaryRepository {
  Future<DrugPage> search(String query, {int limit = 20, int offset = 0});
  Future<DrugEntry> detail(String id);
}

typedef DictionaryRpc =
    Future<dynamic> Function(String function, Map<String, dynamic> parameters);

class SupabaseDrugDictionaryRepository implements DrugDictionaryRepository {
  final DictionaryRpc _rpc;
  final Duration cacheTtl;
  final int maxCachedPages;
  final Duration requestTimeout;
  final DateTime Function() _now;
  final _cache = <String, _CachedDrugPage>{};
  final _pending = <String, Future<DrugPage>>{};
  SupabaseDrugDictionaryRepository({
    DictionaryRpc? rpc,
    this.cacheTtl = const Duration(minutes: 1),
    this.maxCachedPages = 30,
    this.requestTimeout = const Duration(seconds: 20),
    DateTime Function()? now,
  }) : assert(maxCachedPages > 0),
       _now = now ?? DateTime.now,
       _rpc =
           rpc ??
           ((name, params) async =>
               Supabase.instance.client.rpc(name, params: params));

  @override
  Future<DrugPage> search(
    String query, {
    int limit = 20,
    int offset = 0,
  }) async {
    query = query.trim();
    if (query.runes.length < 2) return const DrugPage([], 0, 0);
    if (limit < 1 || limit > 50 || offset < 0) {
      throw ArgumentError('Invalid dictionary page');
    }
    final cacheKey = '${query.toLowerCase()}\u0000$limit\u0000$offset';
    final cached = _cache.remove(cacheKey);
    if (cached != null && _now().isBefore(cached.expiresAt)) {
      _cache[cacheKey] = cached;
      return cached.page;
    }
    return _pending[cacheKey] ??= _fetchPage(query, limit, offset, cacheKey);
  }

  Future<DrugPage> _fetchPage(
    String query,
    int limit,
    int offset,
    String cacheKey,
  ) async {
    try {
      final parameters = <String, dynamic>{
        'p_query': query,
        'p_limit': limit,
        'p_offset': offset,
      };
      dynamic response;
      try {
        response = await _rpc(
          'search_drug_dictionary_with_packaging',
          parameters,
        ).timeout(requestTimeout);
      } on PostgrestException catch (error) {
        // Keep lookup working while the manual 049 rollout is pending.
        if (error.code != 'PGRST202') rethrow;
        response = await _rpc(
          'search_drug_dictionary',
          parameters,
        ).timeout(requestTimeout);
      }
      final rows = (response as List).cast<Map>();
      final unique = <String, DrugEntry>{};
      for (final row in rows) {
        final entry = DrugEntry(Map<String, dynamic>.from(row));
        // Also protect older deployments until manual migration 050 is applied.
        if (entry.withdrawn || entry.expired) continue;
        unique.putIfAbsent(entry.id, () => entry);
      }
      final page = DrugPage(
        List.unmodifiable(unique.values),
        rows.isEmpty ? offset : (rows.first['total_count'] as num).toInt(),
        offset + rows.length,
      );
      _cache[cacheKey] = _CachedDrugPage(page, _now().add(cacheTtl));
      while (_cache.length > maxCachedPages) {
        _cache.remove(_cache.keys.first);
      }
      return page;
    } catch (error) {
      throw DrugDictionaryFailure.from(error);
    } finally {
      _pending.remove(cacheKey);
    }
  }

  @override
  Future<DrugEntry> detail(String id) async {
    try {
      final response = await _rpc('get_drug_dictionary_entry', {
        'p_id': id,
      }).timeout(requestTimeout);
      if (response == null) {
        throw const DrugDictionaryFailure(
          'Không tìm thấy thuốc này trong dược thư.',
        );
      }
      return DrugEntry(Map<String, dynamic>.from(response as Map));
    } catch (error) {
      throw DrugDictionaryFailure.from(error);
    }
  }
}

class _CachedDrugPage {
  final DrugPage page;
  final DateTime expiresAt;
  const _CachedDrugPage(this.page, this.expiresAt);
}
