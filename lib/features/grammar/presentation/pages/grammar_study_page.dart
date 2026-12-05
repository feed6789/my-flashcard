import 'dart:async';

import 'package:flashcard_app/config/supabase_config.dart';
import 'package:flashcard_app/core/database/local_database.dart';
import 'package:flashcard_app/core/providers/theme_provider.dart';
import 'package:flashcard_app/features/grammar/data/datasources/grammar_supabase_source.dart';
import 'package:flashcard_app/features/grammar/data/models/grammar_example_model.dart';
import 'package:flashcard_app/features/grammar/data/models/grammar_model.dart';
import 'package:flashcard_app/features/grammar/data/models/grammar_progress_model.dart';
import 'package:flip_card/flip_card.dart';
import 'package:flip_card/flip_card_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tts/flutter_tts.dart';

// ==================== STUDY PAGE ====================

class GrammarStudyPage extends ConsumerStatefulWidget {
  final List<Grammar> grammars;
  final int initialIndex;

  const GrammarStudyPage({
    super.key,
    required this.grammars,
    this.initialIndex = 0,
  });

  @override
  ConsumerState<GrammarStudyPage> createState() => _GrammarStudyPageState();
}

class _GrammarStudyPageState extends ConsumerState<GrammarStudyPage> {
  // Page controller
  late PageController _pageController;
  int _currentIndex = 0;
  bool _isDisposed = false;

  // Flip card controllers
  final Map<int, FlipCardController> _controllers = {};

  // Display cards
  List<Grammar> _displayCards = [];

  // Cache examples theo grammarId (tránh query lại nhiều lần)
  final Map<String, List<GrammarExample>> _examplesCache = {};

  // Shuffle
  bool _isShuffled = false;
  List<Grammar>? _shuffledCards;

  // Filter status
  final Map<String, bool> _statusFilters = {
    'new': true,
    'learning': true,
    'reviewing': true,
    'mastered': true,
  };

  final Map<String, String> _statusLabels = {
    'new': '🆕 New',
    'learning': '📖 Learning',
    'reviewing': '🔄 Reviewing',
    'mastered': '⭐ Mastered',
  };

  // Progress cache: grammarId -> studyStatus
  final Map<String, String> _progressCache = {};

  // TTS
  final FlutterTts _tts = FlutterTts();
  bool _isTtsPlaying = false;
  String _currentLanguage = 'ja';

  final Map<String, String> _languageCodes = {
    'ja': 'ja-JP',
    'en': 'en-US',
    'vi': 'vi-VN',
  };

  final Map<String, String> _languageLabels = {
    'ja': '🇯🇵 Japanese',
    'en': '🇬🇧 English',
    'vi': '🇻🇳 Vietnamese',
  };

  // ==================== INIT ====================

