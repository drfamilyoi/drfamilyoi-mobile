import 'dart:io';

/// Supabase PostgreSQL schema -> Flutter/Dart model generator.
///
/// Usage:
///   dart run tool/generate_models.dart schema.sql lib/data/models
///
/// Optional enum configuration:
///   dart run tool/generate_models.dart schema.sql lib/data/models enum_config.json
///
/// enum_config.json:
/// {
///   "users.role": {
///     "name": "UserRole",
///     "values": ["FAMILY_MEMBER", "FAMILY_HOST", "PHARMACIST", "ADMIN"]
///   },
///   "medication_plans.status": {
///     "name": "MedicationPlanStatus",
///     "values": ["ACTIVE", "COMPLETED", "CANCELLED"]
///   }
/// }
///
/// The generator deliberately does NOT invent enum values from a varchar
/// default. A default such as 'PATIENT' proves only that PATIENT is a
/// possible/default value, not that it is the complete enum domain.

import 'dart:convert';

void main(List<String> args) {
  final schemaPath = args.isNotEmpty ? args[0] : 'database/schema.sql';
  final outputDir = args.length > 1 ? args[1] : 'lib/data/models';
  final enumConfigPath = args.length > 2 ? args[2] : null;

  final schemaFile = File(schemaPath);

  if (!schemaFile.existsSync()) {
    stderr.writeln('Schema file not found: $schemaPath');
    exit(1);
  }

  final enumConfig = enumConfigPath == null
      ? <String, EnumSpec>{}
      : loadEnumConfig(enumConfigPath);

  final schema = schemaFile.readAsStringSync();
  final database = parseSchema(schema);

  if (database.tables.isEmpty) {
    stderr.writeln('No CREATE TABLE statements found.');
    exit(1);
  }

  final output = Directory(outputDir);
  output.createSync(recursive: true);

  final generatedEnums = <String, EnumSpec>{};

  for (final table in database.tables) {
    for (final column in table.columns) {
      final spec = enumConfig[enumKey(table.tableName, column.name)];
      if (spec != null) {
        generatedEnums[spec.name] = spec;
      }
    }
  }

  final enumFile = File('${output.path}/generated_enums.dart');
  if (generatedEnums.isNotEmpty) {
    enumFile.writeAsStringSync(generateEnumsFile(generatedEnums.values));
    print('Generated: ${enumFile.path}');
  } else if (enumFile.existsSync()) {
    enumFile.deleteSync();
  }

  for (final table in database.tables) {
    final fileName = '${table.className.toSnakeCase()}_model.dart';
    final file = File('${output.path}/$fileName');
    file.writeAsStringSync(
      generateModel(
        table,
        enumConfig: enumConfig,
        hasEnums: generatedEnums.isNotEmpty,
      ),
    );
    print('Generated: ${file.path}');
  }

  print('');
  print('Generated ${database.tables.length} model(s).');

  if (enumConfig.isEmpty) {
    print(
      'No enum_config.json supplied; varchar fields remain String to avoid '
      'inventing unsupported enum values.',
    );
  }
}

String enumKey(String table, String column) => '$table.$column';

/// -------------------------------------------------------------------------
/// Schema representation
/// -------------------------------------------------------------------------

class DatabaseSchema {
  final List<TableDefinition> tables;

  DatabaseSchema(this.tables);
}

class TableDefinition {
  final String tableName;
  final String className;
  final List<ColumnDefinition> columns;
  final Set<String> primaryKeys;
  final List<ForeignKeyDefinition> foreignKeys;

  TableDefinition({
    required this.tableName,
    required this.className,
    required this.columns,
    required this.primaryKeys,
    required this.foreignKeys,
  });
}

class ColumnDefinition {
  final String name;
  final String sqlType;
  final bool nullable;
  final bool hasDefault;
  final String? defaultExpression;

  ColumnDefinition({
    required this.name,
    required this.sqlType,
    required this.nullable,
    required this.hasDefault,
    required this.defaultExpression,
  });

  String get dartName => name.toCamelCase();

