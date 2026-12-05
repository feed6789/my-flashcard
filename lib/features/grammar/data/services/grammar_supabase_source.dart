import 'package:flashcard_app/config/supabase_config.dart';
import 'package:flashcard_app/features/grammar/data/models/grammar_model.dart';
import 'package:flashcard_app/features/grammar/data/models/grammar_example_model.dart';
import 'package:flashcard_app/features/grammar/data/models/grammar_progress_model.dart';

class GrammarSupabaseSource {
  Future<List<Grammar>> getAllGrammar() async {
    final response = await SupabaseConfig.client
        .from('grammar')
        .select()
        .order('grammar_id');
    return response.map((j) => Grammar.fromJson(j)).toList();
  }

  Future<List<GrammarExample>> getAllExamples() async {
    final response = await SupabaseConfig.client
        .from('grammar_examples')
        .select()
        .order('grammar_id')
        .order('sort_order');
    return response.map((j) => GrammarExample.fromJson(j)).toList();
  }

  Future<List<GrammarProgress>> getUserProgress() async {
    final user = SupabaseConfig.currentUser;
    if (user == null) return [];
    final response = await SupabaseConfig.client
        .from('grammar_progress')
        .select()
        .eq('user_id', user.id);
    return response.map((j) => GrammarProgress.fromJson(j)).toList();
  }

  Future<GrammarProgress?> upsertProgress(GrammarProgress p) async {
    final user = SupabaseConfig.currentUser;
    if (user == null) return null;
    final data = p.copyWith(userId: user.id).toJson();
    data.remove('id');
    data.remove('created_at');
    final response = await SupabaseConfig.client
        .from('grammar_progress')
        .upsert(data, onConflict: 'user_id,grammar_id')
        .select()
        .maybeSingle();
    if (response == null) return null;
    return GrammarProgress.fromJson(response);
  }
}