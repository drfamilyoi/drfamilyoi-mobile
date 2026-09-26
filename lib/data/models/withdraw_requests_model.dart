// GENERATED CODE - DO NOT MODIFY BY HAND.
// Source table: withdraw_requests

class WithdrawRequestsModel {
  final String id;
  final String? pharmacistId;
  final num amount;
  final String bankName;
  final String bankAccountNumber;
  final String bankAccountName;
  final String? status;
  final String? adminNotes;
  final DateTime? createdAt;
  final DateTime? processedAt;

  const WithdrawRequestsModel({
    required this.id,
    this.pharmacistId,
    required this.amount,
    required this.bankName,
    required this.bankAccountNumber,
    required this.bankAccountName,
    this.status,
    this.adminNotes,
    this.createdAt,
    this.processedAt,
  });

  factory WithdrawRequestsModel.fromJson(
    Map<String, dynamic> json,
  ) {
    return WithdrawRequestsModel(
      id: json['id'] as String,
      pharmacistId: json['pharmacist_id'] as String?,
      amount: json['amount'] as num,
      bankName: json['bank_name'] as String,
      bankAccountNumber: json['bank_account_number'] as String,
      bankAccountName: json['bank_account_name'] as String,
      status: json['status'] as String?,
      adminNotes: json['admin_notes'] as String?,
      createdAt: json['created_at'] == null ? null : DateTime.parse(json['created_at'] as String),
      processedAt: json['processed_at'] == null ? null : DateTime.parse(json['processed_at'] as String),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'pharmacist_id': pharmacistId,
      'amount': amount,
      'bank_name': bankName,
      'bank_account_number': bankAccountNumber,
      'bank_account_name': bankAccountName,
      'status': status,
      'admin_notes': adminNotes,
      'created_at': createdAt?.toIso8601String(),
      'processed_at': processedAt?.toIso8601String(),
    };
  }

  Map<String, dynamic> toInsertJson({
    bool includeId = false,
  }) {
    final json = <String, dynamic>{};
    if (includeId) {
      json['id'] = id;
    }
    if (pharmacistId != null) {
      json['pharmacist_id'] = pharmacistId;
    }
    json['amount'] = amount;
    json['bank_name'] = bankName;
    json['bank_account_number'] = bankAccountNumber;
    json['bank_account_name'] = bankAccountName;
    if (status != null) {
      json['status'] = status;
    }
    if (adminNotes != null) {
      json['admin_notes'] = adminNotes;
    }
    if (createdAt != null) {
      json['created_at'] = createdAt?.toIso8601String();
    }
    if (processedAt != null) {
      json['processed_at'] = processedAt?.toIso8601String();
    }
    return json;
  }

  Map<String, dynamic> toUpdateJson({
    bool includeNulls = true,
  }) {
    final json = <String, dynamic>{};
    if (includeNulls || pharmacistId != null) {
      json['pharmacist_id'] = pharmacistId;
    }
    json['amount'] = amount;
    json['bank_name'] = bankName;
    json['bank_account_number'] = bankAccountNumber;
    json['bank_account_name'] = bankAccountName;
    if (includeNulls || status != null) {
      json['status'] = status;
    }
    if (includeNulls || adminNotes != null) {
      json['admin_notes'] = adminNotes;
    }
    if (includeNulls || createdAt != null) {
      json['created_at'] = createdAt?.toIso8601String();
    }
    if (includeNulls || processedAt != null) {
      json['processed_at'] = processedAt?.toIso8601String();
    }
    return json;
  }

  WithdrawRequestsModel copyWith({
    Object? id = _unset,
    Object? pharmacistId = _unset,
    Object? amount = _unset,
    Object? bankName = _unset,
    Object? bankAccountNumber = _unset,
    Object? bankAccountName = _unset,
    Object? status = _unset,
    Object? adminNotes = _unset,
    Object? createdAt = _unset,
    Object? processedAt = _unset,
  }) {
    return WithdrawRequestsModel(
      id: id == _unset ? this.id : id as String,
      pharmacistId: pharmacistId == _unset ? this.pharmacistId : pharmacistId as String?,
      amount: amount == _unset ? this.amount : amount as num,
      bankName: bankName == _unset ? this.bankName : bankName as String,
      bankAccountNumber: bankAccountNumber == _unset ? this.bankAccountNumber : bankAccountNumber as String,
      bankAccountName: bankAccountName == _unset ? this.bankAccountName : bankAccountName as String,
      status: status == _unset ? this.status : status as String?,
      adminNotes: adminNotes == _unset ? this.adminNotes : adminNotes as String?,
      createdAt: createdAt == _unset ? this.createdAt : createdAt as DateTime?,
      processedAt: processedAt == _unset ? this.processedAt : processedAt as DateTime?,
    );
  }

  static const _unset = Object();
}