  String dartType(EnumSpec? enumSpec) {
    if (enumSpec != null) return enumSpec.name;

    final type = normalizedSqlType(sqlType);

    if (type == 'uuid') return 'String';

    if (type == 'character varying' ||
        type == 'varchar' ||
        type == 'character' ||
        type == 'char' ||
        type == 'text' ||
        type == 'citext') {
      return 'String';
    }

    if (type == 'smallint' ||
        type == 'integer' ||
        type == 'bigint' ||
        type == 'smallserial' ||
        type == 'serial' ||
        type == 'bigserial') {
      return 'int';
    }

    if (type == 'numeric' ||
        type == 'decimal' ||
        type == 'real' ||
        type == 'double precision') {
      return 'num';
    }

    if (type == 'boolean' || type == 'bool') {
      return 'bool';
    }

    if (type == 'date' || type.contains('timestamp')) {
      return 'DateTime';
    }

    if (type == 'time' || type.contains('time with') || type.contains('time without')) {
      return 'String';
    }

    if (type == 'json' || type == 'jsonb') {
      return 'Map<String, dynamic>';
    }

    // PostgreSQL extensions such as vector/USER-DEFINED are intentionally
    // kept dynamic unless the project supplies a custom mapping.
    return 'dynamic';
  }

  String dartNullableType(EnumSpec? enumSpec) {
    final type = dartType(enumSpec);
    return nullable ? '$type?' : type;
  }

  bool get isDateTime {
    final type = normalizedSqlType(sqlType);
    return type == 'date' || type.contains('timestamp');
  }

  bool get isJson {
    final type = normalizedSqlType(sqlType);
    return type == 'json' || type == 'jsonb';
  }
}

class ForeignKeyDefinition {
  final String column;
  final String referencedTable;
  final String referencedColumn;

  ForeignKeyDefinition({
    required this.column,
    required this.referencedTable,
    required this.referencedColumn,
  });
}

class EnumSpec {
  final String name;
  final List<String> values;

  EnumSpec({
    required this.name,
    required this.values,
  });

  List<String> get dartValues =>
      values.map(enumValueToDartName).toList(growable: false);
}

/// -------------------------------------------------------------------------
/// Enum config
/// -------------------------------------------------------------------------

Map<String, EnumSpec> loadEnumConfig(String path) {
  final file = File(path);

  if (!file.existsSync()) {
    throw StateError('Enum config not found: $path');
  }

  final decoded = jsonDecode(file.readAsStringSync());

  if (decoded is! Map<String, dynamic>) {
    throw FormatException('Enum config must be a JSON object.');
  }

  final result = <String, EnumSpec>{};

  for (final entry in decoded.entries) {
    final value = entry.value;

    if (value is! Map<String, dynamic>) {
      throw FormatException(
        'Enum config for ${entry.key} must be an object.',
      );
    }

    final name = value['name'];
    final values = value['values'];

    if (name is! String || name.trim().isEmpty) {
      throw FormatException(
        'Enum config for ${entry.key} has an invalid "name".',
      );
    }

    if (values is! List || values.isEmpty || values.any((v) => v is! String)) {
      throw FormatException(
        'Enum config for ${entry.key} must contain a non-empty '
        '"values" string array.',
      );
    }

    result[entry.key] = EnumSpec(
      name: name,
      values: values.cast<String>(),
    );
  }

  return result;
}

String generateEnumsFile(Iterable<EnumSpec> specs) {
  final out = StringBuffer();

  out.writeln('// GENERATED CODE - DO NOT MODIFY BY HAND.');
  out.writeln('// Generated from enum_config.json.');
  out.writeln();

  for (final spec in specs) {
    out.writeln('enum ${spec.name} {');

    for (var i = 0; i < spec.values.length; i++) {
      final value = spec.values[i];
      final dartName = spec.dartValues[i];

      out.writeln("  $dartName('$value'),");
    }

    out.writeln();
    out.writeln('  const ${spec.name}(this.value);');
    out.writeln();
    out.writeln('  final String value;');
    out.writeln();
    out.writeln(
      '  static ${spec.name}? fromValue(String? value) {',
    );
    out.writeln('    if (value == null) return null;');
    out.writeln();
    out.writeln(
      '    for (final item in ${spec.name}.values) {',
    );
    out.writeln('      if (item.value == value) return item;');
    out.writeln('    }');
    out.writeln();
    out.writeln('    return null;');
    out.writeln('  }');
    out.writeln('}');
    out.writeln();
  }

  return out.toString();
}

