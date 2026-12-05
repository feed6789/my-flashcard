// lib/features/study/presentation/pages/study_page.dart

import 'dart:async';

import 'package:flashcard_app/core/providers/auth_provider.dart';
import 'package:flashcard_app/core/providers/theme_provider.dart';
import 'package:flashcard_app/features/flashcard/data/datasources/supabase_source.dart';
import 'package:flashcard_app/features/flashcard/data/models/user_progress_model.dart';
import 'package:flip_card/flip_card_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flip_card/flip_card.dart';
import 'package:flashcard_app/features/flashcard/data/models/flashcard_model.dart';
import 'package:flashcard_app/core/database/local_database.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:audioplayers/audioplayers.dart';

// ==================== PROVIDERS ====================

final studySettingsProvider = StateProvider<Map<String, dynamic>>((ref) => {
      'frontFields': ['vietnamese', 'english'],
      'backFields': [
        'vietnamese',
        'english',
        'jpKanji',
        'jpReading',
        'jpDetailType',
        'jpLevel',
        'enLevel',
        'cnCharacter',
        'cnPinyin',
        'cnLevel',
        'exampleSentence',
        'contextNote'
      ],
    });

final fontSizeProvider = StateProvider<Map<String, double>>((ref) => {
      'vietnamese': 28.0,
      'english': 20.0,
      'jpKanji': 24.0,
      'jpReading': 16.0,
      'jpDetailType': 16.0,
      'jpLevel': 16.0,
      'enLevel': 16.0,
      'hanViet': 20.0,
      'cnCharacter': 24.0,
      'cnPinyin': 16.0,
      'cnLevel': 16.0,
      'exampleSentence': 16.0,
      'contextNote': 16.0,
    });

final textAlignmentProvider =
    StateProvider<TextAlign>((ref) => TextAlign.center);

// Auto-flip providers
final autoFlipEnabledProvider = StateProvider<bool>((ref) => false);
final autoFlipFrontDurationProvider =
    StateProvider<double>((ref) => 3.0); // Thời gian mặt trước
final autoFlipBackDurationProvider =
    StateProvider<double>((ref) => 2.0); // Thời gian mặt sau

// TTS providers
final ttsEnabledProvider = StateProvider<bool>((ref) => true);
final ttsAutoPlayProvider = StateProvider<bool>((ref) => false);
final ttsLanguageProvider = StateProvider<String>((ref) => 'ja');

// SRS providers
final srsEnabledProvider = StateProvider<bool>((ref) => false);
final reviewQueueProvider = StateProvider<List<Flashcard>>((ref) => []);

// Status indicators
final isAutoFlippingProvider = StateProvider<bool>((ref) => false);
final isTtsPlayingProvider = StateProvider<bool>((ref) => false);

final autoFlipProvider = StateProvider<Map<String, dynamic>>((ref) => {
      'enabled': false,
      'duration': 3.0,
    });

final ttsProvider = StateProvider<Map<String, dynamic>>((ref) => {
      'enabled': true,
      'autoPlay': false,
      'language': 'ja',
    });

final srsSettingsProvider = StateProvider<Map<String, dynamic>>((ref) => {
      'enabled': false,
      'showReviewQueue': true,
    });

// ==================== AUTO-FLIP PROVIDER ====================

final autoFlipTimerProvider = StateProvider<Timer?>((ref) => null);

// ==================== STUDY PAGE ====================

class StudyPage extends ConsumerStatefulWidget {
  final List<Flashcard> flashcards;
  final int initialIndex;

  const StudyPage({
    super.key,
    required this.flashcards,
    this.initialIndex = 0,
  });

  @override
  ConsumerState<StudyPage> createState() => _StudyPageState();
}

class _StudyPageState extends ConsumerState<StudyPage> {
  // Page Controller
  late PageController _pageController;
  int _currentIndex = 0;
  bool _isInitialized = false;
  bool _isDisposed = false;

  // Flip Card Controllers
  final Map<int, FlipCardController> _controllers = {};

  // Danh sách hiển thị (được lọc từ widget.flashcards)
  List<Flashcard> _displayCards = [];

  // Shuffle
  // Shuffle
  bool _isShuffled = false;
  List<Flashcard>? _shuffledCards; // ⭐ THÊM: lưu list đã xáo

  // Filter status
  final Map<String, bool> _statusFilters = {
    'new': true,
    'learning': true,
    'reviewing': true,
    'mastered': true,
  };

  // Status labels
  final Map<String, String> _statusLabels = {
    'new': '🆕 New',
    'learning': '📖 Learning',
    'reviewing': '🔄 Reviewing',
    'mastered': '⭐ Mastered',
  };

  // Auto-flip
  Timer? _autoFlipTimer;
  bool _isAutoFlipping = false;
  double _autoFlipFrontDuration = 3.0;
  double _autoFlipBackDuration = 2.0;
  // TTS
  final FlutterTts _flutterTts = FlutterTts();
  final AudioPlayer _audioPlayer = AudioPlayer();
  bool _isTtsPlaying = false;
  String _currentLanguage = 'ja';
  // Shuffle

  // Language codes
  final Map<String, String> _languageCodes = {
    'ja': 'ja-JP',
    'en': 'en-US',
    'vi': 'vi-VN',
    'zh': 'zh-CN',
  };

  final Map<String, String> _languageLabels = {
    'ja': '🇯🇵 Japanese',
    'en': '🇬🇧 English',
    'vi': '🇻🇳 Vietnamese',
    'zh': '🇨🇳 Chinese',
  };

  // ==================== INIT ====================

