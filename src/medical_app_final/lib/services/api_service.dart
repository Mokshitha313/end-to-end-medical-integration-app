import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../config.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Result wrapper
// ─────────────────────────────────────────────────────────────────────────────

class ApiResult<T> {
  final bool success;
  final T? data;
  final String? error;

  ApiResult._({required this.success, this.data, this.error});

  factory ApiResult.ok(T data) => ApiResult._(success: true, data: data);
  factory ApiResult.err(String msg) => ApiResult._(success: false, error: msg);
}

// ─────────────────────────────────────────────────────────────────────────────
// ApiService  — singleton-style static class
// ─────────────────────────────────────────────────────────────────────────────

class ApiService {
  static String? _token;
  static Map<String, dynamic>? _currentUser;

  // ── Init: load stored token on app start ─────────────────────────────────

  static Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    _token = prefs.getString('jwt_token');
    final userData = prefs.getString('user_data');
    if (userData != null) {
      _currentUser = jsonDecode(userData) as Map<String, dynamic>;
    }
  }

  static bool get isLoggedIn => _token != null;

  static Map<String, dynamic>? get currentUser => _currentUser;

  // ── Internal helpers ─────────────────────────────────────────────────────

  static Future<void> _persist(String token, Map<String, dynamic> user) async {
    _token = token;
    _currentUser = user;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('jwt_token', token);
    await prefs.setString('user_data', jsonEncode(user));
  }

  static Future<void> logout() async {
    _token = null;
    _currentUser = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('jwt_token');
    await prefs.remove('user_data');
  }

  static Map<String, String> get _authHeaders => {
    'Content-Type': 'application/json',
    if (_token != null) 'Authorization': 'Bearer $_token',
  };

  static String _parseError(http.Response res, String fallback) {
    try {
      final body = jsonDecode(res.body);
      if (body is Map && body.containsKey('detail')) {
        final detail = body['detail'];
        if (detail is String) return detail;
        return detail.toString();
      }
    } catch (_) {}
    switch (res.statusCode) {
      case 400: return 'Invalid details. Please check and try again.';
      case 401: return 'Incorrect email or password.';
      case 403: return 'Access denied. Please login again.';
      case 404: return 'Account not found. Please sign up first.';
      case 409: return 'An account with this email already exists.';
      case 500: return 'Server error. Please try again later.';
      default:  return '$fallback. Please try again.';
    }
  }

  static String _friendlyError(dynamic e) {
    if (e is SocketException) {
      return 'Cannot connect to server. Check your internet connection.';
    }
    final msg = e.toString();
    if (msg.contains('TimeoutException') || msg.contains('timed out')) {
      return 'Connection timed out. Please check your internet and try again.';
    }
    if (msg.contains('SocketException') || msg.contains('Connection refused')) {
      return 'Cannot reach server. Make sure you are connected to the internet.';
    }
    if (msg.contains('HandshakeException')) {
      return 'Secure connection failed. Please try again.';
    }
    return 'Something went wrong. Please try again.';
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Auth
  // ─────────────────────────────────────────────────────────────────────────

  static Future<ApiResult<Map<String, dynamic>>> register({
    required String name,
    required String phone,
    required String email,
    required String password,
  }) async {
    try {
      final res = await http
          .post(
            Uri.parse('$kApiBaseUrl/api/auth/register'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'name': name,
              'phone': phone,
              'email': email,
              'password': password,
            }),
          )
          .timeout(const Duration(seconds: 15));

      if (res.statusCode == 201) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        await _persist(
          body['access_token'] as String,
          body['user'] as Map<String, dynamic>,
        );
        return ApiResult.ok(body);
      }
      return ApiResult.err(_parseError(res, 'Registration failed'));
    } catch (e) {
      return ApiResult.err(_friendlyError(e));
    }
  }

  static Future<ApiResult<Map<String, dynamic>>> login({
    required String email,
    required String password,
  }) async {
    try {
      final res = await http
          .post(
            Uri.parse('$kApiBaseUrl/api/auth/login'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'email': email, 'password': password}),
          )
          .timeout(const Duration(seconds: 15));

      if (res.statusCode == 200) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        await _persist(
          body['access_token'] as String,
          body['user'] as Map<String, dynamic>,
        );
        return ApiResult.ok(body);
      }
      return ApiResult.err(_parseError(res, 'Login failed'));
    } catch (e) {
      return ApiResult.err(_friendlyError(e));
    }
  }

  static Future<ApiResult<Map<String, dynamic>>> getMe() async {
    if (_token == null) return ApiResult.err('Not authenticated');
    try {
      final res = await http
          .get(Uri.parse('$kApiBaseUrl/api/auth/me'), headers: _authHeaders)
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        return ApiResult.ok(jsonDecode(res.body) as Map<String, dynamic>);
      }
      return ApiResult.err(_parseError(res, 'Failed to get profile'));
    } catch (e) {
      return ApiResult.err(_friendlyError(e));
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Devices
  // ─────────────────────────────────────────────────────────────────────────

  static Future<ApiResult<Map<String, dynamic>>> registerDevice({
    required String deviceId,
    required String deviceName,
    String connectionType = 'BLE',
  }) async {
    if (_token == null) return ApiResult.err('Not authenticated');
    try {
      final res = await http
          .post(
            Uri.parse('$kApiBaseUrl/api/devices'),
            headers: _authHeaders,
            body: jsonEncode({
              'device_id': deviceId,
              'device_name': deviceName,
              'connection_type': connectionType,
            }),
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 201 || res.statusCode == 200) {
        return ApiResult.ok(jsonDecode(res.body) as Map<String, dynamic>);
      }
      return ApiResult.err(_parseError(res, 'Device registration failed'));
    } catch (e) {
      return ApiResult.err(_friendlyError(e));
    }
  }

  static Future<ApiResult<List<Map<String, dynamic>>>> getDevices() async {
    if (_token == null) return ApiResult.err('Not authenticated');
    try {
      final res = await http
          .get(Uri.parse('$kApiBaseUrl/api/devices'), headers: _authHeaders)
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final list = jsonDecode(res.body) as List;
        return ApiResult.ok(list.cast<Map<String, dynamic>>());
      }
      return ApiResult.err(_parseError(res, 'Failed to fetch devices'));
    } catch (e) {
      return ApiResult.err(_friendlyError(e));
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Readings
  // ─────────────────────────────────────────────────────────────────────────

  static Future<ApiResult<Map<String, dynamic>>> storeReading({
    required String deviceId,
    required String rawValue,
    String? readingType,
    double? value,
    String? unit,
    String connectionMode = 'BLE',
  }) async {
    if (_token == null) return ApiResult.err('Not authenticated');
    try {
      final body = <String, dynamic>{
        'device_id': deviceId,
        'raw_value': rawValue,
        'connection_mode': connectionMode,
      };
      if (readingType != null) body['reading_type'] = readingType;
      if (value != null) body['value'] = value;
      if (unit != null) body['unit'] = unit;

      final res = await http
          .post(
            Uri.parse('$kApiBaseUrl/api/readings'),
            headers: _authHeaders,
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 10));

      if (res.statusCode == 201) {
        return ApiResult.ok(jsonDecode(res.body) as Map<String, dynamic>);
      }
      return ApiResult.err(_parseError(res, 'Failed to store reading'));
    } catch (e) {
      return ApiResult.err(_friendlyError(e));
    }
  }

  static Future<ApiResult<List<Map<String, dynamic>>>> getReadings({
    String? deviceId,
    int limit = 100,
    int skip = 0,
  }) async {
    if (_token == null) return ApiResult.err('Not authenticated');
    try {
      final params = <String, String>{
        'limit': limit.toString(),
        'skip': skip.toString(),
      };
      if (deviceId != null) params['device_id'] = deviceId;
      final uri = Uri.parse(
        '$kApiBaseUrl/api/readings',
      ).replace(queryParameters: params);
      final res = await http
          .get(uri, headers: _authHeaders)
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final list = jsonDecode(res.body) as List;
        return ApiResult.ok(list.cast<Map<String, dynamic>>());
      }
      return ApiResult.err(_parseError(res, 'Failed to fetch readings'));
    } catch (e) {
      return ApiResult.err(_friendlyError(e));
    }
  }

  static Future<int> getReadingCount() async {
    if (_token == null) return 0;
    try {
      final res = await http
          .get(
            Uri.parse('$kApiBaseUrl/api/readings/count'),
            headers: _authHeaders,
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        return (jsonDecode(res.body)['count'] as num).toInt();
      }
    } catch (_) {}
    return 0;
  }
}