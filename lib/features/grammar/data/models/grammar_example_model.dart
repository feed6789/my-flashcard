class GrammarExample {
  final int id;
  final String grammarId;
  final String jp;
  final String? reading;
  final String? vi;
  final String? en;
  final String? note;
  final String? difficulty;
  final String? exampleType;
  final int sortOrder;

  GrammarExample({
    required this.id,
    required this.grammarId,
    required this.jp,
    this.reading,
    this.vi,
    this.en,
    this.note,
    this.difficulty,
    this.exampleType,
    this.sortOrder = 0,
  });

  factory GrammarExample.fromJson(Map<String, dynamic> json) {
    return GrammarExample(
      id: json['id'] is int ? json['id'] : int.tryParse(json['id']?.toString() ?? '') ?? 0,
      grammarId: json['grammar_id']?.toString() ?? '',
      jp: json['jp'] ?? '',
      reading: json['reading'],
      vi: json['vi'],
      en: json['en'],
      note: json['note'],
      difficulty: json['difficulty'],
      exampleType: json['example_type'],
      sortOrder: json['sort_order'] is int ? json['sort_order'] : 0,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'grammar_id': grammarId,
      'jp': jp,
      'reading': reading,
      'vi': vi,
      'en': en,
      'note': note,
      'difficulty': difficulty,
      'example_type': exampleType,
      'sort_order': sortOrder,
    };
  }
}