  @override
  void initState() {
    super.initState();

    _currentIndex = widget.initialIndex.clamp(0, widget.flashcards.length - 1);
    _pageController = PageController(initialPage: _currentIndex);
    _displayCards = List<Flashcard>.from(widget.flashcards);

    for (int i = 0; i < _displayCards.length; i++) {
      _controllers[i] = FlipCardController();
    }

    _isDisposed = false;

    _initTts();

    // Load settings
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_isDisposed && mounted) {
        _loadAllStudySettings();
        _loadDataFromDatabase();
      }
    });
  }

  @override
  void dispose() {
    _autoFlipTimer?.cancel();
    _autoFlipTimer = null;
    _pageController.dispose();
    _isDisposed = true;
    // KHÔNG gọi _saveAllStudySettings() ở đây
    super.dispose();
  }

  // ==================== TTS INIT ====================

  Future<void> _initTts() async {
    try {
      // ⭐ KIỂM TRA voice có sẵn không (đặc biệt trên Web)
      final voices = await _flutterTts.getVoices;
      print('🔊 Available voices: ${voices is List ? voices.length : 0}');

      bool hasJapanese = false;
      bool hasEnglish = false;

      if (voices is List) {
        for (final v in voices) {
          if (v is Map) {
            final locale = v['locale']?.toString() ?? '';
            if (locale.startsWith('ja')) hasJapanese = true;
            if (locale.startsWith('en')) hasEnglish = true;
          }
        }
      }

      // Chọn ngôn ngữ phù hợp
      final lang = _languageCodes['ja'] ?? 'ja-JP';
      if (hasJapanese) {
        await _flutterTts.setLanguage(lang);
        print('✅ TTS set to Japanese: $lang');
      } else if (hasEnglish) {
        await _flutterTts.setLanguage('en-US');
        print('⚠️ No Japanese voice, fallback to English');
      } else {
        print('⚠️ No matching voice available, TTS may not work');
      }

      await _flutterTts.setSpeechRate(0.5);
      await _flutterTts.setPitch(1.0);
      await _flutterTts.setVolume(1.0);

      // ⭐ Gán callback để biết TTS phát xong
      _flutterTts.setCompletionHandler(() {
        print('🔊 TTS completed');
        if (mounted) {
          setState(() => _isTtsPlaying = false);
        }
      });

      _flutterTts.setErrorHandler((msg) {
        print('❌ TTS error: $msg');
        if (mounted) {
          setState(() => _isTtsPlaying = false);
        }
      });

      // Audio player
      await _audioPlayer.setReleaseMode(ReleaseMode.stop);

      print('✅ TTS initialized successfully');
    } catch (e) {
      print('❌ Error initializing TTS: $e');
    }
  }

  Future<void> _loadDataFromDatabase() async {
    if (_isDisposed || !mounted) return;

    try {
      final localDb = LocalDatabase();
      final allCards = await localDb.getAllFlashcards();

      final filteredIds = widget.flashcards.map((c) => c.id).toSet();
      final filteredCards =
          allCards.where((c) => filteredIds.contains(c.id)).toList();

      final orderMap = <String, int>{};
      for (int i = 0; i < widget.flashcards.length; i++) {
        orderMap[widget.flashcards[i].id] = i;
      }
      filteredCards
          .sort((a, b) => (orderMap[a.id] ?? 0).compareTo(orderMap[b.id] ?? 0));

      if (!_isDisposed && mounted) {
        setState(() {
          _displayCards = List<Flashcard>.from(filteredCards);
          _isShuffled = false;
          _shuffledCards = null;
          _currentIndex = 0;
        });
      }

      _controllers.clear();
      for (int i = 0; i < _displayCards.length; i++) {
        _controllers[i] = FlipCardController();
      }

      if (_pageController.hasClients) {
        _pageController.jumpToPage(0);
      }

      print('✅ Loaded ${_displayCards.length} cards from database');
    } catch (e) {
      print('❌ Error loading data: $e');
      if (!_isDisposed && mounted) {
        setState(() {
          _displayCards = List<Flashcard>.from(widget.flashcards);
        });
      }
    }
  }

  // ==================== GET CURRENT CARDS ====================

  List<Flashcard> get _currentCards {
    // Lọc theo status trước
    final hasAnySelected = _statusFilters.values.any((v) => v == true);

    List<Flashcard> filtered;

    if (!hasAnySelected || _statusFilters.values.every((v) => v == true)) {
      // Hiển thị tất cả
      if (!hasAnySelected) {
        _statusFilters.updateAll((key, value) => true);
      }
      filtered = List<Flashcard>.from(_displayCards);
    } else {
      // Lọc theo status được chọn
      final selectedStatuses = _statusFilters.entries
          .where((entry) => entry.value == true)
          .map((entry) => entry.key)
          .toList();

      filtered = _displayCards
          .where((card) =>
              card.studyStatus != null &&
              selectedStatuses.contains(card.studyStatus))
          .toList();
    }

    // Nếu đang bật shuffle → trả về list đã xáo (đã lưu), KHÔNG shuffle lại
    if (_isShuffled && _shuffledCards != null) {
      // Đảm bảo list shuffled chỉ chứa các card còn trong filtered
      final filteredIds = filtered.map((c) => c.id).toSet();
      return _shuffledCards!.where((c) => filteredIds.contains(c.id)).toList();
    }

    return filtered;
  }

  // ==================== SHUFFLE ====================

  void _toggleShuffle(bool value) {
    setState(() {
      _isShuffled = value;
      _currentIndex = 0;

      if (value) {
        // ⭐ Bật shuffle: xáo 1 lần duy nhất, lưu vào _shuffledCards
        _shuffledCards = List<Flashcard>.from(_displayCards)..shuffle();
      } else {
        // ⭐ Tắt shuffle: xóa list đã xáo, quay về thứ tự gốc
        _shuffledCards = null;
      }

      if (_pageController.hasClients) {
        _pageController.jumpToPage(0);
      }
    });
  }

  // ==================== UPDATE STUDY STATUS ====================

  Future<void> _updateStudyStatus(String cardId, String newStatus) async {
    try {
      print('🔄 Updating status for card $cardId to $newStatus');

      final localDb = LocalDatabase();

      // 1. Lấy tất cả cards từ database
      final allCards = await localDb.getAllFlashcards();
      final cardIndex = allCards.indexWhere((c) => c.id == cardId);

      if (cardIndex == -1) {
        print('❌ Card not found in database');
        return;
      }

      // 2. Cập nhật database
      final updatedCard = allCards[cardIndex].copyWith(studyStatus: newStatus);
      await localDb.updateFlashcard(updatedCard);
      print('✅ Database updated: ${updatedCard.vietnamese} -> $newStatus');

      // 3. Cập nhật user_progress
      final existingProgress =
          await localDb.getUserProgressByFlashcardId(cardId);

      if (existingProgress == null) {
        final newProgress = UserProgress(
          id: '',
          userId: ref.read(authNotifierProvider).user?.id ?? '',
          flashcardId: int.tryParse(cardId) ?? 0,
          studyStatus: newStatus,
          srsInterval: 0,
          srsEaseFactor: 2.5,
          srsNextReview: null,
        );
        await localDb.insertUserProgress(newProgress);
        print('✅ Created new progress for card $cardId');
      } else {
        // Cập nhật progress
        final updatedProgress = existingProgress.copyWith(
          studyStatus: newStatus,
          updatedAt: DateTime.now(),
        );
        await localDb.updateUserProgress(updatedProgress);
        print('✅ Updated progress for card $cardId');
      }

      // 4. Cập nhật danh sách hiển thị
      final displayIndex = _displayCards.indexWhere((c) => c.id == cardId);
      if (displayIndex != -1) {
        setState(() {
          _displayCards[displayIndex] = updatedCard;
        });
        print('✅ Updated display list at index $displayIndex');
      }

      // 5. Thông báo
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
                '✅ Status updated to ${_statusLabels[newStatus] ?? newStatus}'),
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

  // ==================== BUILD ====================

  @override
  Widget build(BuildContext context) {
    final flashcards = _currentCards;
    final totalCards = flashcards.length;

    if (totalCards == 0) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Study'),
          backgroundColor: Theme.of(context).colorScheme.inversePrimary,
        ),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.school, size: 64, color: Colors.grey),
              const SizedBox(height: 16),
              const Text(
                'No flashcards to study',
                style: TextStyle(fontSize: 18, color: Colors.grey),
              ),
              const SizedBox(height: 8),
              const Text(
                'Please apply filters on the main page',
                style: TextStyle(fontSize: 14, color: Colors.grey),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      appBar: _buildAppBar(totalCards),
      body: Column(
        children: [
          // Shuffle status
          if (_isShuffled)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              color: Colors.orange.shade50,
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.shuffle, size: 16, color: Colors.orange),
                  SizedBox(width: 8),
                  Text(
                    '🔀 Shuffled mode',
                    style: TextStyle(fontSize: 14, color: Colors.orange),
                  ),
                ],
              ),
            ),
          if (_isAutoFlipping)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              color: Colors.green.shade50,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.play_circle, size: 16, color: Colors.green),
                  const SizedBox(width: 8),
                  Text(
                    '⏱️ Auto-flip: front ${_autoFlipFrontDuration.toStringAsFixed(1)}s | back ${_autoFlipBackDuration.toStringAsFixed(1)}s',
                    style: const TextStyle(fontSize: 14, color: Colors.green),
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: _stopAutoFlip,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.red.shade100,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Text(
                        'Stop',
                        style: TextStyle(fontSize: 12, color: Colors.red),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          // Filter info
          if (widget.flashcards.length > 0 &&
              _displayCards.length < widget.flashcards.length)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              color: Colors.blue.shade50,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.filter_alt, size: 16, color: Colors.blue),
                  const SizedBox(width: 8),
                  Text(
                    'Showing ${_displayCards.length} of ${widget.flashcards.length} cards',
                    style: const TextStyle(fontSize: 14, color: Colors.blue),
                  ),
                ],
              ),
            ),
          Expanded(
            child: Stack(
              children: [
                PageView.builder(
                  controller: _pageController,
                  onPageChanged: (index) {
                    setState(() {
                      _currentIndex = index;
                    });

                    // Auto-play TTS khi chuyển trang
                    final ttsEnabled = ref.read(ttsEnabledProvider);
                    final ttsAutoPlay = ref.read(ttsAutoPlayProvider);
                    final ttsLanguage = ref.read(ttsLanguageProvider);

                    if (ttsEnabled && ttsAutoPlay && _currentCards.isNotEmpty) {
                      // Chờ một chút để card load xong
                      Future.delayed(const Duration(milliseconds: 500), () {
                        if (mounted && _currentCards.isNotEmpty) {
                          _speakCard(_currentCards[_currentIndex], ttsLanguage);
                        }
                      });
                    }

                    // Reset auto-flip timer
                    if (_isAutoFlipping) {
                      _startAutoFlip();
                    }
                  },
                  itemCount: totalCards,
                  itemBuilder: (context, index) {
                    final card = flashcards[index];

                    if (!_controllers.containsKey(index)) {
                      _controllers[index] = FlipCardController();
                    }

                    return Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: FlipCard(
                        key: ValueKey('${card.id}_${card.studyStatus}_$index'),
                        controller: _controllers[index]!,
                        flipOnTouch: true,
                        direction: FlipDirection.HORIZONTAL,
                        front: _buildFrontCard(card),
                        back: _buildBackCard(card),
                      ),
                    );
                  },
                ),
                // Previous button - bên trái
                Positioned(
                  left: 8,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: IconButton(
                      icon: const Icon(Icons.chevron_left, size: 40),
                      onPressed: _currentIndex > 0
                          ? () {
                              _pageController.previousPage(
                                duration: const Duration(milliseconds: 300),
                                curve: Curves.easeInOut,
                              );
                            }
                          : null,
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.black.withOpacity(0.3),
                        foregroundColor: Colors.white,
                      ),
                    ),
                  ),
                ),
                // Next button - bên phải
                Positioned(
                  right: 8,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: IconButton(
                      icon: const Icon(Icons.chevron_right, size: 40),
                      onPressed: _currentIndex < totalCards - 1
                          ? () {
                              _pageController.nextPage(
                                duration: const Duration(milliseconds: 300),
                                curve: Curves.easeInOut,
                              );
                            }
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

  // ==================== APP BAR ====================

  PreferredSizeWidget _buildAppBar(int totalCards) {
    final isAutoFlipping = ref.watch(isAutoFlippingProvider);
    final isTtsEnabled = ref.watch(ttsEnabledProvider);

    return AppBar(
      title: const Text('Study'),
      backgroundColor: Theme.of(context).colorScheme.inversePrimary,
      actions: [
        // Auto-flip toggle
        IconButton(
          icon: Stack(
            alignment: Alignment.center,
            children: [
              Icon(
                isAutoFlipping ? Icons.play_circle : Icons.play_circle_outline,
                color: isAutoFlipping ? Colors.green : Colors.grey,
              ),
              if (isAutoFlipping)
                Positioned(
                  top: 0,
                  right: 0,
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                      color: Colors.green,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
            ],
          ),
          onPressed: () {
            final current = ref.read(autoFlipEnabledProvider);
            _toggleAutoFlip(!current);
          },
          tooltip: 'Toggle Auto-flip',
        ),
        // Settings button
        IconButton(
          icon: const Icon(Icons.settings),
          onPressed: () => _showAllSettingsDialog(context),
          tooltip: 'Settings',
        ),
        // Progress
        Padding(
          padding: const EdgeInsets.all(16.0),
          child: Center(
            child: Text(
              '${_currentIndex + 1}/$totalCards',
              style: const TextStyle(fontSize: 16),
            ),
          ),
        ),
      ],
    );
  }

  void _showAllSettingsDialog(BuildContext context) {
    // ĐỌC TẤT CẢ GIÁ TRỊ MỘT LẦN DUY NHẤT Ở BÊN NGOÀI
    final initialFrontFields = List<String>.from(
        (ref.read(studySettingsProvider)['frontFields'] as List?) ??
            ['vietnamese', 'english']);
    final initialBackFields = List<String>.from(
        (ref.read(studySettingsProvider)['backFields'] as List?) ??
            [
              'vietnamese',
              'english',
              'jpKanji',
              'jpReading',
              'jpDetailType',
              'jpLevel',
              'enLevel',
              'cnCharacter',
              'cnPinyin',
              'cnLevel',
              'exampleSentence',
              'contextNote'
            ]);

    // Tạo state cho dialog - KHÔNG dùng ref.watch() bên trong
    Map<String, dynamic> dialogState = {
      'autoFlipEnabled': ref.read(autoFlipEnabledProvider),
      'autoFlipFrontDuration': ref.read(autoFlipFrontDurationProvider),
      'autoFlipBackDuration': ref.read(autoFlipBackDurationProvider),
      'ttsEnabled': ref.read(ttsEnabledProvider),
      'ttsAutoPlay': ref.read(ttsAutoPlayProvider),
      'ttsLanguage': ref.read(ttsLanguageProvider),
      'fontSizes': Map.from(ref.read(fontSizeProvider)),
      'alignment': ref.read(textAlignmentProvider),
      'frontFields': initialFrontFields,
      'backFields': initialBackFields,
    };

    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (context) {
        return Dialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: Container(
            width: MediaQuery.of(context).size.width * 0.9,
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.85,
            ),
            padding: const EdgeInsets.all(16),
            child: DefaultTabController(
              length: 4,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Header
                  Row(
                    children: [
                      Icon(Icons.settings,
                          color: Theme.of(context).primaryColor),
                      const SizedBox(width: 8),
                      const Text('Settings',
                          style: TextStyle(
                              fontSize: 20, fontWeight: FontWeight.bold)),
                      const Spacer(),
                      IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () {
                          // KHÔNG gọi _saveAllStudySettings() ở đây
                          Navigator.pop(context);
                        },
                      ),
                    ],
                  ),
                  const Divider(),
                  const TabBar(
                    tabs: [
                      Tab(text: 'Auto-Flip'),
                      Tab(text: 'TTS'),
                      Tab(text: 'Font Size'),
                      Tab(text: 'Customize'),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Expanded(
                    child: TabBarView(
                      children: [
                        _buildAutoFlipTab(context, dialogState),
                        _buildTtsTab(context, dialogState),
                        _buildFontSizeTab(context, dialogState),
                        _buildCustomizeTab(context, dialogState),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  // ==================== SETTINGS TABS ====================
  // ==================== AUTO-FLIP TAB ====================

  Widget _buildAutoFlipTab(BuildContext context, Map<String, dynamic> state) {
    return StatefulBuilder(
      builder: (context, setState) {
        bool enabled = state['autoFlipEnabled'] ?? false;
        double frontDuration = state['autoFlipFrontDuration'] ?? 3.0;
        double backDuration = state['autoFlipBackDuration'] ?? 2.0;

        return SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                decoration: BoxDecoration(
                  color: enabled ? Colors.blue.shade50 : Colors.grey.shade50,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Icon(
                          enabled ? Icons.play_circle : Icons.pause_circle,
                          color: enabled ? Colors.blue : Colors.grey,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          enabled ? 'Auto-Flip: ON' : 'Auto-Flip: OFF',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: enabled ? Colors.blue : Colors.grey,
                          ),
                        ),
                      ],
                    ),
                    Switch(
                      value: enabled,
                      onChanged: (value) {
                        setState(() {
                          state['autoFlipEnabled'] = value;
                        });
                        // CHỈ GỌI KHI WIDGET CÒN MOUNTED
                        if (mounted) {
                          ref.read(autoFlipEnabledProvider.notifier).state =
                              value;
                          _toggleAutoFlip(value);
                        }
                      },
                      activeTrackColor: Colors.blue,
                      activeThumbColor: Colors.blue.shade700,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              if (enabled) ...[
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('⏱️ Front Side Duration:'),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.blue.shade50,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        '${frontDuration.toStringAsFixed(1)}s',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          color: Colors.blue,
                        ),
                      ),
                    ),
                  ],
                ),
                Slider(
                  value: frontDuration,
                  min: 1.0,
                  max: 15.0,
                  divisions: 28,
                  label: '${frontDuration.toStringAsFixed(1)}s',
                  onChanged: (value) {
                    setState(() {
                      state['autoFlipFrontDuration'] = value;
                    });
                    if (mounted) {
                      ref.read(autoFlipFrontDurationProvider.notifier).state =
                          value;
                      if (enabled) {
                        _startAutoFlip();
                      }
                    }
                  },
                  activeColor: Colors.blue,
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('⏱️ Back Side Duration:'),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.orange.shade50,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        '${backDuration.toStringAsFixed(1)}s',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          color: Colors.orange,
                        ),
                      ),
                    ),
                  ],
                ),
                Slider(
                  value: backDuration,
                  min: 0.5,
                  max: 10.0,
                  divisions: 19,
                  label: '${backDuration.toStringAsFixed(1)}s',
                  onChanged: (value) {
                    setState(() {
                      state['autoFlipBackDuration'] = value;
                    });
                    if (mounted) {
                      ref.read(autoFlipBackDurationProvider.notifier).state =
                          value;
                      if (enabled) {
                        _startAutoFlip();
                      }
                    }
                  },
                  activeColor: Colors.orange,
                ),
              ],
            ],
          ),
        );
      },
    );
  }

// ==================== TTS TAB ====================

  Widget _buildTtsTab(BuildContext context, Map<String, dynamic> state) {
    return StatefulBuilder(
      builder: (context, setState) {
        bool enabled = state['ttsEnabled'] ?? true;
        bool autoPlay = state['ttsAutoPlay'] ?? false;
        String language = state['ttsLanguage'] ?? 'ja';

        return SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Enable/Disable
              Container(
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                decoration: BoxDecoration(
                  color: enabled ? Colors.green.shade50 : Colors.grey.shade50,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Icon(
                          enabled ? Icons.volume_up : Icons.volume_off,
                          color: enabled ? Colors.green : Colors.grey,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          enabled ? 'TTS: ON' : 'TTS: OFF',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: enabled ? Colors.green : Colors.grey,
                          ),
                        ),
                      ],
                    ),
                    Switch(
                      value: enabled,
                      onChanged: (value) {
                        setState(() {
                          state['ttsEnabled'] = value;
                        });
                        if (mounted) {
                          ref.read(ttsEnabledProvider.notifier).state = value;
                          _saveAllStudySettings();
                        }
                      },
                      activeTrackColor: Colors.green,
                      activeThumbColor: Colors.green.shade700,
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 12),

              // Auto-play
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Auto-play on flip',
                    style: TextStyle(fontSize: 16),
                  ),
                  Switch(
                    value: autoPlay,
                    onChanged: enabled
                        ? (value) {
                            setState(() {
                              state['ttsAutoPlay'] = value;
                            });
                            if (mounted) {
                              ref.read(ttsAutoPlayProvider.notifier).state =
                                  value;
                              _saveAllStudySettings();
                            }
                          }
                        : null,
                    activeTrackColor: Colors.green,
                    activeThumbColor: Colors.green.shade700,
                  ),
                ],
              ),

              const SizedBox(height: 12),

              // Language selector
              DropdownButtonFormField<String>(
                value: language,
                decoration: const InputDecoration(
                  labelText: 'Language',
                  border: OutlineInputBorder(),
                ),
                items: _languageLabels.entries.map((entry) {
                  return DropdownMenuItem(
                    value: entry.key,
                    child: Text(entry.value),
                  );
                }).toList(),
                onChanged: (value) {
                  if (value == null) return;
                  setState(() {
                    state['ttsLanguage'] = value;
                  });
                  if (mounted) {
                    ref.read(ttsLanguageProvider.notifier).state = value;
                    if (_currentCards.isNotEmpty) {
                      _speakCard(_currentCards[_currentIndex], value);
                    }
                  }
                },
              ),
            ],
          ),
        );
      },
    );
  }