/// -------------------------------------------------------------------------
/// SQL parser
/// -------------------------------------------------------------------------

DatabaseSchema parseSchema(String schema) {
  final tables = <TableDefinition>[];

  final tableRegex = RegExp(
    r'CREATE\s+TABLE\s+(?:IF\s+NOT\s+EXISTS\s+)?'
    r'(?:(?:public|[a-zA-Z_][a-zA-Z0-9_]*)\.)?'
    r'(?<table>[a-zA-Z_][a-zA-Z0-9_]*)\s*'
    r'\((?<body>.*?)\)\s*;',
    caseSensitive: false,
    multiLine: true,
    dotAll: true,
  );

  for (final match in tableRegex.allMatches(schema)) {
    final tableName = match.namedGroup('table')!;
    final body = match.namedGroup('body')!;

    final definitions = splitSqlDefinitions(body);
    final columns = <ColumnDefinition>[];
    final primaryKeys = <String>{};
    final foreignKeys = <ForeignKeyDefinition>[];

    for (final definition in definitions) {
      final trimmed = definition.trim();
      final upper = trimmed.toUpperCase();

      if (upper.startsWith('CONSTRAINT') ||
          upper.startsWith('PRIMARY KEY') ||
          upper.startsWith('FOREIGN KEY') ||
          upper.startsWith('UNIQUE') ||
          upper.startsWith('CHECK')) {
        final pk = parsePrimaryKey(trimmed);
        if (pk != null) {
          primaryKeys.addAll(pk);
        }

        final fk = parseForeignKey(trimmed);
        if (fk != null) {
          foreignKeys.add(fk);
        }

        continue;
      }

      final column = parseColumn(trimmed);
      if (column != null) {
        columns.add(column);

        if (upper.contains('PRIMARY KEY')) {
          primaryKeys.add(column.name);
        }
      }
    }

    // Primary keys are non-null semantically.
    for (var i = 0; i < columns.length; i++) {
      final column = columns[i];

      if (primaryKeys.contains(column.name) && column.nullable) {
        columns[i] = ColumnDefinition(
          name: column.name,
          sqlType: column.sqlType,
          nullable: false,
          hasDefault: column.hasDefault,
          defaultExpression: column.defaultExpression,
        );
      }
    }

    tables.add(
      TableDefinition(
        tableName: tableName,
        className: tableName.toPascalCase(),
        columns: columns,
        primaryKeys: primaryKeys,
        foreignKeys: foreignKeys,
      ),
    );
  }

  return DatabaseSchema(tables);
}

Set<String>? parsePrimaryKey(String definition) {
  final match = RegExp(
    r'PRIMARY\s+KEY\s*\((.*?)\)',
    caseSensitive: false,
    dotAll: true,
  ).firstMatch(definition);

  if (match == null) return null;

  return match
      .group(1)!
      .split(',')
      .map((e) => e.trim().replaceAll('"', ''))
      .where((e) => e.isNotEmpty)
      .toSet();
}

ForeignKeyDefinition? parseForeignKey(String definition) {
  final match = RegExp(
    r'FOREIGN\s+KEY\s*\(\s*"?([a-zA-Z_][a-zA-Z0-9_]*)"?\s*\)'
    r'\s+REFERENCES\s+'
    r'(?:(?:public)\.)?([a-zA-Z_][a-zA-Z0-9_]*)'
    r'\s*\(\s*"?([a-zA-Z_][a-zA-Z0-9_]*)"?\s*\)',
    caseSensitive: false,
  ).firstMatch(definition);

  if (match == null) return null;

  return ForeignKeyDefinition(
    column: match.group(1)!,
    referencedTable: match.group(2)!,
    referencedColumn: match.group(3)!,
  );
}

