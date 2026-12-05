import 'package:flutter/material.dart';
import 'package:flashcard_app/core/database/local_database.dart';
import 'package:flashcard_app/features/grammar/data/models/grammar_model.dart';
import 'package:flashcard_app/features/grammar/data/services/grammar_excel_import_service.dart';
import 'package:flashcard_app/features/grammar/presentation/pages/grammar_detail_page.dart';
import 'package:flashcard_app/config/supabase_config.dart';
import 'package:flashcard_app/features/grammar/data/datasources/grammar_supabase_source.dart';
import 'package:flashcard_app/features/grammar/data/models/grammar_example_model.dart';
import 'package:flashcard_app/features/grammar/data/models/grammar_progress_model.dart';
import 'package:flashcard_app/features/grammar/presentation/pages/grammar_study_page.dart';

class GrammarListPage extends StatefulWidget {
  const GrammarListPage({super.key});

  @override
  State<GrammarListPage> createState() => _GrammarListPageState();
}

class _GrammarListPageState extends State<GrammarListPage> {
  List<Grammar> _grammars = [];
  bool _loading = true;
  String _searchQuery = '';
  String? _selectedLevel;
  bool _isDownloading = false;

  @override
  void initState() {
    super.initState();
    _loadGrammars();
  }

  Future<void> _loadGrammars() async {
    setState(() => _loading = true);
    try {
      final all = await LocalDatabase().getAllGrammar();
      setState(() {
        _grammars = all;
        _loading = false;
      });
    } catch (e) {
      print('❌ Error: $e');
      setState(() => _loading = false);
    }
  }

  List<Grammar> get _filtered {
    var list = _grammars;
    if (_selectedLevel != null) {
      list = list.where((g) => g.jlptLevel == _selectedLevel).toList();
    }
    if (_searchQuery.isNotEmpty) {
      final q = _searchQuery.toLowerCase();
      list = list
          .where((g) =>
              g.grammarPattern.toLowerCase().contains(q) ||
              (g.meaningVi?.toLowerCase().contains(q) ?? false) ||
              (g.meaningEn?.toLowerCase().contains(q) ?? false))
          .toList();
    }
    return list;
  }

  Future<void> _downloadFromSupabase() async {
    if (_isDownloading) return;

    setState(() => _isDownloading = true);

    try {
      print('🔄 Downloading grammar from Supabase...');
      final source = GrammarSupabaseSource();
      final localDb = LocalDatabase();

      // 1. Pull grammar trước (để examples có FK)
      final grammars = await source.getAllGrammar();
      if (grammars.isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('⚠️ No grammar available on server'),
            backgroundColor: Colors.orange,
          ),
        );
        return;
      }
      await localDb.saveAllGrammar(grammars);

      // 2. Pull examples
      final examples = await source.getAllExamples();
      await localDb.saveAllGrammarExamples(examples);

      // 3. Pull progress nếu đã login
      int progressCount = 0;
      if (SupabaseConfig.isAuthenticated) {
        final progress = await source.getUserProgress();
        for (final p in progress) {
          await localDb.upsertGrammarProgress(p);
        }
        progressCount = progress.length;
      }

