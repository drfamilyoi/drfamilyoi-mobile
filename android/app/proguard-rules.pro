# ZegoCloud (zego_express_engine) gọi các lớp Java này từ mã native: R8 của bản release
# (Flutter bật minify mặc định) mà đổi tên/xoá chúng thì cuộc gọi chết lúc chạy, không lúc build.
-keep class **.zego.** { *; }

# google_mlkit_text_recognition tham chiếu cả các bộ nhận dạng Trung/Nhật/Hàn/Devanagari,
# nhưng app chỉ kéo bộ Latin. Thiếu dòng này R8 báo "Missing class" và build release hỏng.
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**
