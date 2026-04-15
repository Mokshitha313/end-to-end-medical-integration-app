import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:audioplayers/audioplayers.dart';
import 'dart:math';
import '../config.dart';
import '../services/api_service.dart';
import '../models/patient_model.dart';
import 'patient_selector_screen.dart';

// ─────────────────────────────────────────────────────────────────────────────
// History Screen — Retrieve & display stored medical readings from backend
// ─────────────────────────────────────────────────────────────────────────────

class HistoryScreen extends StatefulWidget {
  final PatientModel? preSelectedPatient;
  final bool showUnassignedOnly;

  const HistoryScreen({super.key, this.preSelectedPatient, this.showUnassignedOnly = false});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen>
    with SingleTickerProviderStateMixin {
  List<Map<String, dynamic>> _readings = [];
  bool _loading = true;
  String? _error;
  PatientModel? _selectedPatient;

  // Filter
  String? _filterType;   // null = all types
  String? _filterDevice; // null = all devices

  late TabController _tabCtrl;

  // Audio playback
  final AudioPlayer _audioPlayer = AudioPlayer();
  String? _playingId;
  bool _audioPlaying = false;

  // Unique types and devices extracted from data
  List<String> get _readingTypes {
    final s = <String>{};
    for (final r in _readings) {
      final t = r['reading_type'];
      if (t != null) s.add(t as String);
    }
    return s.toList()..sort();
  }

  List<Map<String, dynamic>> get _filtered {
    return _readings.where((r) {
      if (widget.showUnassignedOnly && r['patient_id'] != null) return false;
      if (_filterType   != null && r['reading_type'] != _filterType)   return false;
      if (_filterDevice != null && r['device_id']    != _filterDevice) return false;
      return true;
    }).toList();
  }

  @override
  void initState() {
    super.initState();
    _selectedPatient = widget.preSelectedPatient;
    _tabCtrl = TabController(length: 2, vsync: this);
    _fetchReadings();
    _audioPlayer.onPlayerStateChanged.listen((state) {
      if (!mounted) return;
      setState(() {
        _audioPlaying = state == PlayerState.playing;
        if (state == PlayerState.completed || state == PlayerState.stopped) {
          _playingId = null;
          _audioPlaying = false;
        }
      });
    });
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _audioPlayer.dispose();
    super.dispose();
  }

  Future<void> _fetchReadings() async {
    setState(() { _loading = true; _error = null; });
    final result = await ApiService.getReadings(
      patientId: _selectedPatient?.id,
      limit: 200,
    );
    if (!mounted) return;
    if (result.success) {
      setState(() { _readings = result.data ?? <Map<String, dynamic>>[]; _loading = false; });
    } else {
      setState(() { _error = result.error; _loading = false; });
    }
  }

  Future<void> _changePatient() async {
    final patient = await Navigator.push<PatientModel>(
      context,
      MaterialPageRoute(builder: (_) => const PatientSelectorScreen(
        title: 'Select Patient for History (Optional)',
        allowNoPatientSelection: true,
        noPatientTitle: 'All Patients',
        noPatientSubtitle: 'Show readings for every patient',
      )),
    );
    // Allow null patient (shows all patients)
    setState(() => _selectedPatient = patient);
    await _fetchReadings();
  }

  // ── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final patientName = _selectedPatient?.name ?? 'All Patients';
    return Scaffold(
      backgroundColor: const Color(0xFFF0F6FC),
      appBar: AppBar(
        backgroundColor: const Color(0xFF1A8FD1),
        elevation: 0,
        title: Row(
          children: [
            const Icon(Icons.history_rounded, color: Colors.white, size: 22),
            const SizedBox(width: 10),
            Text(
              widget.showUnassignedOnly ? 'Unassigned Recordings' : 'Reading History',
              style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 18),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: Colors.white),
            onPressed: _fetchReadings,
          ),
        ],
        bottom: TabBar(
          controller: _tabCtrl,
          indicatorColor: Colors.white,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white60,
          tabs: const [
            Tab(icon: Icon(Icons.list_rounded),       text: 'List'),
            Tab(icon: Icon(Icons.show_chart_rounded), text: 'Chart'),
          ],
        ),
      ),
      body: RefreshIndicator(
        onRefresh: _fetchReadings,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? _buildError()
                : SingleChildScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // ── Patient Filter Card ────────────────────────────────
                        Container(
                          margin: const EdgeInsets.all(16),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 12),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            boxShadow: [
                              BoxShadow(
                                  color:
                                      const Color(0xFF1A8FD1).withOpacity(0.08),
                                  blurRadius: 12,
                                  offset: const Offset(0, 4)),
                            ],
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.person_rounded,
                                  color: Color(0xFF1A8FD1), size: 20),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Filter by Patient',
                                      style: TextStyle(
                                          fontSize: 12,
                                          color: Color(0xFF5E7A99),
                                          fontWeight: FontWeight.w500),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      patientName,
                                      style: const TextStyle(
                                          fontSize: 14,
                                          color: Color(0xFF0D3B66),
                                          fontWeight: FontWeight.bold),
                                    ),
                                  ],
                                ),
                              ),
                              ElevatedButton.icon(
                                onPressed: _changePatient,
                                icon: const Icon(Icons.edit_rounded, size: 16),
                                label: const Text('Change',
                                    style: TextStyle(fontSize: 12)),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF1A8FD1),
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 8),
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(8)),
                                ),
                              ),
                            ],
                          ),
                        ),
                        // ── Tab Content ────────────────────────────────────
                        if (_readings.isEmpty)
                          Padding(
                            padding: const EdgeInsets.all(32.0),
                            child: Center(
                              child: Column(
                                mainAxisAlignment:
                                    MainAxisAlignment.center,
                                children: [
                                  const Icon(Icons.description_rounded,
                                      size: 80,
                                      color: Color(0xFFDDE4EB)),
                                  const SizedBox(height: 20),
                                  const Text('No readings yet',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                          fontSize: 16,
                                          color: Color(0xFF5E7A99))),
                                  const SizedBox(height: 8),
                                  const Text(
                                      'Start a session to record medical data',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                          fontSize: 13,
                                          color: Color(0xFF8FA3BC))),
                                ],
                              ),
                            ),
                          )
                        else
                          SizedBox(
                            height:
                                MediaQuery.of(context).size.height - 300,
                            child: TabBarView(
                              controller: _tabCtrl,
                              children: [
                                _buildList(),
                                _buildChart(),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
      ),
    );
  }

  // ── Error state ───────────────────────────────────────────────────────────

  Widget _buildError() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.cloud_off_rounded, size: 60, color: Color(0xFFD63031)),
            const SizedBox(height: 16),
            Text(_error ?? 'Unknown error',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Color(0xFFD63031), fontSize: 15)),
            const SizedBox(height: 20),
            ElevatedButton.icon(
              onPressed: _fetchReadings,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Retry'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF1A8FD1),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Audio helpers ─────────────────────────────────────────────────────────

  Future<void> _toggleAudio(String readingId, String audioFilePath) async {
    final url = '$kApiBaseUrl$audioFilePath';
    if (_playingId == readingId) {
      if (_audioPlaying) {
        await _audioPlayer.pause();
      } else {
        await _audioPlayer.resume();
      }
    } else {
      _playingId = readingId;
      await _audioPlayer.play(UrlSource(url));
    }
  }

  Widget _buildMiniWaveform(List<double> samples, Color color) {
    return SizedBox(
      height: 52,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: List.generate(samples.length, (i) {
          final v = samples[i].clamp(0.0, 1.0);
          return Expanded(
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 1),
              height: 8 + v * 36,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          );
        }),
      ),
    );
  }

  // ── List view ─────────────────────────────────────────────────────────────

  Widget _buildList() {
    final rows = _filtered;
    if (rows.isEmpty) {
      return const Center(
          child: Text('No readings found',
              style: TextStyle(color: Color(0xFF5E7A99), fontSize: 15)));
    }
    return RefreshIndicator(
      onRefresh: _fetchReadings,
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
        itemCount: rows.length,
        itemBuilder: (_, i) => _buildReadingTile(rows[i], i),
      ),
    );
  }

  Widget _buildReadingTile(Map<String, dynamic> r, int i) {
    final type          = (r['reading_type'] as String?) ?? 'RAW';
    final value         = r['value'];
    final unit          = (r['unit']           as String?) ?? '';
    final raw           = r['raw_value']       as String? ?? '';
    final ts            = r['timestamp']       as String? ?? '';
    final deviceId      = r['device_id']       as String? ?? '';
    final audioFilePath = r['audio_file_path'] as String?;
    final readingId     = r['id']              as String? ?? '';
    final rawSignal     = r['signal_points'];
    final signalPoints  = rawSignal != null
        ? (rawSignal as List).map((e) => (e as num).toDouble()).toList()
        : <double>[];

    final color = _typeColor(type);

    String timeStr = ts;
    try {
      final dt = DateTime.parse(ts).toLocal();
      timeStr = '${dt.day.toString().padLeft(2, '0')}/'
          '${dt.month.toString().padLeft(2, '0')}/'
          '${dt.year}  '
          '${dt.hour.toString().padLeft(2, '0')}:'
          '${dt.minute.toString().padLeft(2, '0')}:'
          '${dt.second.toString().padLeft(2, '0')}';
    } catch (_) {}

    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: color.withOpacity(0.2)),
        boxShadow: [
          BoxShadow(
            color: color.withOpacity(0.07),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: color.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(_typeIcon(type), color: color, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(type,
                            style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: color)),
                        const Spacer(),
                        if (value != null)
                          Text(
                            '${(value as num).toStringAsFixed(1)} $unit',
                            style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: color),
                          ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(raw,
                        style: TextStyle(
                            fontSize: 11,
                            color: Colors.grey[500],
                            fontFamily: 'monospace'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Icon(Icons.access_time_rounded,
                            size: 11, color: Colors.grey[400]),
                        const SizedBox(width: 3),
                        Text(timeStr,
                            style:
                                TextStyle(fontSize: 11, color: Colors.grey[400])),
                        const Spacer(),
                        Icon(Icons.memory_rounded,
                            size: 11, color: Colors.grey[400]),
                        const SizedBox(width: 3),
                        Flexible(
                          child: Text(
                            deviceId.length > 12
                                ? '${deviceId.substring(0, 10)}\u2026'
                                : deviceId,
                            style:
                                TextStyle(fontSize: 11, color: Colors.grey[400]),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          // Waveform + playback for AUDIO readings
          if (type == 'AUDIO')
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (signalPoints.isNotEmpty) ...[
                    Text('Waveform',
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: color)),
                    const SizedBox(height: 6),
                    _buildMiniWaveform(signalPoints, color),
                    const SizedBox(height: 8),
                  ],
                  if (audioFilePath != null && audioFilePath.isNotEmpty)
                    Row(
                      children: [
                        ElevatedButton.icon(
                          onPressed: () => _toggleAudio(readingId, audioFilePath),
                          icon: Icon(
                            _playingId == readingId && _audioPlaying
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            size: 18,
                          ),
                          label: Text(
                            _playingId == readingId && _audioPlaying
                                ? 'Pause'
                                : 'Play',
                            style: const TextStyle(fontSize: 12),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: color,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 8),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8)),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  // ── Chart view ─────────────────────────────────────────────────────────────

  Widget _buildChart() {
    final chartData = _filtered
        .where((r) => r['value'] != null && r['reading_type'] != null)
        .toList()
        .reversed
        .toList();

    if (chartData.isEmpty) {
      return const Center(
          child: Text('No numeric data to chart',
              style: TextStyle(color: Color(0xFF5E7A99))));
    }

    final activeType = _filterType ?? _readingTypes.firstOrNull ?? '';
    final typeData =
        chartData.where((r) => r['reading_type'] == activeType).toList();

    if (typeData.isEmpty) {
      return Center(
        child: Text(
          'Select a reading type filter\nto see its trend chart.',
          textAlign: TextAlign.center,
          style: TextStyle(
              color: Colors.grey[500], fontSize: 14, height: 1.6),
        ),
      );
    }

    final color = _typeColor(activeType);

    // AUDIO: show per-recording waveform cards instead of a duration trend
    if (activeType == 'AUDIO') {
      return ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        itemCount: typeData.length,
        itemBuilder: (_, i) {
          final rec = typeData[i];
          final rawSignal = rec['signal_points'];
          final samples = rawSignal != null
              ? (rawSignal as List).map((e) => (e as num).toDouble()).toList()
              : <double>[];
          final recId = rec['id'] as String? ?? '';
          final audioPath = rec['audio_file_path'] as String?;
          String timeStr = '';
          try {
            final dt = DateTime.parse(rec['timestamp'] as String).toLocal();
            timeStr = '${dt.day.toString().padLeft(2, '0')}/'
                '${dt.month.toString().padLeft(2, '0')}/${dt.year}  '
                '${dt.hour.toString().padLeft(2, '0')}:'
                '${dt.minute.toString().padLeft(2, '0')}';
          } catch (_) {}
          final dur = rec['value'];
          return Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: color.withOpacity(0.2)),
              boxShadow: [BoxShadow(color: color.withOpacity(0.06), blurRadius: 8, offset: const Offset(0, 3))],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Icon(Icons.graphic_eq_rounded, color: color, size: 16),
                  const SizedBox(width: 6),
                  Text('Recording ${i + 1}',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: color)),
                  const Spacer(),
                  if (dur != null)
                    Text('${(dur as num).toStringAsFixed(0)} sec',
                        style: TextStyle(fontSize: 12, color: Colors.grey[500])),
                ]),
                const SizedBox(height: 4),
                Text(timeStr, style: TextStyle(fontSize: 11, color: Colors.grey[400])),
                if (samples.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  _buildMiniWaveform(samples, color),
                ] else
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text('No waveform data', style: TextStyle(fontSize: 11, color: Colors.grey[400])),
                  ),
                if (audioPath != null && audioPath.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  ElevatedButton.icon(
                    onPressed: () => _toggleAudio(recId, audioPath),
                    icon: Icon(
                      _playingId == recId && _audioPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      size: 16,
                    ),
                    label: Text(
                      _playingId == recId && _audioPlaying ? 'Pause' : 'Play',
                      style: const TextStyle(fontSize: 12),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: color,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      );
    }

    final spots = <FlSpot>[];
    double minY = double.infinity;
    double maxY = double.negativeInfinity;

    for (int i = 0; i < typeData.length; i++) {
      final v = (typeData[i]['value'] as num).toDouble();
      spots.add(FlSpot(i.toDouble(), v));
      if (v < minY) minY = v;
      if (v > maxY) maxY = v;
    }

    final padding = ((maxY - minY) * 0.15).clamp(1.0, double.infinity);
    minY -= padding;
    maxY += padding;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$activeType  trend  (${typeData.length} points)',
            style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                color: Color(0xFF0D3B66)),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: LineChart(
              LineChartData(
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
                  getDrawingHorizontalLine: (_) => FlLine(
                      color: Colors.grey.withOpacity(0.15),
                      strokeWidth: 1),
                ),
                titlesData: FlTitlesData(
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 42,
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
                      interval:
                          (typeData.length / 5).ceilToDouble().clamp(1, 9999),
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
                minY: minY,
                maxY: maxY,
                lineBarsData: [
                  LineChartBarData(
                    spots: spots,
                    isCurved: true,
                    color: color,
                    barWidth: 2.5,
                    dotData: FlDotData(
                      show: spots.length <= 30,
                      getDotPainter: (_, __, ___, ____) =>
                          FlDotCirclePainter(
                              radius: 3,
                              color: color,
                              strokeWidth: 1,
                              strokeColor: Colors.white),
                    ),
                    belowBarData: BarAreaData(
                        show: true, color: color.withOpacity(0.08)),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Color & icon helpers — ADD NEW TYPES HERE ─────────────────────────────

  Color _typeColor(String type) {
    switch (type.toUpperCase()) {
      case 'TEMP':    return const Color(0xFFE8A020);
      case 'HUM':     return const Color(0xFF1A8FD1);  // ← DHT11 humidity
      case 'HR':      return const Color(0xFFD63031);
      case 'SPO2':    return const Color(0xFF0D9E8A);
      case 'BPSYS':   return const Color(0xFF6C5CE7);
      case 'BPDIA':   return const Color(0xFFA29BFE);
      case 'GLUCOSE': return const Color(0xFF00B894);
      default:        return const Color(0xFF5E7A99);
    }
  }

  IconData _typeIcon(String type) {
    switch (type.toUpperCase()) {
      case 'TEMP':    return Icons.thermostat_rounded;
      case 'HUM':     return Icons.water_drop_rounded; // ← DHT11 humidity
      case 'HR':      return Icons.favorite_rounded;
      case 'SPO2':    return Icons.water_drop_rounded;
      case 'BPSYS':
      case 'BPDIA':   return Icons.show_chart_rounded;
      case 'GLUCOSE': return Icons.opacity_rounded;
      default:        return Icons.data_usage_rounded;
    }
  }
}