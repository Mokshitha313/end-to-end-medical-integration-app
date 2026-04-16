import 'package:flutter/foundation.dart';

/// ═══════════════════════════════════════════════════════════════════════════
/// BACKEND API CONFIGURATION
/// ═══════════════════════════════════════════════════════════════════════════
///
/// Android emulator  → 'http://10.0.2.2:8000'
/// Physical device   → 'http://YOUR-MACHINE-IP:8000'
/// Web/Desktop       → 'http://localhost:8000'

// ─────────────────────────────────────────────────────────────────────────────
// PLATFORM FLAGS — Configure based on where you're running
// ─────────────────────────────────────────────────────────────────────────────

/// Set to true ONLY when running on a real Android/iOS phone (not emulator).
const bool _kIsPhysicalPhone = true;

/// Set to true ONLY when running on Android Emulator.
const bool _kIsAndroidEmulator = false;

/// Your machine's LAN IP address (only needed when [_kIsPhysicalPhone] is true).
/// GET YOUR IP:
///   Linux/Mac  → Run: hostname -I
///   Windows    → Run: ipconfig (use IPv4 Address, e.g., 192.168.1.50)
<<<<<<< HEAD
const String _kPhysicalDeviceIp = '10.120.137.13';
=======


const String _kPhysicalDeviceIp = '10.120.137.13';

>>>>>>> dd034f0

// ─────────────────────────────────────────────────────────────────────────────
// API BASE URL (calculated based on platform)
// ─────────────────────────────────────────────────────────────────────────────

const bool _kUseNgrok = false;
const String _kNgrokUrl = 'https://madelyn-nonschematized-midweekly.ngrok-free.dev';

String get kApiBaseUrl {
  if (kIsWeb) return 'http://localhost:8000';

  if (_kUseNgrok) {
    return _kNgrokUrl;
  }

  if (_kIsPhysicalPhone) {
    return 'http://$_kPhysicalDeviceIp:8000';
  }

  if (_kIsAndroidEmulator) {
    return 'http://10.0.2.2:8000';
  }

  return 'http://localhost:8000';
}