      // 4. Reload UI
      await _loadGrammars();

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '✅ Downloaded ${grammars.length} grammar, '
            '${examples.length} examples'
            '${progressCount > 0 ? ", $progressCount progress" : ""}',
          ),
          backgroundColor: Colors.green,
          duration: const Duration(seconds: 3),
        ),
      );

      print('✅ Download completed');
    } catch (e) {
      print('❌ Download failed: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
              '❌ Download failed: ${e.toString().replaceFirst('Exception: ', '')}'),
          backgroundColor: Colors.red,
          duration: const Duration(seconds: 5),
        ),
      );
    } finally {
      if (mounted) setState(() => _isDownloading = false);
    }
  }

  Future<void> _import() async {
    try {
      final service = GrammarExcelImportService();
      final result = await service.importBothFiles();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
            '✅ Imported ${result.grammars} grammar, ${result.examples} examples'),
        backgroundColor: Colors.green,
      ));
      await _loadGrammars();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('❌ Import failed: $e'),
        backgroundColor: Colors.red,
      ));
    }
  }

  Future<void> _confirmDeleteAll() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xóa toàn bộ Grammar?'),
        content: const Text('Hành động này không thể hoàn tác.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete All'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await LocalDatabase().deleteAllGrammar();
      await _loadGrammars();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('✅ Deleted all grammar'),
          backgroundColor: Colors.green,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Grammar'),
        backgroundColor: Theme.of(context).colorScheme.inversePrimary,
        actions: [
          if (_isDownloading)
            const Padding(
              padding: EdgeInsets.all(12),
              child: SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert),
              onSelected: (v) {
                if (v == 'download') _downloadFromSupabase();
                if (v == 'import') _import();
                if (v == 'delete_all') _confirmDeleteAll();
              },
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: 'download',
                  child: Row(
                    children: [
                      Icon(Icons.cloud_download, color: Colors.blue, size: 20),
                      SizedBox(width: 12),
                      Text('Download from Server'),
                    ],
                  ),
                ),
                const PopupMenuItem(
                  value: 'import',
                  child: Row(
                    children: [
                      Icon(Icons.upload_file, color: Colors.green, size: 20),
                      SizedBox(width: 12),
                      Text('Import Excel'),
                    ],
                  ),
                ),
                const PopupMenuDivider(),
                const PopupMenuItem(
                  value: 'delete_all',
                  child: Row(
                    children: [
                      Icon(Icons.delete_sweep, color: Colors.red, size: 20),
                      SizedBox(width: 12),
                      Text('Delete All', style: TextStyle(color: Colors.red)),
                    ],
                  ),
                ),
              ],
            ),
          IconButton(
            icon: const Icon(Icons.school),
            tooltip: 'Study Grammar',
            onPressed: _grammars.isEmpty
                ? null
                : () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => GrammarStudyPage(grammars: _grammars),
                      ),
                    ).then((_) => _loadGrammars());
                  },
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(100),
          child: Padding(
            padding: const EdgeInsets.all(8.0),
            child: Column(
              children: [
                TextField(
                  decoration: const InputDecoration(
                    hintText: 'Tìm grammar...',
                    prefixIcon: Icon(Icons.search),
                    filled: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.all(Radius.circular(12)),
                    ),
                    isDense: true,
                  ),
                  onChanged: (v) => setState(() => _searchQuery = v),
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: ['N5', 'N4', 'N3', 'N2', 'N1'].map((lvl) {
                      final sel = _selectedLevel == lvl;
                      return Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: FilterChip(
                          label: Text(lvl),
                          selected: sel,
                          onSelected: (_) {
                            setState(() => _selectedLevel = sel ? null : lvl);
                          },
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _filtered.isEmpty
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.menu_book, size: 64, color: Colors.grey),
                      const SizedBox(height: 16),
                      Text(
                        _grammars.isEmpty
                            ? 'Chưa có grammar. Bấm Import Excel.'
                            : 'Không tìm thấy grammar phù hợp',
                        style: const TextStyle(color: Colors.grey),
                      ),
                    ],
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: _filtered.length,
                  itemBuilder: (context, i) {
                    final g = _filtered[i];
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        title: Text(
                          g.grammarPattern,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (g.meaningVi != null)
                              Text(g.meaningVi!,
                                  maxLines: 2, overflow: TextOverflow.ellipsis),
                            if (g.jlptLevel != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Chip(
                                  label: Text(g.jlptLevel!,
                                      style: const TextStyle(fontSize: 10)),
                                  backgroundColor: Colors.blue.shade100,
                                  visualDensity: VisualDensity.compact,
                                ),
                              ),
                          ],
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => GrammarDetailPage(grammar: g),
                            ),
                          );
                        },
                      ),
                    );
                  },
                ),
    );
  }
}
