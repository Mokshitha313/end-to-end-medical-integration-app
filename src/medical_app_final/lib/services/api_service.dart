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
// ApiService
// ─────────────────────────────────────────────────────────────────────────────

class ApiService {
  static String? _token;
  static Map<String, dynamic>? _currentUser;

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
      default:  return '$fallback (HTTP ${res.statusCode}). Please try again.';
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

  // ── Auth ──────────────────────────────────────────────────────────────────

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
              'name': name, 'phone': phone,
              'email': email, 'password': password,
            }),
          )
          .timeout(const Duration(seconds: 15));
      if (res.statusCode == 201) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        await _persist(body['access_token'] as String, body['user'] as Map<String, dynamic>);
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
        await _persist(body['access_token'] as String, body['user'] as Map<String, dynamic>);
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
      if (res.statusCode == 200) return ApiResult.ok(jsonDecode(res.body) as Map<String, dynamic>);
      return ApiResult.err(_parseError(res, 'Failed to get profile'));
    } catch (e) {
      return ApiResult.err(_friendlyError(e));
    }
  }

  // ── Devices ───────────────────────────────────────────────────────────────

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

  // ── Readings ──────────────────────────────────────────────────────────────

  static Future<ApiResult<Map<String, dynamic>>> storeReading({
    required String deviceId,
    required String rawValue,
    String? readingType,
    double? value,
    String? unit,
    String connectionMode = 'BLE',
    String? sessionId,
  }) async {
    if (_token == null) return ApiResult.err('Not authenticated');
    try {
      final body = <String, dynamic>{
        'device_id': deviceId,
        'raw_value': rawValue,
        'connection_mode': connectionMode,
      };
      if (readingType != null) body['reading_type'] = readingType;
      if (value       != null) body['value']        = value;
      if (unit        != null) body['unit']         = unit;
      if (sessionId   != null) body['session_id']   = sessionId;

      final res = await http
          .post(
            Uri.parse('$kApiBaseUrl/api/readings'),
            headers: _authHeaders,
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 201) return ApiResult.ok(jsonDecode(res.body) as Map<String, dynamic>);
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
        'skip':  skip.toString(),
      };
      if (deviceId != null) params['device_id'] = deviceId;
      final uri = Uri.parse('$kApiBaseUrl/api/readings').replace(queryParameters: params);
      final res = await http.get(uri, headers: _authHeaders).timeout(const Duration(seconds: 10));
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
          .get(Uri.parse('$kApiBaseUrl/api/readings/count'), headers: _authHeaders)
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        return (jsonDecode(res.body)['count'] as num).toInt();
      }
    } catch (_) {}
    return 0;
  }

  // ── Sessions ──────────────────────────────────────────────────────────────

  /// Start a new recording session. Returns the session_id string.
  /// The backend /api/sessions/start expects device_id and device_name
  /// as QUERY PARAMETERS (FastAPI Query params, not a body model).
  static Future<String?> startSession({
    required String deviceId,
    required String deviceName,
  }) async {
    if (_token == null) {
      return null;
    }
    try {
      // Build URL with query params — matches FastAPI signature:
      // async def start_session(device_id: str, device_name: str = ...)
      final uri = Uri.parse('$kApiBaseUrl/api/sessions/start').replace(
        queryParameters: {
          'device_id':   deviceId,
          'device_name': deviceName,
        },
      );

      final res = await http
          .post(
            uri,
            // No body — backend reads from query params only.
            // Must NOT send Content-Type: application/json with empty body
            // as some servers reject it. Send auth header only.
            headers: {
              'Authorization': 'Bearer $_token',
            },
          )
          .timeout(const Duration(seconds: 15));

      if (res.statusCode == 201) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        return body['session_id'] as String?;
      }

      // Log the actual server error so it shows in Flutter debug console
      // ignore: avoid_print
      print('[ApiService] startSession failed: HTTP ${res.statusCode} — ${res.body}');
      return null;
    } catch (e) {
      // ignore: avoid_print
      print('[ApiService] startSession exception: $e');
      return null;
    }
  }

  /// Stop (close) an existing session.
  static Future<Map<String, dynamic>?> stopSession(String sessionId) async {
    if (_token == null) return null;
    try {
      final res = await http
          .post(
            Uri.parse('$kApiBaseUrl/api/sessions/$sessionId/stop'),
            headers: {
              'Authorization': 'Bearer $_token',
            },
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        return jsonDecode(res.body) as Map<String, dynamic>;
      }
      // ignore: avoid_print
      print('[ApiService] stopSession failed: HTTP ${res.statusCode} — ${res.body}');
    } catch (e) {
      // ignore: avoid_print
      print('[ApiService] stopSession exception: $e');
    }
    return null;
  }

  /// Fetch all sessions for the current user.
  static Future<ApiResult<List<Map<String, dynamic>>>> getSessions({
    int limit = 50,
  }) async {
    if (_token == null) return ApiResult.err('Not authenticated');
    try {
      final uri = Uri.parse('$kApiBaseUrl/api/sessions')
          .replace(queryParameters: {'limit': limit.toString()});
      final res = await http.get(uri, headers: _authHeaders).timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final list = jsonDecode(res.body) as List;
        return ApiResult.ok(list.cast<Map<String, dynamic>>());
      }
      return ApiResult.err(_parseError(res, 'Failed to fetch sessions'));
    } catch (e) {
      return ApiResult.err(_friendlyError(e));
    }
  }

  /// Fetch all readings that belong to a specific session.
  static Future<ApiResult<List<Map<String, dynamic>>>> getSessionReadings(
    String sessionId, {
    String? readingType,
  }) async {
    if (_token == null) return ApiResult.err('Not authenticated');
    try {
      final params = <String, String>{};
      if (readingType != null) params['reading_type'] = readingType;
      final uri = Uri.parse('$kApiBaseUrl/api/sessions/$sessionId/readings')
          .replace(queryParameters: params.isEmpty ? null : params);
      final res = await http.get(uri, headers: _authHeaders).timeout(const Duration(seconds: 15));
      if (res.statusCode == 200) {
        final list = jsonDecode(res.body) as List;
        return ApiResult.ok(list.cast<Map<String, dynamic>>());
      }
      return ApiResult.err(_parseError(res, 'Failed to fetch session readings'));
    } catch (e) {
      return ApiResult.err(_friendlyError(e));
    }
  }

  /// Delete a session (and all its readings).
  static Future<bool> deleteSession(String sessionId) async {
    if (_token == null) return false;
    try {
      final res = await http
          .delete(
            Uri.parse('$kApiBaseUrl/api/sessions/$sessionId'),
            headers: _authHeaders,
          )
          .timeout(const Duration(seconds: 10));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }
}