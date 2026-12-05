class Grammar {
  final String grammarId;
  final String? jlptLevel;
  final String? deckLesson;
  final String? complexity;
  final String? register;
  final String grammarPattern;
  final String? meaningVi;
  final String? meaningEn;
  final String? connectionRules;
  final String? usageAndNuance;
  final String? applicationNotes;
  final String? similarGrammar;
  final String? tags;
  final String? examples;
  final String? sourceNote;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  Grammar({
    required this.grammarId,
    this.jlptLevel,
    this.deckLesson,
    this.complexity,
    this.register,
    required this.grammarPattern,
    this.meaningVi,
    this.meaningEn,
    this.connectionRules,
    this.usageAndNuance,
    this.applicationNotes,
    this.similarGrammar,
    this.tags,
    this.examples,
    this.sourceNote,
    this.createdAt,
    this.updatedAt,
  });

  factory Grammar.fromJson(Map<String, dynamic> json) {
    return Grammar(
      grammarId: json['grammar_id']?.toString() ?? '',
      jlptLevel: json['jlpt_level'],
      deckLesson: json['deck_lesson'],
      complexity: json['complexity'],
      register: json['register'],
      grammarPattern: json['grammar_pattern'] ?? '',
      meaningVi: json['meaning_vi'],
      meaningEn: json['meaning_en'],
      connectionRules: json['connection_rules'],
      usageAndNuance: json['usage_and_nuance'],
      applicationNotes: json['application_notes'],
      similarGrammar: json['similar_grammar'],
      tags: json['tags'],
      examples: json['examples'],
      sourceNote: json['source_note'],
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString())
          : null,
      updatedAt: json['updated_at'] != null
          ? DateTime.tryParse(json['updated_at'].toString())
          : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'grammar_id': grammarId,
      'jlpt_level': jlptLevel,
      'deck_lesson': deckLesson,
      'complexity': complexity,
      'register': register,
      'grammar_pattern': grammarPattern,
      'meaning_vi': meaningVi,
      'meaning_en': meaningEn,
      'connection_rules': connectionRules,
      'usage_and_nuance': usageAndNuance,
      'application_notes': applicationNotes,
      'similar_grammar': similarGrammar,
      'tags': tags,
      'examples': examples,
      'source_note': sourceNote,
      'created_at': createdAt?.toIso8601String(),
      'updated_at': updatedAt?.toIso8601String(),
    };
  }

  /// Lấy danh sách tag dạng List
  List<String> get tagList {
    if (tags == null || tags!.isEmpty) return [];
    return tags!.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
  }
}