// ==================== FONT SIZE TAB ====================

  Widget _buildFontSizeTab(BuildContext context, Map<String, dynamic> state) {
    final List<Map<String, String>> fontOptions = [
      {'key': 'vietnamese', 'label': '🇻🇳 Vietnamese'},
      {'key': 'english', 'label': '🇬🇧 English'},
      {'key': 'jpKanji', 'label': '🇯🇵 Kanji'},
      {'key': 'jpReading', 'label': '🔊 Reading'},
      {'key': 'jpDetailType', 'label': '📝 Word Type'},
      {'key': 'jpLevel', 'label': '📊 JLPT Level'},
      {'key': 'enLevel', 'label': '📊 CEFR Level'},
      {'key': 'hanViet', 'label': '🇻🇳 Han-Viet'},
      {'key': 'cnCharacter', 'label': '🇨🇳 Chinese'},
      {'key': 'cnPinyin', 'label': '🔊 Pinyin'},
      {'key': 'cnLevel', 'label': '📊 HSK Level'},
      {'key': 'exampleSentence', 'label': '💬 Example'},
      {'key': 'contextNote', 'label': '📌 Note'},
    ];

    return StatefulBuilder(
      builder: (context, setState) {
        Map<String, double> fontSizes = Map.from(state['fontSizes'] ?? {});
        TextAlign alignment = state['alignment'] ?? TextAlign.center;

        return SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Text Alignment
              const Text(
                'Text Alignment:',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _buildAlignmentChip(
                    'Left',
                    TextAlign.left,
                    alignment,
                    () {
                      setState(() {
                        state['alignment'] = TextAlign.left;
                      });
                      if (mounted) {
                        ref.read(textAlignmentProvider.notifier).state =
                            TextAlign.left;
                        _saveTextAlignmentToPrefs(TextAlign.left);
                        _saveAllStudySettings();
                      }
                    },
                  ),
                  const SizedBox(width: 8),
                  _buildAlignmentChip(
                    'Center',
                    TextAlign.center,
                    alignment,
                    () {
                      setState(() {
                        state['alignment'] = TextAlign.center;
                      });
                      if (mounted) {
                        ref.read(textAlignmentProvider.notifier).state =
                            TextAlign.center;
                        _saveTextAlignmentToPrefs(TextAlign.center);
                        _saveAllStudySettings();
                      }
                    },
                  ),
                  const SizedBox(width: 8),
                  _buildAlignmentChip(
                    'Right',
                    TextAlign.right,
                    alignment,
                    () {
                      setState(() {
                        state['alignment'] = TextAlign.right;
                      });
                      if (mounted) {
                        ref.read(textAlignmentProvider.notifier).state =
                            TextAlign.right;
                        _saveTextAlignmentToPrefs(TextAlign.right);
                        _saveAllStudySettings();
                      }
                    },
                  ),
                ],
              ),

              const SizedBox(height: 16),
              const Divider(),

              // Font Sizes
              const Text(
                'Font Sizes:',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              ...fontOptions.map((option) {
                final key = option['key']!;
                final label = option['label']!;
                final size = fontSizes[key] ?? 16.0;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4.0),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 100,
                        child: Text(
                          label,
                          style: const TextStyle(fontSize: 13),
                        ),
                      ),
                      Expanded(
                        child: Slider(
                          value: size,
                          min: 10,
                          max: 40,
                          divisions: 30,
                          label: '${size.round()}px',
                          onChanged: (value) {
                            setState(() {
                              fontSizes[key] = value;
                              state['fontSizes'] = Map.from(fontSizes);
                            });
                            if (mounted) {
                              final newSizes =
                                  Map<String, double>.from(fontSizes);
                              ref.read(fontSizeProvider.notifier).state =
                                  newSizes;
                              _saveFontSizesToPrefs(newSizes);
                              _saveAllStudySettings();
                            }
                          },
                        ),
                      ),
                      SizedBox(
                        width: 40,
                        child: Text(
                          '${size.round()}px',
                          style: const TextStyle(fontSize: 12),
                          textAlign: TextAlign.right,
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),

              const SizedBox(height: 8),
              Center(
                child: TextButton(
                  onPressed: () {
                    final defaultSizes = <String, double>{
                      'vietnamese': 28.0,
                      'english': 20.0,
                      'jpKanji': 24.0,
                      'jpReading': 16.0,
                      'jpDetailType': 16.0,
                      'jpLevel': 16.0,
                      'enLevel': 16.0,
                      'hanViet': 20.0,
                      'cnCharacter': 24.0,
                      'cnPinyin': 16.0,
                      'cnLevel': 16.0,
                      'exampleSentence': 16.0,
                      'contextNote': 16.0,
                    };
                    setState(() {
                      state['fontSizes'] = Map.from(defaultSizes);
                      state['alignment'] = TextAlign.center;
                    });
                    if (mounted) {
                      ref.read(fontSizeProvider.notifier).state = defaultSizes;
                      ref.read(textAlignmentProvider.notifier).state =
                          TextAlign.center;
                      _saveFontSizesToPrefs(defaultSizes);
                      _saveTextAlignmentToPrefs(TextAlign.center);
                      _saveAllStudySettings();
                    }
                  },
                  child: const Text('Reset to Defaults'),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

// ==================== CUSTOMIZE TAB ====================

  Widget _buildCustomizeTab(BuildContext context, Map<String, dynamic> state) {
    final allFields = [
      'vietnamese',
      'english',
      'jpKanji',
      'jpReading',
      'jpType',
      'jpDetailType',
      'jpLevel',
      'enIpa',
      'enLevel',
      'hanViet',
      'cnCharacter',
      'cnPinyin',
      'cnLevel',
      'exampleSentence',
      'contextNote'
    ];

    final fieldLabels = {
      'vietnamese': '🇻🇳 Vietnamese',
      'english': '🇬🇧 English',
      'jpKanji': '🇯🇵 Kanji',
      'jpReading': '🔊 Reading',
      'jpType': '📝 JP Type',
      'jpDetailType': '📋 Word Type',
      'jpLevel': '📊 JLPT',
      'enIpa': '🔊 IPA',
      'enLevel': '📊 CEFR',
      'hanViet': '🇻🇳 Han-Viet',
      'cnCharacter': '🇨🇳 Chinese',
      'cnPinyin': '🔊 Pinyin',
      'cnLevel': '📊 HSK',
      'exampleSentence': '💬 Example',
      'contextNote': '📌 Note',
    };

    return StatefulBuilder(
      builder: (context, setState) {
        // Lấy từ state đã truyền vào, KHÔNG dùng ref.watch()
        List<String> frontFields =
            List.from(state['frontFields'] ?? ['vietnamese', 'english']);
        List<String> backFields = List.from(state['backFields'] ?? []);

        return SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Front Side
              const Text(
                '📖 Front Side',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: Colors.blue,
                ),
              ),
              const SizedBox(height: 8),

              ...frontFields.map((key) {
                return Container(
                  margin: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: Colors.blue.shade50,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                                color: Colors.blue.shade200, width: 1),
                          ),
                          child: Text(fieldLabels[key] ?? key,
                              style: const TextStyle(fontSize: 14)),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close,
                            size: 18, color: Colors.red),
                        onPressed: () {
                          setState(() {
                            frontFields.remove(key);
                            state['frontFields'] = List.from(frontFields);
                          });
                          if (mounted) {
                            final newSettings = {
                              'frontFields': List.from(frontFields),
                              'backFields': List.from(backFields),
                            };
                            ref.read(studySettingsProvider.notifier).state =
                                newSettings;
                            // ⭐ GỌI CẢ 2 HÀM LƯU
                            _saveSettingsToPrefs(newSettings);
                            _saveAllStudySettings();
                          }
                        },
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                      ),
                    ],
                  ),
                );
              }).toList(),

              // Dropdown thêm field
              if (frontFields.length < allFields.length)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  decoration: BoxDecoration(
                    border: Border.all(color: Colors.grey.shade300),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      hint: const Text('+ Add field to front'),
                      value: null,
                      isExpanded: true,
                      items: allFields
                          .where((field) => !frontFields.contains(field))
                          .map((field) {
                        return DropdownMenuItem(
                          value: field,
                          child: Text(fieldLabels[field] ?? field),
                        );
                      }).toList(),
                      onChanged: (value) {
                        if (value != null) {
                          setState(() {
                            frontFields.add(value);
                            state['frontFields'] = List.from(frontFields);
                          });
                          // ✅ THÊM KIỂM TRA MOUNTED
                          if (mounted) {
                            final newSettings = {
                              'frontFields': List.from(frontFields),
                              'backFields': List.from(backFields),
                            };
                            ref.read(studySettingsProvider.notifier).state =
                                newSettings;
                            _saveSettingsToPrefs(newSettings);
                          }
                        }
                      },
                    ),
                  ),
                ),

              const SizedBox(height: 16),
              const Divider(),

              // Back Side
              const Text(
                '📖 Back Side',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: Colors.green,
                ),
              ),
              const SizedBox(height: 8),

              ...backFields.map((key) {
                return Container(
                  margin: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: Colors.green.shade50,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                                color: Colors.green.shade200, width: 1),
                          ),
                          child: Text(fieldLabels[key] ?? key,
                              style: const TextStyle(fontSize: 14)),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close,
                            size: 18, color: Colors.red),
                        onPressed: () {
                          setState(() {
                            backFields.remove(key);
                            state['backFields'] = List.from(backFields);
                          });
                          if (mounted) {
                            final newSettings = {
                              'frontFields': List.from(frontFields),
                              'backFields': List.from(backFields),
                            };
                            ref.read(studySettingsProvider.notifier).state =
                                newSettings;
                            _saveSettingsToPrefs(newSettings);
                            _saveAllStudySettings();
                          }
                        },
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                      ),
                    ],
                  ),
                );
              }).toList(),

              if (backFields.length < allFields.length)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  decoration: BoxDecoration(
                    border: Border.all(color: Colors.grey.shade300),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      hint: const Text('+ Add field to back'),
                      value: null,
                      isExpanded: true,
                      items: allFields
                          .where((field) => !backFields.contains(field))
                          .map((field) {
                        return DropdownMenuItem(
                          value: field,
                          child: Text(fieldLabels[field] ?? field),
                        );
                      }).toList(),
                      onChanged: (value) {
                        if (value != null) {
                          setState(() {
                            backFields.add(value);
                            state['backFields'] = List.from(backFields);
                          });
                          if (mounted) {
                            final newSettings = {
                              'frontFields': List.from(frontFields),
                              'backFields': List.from(backFields),
                            };
                            ref.read(studySettingsProvider.notifier).state =
                                newSettings;
                            _saveSettingsToPrefs(newSettings);
                          }
                        }
                      },
                    ),
                  ),
                ),

              const SizedBox(height: 16),

              if (frontFields.isEmpty || backFields.isEmpty)
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.orange.shade50,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.orange.shade200),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.warning, color: Colors.orange.shade700),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          frontFields.isEmpty
                              ? '⚠️ Front side has no fields!'
                              : '⚠️ Back side has no fields!',
                          style: TextStyle(
                              fontSize: 12, color: Colors.orange.shade700),
                        ),
                      ),
                    ],
                  ),
                ),

              const SizedBox(height: 8),

              Center(
                child: TextButton(
                  onPressed: () {
                    final defaultFront = ['vietnamese', 'english'];
                    final defaultBack = [
                      'vietnamese',
                      'english',
                      'jpKanji',
                      'jpReading',
                      'jpDetailType',
                      'jpLevel',
                      'enLevel',
                      'cnCharacter',
                      'cnPinyin',
                      'cnLevel',
                      'exampleSentence',
                      'contextNote'
                    ];
                    setState(() {
                      state['frontFields'] = List.from(defaultFront);
                      state['backFields'] = List.from(defaultBack);
                    });
                    if (mounted) {
                      final newSettings = {
                        'frontFields': defaultFront,
                        'backFields': defaultBack,
                      };
                      ref.read(studySettingsProvider.notifier).state =
                          newSettings;
                      _saveSettingsToPrefs(newSettings);
                    }
                  },
                  child: const Text('Reset to Defaults'),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // ==================== BOTTOM CONTROLS ====================

  Widget _buildBottomControls() {
    final isSrsEnabled = ref.watch(srsEnabledProvider);
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    final reviewCards = ref.watch(reviewQueueProvider);
    final screenWidth = MediaQuery.of(context).size.width;
    final isMobile = screenWidth < 600;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: isDarkMode ? const Color(0xFF1A1A2E) : Colors.white,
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
          // SRS Toggle + Review Queue
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              // SRS Toggle
              Row(
                children: [
                  Icon(
                    Icons.psychology,
                    size: isMobile ? 18 : 20,
                    color: isSrsEnabled ? Colors.purple : Colors.grey,
                  ),
                  const SizedBox(width: 4),
                  Switch(
                    value: isSrsEnabled,
                    onChanged: _toggleSrs,
                    activeTrackColor: Colors.purple,
                    activeThumbColor: Colors.purple.shade700,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  Text(
                    isSrsEnabled ? 'SRS ON' : 'SRS OFF',
                    style: TextStyle(
                      fontSize: isMobile ? 10 : 12,
                      fontWeight:
                          isSrsEnabled ? FontWeight.bold : FontWeight.normal,
                      color: isSrsEnabled ? Colors.purple : Colors.grey,
                    ),
                  ),
                ],
              ),

              // Review Queue
              if (isSrsEnabled)
                GestureDetector(
                  onTap: _showReviewQueue,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.orange.shade50,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.orange.shade200),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.assignment,
                            size: 16, color: Colors.orange),
                        const SizedBox(width: 4),
                        Text(
                          '📚 ${reviewCards.length}',
                          style: TextStyle(
                            fontSize: isMobile ? 12 : 14,
                            fontWeight: FontWeight.bold,
                            color: Colors.orange,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),

          const SizedBox(height: 8),

          // Status Filters - Responsive
          _buildStatusFilters(),

          const SizedBox(height: 8),

          // Shuffle toggle
          _buildShuffleToggle(),
        ],
      ),
    );
  }

  // ==================== STATUS FILTERS ====================

  Widget _buildStatusFilters() {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    final screenWidth = MediaQuery.of(context).size.width;
    final isMobile = screenWidth < 600;

    // Lọc các status đang được chọn
    final selectedCount = _statusFilters.values.where((v) => v == true).length;
    final isAllSelected = _statusFilters.values.every((v) => v == true);

    return Column(
      children: [
        // Title với thông tin
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              '📚 Filter by status',
              style: TextStyle(
                fontSize: isMobile ? 12 : 14,
                fontWeight: FontWeight.w600,
                color: isDarkMode ? Colors.white70 : Colors.black54,
              ),
            ),
            Text(
              '${_currentCards.length} cards',
              style: TextStyle(
                fontSize: isMobile ? 11 : 13,
                color: isDarkMode ? Colors.white54 : Colors.grey,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),

        // Filter chips - Responsive
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.start,
            children: [
              // All button
              _buildFilterChip(
                label: 'All',
                isSelected: isAllSelected,
                color: Colors.purple,
                onTap: () {
                  setState(() {
                    final allSelected =
                        _statusFilters.values.every((v) => v == true);
                    if (allSelected) {
                      _statusFilters.updateAll((key, value) => false);
                    } else {
                      _statusFilters.updateAll((key, value) => true);
                    }
                    _currentIndex = 0;
                    if (_pageController.hasClients) {
                      _pageController.jumpToPage(0);
                    }
                  });
                },
                isMobile: isMobile,
              ),
              const SizedBox(width: 6),

              // Status chips
              ..._statusFilters.keys.map((status) {
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: _buildFilterChip(
                    label: _statusLabels[status] ?? status,
                    isSelected: _statusFilters[status] ?? false,
                    color: _getStatusColor(status),
                    onTap: () {
                      setState(() {
                        _statusFilters[status] =
                            !(_statusFilters[status] ?? false);
                        _currentIndex = 0;
                        if (_pageController.hasClients) {
                          _pageController.jumpToPage(0);
                        }
                      });
                    },
                    isMobile: isMobile,
                  ),
                );
              }).toList(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildFilterChip({
    required String label,
    required bool isSelected,
    required Color color,
    required VoidCallback onTap,
    required bool isMobile,
  }) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;

    // Rút gọn label cho mobile
    String displayLabel = label;
    if (isMobile) {
      if (label.startsWith('🆕'))
        displayLabel = 'New';
      else if (label.startsWith('📖'))
        displayLabel = 'Learn';
      else if (label.startsWith('🔄'))
        displayLabel = 'Review';
      else if (label.startsWith('⭐')) displayLabel = 'Master';
    }

    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: isMobile ? 8 : 12,
          vertical: isMobile ? 4 : 6,
        ),
        decoration: BoxDecoration(
          color: isSelected
              ? color.withOpacity(isDarkMode ? 0.3 : 0.15)
              : (isDarkMode ? Colors.grey.shade800 : Colors.grey.shade100),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected
                ? color
                : (isDarkMode ? Colors.grey.shade700 : Colors.grey.shade300),
            width: isSelected ? 2 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isSelected)
              Icon(
                Icons.check_circle,
                size: isMobile ? 12 : 14,
                color: color,
              )
            else
              Icon(
                Icons.circle_outlined,
                size: isMobile ? 12 : 14,
                color: isDarkMode ? Colors.grey.shade500 : Colors.grey.shade400,
              ),
            const SizedBox(width: 4),
            Text(
              displayLabel,
              style: TextStyle(
                fontSize: isMobile ? 10 : 12,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                color: isSelected
                    ? color
                    : (isDarkMode
                        ? Colors.grey.shade400
                        : Colors.grey.shade600),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ==================== SHUFFLE TOGGLE ====================

  // ==================== SHUFFLE TOGGLE ====================

  Widget _buildShuffleToggle() {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    final screenWidth = MediaQuery.of(context).size.width;
    final isMobile = screenWidth < 600;

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(
          Icons.shuffle,
          size: isMobile ? 16 : 20,
          color: _isShuffled
              ? Colors.orange
              : (isDarkMode ? Colors.grey.shade600 : Colors.grey.shade400),
        ),
        const SizedBox(width: 8),
        Switch(
          value: _isShuffled,
          onChanged: _toggleShuffle,
          activeTrackColor: Colors.orange,
          activeThumbColor: Colors.orange.shade700,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        const SizedBox(width: 8),
        Text(
          _isShuffled ? 'Shuffle ON' : 'Shuffle OFF',
          style: TextStyle(
            fontSize: isMobile ? 11 : 12,
            fontWeight: _isShuffled ? FontWeight.bold : FontWeight.normal,
            color: _isShuffled
                ? Colors.orange
                : (isDarkMode ? Colors.grey.shade500 : Colors.grey.shade400),
          ),
        ),
      ],
    );
  }

// ==================== SRS CONTROLS ====================

  Widget _buildSRSControls() {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    final reviewCards = ref.watch(reviewQueueProvider);

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        // Again button
        _buildSRSButton(
          label: 'Again',
          color: Colors.red,
          icon: Icons.refresh,
          onTap: () {
            final card = _currentCards[_currentIndex];
            _updateSrsStatus(card.id, 'again');
          },
        ),
        // Hard button
        _buildSRSButton(
          label: 'Hard',
          color: Colors.orange,
          icon: Icons.sentiment_dissatisfied,
          onTap: () {
            final card = _currentCards[_currentIndex];
            _updateSrsStatus(card.id, 'hard');
          },
        ),
        // Good button
        _buildSRSButton(
          label: 'Good',
          color: Colors.blue,
          icon: Icons.sentiment_satisfied,
          onTap: () {
            final card = _currentCards[_currentIndex];
            _updateSrsStatus(card.id, 'good');
          },
        ),
        // Easy button
        _buildSRSButton(
          label: 'Easy',
          color: Colors.green,
          icon: Icons.sentiment_very_satisfied,
          onTap: () {
            final card = _currentCards[_currentIndex];
            _updateSrsStatus(card.id, 'easy');
          },
        ),
        // Review Queue badge
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: Colors.orange.shade50,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.orange.shade200),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.assignment, size: 18, color: Colors.orange),
              const SizedBox(width: 4),
              Text(
                '${reviewCards.length}',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: Colors.orange,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSRSButton({
    required String label,
    required Color color,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    final isMobile = MediaQuery.of(context).size.width < 600;

    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: isMobile ? 6 : 10,
          vertical: isMobile ? 4 : 6,
        ),
        decoration: BoxDecoration(
          color: color.withOpacity(isDarkMode ? 0.2 : 0.1),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: color.withOpacity(0.5),
            width: 1.5,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: isMobile ? 14 : 18, color: color),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: isMobile ? 10 : 12,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatusFilterChip({
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
    required Color color,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? color.withOpacity(0.2) : Colors.transparent,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected ? color : Colors.grey.shade300,
            width: 1.5,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isSelected)
              Icon(
                Icons.check_circle,
                size: 14,
                color: color,
              )
            else
              Icon(
                Icons.circle_outlined,
                size: 14,
                color: Colors.grey.shade400,
              ),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                color: isSelected ? color : Colors.grey.shade600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Color _getStatusColor(String status) {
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

  // ==================== BUILD FRONT CARD ====================

  Widget _buildFrontCard(Flashcard card) {
    final settings = ref.watch(studySettingsProvider);
    final ttsSettings = ref.watch(ttsProvider);
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    final isTtsEnabled = ttsSettings['enabled'] ?? true;
    final currentLanguage = ttsSettings['language'] ?? 'ja';
    final themeColor = ref.watch(themeColorProvider);
    final isSrsEnabled = ref.watch(srsEnabledProvider);

    // Lấy danh sách fields từ settings
    List<String> frontFields = [];
    final frontData = settings['frontFields'];
    if (frontData is List) {
      frontFields = frontData.whereType<String>().toList();
    } else {
      frontFields = ['vietnamese', 'english'];
    }

    // Gradient màu theo theme
    final gradientColors = isDarkMode
        ? [Colors.grey[900]!, Colors.grey[850]!]
        : [themeColor.withOpacity(0.05), themeColor.withOpacity(0.15)];

    final textColor = isDarkMode ? Colors.white : Colors.black87;
    final subtitleColor = isDarkMode ? Colors.grey[400] : Colors.black54;
    final badgeColor =
        isDarkMode ? themeColor.withOpacity(0.3) : themeColor.withOpacity(0.15);
    final badgeTextColor = isDarkMode ? Colors.white : themeColor;
    final hintBgColor = isDarkMode
        ? Colors.white.withOpacity(0.08)
        : Colors.white.withOpacity(0.7);
    final hintTextColor = isDarkMode ? Colors.grey[400] : Colors.grey[600];

    if (frontFields.isEmpty) {
      return Card(
        elevation: 4,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: gradientColors,
            ),
            borderRadius: BorderRadius.circular(20),
            border: isDarkMode
                ? Border.all(color: Colors.grey[800]!, width: 1)
                : null,
          ),
          child: const Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.warning, size: 48, color: Colors.orange),
              SizedBox(height: 16),
              Text(
                '⚠️ No fields selected for front side',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                textAlign: TextAlign.center,
              ),
              SizedBox(height: 8),
              Text(
                'Please add fields in Settings → Customize',
                style: TextStyle(fontSize: 14),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }

    return Card(
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: gradientColors,
          ),
          borderRadius: BorderRadius.circular(20),
          border: isDarkMode
              ? Border.all(color: Colors.grey[800]!, width: 1)
              : null,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: badgeColor,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      '📖 Front',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: badgeTextColor,
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      if (isTtsEnabled)
                        IconButton(
                          icon: Icon(
                            _isTtsPlaying ? Icons.stop : Icons.volume_up,
                            size: 22,
                            color: _isTtsPlaying ? Colors.red : themeColor,
                          ),
                          onPressed: () {
                            if (_isTtsPlaying) {
                              _stopTts();
                            } else {
                              _speakCard(card, currentLanguage);
                            }
                          },
                          tooltip: 'Pronounce',
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                        ),
                      _buildStatusDropdown(card),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 24),

              // Các fields
              ..._buildFields(card, frontFields, isDarkMode),

              const SizedBox(height: 24),

              // ⭐ SRS CONTROLS - HIỂN THỊ Ở CẢ 2 MẶT KHI BẬT SRS
              if (isSrsEnabled) ...[
                const Divider(),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      'How well did you know?',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: textColor,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                // SRS Buttons
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _buildSRSButtonInCard(
                      label: 'Again',
                      color: Colors.red,
                      icon: Icons.refresh,
                      onTap: () {
                        _updateSrsStatus(card.id, 'again');
                      },
                    ),
                    _buildSRSButtonInCard(
                      label: 'Hard',
                      color: Colors.orange,
                      icon: Icons.sentiment_dissatisfied,
                      onTap: () {
                        _updateSrsStatus(card.id, 'hard');
                      },
                    ),
                    _buildSRSButtonInCard(
                      label: 'Good',
                      color: Colors.blue,
                      icon: Icons.sentiment_satisfied,
                      onTap: () {
                        _updateSrsStatus(card.id, 'good');
                      },
                    ),
                    _buildSRSButtonInCard(
                      label: 'Easy',
                      color: Colors.green,
                      icon: Icons.sentiment_very_satisfied,
                      onTap: () {
                        _updateSrsStatus(card.id, 'easy');
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                // SRS Info
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: isDarkMode
                        ? Colors.grey.shade800
                        : Colors.grey.shade100,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    _getSrsInfo(card),
                    style: TextStyle(
                      fontSize: 11,
                      color: subtitleColor,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
              ],

              // Hint
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                decoration: BoxDecoration(
                  color: hintBgColor,
                  borderRadius: BorderRadius.circular(30),
                  border: Border.all(
                    color: isDarkMode
                        ? Colors.white.withOpacity(0.1)
                        : Colors.grey.withOpacity(0.2),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.touch_app,
                      size: 18,
                      color: hintTextColor,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Tap to flip',
                      style: TextStyle(
                        fontSize: 13,
                        color: hintTextColor,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ==================== BUILD BACK CARD ====================

  Widget _buildBackCard(Flashcard card) {
    final settings = ref.watch(studySettingsProvider);
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    final isTtsEnabled = ref.watch(ttsEnabledProvider);
    final currentLanguage = ref.watch(ttsLanguageProvider);
    final isSrsEnabled = ref.watch(srsEnabledProvider);
    final themeColor = ref.watch(themeColorProvider);

    // Lấy danh sách fields từ settings
    List<String> backFields = [];
    final backData = settings['backFields'];
    if (backData is List) {
      backFields = backData.whereType<String>().toList();
    } else {
      backFields = [
        'vietnamese',
        'english',
        'jpKanji',
        'jpReading',
        'jpDetailType',
        'jpLevel',
        'enLevel',
        'cnCharacter',
        'cnPinyin',
        'cnLevel',
        'exampleSentence',
        'contextNote'
      ];
    }

    // Gradient màu theo theme
    final gradientColors = isDarkMode
        ? [Colors.grey[900]!, Colors.grey[850]!]
        : [themeColor.withOpacity(0.05), themeColor.withOpacity(0.15)];

    final textColor = isDarkMode ? Colors.white : Colors.black87;
    final subtitleColor = isDarkMode ? Colors.grey[400] : Colors.black54;
    final badgeColor =
        isDarkMode ? themeColor.withOpacity(0.3) : themeColor.withOpacity(0.15);
    final badgeTextColor = isDarkMode ? Colors.white : themeColor;
    final hintBgColor = isDarkMode
        ? Colors.white.withOpacity(0.08)
        : Colors.white.withOpacity(0.7);
    final hintTextColor = isDarkMode ? Colors.grey[400] : Colors.grey[600];

    if (backFields.isEmpty) {
      return Card(
        elevation: 4,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: gradientColors,
            ),
            borderRadius: BorderRadius.circular(20),
            border: isDarkMode
                ? Border.all(color: Colors.grey[800]!, width: 1)
                : null,
          ),
          child: const Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.warning, size: 48, color: Colors.orange),
              SizedBox(height: 16),
              Text(
                '⚠️ No fields selected for back side',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                textAlign: TextAlign.center,
              ),
              SizedBox(height: 8),
              Text(
                'Please add fields in Settings → Customize',
                style: TextStyle(fontSize: 14),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }

    return Card(
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: gradientColors,
          ),
          borderRadius: BorderRadius.circular(20),
          border: isDarkMode
              ? Border.all(color: Colors.grey[800]!, width: 1)
              : null,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: badgeColor,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      '📖 Back',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: badgeTextColor,
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      if (isTtsEnabled)
                        IconButton(
                          icon: Icon(
                            _isTtsPlaying ? Icons.stop : Icons.volume_up,
                            size: 22,
                            color: _isTtsPlaying ? Colors.red : themeColor,
                          ),
                          onPressed: () {
                            if (_isTtsPlaying) {
                              _stopTts();
                            } else {
                              _speakCard(card, currentLanguage);
                            }
                          },
                          tooltip: 'Pronounce',
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                        ),
                      _buildStatusDropdown(card),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Các fields
              ..._buildFields(card, backFields, isDarkMode),

              const SizedBox(height: 16),

              // ⭐ SRS CONTROLS - HIỂN THỊ Ở CẢ 2 MẶT KHI BẬT SRS
              if (isSrsEnabled) ...[
                const Divider(),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      'How well did you know?',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: textColor,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                // SRS Buttons
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _buildSRSButtonInCard(
                      label: 'Again',
                      color: Colors.red,
                      icon: Icons.refresh,
                      onTap: () {
                        _updateSrsStatus(card.id, 'again');
                      },
                    ),
                    _buildSRSButtonInCard(
                      label: 'Hard',
                      color: Colors.orange,
                      icon: Icons.sentiment_dissatisfied,
                      onTap: () {
                        _updateSrsStatus(card.id, 'hard');
                      },
                    ),
                    _buildSRSButtonInCard(
                      label: 'Good',
                      color: Colors.blue,
                      icon: Icons.sentiment_satisfied,
                      onTap: () {
                        _updateSrsStatus(card.id, 'good');
                      },
                    ),
                    _buildSRSButtonInCard(
                      label: 'Easy',
                      color: Colors.green,
                      icon: Icons.sentiment_very_satisfied,
                      onTap: () {
                        _updateSrsStatus(card.id, 'easy');
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                // SRS Info
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: isDarkMode
                        ? Colors.grey.shade800
                        : Colors.grey.shade100,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    _getSrsInfo(card),
                    style: TextStyle(
                      fontSize: 11,
                      color: subtitleColor,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
              ],

              // Hint
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                decoration: BoxDecoration(
                  color: hintBgColor,
                  borderRadius: BorderRadius.circular(30),
                  border: Border.all(
                    color: isDarkMode
                        ? Colors.white.withOpacity(0.1)
                        : Colors.grey.withOpacity(0.2),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.touch_app,
                      size: 18,
                      color: hintTextColor,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Tap to flip back',
                      style: TextStyle(
                        fontSize: 13,
                        color: hintTextColor,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ==================== BUILD FIELDS ====================

  List<Widget> _buildFields(
      Flashcard card, List<String> fields, bool isDarkMode) {
    final fontSizes = ref.watch(fontSizeProvider);
    final textAlignment = ref.watch(textAlignmentProvider);

    final textColor = isDarkMode ? Colors.white : Colors.black87;
    final subtitleColor = isDarkMode ? Colors.grey[400] : Colors.black54;
    final exampleBgColor =
        isDarkMode ? Colors.grey.shade800 : Colors.grey.shade100;
    final noteBgColor = isDarkMode
        ? Colors.amber.shade900.withOpacity(0.3)
        : Colors.amber.shade50;
    final noteBorderColor =
        isDarkMode ? Colors.amber.shade700 : Colors.amber.shade200;

    // Xây dựng map các field
    final Map<String, Widget Function()> fieldBuilders = {
      'vietnamese': () => Text(
            card.vietnamese,
            style: TextStyle(
              fontSize: fontSizes['vietnamese'] ?? 28.0,
              fontWeight: FontWeight.bold,
              color: textColor,
            ),
            textAlign: textAlignment,
          ),
      'english': () => card.english != null
          ? Text(
              card.english!,
              style: TextStyle(
                fontSize: fontSizes['english'] ?? 20.0,
                color: subtitleColor,
              ),
              textAlign: textAlignment,
            )
          : const SizedBox.shrink(),
      'jpKanji': () => card.jpKanji != null
          ? _buildFieldRow(
              '🇯🇵 Kanji',
              card.jpKanji!,
              fontSize: fontSizes['jpKanji'] ?? 24.0,
              isDarkMode: isDarkMode,
              alignment: textAlignment,
            )
          : const SizedBox.shrink(),
      'jpReading': () => card.jpReading != null
          ? _buildFieldRow(
              '🔊 Reading',
              card.jpReading!,
              fontSize: fontSizes['jpReading'] ?? 16.0,
              isDarkMode: isDarkMode,
              alignment: textAlignment,
            )
          : const SizedBox.shrink(),
      'jpType': () => card.jpType != null
          ? _buildFieldRow(
              '📝 JP Type',
              card.jpType!,
              fontSize: fontSizes['jpType'] ?? 16.0,
              isDarkMode: isDarkMode,
              alignment: textAlignment,
            )
          : const SizedBox.shrink(),
      'jpDetailType': () => card.jpDetailType != null
          ? _buildFieldRow(
              '📋 Word Type',
              card.jpDetailType!,
              fontSize: fontSizes['jpDetailType'] ?? 16.0,
              isDarkMode: isDarkMode,
              alignment: textAlignment,
            )
          : const SizedBox.shrink(),
      'jpLevel': () => card.jpLevel != null
          ? _buildFieldRow(
              '📊 JLPT',
              card.jpLevel!,
              fontSize: fontSizes['jpLevel'] ?? 16.0,
              isDarkMode: isDarkMode,
              alignment: textAlignment,
            )
          : const SizedBox.shrink(),
      'enIpa': () => card.enIpa != null
          ? _buildFieldRow(
              '🔊 IPA',
              card.enIpa!,
              fontSize: fontSizes['enIpa'] ?? 16.0,
              isDarkMode: isDarkMode,
              alignment: textAlignment,
            )
          : const SizedBox.shrink(),
      'enLevel': () => card.enLevel != null
          ? _buildFieldRow(
              '📊 CEFR',
              card.enLevel!,
              fontSize: fontSizes['enLevel'] ?? 16.0,
              isDarkMode: isDarkMode,
              alignment: textAlignment,
            )
          : const SizedBox.shrink(),
      'hanViet': () => card.hanViet != null
          ? _buildFieldRow(
              '🇻🇳 Han-Viet',
              card.hanViet!,
              fontSize: fontSizes['hanViet'] ?? 20.0,
              isDarkMode: isDarkMode,
              alignment: textAlignment,
            )
          : const SizedBox.shrink(),
      'cnCharacter': () => card.cnCharacter != null
          ? _buildFieldRow(
              '🇨🇳 Chinese',
              card.cnCharacter!,
              fontSize: fontSizes['cnCharacter'] ?? 24.0,
              isDarkMode: isDarkMode,
              alignment: textAlignment,
            )
          : const SizedBox.shrink(),
      'cnPinyin': () => card.cnPinyin != null
          ? _buildFieldRow(
              '🔊 Pinyin',
              card.cnPinyin!,
              fontSize: fontSizes['cnPinyin'] ?? 16.0,
              isDarkMode: isDarkMode,
              alignment: textAlignment,
            )
          : const SizedBox.shrink(),
      'cnLevel': () => card.cnLevel != null
          ? _buildFieldRow(
              '📊 HSK',
              card.cnLevel!,
              fontSize: fontSizes['cnLevel'] ?? 16.0,
              isDarkMode: isDarkMode,
              alignment: textAlignment,
            )
          : const SizedBox.shrink(),
      'exampleSentence': () => card.exampleSentence != null
          ? _buildFieldRow(
              '💬 Example',
              card.exampleSentence!,
              isExample: true,
              fontSize: fontSizes['exampleSentence'] ?? 16.0,
              isDarkMode: isDarkMode,
              alignment: textAlignment,
            )
          : const SizedBox.shrink(),
      'contextNote': () => card.contextNote != null
          ? _buildFieldRow(
              '📌 Note',
              card.contextNote!,
              isNote: true,
              fontSize: fontSizes['contextNote'] ?? 16.0,
              isDarkMode: isDarkMode,
              alignment: textAlignment,
            )
          : const SizedBox.shrink(),
    };

    List<Widget> result = [];
    // CHỈ HIỂN THỊ CÁC FIELD CÓ TRONG DANH SÁCH fields
    for (var field in fields) {
      if (fieldBuilders.containsKey(field)) {
        final widget = fieldBuilders[field]!();
        if (widget is! SizedBox) {
          result.add(widget);
          result.add(const SizedBox(height: 8));
        }
      }
    }
    return result;
  }

  // ==================== FIELD ROW ====================

  Widget _buildFieldRow(
    String label,
    String value, {
    bool isExample = false,
    bool isNote = false,
    double fontSize = 16.0,
    bool isDarkMode = false,
    TextAlign alignment = TextAlign.center,
  }) {
    final textColor = isDarkMode ? Colors.white : Colors.black87;
    final subtitleColor = isDarkMode ? Colors.white70 : Colors.black54;
    final exampleBgColor =
        isDarkMode ? Colors.grey.shade800 : Colors.grey.shade100;
    final noteBgColor = isDarkMode
        ? Colors.amber.shade900.withOpacity(0.3)
        : Colors.amber.shade50;
    final noteBorderColor =
        isDarkMode ? Colors.amber.shade700 : Colors.amber.shade200;

    if (isExample) {
      return Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: exampleBgColor,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: subtitleColor,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              value,
              style: TextStyle(
                fontSize: fontSize,
                fontStyle: FontStyle.italic,
                color: textColor,
              ),
              textAlign: alignment,
            ),
          ],
        ),
      );
    }

    if (isNote) {
      return Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: noteBgColor,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: noteBorderColor),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: subtitleColor,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              value,
              style: TextStyle(
                fontSize: fontSize,
                color: textColor,
              ),
              textAlign: alignment,
            ),
          ],
        ),
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 80,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: subtitleColor,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: TextStyle(
              fontSize: fontSize,
              color: textColor,
            ),
            textAlign: alignment,
          ),
        ),
      ],
    );
  }

  // ==================== STATUS DROPDOWN ====================

  Widget _buildStatusDropdown(Flashcard card) {
    final currentStatus = card.studyStatus ?? 'new';

    final statusColors = {
      'new': Colors.grey,
      'learning': Colors.orange,
      'reviewing': Colors.blue,
      'mastered': Colors.green,
    };

    final statusIcons = {
      'new': Icons.fiber_new,
      'learning': Icons.school,
      'reviewing': Icons.autorenew,
      'mastered': Icons.star,
    };

    final statusList = ['new', 'learning', 'reviewing', 'mastered'];

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(
        color: statusColors[currentStatus]?.withOpacity(0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: statusColors[currentStatus] ?? Colors.grey,
          width: 1,
        ),
      ),
      child: DropdownButton<String>(
        value: currentStatus,
        underline: const SizedBox(),
        icon: Icon(
          statusIcons[currentStatus],
          size: 16,
          color: statusColors[currentStatus],
        ),
        style: TextStyle(
          fontSize: 12,
          color: statusColors[currentStatus],
        ),
        items: statusList.map((status) {
          return DropdownMenuItem(
            value: status,
            child: Text(
              _statusLabels[status] ?? status,
              style: const TextStyle(fontSize: 12),
            ),
          );
        }).toList(),
        onChanged: (newStatus) {
          if (newStatus != null && newStatus != currentStatus) {
            _updateStudyStatus(card.id, newStatus);
          }
        },
      ),
    );
  }

  // ==================== SETTINGS DIALOG ====================

  void _showSettingsDialog(BuildContext context) {
    final settings = ref.read(studySettingsProvider);

    List<String> currentFrontFields = [];
    final frontData = settings['frontFields'];
    if (frontData is List) {
      currentFrontFields = frontData.whereType<String>().toList();
    } else {
      currentFrontFields = ['vietnamese', 'english'];
    }

    List<String> currentBackFields = [];
    final backData = settings['backFields'];
    if (backData is List) {
      currentBackFields = backData.whereType<String>().toList();
    } else {
      currentBackFields = [
        'vietnamese',
        'english',
        'jpKanji',
        'jpReading',
        'jpDetailType',
        'jpLevel',
        'enLevel',
        'cnCharacter',
        'cnPinyin',
        'cnLevel',
        'exampleSentence',
        'contextNote'
      ];
    }

    List<String> tempFrontFields = List.from(currentFrontFields);
    List<String> tempBackFields = List.from(currentBackFields);

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setState) {
            final List<Map<String, dynamic>> allFields = [
              {'key': 'vietnamese', 'label': '🇻🇳 Vietnamese'},
              {'key': 'english', 'label': '🇬🇧 English'},
              {'key': 'jpKanji', 'label': '🇯🇵 Kanji'},
              {'key': 'jpReading', 'label': '🔊 Reading'},
              {'key': 'jpType', 'label': '📝 Japanese Type'},
              {'key': 'jpDetailType', 'label': '📋 Word Detail Type'},
              {'key': 'jpLevel', 'label': '📊 JLPT Level'},
              {'key': 'enIpa', 'label': '🔊 English IPA'},
              {'key': 'enLevel', 'label': '📊 CEFR Level'},
              {'key': 'hanViet', 'label': '🇻🇳 Han-Viet'},
              {'key': 'cnCharacter', 'label': '🇨🇳 Chinese Character'},
              {'key': 'cnPinyin', 'label': '🔊 Chinese Pinyin'},
              {'key': 'cnLevel', 'label': '📊 HSK Level'},
              {'key': 'exampleSentence', 'label': '💬 Example Sentence'},
              {'key': 'contextNote', 'label': '📌 Context Note'},
            ];

            return Dialog(
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
              child: Container(
                width: MediaQuery.of(context).size.width * 0.9,
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(context).size.height * 0.85,
                ),
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.style,
                            color: Theme.of(context).primaryColor),
                        const SizedBox(width: 8),
                        const Text(
                          'Customize Cards',
                          style: TextStyle(
                              fontSize: 20, fontWeight: FontWeight.bold),
                        ),
                        const Spacer(),
                        IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: () => Navigator.pop(context),
                        ),
                      ],
                    ),
                    const Divider(),
                    Expanded(
                      child: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              '📖 Front Side',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: Colors.blue,
                              ),
                            ),
                            const SizedBox(height: 8),
                            ...allFields.map((field) {
                              final String key = field['key'] as String;
                              final String label = field['label'] as String;
                              final bool isSelected =
                                  tempFrontFields.contains(key);

                              return CheckboxListTile(
                                title: Text(label),
                                value: isSelected,
                                onChanged: (checked) {
                                  setState(() {
                                    if (checked == true) {
                                      if (!tempFrontFields.contains(key)) {
                                        tempFrontFields.add(key);
                                      }
                                    } else {
                                      tempFrontFields.remove(key);
                                    }
                                  });
                                },
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                controlAffinity:
                                    ListTileControlAffinity.leading,
                              );
                            }).toList(),
                            const SizedBox(height: 16),
                            const Divider(),
                            const Text(
                              '📖 Back Side',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: Colors.green,
                              ),
                            ),
                            const SizedBox(height: 8),
                            ...allFields.map((field) {
                              final String key = field['key'] as String;
                              final String label = field['label'] as String;
                              final bool isSelected =
                                  tempBackFields.contains(key);

                              return CheckboxListTile(
                                title: Text(label),
                                value: isSelected,
                                onChanged: (checked) {
                                  setState(() {
                                    if (checked == true) {
                                      if (!tempBackFields.contains(key)) {
                                        tempBackFields.add(key);
                                      }
                                    } else {
                                      tempBackFields.remove(key);
                                    }
                                  });
                                },
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                controlAffinity:
                                    ListTileControlAffinity.leading,
                              );
                            }).toList(),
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
                            setState(() {
                              tempFrontFields = ['vietnamese', 'english'];
                              tempBackFields = [
                                'vietnamese',
                                'english',
                                'jpKanji',
                                'jpReading',
                                'jpDetailType',
                                'jpLevel',
                                'enLevel',
                                'cnCharacter',
                                'cnPinyin',
                                'cnLevel',
                                'exampleSentence',
                                'contextNote'
                              ];
                            });
                          },
                          child: const Text('Reset Defaults'),
                        ),
                        const SizedBox(width: 8),
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('Cancel'),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          onPressed: () {
                            final newSettings = {
                              'frontFields': List<String>.from(tempFrontFields),
                              'backFields': List<String>.from(tempBackFields),
                            };
                            ref.read(studySettingsProvider.notifier).state =
                                newSettings;
                            _saveSettingsToPrefs(newSettings);
                            Navigator.pop(context);
                            setState(() {});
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

  // ==================== FONT SIZE DIALOG ====================

  void _showFontSizeDialog(BuildContext context) {
    final currentSizes = ref.read(fontSizeProvider);
    final currentAlignment = ref.read(textAlignmentProvider);

    Map<String, double> tempSizes = Map.from(currentSizes);
    TextAlign tempAlignment = currentAlignment;

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setState) {
            final List<Map<String, String>> fontOptions = [
              {'key': 'vietnamese', 'label': '🇻🇳 Vietnamese'},
              {'key': 'english', 'label': '🇬🇧 English'},
              {'key': 'jpKanji', 'label': '🇯🇵 Kanji'},
              {'key': 'jpReading', 'label': '🔊 Reading'},
              {'key': 'jpType', 'label': '📝 Japanese Type'},
              {'key': 'jpDetailType', 'label': '📋 Word Detail Type'},
              {'key': 'jpLevel', 'label': '📊 JLPT Level'},
              {'key': 'enIpa', 'label': '🔊 English IPA'},
              {'key': 'enLevel', 'label': '📊 CEFR Level'},
              {'key': 'hanViet', 'label': '🇻🇳 Han-Viet'},
              {'key': 'cnCharacter', 'label': '🇨🇳 Chinese Character'},
              {'key': 'cnPinyin', 'label': '🔊 Chinese Pinyin'},
              {'key': 'cnLevel', 'label': '📊 HSK Level'},
              {'key': 'exampleSentence', 'label': '💬 Example Sentence'},
              {'key': 'contextNote', 'label': '📌 Context Note'},
            ];

            return Dialog(
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
              child: Container(
                width: MediaQuery.of(context).size.width * 0.9,
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(context).size.height * 0.85,
                ),
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.text_fields,
                            color: Theme.of(context).primaryColor),
                        const SizedBox(width: 8),
                        const Text(
                          'Text Settings',
                          style: TextStyle(
                              fontSize: 20, fontWeight: FontWeight.bold),
                        ),
                        const Spacer(),
                        IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: () => Navigator.pop(context),
                        ),
                      ],
                    ),
                    const Divider(),
                    Expanded(
                      child: SingleChildScrollView(
                        child: Column(
                          children: [
                            // Text Alignment
                            const Text(
                              'Text Alignment:',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                _buildAlignmentChip(
                                  'Left',
                                  TextAlign.left,
                                  tempAlignment,
                                  () {
                                    setState(() {
                                      tempAlignment = TextAlign.left;
                                    });
                                  },
                                ),
                                const SizedBox(width: 8),
                                _buildAlignmentChip(
                                  'Center',
                                  TextAlign.center,
                                  tempAlignment,
                                  () {
                                    setState(() {
                                      tempAlignment = TextAlign.center;
                                    });
                                  },
                                ),
                                const SizedBox(width: 8),
                                _buildAlignmentChip(
                                  'Right',
                                  TextAlign.right,
                                  tempAlignment,
                                  () {
                                    setState(() {
                                      tempAlignment = TextAlign.right;
                                    });
                                  },
                                ),
                              ],
                            ),

                            const SizedBox(height: 16),
                            const Divider(),

                            // Font Sizes
                            const Text(
                              'Font Sizes:',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 8),
                            ...fontOptions.map((option) {
                              final key = option['key']!;
                              final label = option['label']!;
                              final size = tempSizes[key] ?? 16.0;

                              return Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 4.0),
                                child: Row(
                                  children: [
                                    SizedBox(
                                      width: 120,
                                      child: Text(
                                        label,
                                        style: const TextStyle(fontSize: 14),
                                      ),
                                    ),
                                    Expanded(
                                      child: Slider(
                                        value: size,
                                        min: 10,
                                        max: 40,
                                        divisions: 30,
                                        label: '${size.round()}px',
                                        onChanged: (value) {
                                          setState(() {
                                            tempSizes[key] = value;
                                          });
                                        },
                                      ),
                                    ),
                                    SizedBox(
                                      width: 40,
                                      child: Text(
                                        '${size.round()}px',
                                        style: const TextStyle(fontSize: 12),
                                        textAlign: TextAlign.right,
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            }).toList(),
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
                            setState(() {
                              tempSizes = {
                                'vietnamese': 28.0,
                                'english': 20.0,
                                'jpKanji': 24.0,
                                'jpReading': 16.0,
                                'jpType': 16.0,
                                'jpDetailType': 16.0,
                                'jpLevel': 16.0,
                                'enIpa': 16.0,
                                'enLevel': 16.0,
                                'hanViet': 20.0,
                                'cnCharacter': 24.0,
                                'cnPinyin': 16.0,
                                'cnLevel': 16.0,
                                'exampleSentence': 16.0,
                                'contextNote': 16.0,
                              };
                              tempAlignment = TextAlign.center;
                            });
                          },
                          child: const Text('Reset Defaults'),
                        ),
                        const SizedBox(width: 8),
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('Cancel'),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          onPressed: () {
                            ref.read(fontSizeProvider.notifier).state =
                                Map.from(tempSizes);
                            ref.read(textAlignmentProvider.notifier).state =
                                tempAlignment;
                            _saveFontSizesToPrefs(tempSizes);
                            _saveTextAlignmentToPrefs(tempAlignment);
                            Navigator.pop(context);
                            setState(() {});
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

  // ==================== HELPER WIDGETS ====================

  Widget _buildAlignmentChip(
    String label,
    TextAlign value,
    TextAlign current,
    VoidCallback onTap,
  ) {
    final isSelected = current == value;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected
              ? Theme.of(context).primaryColor
              : Colors.grey.shade200,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: isSelected ? Colors.white : Colors.black87,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
          ),
        ),
      ),
    );
  }

  // ==================== SAVE / LOAD SETTINGS ====================

  Future<void> _saveSettingsToPrefs(Map<String, dynamic> settings) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
          'study_front_fields', List<String>.from(settings['frontFields']));
      await prefs.setStringList(
          'study_back_fields', List<String>.from(settings['backFields']));
      print('✅ Study settings saved to prefs');

      // ⭐ GỌI THÊM _saveAllStudySettings() ĐỂ LƯU TẤT CẢ
      await _saveAllStudySettings();
    } catch (e) {
      print('❌ Error saving study settings: $e');
    }
  }

  void _loadSettingsFromPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final frontFields = prefs.getStringList('study_front_fields');
      final backFields = prefs.getStringList('study_back_fields');

      if (frontFields != null && backFields != null) {
        final settings = {
          'frontFields': frontFields,
          'backFields': backFields,
        };
        ref.read(studySettingsProvider.notifier).state = settings;
        print('✅ Loaded study settings');
      }
    } catch (e) {
      print('❌ Error loading study settings: $e');
    }
  }

  Future<void> _saveFontSizesToPrefs(Map<String, double> sizes) async {
    if (!mounted) return;

    try {
      final prefs = await SharedPreferences.getInstance();
      final Map<String, String> stringSizes = {};
      sizes.forEach((key, value) {
        stringSizes[key] = value.toString();
      });
      await prefs.setString('font_sizes', stringSizes.toString());
      print('✅ Font sizes saved');
    } catch (e) {
      print('❌ Error saving font sizes: $e');
    }
  }

  void _loadFontSizesFromPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final String? data = prefs.getString('font_sizes');
      if (data != null && data.isNotEmpty) {
        final Map<String, double> sizes = {};
        final cleaned = data.replaceAll('{', '').replaceAll('}', '');
        final parts = cleaned.split(', ');
        for (var part in parts) {
          final pair = part.split(': ');
          if (pair.length == 2) {
            final key = pair[0].trim();
            final value = double.tryParse(pair[1].trim()) ?? 16.0;
            sizes[key] = value;
          }
        }
        if (sizes.isNotEmpty) {
          ref.read(fontSizeProvider.notifier).state = sizes;
          print('✅ Font sizes loaded');
        }
      }
    } catch (e) {
      print('❌ Error loading font sizes: $e');
    }
  }

  Future<void> _saveTextAlignmentToPrefs(TextAlign alignment) async {
    if (!mounted) return;

    try {
      final prefs = await SharedPreferences.getInstance();
      final int value = alignment.index;
      await prefs.setInt('text_alignment', value);
      print('✅ Text alignment saved: $alignment');
    } catch (e) {
      print('❌ Error saving text alignment: $e');
    }
  }

  void _loadTextAlignmentFromPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final int? value = prefs.getInt('text_alignment');
      if (value != null) {
        final alignment = TextAlign.values[value];
        ref.read(textAlignmentProvider.notifier).state = alignment;
        print('✅ Text alignment loaded: $alignment');
      }
    } catch (e) {
      print('❌ Error loading text alignment: $e');
    }
  }

  // ==================== AUTO-FLIP FUNCTIONS ====================

  void _startAutoFlip() {
    _autoFlipTimer?.cancel();
    _autoFlipTimer = null;

    if (!mounted || _isDisposed) return;

    final enabled = ref.read(autoFlipEnabledProvider);
    if (!enabled) return;

    final frontDuration = ref.read(autoFlipFrontDurationProvider);
    final backDuration = ref.read(autoFlipBackDurationProvider);

    _isAutoFlipping = true;
    ref.read(isAutoFlippingProvider.notifier).state = true;

    if (!mounted) return;

    if (!enabled) {
      print('⚠️ Auto-flip is disabled');
      return;
    }

    print(
        '▶️ Starting auto-flip: front=${frontDuration}s, back=${backDuration}s');

    ref.read(isAutoFlippingProvider.notifier).state = true;
    _isAutoFlipping = true;
    _autoFlipFrontDuration = frontDuration;
    _autoFlipBackDuration = backDuration;

    // State machine: 0 = front, 1 = back
    int side = 0; // 0: front, 1: back
    double currentDuration = frontDuration;

    _autoFlipTimer = Timer.periodic(
      Duration(milliseconds: (currentDuration * 1000).round()),
      (timer) {
        if (!mounted) {
          timer.cancel();
          return;
        }

        final controller = _controllers[_currentIndex];
        if (controller == null) return;

        if (side == 0) {
          // Đang ở mặt trước -> lật sang mặt sau
          print('🔄 Auto-flip: Front -> Back');
          controller.toggleCard();
          side = 1;
          currentDuration = backDuration;
          // Reset timer với duration mới
          timer.cancel();
          _autoFlipTimer = Timer.periodic(
            Duration(milliseconds: (currentDuration * 1000).round()),
            (newTimer) {
              if (!mounted) {
                newTimer.cancel();
                return;
              }
              // Lật từ back -> front và chuyển bài
              print('🔄 Auto-flip: Back -> Front, moving to next card');
              final currentController = _controllers[_currentIndex];
              if (currentController != null) {
                currentController.toggleCard();
              }
              side = 0;
              currentDuration = frontDuration;

              // Chuyển sang bài tiếp theo
              final totalCards = _currentCards.length;
              if (_currentIndex < totalCards - 1) {
                _pageController.nextPage(
                  duration: const Duration(milliseconds: 300),
                  curve: Curves.easeInOut,
                );
              } else {
                print('🏁 Auto-flip finished (end of cards)');
                _stopAutoFlip();
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('🏁 Auto-flip completed all cards'),
                      backgroundColor: Colors.blue,
                      duration: Duration(seconds: 2),
                    ),
                  );
                }
              }

              // Reset timer cho front side
              newTimer.cancel();
              _autoFlipTimer = Timer.periodic(
                Duration(milliseconds: (frontDuration * 1000).round()),
                (frontTimer) {
                  // Logic cho front side sẽ được xử lý ở vòng lặp tiếp theo
                  // Cần truyền frontTimer vào để tiếp tục chu trình
                  _handleAutoFlipStep(frontTimer);
                },
              );
            },
          );
        }
      },
    );
  }

  void _handleAutoFlipStep(Timer timer) {
    if (!mounted) {
      timer.cancel();
      return;
    }

    final controller = _controllers[_currentIndex];
    if (controller == null) return;

    // Lật từ front sang back
    print('🔄 Auto-flip: Front -> Back (step)');
    controller.toggleCard();

    final backDuration = ref.read(autoFlipBackDurationProvider);

    // Sau backDuration, lật lại và chuyển bài
    timer.cancel();
    Timer(Duration(milliseconds: (backDuration * 1000).round()), () {
      if (!mounted) return;

      final currentController = _controllers[_currentIndex];
      if (currentController != null) {
        currentController.toggleCard();
      }

      // Chuyển bài
      final totalCards = _currentCards.length;
      if (_currentIndex < totalCards - 1) {
        _pageController.nextPage(
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeInOut,
        );
      } else {
        print('🏁 Auto-flip finished');
        _stopAutoFlip();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('🏁 Auto-flip completed all cards'),
              backgroundColor: Colors.blue,
              duration: Duration(seconds: 2),
            ),
          );
        }
      }
    });
  }

  void _stopAutoFlip() {
    // Hủy timer
    _autoFlipTimer?.cancel();
    _autoFlipTimer = null;
    _isAutoFlipping = false;

    // CHỈ CẬP NHẬT STATE KHI CÒN MOUNTED
    if (mounted && !_isDisposed) {
      ref.read(isAutoFlippingProvider.notifier).state = false;
    }
  }

  void _toggleAutoFlip(bool value) {
    // Kiểm tra mounted
    if (!mounted || _isDisposed) return;

    ref.read(autoFlipEnabledProvider.notifier).state = value;
    if (value) {
      _startAutoFlip();
    } else {
      _stopAutoFlip();
    }
  }

  void _updateAutoFlipDuration(double value) {
    final settings = ref.read(autoFlipProvider);
    settings['duration'] = value;
    ref.read(autoFlipProvider.notifier).state = settings;
    _autoFlipFrontDuration = value;
    _autoFlipBackDuration = value;

    // Nếu đang chạy, restart timer
    if (_isAutoFlipping) {
      _startAutoFlip();
    }
  }

  void _showAutoFlipSettings() {
    final settings = ref.read(autoFlipProvider);
    final enabled = settings['enabled'] ?? false;
    final duration = settings['duration'] ?? 3.0;

    // Tạo bản sao để làm việc
    bool tempEnabled = enabled;
    double tempDuration = duration;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setState) {
            return AlertDialog(
              title: const Row(
                children: [
                  Icon(Icons.timer, color: Colors.blue),
                  SizedBox(width: 8),
                  Text('Auto-Flip Settings'),
                ],
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Enable/Disable
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(
                      color: tempEnabled
                          ? Colors.green.shade50
                          : Colors.grey.shade50,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color:
                            tempEnabled ? Colors.green : Colors.grey.shade300,
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            const SizedBox(width: 8),
                            Icon(
                              tempEnabled
                                  ? Icons.play_circle
                                  : Icons.pause_circle,
                              color: tempEnabled ? Colors.green : Colors.grey,
                            ),
                            const SizedBox(width: 12),
                            Text(
                              tempEnabled ? 'Auto-Flip: ON' : 'Auto-Flip: OFF',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: tempEnabled ? Colors.green : Colors.grey,
                              ),
                            ),
                          ],
                        ),
                        Switch(
                          value: tempEnabled,
                          onChanged: (value) {
                            setState(() {
                              tempEnabled = value;
                              // Nếu bật, tự động khởi động
                              if (tempEnabled) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('🔄 Auto-flip enabled'),
                                    duration: Duration(seconds: 1),
                                  ),
                                );
                              }
                            });
                          },
                          activeTrackColor: Colors.deepPurple,
                          activeThumbColor: Colors.deepPurple.shade700,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Duration slider
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Flip Interval:',
                            style: TextStyle(fontWeight: FontWeight.w500),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 4),
                            decoration: BoxDecoration(
                              color: tempEnabled
                                  ? Colors.blue.shade50
                                  : Colors.grey.shade200,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              '${tempDuration.toStringAsFixed(1)}s',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: tempEnabled ? Colors.blue : Colors.grey,
                              ),
                            ),
                          ),
                        ],
                      ),
                      Slider(
                        value: tempDuration,
                        min: 0.5,
                        max: 10.0,
                        divisions: 19,
                        label: '${tempDuration.toStringAsFixed(1)}s',
                        onChanged: tempEnabled
                            ? (value) {
                                setState(() {
                                  tempDuration = value;
                                });
                              }
                            : null,
                        activeColor: tempEnabled ? Colors.blue : Colors.grey,
                        inactiveColor: Colors.grey.shade300,
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            '0.5s',
                            style: TextStyle(
                              fontSize: 12,
                              color: tempEnabled
                                  ? Colors.grey.shade600
                                  : Colors.grey.shade400,
                            ),
                          ),
                          Text(
                            '10s',
                            style: TextStyle(
                              fontSize: 12,
                              color: tempEnabled
                                  ? Colors.grey.shade600
                                  : Colors.grey.shade400,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),

                  if (tempEnabled) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.blue.shade50,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Row(
                        children: [
                          Icon(Icons.info_outline,
                              size: 16, color: Colors.blue),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Cards will auto-flip and advance to next card',
                              style:
                                  TextStyle(fontSize: 12, color: Colors.blue),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: () {
                    // Lưu settings
                    final newSettings = {
                      'enabled': tempEnabled,
                      'duration': tempDuration,
                    };
                    ref.read(autoFlipProvider.notifier).state = newSettings;

                    if (tempEnabled) {
                      _startAutoFlip();
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                              '✅ Auto-flip started (${tempDuration.toStringAsFixed(1)}s)'),
                          backgroundColor: Colors.green,
                          duration: const Duration(seconds: 2),
                        ),
                      );
                    } else {
                      _stopAutoFlip();
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('⏹️ Auto-flip stopped'),
                          backgroundColor: Colors.orange,
                          duration: const Duration(seconds: 1),
                        ),
                      );
                    }

                    Navigator.pop(context);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: tempEnabled ? Colors.green : Colors.grey,
                  ),
                  child: Text(tempEnabled ? 'Start Auto-Flip' : 'Apply'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  // ==================== TTS FUNCTIONS ====================

  Future<void> _speakText(String text, String language) async {
    try {
      if (text.isEmpty) return;

      await _stopTts();

      setState(() {
        _isTtsPlaying = true;
      });
      ref.read(isTtsPlayingProvider.notifier).state = true;

      final langCode = _languageCodes[language] ?? 'ja-JP';
      print('🔊 Setting language to: $langCode');
      await _flutterTts.setLanguage(langCode);
      _currentLanguage = language;

      await Future.delayed(const Duration(milliseconds: 100));

      print('🔊 Speaking: "$text" in $langCode');
      final result = await _flutterTts.speak(text);

      if (result == 1) {
        print('✅ TTS speaking successfully');
      } else {
        print('⚠️ TTS speak returned: $result');
      }

      _flutterTts.setCompletionHandler(() {
        setState(() {
          _isTtsPlaying = false;
        });
        ref.read(isTtsPlayingProvider.notifier).state = false;
        print('✅ TTS completed');
      });

      _flutterTts.setErrorHandler((error) {
        setState(() {
          _isTtsPlaying = false;
        });
        ref.read(isTtsPlayingProvider.notifier).state = false;
        print('❌ TTS error: $error');
      });
    } catch (e) {
      print('❌ Error speaking text: $e');
      setState(() {
        _isTtsPlaying = false;
      });
      ref.read(isTtsPlayingProvider.notifier).state = false;
    }
  }

  Future<void> _speakCard(Flashcard card, String language) async {
    if (_isTtsPlaying) {
      await _stopTts();
    }

    // Chọn text theo ngôn ngữ
    String? textToSpeak;
    switch (language) {
      case 'ja':
        textToSpeak = card.jpKanji ?? card.jpReading;
        break;
      case 'en':
        textToSpeak = card.english;
        break;
      case 'vi':
        textToSpeak = card.vietnamese;
        break;
      case 'zh':
        textToSpeak = card.cnCharacter ?? card.cnPinyin;
        break;
      default:
        textToSpeak = card.vietnamese;
    }

    if (textToSpeak == null || textToSpeak.isEmpty) {
      print('⚠️ No text to speak for language $language');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('⚠️ No text available to pronounce'),
            duration: Duration(seconds: 1),
          ),
        );
      }
      return;
    }

    try {
      if (mounted) setState(() => _isTtsPlaying = true);

      // Set language tương ứng
      final langCode = _languageCodes[language] ?? 'ja-JP';
      await _flutterTts.stop(); // dừng cái cũ
      await _flutterTts.setLanguage(langCode);

      print('🔊 Speaking ($langCode): $textToSpeak');
      final result = await _flutterTts.speak(textToSpeak);
      print('🔊 TTS result: $result (1=success, 0=fail)');

      if (result != 1) {
        // Nếu speak fail, reset state
        if (mounted) setState(() => _isTtsPlaying = false);
      }
    } catch (e) {
      print('❌ Error speaking: $e');
      if (mounted) setState(() => _isTtsPlaying = false);
    }
  }

  Future<void> _stopTts() async {
  try {
    await _flutterTts.stop();
    if (mounted) setState(() => _isTtsPlaying = false);
    print('⏹️ TTS stopped');
  } catch (e) {
    print('❌ Error stopping TTS: $e');
  }
}

  void _showTtsSettings() {
    final settings = ref.read(ttsProvider);
    final enabled = settings['enabled'] ?? true;
    final autoPlay = settings['autoPlay'] ?? false;
    final currentLanguage = settings['language'] ?? 'ja';

    // Tạo bản sao để làm việc
    bool tempEnabled = enabled;
    bool tempAutoPlay = autoPlay;
    String tempLanguage = currentLanguage;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setState) {
            return AlertDialog(
              title: const Row(
                children: [
                  Icon(Icons.volume_up, color: Colors.blue),
                  SizedBox(width: 8),
                  Text('TTS Settings'),
                ],
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Enable/Disable
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Enable TTS'),
                      Switch(
                        value: tempEnabled,
                        onChanged: (value) {
                          setState(() {
                            tempEnabled = value;
                          });
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),

                  // Auto-play
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Auto-play on flip'),
                      Switch(
                        value: tempAutoPlay,
                        onChanged: tempEnabled
                            ? (value) {
                                setState(() {
                                  tempAutoPlay = value;
                                });
                              }
                            : null,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),

                  // Language selector
                  DropdownButtonFormField<String>(
                    value: tempLanguage,
                    decoration: const InputDecoration(
                      labelText: 'Language',
                      border: OutlineInputBorder(),
                    ),
                    items: _languageLabels.entries.map((entry) {
                      return DropdownMenuItem(
                        value: entry.key,
                        child: Text(entry.value),
                      );
                    }).toList(),
                    onChanged: tempEnabled
                        ? (value) {
                            setState(() {
                              tempLanguage = value!;
                            });
                          }
                        : null,
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: () {
                    // Lưu settings
                    final newSettings = {
                      'enabled': tempEnabled,
                      'autoPlay': tempAutoPlay,
                      'language': tempLanguage,
                    };
                    ref.read(ttsProvider.notifier).state = newSettings;

                    // Test TTS với ngôn ngữ đã chọn
                    if (tempEnabled && _currentCards.isNotEmpty) {
                      _speakCard(_currentCards[_currentIndex], tempLanguage);
                    }

                    Navigator.pop(context);
                  },
                  child: const Text('Apply'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  // ==================== SRS FUNCTIONS ====================

  // ==================== SRS FUNCTIONS ====================

  Future<void> _updateSrsStatus(String cardId, String difficulty) async {
    try {
      print('🔄 Updating SRS for card $cardId with difficulty: $difficulty');

      final localDb = LocalDatabase();
      final allCards = await localDb.getAllFlashcards();
      final cardIndex = allCards.indexWhere((c) => c.id == cardId);

      if (cardIndex == -1) {
        print('❌ Card not found');
        return;
      }

      final card = allCards[cardIndex];

      // SM-2 Algorithm với 4 mức
      // again: 0, hard: 1, good: 3, easy: 5
      double quality = 0;
      switch (difficulty) {
        case 'again':
          quality = 0;
          break;
        case 'hard':
          quality = 1;
          break;
        case 'good':
          quality = 3;
          break;
        case 'easy':
          quality = 5;
          break;
      }

      // Tính toán interval và ease factor
      int newInterval = card.interval ?? 1;
      double newEaseFactor = card.easeFactor ?? 2.5;

      if (quality == 0) {
        // Again: reset về 0
        newInterval = 0;
        newEaseFactor = 2.5;
      } else {
        // Cập nhật ease factor
        newEaseFactor = newEaseFactor +
            (0.1 - (5 - quality) * (0.08 + (5 - quality) * 0.02));
        if (newEaseFactor < 1.3) newEaseFactor = 1.3;

        // Cập nhật interval
        if (quality >= 3) {
          // Trả lời đúng
          if (newInterval == 0) {
            newInterval = 1;
          } else if (newInterval == 1) {
            newInterval = 6;
          } else {
            newInterval = (newInterval * newEaseFactor).round();
          }
        } else {
          // Trả lời sai (hard)
          if (newInterval == 0) {
            newInterval = 1;
          } else {
            newInterval = 1;
            newEaseFactor = 2.5;
          }
        }
      }

      // Tính ngày review tiếp theo
      final now = DateTime.now();
      final nextReview =
          newInterval == 0 ? now : now.add(Duration(days: newInterval));

      // Cập nhật card
      final updatedCard = card.copyWith(
        interval: newInterval,
        easeFactor: newEaseFactor,
        nextReview: nextReview,
        studyStatus: _getStudyStatusFromQuality(quality),
      );

      await localDb.updateFlashcard(updatedCard);
      print('✅ SRS updated: interval=$newInterval, ease=$newEaseFactor');

      // Cập nhật danh sách hiển thị
      final displayIndex = _displayCards.indexWhere((c) => c.id == cardId);
      if (displayIndex != -1) {
        setState(() {
          _displayCards[displayIndex] = updatedCard;
        });
      }

      // Cập nhật review queue
      await _loadReviewQueue();

      // Chuyển sang thẻ tiếp theo
      if (_currentIndex < _currentCards.length - 1) {
        _pageController.nextPage(
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeInOut,
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('🎉 You completed all cards!'),
            backgroundColor: Colors.green,
            duration: Duration(seconds: 2),
          ),
        );
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('✅ SRS updated: ${_getDifficultyLabel(difficulty)}'),
            backgroundColor: Colors.green,
            duration: const Duration(seconds: 1),
          ),
        );
      }
    } catch (e) {
      print('❌ Error updating SRS: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('❌ Failed to update SRS'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  String _getDifficultyLabel(String difficulty) {
    switch (difficulty) {
      case 'again':
        return '🔄 Again';
      case 'hard':
        return '🔴 Hard';
      case 'good':
        return '🟡 Good';
      case 'easy':
        return '🟢 Easy';
      default:
        return difficulty;
    }
  }

  String _getStudyStatusFromQuality(double quality) {
    // easy (5) -> mastered
    if (quality >= 5) return 'mastered';
    // good (3) -> reviewing
    if (quality >= 3) return 'reviewing';
    // hard (1) -> learning
    if (quality >= 1) return 'learning';
    // again (0) -> new
    return 'new';
  }

  Future<void> _loadReviewQueue() async {
    try {
      final localDb = LocalDatabase();
      final allCards = await localDb.getAllFlashcards();
      final now = DateTime.now();

      // Lọc các card cần review (nextReview <= now)
      final reviewCards = allCards
          .where((c) => c.nextReview != null && c.nextReview!.isBefore(now))
          .toList();

      ref.read(reviewQueueProvider.notifier).state = reviewCards;
      print('📚 Review queue: ${reviewCards.length} cards');
    } catch (e) {
      print('❌ Error loading review queue: $e');
    }
  }

  void _showSrsDialog(Flashcard card) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        return AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.assessment, color: Colors.purple),
              SizedBox(width: 8),
              Text('How well did you know?'),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Rate your recall of this card:',
                style: TextStyle(fontSize: 16),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _buildSrsButton(
                    label: 'Hard',
                    icon: Icons.sentiment_very_dissatisfied,
                    color: Colors.red,
                    onTap: () {
                      Navigator.pop(context);
                      _updateSrsStatus(card.id, 'hard');
                    },
                  ),
                  _buildSrsButton(
                    label: 'Medium',
                    icon: Icons.sentiment_neutral,
                    color: Colors.orange,
                    onTap: () {
                      Navigator.pop(context);
                      _updateSrsStatus(card.id, 'medium');
                    },
                  ),
                  _buildSrsButton(
                    label: 'Easy',
                    icon: Icons.sentiment_very_satisfied,
                    color: Colors.green,
                    onTap: () {
                      Navigator.pop(context);
                      _updateSrsStatus(card.id, 'easy');
                    },
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                'Current SRS: ${_getSrsInfo(card)}',
                style: const TextStyle(fontSize: 12, color: Colors.grey),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Skip'),
            ),
          ],
        );
      },
    );
  }

  String _getSrsInfo(Flashcard card) {
    final interval = card.interval ?? 1;
    final ease = card.easeFactor ?? 2.5;
    final nextReview = card.nextReview != null
        ? '${card.nextReview!.difference(DateTime.now()).inDays}d'
        : 'N/A';
    return 'Interval: ${interval}d | Ease: ${ease.toStringAsFixed(2)} | Next: $nextReview';
  }

  Widget _buildSrsButton({
    required String label,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: color.withOpacity(0.1),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color, width: 2),
        ),
        child: Column(
          children: [
            Icon(icon, color: color, size: 32),
            const SizedBox(height: 4),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showReviewQueue() {
    final reviewCards = ref.read(reviewQueueProvider);

    if (reviewCards.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('🎉 No cards need review!'),
          backgroundColor: Colors.green,
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }

    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Row(
            children: [
              const Icon(Icons.assignment, color: Colors.orange),
              const SizedBox(width: 8),
              Text('📚 Review Queue (${reviewCards.length})'),
            ],
          ),
          content: SizedBox(
            width: double.maxFinite,
            height: MediaQuery.of(context).size.height * 0.5,
            child: ListView.builder(
              itemCount: reviewCards.length,
              itemBuilder: (context, index) {
                final card = reviewCards[index];
                final days = card.nextReview != null
                    ? card.nextReview!.difference(DateTime.now()).inDays
                    : 0;
                return ListTile(
                  title: Text(card.vietnamese),
                  subtitle: Text(
                    '${card.english ?? ''} | ${card.jpLevel ?? 'N/A'}',
                    style: const TextStyle(fontSize: 12),
                  ),
                  trailing: Text(
                    '${days.abs()}d ago',
                    style: TextStyle(
                      color: Colors.red.shade300,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  onTap: () {
                    Navigator.pop(context);
                    // Đưa đến card này trong study
                    final indexInDisplay =
                        _displayCards.indexWhere((c) => c.id == card.id);
                    if (indexInDisplay != -1) {
                      _pageController.jumpToPage(indexInDisplay);
                    }
                  },
                );
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        );
      },
    );
  }

  void _toggleSrs(bool value) {
    // Kiểm tra mounted
    if (!mounted) return;

    ref.read(srsEnabledProvider.notifier).state = value;
    if (value) {
      _loadReviewQueue();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('🧠 SRS enabled'),
          duration: Duration(seconds: 1),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('⏹️ SRS disabled'),
          duration: Duration(seconds: 1),
        ),
      );
    }
  }

  // ==================== SAVE / LOAD STUDY SETTINGS ====================

  Future<void> _saveAllStudySettings() async {
    // Không kiểm tra mounted ở đây vì hàm này có thể được gọi khi đóng dialog
    try {
      final prefs = await SharedPreferences.getInstance();

      // Lưu tất cả settings
      await prefs.setBool(
          'study_autoFlipEnabled', ref.read(autoFlipEnabledProvider));
      await prefs.setDouble('study_autoFlipFrontDuration',
          ref.read(autoFlipFrontDurationProvider));
      await prefs.setDouble(
          'study_autoFlipBackDuration', ref.read(autoFlipBackDurationProvider));
      await prefs.setBool('study_ttsEnabled', ref.read(ttsEnabledProvider));
      await prefs.setBool('study_ttsAutoPlay', ref.read(ttsAutoPlayProvider));
      await prefs.setString('study_ttsLanguage', ref.read(ttsLanguageProvider));

      final fontSizes = ref.read(fontSizeProvider);
      final fontSizesJson = <String, String>{};
      fontSizes.forEach((key, value) {
        fontSizesJson[key] = value.toString();
      });
      await prefs.setString('study_fontSizes', fontSizesJson.toString());

      await prefs.setInt(
          'study_textAlignment', ref.read(textAlignmentProvider).index);

      // LƯU FRONT FIELDS VÀ BACK FIELDS
      final studySettings = ref.read(studySettingsProvider);
      final frontFields =
          studySettings['frontFields'] as List? ?? ['vietnamese', 'english'];
      final backFields = studySettings['backFields'] as List? ??
          [
            'vietnamese',
            'english',
            'jpKanji',
            'jpReading',
            'jpDetailType',
            'jpLevel',
            'enLevel',
            'cnCharacter',
            'cnPinyin',
            'cnLevel',
            'exampleSentence',
            'contextNote'
          ];

      await prefs.setStringList(
          'study_front_fields', List<String>.from(frontFields));
      await prefs.setStringList(
          'study_back_fields', List<String>.from(backFields));

      print(
          '💾 Saved all study settings: front=${frontFields.length}, back=${backFields.length}');
    } catch (e) {
      print('❌ Error saving study settings: $e');
    }
  }

  Future<void> _loadAllStudySettings() async {
    if (_isDisposed || !mounted) return;

    try {
      final prefs = await SharedPreferences.getInstance();

      // Auto-flip
      final autoFlipEnabled = prefs.getBool('study_autoFlipEnabled');
      if (autoFlipEnabled != null) {
        ref.read(autoFlipEnabledProvider.notifier).state = autoFlipEnabled;
        if (autoFlipEnabled) {
          _startAutoFlip();
        }
      }

      final frontDuration = prefs.getDouble('study_autoFlipFrontDuration');
      if (frontDuration != null) {
        ref.read(autoFlipFrontDurationProvider.notifier).state = frontDuration;
        _autoFlipFrontDuration = frontDuration;
      }

      final backDuration = prefs.getDouble('study_autoFlipBackDuration');
      if (backDuration != null) {
        ref.read(autoFlipBackDurationProvider.notifier).state = backDuration;
        _autoFlipBackDuration = backDuration;
      }

      // TTS
      final ttsEnabled = prefs.getBool('study_ttsEnabled');
      if (ttsEnabled != null) {
        ref.read(ttsEnabledProvider.notifier).state = ttsEnabled;
      }

      final ttsAutoPlay = prefs.getBool('study_ttsAutoPlay');
      if (ttsAutoPlay != null) {
        ref.read(ttsAutoPlayProvider.notifier).state = ttsAutoPlay;
      }

      final ttsLanguage = prefs.getString('study_ttsLanguage');
      if (ttsLanguage != null && ttsLanguage.isNotEmpty) {
        ref.read(ttsLanguageProvider.notifier).state = ttsLanguage;
      }

      // Font Sizes
      final fontSizesData = prefs.getString('study_fontSizes');
      if (fontSizesData != null && fontSizesData.isNotEmpty) {
        try {
          final Map<String, double> fontSizes = {};
          final cleaned = fontSizesData.replaceAll('{', '').replaceAll('}', '');
          final parts = cleaned.split(', ');
          for (var part in parts) {
            final pair = part.split(': ');
            if (pair.length == 2) {
              final key = pair[0].trim();
              final value = double.tryParse(pair[1].trim()) ?? 16.0;
              fontSizes[key] = value;
            }
          }
          if (fontSizes.isNotEmpty) {
            ref.read(fontSizeProvider.notifier).state = fontSizes;
          }
        } catch (e) {
          print('❌ Error parsing font sizes: $e');
        }
      }

      // Text Alignment
      final alignmentIndex = prefs.getInt('study_textAlignment');
      if (alignmentIndex != null && alignmentIndex < TextAlign.values.length) {
        ref.read(textAlignmentProvider.notifier).state =
            TextAlign.values[alignmentIndex];
      }

      // ⭐ QUAN TRỌNG: LOAD FRONT FIELDS VÀ BACK FIELDS
      final frontFields = prefs.getStringList('study_front_fields');
      final backFields = prefs.getStringList('study_back_fields');

      if (frontFields != null && backFields != null) {
        final studySettings = {
          'frontFields': frontFields,
          'backFields': backFields,
        };
        ref.read(studySettingsProvider.notifier).state = studySettings;
        print(
            '📂 Loaded fields: front=${frontFields.length}, back=${backFields.length}');
      } else {
        // Nếu chưa có, set default
        final defaultSettings = {
          'frontFields': ['vietnamese', 'english'],
          'backFields': [
            'vietnamese',
            'english',
            'jpKanji',
            'jpReading',
            'jpDetailType',
            'jpLevel',
            'enLevel',
            'cnCharacter',
            'cnPinyin',
            'cnLevel',
            'exampleSentence',
            'contextNote'
          ],
        };
        ref.read(studySettingsProvider.notifier).state = defaultSettings;
      }

      print('📂 Loaded all study settings');
    } catch (e) {
      print('❌ Error loading study settings: $e');
    }
  }

  // SRS Button trong thẻ (dùng cho cả front và back)
  Widget _buildSRSButtonInCard({
    required String label,
    required Color color,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    final isMobile = MediaQuery.of(context).size.width < 600;

    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: isMobile ? 6 : 10,
          vertical: isMobile ? 4 : 6,
        ),
        decoration: BoxDecoration(
          color: color.withOpacity(isDarkMode ? 0.2 : 0.1),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: color.withOpacity(0.5),
            width: 1.5,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: isMobile ? 14 : 18, color: color),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: isMobile ? 10 : 12,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Trong study_page.dart, thêm hàm sync khi thay đổi status
  Future<void> _syncStatusToServer(String cardId, String newStatus) async {
    final authState = ref.read(authNotifierProvider);

    // Chỉ sync khi đã đăng nhập
    if (!authState.isAuthenticated) return;

    try {
      final supabaseSource = SupabaseSource();
      await supabaseSource.syncStudyStatus(cardId, newStatus);
      print('✅ Synced status to server: $cardId -> $newStatus');
    } catch (e) {
      print('❌ Failed to sync to server: $e');
    }
  }
}
