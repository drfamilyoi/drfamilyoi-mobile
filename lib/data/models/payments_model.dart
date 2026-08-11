// GENERATED CODE - DO NOT MODIFY BY HAND.
// Source table: payments

class PaymentsModel {
  final String id;
  final String? patientId;
  final String? sessionId;
  final num amount;
  final String? currency;
  final String? paymentMethod;
  final String? transactionId;
  final String? status;
  final DateTime? createdAt;
  final DateTime? paidAt;

  const PaymentsModel({
    required this.id,
    this.patientId,
    this.sessionId,
    required this.amount,
    this.currency,
    this.paymentMethod,
    this.transactionId,
    this.status,
    this.createdAt,
    this.paidAt,
  });

  factory PaymentsModel.fromJson(
    Map<String, dynamic> json,
  ) {
    return PaymentsModel(
      id: json['id'] as String,
      patientId: json['patient_id'] as String?,
      sessionId: json['session_id'] as String?,
      amount: json['amount'] as num,
      currency: json['currency'] as String?,
      paymentMethod: json['payment_method'] as String?,
      transactionId: json['transaction_id'] as String?,
      status: json['status'] as String?,
      createdAt: json['created_at'] == null ? null : DateTime.parse(json['created_at'] as String),
      paidAt: json['paid_at'] == null ? null : DateTime.parse(json['paid_at'] as String),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'patient_id': patientId,
      'session_id': sessionId,
      'amount': amount,
      'currency': currency,
      'payment_method': paymentMethod,
      'transaction_id': transactionId,
      'status': status,
      'created_at': createdAt?.toIso8601String(),
      'paid_at': paidAt?.toIso8601String(),
    };
  }

  Map<String, dynamic> toInsertJson({
    bool includeId = false,
  }) {
    final json = <String, dynamic>{};
    if (includeId) {
      json['id'] = id;
    }
    if (patientId != null) {
      json['patient_id'] = patientId;
    }
    if (sessionId != null) {
      json['session_id'] = sessionId;
    }
    json['amount'] = amount;
    if (currency != null) {
      json['currency'] = currency;
    }
    if (paymentMethod != null) {
      json['payment_method'] = paymentMethod;
    }
    if (transactionId != null) {
      json['transaction_id'] = transactionId;
    }
    if (status != null) {
      json['status'] = status;
    }
    if (createdAt != null) {
      json['created_at'] = createdAt?.toIso8601String();
    }
    if (paidAt != null) {
      json['paid_at'] = paidAt?.toIso8601String();
    }
    return json;
  }

  Map<String, dynamic> toUpdateJson({
    bool includeNulls = true,
  }) {
    final json = <String, dynamic>{};
    if (includeNulls || patientId != null) {
      json['patient_id'] = patientId;
    }
    if (includeNulls || sessionId != null) {
      json['session_id'] = sessionId;
    }
    json['amount'] = amount;
    if (includeNulls || currency != null) {
      json['currency'] = currency;
    }
    if (includeNulls || paymentMethod != null) {
      json['payment_method'] = paymentMethod;
    }
    if (includeNulls || transactionId != null) {
      json['transaction_id'] = transactionId;
    }
    if (includeNulls || status != null) {
      json['status'] = status;
    }
    if (includeNulls || createdAt != null) {
      json['created_at'] = createdAt?.toIso8601String();
    }
    if (includeNulls || paidAt != null) {
      json['paid_at'] = paidAt?.toIso8601String();
    }
    return json;
  }

  PaymentsModel copyWith({
    Object? id = _unset,
    Object? patientId = _unset,
    Object? sessionId = _unset,
    Object? amount = _unset,
    Object? currency = _unset,
    Object? paymentMethod = _unset,
    Object? transactionId = _unset,
    Object? status = _unset,
    Object? createdAt = _unset,
    Object? paidAt = _unset,
  }) {
    return PaymentsModel(
      id: id == _unset ? this.id : id as String,
      patientId: patientId == _unset ? this.patientId : patientId as String?,
      sessionId: sessionId == _unset ? this.sessionId : sessionId as String?,
      amount: amount == _unset ? this.amount : amount as num,
      currency: currency == _unset ? this.currency : currency as String?,
      paymentMethod: paymentMethod == _unset ? this.paymentMethod : paymentMethod as String?,
      transactionId: transactionId == _unset ? this.transactionId : transactionId as String?,
      status: status == _unset ? this.status : status as String?,
      createdAt: createdAt == _unset ? this.createdAt : createdAt as DateTime?,
      paidAt: paidAt == _unset ? this.paidAt : paidAt as DateTime?,
    );
  }

  static const _unset = Object();
}
