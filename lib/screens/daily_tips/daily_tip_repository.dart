import 'package:supabase_flutter/supabase_flutter.dart';

import '../../data/models/daily_tips_model.dart';

abstract interface class DailyTipRepository {
  Future<List<DailyTipsModel>> fetchActiveTips();
}

class SupabaseDailyTipRepository implements DailyTipRepository {
  const SupabaseDailyTipRepository(this.client);

  final SupabaseClient client;

  @override
  Future<List<DailyTipsModel>> fetchActiveTips() async {
    final rows = await client
        .from('daily_tips')
        .select('id,title,content,image_url,is_active,created_at')
        .eq('is_active', true)
        .order('created_at', ascending: true)
        .order('id', ascending: true);
    return List<Map<String, dynamic>>.from(
      rows,
    ).map(DailyTipsModel.fromJson).toList(growable: false);
  }
}
