import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:fl_chart/fl_chart.dart';
import '../models/bluetooth_device.dart';
import '../models/patient_model.dart';
import '../services/api_service.dart';

const _uartServiceUuid = '6e400001-b5a3-f393-e0a9-e50e24dcca9e';
const _uartTxCharUuid  = '6e400002-b5a3-f393-e0a9-e50e24dcca9e';
const _uartRxCharUuid  = '6e400003-b5a3-f393-e0a9-e50e24dcca9e';

class _ParamDef {
  final String label, unit;
  final IconData icon;
  final Color color;
  final double normalMin, normalMax, warnMin, warnMax;
  const _ParamDef({required this.label, required this.unit, required this.icon,
    required this.color, required this.normalMin, required this.normalMax,
    required this.warnMin, required this.warnMax});
}

const _params = <String, _ParamDef>{
  'HR':      _ParamDef(label:'Heart Rate',   unit:'BPM',   icon:Icons.favorite_rounded,     color:Color(0xFFD63031), normalMin:60,  normalMax:100, warnMin:50,  warnMax:120),
  'SPO2':    _ParamDef(label:'SpO₂',         unit:'%',     icon:Icons.water_drop_rounded,   color:Color(0xFF1A8FD1), normalMin:95,  normalMax:100, warnMin:90,  warnMax:100),
  'TEMP':    _ParamDef(label:'Temperature',  unit:'°C',    icon:Icons.thermostat_rounded,   color:Color(0xFFE8A020), normalMin:36.0,normalMax:37.5,warnMin:35.0,warnMax:38.5),
  'BPSYS':   _ParamDef(label:'BP Systolic',  unit:'mmHg',  icon:Icons.show_chart_rounded,   color:Color(0xFF6C5CE7), normalMin:90,  normalMax:120, warnMin:80,  warnMax:140),
  'BPDIA':   _ParamDef(label:'BP Diastolic', unit:'mmHg',  icon:Icons.show_chart_rounded,   color:Color(0xFFA29BFE), normalMin:60,  normalMax:80,  warnMin:50,  warnMax:90),
  'GLUCOSE': _ParamDef(label:'Glucose',      unit:'mg/dL', icon:Icons.opacity_rounded,      color:Color(0xFF00B894), normalMin:70,  normalMax:140, warnMin:60,  warnMax:180),
  'HUMIDITY':_ParamDef(label:'Humidity',     unit:'%RH',   icon:Icons.water_rounded,        color:Color(0xFF00CEC9), normalMin:30,  normalMax:70,  warnMin:20,  warnMax:80),
  'AUDIO':   _ParamDef(label:'Stethoscope',  unit:'mV',    icon:Icons.graphic_eq_rounded,   color:Color(0xFF6C5CE7), normalMin:-1,  normalMax:1,   warnMin:-2,  warnMax:2),
};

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

class LiveDataScreen extends StatefulWidget {
  final BluetoothDeviceModel device;
  final PatientModel? patient;   // optional — passed when starting a session
  const LiveDataScreen({super.key, required this.device, this.patient});

  @override
  State<LiveDataScreen> createState() => _LiveDataScreenState();
}