  @override
  void initState() {
    super.initState();

    _currentIndex = widget.initialIndex.clamp(0, widget.grammars.length - 1);
    _pageController = PageController(initialPage: _currentIndex);
    _displayCards = List<Grammar>.from(widget.grammars);

    for (int i = 0; i < _displayCards.length; i++) {
      _controllers[i] = FlipCardController();
    }

    _isDisposed = false;
    _initTts();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_isDisposed && mounted) {
        _loadProgressFromDb();
      }
    });
  }

  @override
  void dispose() {
    _pageController.dispose();
    _isDisposed = true;
    super.dispose();
  }

  Future<void> _initTts() async {
    try {
      await _tts.setLanguage('ja-JP');
      await _tts.setSpeechRate(0.5);
      await _tts.setPitch(1.0);
      await _tts.setVolume(1.0);
      _tts.setCompletionHandler(() {
        if (mounted) setState(() => _isTtsPlaying = false);
      });
      _tts.setErrorHandler((msg) {
        print('❌ TTS error: $msg');
        if (mounted) setState(() => _isTtsPlaying = false);
      });
      print('✅ Grammar TTS initialized');
    } catch (e) {
      print('❌ TTS init error: $e');
    }
  }

  /// Load progress từ DB vào cache
  Future<void> _loadProgressFromDb() async {
    try {
      final allProgress = await LocalDatabase().getAllGrammarProgress();
      final map = <String, String>{};
      for (final p in allProgress) {
        map[p.grammarId] = p.studyStatus;
      }
      if (!_isDisposed && mounted) {
        setState(() {
          _progressCache.clear();
          _progressCache.addAll(map);
        });
      }
    } catch (e) {
      print('❌ Error loading grammar progress: $e');
    }
  }

  /// Lấy examples cho 1 grammar (có cache)
  Future<List<GrammarExample>> _getExamples(String grammarId) async {
    if (_examplesCache.containsKey(grammarId)) {
      return _examplesCache[grammarId]!;
    }
    final examples = await LocalDatabase().getExamplesForGrammar(grammarId);
    _examplesCache[grammarId] = examples;
    return examples;
  }

  /// Lấy status của grammar (từ cache, fallback về 'new')
  String _getStatus(Grammar g) {
    return _progressCache[g.grammarId] ?? 'new';
  }

  // ==================== CURRENT CARDS ====================

  List<Grammar> get _currentCards {
    final hasAnySelected = _statusFilters.values.any((v) => v == true);

    List<Grammar> filtered;

    if (!hasAnySelected || _statusFilters.values.every((v) => v == true)) {
      if (!hasAnySelected) {
        _statusFilters.updateAll((key, value) => true);
      }
      filtered = List<Grammar>.from(_displayCards);
    } else {
      final selectedStatuses = _statusFilters.entries
          .where((entry) => entry.value == true)
          .map((entry) => entry.key)
          .toList();

      filtered = _displayCards
          .where((g) => selectedStatuses.contains(_getStatus(g)))
          .toList();
    }

    if (_isShuffled && _shuffledCards != null) {
      final filteredIds = filtered.map((g) => g.grammarId).toSet();
      return _shuffledCards!
          .where((g) => filteredIds.contains(g.grammarId))
          .toList();
    }

    return filtered;
  }

  // ==================== SHUFFLE ====================

  void _toggleShuffle(bool value) {
    setState(() {
      _isShuffled = value;
      _currentIndex = 0;

      if (value) {
        _shuffledCards = List<Grammar>.from(_displayCards)..shuffle();
      } else {
        _shuffledCards = null;
      }

      if (_pageController.hasClients) {
        _pageController.jumpToPage(0);
      }
    });
  }

  // ==================== UPDATE STATUS ====================

  Future<void> _updateStatus(Grammar g, String newStatus) async {
    try {
      print('🔄 Updating grammar ${g.grammarId} → $newStatus');

      final localDb = LocalDatabase();
      final existing = await localDb.getGrammarProgressById(g.grammarId);
      final now = DateTime.now().toUtc();

      final progress = GrammarProgress(
        id: existing?.id ?? '',
        userId: SupabaseConfig.currentUserId ?? '',
        grammarId: g.grammarId,
        studyStatus: newStatus,
        srsInterval: existing?.srsInterval ?? 0,
        srsEaseFactor: existing?.srsEaseFactor ?? 2.5,
        srsNextReview: existing?.srsNextReview,
        forceDowngradeAt: existing?.forceDowngradeAt,
        updatedAt: now,
        createdAt: existing?.createdAt ?? now,
      );

      await localDb.upsertGrammarProgress(progress);

      // Update cache
      if (mounted) {
        setState(() {
          _progressCache[g.grammarId] = newStatus;
        });
      }

      // Push to Supabase nếu login
      if (SupabaseConfig.isAuthenticated) {
        try {
          await GrammarSupabaseSource().upsertProgress(progress);
          print('☁️ Pushed grammar progress to Supabase');
        } catch (e) {
          print('⚠️ Push failed: $e');
        }
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('✅ Status: ${_statusLabels[newStatus]}'),
            backgroundColor: Colors.green,
            duration: const Duration(seconds: 1),
          ),
        );
      }
    } catch (e) {
      print('❌ Error updating status: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('❌ Failed to update status'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  // ==================== TTS ====================

  Future<void> _speak(String text, {String lang = 'ja'}) async {
    if (text.isEmpty) return;
    try {
      if (mounted) setState(() => _isTtsPlaying = true);
      final code = _languageCodes[lang] ?? 'ja-JP';
      await _tts.stop();
      await _tts.setLanguage(code);
      final result = await _tts.speak(text);
      print('🔊 TTS result: $result');
      if (result != 1 && mounted) setState(() => _isTtsPlaying = false);
    } catch (e) {
      print('❌ TTS error: $e');
      if (mounted) setState(() => _isTtsPlaying = false);
    }
  }

  Future<void> _stopTts() async {
    await _tts.stop();
    if (mounted) setState(() => _isTtsPlaying = false);
  }

  // ==================== BUILD ====================

  @override
  Widget build(BuildContext context) {
    final cards = _currentCards;
    final total = cards.length;

    if (total == 0) {
      return Scaffold(
        appBar: AppBar(title: const Text('Study Grammar')),
        body: const Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.menu_book, size: 64, color: Colors.grey),
              SizedBox(height: 16),
              Text('No grammar to study',
                  style: TextStyle(fontSize: 18, color: Colors.grey)),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      appBar: _buildAppBar(total),
      body: Column(
        children: [
          if (_isShuffled)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 6),
              color: Colors.orange.shade50,
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.shuffle, size: 14, color: Colors.orange),
                  SizedBox(width: 6),
                  Text('🔀 Shuffled',
                      style: TextStyle(fontSize: 12, color: Colors.orange)),
                ],
              ),
            ),
          Expanded(
            child: Stack(
              children: [
                PageView.builder(
                  controller: _pageController,
                  onPageChanged: (i) {
                    setState(() => _currentIndex = i);
                  },
                  itemCount: total,
                  itemBuilder: (context, index) {
                    final g = cards[index];
                    if (!_controllers.containsKey(index)) {
                      _controllers[index] = FlipCardController();
                    }
                    return Padding(
                      padding: const EdgeInsets.all(16),
                      child: FlipCard(
                        key: ValueKey('${g.grammarId}_${_getStatus(g)}_$index'),
                        controller: _controllers[index]!,
                        flipOnTouch: true,
                        direction: FlipDirection.HORIZONTAL,
                        front: _buildFront(g),
                        back: _buildBack(g),
                      ),
                    );
                  },
                ),
                // Prev
                Positioned(
                  left: 4,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: IconButton(
                      icon: const Icon(Icons.chevron_left, size: 36),
                      onPressed: _currentIndex > 0
                          ? () => _pageController.previousPage(
                                duration: const Duration(milliseconds: 300),
                                curve: Curves.easeInOut,
                              )
                          : null,
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.black.withOpacity(0.3),
                        foregroundColor: Colors.white,
                      ),
                    ),
                  ),
                ),
                // Next
                Positioned(
                  right: 4,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: IconButton(
                      icon: const Icon(Icons.chevron_right, size: 36),
                      onPressed: _currentIndex < total - 1
                          ? () => _pageController.nextPage(
                                duration: const Duration(milliseconds: 300),
                                curve: Curves.easeInOut,
                              )
                          : null,
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.black.withOpacity(0.3),
                        foregroundColor: Colors.white,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          _buildBottomControls(),
        ],
      ),
    );
  }

  PreferredSizeWidget _buildAppBar(int total) {
    return AppBar(
      title: const Text('Study Grammar'),
      backgroundColor: Theme.of(context).colorScheme.inversePrimary,
      actions: [
        // TTS language picker
        PopupMenuButton<String>(
          icon: Icon(
            _isTtsPlaying ? Icons.volume_up : Icons.volume_up_outlined,
            color: _isTtsPlaying ? Colors.green : null,
          ),
          tooltip: 'Pronounce',
          onSelected: (lang) {
            _currentLanguage = lang;
            final cards = _currentCards;
            if (cards.isNotEmpty && _currentIndex < cards.length) {
              final g = cards[_currentIndex];
              _speak(g.grammarPattern, lang: lang);
            }
          },
          itemBuilder: (_) => _languageLabels.entries
              .map((e) => PopupMenuItem(
                    value: e.key,
                    child: Text(e.value),
                  ))
              .toList(),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Center(
            child: Text(
              '${_currentIndex + 1}/$total',
              style: const TextStyle(fontSize: 16),
            ),
          ),
        ),
      ],
    );
  }

  // ==================== FRONT CARD ====================

  Widget _buildFront(Grammar g) {
    final themeColor = ref.watch(themeColorProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? Colors.white : Colors.black87;
    final subtitleColor = isDark ? Colors.grey[400]! : Colors.black54;
    final gradient = isDark
        ? [Colors.grey[900]!, Colors.grey[850]!]
        : [themeColor.withOpacity(0.05), themeColor.withOpacity(0.15)];

    final status = _getStatus(g);

    return _cardShell(
      gradient: gradient,
      isDark: isDark,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _badge('📖 Grammar', themeColor, isDark),
              _statusDropdown(g, status),
            ],
          ),
          const SizedBox(height: 24),
          // Grammar pattern
          Text(
            g.grammarPattern,
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.bold,
              color: textColor,
            ),
            textAlign: TextAlign.center,
          ),
          if (g.jlptLevel != null) ...[
            const SizedBox(height: 12),
            Chip(
              label: Text(g.jlptLevel!,
                  style: const TextStyle(fontSize: 11)),
              backgroundColor: Colors.blue.shade100,
              visualDensity: VisualDensity.compact,
            ),
          ],
          const SizedBox(height: 24),
          // Hint: tap to see meaning
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              color: isDark
                  ? Colors.white.withOpacity(0.08)
                  : Colors.white.withOpacity(0.7),
              borderRadius: BorderRadius.circular(24),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.touch_app,
                    size: 16,
                    color: isDark ? Colors.grey[400] : Colors.grey[600]),
                const SizedBox(width: 6),
                Text(
                  'Tap to see meaning',
                  style: TextStyle(
                    fontSize: 12,
                    color: isDark ? Colors.grey[400] : Colors.grey[600],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ==================== BACK CARD ====================

  Widget _buildBack(Grammar g) {
    final themeColor = ref.watch(themeColorProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? Colors.white : Colors.black87;
    final subtitleColor = isDark ? Colors.grey[400]! : Colors.black54;
    final gradient = isDark
        ? [Colors.grey[900]!, Colors.grey[850]!]
        : [themeColor.withOpacity(0.05), themeColor.withOpacity(0.15)];

    return _cardShell(
      gradient: gradient,
      isDark: isDark,
      child: FutureBuilder<List<GrammarExample>>(
        future: _getExamples(g.grammarId),
        builder: (context, snapshot) {
          final examples = snapshot.data ?? [];
          return SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _badge('📖 Back', themeColor, isDark),
                    _statusDropdown(g, _getStatus(g)),
                  ],
                ),
                const SizedBox(height: 16),

                // Pattern
                Text(
                  g.grammarPattern,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: textColor,
                  ),
                ),
                const SizedBox(height: 12),

                // Meanings
                if (g.meaningVi != null)
                  _fieldBlock('🇻🇳 Nghĩa', g.meaningVi!,
                      textColor: textColor, subtitleColor: subtitleColor),
                if (g.meaningEn != null)
                  _fieldBlock('🇬🇧 Meaning', g.meaningEn!,
                      textColor: textColor, subtitleColor: subtitleColor),
                if (g.connectionRules != null)
                  _fieldBlock('🔗 Cách nối', g.connectionRules!,
                      textColor: textColor, subtitleColor: subtitleColor),
                if (g.usageAndNuance != null)
                  _fieldBlock('💡 Cách dùng', g.usageAndNuance!,
                      textColor: textColor, subtitleColor: subtitleColor),
                if (g.applicationNotes != null)
                  _fieldBlock('📝 Ghi chú', g.applicationNotes!,
                      textColor: textColor, subtitleColor: subtitleColor),
                if (g.similarGrammar != null)
                  _fieldBlock('🔀 Tương tự', g.similarGrammar!,
                      textColor: textColor, subtitleColor: subtitleColor),

                // Tags
                if (g.tagList.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: g.tagList
                          .map((t) => Chip(
                                label: Text(t,
                                    style: const TextStyle(fontSize: 10)),
                                visualDensity: VisualDensity.compact,
                                padding: EdgeInsets.zero,
                              ))
                          .toList(),
                    ),
                  ),

                // Examples
                if (snapshot.connectionState == ConnectionState.waiting)
                  const Padding(
                    padding: EdgeInsets.all(12),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (examples.isNotEmpty) ...[
                  const Divider(height: 24),
                  Text('📚 Examples (${examples.length})',
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: textColor)),
                  const SizedBox(height: 8),
                  ...examples.map((ex) => _buildExampleBlock(
                      ex, textColor, subtitleColor, isDark)),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildExampleBlock(
      GrammarExample ex, Color textColor, Color subtitleColor, bool isDark) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: isDark ? Colors.grey.shade800 : Colors.grey.shade100,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  ex.jp,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: textColor,
                  ),
                ),
              ),
              if (ex.difficulty != null)
                Chip(
                  label: Text(ex.difficulty!,
                      style: const TextStyle(fontSize: 9)),
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                ),
            ],
          ),
          if (ex.reading != null)
            Text(ex.reading!,
                style: TextStyle(fontSize: 12, color: subtitleColor)),
          const SizedBox(height: 4),
          if (ex.vi != null)
            Text('🇻🇳 ${ex.vi!}',
                style: TextStyle(fontSize: 13, color: textColor)),
          if (ex.en != null)
            Text('🇬🇧 ${ex.en!}',
                style: TextStyle(fontSize: 13, color: textColor)),
          if (ex.note != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('📝 ${ex.note!}',
                  style: TextStyle(fontSize: 11, color: subtitleColor)),
            ),
        ],
      ),
    );
  }

  // ==================== SHELL / HELPERS ====================

  Widget _cardShell({
    required List<Color> gradient,
    required bool isDark,
    required Widget child,
  }) {
    return Card(
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: gradient,
          ),
          borderRadius: BorderRadius.circular(20),
          border: isDark
              ? Border.all(color: Colors.grey[800]!, width: 1)
              : null,
        ),
        child: child,
      ),
    );
  }

  Widget _badge(String text, Color themeColor, bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: isDark
            ? themeColor.withOpacity(0.3)
            : themeColor.withOpacity(0.15),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.bold,
          color: isDark ? Colors.white : themeColor,
        ),
      ),
    );
  }

  Widget _statusDropdown(Grammar g, String currentStatus) {
    final colors = {
      'new': Colors.grey,
      'learning': Colors.orange,
      'reviewing': Colors.blue,
      'mastered': Colors.green,
    };
    final icons = {
      'new': Icons.fiber_new,
      'learning': Icons.school,
      'reviewing': Icons.autorenew,
      'mastered': Icons.star,
    };
    final statusList = ['new', 'learning', 'reviewing', 'mastered'];

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(
        color: colors[currentStatus]?.withOpacity(0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: colors[currentStatus] ?? Colors.grey),
      ),
      child: DropdownButton<String>(
        value: currentStatus,
        underline: const SizedBox(),
        icon: Icon(icons[currentStatus],
            size: 14, color: colors[currentStatus]),
        style: TextStyle(fontSize: 11, color: colors[currentStatus]),
        items: statusList
            .map((s) => DropdownMenuItem(
                  value: s,
                  child: Text(_statusLabels[s] ?? s,
                      style: const TextStyle(fontSize: 11)),
                ))
            .toList(),
        onChanged: (newStatus) {
          if (newStatus != null && newStatus != currentStatus) {
            _updateStatus(g, newStatus);
          }
        },
      ),
    );
  }

  Widget _fieldBlock(String label, String content,
      {required Color textColor, required Color subtitleColor}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: subtitleColor)),
          const SizedBox(height: 2),
          Text(content,
              style: TextStyle(fontSize: 13, color: textColor)),
        ],
      ),
    );
  }

  // ==================== BOTTOM CONTROLS ====================

  Widget _buildBottomControls() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isMobile = MediaQuery.of(context).size.width < 600;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1A1A2E) : Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.08),
            blurRadius: 8,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildStatusFilters(isDark, isMobile),
          const SizedBox(height: 6),
          _buildShuffleToggle(isDark, isMobile),
        ],
      ),
    );
  }

  Widget _buildStatusFilters(bool isDark, bool isMobile) {
    final selectedCount = _statusFilters.values.where((v) => v == true).length;
    final isAllSelected = _statusFilters.values.every((v) => v == true);

    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('📚 Filter',
                style: TextStyle(
                    fontSize: isMobile ? 11 : 13,
                    fontWeight: FontWeight.w600,
                    color: isDark ? Colors.white70 : Colors.black54)),
            Text('${_currentCards.length} grammar',
                style: TextStyle(
                    fontSize: isMobile ? 10 : 12,
                    color: isDark ? Colors.white54 : Colors.grey)),
          ],
        ),
        const SizedBox(height: 4),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _chip('All', isAllSelected, Colors.purple, () {
                setState(() {
                  final allSel = _statusFilters.values.every((v) => v);
                  _statusFilters.updateAll((k, v) => !allSel);
                  _currentIndex = 0;
                  if (_pageController.hasClients) {
                    _pageController.jumpToPage(0);
                  }
                });
              }),
              const SizedBox(width: 6),
              ..._statusFilters.keys.map((s) => Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: _chip(
                      _statusLabels[s] ?? s,
                      _statusFilters[s] ?? false,
                      _statusColor(s),
                      () {
                        setState(() {
                          _statusFilters[s] = !(_statusFilters[s] ?? false);
                          _currentIndex = 0;
                          if (_pageController.hasClients) {
                            _pageController.jumpToPage(0);
                          }
                        });
                      },
                    ),
                  )),
            ],
          ),
        ),
      ],
    );
  }

  Widget _chip(String label, bool selected, Color color, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: selected
              ? color.withOpacity(0.15)
              : Colors.grey.withOpacity(0.15),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? color : Colors.grey.shade300,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(selected ? Icons.check_circle : Icons.circle_outlined,
                size: 12, color: selected ? color : Colors.grey),
            const SizedBox(width: 4),
            Text(label,
                style: TextStyle(
                    fontSize: 11,
                    fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                    color: selected ? color : Colors.grey)),
          ],
        ),
      ),
    );
  }

  Color _statusColor(String status) {
    switch (status) {
      case 'new':
        return Colors.grey;
      case 'learning':
        return Colors.orange;
      case 'reviewing':
        return Colors.blue;
      case 'mastered':
        return Colors.green;
      default:
        return Colors.grey;
    }
  }

  Widget _buildShuffleToggle(bool isDark, bool isMobile) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(Icons.shuffle,
            size: 16, color: _isShuffled ? Colors.orange : Colors.grey),
        const SizedBox(width: 6),
        Switch(
          value: _isShuffled,
          onChanged: _toggleShuffle,
          activeTrackColor: Colors.orange,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        const SizedBox(width: 6),
        Text(_isShuffled ? 'Shuffle ON' : 'Shuffle OFF',
            style: TextStyle(
                fontSize: isMobile ? 11 : 12,
                fontWeight: _isShuffled ? FontWeight.bold : FontWeight.normal,
                color: _isShuffled ? Colors.orange : Colors.grey)),
      ],
    );
  }
}