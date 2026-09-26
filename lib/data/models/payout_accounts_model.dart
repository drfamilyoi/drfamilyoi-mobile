// GENERATED CODE - DO NOT MODIFY BY HAND.
// Source table: payout_accounts

class PayoutAccountsModel {
  final String id;
  final String userId;
  final String bankName;
  final String accountNumber;
  final String accountHolderName;
  final String paymentQrPath;
  final String status;
  final String? verifiedBy;
  final DateTime? verifiedAt;
  final DateTime createdAt;

  const PayoutAccountsModel({
    required this.id,
    required this.userId,
    required this.bankName,
    required this.accountNumber,
    required this.accountHolderName,
    required this.paymentQrPath,
    required this.status,
    this.verifiedBy,
    this.verifiedAt,
    required this.createdAt,
  });

  factory PayoutAccountsModel.fromJson(
    Map<String, dynamic> json,
  ) {
    return PayoutAccountsModel(
      id: json['id'] as String,
      userId: json['user_id'] as String,
      bankName: json['bank_name'] as String,
      accountNumber: json['account_number'] as String,
      accountHolderName: json['account_holder_name'] as String,
      paymentQrPath: json['payment_qr_path'] as String,
      status: json['status'] as String,
      verifiedBy: json['verified_by'] as String?,
      verifiedAt: json['verified_at'] == null ? null : DateTime.parse(json['verified_at'] as String),
      createdAt: DateTime.parse(json['created_at'] as String),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'user_id': userId,
      'bank_name': bankName,
      'account_number': accountNumber,
      'account_holder_name': accountHolderName,
      'payment_qr_path': paymentQrPath,
      'status': status,
      'verified_by': verifiedBy,
      'verified_at': verifiedAt?.toIso8601String(),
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
    json['user_id'] = userId;
    json['bank_name'] = bankName;
    json['account_number'] = accountNumber;
    json['account_holder_name'] = accountHolderName;
    json['payment_qr_path'] = paymentQrPath;
    json['status'] = status;
    if (verifiedBy != null) {
      json['verified_by'] = verifiedBy;
    }
    if (verifiedAt != null) {
      json['verified_at'] = verifiedAt?.toIso8601String();
    }
    json['created_at'] = createdAt?.toIso8601String();
    return json;
  }

  Map<String, dynamic> toUpdateJson({
    bool includeNulls = true,
  }) {
    final json = <String, dynamic>{};
    json['user_id'] = userId;
    json['bank_name'] = bankName;
    json['account_number'] = accountNumber;
    json['account_holder_name'] = accountHolderName;
    json['payment_qr_path'] = paymentQrPath;
    json['status'] = status;
    if (includeNulls || verifiedBy != null) {
      json['verified_by'] = verifiedBy;
    }
    if (includeNulls || verifiedAt != null) {
      json['verified_at'] = verifiedAt?.toIso8601String();
    }
    json['created_at'] = createdAt?.toIso8601String();
    return json;
  }

  PayoutAccountsModel copyWith({
    Object? id = _unset,
    Object? userId = _unset,
    Object? bankName = _unset,
    Object? accountNumber = _unset,
    Object? accountHolderName = _unset,
    Object? paymentQrPath = _unset,
    Object? status = _unset,
    Object? verifiedBy = _unset,
    Object? verifiedAt = _unset,
    Object? createdAt = _unset,
  }) {
    return PayoutAccountsModel(
      id: id == _unset ? this.id : id as String,
      userId: userId == _unset ? this.userId : userId as String,
      bankName: bankName == _unset ? this.bankName : bankName as String,
      accountNumber: accountNumber == _unset ? this.accountNumber : accountNumber as String,
      accountHolderName: accountHolderName == _unset ? this.accountHolderName : accountHolderName as String,
      paymentQrPath: paymentQrPath == _unset ? this.paymentQrPath : paymentQrPath as String,
      status: status == _unset ? this.status : status as String,
      verifiedBy: verifiedBy == _unset ? this.verifiedBy : verifiedBy as String?,
      verifiedAt: verifiedAt == _unset ? this.verifiedAt : verifiedAt as DateTime?,
      createdAt: createdAt == _unset ? this.createdAt : createdAt as DateTime,
    );
  }

  static const _unset = Object();
}