ColumnDefinition? parseColumn(String definition) {
  final match = RegExp(
    r'^"?(?<name>[a-zA-Z_][a-zA-Z0-9_]*)"?\s+'
    r'(?<type>'
    r'character\s+varying(?:\s*\(\s*\d+\s*\))?'
    r'|varchar(?:\s*\(\s*\d+\s*\))?'
    r'|character(?:\s*\(\s*\d+\s*\))?'
    r'|char(?:\s*\(\s*\d+\s*\))?'
    r'|timestamp(?:\s*\([^)]*\))?\s+(?:with|without)\s+time\s+zone'
    r'|time(?:\s*\([^)]*\))?\s+(?:with|without)\s+time\s+zone'
    r'|double\s+precision'
    r'|USER-DEFINED'
    r'|[\w]+(?:\s*\[\])?'
    r')'
    r'(?<rest>.*)$',
    caseSensitive: false,
    dotAll: true,
  ).firstMatch(definition);

  if (match == null) return null;

  final name = match.namedGroup('name')!;
  final type = match.namedGroup('type')!;
  final rest = match.namedGroup('rest') ?? '';
  final upperRest = rest.toUpperCase();

  return ColumnDefinition(
    name: name,
    sqlType: type,
    nullable: !upperRest.contains('NOT NULL'),
    hasDefault: upperRest.contains('DEFAULT'),
    defaultExpression: extractDefaultExpression(rest),
  );
}

String? extractDefaultExpression(String rest) {
  final match = RegExp(
    r'\bDEFAULT\s+(.+?)(?=\s+(?:NOT\s+NULL|NULL|PRIMARY\s+KEY|UNIQUE|CHECK|REFERENCES)\b|$)',
    caseSensitive: false,
    dotAll: true,
  ).firstMatch(rest);

  return match?.group(1)?.trim();
}

List<String> splitSqlDefinitions(String input) {
  final result = <String>[];

  var depth = 0;
  var start = 0;
  var inSingleQuote = false;
  var inDoubleQuote = false;

  for (var i = 0; i < input.length; i++) {
    final char = input[i];

    if (char == "'" && !inDoubleQuote) {
      if (i == 0 || input[i - 1] != '\\') {
        inSingleQuote = !inSingleQuote;
      }
      continue;
    }

    if (char == '"' && !inSingleQuote) {
      if (i == 0 || input[i - 1] != '\\') {
        inDoubleQuote = !inDoubleQuote;
      }
      continue;
    }

    if (inSingleQuote || inDoubleQuote) continue;

    if (char == '(') {
      depth++;
    } else if (char == ')') {
      if (depth > 0) depth--;
    } else if (char == ',' && depth == 0) {
      result.add(input.substring(start, i));
      start = i + 1;
    }
  }

  result.add(input.substring(start));
  return result;
}

/// -------------------------------------------------------------------------
/// Model generator
/// -------------------------------------------------------------------------

