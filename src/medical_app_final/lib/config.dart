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
const String _kPhysicalDeviceIp = '10.1.100.65';

// ─────────────────────────────────────────────────────────────────────────────
// API BASE URL (calculated based on platform)
// ─────────────────────────────────────────────────────────────────────────────

String get kApiBaseUrl {
  // Flutter Web (Chrome / Safari)
  if (kIsWeb) return 'http://localhost:8000';

  // Override to use ngrok for all mobile platforms
  // Replace this placeholder with your CURRENT running ngrok URL
  return 'https://madelyn-nonschematized-midweekly.ngrok-free.dev';

  // Real physical phone on same WiFi as backend
  // if (_kIsPhysicalPhone) return 'http://$_kPhysicalDeviceIp:8000';

  // Android Emulator on same machine as backend
  // if (_kIsAndroidEmulator) return 'http://10.0.2.2:8000';

  // Linux / Windows / macOS desktop
  // return 'http://localhost:8000';
}
