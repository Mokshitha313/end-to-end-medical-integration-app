import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:fl_chart/fl_chart.dart';
import '../models/bluetooth_device.dart';
import '../models/patient_model.dart';
import '../services/api_service.dart';
import '../services/device_connection_service.dart';
import '../services/recording_constants.dart';

// ─────────────────────────────────────────────────────────────────────────────
// NUS UUIDs (must match ESP32 firmware)
// ─────────────────────────────────────────────────────────────────────────────
const _uartServiceUuid = '6e400001-b5a3-f393-e0a9-e50e24dcca9e';
const _uartTxCharUuid  = '6e400002-b5a3-f393-e0a9-e50e24dcca9e'; // write
const _uartRxCharUuid  = '6e400003-b5a3-f393-e0a9-e50e24dcca9e'; // notify

// ─────────────────────────────────────────────────────────────────────────────
// Known medical / sensor parameter definitions
// Add new sensors here — everything else updates automatically.
// ─────────────────────────────────────────────────────────────────────────────
class _ParamDef {
  final String label;
  final String unit;
  final IconData icon;
  final Color color;
  final double normalMin;
  final double normalMax;
  final double warnMin;
  final double warnMax;

  const _ParamDef({
    required this.label,
    required this.unit,
    required this.icon,
    required this.color,
    required this.normalMin,
    required this.normalMax,
    required this.warnMin,
    required this.warnMax,
  });
}

const _params = <String, _ParamDef>{
  // ── DHT11 ──
  'TEMP': _ParamDef(
    label: 'Temperature',
    unit: '°C',
    icon: Icons.thermostat_rounded,
    color: Color(0xFFE8A020),
    normalMin: 36.0,
    normalMax: 37.5,
    warnMin: 10.0,
    warnMax: 45.0,
  ),
  // HUMIDITY = what your firmware actually sends
  'HUMIDITY': _ParamDef(
    label: 'Humidity',
    unit: '%',
    icon: Icons.water_drop_rounded,
    color: Color(0xFF1A8FD1),
    normalMin: 30.0,
    normalMax: 70.0,
    warnMin: 10.0,
    warnMax: 90.0,
  ),
  // HUM = short alias (kept for backwards compat)
  'HUM': _ParamDef(
    label: 'Humidity',
    unit: '%',
    icon: Icons.water_drop_rounded,
    color: Color(0xFF1A8FD1),
    normalMin: 30.0,
    normalMax: 70.0,
    warnMin: 10.0,
    warnMax: 90.0,
  ),
  // ── Microphone / Stethoscope ──
  'AUDIO': _ParamDef(
    label: 'Audio',
    unit: '',
    icon: Icons.graphic_eq_rounded,
    color: Color(0xFF6C5CE7),
    normalMin: -1.0,
    normalMax: 1.0,
    warnMin: -1.0,
    warnMax: 1.0,
  ),
  // ── Medical sensors (future use) ──
  'HR': _ParamDef(
    label: 'Heart Rate',
    unit: 'BPM',
    icon: Icons.favorite_rounded,
    color: Color(0xFFD63031),
    normalMin: 60,
    normalMax: 100,
    warnMin: 50,
    warnMax: 120,
  ),
  'SPO2': _ParamDef(
    label: 'SpO\u2082',
    unit: '%',
    icon: Icons.water_drop_rounded,
    color: Color(0xFF0D9E8A),
    normalMin: 95,
    normalMax: 100,
    warnMin: 90,
    warnMax: 100,
  ),
  'BPSYS': _ParamDef(
    label: 'BP Systolic',
    unit: 'mmHg',
    icon: Icons.show_chart_rounded,
    color: Color(0xFF6C5CE7),
    normalMin: 90,
    normalMax: 120,
    warnMin: 80,
    warnMax: 140,
  ),
  'BPDIA': _ParamDef(
    label: 'BP Diastolic',
    unit: 'mmHg',
    icon: Icons.show_chart_rounded,
    color: Color(0xFFA29BFE),
    normalMin: 60,
    normalMax: 80,
    warnMin: 50,
    warnMax: 90,
  ),
  'GLUCOSE': _ParamDef(
    label: 'Glucose',
    unit: 'mg/dL',
    icon: Icons.opacity_rounded,
    color: Color(0xFF00B894),
    normalMin: 70,
    normalMax: 140,
    warnMin: 60,
    warnMax: 180,
  ),
};

// ─────────────────────────────────────────────────────────────────────────────
// A single parsed reading with history for in-screen chart
// ─────────────────────────────────────────────────────────────────────────────
class _Reading {
  final String key;
  final double value;
  final DateTime time;

  _Reading({required this.key, required this.value, required this.time});

  _ParamDef? get def => _params[key];

  Color get statusColor {
    final d = def;
    if (d == null) return Colors.grey;
    if (value >= d.normalMin && value <= d.normalMax) return const Color(0xFF0D9E8A);
    if (value >= d.warnMin   && value <= d.warnMax)   return const Color(0xFFE8A020);
    return const Color(0xFFD63031);
  }
}

class _RecordingAssignment {
  final String? patientId;
  final String sessionName;

