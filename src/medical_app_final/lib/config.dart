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

/// ngrok public URL for accessing backend from different networks
const String _kNgrokUrl =
    'https://madelyn-nonschematized-midweekly.ngrok-free.dev';

// ─────────────────────────────────────────────────────────────────────────────
// API BASE URL (calculated based on platform)
// ─────────────────────────────────────────────────────────────────────────────

String get kApiBaseUrl {
  // Flutter Web (Chrome / Safari)
  if (kIsWeb) return 'http://localhost:8000';

  // Real physical phone on different networks (use ngrok)
  if (_kIsPhysicalPhone) return _kNgrokUrl;

  // Android Emulator on same machine as backend
  if (_kIsAndroidEmulator) return 'http://10.0.2.2:8000';

  // Linux / Windows / macOS desktop
  return 'http://localhost:8000';
}
