class MedicalEntry {
  final String name;
  final String? severity;

  const MedicalEntry({required this.name, this.severity});

  factory MedicalEntry.fromJson(Object? value) {
    if (value is String) return MedicalEntry(name: value.trim());
    if (value is Map) {
      final name = (value['name'] ?? value['agent'] ?? '').toString().trim();
      final severity = (value['severity'] ?? '').toString().trim();
      return MedicalEntry(
        name: name,
        severity: severity.isEmpty ? null : severity,
      );
    }
    return const MedicalEntry(name: '');
  }

  Map<String, dynamic> toJson({required bool includeSeverity}) => {
    'name': name.trim(),
    if (includeSeverity && severity != null) 'severity': severity,
  };

  MedicalEntry copyWith({
    String? name,
    String? severity,
    bool clearSeverity = false,
  }) {
    return MedicalEntry(
      name: name ?? this.name,
      severity: clearSeverity ? null : severity ?? this.severity,
    );
  }
}

enum BmiStatus {
  underweight,
  normal,
  overweight,
  obesityClassI,
  obesityClassII,
  obesityClassIII,
}

extension BmiStatusLabel on BmiStatus {
  String get label => switch (this) {
    BmiStatus.underweight => 'Thiếu cân',
    BmiStatus.normal => 'Bình thường',
    BmiStatus.overweight => 'Thừa cân',
    BmiStatus.obesityClassI => 'Béo phì độ I',
    BmiStatus.obesityClassII => 'Béo phì độ II',
    BmiStatus.obesityClassIII => 'Béo phì độ III',
  };
}

class HealthRecord {
  final String? id;
  final String? patientName;
  final DateTime? dateOfBirth;
  final String? gender;
  final String? bloodType;
  final double? heightCm;
  final double? weightKg;
  final List<MedicalEntry> allergies;
  final List<MedicalEntry> chronicConditions;
  final Map<String, dynamic> sourceMedicalData;

  const HealthRecord({
    this.id,
    this.patientName,
    this.dateOfBirth,
    this.gender,
    this.bloodType,
    this.heightCm,
    this.weightKg,
    this.allergies = const [],
    this.chronicConditions = const [],
    this.sourceMedicalData = const {},
  });

  factory HealthRecord.fromDatabaseJson(Map<String, dynamic> json) {
    final medical = Map<String, dynamic>.from(
      (json['medical_data'] as Map?) ?? const <String, dynamic>{},
    );
    final chronic = _entries(medical['chronic_conditions']);
    final chronicNames = chronic
        .map((entry) => entry.name.toLowerCase())
        .toSet();
    return HealthRecord(
      id: json['id'] as String?,
      patientName: _text(json['patient_name'] ?? json['full_name']),
      dateOfBirth: _date(json['date_of_birth']),
      gender: _text(json['gender']),
      bloodType: _text(json['blood_type']),
      heightCm: _number(json['height_cm']),
      weightKg: _number(json['weight_kg']),
      allergies: _entries(medical['allergies']),
      chronicConditions: [
        ...chronic,
        for (final entry in _entries(medical['chronic']))
          if (chronicNames.add(entry.name.toLowerCase())) entry,
      ],
      sourceMedicalData: medical,
    );
  }

  double? get bmi {
    if (heightCm == null ||
        weightKg == null ||
        heightCm! <= 0 ||
        weightKg! <= 0) {
      return null;
    }
    final metres = heightCm! / 100;
    return weightKg! / (metres * metres);
  }

  BmiStatus? get bmiStatus {
    final value = bmi;
    if (value == null) return null;
    if (value < 18.5) return BmiStatus.underweight;
    if (value < 25) return BmiStatus.normal;
    if (value < 30) return BmiStatus.overweight;
    if (value < 35) return BmiStatus.obesityClassI;
    if (value < 40) return BmiStatus.obesityClassII;
    return BmiStatus.obesityClassIII;
  }

  Map<String, dynamic> toUpsertJson(String userId) {
    final medical = Map<String, dynamic>.from(sourceMedicalData)
      ..remove('chronic')
      ..['allergies'] = [
        for (final item in allergies) item.toJson(includeSeverity: true),
      ]
      ..['chronic_conditions'] = [
        for (final item in chronicConditions)
          item.toJson(includeSeverity: false),
      ];
    return {
      'user_id': userId,
      'blood_type': _text(bloodType),
      'height_cm': heightCm,
      'weight_kg': weightKg,
      'medical_data': medical,
    };
  }

  HealthRecord copyWith({
    Object? id = _unset,
    Object? patientName = _unset,
    Object? dateOfBirth = _unset,
    Object? gender = _unset,
    Object? bloodType = _unset,
    Object? heightCm = _unset,
    Object? weightKg = _unset,
    List<MedicalEntry>? allergies,
    List<MedicalEntry>? chronicConditions,
    Map<String, dynamic>? sourceMedicalData,
  }) {
    return HealthRecord(
      id: id == _unset ? this.id : id as String?,
      patientName: patientName == _unset
          ? this.patientName
          : _text(patientName),
      dateOfBirth: dateOfBirth == _unset
          ? this.dateOfBirth
          : dateOfBirth as DateTime?,
      gender: gender == _unset ? this.gender : _text(gender),
      bloodType: bloodType == _unset ? this.bloodType : _text(bloodType),
      heightCm: heightCm == _unset ? this.heightCm : heightCm as double?,
      weightKg: weightKg == _unset ? this.weightKg : weightKg as double?,
      allergies: allergies ?? this.allergies,
      chronicConditions: chronicConditions ?? this.chronicConditions,
      sourceMedicalData: sourceMedicalData ?? this.sourceMedicalData,
    );
  }

  static List<MedicalEntry> _entries(Object? value) {
    if (value is! List) return const [];
    return value
        .map(MedicalEntry.fromJson)
        .where((entry) => entry.name.isNotEmpty)
        .toList(growable: false);
  }

  static double? _number(Object? value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '');
  }

  static DateTime? _date(Object? value) {
    if (value is DateTime) return value;
    return DateTime.tryParse(value?.toString() ?? '');
  }

  static String? _text(Object? value) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? null : text;
  }

  static const _unset = Object();
}
