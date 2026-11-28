import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' show ClientException;
import 'package:supabase_flutter/supabase_flutter.dart';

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

enum DrugSaleClass { prescription, overTheCounter, unknown }

class DrugEntry {
  final Map<String, dynamic> data;
  DrugEntry(Map<String, dynamic> data) : data = Map.unmodifiable(data) {
    if (drugText(data['id']) == null || drugText(data['ten_thuoc']) == null) {
      throw const FormatException('Invalid dictionary entry');
    }
  }

  String get id => data['id'] as String;
  String get name => data['ten_thuoc'] as String;
  String? get productImageUrl => drugText(data['image_url']);
  String field(String key) => drugText(data[key]) ?? 'Chưa xác định';
  bool get withdrawn => data['is_da_rut_so_dang_ky'] == true;
  bool get expired => data['is_het_han'] == true;
  bool get active => data['is_active'] != false && !withdrawn && !expired;
  DrugSaleClass get saleClass => switch (data['phan_loai_thuoc_enum']) {
    1 => DrugSaleClass.prescription,
    2 => DrugSaleClass.overTheCounter,
    _ => DrugSaleClass.unknown,
  };
  List<Map<String, dynamic>> get monographs =>
      (data['monographs'] as List? ?? [])
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList();

  /// Preserve each ingredient's label; never imply a combination has its own
  /// product instructions when only ingredient monographs are available.
  String? section(String key) {
    final productText = drugText(data[key]);
    if (productText != null) return productText;
    final sections = [
      for (final monograph in monographs)
        if (drugText(monograph[key]) case final String text)
          '${drugText(monograph['active_ingredient_name']) ?? 'Hoạt chất'} (chuyên luận):\n$text',
    ];
    return sections.isEmpty ? null : sections.join('\n\n');
  }

  /// The existing dictionary fallback, for consumers that display one clinical field.
  List<DrugSectionBlock> sectionBlocks(String key) =>
      drugText(data[key]) != null
      ? productSectionBlocks(key)
      : monographSectionBlocks(key);

  List<DrugSectionBlock> productSectionBlocks(String key) {
    final text = drugText(data[key]);
    if (text == null) return const [];
    final items = drugListItems(text);
    return items.isEmpty ? const [] : [DrugSectionBlock(null, items)];
  }

  List<DrugSectionBlock> monographSectionBlocks(String key) => [
    for (final monograph in monographs)
      if (drugText(monograph[key]) case final String text)
        if (drugListItems(text) case final items when items.isNotEmpty)
          DrugSectionBlock(
            drugText(monograph['active_ingredient_name']) ?? 'Hoạt chất',
            items,
          ),
  ];

  String? sectionSource(String key) {
    if (drugText(data[key]) != null) {
      return drugText(data['source_url']) ?? 'Dữ liệu riêng của sản phẩm';
    }
    // Fu 18/11: no database table names in what the user reads.
    if (monographs.any((m) => drugText(m[key]) != null)) {
      return monographSourceLabel;
    }
    return null;
  }
}

const monographSourceLabel = 'Chuyên luận hoạt chất (dược thư)';

class DrugSectionBlock {
  final String? heading;
  final List<String> items;
  const DrugSectionBlock(this.heading, this.items);
}

/// Splits a dictionary field into the items a reader scans: one per line, and a line that is a
/// plain list ("Đau, sốt, đau sau phẫu thuật") into one item per entry. Commas inside brackets
/// stay ("thuốc chống co giật (phenytoin, barbiturat)"), and prose (a line with full stops) is
/// kept whole so a sentence is never cut. Items start with a capital letter.
List<String> drugListItems(String text) {
  final out = <String>[];
  for (final raw in text.split(RegExp(r'\r?\n'))) {
    var line = raw.trim().replaceFirst(RegExp(r'^[-•*+]\s*'), '');
    if (line.isEmpty) continue;
    final parts = line.contains(RegExp(r'[.!?]\s+\S'))
        ? [line]
        : _topLevelSplit(line);
    final split = parts.length >= 3;
    for (final part in split ? parts : [line]) {
      // A list entry loses its trailing punctuation; a sentence keeps its full stop.
      final item = part.trim().replaceFirst(
        RegExp(split ? r'[.;,]$' : r'[;,]$'),
        '',
      );
      if (item.isEmpty) continue;
      out.add(item[0].toUpperCase() + item.substring(1));
    }
  }
  return out;
}