class _LiveDataScreenState extends State<LiveDataScreen>
    with SingleTickerProviderStateMixin {
  // BLE
  BluetoothCharacteristic? _txChar, _rxChar;
  StreamSubscription<List<int>>? _rxSub;
  StreamSubscription<BluetoothConnectionState>? _connSub;
  final StringBuffer _buf = StringBuffer();

  bool _isConnected = true;
  bool _isReady = false;
  String _initMsg = 'Setting up BLE UART…';

  final Map<String, _Reading> _latest = {};
  final List<String> _rawLog = [];

  // Stethoscope waveform buffer (last 200 points)
  final List<double> _audioBuffer = [];
  static const _audioBufferMax = 200;

  // Session state
  bool _sessionActive = false;
  String? _sessionId;
  DateTime? _sessionStart;
  String _sessionName = '';
  int _sessionReadings = 0;

  // Backend save throttle
  final Map<String, DateTime> _lastSaved = {};

  late AnimationController _pulseCtrl;
  late Animation<double> _pulseAnim;

  bool _showRaw = false;
  bool _showWaveform = false;   // toggle stethoscope waveform view

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))
      ..repeat(reverse: true);
    _pulseAnim = Tween<double>(begin: 0.96, end: 1.04)
        .animate(CurvedAnimation(parent: _pulseCtrl, curve: Curves.easeInOut));

    _connSub = widget.device.bleDevice.connectionState.listen(_onConnState);
    _setupUart();

    ApiService.registerDevice(deviceId: widget.device.id, deviceName: widget.device.name);
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    _rxSub?.cancel();
    _connSub?.cancel();
    super.dispose();
  }

  // ── BLE ──────────────────────────────────────────────────────────────────

  Future<void> _setupUart() async {
    try {
      List<BluetoothService> services = widget.device.bleDevice.servicesList;
      if (services.isEmpty) services = await widget.device.bleDevice.discoverServices();

      BluetoothService? uartSvc;
      for (final svc in services) {
        if (svc.serviceUuid.toString().toLowerCase() == _uartServiceUuid) { uartSvc = svc; break; }
      }
      uartSvc ??= services.firstWhere((svc) {
        bool hasW = false, hasN = false;
        for (final c in svc.characteristics) {
          if (c.properties.write || c.properties.writeWithoutResponse) hasW = true;
          if (c.properties.notify || c.properties.indicate) hasN = true;
        }
        return hasW && hasN;
      }, orElse: () => services.first);

      for (final c in uartSvc.characteristics) {
        final uuid = c.characteristicUuid.toString().toLowerCase();
        if (uuid == _uartTxCharUuid || c.properties.write || c.properties.writeWithoutResponse) _txChar ??= c;
        if (uuid == _uartRxCharUuid || c.properties.notify || c.properties.indicate) _rxChar ??= c;
      }
      if (_rxChar != null) {
        _rxSub = _rxChar!.onValueReceived.listen(_onData);
        await _rxChar!.setNotifyValue(true);
      }
      if (mounted) setState(() { _isReady = true; _initMsg = ''; });
    } catch (e) {
      if (mounted) setState(() => _initMsg = 'BLE setup error: $e');
    }
  }

  void _onConnState(BluetoothConnectionState s) {
    if (!mounted) return;
    setState(() => _isConnected = s == BluetoothConnectionState.connected);
  }

  // ── Data parsing ──────────────────────────────────────────────────────────

  void _onData(List<int> bytes) {
    if (bytes.isEmpty) return;
    _buf.write(utf8.decode(bytes, allowMalformed: true));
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
    setState(() => _rawLog.add(line));

    // JSON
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

    // KEY:VALUE,KEY:VALUE
    final pairs = line.split(',');
    bool any = false;
    for (final pair in pairs) {
      final idx = pair.indexOf(':');
      if (idx < 1) continue;
      final key = pair.substring(0, idx).trim().toUpperCase();
      final val = double.tryParse(pair.substring(idx + 1).trim());
      if (val != null) { _updateParam(key, val, line); any = true; }
    }

    // Raw number → RAW
    if (!any) {
      final val = double.tryParse(line);
      if (val != null) _updateParam('RAW', val, line);
    }
  }

  void _updateParam(String key, double value, String rawLine) {
    final now = DateTime.now();
    if (mounted) setState(() {
      _latest[key] = _Reading(key: key, value: value, time: now);
      // Feed audio buffer for waveform
      if (key == 'AUDIO') {
        _audioBuffer.add(value);
        if (_audioBuffer.length > _audioBufferMax) _audioBuffer.removeAt(0);
      }
    });

    // Alert
    final def = _params[key];
    if (def != null && (value < def.warnMin || value > def.warnMax)) _showAlert(key, value, def);

    final patient = widget.patient;
    if (patient == null) return;

    // Save to backend — throttled 5s per param, only when session active OR no session
    final last = _lastSaved[key];
    if (last == null || now.difference(last).inSeconds >= 5) {
      _lastSaved[key] = now;
      if (_sessionActive || _sessionId == null) {
        ApiService.storeReading(
          deviceId: widget.device.id,
          rawValue: rawLine,
          readingType: key,
          value: value,
          unit: def?.unit,
          connectionMode: 'BLE',
          sessionId: _sessionId,
          patientId: patient.id,
        );
        if (_sessionActive) setState(() => _sessionReadings++);
      }
    }
  }

  void _showAlert(String key, double value, _ParamDef def) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('⚠️ Abnormal ${def.label}: ${value.toStringAsFixed(1)} ${def.unit}',
          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
      backgroundColor: const Color(0xFFD63031),
      behavior: SnackBarBehavior.floating,
      margin: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      duration: const Duration(seconds: 4),
    ));
  }

  Future<void> _sendCommand(String cmd) async {
    if (_txChar == null || !_isConnected) return;
    try {
      final bytes = utf8.encode('$cmd\n');
      if (_txChar!.properties.writeWithoutResponse) {
        await _txChar!.write(bytes, withoutResponse: true);
      } else {
        const mtu = 20;
        for (int i = 0; i < bytes.length; i += mtu) {
          await _txChar!.write(bytes.sublist(i, min(i + mtu, bytes.length)), withoutResponse: false);
        }
      }
    } catch (e) { debugPrint('Send error: $e'); }
  }

  // ── Session control ──────────────────────────────────────────────────────

  Future<void> _startSession() async {
    if (widget.patient == null) {
      _showSnack('Please select a patient before starting a session', isError: true);
      return;
    }
    final nameCtrl = TextEditingController(
        text: 'Session ${DateTime.now().toString().substring(0, 16)}');
    final confirmed = await showDialog<bool>(context: context,
      builder: (_) => AlertDialog(
        title: const Text('Start Monitoring Session'),
        content: TextField(
          controller: nameCtrl,
          decoration: const InputDecoration(labelText: 'Session Name'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0D9E8A), foregroundColor: Colors.white),
            child: const Text('START'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    final result = await ApiService.startSession(
      patientId: widget.patient!.id,
      deviceId: widget.device.id,
      sessionName: nameCtrl.text.trim(),
    );
    if (!mounted) return;
    if (result.success) {
      final session = result.data as Map<String, dynamic>;
      setState(() {
        _sessionActive = true;
        _sessionId = session['id'] as String;
        _sessionStart = DateTime.now();
        _sessionName = nameCtrl.text.trim();
        _sessionReadings = 0;
      });
      await _sendCommand('START');
      _showSnack('Session started!', isError: false);
    } else {
      _showSnack(result.error ?? 'Failed to start session', isError: true);
    }
  }

  Future<void> _stopSession() async {
    if (_sessionId == null) return;
    final result = await ApiService.endSession(_sessionId!);
    if (!mounted) return;
    await _sendCommand('STOP');
    if (result.success) {
      setState(() { _sessionActive = false; });
      _showSnack('Session ended. $_sessionReadings readings saved.', isError: false);
    } else {
      setState(() { _sessionActive = false; });
    }
  }

  void _showSnack(String msg, {required bool isError}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: isError ? const Color(0xFFD63031) : const Color(0xFF0D9E8A),
      behavior: SnackBarBehavior.floating,
      margin: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ));
  }

  // ── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF0F6FC),
      appBar: _buildAppBar(),
      body: SafeArea(child: Column(children: [
        if (!_isConnected) _banner('Bluetooth disconnected', const Color(0xFFD63031), Icons.bluetooth_disabled),
        if (!_isReady && _initMsg.isNotEmpty) _banner(_initMsg, const Color(0xFF1A8FD1), Icons.info_outline),
        _buildSessionBar(),
        Expanded(child: _buildBody()),
      ])),
    );
  }

  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      backgroundColor: const Color(0xFF1A8FD1),
      elevation: 0,
      title: Row(children: [
        ScaleTransition(
          scale: (_isConnected && _isReady) ? _pulseAnim : const AlwaysStoppedAnimation(1.0),
          child: Icon(Icons.monitor_heart_rounded,
              color: (_isConnected && _isReady) ? Colors.white : Colors.white54, size: 24),
        ),
        const SizedBox(width: 10),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Live Monitor', style: TextStyle(
              color: Colors.white, fontWeight: FontWeight.bold, fontSize: 17)),
          Text(widget.patient != null ? widget.patient!.name : widget.device.name,
              style: const TextStyle(color: Colors.white70, fontSize: 11), overflow: TextOverflow.ellipsis),
        ])),
      ]),
      actions: [
        // Toggle stethoscope waveform
        if (_latest.containsKey('AUDIO'))
          IconButton(
            icon: Icon(_showWaveform ? Icons.dashboard_rounded : Icons.graphic_eq_rounded, color: Colors.white),
            tooltip: 'Stethoscope waveform',
            onPressed: () => setState(() => _showWaveform = !_showWaveform),
          ),
        IconButton(
          icon: Icon(_showRaw ? Icons.dashboard_rounded : Icons.terminal_rounded, color: Colors.white),
          onPressed: () => setState(() => _showRaw = !_showRaw),
        ),
      ],
    );
  }

  Widget _buildSessionBar() {
    if (widget.patient == null) return const SizedBox.shrink();
    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      color: _sessionActive ? const Color(0xFF0D9E8A).withOpacity(0.12) : Colors.grey.withOpacity(0.05),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(children: [
        Container(width: 8, height: 8, decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: _sessionActive ? const Color(0xFF0D9E8A) : Colors.grey[400],
        )),
        const SizedBox(width: 10),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
            _sessionActive ? _sessionName : 'No active session',
            style: TextStyle(
              fontSize: 13, fontWeight: FontWeight.w600,
              color: _sessionActive ? const Color(0xFF0D9E8A) : const Color(0xFF5E7A99),
            ),
          ),
          if (_sessionActive && _sessionStart != null)
            Text('$_sessionReadings readings  •  ${_sessionDuration()}',
                style: const TextStyle(fontSize: 10, color: Color(0xFF5E7A99))),
        ])),
        const SizedBox(width: 10),
        _sessionActive
            ? ElevatedButton.icon(
                onPressed: _stopSession,
                icon: const Icon(Icons.stop_rounded, size: 16),
                label: const Text('STOP', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFD63031), foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  elevation: 0,
                ),
              )
            : ElevatedButton.icon(
                onPressed: _startSession,
                icon: const Icon(Icons.play_arrow_rounded, size: 16),
                label: const Text('START', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0D9E8A), foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  elevation: 0,
                ),
              ),
      ]),
    );
  }

  String _sessionDuration() {
    if (_sessionStart == null) return '';
    final d = DateTime.now().difference(_sessionStart!);
    final h = d.inHours;
    final m = d.inMinutes % 60;
    final s = d.inSeconds % 60;
    if (h > 0) return '${h}h ${m}m';
    if (m > 0) return '${m}m ${s}s';
    return '${s}s';
  }

  Widget _banner(String msg, Color color, IconData icon) {
    return Container(
      color: color.withOpacity(0.12),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(children: [
        Icon(icon, color: color, size: 16),
        const SizedBox(width: 8),
        Expanded(child: Text(msg, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w500))),
      ]),
    );
  }

  Widget _buildBody() {
    if (_showRaw) return _buildRawLog();
    if (_showWaveform && _audioBuffer.isNotEmpty) return _buildWaveform();
    if (_latest.isEmpty) return _buildWaiting();
    return _buildGrid();
  }

  Widget _buildWaiting() {
    return Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
      ScaleTransition(
        scale: _isReady ? _pulseAnim : const AlwaysStoppedAnimation(1.0),
        child: Container(width: 80, height: 80,
          decoration: BoxDecoration(color: const Color(0xFF1A8FD1).withOpacity(0.12), shape: BoxShape.circle),
          child: const Icon(Icons.bluetooth_searching_rounded, color: Color(0xFF1A8FD1), size: 40)),
      ),
      const SizedBox(height: 20),
      Text(_isReady ? 'Waiting for data…' : _initMsg,
          textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFF5E7A99), fontSize: 15)),
      if (_isReady) ...[
        const SizedBox(height: 10),
        Text('Send: HR:75  or  TEMP:36.5,HUMIDITY:60\nor JSON: {"HR":75}',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.grey[400], fontSize: 11, height: 1.6)),
        const SizedBox(height: 20),
        ElevatedButton.icon(
          onPressed: () => _sendCommand('START'),
          icon: const Icon(Icons.play_arrow_rounded),
          label: const Text('Send START'),
          style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF1A8FD1), foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
        ),
      ],
    ]));
  }

  Widget _buildGrid() {
    final entries = _latest.entries.where((e) => e.key != 'AUDIO').toList();
    return SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      child: Column(children: [
        _buildSummaryRow(),
        const SizedBox(height: 12),
        if (_latest.containsKey('AUDIO')) ...[
          _buildStethoscopeCard(),
          const SizedBox(height: 12),
        ],
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2, crossAxisSpacing: 12, mainAxisSpacing: 12, childAspectRatio: 1.15),
          itemCount: entries.length,
          itemBuilder: (_, i) => _buildReadingCard(entries[i].value),
        ),
        const SizedBox(height: 12),
        _buildCommandRow(),
      ]),
    );
  }

  Widget _buildSummaryRow() {
    return Row(children: [
      _statusChip(_isConnected ? 'Connected' : 'Disconnected',
          _isConnected ? const Color(0xFF0D9E8A) : const Color(0xFFD63031),
          _isConnected ? Icons.bluetooth_connected_rounded : Icons.bluetooth_disabled_rounded),
      const SizedBox(width: 8),
      _statusChip('${_latest.length} params', const Color(0xFF1A8FD1), Icons.analytics_rounded),
      const Spacer(),
      Text('Live', style: TextStyle(
          color: _isConnected && _isReady ? const Color(0xFF0D9E8A) : Colors.grey,
          fontSize: 12, fontWeight: FontWeight.w600)),
      const SizedBox(width: 4),
      Container(width: 8, height: 8, decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: _isConnected && _isReady ? const Color(0xFF0D9E8A) : Colors.grey)),
    ]);
  }

  Widget _statusChip(String label, Color color, IconData icon) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: color.withOpacity(0.12), borderRadius: BorderRadius.circular(20)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 13, color: color), const SizedBox(width: 4),
        Text(label, style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.w600)),
      ]),
    );
  }

  Widget _buildStethoscopeCard() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF6C5CE7).withOpacity(0.3), width: 1.5),
        boxShadow: [BoxShadow(color: const Color(0xFF6C5CE7).withOpacity(0.1), blurRadius: 8, offset: const Offset(0, 3))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.graphic_eq_rounded, color: Color(0xFF6C5CE7), size: 18),
          const SizedBox(width: 8),
          const Text('Digital Stethoscope', style: TextStyle(
              fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF0D3B66))),
          const Spacer(),
          GestureDetector(
            onTap: () => setState(() => _showWaveform = true),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: const Color(0xFF6C5CE7).withOpacity(0.12), borderRadius: BorderRadius.circular(8)),
              child: const Text('Full view', style: TextStyle(
                  fontSize: 10, color: Color(0xFF6C5CE7), fontWeight: FontWeight.bold)),
            ),
          ),
        ]),
        const SizedBox(height: 8),
        SizedBox(
          height: 60,
          child: _audioBuffer.length < 2
              ? const Center(child: Text('Waiting for audio data...', style: TextStyle(color: Color(0xFF5E7A99), fontSize: 11)))
              : LineChart(LineChartData(
                  gridData: const FlGridData(show: false),
                  titlesData: const FlTitlesData(
                    leftTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                    rightTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                    topTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                    bottomTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  ),
                  borderData: FlBorderData(show: false),
                  lineBarsData: [LineChartBarData(
                    spots: List.generate(_audioBuffer.length,
                        (i) => FlSpot(i.toDouble(), _audioBuffer[i])),
                    isCurved: false, color: const Color(0xFF6C5CE7), barWidth: 1.2,
                    dotData: const FlDotData(show: false),
                  )],
                )),
        ),
      ]),
    );
  }

  Widget _buildWaveform() {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(children: [
        Row(children: [
          const Icon(Icons.graphic_eq_rounded, color: Color(0xFF6C5CE7)),
          const SizedBox(width: 8),
          const Text('Stethoscope Waveform', style: TextStyle(
              fontSize: 16, fontWeight: FontWeight.bold, color: Color(0xFF0D3B66))),
          const Spacer(),
          Text('${_audioBuffer.length} pts', style: const TextStyle(fontSize: 11, color: Color(0xFF5E7A99))),
        ]),
        const SizedBox(height: 6),
        const Text('Heart / Lung audio signal visualized as waveform',
            style: TextStyle(fontSize: 11, color: Color(0xFF5E7A99))),
        const SizedBox(height: 16),
        Expanded(child: _audioBuffer.length < 2
            ? const Center(child: Text('Waiting for audio data from ESP32...\nSend: AUDIO:0.82', textAlign: TextAlign.center,
                style: TextStyle(color: Color(0xFF5E7A99), fontSize: 13)))
            : LineChart(LineChartData(
                gridData: FlGridData(show: true, drawVerticalLine: false,
                    getDrawingHorizontalLine: (_) => FlLine(color: Colors.grey.withOpacity(0.12), strokeWidth: 1)),
                titlesData: FlTitlesData(
                  leftTitles: AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 40,
                      getTitlesWidget: (v, _) => Text(v.toStringAsFixed(2),
                          style: const TextStyle(fontSize: 8, color: Color(0xFF5E7A99))))),
                  bottomTitles: AxisTitles(sideTitles: SideTitles(showTitles: true,
                      interval: 50,
                      getTitlesWidget: (v, _) => Text('${v.toInt()}',
                          style: const TextStyle(fontSize: 8, color: Color(0xFF5E7A99))))),
                  topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                ),
                borderData: FlBorderData(show: true,
                    border: Border.all(color: Colors.grey.withOpacity(0.15))),
                lineBarsData: [LineChartBarData(
                  spots: List.generate(_audioBuffer.length, (i) => FlSpot(i.toDouble(), _audioBuffer[i])),
                  isCurved: false, color: const Color(0xFF6C5CE7), barWidth: 1.5,
                  dotData: const FlDotData(show: false),
                  belowBarData: BarAreaData(show: true, color: const Color(0xFF6C5CE7).withOpacity(0.06)),
                )],
              ))),
        const SizedBox(height: 12),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          _cmdButton('CLEAR', Icons.clear_rounded, const Color(0xFF6C5CE7),
              onPressed: () => setState(() => _audioBuffer.clear())),
          const SizedBox(width: 12),
          _cmdButton('BACK', Icons.arrow_back_rounded, const Color(0xFF5E7A99),
              onPressed: () => setState(() => _showWaveform = false)),
        ]),
      ]),
    );
  }

  Widget _buildReadingCard(_Reading r) {
    final def = _params[r.key];
    final color = r.statusColor;
    final label = def?.label ?? r.key;
    final unit = def?.unit ?? '';
    final icon = def?.icon ?? Icons.data_usage_rounded;
    String statusText = def == null ? 'Unknown'
        : r.value >= def.normalMin && r.value <= def.normalMax ? 'Normal'
        : r.value >= def.warnMin && r.value <= def.warnMax ? 'Caution' : 'Alert!';

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withOpacity(0.25), width: 1.5),
        boxShadow: [BoxShadow(color: color.withOpacity(0.1), blurRadius: 10, offset: const Offset(0, 4))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(icon, color: color, size: 18),
          const Spacer(),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(color: color.withOpacity(0.12), borderRadius: BorderRadius.circular(8)),
            child: Text(statusText, style: TextStyle(fontSize: 10, color: color, fontWeight: FontWeight.bold)),
          ),
        ]),
        const Spacer(),
        Text(r.value % 1 == 0 ? r.value.toInt().toString() : r.value.toStringAsFixed(1),
            style: TextStyle(fontSize: 32, fontWeight: FontWeight.bold, color: color)),
        Text(unit, style: TextStyle(fontSize: 11, color: color.withOpacity(0.8))),
        const SizedBox(height: 4),
        Text(label, style: const TextStyle(fontSize: 12, color: Color(0xFF5E7A99), fontWeight: FontWeight.w500)),
      ]),
    );
  }

  Widget _buildCommandRow() {
    return Row(children: [
      Expanded(child: _cmdButton('START', Icons.play_arrow_rounded, const Color(0xFF0D9E8A))),
      const SizedBox(width: 10),
      Expanded(child: _cmdButton('STOP', Icons.stop_rounded, const Color(0xFFD63031))),
      const SizedBox(width: 10),
      Expanded(child: _cmdButton('STATUS', Icons.info_outline_rounded, const Color(0xFF1A8FD1))),
    ]);
  }

  Widget _cmdButton(String cmd, IconData icon, Color color, {VoidCallback? onPressed}) {
    return OutlinedButton.icon(
      onPressed: onPressed ?? (_isConnected ? () => _sendCommand(cmd) : null),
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

  Widget _buildRawLog() {
    if (_rawLog.isEmpty) return const Center(child: Text('No raw data yet',
        style: TextStyle(color: Color(0xFF5E7A99))));
    return ListView.builder(
      padding: const EdgeInsets.all(12), itemCount: _rawLog.length, reverse: true,
      itemBuilder: (_, i) {
        final line = _rawLog[_rawLog.length - 1 - i];
        return Container(
          margin: const EdgeInsets.only(bottom: 4),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
              color: const Color(0xFF0D3B66).withOpacity(0.04), borderRadius: BorderRadius.circular(8)),
          child: Text(line, style: const TextStyle(fontFamily: 'monospace', fontSize: 12, color: Color(0xFF0D3B66))),
        );
      },
    );
  }
}