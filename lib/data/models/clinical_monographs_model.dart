// GENERATED CODE - DO NOT MODIFY BY HAND.
// Source table: clinical_monographs

class ClinicalMonographsModel {
  final String id;
  final String activeIngredientName;
  final String? pharmacologicalClass;
  final String? indications;
  final String? contraindications;
  final String? sideEffects;
  final String? interactions;
  final DateTime? createdAt;

  const ClinicalMonographsModel({
    required this.id,
    required this.activeIngredientName,
    this.pharmacologicalClass,
    this.indications,
    this.contraindications,
    this.sideEffects,
    this.interactions,
    this.createdAt,
  });

  factory ClinicalMonographsModel.fromJson(
    Map<String, dynamic> json,
  ) {
    return ClinicalMonographsModel(
      id: json['id'] as String,
      activeIngredientName: json['active_ingredient_name'] as String,
      pharmacologicalClass: json['pharmacological_class'] as String?,
      indications: json['indications'] as String?,
      contraindications: json['contraindications'] as String?,
      sideEffects: json['side_effects'] as String?,
      interactions: json['interactions'] as String?,
      createdAt: json['created_at'] == null ? null : DateTime.parse(json['created_at'] as String),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'active_ingredient_name': activeIngredientName,
      'pharmacological_class': pharmacologicalClass,
      'indications': indications,
      'contraindications': contraindications,
      'side_effects': sideEffects,
      'interactions': interactions,
      'created_at': createdAt?.toIso8601String(),
    };
  }

  Map<String, dynamic> toInsertJson({
    bool includeId = false,
  }) {
    final json = <String, dynamic>{};
    if (includeId) {
      json['id'] = id;
    }
    json['active_ingredient_name'] = activeIngredientName;
    if (pharmacologicalClass != null) {
      json['pharmacological_class'] = pharmacologicalClass;
    }
    if (indications != null) {
      json['indications'] = indications;
    }
    if (contraindications != null) {
      json['contraindications'] = contraindications;
    }
    if (sideEffects != null) {
      json['side_effects'] = sideEffects;
    }
    if (interactions != null) {
      json['interactions'] = interactions;
    }
    if (createdAt != null) {
      json['created_at'] = createdAt?.toIso8601String();
    }
    return json;
  }

  Map<String, dynamic> toUpdateJson({
    bool includeNulls = true,
  }) {
    final json = <String, dynamic>{};
    json['active_ingredient_name'] = activeIngredientName;
    if (includeNulls || pharmacologicalClass != null) {
      json['pharmacological_class'] = pharmacologicalClass;
    }
    if (includeNulls || indications != null) {
      json['indications'] = indications;
    }
    if (includeNulls || contraindications != null) {
      json['contraindications'] = contraindications;
    }
    if (includeNulls || sideEffects != null) {
      json['side_effects'] = sideEffects;
    }
    if (includeNulls || interactions != null) {
      json['interactions'] = interactions;
    }
    if (includeNulls || createdAt != null) {
      json['created_at'] = createdAt?.toIso8601String();
    }
    return json;
  }

  ClinicalMonographsModel copyWith({
    Object? id = _unset,
    Object? activeIngredientName = _unset,
    Object? pharmacologicalClass = _unset,
    Object? indications = _unset,
    Object? contraindications = _unset,
    Object? sideEffects = _unset,
    Object? interactions = _unset,
    Object? createdAt = _unset,
  }) {
    return ClinicalMonographsModel(
      id: id == _unset ? this.id : id as String,
      activeIngredientName: activeIngredientName == _unset ? this.activeIngredientName : activeIngredientName as String,
      pharmacologicalClass: pharmacologicalClass == _unset ? this.pharmacologicalClass : pharmacologicalClass as String?,
      indications: indications == _unset ? this.indications : indications as String?,
      contraindications: contraindications == _unset ? this.contraindications : contraindications as String?,
      sideEffects: sideEffects == _unset ? this.sideEffects : sideEffects as String?,
      interactions: interactions == _unset ? this.interactions : interactions as String?,
      createdAt: createdAt == _unset ? this.createdAt : createdAt as DateTime?,
    );
  }

  static const _unset = Object();
}
