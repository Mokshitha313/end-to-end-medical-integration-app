import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../config.dart';

class ApiResult<T> {
  final bool success;
  final T? data;
  final String? error;

  ApiResult._({required this.success, this.data, this.error});
  factory ApiResult.ok(T data) => ApiResult._(success: true, data: data);
  factory ApiResult.err(String msg) => ApiResult._(success: false, error: msg);
}

class ApiService {
  static String? _token;
  static Map<String, dynamic>? _currentUser;

  static Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    _token = prefs.getString('jwt_token');
    final userData = prefs.getString('user_data');
    if (userData != null) _currentUser = jsonDecode(userData) as Map<String, dynamic>;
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
        final d = body['detail'];
        return d is String ? d : d.toString();
      }
    } catch (_) {}
    switch (res.statusCode) {
      case 400: return 'Invalid details. Please check and try again.';
      case 401: return 'Incorrect email or password.';
      case 403: return 'Access denied. Please login again.';
      case 404: return 'Not found.';
      case 409: return 'Already exists.';
      case 500: return 'Server error. Please try again later.';
      default:  return '$fallback. Please try again.';
    }
  }

  static String _friendlyError(dynamic e) {
    if (e is SocketException) return 'Cannot connect to server. Check your connection.';
    final msg = e.toString();
    if (msg.contains('TimeoutException') || msg.contains('timed out')) return 'Connection timed out.';
    if (msg.contains('SocketException') || msg.contains('Connection refused')) return 'Cannot reach server.';
    return 'Something went wrong. Please try again.';
  }

  static List<Map<String, dynamic>> _toMapList(dynamic body) {
    if (body is! List) return <Map<String, dynamic>>[];
    return body.whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
  }

  // ── Auth ─────────────────────────────────────────────────────────────────
  static Future<ApiResult<Map<String, dynamic>>> register({
    required String name, required String phone,
    required String email, required String password,
  }) async {
    try {
      final res = await http.post(
        Uri.parse('$kApiBaseUrl/api/auth/register'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'name': name, 'phone': phone, 'email': email, 'password': password}),
      ).timeout(const Duration(seconds: 15));
      if (res.statusCode == 201) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        await _persist(body['access_token'] as String, body['user'] as Map<String, dynamic>);
        return ApiResult.ok(body);
      }
      return ApiResult.err(_parseError(res, 'Registration failed'));
    } catch (e) { return ApiResult.err(_friendlyError(e)); }
  }

  static Future<ApiResult<Map<String, dynamic>>> login({
    required String email, required String password,
  }) async {
    try {
      final res = await http.post(
        Uri.parse('$kApiBaseUrl/api/auth/login'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'email': email, 'password': password}),
      ).timeout(const Duration(seconds: 15));
      if (res.statusCode == 200) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        await _persist(body['access_token'] as String, body['user'] as Map<String, dynamic>);
        return ApiResult.ok(body);
      }
      return ApiResult.err(_parseError(res, 'Login failed'));
    } catch (e) { return ApiResult.err(_friendlyError(e)); }
  }

  // ── Devices ──────────────────────────────────────────────────────────────
  static Future<ApiResult<Map<String, dynamic>>> registerDevice({
    required String deviceId, required String deviceName,
    String connectionType = 'BLE',
  }) async {
    if (_token == null) return ApiResult.err('Not authenticated');
    try {
      final res = await http.post(
        Uri.parse('$kApiBaseUrl/api/devices'),
        headers: _authHeaders,
        body: jsonEncode({'device_id': deviceId, 'device_name': deviceName, 'connection_type': connectionType}),
      ).timeout(const Duration(seconds: 10));
      if (res.statusCode == 201 || res.statusCode == 200) return ApiResult.ok(jsonDecode(res.body));
      return ApiResult.err(_parseError(res, 'Device registration failed'));
    } catch (e) { return ApiResult.err(_friendlyError(e)); }
  }

  // ── Patients ─────────────────────────────────────────────────────────────
  static Future<ApiResult<List>> getPatients() async {
    if (_token == null) return ApiResult.err('Not authenticated');
    try {
      final res = await http.get(Uri.parse('$kApiBaseUrl/api/patients'), headers: _authHeaders)
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) return ApiResult.ok(jsonDecode(res.body) as List);
      return ApiResult.err(_parseError(res, 'Failed to fetch patients'));
    } catch (e) { return ApiResult.err(_friendlyError(e)); }
  }

  static Future<ApiResult<Map<String, dynamic>>> createPatient(Map<String, dynamic> data) async {
    if (_token == null) return ApiResult.err('Not authenticated');
    try {
      final res = await http.post(
        Uri.parse('$kApiBaseUrl/api/patients'),
        headers: _authHeaders, body: jsonEncode(data),
      ).timeout(const Duration(seconds: 10));
      if (res.statusCode == 201) return ApiResult.ok(jsonDecode(res.body));
      return ApiResult.err(_parseError(res, 'Failed to create patient'));
    } catch (e) { return ApiResult.err(_friendlyError(e)); }
  }

  static Future<ApiResult<Map<String, dynamic>>> updatePatient(
      String id, Map<String, dynamic> data) async {
    if (_token == null) return ApiResult.err('Not authenticated');
    try {
      final res = await http.put(
        Uri.parse('$kApiBaseUrl/api/patients/$id'),
        headers: _authHeaders, body: jsonEncode(data),
      ).timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) return ApiResult.ok(jsonDecode(res.body));
      return ApiResult.err(_parseError(res, 'Failed to update patient'));
    } catch (e) { return ApiResult.err(_friendlyError(e)); }
  }

  static Future<ApiResult<void>> deletePatient(String id) async {
    if (_token == null) return ApiResult.err('Not authenticated');
    try {
      final res = await http.delete(
        Uri.parse('$kApiBaseUrl/api/patients/$id'), headers: _authHeaders,
      ).timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) return ApiResult.ok(null);
      return ApiResult.err(_parseError(res, 'Failed to delete patient'));
    } catch (e) { return ApiResult.err(_friendlyError(e)); }
  }

  static Future<int> getPatientReadingCount(String patientId) async {
    if (_token == null) return 0;
    try {
      final uri = Uri.parse('$kApiBaseUrl/api/readings/count')
          .replace(queryParameters: {'patient_id': patientId});
      final res = await http.get(uri, headers: _authHeaders).timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) return (jsonDecode(res.body)['count'] as num).toInt();
    } catch (_) {}
    return 0;
  }

  // ── Sessions ─────────────────────────────────────────────────────────────
  static Future<ApiResult<Map<String, dynamic>>> startSession({
    String? patientId, required String deviceId, String? sessionName,
  }) async {
    if (_token == null) return ApiResult.err('Not authenticated');
    try {
      final body = <String, dynamic>{
        'device_id': deviceId,
        'patient_id': patientId,
        if (sessionName != null) 'session_name': sessionName,
      };
      final res = await http.post(
        Uri.parse('$kApiBaseUrl/api/sessions'),
        headers: _authHeaders, body: jsonEncode(body),
      ).timeout(const Duration(seconds: 25));
      if (res.statusCode == 201) return ApiResult.ok(jsonDecode(res.body));
      return ApiResult.err(_parseError(res, 'Failed to start session'));
    } catch (e) { return ApiResult.err(_friendlyError(e)); }
  }

  static Future<ApiResult<Map<String, dynamic>>> endSession(
    String sessionId, {
    String? notes,
    int? durationSeconds,
  }) async {
    if (_token == null) return ApiResult.err('Not authenticated');
    try {
      final res = await http.post(
        Uri.parse('$kApiBaseUrl/api/sessions/$sessionId/end'),
        headers: _authHeaders,
        body: jsonEncode({
          'notes': notes,
          if (durationSeconds != null) 'duration_seconds': durationSeconds,
        }),
      ).timeout(const Duration(seconds: 25));
      if (res.statusCode == 200) return ApiResult.ok(jsonDecode(res.body));
      return ApiResult.err(_parseError(res, 'Failed to end session'));
    } catch (e) { return ApiResult.err(_friendlyError(e)); }
  }

  static Future<ApiResult<List<Map<String, dynamic>>>> getSessions({
    String? patientId, bool? activeOnly, int? limit,
  }) async {
    if (_token == null) return ApiResult.err('Not authenticated');
    try {
      final params = <String, String>{};
      if (patientId != null) params['patient_id'] = patientId;
      if (activeOnly != null) params['active_only'] = activeOnly.toString();
      final uri = Uri.parse('$kApiBaseUrl/api/sessions').replace(queryParameters: params);
      final res = await http.get(uri, headers: _authHeaders).timeout(const Duration(seconds: 25));
      if (res.statusCode == 200) {
        final rows = _toMapList(jsonDecode(res.body));
        final trimmed = (limit != null && limit >= 0) ? rows.take(limit).toList() : rows;
        return ApiResult.ok(trimmed);
      }
      return ApiResult.err(_parseError(res, 'Failed to fetch sessions'));
    } catch (e) { return ApiResult.err(_friendlyError(e)); }
  }

  static Future<ApiResult<List<Map<String, dynamic>>>> getActiveSessions() async {
    if (_token == null) return ApiResult.err('Not authenticated');
    try {
      final uri = Uri.parse('$kApiBaseUrl/api/sessions/active');
      final res = await http.get(uri, headers: _authHeaders).timeout(const Duration(seconds: 25));
      if (res.statusCode == 200) return ApiResult.ok(_toMapList(jsonDecode(res.body)));
      return ApiResult.err(_parseError(res, 'Failed to fetch active sessions'));
    } catch (e) { return ApiResult.err(_friendlyError(e)); }
  }

  static Future<bool> deleteSession(String sessionId) async {
    if (_token == null) return false;
    try {
      final res = await http.delete(
        Uri.parse('$kApiBaseUrl/api/sessions/$sessionId'), headers: _authHeaders,
      ).timeout(const Duration(seconds: 10));
      return res.statusCode == 200;
    } catch (_) { return false; }
  }

  // ── Readings ─────────────────────────────────────────────────────────────
  static Future<ApiResult<Map<String, dynamic>>> storeReading({
    required String deviceId, required String rawValue,
    String? readingType, double? value, String? unit,
    String connectionMode = 'BLE', String? sessionId, String? patientId,
    String? audioData, List<double>? signalPoints,
  }) async {
    if (_token == null) return ApiResult.err('Not authenticated');
    try {
      final body = <String, dynamic>{
        'device_id': deviceId, 'raw_value': rawValue, 'connection_mode': connectionMode,
        if (readingType != null) 'reading_type': readingType,
        if (value != null) 'value': value,
        if (unit != null) 'unit': unit,
        if (sessionId != null) 'session_id': sessionId,
        'patient_id': patientId,
        if (audioData != null) 'audio_data': audioData,
        if (signalPoints != null && signalPoints.isNotEmpty) 'signal_points': signalPoints,
      };
      final res = await http.post(
        Uri.parse('$kApiBaseUrl/api/readings'),
        headers: _authHeaders, body: jsonEncode(body),
      ).timeout(const Duration(seconds: 25));
      if (res.statusCode == 201) return ApiResult.ok(jsonDecode(res.body));
      return ApiResult.err(_parseError(res, 'Failed to store reading'));
    } catch (e) { return ApiResult.err(_friendlyError(e)); }
  }

  static Future<ApiResult<List<Map<String, dynamic>>>> getReadings({
    String? deviceId, String? patientId, String? sessionId,
    String? readingType, String? connectionMode, String? startDate, String? endDate,
    bool audioOnly = false,
    int limit = 100, int skip = 0,
  }) async {
    if (_token == null) return ApiResult.err('Not authenticated');
    try {
      final params = <String, String>{
        'limit': limit.toString(), 'skip': skip.toString(),
        if (deviceId != null) 'device_id': deviceId,
        if (patientId != null) 'patient_id': patientId,
        if (sessionId != null) 'session_id': sessionId,
        if (readingType != null) 'reading_type': readingType,
        if (connectionMode != null) 'connection_mode': connectionMode,
        if (startDate != null) 'start_date': startDate,
        if (endDate != null) 'end_date': endDate,
        if (audioOnly) 'audio_only': 'true',
      };
      final uri = Uri.parse('$kApiBaseUrl/api/readings').replace(queryParameters: params);
      final res = await http.get(uri, headers: _authHeaders).timeout(const Duration(seconds: 25));
      if (res.statusCode == 200) return ApiResult.ok(_toMapList(jsonDecode(res.body)));
      return ApiResult.err(_parseError(res, 'Failed to fetch readings'));
    } catch (e) { return ApiResult.err(_friendlyError(e)); }
  }

  static Future<ApiResult<List<Map<String, dynamic>>>> getSessionReadings(
    String sessionId, {int limit = 500, int skip = 0}
  ) async {
    return getReadings(sessionId: sessionId, limit: limit, skip: skip);
  }

  static Future<ApiResult<Map<String, dynamic>>> getReadingSummary({String? patientId}) async {
    if (_token == null) return ApiResult.err('Not authenticated');
    try {
      final params = <String, String>{if (patientId != null) 'patient_id': patientId};
      final uri = Uri.parse('$kApiBaseUrl/api/readings/summary').replace(queryParameters: params);
      final res = await http.get(uri, headers: _authHeaders).timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) return ApiResult.ok(jsonDecode(res.body) as Map<String, dynamic>);
      return ApiResult.err(_parseError(res, 'Failed to fetch summary'));
    } catch (e) { return ApiResult.err(_friendlyError(e)); }
  }

  static Future<int> getReadingCount() async {
    if (_token == null) return 0;
    try {
      final res = await http.get(
        Uri.parse('$kApiBaseUrl/api/readings/count'), headers: _authHeaders,
      ).timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) return (jsonDecode(res.body)['count'] as num).toInt();
    } catch (_) {}
    return 0;
  }

  // ── Audio Upload ──────────────────────────────────────────────────────────
  static Future<ApiResult<Map<String, dynamic>>> submitAudioRecording({
    required String deviceId,
    required Uint8List audioBytes,
    required String fileName,
    String? patientId,
    Duration? duration,
    List<double>? signalPoints,
    String connectionMode = 'BLE',
  }) async {
    if (_token == null) return ApiResult.err('Not authenticated');
    try {
      final sessionName = patientId == null
          ? 'Unassigned ${DateTime.now().toString().substring(11, 19)}'
          : 'Session ${DateTime.now().toString().substring(0, 16)}';

      // FIX: removed `notes:` — startSession does not have that parameter
      final startResult = await startSession(
        patientId: patientId,
        deviceId: deviceId,
        sessionName: sessionName,
      );

      if (!startResult.success || startResult.data == null) {
        return ApiResult.err(startResult.error ?? 'Failed to create audio session');
      }

      final sessionId = (startResult.data as Map<String, dynamic>)['id'] as String?;
      if (sessionId == null || sessionId.isEmpty) {
        return ApiResult.err('Failed to create audio session');
      }

      final audioBase64 = base64Encode(audioBytes);
      final storeResult = await storeReading(
        deviceId: deviceId,
        rawValue: fileName,
        readingType: 'AUDIO',
        value: duration?.inSeconds.toDouble(),
        unit: duration != null ? 'sec' : null,
        sessionId: sessionId,
        patientId: patientId,
        connectionMode: connectionMode,
        audioData: audioBase64,
        signalPoints: signalPoints,
      );

      if (!storeResult.success || storeResult.data == null) {
        return ApiResult.err(storeResult.error ?? 'Failed to upload audio recording');
      }

      // Store waveform sample points as numeric readings for visualization
      final endResult = await endSession(
        sessionId,
        notes: 'Audio recording uploaded',
        durationSeconds: duration?.inSeconds,
      );

      if (!endResult.success) {
        return ApiResult.err(endResult.error ?? 'Audio uploaded, but session finalization failed');
      }

      return ApiResult.ok({
        'session': startResult.data,
        'reading': storeResult.data,
        'ended_session': endResult.data,
      });
    } catch (e) {
      return ApiResult.err(_friendlyError(e));
    }
  }
}                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 