  const _RecordingAssignment({
    required this.patientId,
    required this.sessionName,
  });
}

class _RecordingAssignmentSheet extends StatelessWidget {
  final List<PatientModel> patients;
  final String unassignedName;

  const _RecordingAssignmentSheet({
    required this.patients,
    required this.unassignedName,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFFF0F6FC),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey[300],
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'Assign Recording',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: Color(0xFF0D3B66),
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Choose a patient or save as unassigned recording.',
            style: TextStyle(fontSize: 13, color: Color(0xFF5E7A99)),
          ),
          const SizedBox(height: 14),
          ListTile(
            tileColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            leading: const Icon(Icons.inventory_2_rounded, color: Color(0xFF1A8FD1)),
            title: Text(unassignedName),
            subtitle: const Text('Unassigned recording'),
            onTap: () => Navigator.pop(
              context,
              _RecordingAssignment(
                patientId: null,
                sessionName: unassignedName,
              ),
            ),
          ),
          const SizedBox(height: 10),
          if (patients.isNotEmpty)
            ...patients.map((p) => Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    tileColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    leading: const Icon(Icons.person_rounded, color: Color(0xFF0D9E8A)),
                    title: Text(p.name),
                    subtitle: Text('Assign to ${p.name}'),
                    onTap: () => Navigator.pop(
                      context,
                      _RecordingAssignment(
                        patientId: p.id,
                        sessionName: 'Session ${DateTime.now().toString().substring(0, 16)}',
                      ),
                    ),
                  ),
                )),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// LiveDataScreen
// ─────────────────────────────────────────────────────────────────────────────
class LiveDataScreen extends StatefulWidget {
  final BluetoothDeviceModel device;
  final PatientModel? patient;   // ← selected patient (null = no patient)

  const LiveDataScreen({super.key, required this.device, this.patient});

  @override
  State<LiveDataScreen> createState() => _LiveDataScreenState();
}