List<String> _topLevelSplit(String line) {
  final parts = <String>[];
  var depth = 0;
  var start = 0;
  for (var i = 0; i < line.length; i++) {
    final c = line[i];
    if (c == '(' || c == '[') depth++;
    if ((c == ')' || c == ']') && depth > 0) depth--;
    if (depth == 0 && (c == ',' || c == ';')) {
      parts.add(line.substring(start, i));
      start = i + 1;
    }
  }
  parts.add(line.substring(start));
  return parts.where((p) => p.trim().isNotEmpty).toList();
}

/// Detail rows already read, shared by every dictionary screen (Fu 18/11: a drug someone already
/// opened comes back at once). The rows are reference data that change only when the DAV dump or
/// the monographs are reloaded, so half an hour is safe; a failed read is never cached.
class DrugDetailCache {
  final Duration ttl;
  final int maxEntries;
  final _entries = <String, (DrugEntry, DateTime)>{};
  DrugDetailCache({
    this.ttl = const Duration(minutes: 30),
    this.maxEntries = 100,
  });

  static final shared = DrugDetailCache();

  DrugEntry? get(String id, DateTime now) {
    final hit = _entries.remove(id);
    if (hit == null || !now.isBefore(hit.$2)) return null;
    _entries[id] = hit; // most recently used last
    return hit.$1;
  }

  void put(String id, DrugEntry entry, DateTime now) {
    _entries.remove(id);
    _entries[id] = (entry, now.add(ttl));
    while (_entries.length > maxEntries) {
      _entries.remove(_entries.keys.first);
    }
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
  final DrugDetailCache detailCache;
  final Future<Map<String, String>> Function(Iterable<String> ids)?
  productImages;
  final _pendingDetails = <String, Future<DrugEntry>>{};
  SupabaseDrugDictionaryRepository({
    DictionaryRpc? rpc,
    this.cacheTtl = const Duration(minutes: 1),
    this.maxCachedPages = 30,
    this.requestTimeout = const Duration(seconds: 20),
    DateTime Function()? now,
    DrugDetailCache? detailCache,
    this.productImages,
  }) : assert(maxCachedPages > 0),
       // The real client shares one cache across screens; a test's fake rpc gets its own.
       detailCache =
           detailCache ??
           (rpc == null ? DrugDetailCache.shared : DrugDetailCache()),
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
        // Keep lookup working while the manual 055 rollout is pending.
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
        // Also protect older deployments until manual migration 056 is applied.
        if (entry.withdrawn || entry.expired) continue;
        unique.putIfAbsent(entry.id, () => entry);
      }
      final entries = unique.values;
      final images = await productImages?.call(unique.keys);
      final page = DrugPage(
        List.unmodifiable([
          for (final entry in entries) _withImage(entry, images?[entry.id]),
        ]),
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

  DrugEntry _withImage(DrugEntry entry, String? url) =>
      url == null || url == entry.productImageUrl
      ? entry
      : DrugEntry({...entry.data, 'image_url': url});

  @override
  Future<DrugEntry> detail(String id) async {
    final cached = detailCache.get(id, _now());
    final entry =
        cached ??
        await (_pendingDetails[id] ??= _fetchDetail(id).whenComplete(() {
          _pendingDetails.remove(id);
        }));
    if (entry.productImageUrl != null || productImages == null) return entry;
    final images = await productImages!([id]);
    return _withImage(entry, images[id]);
  }

  Future<DrugEntry> _fetchDetail(String id) async {
    try {
      final response = await _rpc('get_drug_dictionary_entry', {
        'p_id': id,
      }).timeout(requestTimeout);
      if (response == null) {
        throw const DrugDictionaryFailure(
          'Không tìm thấy thuốc này trong dược thư.',
        );
      }
      final entry = DrugEntry(Map<String, dynamic>.from(response as Map));
      detailCache.put(id, entry, _now());
      return entry;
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