String generateModel(
  TableDefinition table, {
  required Map<String, EnumSpec> enumConfig,
  required bool hasEnums,
}) {
  final out = StringBuffer();

  out.writeln('// GENERATED CODE - DO NOT MODIFY BY HAND.');
  out.writeln('// Source table: ${table.tableName}');
  out.writeln();

  if (hasEnums) {
    out.writeln("import 'generated_enums.dart';");
    out.writeln();
  }

  out.writeln('class ${table.className}Model {');

  for (final column in table.columns) {
    final enumSpec = enumConfig[enumKey(table.tableName, column.name)];

    out.writeln(
      '  final ${column.dartNullableType(enumSpec)} ${column.dartName};',
    );
  }

  out.writeln();

  // Constructor.
  out.writeln('  const ${table.className}Model({');

  for (final column in table.columns) {
    final enumSpec = enumConfig[enumKey(table.tableName, column.name)];

    // A database default does not make a Dart field nullable. It means
    // callers can omit it from INSERT. The model itself still reflects the
    // database's nullability.
    if (column.nullable) {
      out.writeln('    this.${column.dartName},');
    } else {
      out.writeln('    required this.${column.dartName},');
    }

    // Keep enumSpec referenced to make intent obvious and prevent accidental
    // removal when this section is changed.
    if (enumSpec != null) {}
  }

  out.writeln('  });');
  out.writeln();

  // fromJson.
  out.writeln(
    '  factory ${table.className}Model.fromJson(',
  );
  out.writeln('    Map<String, dynamic> json,');
  out.writeln('  ) {');
  out.writeln('    return ${table.className}Model(');

  for (final column in table.columns) {
    final enumSpec = enumConfig[enumKey(table.tableName, column.name)];

    out.writeln(
      '      ${column.dartName}: ${fromJsonExpression(column, enumSpec)},',
    );
  }

  out.writeln('    );');
  out.writeln('  }');
  out.writeln();

  // toJson.
  out.writeln('  Map<String, dynamic> toJson() {');
  out.writeln('    return {');

  for (final column in table.columns) {
    final enumSpec = enumConfig[enumKey(table.tableName, column.name)];

    out.writeln(
      "      '${column.name}': ${toJsonExpression(column, enumSpec)},",
    );
  }

  out.writeln('    };');
  out.writeln('  }');
  out.writeln();

  // INSERT payload.
  //
  // Nullable fields are omitted when null so PostgreSQL/Supabase can apply
  // their DEFAULT expressions. Non-nullable fields are always included.
  out.writeln(
    '  Map<String, dynamic> toInsertJson({',
  );
  out.writeln(
    '    bool includeId = false,',
  );
  out.writeln('  }) {');
  out.writeln('    final json = <String, dynamic>{};');

  for (final column in table.columns) {
    final isPrimaryKey = table.primaryKeys.contains(column.name);
    final expression = toJsonExpression(
      column,
      enumConfig[enumKey(table.tableName, column.name)],
    );

    if (isPrimaryKey) {
      out.writeln('    if (includeId) {');
      out.writeln(
        "      json['${column.name}'] = $expression;",
      );
      out.writeln('    }');
    } else if (column.nullable) {
      out.writeln(
        '    if (${column.dartName} != null) {',
      );
      out.writeln(
        "      json['${column.name}'] = $expression;",
      );
      out.writeln('    }');
    } else {
      out.writeln(
        "    json['${column.name}'] = $expression;",
      );
    }
  }

  out.writeln('    return json;');
  out.writeln('  }');
  out.writeln();

  // UPDATE payload.
  out.writeln(
    '  Map<String, dynamic> toUpdateJson({',
  );
  out.writeln('    bool includeNulls = true,');
  out.writeln('  }) {');
  out.writeln('    final json = <String, dynamic>{};');

  for (final column in table.columns) {
    final isPrimaryKey = table.primaryKeys.contains(column.name);

    if (isPrimaryKey) continue;

    final expression = toJsonExpression(
      column,
      enumConfig[enumKey(table.tableName, column.name)],
    );

    if (column.nullable) {
      out.writeln(
        "    if (includeNulls || ${column.dartName} != null) {",
      );
      out.writeln(
        "      json['${column.name}'] = $expression;",
      );
      out.writeln('    }');
    } else {
      out.writeln(
        "    json['${column.name}'] = $expression;",
      );
    }
  }

  out.writeln('    return json;');
  out.writeln('  }');
  out.writeln();

  // copyWith sentinel.
  out.writeln(
    '  ${table.className}Model copyWith({',
  );

  for (final column in table.columns) {
    final enumSpec = enumConfig[enumKey(table.tableName, column.name)];

    out.writeln(
      '    Object? ${column.dartName} = _unset,',
    );

    if (enumSpec != null) {}
  }

  out.writeln('  }) {');
  out.writeln(
    '    return ${table.className}Model(',
  );

  for (final column in table.columns) {
    final enumSpec = enumConfig[enumKey(table.tableName, column.name)];
    final type = column.dartNullableType(enumSpec);

    out.writeln(
      '      ${column.dartName}: '
      '${column.dartName} == _unset '
      '? this.${column.dartName} '
      ': ${column.dartName} as $type,',
    );
  }

  out.writeln('    );');
  out.writeln('  }');
  out.writeln();

  out.writeln('  static const _unset = Object();');
  out.writeln('}');

  return out.toString();
}

/// -------------------------------------------------------------------------
/// JSON expressions
/// -------------------------------------------------------------------------

