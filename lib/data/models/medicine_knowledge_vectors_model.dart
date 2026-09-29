// GENERATED CODE - DO NOT MODIFY BY HAND.
// Source table: medicine_knowledge_vectors

class MedicineKnowledgeVectorsModel {
  final String id;
  final String? monographId;
  final String? sectionName;
  final String chunkText;
  final dynamic? embedding;
  final DateTime? createdAt;

  const MedicineKnowledgeVectorsModel({
    required this.id,
    this.monographId,
    this.sectionName,
    required this.chunkText,
    this.embedding,
    this.createdAt,
  });

  factory MedicineKnowledgeVectorsModel.fromJson(
    Map<String, dynamic> json,
  ) {
    return MedicineKnowledgeVectorsModel(
      id: json['id'] as String,
      monographId: json['monograph_id'] as String?,
      sectionName: json['section_name'] as String?,
      chunkText: json['chunk_text'] as String,
      embedding: json['embedding'],
      createdAt: json['created_at'] == null ? null : DateTime.parse(json['created_at'] as String),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'monograph_id': monographId,
      'section_name': sectionName,
      'chunk_text': chunkText,
      'embedding': embedding,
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
    if (monographId != null) {
      json['monograph_id'] = monographId;
    }
    if (sectionName != null) {
      json['section_name'] = sectionName;
    }
    json['chunk_text'] = chunkText;
    if (embedding != null) {
      json['embedding'] = embedding;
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
    if (includeNulls || monographId != null) {
      json['monograph_id'] = monographId;
    }
    if (includeNulls || sectionName != null) {
      json['section_name'] = sectionName;
    }
    json['chunk_text'] = chunkText;
    if (includeNulls || embedding != null) {
      json['embedding'] = embedding;
    }
    if (includeNulls || createdAt != null) {
      json['created_at'] = createdAt?.toIso8601String();
    }
    return json;
  }

  MedicineKnowledgeVectorsModel copyWith({
    Object? id = _unset,
    Object? monographId = _unset,
    Object? sectionName = _unset,
    Object? chunkText = _unset,
    Object? embedding = _unset,
    Object? createdAt = _unset,
  }) {
    return MedicineKnowledgeVectorsModel(
      id: id == _unset ? this.id : id as String,
      monographId: monographId == _unset ? this.monographId : monographId as String?,
      sectionName: sectionName == _unset ? this.sectionName : sectionName as String?,
      chunkText: chunkText == _unset ? this.chunkText : chunkText as String,
      embedding: embedding == _unset ? this.embedding : embedding as dynamic?,
      createdAt: createdAt == _unset ? this.createdAt : createdAt as DateTime?,
    );
  }

  static const _unset = Object();
}
