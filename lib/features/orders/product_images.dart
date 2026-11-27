import 'package:supabase_flutter/supabase_flutter.dart';

import '../auth/auth_service.dart' show isSignedIn;

typedef LoadProductImages =
    Future<Map<String, String>> Function(Iterable<String> ids);

/// The catalog already stores image_url. Read one batch for the visible page
/// or the products in an order, using the same authenticated catalog access.
Future<Map<String, String>> loadProductImages(Iterable<String> ids) async {
  final productIds = ids.where((id) => id.isNotEmpty).toSet().toList();
  if (productIds.isEmpty || !isSignedIn) return const {};
  try {
    final rows = await Supabase.instance.client
        .from('commercial_drugs')
        .select('id,image_url')
        .inFilter('id', productIds)
        .timeout(const Duration(seconds: 3));
    return {
      for (final row in rows)
        if (row['id'] case final String id)
          if (row['image_url'] case final String url when url.trim().isNotEmpty)
            id: url,
    };
  } catch (_) {
    // A slow or unavailable catalog image must not block shopping.
    return const {};
  }
}
