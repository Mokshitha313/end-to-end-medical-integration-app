// /// Backend API base URL.
// ///
// /// ► Android emulator  → 'http://10.0.2.2:8000'
// /// ► Physical device (same WiFi) → your machine's local IPv4
// ///     Run `ipconfig` on Windows and use the IPv4 Address shown
// ///     e.g. 'http://192.168.1.42:8000'
// ///
// /// Change the value below before running on a physical device.
// /// const String kApiBaseUrl = 'http://10.0.2.2:8000';

// import 'package:flutter/foundation.dart';

// // ─────────────────────────────────────────────────────────────────────────────
// // PLATFORM FLAGS — change these depending on where you are running the app
// // ─────────────────────────────────────────────────────────────────────────────

// /// Set to true ONLY when running on a real Android/iOS phone (not emulator).
// /// Also set [_kPhysicalDeviceIp] to your laptop's LAN IP.
// ///   Find your IP → Linux/Mac: run `hostname -I`  |  Windows: run `ipconfig`
// const bool _kIsPhysicalPhone = true;

// /// Set to true ONLY when running on Android Emulator.
// const bool _kIsAndroidEmulator = false;

// /// Your laptop's LAN IP — only needed when [_kIsPhysicalPhone] is true.
// const String _kPhysicalDeviceIp = '192.0.0.2';

// // ─────────────────────────────────────────────────────────────────────────────
// // DO NOT EDIT BELOW THIS LINE
// // ─────────────────────────────────────────────────────────────────────────────

// String get kApiBaseUrl {
//   // Flutter Web (Chrome) — always localhost
//   if (kIsWeb) return 'http://localhost:8000';

//   // Real physical phone
//   if (_kIsPhysicalPhone) return 'http://$_kPhysicalDeviceIp:8000';

//   // Android Emulator
//   if (_kIsAndroidEmulator) return 'http://10.0.2.2:8000';

//   // Linux / Windows / macOS desktop (default)
//   return 'http://localhost:8000';
// }

import 'package:flutter/foundation.dart';

const bool _kIsPhysicalPhone = true;
const bool _kIsAndroidEmulator = false;
const String _kPhysicalDeviceIp = '172.23.116.198';

String get kApiBaseUrl {
  if (kIsWeb) return 'http://localhost:8000';
  if (_kIsPhysicalPhone) return 'http://$_kPhysicalDeviceIp:8000';
  if (_kIsAndroidEmulator) return 'http://10.0.2.2:8000';
  return 'https://madelyn-nonschematized-midweekly.ngrok-free.dev';
}