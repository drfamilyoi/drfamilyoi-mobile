# ZegoCloud (zego_express_engine) gọi các lớp Java này từ mã native: R8 của bản release
# (Flutter bật minify mặc định) mà đổi tên/xoá chúng thì cuộc gọi chết lúc chạy, không lúc build.
-keep class **.zego.** { *; }
