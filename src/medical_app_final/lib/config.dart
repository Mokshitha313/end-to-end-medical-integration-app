/// Backend API base URL.
///
/// ► Android emulator  → 'http://10.0.2.2:8000'
/// ► Physical device (same WiFi) → your machine's local IPv4
///     Run `ipconfig` on Windows and use the IPv4 Address shown
///     e.g. 'http://192.168.1.42:8000'
///
/// Change the value below before running on a physical device.
const String kApiBaseUrl = 'http://10.0.2.2:8000';
