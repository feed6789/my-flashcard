import 'package:flashcard_app/config/supabase_config.dart';
import 'package:flashcard_app/features/grammar/data/models/grammar_model.dart';
import 'package:flashcard_app/features/grammar/data/models/grammar_example_model.dart';
import 'package:flashcard_app/features/grammar/data/models/grammar_progress_model.dart';

class GrammarSupabaseSource {
  /// Lấy toàn bộ grammar (nội dung)
  Future<List<Grammar>> getAllGrammar() async {
    try {
      final response = await SupabaseConfig.client
          .from('grammar')
          .select()
          .order('grammar_id');
      print('📥 Fetched ${response.length} grammar from Supabase');
      return response.map((j) => Grammar.fromJson(j)).toList();
    } catch (e) {
      print('❌ Error fetching grammar: $e');
      rethrow;
    }
  }

  /// Lấy toàn bộ examples
  Future<List<GrammarExample>> getAllExamples() async {
    try {
      final response = await SupabaseConfig.client
          .from('grammar_examples')
          .select()
          .order('grammar_id')
          .order('sort_order');
      print('📥 Fetched ${response.length} grammar examples from Supabase');
      return response.map((j) => GrammarExample.fromJson(j)).toList();
    } catch (e) {
      print('❌ Error fetching examples: $e');
      rethrow;
    }
  }

  /// Lấy progress của user hiện tại
  Future<List<GrammarProgress>> getUserProgress() async {
    try {
      final user = SupabaseConfig.currentUser;
      if (user == null) {
        print('⚠️ Not authenticated, skip fetching progress');
        return [];
      }
      final response = await SupabaseConfig.client
          .from('grammar_progress')
          .select()
          .eq('user_id', user.id);
      print('📥 Fetched ${response.length} grammar progress from Supabase');
      return response.map((j) => GrammarProgress.fromJson(j)).toList();
    } catch (e) {
      print('❌ Error fetching grammar progress: $e');
      return [];
    }
  }

  /// Upsert 1 progress
  Future<GrammarProgress?> upsertProgress(GrammarProgress p) async {
    try {
      final user = SupabaseConfig.currentUser;
      if (user == null) return null;

      final data = p.toJson();
      data['user_id'] = user.id;
      data.remove('id'); // để Supabase tự sinh
      data.remove('created_at');
      data['updated_at'] = DateTime.now().toUtc().toIso8601String();

      final response = await SupabaseConfig.client
          .from('grammar_progress')
          .upsert(data, onConflict: 'user_id,grammar_id')
          .select()
          .maybeSingle();

      if (response == null) return null;
      return GrammarProgress.fromJson(response);
    } catch (e) {
      print('❌ Error upserting grammar progress: $e');
      rethrow;
    }
  }

  /// Xóa toàn bộ progress của user (dùng khi reset)
  Future<void> deleteAllProgress() async {
    final user = SupabaseConfig.currentUser;
    if (user == null) return;
    await SupabaseConfig.client
        .from('grammar_progress')
        .delete()
        .eq('user_id', user.id);
  }
}