import 'vital_reading.dart';

const vitalConnectionErrorMessage =
    'Không thể kết nối đến máy chủ. Vui lòng kiểm tra kết nối mạng và thử lại.';
const vitalAuthenticationErrorMessage =
    'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.';
const vitalAuthorizationErrorMessage =
    'Bạn không có quyền thực hiện thao tác này.';
const vitalUnknownErrorMessage = 'Không thể xử lý yêu cầu. Vui lòng thử lại.';

enum VitalReadingFailureType {
  connection,
  authentication,
  authorization,
  validation,
  unknown,
}

class VitalReadingRepositoryException implements Exception {
  final VitalReadingFailureType type;
  final String? validationMessage;

  const VitalReadingRepositoryException._(this.type, [this.validationMessage]);

  const VitalReadingRepositoryException.connection()
    : this._(VitalReadingFailureType.connection);
  const VitalReadingRepositoryException.authentication()
    : this._(VitalReadingFailureType.authentication);
  const VitalReadingRepositoryException.authorization()
    : this._(VitalReadingFailureType.authorization);
  const VitalReadingRepositoryException.validation(String message)
    : this._(VitalReadingFailureType.validation, message);
  const VitalReadingRepositoryException.unknown()
    : this._(VitalReadingFailureType.unknown);

  String get userMessage => switch (type) {
    VitalReadingFailureType.connection => vitalConnectionErrorMessage,
    VitalReadingFailureType.authentication => vitalAuthenticationErrorMessage,
    VitalReadingFailureType.authorization => vitalAuthorizationErrorMessage,
    VitalReadingFailureType.validation =>
      validationMessage ?? vitalUnknownErrorMessage,
    VitalReadingFailureType.unknown => vitalUnknownErrorMessage,
  };

  @override
  String toString() => userMessage;
}

abstract interface class VitalReadingRepository {
  Future<List<VitalReading>> load({
    VitalMetricType? metricType,
    required DateTime from,
    required DateTime to,
  });

  Future<VitalReading> create(VitalReading reading);

  Future<VitalReading> update(VitalReading reading);

  Future<void> delete(String id);
}

typedef VitalReadingPage = ({List<VitalReading> items, VitalReading? next});

abstract interface class VitalReadingPageSource {
  Future<VitalReadingPage> loadPage({
    required VitalMetricType metricType,
    required DateTime from,
    required DateTime to,
    VitalReading? after,
  });
}
