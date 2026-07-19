import 'package:flutter/foundation.dart';
import 'package:internet_connection_checker/internet_connection_checker.dart';

abstract class NetworkInfo {
  Future<bool> get isConnected;
}

class NetworkInfoImpl implements NetworkInfo {
  final InternetConnectionChecker connectionChecker;

  NetworkInfoImpl(this.connectionChecker);

  @override
  Future<bool> get isConnected {
    if (kIsWeb) {
      return Future.value(true); // Trình duyệt không hỗ trợ InternetAddress lookup
    }
    return connectionChecker.hasConnection;
  }
}