class _LiveDataScreenState extends State<LiveDataScreen>
    with TickerProviderStateMixin {
  // ── BLE ──
  BluetoothCharacteristic? _txChar;
  BluetoothCharacteristic? _rxChar;
  StreamSubscription<List<int>>? _rxSub;
  StreamSubscription<bool>? _connSub;
  final StringBuffer _buf = StringBuffer();

  // ── State ──
  bool _isConnected = true;
  bool _isReady     = false;
  String _initMsg   = 'Setting up BLE UART\u2026';

  // Latest reading per key
  final Map<String, _Reading> _latest = {};
  // History for in-screen chart: key → list of (time, value)
  final Map<String, List<_Reading>> _history = {};
  static const int _maxHistory = 50; // keep last 50 points per param

  // Raw log
  final List<String> _rawLog = [];

  // Backend save throttle
  final Map<String, DateTime> _lastSaved = {};

  // Tab: 0 = cards, 1 = chart, 2 = raw log
  late TabController _tabCtrl;

  // Pulse animation
  late AnimationController _pulseCtrl;
  late Animation<double> _pulseAnim;

  // Which param is selected in chart tab
  String? _chartKey;

  // ── Session recording ────────────────────────────────────────────────────
  String? _sessionId;          // null = not recording
  bool _isRecording = false;
  DateTime? _sessionStart;
  Timer? _recordingTimer;      // ticks every second to update elapsed display

  @override
  void initState() {
    super.initState();

    _tabCtrl = TabController(length: 3, vsync: this);

    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);
    _pulseAnim = Tween<double>(begin: 0.96, end: 1.04)
        .animate(CurvedAnimation(parent: _pulseCtrl, curve: Curves.easeInOut));

    // Listen to DeviceConnectionService instead of raw bleDevice.connectionState.
    // The raw stream replays a stale 'disconnected' event on subscribe, causing
    // a false red banner for ~2s on entry. The service stream only fires on
    // real state changes — no replay, no false flashes.
    _connSub = DeviceConnectionService.instance.connectionStateStream.listen((connected) {
      if (!mounted) return;
      setState(() => _isConnected = connected);
    });
    _setupUart();

    // Register device with backend (fire-and-forget)
    ApiService.registerDevice(
      deviceId:   widget.device.id,
      deviceName: widget.device.name,
    );
  }

  @override
  void dispose() {
    // Do NOT stop the session on dispose — if user navigates away while
    // recording, the session continues in the background. It is only stopped
    // when the user explicitly presses Stop.
    _recordingTimer?.cancel();
    _tabCtrl.dispose();
    _pulseCtrl.dispose();
    _rxSub?.cancel();
    _connSub?.cancel();
    super.dispose();
  }

  // ── BLE setup ────────────────────────────────────────────────────────────────

  Future<void> _setupUart() async {
    try {
      List<BluetoothService> services = widget.device.bleDevice.servicesList;
      if (services.isEmpty) {
        services = await widget.device.bleDevice.discoverServices();
      }

      BluetoothService? uartSvc;
      for (final svc in services) {
        if (svc.serviceUuid.toString().toLowerCase() == _uartServiceUuid) {
          uartSvc = svc;
          break;
        }
      }
      uartSvc ??= services.firstWhere(
        (svc) {
          bool hasW = false, hasN = false;
          for (final c in svc.characteristics) {
            if (c.properties.write || c.properties.writeWithoutResponse) hasW = true;
            if (c.properties.notify || c.properties.indicate) hasN = true;
          }
          return hasW && hasN;
        },
        orElse: () => services.first,
      );

      // First pass: match by exact UUID
      for (final c in uartSvc.characteristics) {
        final uuid = c.characteristicUuid.toString().toLowerCase();
        if (uuid == _uartTxCharUuid) _txChar = c;  // 6e400002: App writes here
        if (uuid == _uartRxCharUuid) _rxChar = c;  // 6e400003: ESP32 notifies here
      }

      // Second pass: fallback by properties if UUIDs didn't match
      if (_txChar == null || _rxChar == null) {
        for (final c in uartSvc.characteristics) {
          if (_txChar == null &&
              (c.properties.write || c.properties.writeWithoutResponse)) {
            _txChar = c;
          } else if (_rxChar == null &&
              (c.properties.notify || c.properties.indicate)) {
            _rxChar = c;
          }
        }
      }

      debugPrint('TX char (write): \${_txChar?.characteristicUuid}');
      debugPrint('RX char (notify): \${_rxChar?.characteristicUuid}');

      if (_rxChar != null) {
        // Subscribe BEFORE setNotifyValue — iOS requires listener first
        _rxSub = _rxChar!.onValueReceived.listen(_onData);
        // Small delay for iOS BLE stack to settle
        await Future.delayed(const Duration(milliseconds: 300));
        await _rxChar!.setNotifyValue(true);
        debugPrint('Notifications enabled on RX char');
      } else {
        debugPrint('ERROR: RX characteristic not found!');
      }

      if (!mounted) return;
      setState(() {
        _isReady = true;
        _initMsg = _rxChar == null ? 'Notify characteristic not found' : '';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _initMsg = 'BLE setup error: \$e');
    }
  }

  void _onConnStateChanged(BluetoothConnectionState s) {
    if (!mounted) return;
    setState(() => _isConnected = s == BluetoothConnectionState.connected);
  }

  // ── Data parsing ─────────────────────────────────────────────────────────────

  void _onData(List<int> bytes) {
    if (bytes.isEmpty) return;
    final chunk = utf8.decode(bytes, allowMalformed: true);
    _buf.write(chunk);
    final full = _buf.toString();
    final lines = full.split('\n');
    _buf.clear();
    for (int i = 0; i < lines.length - 1; i++) {
      final line = lines[i].trim();
      if (line.isNotEmpty) _parseLine(line);
    }
    if (lines.last.isNotEmpty) _buf.write(lines.last);
  }

  void _parseLine(String line) {
    if (!mounted) return;
    setState(() {
      if (_rawLog.length > 200) _rawLog.removeAt(0);
      _rawLog.add(line);
    });

    // Skip status/error lines — show in raw log but don't plot
    if (line.startsWith('STATUS:') || line.startsWith('ERROR:') ||
        line.startsWith('CMD_UNKNOWN:')) {
      return;
    }

    // Try JSON: {"TEMP":25.4,"HUM":60.2}
    if (line.startsWith('{')) {
      try {
        final obj = jsonDecode(line) as Map<String, dynamic>;
        obj.forEach((k, v) {
          final q = double.tryParse(v.toString());
          if (q != null) _updateParam(k.toUpperCase(), q, line);
        });
        return;
      } catch (_) {}
    }

    // Try KEY:VALUE pairs: TEMP:25.4,HUM:60.2
    final pairs = line.split(',');
    bool anyParsed = false;
    for (final pair in pairs) {
      final idx = pair.indexOf(':');
      if (idx < 1) continue;
      final key = pair.substring(0, idx).trim().toUpperCase();
      final val = double.tryParse(pair.substring(idx + 1).trim());
      if (val != null) {
        _updateParam(key, val, line);
        anyParsed = true;
      }
    }

    // Fallback: whole line is a bare number → RAW
    if (!anyParsed) {
      final val = double.tryParse(line);
      if (val != null) _updateParam('RAW', val, line);
    }
  }

  void _updateParam(String key, double value, String rawLine) {
    final now  = DateTime.now();
    final reading = _Reading(key: key, value: value, time: now);

    if (mounted) {
      setState(() {
        _latest[key] = reading;
        // Keep recording buffer isolated to the active recording window only.
        if (_isRecording) {
          _history.putIfAbsent(key, () => []).add(reading);
          if (_history[key]!.length > _maxHistory) _history[key]!.removeAt(0);
        }
        // Auto-select first param for chart
        _chartKey ??= key;
      });
      
    }

    // Abnormal alert
    final def = _params[key];
    if (def != null && (value < def.warnMin || value > def.warnMax)) {
      _showAlert(key, value, def);
    }

    // Save to backend (throttle: once per 5 s per param)
    // Only save if we have a sessionId (i.e., we're in a patient's session)
    // Recordings without a sessionId are saved later when recording is finalized
    if (_sessionId != null) {
      final last = _lastSaved[key];
      if (last == null || now.difference(last).inSeconds >= 5) {
        _lastSaved[key] = now;
        ApiService.storeReading(
          deviceId:       widget.device.id,
          rawValue:       rawLine,
          readingType:    key,
          value:          value,
          unit:           def?.unit,
          connectionMode: 'BLE',
          sessionId:      _sessionId,
          patientId:      null,
        );
      }
    }
  }

  void _showAlert(String key, double value, _ParamDef def) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(
        '⚠️ ${def.label}: ${value.toStringAsFixed(1)} ${def.unit}',
        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
      ),
      backgroundColor: const Color(0xFFD63031),
      behavior: SnackBarBehavior.floating,
      margin: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      duration: const Duration(seconds: 4),
    ));
  }

  // ── Send command ──────────────────────────────────────────────────────────────

  Future<void> _sendCommand(String cmd) async {
    if (_txChar == null || !_isConnected) return;
    try {
      final bytes = utf8.encode('$cmd\n');
      if (_txChar!.properties.writeWithoutResponse) {
        await _txChar!.write(bytes, withoutResponse: true);
      } else {
        const mtu = 20;
        for (int i = 0; i < bytes.length; i += mtu) {
          final end = (i + mtu < bytes.length) ? i + mtu : bytes.length;
          await _txChar!.write(bytes.sublist(i, end), withoutResponse: false);
        }
      }
    } catch (e) {
      debugPrint('Send error: $e');
    }
  }

  // ── Session recording controls ────────────────────────────────────────────

  Future<void> _startRecording() async {
    // 1. Tell ESP32 to start streaming
    await _sendCommand('START');

    setState(() {
      _sessionId    = null;
      _isRecording  = true;
      _sessionStart = DateTime.now();
      _history.clear();
      _latest.clear();
      _lastSaved.clear();
    });

    // Tick every second to update elapsed time in the button
    _recordingTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _isRecording) setState(() {});
    });

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Row(
        children: [
          const Icon(Icons.fiber_manual_record, color: Colors.white, size: 14),
          const SizedBox(width: 8),
          const Text('Recording started',
              style: TextStyle(fontWeight: FontWeight.w600)),
        ],
      ),
      backgroundColor: const Color(0xFFD63031),
      behavior: SnackBarBehavior.floating,
      margin: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      duration: const Duration(seconds: 2),
    ));
  }

  Future<void> _stopRecording() async {
    if (!_isRecording) return;

    // 1. Tell ESP32 to stop
    await _sendCommand('STOP');

    // 2. Reset recording state
    final startedAt = _sessionStart;
    _recordingTimer?.cancel();
    _recordingTimer = null;
    setState(() {
      _isRecording  = false;
      _sessionId    = null;
      _sessionStart = null;
    });

    if (!mounted) return;
    final shouldSave = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Save Recording?'),
        content: const Text('Do you want to save this recording?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Do not save'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (shouldSave != true) {
      setState(() {
        _history.clear();
        _latest.clear();
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Recording discarded'),
        backgroundColor: Color(0xFF5E7A99),
        behavior: SnackBarBehavior.floating,
      ));
      return;
    }

    final assignment = widget.patient != null
        ? _RecordingAssignment(
            patientId: widget.patient!.id,
            sessionName: 'Session ${DateTime.now().toString().substring(0, 16)}',
          )
        : await _chooseRecordingAssignment();
    if (assignment == null) return;

    final duration = startedAt == null
        ? 0
        : DateTime.now().difference(startedAt).inSeconds;

    final startResult = await ApiService.startSession(
      patientId: assignment.patientId,
      deviceId: widget.device.id,
      sessionName: assignment.sessionName,
    );

    if (!mounted) return;
    if (!startResult.success || startResult.data == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(startResult.error ?? 'Failed to save recording'),
        backgroundColor: const Color(0xFFD63031),
        behavior: SnackBarBehavior.floating,
      ));
      return;
    }

    final sid = (startResult.data as Map<String, dynamic>)['id'] as String?;
    if (sid == null || sid.isEmpty) return;

    // Save all collected readings with the new session ID
    int readingsSaved = 0;
    for (final paramKey in _history.keys) {
      final readings = _history[paramKey] ?? [];
      for (final reading in readings) {
        final def = _params[paramKey];
        final result = await ApiService.storeReading(
          deviceId:       widget.device.id,
          rawValue:       '${reading.value}',
          readingType:    paramKey,
          value:          reading.value,
          unit:           def?.unit,
          connectionMode: 'BLE',
          sessionId:      sid,           // ← Link to the new session
          patientId:      assignment.patientId,
        );
        if (result.success) {
          readingsSaved++;
        }
      }
    }

    var endResult = await ApiService.endSession(
      sid,
      notes: 'Duration: ${duration}s',
      durationSeconds: duration,
    );

    if (!endResult.success) {
      await Future.delayed(const Duration(milliseconds: 400));
      endResult = await ApiService.endSession(
        sid,
        notes: 'Duration: ${duration}s',
        durationSeconds: duration,
      );
    }

    if (!endResult.success) {
      final err = (endResult.error ?? '').toLowerCase();
      if (err.contains('already ended')) {
        endResult = ApiResult.ok({
          'id': sid,
          'is_active': false,
          'duration_seconds': duration,
          'reading_count': readingsSaved,
        });
      }
    }

    if (!endResult.success) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('⚠️ Session finalization failed: ${endResult.error}'),
          backgroundColor: const Color(0xFFD63031),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 5),
        ));
      }
      return;
    }

    // Keep frontend count aligned immediately after explicit save loop.
    if (endResult.data != null) {
      (endResult.data as Map<String, dynamic>)['reading_count'] = readingsSaved;
    }

    if (!mounted) return;
    final mins = (duration ~/ 60).toString().padLeft(2, '0');
    final secs = (duration % 60).toString().padLeft(2, '0');
    
    // Clear collected readings for next recording
    _history.clear();
    _latest.clear();
    
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(
        'Recording saved as ${assignment.sessionName} ($mins:$secs)',
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      backgroundColor: const Color(0xFF0D9E8A),
      behavior: SnackBarBehavior.floating,
      margin: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      duration: const Duration(seconds: 3),
    ));
  }

  Future<_RecordingAssignment?> _chooseRecordingAssignment() async {
    final patientResult = await ApiService.getPatients();
    if (!mounted) return null;

    final patients = patientResult.success && patientResult.data != null
        ? (patientResult.data as List)
            .map((j) => PatientModel.fromJson(j as Map<String, dynamic>))
            .toList()
        : <PatientModel>[];

    // Keep this fast: avoid extra session-count API call before opening picker.
    final unassignedLabel = 'Unassigned ${DateTime.now().toString().substring(11, 19)}';

    return showModalBottomSheet<_RecordingAssignment>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _RecordingAssignmentSheet(
        patients: patients,
        unassignedName: unassignedLabel,
      ),
    );
  }

  // ── Build ─────────────────────────────────────────────────────────────────────

  Future<bool> _onWillPop() async {
    if (!_isRecording) return true;
    final choice = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        title: const Text('Recording in progress'),
        content: const Text('What would you like to do with the active recording?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, 'cancel'),
            child: const Text('Stay here'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, 'background'),
            child: const Text('Keep recording & go back'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFD63031),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(context, 'stop'),
            child: const Text('Stop & go back'),
          ),
        ],
      ),
    );
    if (choice == null || choice == 'cancel') return false;
    if (choice == 'stop') {
      await _stopRecording();
      return true;
    }
    return true; // 'background' — leave recording running
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final should = await _onWillPop();
        if (should && mounted) Navigator.of(context).pop();
      },
      child: Scaffold(
      backgroundColor: const Color(0xFFF0F6FC),
      appBar: _buildAppBar(),
      body: SafeArea(
        child: Column(
          children: [
            if (!_isConnected) _buildBanner('Bluetooth disconnected',
                const Color(0xFFD63031), Icons.bluetooth_disabled),
            if (!_isReady && _initMsg.isNotEmpty)
              _buildBanner(_initMsg, const Color(0xFF1A8FD1), Icons.info_outline),
            Expanded(
              child: TabBarView(
                controller: _tabCtrl,
                children: [
                  _buildCardsTab(),
                  _buildChartTab(),
                  _buildRawLogTab(),
                ],
              ),
            ),
          ],
        ),
      ),
    ), // end Scaffold
    ); // end PopScope
  }

  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      backgroundColor: const Color(0xFF1A8FD1),
      elevation: 0,
      title: Row(
        children: [
          ScaleTransition(
            scale: (_isConnected && _isReady)
                ? _pulseAnim
                : const AlwaysStoppedAnimation(1.0),
            child: Icon(
              Icons.monitor_heart_rounded,
              color: (_isConnected && _isReady) ? Colors.white : Colors.white54,
              size: 24,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Live Monitor',
                    style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 17)),
                Text(
                  widget.patient != null
                      ? '${widget.patient!.name}  •  ${widget.device.name}'
                      : widget.device.name,
                  style: const TextStyle(color: Colors.white70, fontSize: 11),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        if (_isRecording)
          Container(
            margin: const EdgeInsets.only(right: 12, top: 12, bottom: 12),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: const Color(0xFFD63031).withOpacity(0.85),
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.fiber_manual_record, color: Colors.white, size: 10),
                SizedBox(width: 4),
                Text('REC', style: TextStyle(
                    color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
              ],
            ),
          ),
      ],
      bottom: TabBar(
        controller: _tabCtrl,
        indicatorColor: Colors.white,
        labelColor: Colors.white,
        unselectedLabelColor: Colors.white60,
        tabs: const [
          Tab(icon: Icon(Icons.dashboard_rounded), text: 'Live'),
          Tab(icon: Icon(Icons.show_chart_rounded), text: 'Chart'),
          Tab(icon: Icon(Icons.terminal_rounded),   text: 'Raw'),
        ],
      ),
    );
  }

  Widget _buildBanner(String msg, Color color, IconData icon) {
    return Container(
      color: color.withOpacity(0.12),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(width: 10),
          Expanded(
              child: Text(msg,
                  style: TextStyle(
                      color: color,
                      fontSize: 13,
                      fontWeight: FontWeight.w500))),
        ],
      ),
    );
  }

  // ── Tab 0: Cards ─────────────────────────────────────────────────────────────

  Widget _buildCardsTab() {
    if (_latest.isEmpty) return _buildWaiting();

    final entries = _latest.entries.toList();
    return RefreshIndicator(
      onRefresh: () async => setState(() {}),
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            _buildSummaryRow(),
            const SizedBox(height: 16),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                childAspectRatio: 1.1,
              ),
              itemCount: entries.length,
              itemBuilder: (_, i) => _buildReadingCard(entries[i].value),
            ),
            const SizedBox(height: 16),
            _buildCommandRow(),
          ],
        ),
      ),
    );
  }

  Widget _buildWaiting() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          ScaleTransition(
            scale: _isReady ? _pulseAnim : const AlwaysStoppedAnimation(1.0),
            child: Container(
              width: 80,
              height: 80,
              decoration: BoxDecoration(
                color: const Color(0xFF1A8FD1).withOpacity(0.12),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.bluetooth_searching_rounded,
                  color: Color(0xFF1A8FD1), size: 40),
            ),
          ),
          const SizedBox(height: 20),
          Text(
            _isReady
                ? 'Waiting for data from ${widget.device.name}\u2026'
                : _initMsg,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFF5E7A99), fontSize: 15),
          ),
          if (_isReady) ...[
            const SizedBox(height: 10),
            Text(
              'DHT11 sends: TEMP:25.4,HUM:60.2\nor JSON: {"TEMP":25.4,"HUM":60.2}',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey[400], fontSize: 12, height: 1.6),
            ),
            const SizedBox(height: 20),
            ElevatedButton.icon(
              onPressed: _startRecording,
              icon: const Icon(Icons.fiber_manual_record),
              label: const Text('START RECORDING'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFD63031),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSummaryRow() {
    return Row(
      children: [
        _statusChip(
          _isConnected ? 'Connected' : 'Disconnected',
          _isConnected ? const Color(0xFF0D9E8A) : const Color(0xFFD63031),
          _isConnected
              ? Icons.bluetooth_connected_rounded
              : Icons.bluetooth_disabled_rounded,
        ),
        const SizedBox(width: 8),
        _statusChip(
          '${_latest.length} param${_latest.length != 1 ? 's' : ''}',
          const Color(0xFF1A8FD1),
          Icons.analytics_rounded,
        ),
        const Spacer(),
        Container(
          width: 8, height: 8,
          decoration: BoxDecoration(
            color: _isConnected && _isReady
                ? const Color(0xFF0D9E8A)
                : Colors.grey,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 4),
        Text('Live',
            style: TextStyle(
                color: _isConnected && _isReady
                    ? const Color(0xFF0D9E8A)
                    : Colors.grey,
                fontSize: 12,
                fontWeight: FontWeight.w600)),
      ],
    );
  }

  Widget _statusChip(String label, Color color, IconData icon) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withOpacity(0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 4),
          Text(label,
              style: TextStyle(
                  fontSize: 12, color: color, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  Widget _buildReadingCard(_Reading r) {
    final def   = _params[r.key];
    final color = r.statusColor;
    final label = def?.label ?? r.key;
    final unit  = def?.unit  ?? '';
    final icon  = def?.icon  ?? Icons.data_usage_rounded;

    String statusText = 'OK';
    if (def != null) {
      if (r.value >= def.normalMin && r.value <= def.normalMax) {
        statusText = 'Normal';
      } else if (r.value >= def.warnMin && r.value <= def.warnMax) {
        statusText = 'Caution';
      } else {
        statusText = 'Alert!';
      }
    }

    // Mini sparkline from history
    final hist = _history[r.key] ?? [];

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withOpacity(0.25), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: color.withOpacity(0.1),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: color, size: 18),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: color.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(statusText,
                    style: TextStyle(
                        fontSize: 10,
                        color: color,
                        fontWeight: FontWeight.bold)),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            r.value % 1 == 0
                ? r.value.toInt().toString()
                : r.value.toStringAsFixed(1),
            style: TextStyle(
                fontSize: 30, fontWeight: FontWeight.bold, color: color),
          ),
          Text(unit,
              style: TextStyle(fontSize: 11, color: color.withOpacity(0.8))),
          const SizedBox(height: 2),
          Text(label,
              style: const TextStyle(
                  fontSize: 12,
                  color: Color(0xFF5E7A99),
                  fontWeight: FontWeight.w500)),
          // Sparkline
          if (hist.length > 2) ...[
            const SizedBox(height: 6),
            SizedBox(
              height: 28,
              child: _buildSparkline(hist, color),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSparkline(List<_Reading> hist, Color color) {
    final spots = <FlSpot>[];
    double minY = double.infinity;
    double maxY = double.negativeInfinity;
    for (int i = 0; i < hist.length; i++) {
      if (hist[i].value < minY) minY = hist[i].value;
      if (hist[i].value > maxY) maxY = hist[i].value;
      spots.add(FlSpot(i.toDouble(), hist[i].value));
    }
    final pad = ((maxY - minY) * 0.2).clamp(0.5, double.infinity);

    return LineChart(
      LineChartData(
        gridData: const FlGridData(show: false),
        titlesData: const FlTitlesData(
          leftTitles:   AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles:  AxisTitles(sideTitles: SideTitles(showTitles: false)),
          topTitles:    AxisTitles(sideTitles: SideTitles(showTitles: false)),
          bottomTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
        ),
        borderData: FlBorderData(show: false),
        minY: minY - pad,
        maxY: maxY + pad,
        lineBarsData: [
          LineChartBarData(
            spots: spots,
            isCurved: true,
            color: color,
            barWidth: 1.5,
            dotData: const FlDotData(show: false),
            belowBarData:
                BarAreaData(show: true, color: color.withOpacity(0.10)),
          ),
        ],
      ),
    );
  }

  Widget _buildCommandRow() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // ── Big record / stop button ──────────────────────────────────────
        _isRecording
            ? _buildStopButton()
            : _buildStartButton(),
        const SizedBox(height: 10),
        // ── Small utility commands ────────────────────────────────────────
        Row(
          children: [
            Expanded(child: _cmdButton('STATUS', Icons.info_outline_rounded, const Color(0xFF1A8FD1))),
          ],
        ),
      ],
    );
  }

  Widget _buildStartButton() {
    return ElevatedButton.icon(
      onPressed: (_isConnected && _isReady) ? _startRecording : null,
      icon: const Icon(Icons.fiber_manual_record, size: 18),
      label: const Text('START RECORDING',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, letterSpacing: 1)),
      style: ElevatedButton.styleFrom(
        backgroundColor: const Color(0xFFD63031),
        foregroundColor: Colors.white,
        disabledBackgroundColor: Colors.grey.withOpacity(0.3),
        padding: const EdgeInsets.symmetric(vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        elevation: 3,
      ),
    );
  }

  Widget _buildStopButton() {
    // Show elapsed time while recording
    final elapsed = _sessionStart != null
        ? DateTime.now().difference(_sessionStart!)
        : Duration.zero;
    final mins = elapsed.inMinutes.toString().padLeft(2, '0');
    final secs = (elapsed.inSeconds % 60).toString().padLeft(2, '0');

    return ElevatedButton.icon(
      onPressed: _stopRecording,
      icon: const Icon(Icons.stop_rounded, size: 20),
      label: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Text('STOP RECORDING',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, letterSpacing: 1)),
          const SizedBox(width: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.25),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text('$mins:$secs',
                style: const TextStyle(
                    fontSize: 13, fontWeight: FontWeight.bold, fontFamily: 'monospace')),
          ),
        ],
      ),
      style: ElevatedButton.styleFrom(
        backgroundColor: const Color(0xFF0D3B66),
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        elevation: 3,
      ),
    );
  }

  Widget _cmdButton(String cmd, IconData icon, Color color) {
    return OutlinedButton.icon(
      onPressed: _isConnected ? () => _sendCommand(cmd) : null,
      icon: Icon(icon, size: 16),
      label: Text(cmd, style: const TextStyle(fontSize: 12)),
      style: OutlinedButton.styleFrom(
        foregroundColor: color,
        side: BorderSide(color: color.withOpacity(0.5)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        padding: const EdgeInsets.symmetric(vertical: 10),
      ),
    );
  }

  // ── Tab 1: Full Chart ─────────────────────────────────────────────────────────

  Widget _buildChartTab() {
    if (_history.isEmpty) {
      return const Center(
          child: Text('No data yet — waiting for readings…',
              style: TextStyle(color: Color(0xFF5E7A99))));
    }

    final keys = _history.keys.toList();
    _chartKey ??= keys.first;

    final hist = _history[_chartKey!] ?? [];
    if (hist.isEmpty) {
      return const Center(
          child: Text('No data for this parameter',
              style: TextStyle(color: Color(0xFF5E7A99))));
    }

    final def   = _params[_chartKey!];
    final color = def?.color ?? const Color(0xFF1A8FD1);
    final unit  = def?.unit  ?? '';

    final spots = <FlSpot>[];
    double minY = double.infinity;
    double maxY = double.negativeInfinity;
    for (int i = 0; i < hist.length; i++) {
      if (hist[i].value < minY) minY = hist[i].value;
      if (hist[i].value > maxY) maxY = hist[i].value;
      spots.add(FlSpot(i.toDouble(), hist[i].value));
    }
    final pad = ((maxY - minY) * 0.2).clamp(1.0, double.infinity);

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          // Param selector chips
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: keys.map((k) {
                final d  = _params[k];
                final c  = d?.color ?? const Color(0xFF1A8FD1);
                final selected = k == _chartKey;
                return GestureDetector(
                  onTap: () => setState(() => _chartKey = k),
                  child: Container(
                    margin: const EdgeInsets.only(right: 8),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 7),
                    decoration: BoxDecoration(
                      color: selected ? c : Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                          color: selected ? c : Colors.grey.withOpacity(0.3)),
                    ),
                    child: Text(d?.label ?? k,
                        style: TextStyle(
                            fontSize: 12,
                            color: selected ? Colors.white : const Color(0xFF5E7A99),
                            fontWeight: selected
                                ? FontWeight.w600
                                : FontWeight.normal)),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 12),
          // Latest value display
          Row(
            children: [
              Text(
                _latest[_chartKey!] != null
                    ? '${_latest[_chartKey!]!.value.toStringAsFixed(1)} $unit'
                    : '--',
                style: TextStyle(
                    fontSize: 32,
                    fontWeight: FontWeight.bold,
                    color: color),
              ),
              const SizedBox(width: 10),
              Text(def?.label ?? _chartKey!,
                  style: const TextStyle(
                      color: Color(0xFF5E7A99), fontSize: 14)),
              const Spacer(),
              Text('${hist.length} pts',
                  style: TextStyle(color: Colors.grey[400], fontSize: 12)),
            ],
          ),
          const SizedBox(height: 8),
          // Normal range indicator
          if (def != null)
            Row(
              children: [
                const Icon(Icons.check_circle_outline,
                    size: 13, color: Color(0xFF0D9E8A)),
                const SizedBox(width: 4),
                Text(
                  'Normal: ${def.normalMin}–${def.normalMax} $unit',
                  style: const TextStyle(
                      fontSize: 12, color: Color(0xFF5E7A99)),
                ),
              ],
            ),
          const SizedBox(height: 16),
          // Main chart
          Expanded(
            child: LineChart(
              LineChartData(
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
                  getDrawingHorizontalLine: (_) => FlLine(
                      color: Colors.grey.withOpacity(0.15), strokeWidth: 1),
                ),
                titlesData: FlTitlesData(
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 44,
                      getTitlesWidget: (v, _) => Text(
                        v.toStringAsFixed(1),
                        style: const TextStyle(
                            fontSize: 10, color: Color(0xFF5E7A99)),
                      ),
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      interval: (hist.length / 5)
                          .ceilToDouble()
                          .clamp(1, 9999),
                      getTitlesWidget: (v, _) => Text(
                        '${v.toInt() + 1}',
                        style: const TextStyle(
                            fontSize: 10, color: Color(0xFF5E7A99)),
                      ),
                    ),
                  ),
                  topTitles:   const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                ),
                borderData: FlBorderData(
                    show: true,
                    border: Border.all(
                        color: Colors.grey.withOpacity(0.2), width: 1)),
                minY: minY - pad,
                maxY: maxY + pad,
                // Normal range horizontal band
                extraLinesData: def == null
                    ? null
                    : ExtraLinesData(horizontalLines: [
                        HorizontalLine(
                          y: def.normalMin,
                          color: const Color(0xFF0D9E8A).withOpacity(0.4),
                          strokeWidth: 1,
                          dashArray: [6, 4],
                          label: HorizontalLineLabel(
                            show: true,
                            alignment: Alignment.topRight,
                            style: const TextStyle(
                                fontSize: 9, color: Color(0xFF0D9E8A)),
                            labelResolver: (l) => 'min',
                          ),
                        ),
                        HorizontalLine(
                          y: def.normalMax,
                          color: const Color(0xFF0D9E8A).withOpacity(0.4),
                          strokeWidth: 1,
                          dashArray: [6, 4],
                          label: HorizontalLineLabel(
                            show: true,
                            alignment: Alignment.topRight,
                            style: const TextStyle(
                                fontSize: 9, color: Color(0xFF0D9E8A)),
                            labelResolver: (l) => 'max',
                          ),
                        ),
                      ]),
                lineBarsData: [
                  LineChartBarData(
                    spots: spots,
                    isCurved: true,
                    color: color,
                    barWidth: 2.5,
                    dotData: FlDotData(
                      show: hist.length <= 30,
                      getDotPainter: (_, __, ___, ____) => FlDotCirclePainter(
                          radius: 3,
                          color: color,
                          strokeWidth: 1.5,
                          strokeColor: Colors.white),
                    ),
                    belowBarData: BarAreaData(
                        show: true,
                        color: color.withOpacity(0.08)),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Tab 2: Raw log ────────────────────────────────────────────────────────────

  Widget _buildRawLogTab() {
    if (_rawLog.isEmpty) {
      return const Center(
          child: Text('No raw data yet',
              style: TextStyle(color: Color(0xFF5E7A99))));
    }
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: _rawLog.length,
      reverse: true,
      itemBuilder: (_, i) {
        final line = _rawLog[_rawLog.length - 1 - i];
        final isError = line.startsWith('ERROR:') || line.startsWith('STATUS:');
        return Container(
          margin: const EdgeInsets.only(bottom: 4),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: isError
                ? const Color(0xFFD63031).withOpacity(0.06)
                : const Color(0xFF0D3B66).withOpacity(0.04),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            line,
            style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 12,
                color: isError
                    ? const Color(0xFFD63031)
                    : const Color(0xFF0D3B66)),
          ),
        );
      },
    );
  }
}