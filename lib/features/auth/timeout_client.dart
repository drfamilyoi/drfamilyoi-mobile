// Một giới hạn thời gian cho mọi lời gọi Supabase.
//
// Không có nó, máy mất mạng giữa chừng (wifi còn nối nhưng không ra được
// Internet) làm request treo tới khi TCP tự bỏ cuộc — hàng phút, trong lúc màn
// hình đứng ở "Đang xử lý…" và người dùng không biết chuyện gì đang xảy ra.
// Mất mạng hẳn thì DNS hỏng ngay, nhưng đó là trường hợp dễ, không phải trường
// hợp hay gặp.
//
// Đặt ở tầng http client nên auth, postgrest và storage đều được, không màn
// hình nào phải nhớ bọc timeout quanh lời gọi của mình.
import 'package:http/http.dart' as http;

/// 10s — đủ cho 3G chậm, chưa tới mức người dùng nghĩ máy treo.
const kRequestTimeout = Duration(seconds: 10);

/// Upload ảnh (avatar, đơn thuốc, bằng dược sĩ) tính bằng megabyte: response
/// chỉ về sau khi đẩy xong, nên 10s sẽ giết đúng những lần upload hợp lệ.
const kUploadTimeout = Duration(seconds: 60);

class TimeoutClient extends http.BaseClient {
  final http.Client _inner;
  TimeoutClient([http.Client? inner]) : _inner = inner ?? http.Client();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    // ponytail: nhận diện storage bằng đường dẫn. Đổi sang cờ per-request nếu
    // có ngày cần timeout riêng cho nhiều loại lời gọi hơn hai loại này.
    final upload = request.url.path.contains('/storage/v1/');
    return _inner.send(request).timeout(upload ? kUploadTimeout : kRequestTimeout);
  }

  @override
  void close() => _inner.close();
}
