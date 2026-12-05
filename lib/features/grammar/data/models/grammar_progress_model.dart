class GrammarProgress {
  final String id;
  final String userId;
  final String grammarId;
  final String studyStatus;
  final int srsInterval;
  final double srsEaseFactor;
  final DateTime? srsNextReview;
  final DateTime? forceDowngradeAt;
  final DateTime? updatedAt;
  final DateTime? createdAt;

  GrammarProgress({
    required this.id,
    required this.userId,
    required this.grammarId,
    required this.studyStatus,
    required this.srsInterval,
    required this.srsEaseFactor,
    this.srsNextReview,
    this.forceDowngradeAt,
    this.updatedAt,
    this.createdAt,
  });

  factory GrammarProgress.fromJson(Map<String, dynamic> json) {
    return GrammarProgress(
      id: json['id']?.toString() ?? '',
      userId: json['user_id']?.toString() ?? '',
      grammarId: json['grammar_id']?.toString() ?? '',
      studyStatus: json['study_status'] ?? 'new',
      srsInterval: (json['srs_interval'] as num?)?.toInt() ?? 0,
      srsEaseFactor: (json['srs_ease_factor'] as num?)?.toDouble() ?? 2.5,
      srsNextReview: json['srs_next_review'] != null
          ? DateTime.tryParse(json['srs_next_review'].toString()) : null,
      forceDowngradeAt: json['force_downgrade_at'] != null
          ? DateTime.tryParse(json['force_downgrade_at'].toString()) : null,
      updatedAt: json['updated_at'] != null
          ? DateTime.tryParse(json['updated_at'].toString()) : null,
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString()) : null,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'user_id': userId,
    'grammar_id': grammarId,
    'study_status': studyStatus,
    'srs_interval': srsInterval,
    'srs_ease_factor': srsEaseFactor,
    'srs_next_review': srsNextReview?.toUtc().toIso8601String(),
    'force_downgrade_at': forceDowngradeAt?.toUtc().toIso8601String(),
    'updated_at': updatedAt?.toUtc().toIso8601String(),
    'created_at': createdAt?.toUtc().toIso8601String(),
  };

  GrammarProgress copyWith({
    String? id,
    String? userId,
    String? grammarId,
    String? studyStatus,
    int? srsInterval,
    double? srsEaseFactor,
    DateTime? srsNextReview,
    DateTime? forceDowngradeAt,
    DateTime? updatedAt,
    DateTime? createdAt,
    bool clearForceDowngrade = false,
  }) {
    return GrammarProgress(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      grammarId: grammarId ?? this.grammarId,
      studyStatus: studyStatus ?? this.studyStatus,
      srsInterval: srsInterval ?? this.srsInterval,
      srsEaseFactor: srsEaseFactor ?? this.srsEaseFactor,
      srsNextReview: srsNextReview ?? this.srsNextReview,
      forceDowngradeAt: clearForceDowngrade
          ? null : (forceDowngradeAt ?? this.forceDowngradeAt),
      updatedAt: updatedAt ?? this.updatedAt,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}