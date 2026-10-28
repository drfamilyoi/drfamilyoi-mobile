import 'dart:ui' show Color;

// App
const String appTitle = 'Gear Store';

// Networking and APIs

// const String baseUrl = 'https://e-commerce-mock-api-d8zv.onrender.com';
// const String baseUrl = 'http://172.26.93.222:4000'; // WSL IP
// const String baseUrl = 'http://192.168.1.6:4000'; // Ethernet IP
// const String baseUrl = 'https://gear-shop-backend.vercel.app'; // Production URL
const String baseUrl = 'http://192.168.88.172:4000'; // Local dev

const String defaultApiKey = '';
const String defaultSources = '';

// Storage and Databases
const String articlesTableName = '';
const String databaseName = '';

// Must match the channel_id the reminder job hardcodes in
// drfamilyoi-backend/src/fcm.ts, and the default channel meta-data in
// android/app/src/main/AndroidManifest.xml. All three have to agree or a
// medication push lands on a channel Android silently defaults instead.
const String notificationChannelId = 'medication_reminders';
const String notificationChannelName = 'Nhắc uống thuốc';
const String notificationChannelDesc =
    'Thông báo nhắc giờ uống thuốc từ DrFamilyOi.';
const String notificationRingtoneName = 'special_ringtone';

// DFOI-315: icon nhỏ của mọi thông báo (bóng trắng logo, res/drawable-*/ic_notification.png) và màu
// nhấn, trùng meta-data FCM trong AndroidManifest.xml và values/colors.xml.
const String notificationIcon = '@drawable/ic_notification';
const Color notificationAccent = Color(0xFF1A391A);