String fromJsonExpression(
  ColumnDefinition column,
  EnumSpec? enumSpec,
) {
  final key = column.name;

  if (enumSpec != null) {
    if (column.nullable) {
      return '${enumSpec.name}.fromValue(json[\'$key\'] as String?)';
    }

    return '${enumSpec.name}.fromValue(json[\'$key\'] as String?)!';
  }

  final type = column.dartType(enumSpec);

  if (type == 'String') {
    return "json['$key'] as String${column.nullable ? '?' : ''}";
  }

  if (type == 'int') {
    return "json['$key'] as int${column.nullable ? '?' : ''}";
  }

  if (type == 'num') {
    return "json['$key'] as num${column.nullable ? '?' : ''}";
  }

  if (type == 'bool') {
    return "json['$key'] as bool${column.nullable ? '?' : ''}";
  }

  if (type == 'DateTime') {
    if (column.nullable) {
      return "json['$key'] == null "
          "? null "
          ": DateTime.parse(json['$key'] as String)";
    }

    return "DateTime.parse(json['$key'] as String)";
  }

  if (type == 'Map<String, dynamic>') {
    if (column.nullable) {
      return "json['$key'] == null "
          "? null "
          ": Map<String, dynamic>.from(json['$key'] as Map)";
    }

    return "Map<String, dynamic>.from(json['$key'] as Map)";
  }

  // USER-DEFINED / vector / custom type.
  return "json['$key']";
}

String toJsonExpression(
  ColumnDefinition column,
  EnumSpec? enumSpec,
) {
  final value = column.dartName;

  if (enumSpec != null) {
    return '$value?.value';
  }

  if (column.isDateTime) {
    return '$value?.toIso8601String()';
  }

  return value;
}

/// -------------------------------------------------------------------------
/// SQL type helpers
/// -------------------------------------------------------------------------

String normalizedSqlType(String type) {
  var result = type.trim().toLowerCase();

  result = result.replaceAll(RegExp(r'\s+'), ' ');

  // Remove varchar(n), char(n), timestamp(n), etc.
  result = result.replaceAll(RegExp(r'\s*\(\s*\d+\s*\)'), '');

  return result;
}

/// -------------------------------------------------------------------------
/// Naming helpers
/// -------------------------------------------------------------------------

String enumValueToDartName(String value) {
  final cleaned = value
      .trim()
      .replaceAll(RegExp(r'[^a-zA-Z0-9]+'), '_')
      .toLowerCase();

  if (cleaned.isEmpty) return 'unknown';

  final parts = cleaned
      .split('_')
      .where((p) => p.isNotEmpty)
      .toList();

  var result = parts.first;

  for (final part in parts.skip(1)) {
    result += part[0].toUpperCase() + part.substring(1);
  }

  if (RegExp(r'^\d').hasMatch(result)) {
    result = 'value$result';
  }

  const reserved = {
    'class',
    'enum',
    'extension',
    'final',
    'const',
    'static',
    'switch',
    'case',
    'default',
    'return',
    'new',
    'this',
    'super',
    'null',
    'true',
    'false',
    'void',
    'var',
    'dynamic',
    'int',
    'double',
    'String',
    'bool',
  };

  if (reserved.contains(result)) {
    return '${result}Value';
  }

  return result;
}

extension StringCaseExtension on String {
  String toCamelCase() {
    final parts = split('_')
        .where((part) => part.isNotEmpty)
        .toList();

    if (parts.isEmpty) return this;

    final first = parts.first.toLowerCase();

    final rest = parts.skip(1).map((part) {
      final lower = part.toLowerCase();
      return lower.isEmpty
          ? ''
          : '${lower[0].toUpperCase()}${lower.substring(1)}';
    }).join();

    var result = '$first$rest';

    // Dart identifiers cannot start with a digit.
    if (RegExp(r'^\d').hasMatch(result)) {
      result = '_$result';
    }

    return result;
  }

  String toPascalCase() {
    final camel = toCamelCase();

    if (camel.isEmpty) return camel;

    return camel[0].toUpperCase() + camel.substring(1);
  }

  String toSnakeCase() {
    return replaceAllMapped(
      RegExp(r'([A-Z])'),
      (match) => '_${match.group(1)!.toLowerCase()}',
    ).replaceFirst(RegExp(r'^_'), '');
  }
}
