import 'package:flutter/material.dart';
import 'package:flashcard_app/core/database/local_database.dart';
import 'package:flashcard_app/features/grammar/data/models/grammar_model.dart';
import 'package:flashcard_app/features/grammar/data/models/grammar_example_model.dart';

class GrammarDetailPage extends StatefulWidget {
  final Grammar grammar;
  const GrammarDetailPage({super.key, required this.grammar});

  @override
  State<GrammarDetailPage> createState() => _GrammarDetailPageState();
}

class _GrammarDetailPageState extends State<GrammarDetailPage> {
  List<GrammarExample> _examples = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadExamples();
  }

  Future<void> _loadExamples() async {
    final examples = await LocalDatabase().getExamplesForGrammar(widget.grammar.grammarId);
    setState(() {
      _examples = examples;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final g = widget.grammar;
    return Scaffold(
      appBar: AppBar(
        title: Text(g.grammarId),
        backgroundColor: Theme.of(context).colorScheme.inversePrimary,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Pattern
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Theme.of(context).primaryColor.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      g.grammarPattern,
                      style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                    ),
                  ),
                  const SizedBox(height: 12),
                  // Nghĩa
                  if (g.meaningVi != null) _section('🇻🇳 Nghĩa', g.meaningVi!),
                  if (g.meaningEn != null) _section('🇬🇧 Meaning', g.meaningEn!),
                  if (g.connectionRules != null) _section('🔗 Cách nối', g.connectionRules!),
                  if (g.usageAndNuance != null) _section('💡 Cách dùng', g.usageAndNuance!),
                  if (g.applicationNotes != null) _section('📝 Ghi chú', g.applicationNotes!),
                  if (g.similarGrammar != null) _section('🔀 Tương tự', g.similarGrammar!),
                  if (g.tagList.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Wrap(
                        spacing: 6,
                        children: g.tagList.map((t) => Chip(
                          label: Text(t, style: const TextStyle(fontSize: 11)),
                          visualDensity: VisualDensity.compact,
                        )).toList(),
                      ),
                    ),
                  const Divider(height: 32),
                  Text('📚 Ví dụ (${_examples.length})',
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  ..._examples.map((ex) => Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(ex.jp, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                              if (ex.reading != null)
                                Text(ex.reading!, style: const TextStyle(fontSize: 13, color: Colors.grey)),
                              const SizedBox(height: 6),
                              if (ex.vi != null) Text('🇻🇳 ${ex.vi!}'),
                              if (ex.en != null) Text('🇬🇧 ${ex.en!}'),
                              if (ex.note != null)
                                Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: Text('📝 ${ex.note!}', style: const TextStyle(fontSize: 12)),
                                ),
                              if (ex.difficulty != null || ex.exampleType != null)
                                Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: Wrap(
                                    spacing: 6,
                                    children: [
                                      if (ex.difficulty != null)
                                        Chip(label: Text(ex.difficulty!, style: const TextStyle(fontSize: 10))),
                                      if (ex.exampleType != null)
                                        Chip(label: Text(ex.exampleType!, style: const TextStyle(fontSize: 10))),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                      )),
                ],
              ),
            ),
    );
  }

  Widget _section(String title, String content) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
          const SizedBox(height: 4),
          Text(content, style: const TextStyle(fontSize: 14)),
        ],
      ),
    );
  }
}