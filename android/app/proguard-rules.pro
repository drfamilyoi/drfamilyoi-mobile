# ZegoCloud (zego_express_engine) gọi các lớp Java này từ mã native: R8 của bản release
# (Flutter bật minify mặc định) mà đổi tên/xoá chúng thì cuộc gọi chết lúc chạy, không lúc build.
-keep class **.zego.** { *; }

# google_mlkit_text_recognition tham chiếu cả các bộ nhận dạng Trung/Nhật/Hàn/Devanagari,
# nhưng app chỉ kéo bộ Latin. Thiếu dòng này R8 báo "Missing class" và build release hỏng.
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**

# flutter_local_notifications reads its saved schedules with Gson (new TypeToken<...>() {}).
# R8 stripped the generic signatures, so ScheduledNotificationBootReceiver crashed the app with
# "TypeToken must be created with a type argument" after every reboot or force-stop.
-keepattributes Signature
-keepattributes *Annotation*
-keep class com.google.gson.reflect.TypeToken { *; }
-keep class * extends com.google.gson.reflect.TypeToken
-keep class com.dexterous.** { *; }
