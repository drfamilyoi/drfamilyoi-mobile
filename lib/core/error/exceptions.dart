//date
class ServerException implements Exception {
  final String? message;
  ServerException([this.message]);
  
  @override
  String toString() => message ?? 'ServerException';
}

class CacheException implements Exception {}

class EmailNotFoundException implements Exception {}


//route
class RouteException implements Exception {
  final String message;
  const RouteException(this.message);
}