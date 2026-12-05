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
  Set<String> _selectedStatuses = {'new', 'learning', 'reviewing', 'mastered'};
  Map<String, String> _progressCache = {}; // grammarId → studyStatus
  Set<String> _selectedTags = {}; // Tag đang chọn
  List<String> _allAvailableTags = []; // Tất cả tag có trong data

  @override
  void initState() {
    super.initState();
    _loadGrammars();
  }

  Future<void> _loadGrammars() async {
    setState(() => _loading = true);
    try {
      final localDb = LocalDatabase();
      final all = await localDb.getAllGrammar();
      final progressList = await localDb.getAllGrammarProgress();

      // Build progress cache
      final cache = <String, String>{};
      for (final p in progressList) {
        cache[p.grammarId] = p.studyStatus;
      }

      // ⭐ Build tag list từ tất cả grammar
      final tagSet = <String>{};
      for (final g in all) {
        for (final t in g.tagList) {
          if (t.isNotEmpty) tagSet.add(t.trim());
        }
      }
      final sortedTags = tagSet.toList()..sort();

      setState(() {
        _grammars = all;
        _progressCache = cache;
        _allAvailableTags = sortedTags;
        _loading = false;
      });
    } catch (e) {
      print('❌ Error: $e');
      setState(() => _loading = false);
    }
  }

  int get _activeFilterCount {
    int count = 0;
    if (_selectedLevel != null) count++;
    if (_selectedStatuses.length < 4) count++;
    if (_selectedTags.isNotEmpty) count += _selectedTags.length;
    return count;
  }

  List<Grammar> get _filtered {
    var list = _grammars;

    // Filter JLPT
    if (_selectedLevel != null) {
      list = list.where((g) => g.jlptLevel == _selectedLevel).toList();
    }

    // Filter Status
    if (_selectedStatuses.length < 4) {
      list = list.where((g) {
        final status = _progressCache[g.grammarId] ?? 'new';
        return _selectedStatuses.contains(status);
      }).toList();
    }

    // ⭐ Filter Tag (OR: card có BẤT KỲ tag nào trong _selectedTags)
    if (_selectedTags.isNotEmpty) {
      list = list.where((g) {
        final cardTags = g.tagList;
        return cardTags.any((t) => _selectedTags.contains(t.trim()));
      }).toList();
    }

    // Search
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

  Widget _summaryChip(String label, VoidCallback onDelete) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Chip(
        label: Text(label, style: const TextStyle(fontSize: 11)),
        onDeleted: onDelete,
        deleteIcon: const Icon(Icons.close, size: 14),
        visualDensity: VisualDensity.compact,
        padding: EdgeInsets.zero,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    );
  }

  void _showFilterDialog() {
    // Tạo bản sao tạm để user chọn, chỉ apply khi bấm Apply
    String? tempLevel = _selectedLevel;
    Set<String> tempStatuses = Set.from(_selectedStatuses);
    Set<String> tempTags = Set.from(_selectedTags);

    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return Dialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              child: Container(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(context).size.height * 0.85,
                  maxWidth: MediaQuery.of(context).size.width * 0.9,
                ),
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.filter_list,
                            color: Theme.of(context).primaryColor),
                        const SizedBox(width: 8),
                        const Text(
                          'Bộ lọc',
                          style: TextStyle(
                              fontSize: 20, fontWeight: FontWeight.bold),
                        ),
                        const Spacer(),
                        IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                    const Divider(),
                    Expanded(
                      child: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // ---- JLPT ----
                            const Text('📊 JLPT Level',
                                style: TextStyle(
                                    fontWeight: FontWeight.bold, fontSize: 14)),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 6,
                              children:
                                  ['N5', 'N4', 'N3', 'N2', 'N1'].map((lvl) {
                                final sel = tempLevel == lvl;
                                return FilterChip(
                                  label: Text(lvl),
                                  selected: sel,
                                  onSelected: (_) {
                                    setDialogState(() {
                                      tempLevel = sel ? null : lvl;
                                    });
                                  },
                                );
                              }).toList(),
                            ),
                            const SizedBox(height: 16),

                            // ---- STATUS ----
                            const Text('📖 Status',
                                style: TextStyle(
                                    fontWeight: FontWeight.bold, fontSize: 14)),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              children: [
                                // All chip
                                FilterChip(
                                  label: const Text('All'),
                                  selected: tempStatuses.length == 4,
                                  onSelected: (_) {
                                    setDialogState(() {
                                      if (tempStatuses.length == 4) {
                                        tempStatuses.clear();
                                      } else {
                                        tempStatuses = {
                                          'new',
                                          'learning',
                                          'reviewing',
                                          'mastered'
                                        };
                                      }
                                    });
                                  },
                                ),
                                ...['new', 'learning', 'reviewing', 'mastered']
                                    .map((status) {
                                  final sel = tempStatuses.contains(status);
                                  final labels = {
                                    'new': '🆕 New',
                                    'learning': '📖 Learning',
                                    'reviewing': '🔄 Reviewing',
                                    'mastered': '⭐ Mastered',
                                  };
                                  return FilterChip(
                                    label: Text(labels[status] ?? status),
                                    selected: sel,
                                    onSelected: (_) {
                                      setDialogState(() {
                                        if (sel) {
                                          tempStatuses.remove(status);
                                        } else {
                                          tempStatuses.add(status);
                                        }
                                      });
                                    },
                                  );
                                }),
                              ],
                            ),
                            const SizedBox(height: 16),

                            // ---- TAGS ----
                            if (_allAvailableTags.isNotEmpty) ...[
                              Row(
                                children: [
                                  const Text('🏷️ Tags',
                                      style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 14)),
                                  const Spacer(),
                                  if (tempTags.isNotEmpty)
                                    TextButton(
                                      onPressed: () {
                                        setDialogState(() => tempTags.clear());
                                      },
                                      style: TextButton.styleFrom(
                                        padding: EdgeInsets.zero,
                                        minimumSize: Size.zero,
                                        tapTargetSize:
                                            MaterialTapTargetSize.shrinkWrap,
                                      ),
                                      child: const Text('Clear',
                                          style: TextStyle(fontSize: 12)),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: _allAvailableTags.map((tag) {
                                  final sel = tempTags.contains(tag);
                                  return FilterChip(
                                    label: Text(tag,
                                        style: const TextStyle(fontSize: 12)),
                                    selected: sel,
                                    onSelected: (_) {
                                      setDialogState(() {
                                        if (sel) {
                                          tempTags.remove(tag);
                                        } else {
                                          tempTags.add(tag);
                                        }
                                      });
                                    },
                                  );
                                }).toList(),
                              ),
                            ] else
                              const Padding(
                                padding: EdgeInsets.symmetric(vertical: 8),
                                child: Text(
                                  'Chưa có tag nào trong dữ liệu',
                                  style: TextStyle(
                                      fontSize: 12, color: Colors.grey),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const Divider(),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: () {
                            setDialogState(() {
                              tempLevel = null;
                              tempStatuses = {
                                'new',
                                'learning',
                                'reviewing',
                                'mastered'
                              };
                              tempTags.clear();
                            });
                          },
                          child: const Text('Reset'),
                        ),
                        const SizedBox(width: 8),
                        TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('Cancel'),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          onPressed: () {
                            setState(() {
                              _selectedLevel = tempLevel;
                              _selectedStatuses = tempStatuses;
                              _selectedTags = tempTags;
                            });
                            Navigator.pop(ctx);
                          },
                          child: const Text('Apply'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Grammar'),
        backgroundColor: Theme.of(context).colorScheme.inversePrimary,
        actions: [
          // Filter icon với badge
          Stack(
            children: [
              IconButton(
                icon: const Icon(Icons.filter_list),
                tooltip: 'Bộ lọc',
                onPressed: _showFilterDialog,
              ),
              if (_activeFilterCount > 0)
                Positioned(
                  right: 6,
                  top: 6,
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: const BoxDecoration(
                      color: Colors.red,
                      shape: BoxShape.circle,
                    ),
                    constraints:
                        const BoxConstraints(minWidth: 18, minHeight: 18),
                    child: Text(
                      '$_activeFilterCount',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
            ],
          ),
          // Download
          _isDownloading
              ? const Padding(
                  padding: EdgeInsets.all(12),
                  child: SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              : IconButton(
                  icon: const Icon(Icons.cloud_download),
                  tooltip: 'Download from Server',
                  onPressed: _downloadFromSupabase,
                ),
          // Import
          IconButton(
            icon: const Icon(Icons.upload_file),
            tooltip: 'Import Excel',
            onPressed: _isDownloading ? null : _import,
          ),
          // Study
          IconButton(
            icon: const Icon(Icons.school),
            tooltip: 'Study Grammar',
            onPressed: _filtered.isEmpty
                ? null
                : () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => GrammarStudyPage(grammars: _filtered),
                      ),
                    ).then((_) => _loadGrammars());
                  },
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(90),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: Column(
              children: [
                TextField(
                  decoration: InputDecoration(
                    hintText: 'Tìm grammar...',
                    prefixIcon: const Icon(Icons.search),
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  onChanged: (v) => setState(() => _searchQuery = v),
                ),
                // Chip tóm tắt filter đang bật
                if (_activeFilterCount > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: SizedBox(
                      height: 26,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          if (_selectedLevel != null)
                            _summaryChip(
                              'JLPT: ${_selectedLevel!}',
                              () => setState(() => _selectedLevel = null),
                            ),
                          if (_selectedStatuses.length < 4)
                            _summaryChip(
                              'Status: ${_selectedStatuses.length}/4',
                              () => setState(() => _selectedStatuses = {
                                    'new',
                                    'learning',
                                    'reviewing',
                                    'mastered'
                                  }),
                            ),
                          if (_selectedTags.isNotEmpty)
                            _summaryChip(
                              'Tags: ${_selectedTags.length}',
                              () => setState(() => _selectedTags.clear()),
                            ),
                        ],
                      ),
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
                    final status = _progressCache[g.grammarId] ?? 'new';
                    final statusLabels = {
                      'new': '🆕',
                      'learning': '📖',
                      'reviewing': '🔄',
                      'mastered': '⭐',
                    };
                    final statusColors = {
                      'new': Colors.grey,
                      'learning': Colors.orange,
                      'reviewing': Colors.blue,
                      'mastered': Colors.green,
                    };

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
                        trailing: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            // Status chip
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: statusColors[status]?.withOpacity(0.15),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: statusColors[status] ?? Colors.grey,
                                  width: 1,
                                ),
                              ),
                              child: Text(
                                '${statusLabels[status]} ${status}',
                                style: TextStyle(
                                  fontSize: 9,
                                  color: statusColors[status],
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            const SizedBox(height: 4),
                            const Icon(Icons.chevron_right, size: 16),
                          ],
                        ),
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => GrammarDetailPage(grammar: g),
                            ),
                          ).then((_) =>
                              _loadGrammars()); // reload status sau khi học
                        },
                      ),
                    );
                  },
                ),
    );
  }
}
