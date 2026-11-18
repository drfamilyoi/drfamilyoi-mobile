import 'dart:async';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/drug_dictionary/drug_dictionary_repository.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/drug_dictionary/drug_dictionary_controller.dart';

Map<String, dynamic> row(String id, {int total = 3}) => {
  'id': id,
  'ten_thuoc': 'Panadol $id',
  'total_count': total,
  'hoat_chat_chinh': 'Paracetamol',
  'ham_luong': '500 mg',
  'so_dang_ky': 'VD-$id',
  'monographs': <dynamic>[],
};

void main() {
  test(
    'search hides flagged records while preserving raw pagination offset',
    () async {
      final repository = SupabaseDrugDictionaryRepository(
        rpc: (_, _) async => [
          {...row('1', total: 4), 'is_da_rut_so_dang_ky': true},
          {...row('2', total: 4), 'is_het_han': true},
          {...row('3', total: 4), 'is_het_han': null},
          row('4', total: 4),
        ],
      );
      final page = await repository.search('Pa');
      expect(page.entries.map((entry) => entry.id), ['3', '4']);
      expect(page.nextOffset, 4);
    },
  );

  test(
    'pending packaging migration falls back to the original search RPC',
    () async {
      final calls = <String>[];
      final repository = SupabaseDrugDictionaryRepository(
        rpc: (name, parameters) async {
          calls.add(name);
          expect(parameters, {'p_query': 'Pa', 'p_limit': 20, 'p_offset': 0});
          if (name == 'search_drug_dictionary_with_packaging') {
            throw const PostgrestException(
              message: 'Missing RPC',
              code: 'PGRST202',
            );
          }
          return [row('1')];
        },
      );
      final page = await repository.search('Pa');
      expect(calls, [
        'search_drug_dictionary_with_packaging',
        'search_drug_dictionary',
      ]);
      expect(page.entries.single.field('dong_goi'), 'Chưa xác định');
    },
  );

  test('connection, service and timeout messages are distinct', () {
    expect(
      DrugDictionaryFailure.from(const SocketException('private host')).message,
      drugConnectionMessage,
    );
    expect(
      DrugDictionaryFailure.from(ClientException('private host')).message,
      drugConnectionMessage,
    );
    expect(
      DrugDictionaryFailure.from(
        const PostgrestException(message: 'private SQL', code: '503'),
      ).message,
      drugServerMessage,
    );
    expect(
      DrugDictionaryFailure.from(TimeoutException('private host')).message,
      drugTimeoutMessage,
    );
  });

  test('unresponsive search and detail requests time out safely', () async {
    final repository = SupabaseDrugDictionaryRepository(
      requestTimeout: const Duration(milliseconds: 10),
      rpc: (_, _) => Completer<dynamic>().future,
    );
    for (final request in [
      () => repository.search('Pa'),
      () => repository.detail('1'),
    ]) {
      await expectLater(
        request(),
        throwsA(
          isA<DrugDictionaryFailure>().having(
            (failure) => failure.message,
            'timeout message',
            drugTimeoutMessage,
          ),
        ),
      );
    }
  });

  test(
    'recent pages cache by query, limit and offset and expire after one minute',
    () async {
      var current = DateTime.utc(2026, 10, 6);
      var calls = 0;
      final repository = SupabaseDrugDictionaryRepository(
        now: () => current,
        rpc: (_, _) async {
          calls++;
          return [row('$calls')];
        },
      );
      final first = await repository.search(' Panadol ');
      expect(
        (await repository.search('PANADOL')).entries.single.id,
        first.entries.single.id,
      );
      expect(calls, 1);
      await repository.search('Panadol', offset: 20);
      await repository.search('Panadol', limit: 10);
      expect(calls, 3);
      current = current.add(const Duration(minutes: 1));
      await repository.search('Panadol');
      expect(calls, 4);
    },
  );

  test('cache has a bounded least-recently-used eviction policy', () async {
    final queries = <String>[];
    final repository = SupabaseDrugDictionaryRepository(
      maxCachedPages: 2,
      rpc: (_, params) async {
        queries.add(params['p_query'] as String);
        return [row('1')];
      },
    );
    await repository.search('aa');
    await repository.search('bb');
    await repository.search('aa'); // Touch aa: bb becomes least recently used.
    await repository.search('cc');
    await repository.search('bb');
    expect(queries, ['aa', 'bb', 'cc', 'bb']);
  });

  test(
    'concurrent identical requests share a call; errors are never cached',
    () async {
      final pending = Completer<dynamic>();
      var calls = 0;
      final repository = SupabaseDrugDictionaryRepository(
        rpc: (_, _) {
          calls++;
          if (calls == 1) return pending.future;
          return Future.value([row('success')]);
        },
      );
      final first = repository.search('Panadol');
      final second = repository.search('Panadol');
      expect(calls, 1);
      final errors = Future.wait([
        expectLater(first, throwsA(isA<DrugDictionaryFailure>())),
        expectLater(second, throwsA(isA<DrugDictionaryFailure>())),
      ]);
      pending.completeError(const SocketException('offline'));
      await errors;
      expect((await repository.search('Panadol')).entries.single.id, 'success');
      expect(calls, 2);
    },
  );

  test(
    'keyboard submission skips debounce and cancels its scheduled request',
    () async {
      var calls = 0;
      final repository = SupabaseDrugDictionaryRepository(
        cacheTtl: Duration.zero,
        rpc: (_, _) async {
          calls++;
          return [row('1', total: 1)];
        },
      );
      final controller = DrugDictionaryController(repository);
      addTearDown(controller.dispose);
      controller.setQuery('Panadol');
      await controller.submit();
      expect(controller.entries.single.id, '1');
      expect(controller.loading, isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 350));
      expect(calls, 1);
    },
  );

  test('all query types use trimmed paginated RPC parameters', () async {
    final calls = <Map<String, dynamic>>[];
    final repository = SupabaseDrugDictionaryRepository(
      rpc: (name, params) async {
        expect(name, 'search_drug_dictionary_with_packaging');
        calls.add(params);
        return [row('1', total: 55)];
      },
    );
    for (final query in [' Panadol ', 'Paracetamol', 'VD-123']) {
      final page = await repository.search(query, limit: 15, offset: 30);
      expect(calls.last, {
        'p_query': query.trim(),
        'p_limit': 15,
        'p_offset': 30,
      });
      expect(page.nextOffset, 31);
      expect(page.total, 55);
      expect(page.hasMore, isTrue);
      expect(page.entries.single.field('ham_luong'), '500 mg');
    }
    await repository.search(' a ');
    expect(calls.length, 3);
  });

  test(
    'mapping deduplicates without corrupting raw pagination offset',
    () async {
      final repository = SupabaseDrugDictionaryRepository(
        rpc: (_, params) async => [row('1'), row('1'), row('2')],
      );
      final page = await repository.search('Pa');
      expect(page.entries.map((e) => e.id), ['1', '2']);
      expect(page.nextOffset, 3);
      expect(page.hasMore, isFalse);
    },
  );

  test(
    'empty response ends pagination; malformed response has friendly error',
    () async {
      final empty = SupabaseDrugDictionaryRepository(rpc: (_, _) async => []);
      expect((await empty.search('Pa', offset: 20)).hasMore, isFalse);
      final malformed = SupabaseDrugDictionaryRepository(
        rpc: (_, _) async => [
          {'secret': 'raw'},
        ],
      );
      await expectLater(
        malformed.search('Pa'),
        throwsA(isA<DrugDictionaryFailure>()),
      );
    },
  );

  test('detail uses exact DAV id and maps withdrawn/expired flags', () async {
    final repository = SupabaseDrugDictionaryRepository(
      rpc: (name, params) async {
        expect(name, 'get_drug_dictionary_entry');
        expect(params, {'p_id': 'correct-id'});
        return {
          ...row('correct-id'),
          'is_da_rut_so_dang_ky': true,
          'is_het_han': true,
        };
      },
    );
    final entry = await repository.detail('correct-id');
    expect(entry.id, 'correct-id');
    expect(entry.withdrawn && entry.expired, isTrue);
    expect(entry.field('duong_dung'), 'Chưa xác định');
  });

  test(
    'product sections win; fallback preserves ingredient and provenance',
    () {
      final entry = DrugEntry({
        ...row('1'),
        'indications': 'Product indication',
        'source_url': 'https://thuocbietduoc.com.vn/product',
        'contraindications': '  ',
        'monographs': [
          {
            'active_ingredient_name': 'A',
            'indications': 'Generic indication',
            'contraindications': 'A warning',
          },
          {'active_ingredient_name': 'B', 'contraindications': 'B warning'},
        ],
      });
      expect(entry.section('indications'), 'Product indication');
      expect(entry.sectionSource('indications'), contains('/product'));
      expect(
        entry.section('contraindications'),
        contains('A (chuyên luận):\nA warning'),
      );
      expect(
        entry.section('contraindications'),
        contains('B (chuyên luận):\nB warning'),
      );
      expect(
        entry.sectionSource('contraindications'),
        allOf(contains('Chuyên luận'), isNot(contains('clinical_monographs'))),
      );
      for (final key in [
        'interactions',
        'dosage_instructions',
        'administration_instructions',
        'precautions',
        'side_effects',
      ]) {
        expect(entry.section(key), isNull);
        expect(entry.sectionBlocks(key), isEmpty);
      }
    },
  );

  test('partial monograph content omits the ingredient without data', () {
    final entry = DrugEntry({
      ...row('1'),
      'monographs': [
        {'active_ingredient_name': 'A', 'interactions': 'A interaction'},
        {'active_ingredient_name': 'B', 'interactions': '  '},
      ],
    });
    expect(entry.section('interactions'), contains('A interaction'));
    expect(entry.sectionBlocks('interactions').map((b) => b.heading), ['A']);
    expect(entry.section('interactions'), isNot(contains('B (chuyên luận)')));
  });

  test(
    'transport and server failures never expose raw exception text',
    () async {
      for (final failure in [
        const SocketException('private host'),
        ClientException('secret'),
        TimeoutException('raw'),
        const PostgrestException(message: 'SQL secret'),
        StateError('stack trace'),
      ]) {
        final repository = SupabaseDrugDictionaryRepository(
          rpc: (_, _) async => throw failure,
        );
        await expectLater(
          repository.search('Pa'),
          throwsA(
            isA<DrugDictionaryFailure>()
                .having((e) => e.message, 'friendly', contains('Vui lòng'))
                .having(
                  (e) => e.message,
                  'no raw text',
                  isNot(contains('secret')),
                ),
          ),
        );
        await expectLater(
          repository.detail('1'),
          throwsA(isA<DrugDictionaryFailure>()),
        );
      }
    },
  );

  test(
    'controller merges pages by id and retries the same failed offset',
    () async {
      var fail = true;
      final offsets = <int>[];
      final repository = SupabaseDrugDictionaryRepository(
        rpc: (_, params) async {
          final offset = params['p_offset'] as int;
          offsets.add(offset);
          if (offset == 0) return [row('1', total: 4), row('2', total: 4)];
          if (fail) {
            fail = false;
            throw const SocketException('offline');
          }
          return [row('2', total: 4), row('3', total: 4)];
        },
      );
      final controller = DrugDictionaryController(repository, pageSize: 2);
      addTearDown(controller.dispose);
      controller.setQuery('Pa');
      await controller.retry();
      await controller.loadMore();
      expect(controller.entries.length, 2);
      expect(controller.error, contains('Internet'));
      await controller.retry();
      expect(offsets, [0, 2, 2]);
      expect(controller.entries.map((e) => e.id), ['1', '2', '3']);
      expect(controller.hasMore, isFalse);
    },
  );

  test('older search completion cannot replace the current query', () async {
    final first = Completer<dynamic>();
    final repository = SupabaseDrugDictionaryRepository(
      rpc: (_, params) async {
        if (params['p_query'] == 'old') return first.future;
        return [row('new', total: 1)];
      },
    );
    final controller = DrugDictionaryController(repository);
    addTearDown(controller.dispose);
    controller.setQuery('old');
    final pending = controller.retry();
    controller.setQuery('new');
    await controller.retry();
    first.complete([row('old', total: 1)]);
    await pending;
    expect(controller.entries.single.id, 'new');
  });

  test('Fu 18/11: a plain list splits into items, brackets and prose stay whole', () {
    expect(
      drugListItems('thuốc chống đông (coumarin, indandion), rượu, isoniazid'),
      ['Thuốc chống đông (coumarin, indandion)', 'Rượu', 'Isoniazid'],
    );
    expect(drugListItems('Đau, sốt'), ['Đau, sốt'], reason: 'two parts read fine as one line');
    const prose = 'Uống sau ăn, ngày 2 lần. Không dùng quá 4 g mỗi ngày, kể cả trẻ em.';
    expect(drugListItems(prose), [prose]);
    expect(drugListItems('- a\n\n• b'), ['A', 'B']);
  });

  test('Fu 18/11: an opened drug is served from the cache; a failed read is not cached', () async {
    var calls = 0;
    var fail = true;
    final repository = SupabaseDrugDictionaryRepository(
      rpc: (name, params) async {
        calls++;
        if (fail) throw const SocketException('down');
        return row('cached-id');
      },
    );
    await expectLater(repository.detail('cached-id'), throwsA(isA<DrugDictionaryFailure>()));
    fail = false;
    final both = await Future.wait([repository.detail('cached-id'), repository.detail('cached-id')]);
    expect(both.first.id, 'cached-id');
    expect(calls, 2, reason: 'two concurrent opens share one read');
    await repository.detail('cached-id');
    expect(calls, 2);
    expect(DrugEntry({...row('1'), 'monographs': [{'active_ingredient_name': 'A', 'side_effects': 'x'}]})
        .sectionSource('side_effects'), monographSourceLabel);
  });
}
