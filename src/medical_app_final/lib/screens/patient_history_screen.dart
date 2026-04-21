import 'dart:io';
import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:http/http.dart' as http;
import '../models/patient_model.dart';
import '../services/api_service.dart';
import '../config.dart';
import 'sessions_screen.dart';

class PatientHistoryScreen extends StatefulWidget {
  final PatientModel patient;
  const PatientHistoryScreen({super.key, required this.patient});

  @override
  State<PatientHistoryScreen> createState() => _PatientHistoryScreenState();
}

class _PatientHistoryScreenState extends State<PatientHistoryScreen>
    with SingleTickerProviderStateMixin {
  List<Map<String, dynamic>> _readings = [];
  List<Map<String, dynamic>> _sessions = [];
  bool _loading = true;
  bool _sessionsLoading = false;
  String? _error;
  late TabController _tabCtrl;

  // Filters
  String? _filterType;
  DateTime? _startDate;
  DateTime? _endDate;

  // Comparison — pick two types
  String? _compareType1;
  String? _compareType2;

  // Summary stats
  Map<String, dynamic> _summary = {};

  // Audio player
  final AudioPlayer _audioPlayer = AudioPlayer();
  String? _playingReadingId;
  bool _audioPlaying = false;

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 4, vsync: this);
    _tabCtrl.addListener(() { if (mounted) setState(() {}); });
    _fetch();
    _fetchSummary();
    _fetchSessions();

    _audioPlayer.onPlayerStateChanged.listen((state) {
      if (!mounted) return;
      setState(() {
        _audioPlaying = state == PlayerState.playing;
        if (state == PlayerState.completed || state == PlayerState.stopped) {
          _playingReadingId = null;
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

  Future<void> _fetch() async {
    setState(() { _loading = true; _error = null; });
    final result = await ApiService.getReadings(
      patientId: widget.patient.id,
      limit: 500,
      startDate: _startDate?.toIso8601String(),
      endDate: _endDate?.toIso8601String(),
    );
    if (!mounted) return;
    if (result.success) {
      setState(() {
        _readings = (result.data as List).cast<Map<String, dynamic>>();
        _loading = false;
      });
    } else {
      setState(() { _error = result.error; _loading = false; });
    }
  }

  Future<void> _fetchSummary() async {
    final result = await ApiService.getReadingSummary(patientId: widget.patient.id);
    if (!mounted) return;
    if (result.success) setState(() => _summary = result.data as Map<String, dynamic>);
  }

  Future<void> _fetchSessions() async {
    setState(() => _sessionsLoading = true);
    final result = await ApiService.getSessions(patientId: widget.patient.id, limit: 100);
    if (!mounted) return;
    if (result.success) {
      setState(() {
        _sessions = result.data ?? [];
        _sessionsLoading = false;
      });
    } else {
      setState(() => _sessionsLoading = false);
    }
  }

  List<String> get _readingTypes {
    final s = <String>{};
    for (final r in _readings) {
      if (r['reading_type'] != null) s.add(r['reading_type'] as String);
    }
    return s.toList()..sort();
  }

  List<Map<String, dynamic>> get _filtered {
    return _readings.where((r) {
      if (_filterType != null && r['reading_type'] != _filterType) return false;
      return true;
    }).toList();
  }

  List<Map<String, dynamic>> get _filteredSessions {
    if (_startDate == null && _endDate == null) return _sessions;
    return _sessions.where((s) {
      final startStr = s['start_time'] as String?;
      if (startStr == null || startStr.isEmpty) return false;
      try {
        final dt = DateTime.parse(startStr).toLocal();
        if (_startDate != null && dt.isBefore(_startDate!)) return false;
        if (_endDate != null && dt.isAfter(_endDate!)) return false;
        return true;
      } catch (_) {
        return false;
      }
    }).toList();
  }

  Future<void> _pickDateRange() async {
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      initialDateRange: _startDate != null && _endDate != null
          ? DateTimeRange(start: _startDate!, end: _endDate!)
          : null,
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(
          colorScheme: const ColorScheme.light(primary: Color(0xFF1A8FD1)),
        ),
        child: child!,
      ),
    );
    if (range != null) {
      setState(() {
        _startDate = range.start;
        // Set end date to END of selected day (23:59:59) so all day's readings are included
        _endDate = DateTime(range.end.year, range.end.month, range.end.day + 1);
      });
      _fetch();
    }
  }

  Future<void> _exportToPdf() async {
    _showSnack('Generating report...', isError: false);
    try {
      // Build report content
      final buffer = StringBuffer();
      buffer.writeln('MEDICARE - PATIENT HEALTH REPORT');
      buffer.writeln('=' * 50);
      buffer.writeln('');
      buffer.writeln('PATIENT INFORMATION');
      buffer.writeln('-' * 50);
      buffer.writeln('Name:         ${widget.patient.name}');
      buffer.writeln('Age:          ${widget.patient.age} years');
      buffer.writeln('Gender:       ${widget.patient.gender}');
      if (widget.patient.bloodGroup != null) {
        buffer.writeln('Blood Group:  ${widget.patient.bloodGroup}');
      }
      if (widget.patient.phone != null) {
        buffer.writeln('Contact:      ${widget.patient.phone}');
      }
      buffer.writeln('Generated:    ${DateTime.now().toString().substring(0, 19)}');
      buffer.writeln('');

      buffer.writeln('HEALTH STATISTICS SUMMARY');
      buffer.writeln('-' * 50);
      if (_summary.isEmpty) {
        buffer.writeln('No statistics available');
      } else {
        for (final entry in _summary.entries) {
          final d = entry.value as Map;
          final unit = d['unit'] ?? '';
          buffer.writeln('${entry.key}:');
          buffer.writeln('  Count:   ${d['count'] ?? 0} readings');
          buffer.writeln('  Min:     ${d['min'] ?? 'N/A'} $unit');
          buffer.writeln('  Max:     ${d['max'] ?? 'N/A'} $unit');
          buffer.writeln('  Average: ${d['avg'] ?? 'N/A'} $unit');
          buffer.writeln('');
        }
      }

      buffer.writeln('RECORDED READINGS (Latest 100)');
      buffer.writeln('-' * 50);
      if (_readings.isEmpty) {
        buffer.writeln('No readings available for this patient.');
      } else {
        for (final r in _readings.take(100)) {
          final ts = (r['timestamp'] as String? ?? '').substring(0, 19);
          final type = (r['reading_type'] ?? 'N/A').toString().padRight(8);
          final value = (r['value'] ?? '-').toString().padRight(8);
          final unit = r['unit'] ?? '';
          buffer.writeln('$ts  $type  $value $unit');
        }
      }

      buffer.writeln('');
      buffer.writeln('-' * 50);
      buffer.writeln('Report generated by MediCare Health System');
      buffer.writeln('For medical consultation, contact your healthcare provider.');

      final safeName = widget.patient.name.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '_');
      final fileName = 'MediCare_${safeName}_${DateTime.now().millisecondsSinceEpoch}.txt';

      // ── Save to Downloads folder on Android, Documents on iOS ────────────
      Directory? saveDir;
      if (Platform.isAndroid) {
        // Request storage permission for older Android versions
        final status = await Permission.storage.request();
        // Try the public Downloads folder first
        final downloads = Directory('/storage/emulated/0/Download');
        if (await downloads.exists() && (status.isGranted || await downloads.exists())) {
          saveDir = downloads;
        } else {
          // Fall back to app-specific external storage (visible in file manager)
          saveDir = await getExternalStorageDirectory();
        }
      } else {
        saveDir = await getApplicationDocumentsDirectory();
      }

      saveDir ??= await getApplicationDocumentsDirectory();

      final file = File('${saveDir.path}/$fileName');
      await file.writeAsString(buffer.toString());

      if (!mounted) return;
      showDialog(
        context: context,
        builder: (_) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Row(children: [
            Icon(Icons.check_circle_rounded, color: Color(0xFF0D9E8A)),
            SizedBox(width: 10),
            Text('Report Saved', style: TextStyle(color: Color(0xFF0D3B66), fontWeight: FontWeight.bold)),
          ]),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Your report has been saved to:', style: TextStyle(color: Color(0xFF5E7A99))),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFF0D9E8A).withOpacity(0.08),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  file.path,
                  style: const TextStyle(fontSize: 12, fontFamily: 'monospace', color: Color(0xFF0D3B66)),
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Open your file manager and navigate to the path above to find the report.',
                style: TextStyle(fontSize: 12, color: Color(0xFF5E7A99)),
              ),
            ],
          ),
          actions: [
            ElevatedButton(
              onPressed: () => Navigator.pop(context),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF1A8FD1),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    } catch (e) {
      _showSnack('Export failed: ${e.toString()}', isError: true);
    }
  }

  void _showSnack(String msg, {required bool isError}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg, style: const TextStyle(fontSize: 13)),
      backgroundColor: isError ? const Color(0xFFD63031) : const Color(0xFF0D9E8A),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      margin: const EdgeInsets.all(16),
    ));
  }

  Widget _buildMiniWaveform(List<double> samples, Color color) {
    if (samples.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 4),
        child: Text('No audio data', style: TextStyle(fontSize: 10, color: Colors.grey)),
      );
    }
    return SizedBox(
      height: 40,
      child: Row(
        children: samples.map((amp) {
          return Expanded(
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 0.5),
              decoration: BoxDecoration(
                color: color.withOpacity(0.3),
                borderRadius: BorderRadius.circular(1),
              ),
              height: amp * 40,
              alignment: Alignment.bottomCenter,
            ),
          );
        }).toList(),
      ),
    );
  }

  Future<void> _toggleAudioReading(String readingId, String audioFilePath) async {
    final path = audioFilePath.trim();
    final url = path.startsWith('http') ? path : '$kApiBaseUrl$path';
    try {
      if (_playingReadingId == readingId) {
        if (_audioPlaying) {
          await _audioPlayer.pause();
        } else {
          await _audioPlayer.resume();
        }
        return;
      }
      setState(() {
        _playingReadingId = readingId;
        _audioPlaying = false;
      });
      final response = await http.get(Uri.parse(url))
          .timeout(const Duration(seconds: 5));
      if (response.statusCode == 200 && response.bodyBytes.isNotEmpty) {
        await _audioPlayer.play(BytesSource(response.bodyBytes));
      } else {
        await _audioPlayer.play(UrlSource(url));
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Unable to play this audio recording.'),
        backgroundColor: Color(0xFFD63031),
        behavior: SnackBarBehavior.floating,
      ));
    }
  }

  Future<void> _deleteSessionFromHistory(
      String sessionId, String sessionName) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        title: const Text(
          'Delete Session?',
          style: TextStyle(
            color: Color(0xFF0D3B66),
            fontWeight: FontWeight.bold,
          ),
        ),
        content: Text(
          'This will permanently delete "$sessionName" '
          'and all its readings.',
          style: const TextStyle(color: Color(0xFF5E7A99)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel',
                style: TextStyle(color: Color(0xFF5E7A99))),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFD63031),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    final ok = await ApiService.deleteSession(sessionId);
    if (!mounted) return;

    if (ok) {
      setState(() =>
          _sessions.removeWhere((s) => s['id'] == sessionId));
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Session deleted'),
          backgroundColor: Color(0xFF0D9E8A),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Failed to delete session'),
          backgroundColor: Color(0xFFD63031),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF0F6FC),
      appBar: AppBar(
        backgroundColor: const Color(0xFF1A8FD1),
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('History & Analytics', style: TextStyle(
              color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
          Text(widget.patient.name, style: const TextStyle(color: Colors.white70, fontSize: 11)),
        ]),
        actions: [
          IconButton(
            icon: const Icon(Icons.calendar_month_rounded, color: Colors.white),
            tooltip: 'Date range',
            onPressed: _pickDateRange,
          ),
          IconButton(
            icon: const Icon(Icons.picture_as_pdf_rounded, color: Colors.white),
            tooltip: 'Export report',
            onPressed: _exportToPdf,
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: Colors.white),
            onPressed: () { _fetch(); _fetchSummary(); _fetchSessions(); },
          ),
        ],
        bottom: TabBar(
          controller: _tabCtrl,
          indicatorColor: Colors.white,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white60,
          tabs: const [
            Tab(icon: Icon(Icons.folder_special_rounded, size: 18), text: 'Sessions'),
            Tab(icon: Icon(Icons.list_rounded, size: 18), text: 'List'),
            Tab(icon: Icon(Icons.show_chart_rounded, size: 18), text: 'Trend'),
            Tab(icon: Icon(Icons.compare_rounded, size: 18), text: 'Compare'),
          ],
        ),
      ),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: Color(0xFF1A8FD1),
              ),
            )
          : _error != null
              ? Center(child: Text(_error!, style: const TextStyle(color: Color(0xFFD63031))))
              : Column(children: [
                  _buildDateBanner(),
                  _buildFilterChips(),
                  Expanded(child: TabBarView(
                    controller: _tabCtrl,
                    children: [_buildSessions(), _buildList(), _buildTrendChart(), _buildCompareChart()],
                  )),
                ]),
    );
  }

  Widget _buildDateBanner() {
    if (_startDate == null && _endDate == null) return const SizedBox.shrink();
    return Container(
      color: const Color(0xFF1A8FD1).withOpacity(0.1),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(children: [
        const Icon(Icons.calendar_today_rounded, size: 14, color: Color(0xFF1A8FD1)),
        const SizedBox(width: 8),
        Text(
          '${_fmt(_startDate)} → ${_fmt(_endDate)}',
          style: const TextStyle(fontSize: 12, color: Color(0xFF1A8FD1), fontWeight: FontWeight.w600),
        ),
        const Spacer(),
        GestureDetector(
          onTap: () { setState(() { _startDate = null; _endDate = null; }); _fetch(); },
          child: const Icon(Icons.close_rounded, size: 16, color: Color(0xFF1A8FD1)),
        ),
      ]),
    );
  }

  String _fmt(DateTime? d) {
    if (d == null) return '--';
    return '${d.day}/${d.month}/${d.year}';
  }

  Widget _buildFilterChips() {
    // Sessions tab (index 0): hide chips entirely
    if (_tabCtrl.index == 0) return const SizedBox.shrink();
    if (_readings.isEmpty) return const SizedBox.shrink();

    var types = _readingTypes;
    // Trend tab (index 2): hide HUMIDITY when HUM already exists — same sensor, different label
    if (_tabCtrl.index == 2 && types.contains('HUM') && types.contains('HUMIDITY')) {
      types = types.where((t) => t != 'HUMIDITY').toList();
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Row(children: [
        _chip('All', _filterType == null, () => setState(() => _filterType = null)),
        ...types.map((t) => _chip(t, _filterType == t,
            () => setState(() => _filterType = _filterType == t ? null : t))),
      ]),
    );
  }

  Widget _chip(String label, bool selected, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(right: 6),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFF1A8FD1) : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
              color: selected ? const Color(0xFF1A8FD1) : Colors.grey.withOpacity(0.3)),
        ),
        child: Text(label, style: TextStyle(
            fontSize: 12,
            color: selected ? Colors.white : const Color(0xFF5E7A99),
            fontWeight: selected ? FontWeight.w600 : FontWeight.normal)),
      ),
    );
  }

  Widget _buildSessions() {
    if (_sessionsLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    final sessions = _filteredSessions;

    if (sessions.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.folder_off_rounded, size: 48, color: Color(0xFFB0BEC5)),
            const SizedBox(height: 12),
            Text(
              _startDate != null || _endDate != null
                  ? 'No sessions in the selected date range'
                  : 'No sessions recorded for this patient',
              style: const TextStyle(color: Color(0xFF5E7A99), fontSize: 15),
              textAlign: TextAlign.center,
            ),
            if (_startDate != null || _endDate != null) ...[
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: () { setState(() { _startDate = null; _endDate = null; }); _fetch(); },
                icon: const Icon(Icons.clear_rounded, size: 16),
                label: const Text('Clear date filter'),
              ),
            ],
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
      itemCount: sessions.length,
      itemBuilder: (_, i) {
        final session = sessions[i];
        final sessionId = session['id'] as String? ?? '';
        final rawDeviceName = session['device_name'] as String?;
        final rawDeviceId   = session['device_id']   as String? ?? '';
        // Use device_name if available, fall back to shortened device_id
        final deviceName = (rawDeviceName != null && rawDeviceName.isNotEmpty)
            ? rawDeviceName
            : rawDeviceId.length > 12
                ? rawDeviceId.substring(0, 12)
                : rawDeviceId.isNotEmpty
                    ? rawDeviceId
                    : 'Unknown Device';
        final sessionName = session['session_name'] as String?
            ?? 'Session $sessionId';
        final paramsRecorded = (session['params_recorded'] as List?)
            ?.cast<String>() ?? [];
        final isAudioSession = paramsRecorded.contains('AUDIO') ||
            sessionName.toLowerCase().contains('audio') ||
            (session['reading_count'] as int? ?? 0) > 0 &&
                paramsRecorded.isEmpty;
        final startStr = session['start_time'] as String? ?? '';
        final endStr = session['end_time'] as String?;
        final readingCount = session['reading_count'] as int? ?? 0;

        String startLabel = startStr;
        String startTimeFormatted = startStr;
        try {
          final dt = DateTime.parse(startStr).toLocal();
          startLabel = '${dt.day}/${dt.month}/${dt.year} '
              '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
          startTimeFormatted = dt.toIso8601String();
        } catch (_) {}

        String endLabel = '';
        if (endStr != null && endStr.isNotEmpty) {
          try {
            final dt = DateTime.parse(endStr).toLocal();
            endLabel = '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
          } catch (_) {}
        }

        // Calculate duration if both start and end times are available
        String durationLabel = '0m';
        if (endStr != null && endStr.isNotEmpty) {
          try {
            final start = DateTime.parse(startStr);
            final end = DateTime.parse(endStr);
            final duration = end.difference(start);
            final minutes = duration.inMinutes;
            final seconds = duration.inSeconds % 60;
            durationLabel = '$minutes' + (seconds > 0 ? 'm ${seconds}s' : 'm');
          } catch (_) {}
        }

        return GestureDetector(
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => SessionDetailScreen(
                sessionId: sessionId,
                deviceName: deviceName,
                startLabel: startLabel,
                startTimeStr: startTimeFormatted,
                endTimeStr: endStr ?? '',
                params: const [],
                initialTabIndex: 0,
              ),
            ),
          ),
          child: Card(
            margin: const EdgeInsets.only(bottom: 10),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            elevation: 2,
            shadowColor: const Color(0xFF1A8FD1).withOpacity(0.10),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // ── Header ──────────────────────────────────
                  Row(
                    children: [
                      Container(
                        width: 42, height: 42,
                        decoration: BoxDecoration(
                          color: const Color(0xFF1A8FD1).withOpacity(0.12),
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: const Icon(Icons.folder_special_rounded,
                            color: Color(0xFF1A8FD1), size: 22),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              sessionName,
                              style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF0D3B66)),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              startLabel,
                              style: TextStyle(
                                  fontSize: 11, color: Colors.grey[500]),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0D9E8A).withOpacity(0.12),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Text(
                          'COMPLETED',
                          style: TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF0D9E8A)),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // ── Device name row ──────────────────────────
                  Row(
                    children: [
                      const Icon(Icons.memory_rounded,
                          size: 13, color: Color(0xFF5E7A99)),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          'Recorded from: $deviceName',
                          style: const TextStyle(
                              fontSize: 11,
                              color: Color(0xFF5E7A99),
                              fontWeight: FontWeight.w500),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // ── Stats chips ──────────────────────────────
                  Row(
                    children: [
                      _sessionChip(Icons.data_usage_rounded,
                          '$readingCount readings'),
                      const SizedBox(width: 8),
                      _sessionChip(Icons.timer_rounded, durationLabel),
                      if (endStr != null && endStr.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        _sessionChip(
                            Icons.stop_circle_outlined, 'End $endLabel'),
                      ],
                    ],
                  ),
                  const SizedBox(height: 12),

                  // ── Action buttons ───────────────────────────
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => SessionDetailScreen(
                                sessionId: sessionId,
                                deviceName: sessionName,
                                startLabel: startLabel,
                                startTimeStr: startTimeFormatted,
                                endTimeStr: endStr ?? '',
                                params: const [],
                                initialTabIndex: 0,
                              ),
                            ),
                          ),
                          icon: const Icon(
                              Icons.play_circle_outline_rounded, size: 16),
                          label: const Text('View Session'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFF1A8FD1),
                            side: BorderSide(
                                color: const Color(0xFF1A8FD1)
                                    .withOpacity(0.4)),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10)),
                            padding: const EdgeInsets.symmetric(vertical: 8),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      OutlinedButton.icon(
                        onPressed: () => _deleteSessionFromHistory(
                            sessionId, sessionName),
                        icon: const Icon(Icons.delete_outline_rounded,
                            size: 16),
                        label: const Text('Delete'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFD63031),
                          side: BorderSide(
                              color:
                                  const Color(0xFFD63031).withOpacity(0.4)),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10)),
                          padding: const EdgeInsets.symmetric(
                              vertical: 8, horizontal: 12),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _sessionChip(IconData icon, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFF1A8FD1).withOpacity(0.1),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: const Color(0xFF1A8FD1)),
          const SizedBox(width: 4),
          Text(label,
              style: const TextStyle(fontSize: 10, color: Color(0xFF1A8FD1),
                  fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  Widget _buildList() {
    final rows = _filtered;
    if (rows.isEmpty) return const Center(child: Text('No readings found',
        style: TextStyle(color: Color(0xFF5E7A99))));

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
      itemCount: rows.length,
      itemBuilder: (_, i) {
        final r = rows[i];
        final type = (r['reading_type'] as String?) ?? 'RAW';
        final value = r['value'];
        final unit = (r['unit'] as String?) ?? '';
        final ts = r['timestamp'] as String? ?? '';
        final color = _typeColor(type);

        String timeStr = ts;
        try {
          final dt = DateTime.parse(ts).toLocal();
          timeStr = '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year} '
              '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
        } catch (_) {}

        return Container(
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: color.withOpacity(0.15)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Container(
                  width: 36, height: 36,
                  decoration: BoxDecoration(
                      color: color.withOpacity(0.12), borderRadius: BorderRadius.circular(8)),
                  child: Icon(_typeIcon(type), color: color, size: 18),
                ),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(type, style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: color)),
                  Text(timeStr, style: TextStyle(fontSize: 10, color: Colors.grey[400])),
                ])),
                if (value != null)
                  Text('${(value as num).toStringAsFixed(1)} $unit',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: color)),
              ]),
              if (type == 'AUDIO') ...[
                const SizedBox(height: 10),
                // Show waveform from signal_points (what the API actually returns)
                Builder(builder: (context) {
                  final rawSignal = r['signal_points'];
                  final signalPoints = rawSignal is List
                      ? rawSignal.map((e) => (e as num).toDouble()).toList()
                      : <double>[];
                  final audioFilePath = r['audio_file_path'] as String?;
                  final readingId = r['id'] as String? ?? '';
                  final isThisPlaying = _playingReadingId == readingId;

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (signalPoints.isNotEmpty) ...[
                        Text('Waveform',
                            style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: color)),
                        const SizedBox(height: 6),
                        _buildMiniWaveform(signalPoints, color),
                        const SizedBox(height: 8),
                      ] else ...[
                        Text('No waveform data stored',
                            style: TextStyle(
                                fontSize: 11, color: Colors.grey[400])),
                        const SizedBox(height: 8),
                      ],
                      if (audioFilePath != null && audioFilePath.isNotEmpty)
                        Row(children: [
                          ElevatedButton.icon(
                            onPressed: () => _toggleAudioReading(readingId, audioFilePath),
                            icon: Icon(
                              isThisPlaying && _audioPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              size: 16,
                            ),
                            label: Text(
                              isThisPlaying && _audioPlaying ? 'Pause' : 'Play',
                              style: const TextStyle(fontSize: 12),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: color,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 7),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8)),
                            ),
                          ),
                        ]),
                    ],
                  );
                }),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildTrendChart() {
    final activeType = _filterType ?? _readingTypes.firstOrNull ?? '';
    // For AUDIO type, redirect user to Sessions tab with a clear message
    if (activeType.toUpperCase() == 'AUDIO') {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.graphic_eq_rounded,
                  size: 56, color: Color(0xFF1A8FD1)),
              const SizedBox(height: 16),
              const Text(
                'Audio recordings are shown as waveforms,\nnot numeric trend charts.',
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 15,
                    color: Color(0xFF0D3B66),
                    fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              const Text(
                'Open a session to play back and view\nthe audio waveform.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: Color(0xFF5E7A99)),
              ),
              const SizedBox(height: 20),
              OutlinedButton.icon(
                onPressed: () => _tabCtrl.animateTo(0),
                icon: const Icon(Icons.folder_special_rounded, size: 18),
                label: const Text('Go to Sessions'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF1A8FD1),
                  side: const BorderSide(color: Color(0xFF1A8FD1)),
                  padding: const EdgeInsets.symmetric(
                      horizontal: 20, vertical: 10),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10)),
                ),
              ),
            ],
          ),
        ),
      );
    }
    if (activeType.isEmpty) return const Center(child: Text(
        'Select a reading type filter above', style: TextStyle(color: Color(0xFF5E7A99))));

    final data = _readings
        .where((r) => r['reading_type'] == activeType && r['value'] != null)
        .toList().reversed.toList();

    if (data.isEmpty) return const Center(child: Text(
        'No numeric data for selected type', style: TextStyle(color: Color(0xFF5E7A99))));

    final color = _typeColor(activeType);
    final spots = <FlSpot>[];
    double minY = double.infinity, maxY = double.negativeInfinity;
    for (int i = 0; i < data.length; i++) {
      final v = (data[i]['value'] as num).toDouble();
      spots.add(FlSpot(i.toDouble(), v));
      if (v < minY) minY = v;
      if (v > maxY) maxY = v;
    }
    final pad = ((maxY - minY) * 0.15).clamp(1.0, 9999.0);
    minY -= pad; maxY += pad;

    // Summary row
    final statEntry = _summary[activeType] as Map?;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Column(children: [
        if (statEntry != null) _buildStatRow(activeType, statEntry, color),
        const SizedBox(height: 12),
        Text('$activeType trend (${data.length} readings)',
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF0D3B66))),
        const SizedBox(height: 8),
        Expanded(child: LineChart(LineChartData(
          gridData: FlGridData(show: true, drawVerticalLine: false,
              getDrawingHorizontalLine: (_) => FlLine(
                  color: Colors.grey.withOpacity(0.12), strokeWidth: 1)),
          titlesData: FlTitlesData(
            leftTitles: AxisTitles(sideTitles: SideTitles(
              showTitles: true, reservedSize: 44,
              getTitlesWidget: (v, _) => Text(v.toStringAsFixed(1),
                  style: const TextStyle(fontSize: 9, color: Color(0xFF5E7A99))),
            )),
            bottomTitles: AxisTitles(sideTitles: SideTitles(
              showTitles: true,
              interval: (data.length / 5).ceilToDouble().clamp(1, 9999),
              getTitlesWidget: (v, _) => Text('${v.toInt() + 1}',
                  style: const TextStyle(fontSize: 9, color: Color(0xFF5E7A99))),
            )),
            topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          ),
          borderData: FlBorderData(show: true,
              border: Border.all(color: Colors.grey.withOpacity(0.15))),
          minY: minY, maxY: maxY,
          lineBarsData: [LineChartBarData(
            spots: spots, isCurved: true, color: color, barWidth: 2.5,
            dotData: FlDotData(show: spots.length <= 40,
                getDotPainter: (_, __, ___, ____) => FlDotCirclePainter(
                    radius: 3, color: color, strokeWidth: 1, strokeColor: Colors.white)),
            belowBarData: BarAreaData(show: true, color: color.withOpacity(0.07)),
          )],
        ))),
      ]),
    );
  }

  Widget _buildStatRow(String type, Map stat, Color color) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withOpacity(0.06),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withOpacity(0.2)),
      ),
      child: Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
        _statItem('Min', '${stat['min']} ${stat['unit'] ?? ''}', color),
        _statItem('Avg', '${stat['avg']} ${stat['unit'] ?? ''}', color),
        _statItem('Max', '${stat['max']} ${stat['unit'] ?? ''}', color),
        _statItem('Count', '${stat['count']}', color),
      ]),
    );
  }

  Widget _statItem(String label, String value, Color color) {
    return Column(children: [
      Text(value, style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: color)),
      Text(label, style: const TextStyle(fontSize: 10, color: Color(0xFF5E7A99))),
    ]);
  }

  Widget _buildCompareChart() {
    if (_readingTypes.length < 2) {
      return const Center(child: Text(
          'Need at least 2 parameter types to compare',
          style: TextStyle(color: Color(0xFF5E7A99)), textAlign: TextAlign.center));
    }

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(children: [
        // Type selectors
        Row(children: [
          Expanded(child: _typeDropdown('Parameter 1', _compareType1,
              (v) => setState(() => _compareType1 = v), const Color(0xFF1A8FD1))),
          const SizedBox(width: 10),
          Expanded(child: _typeDropdown('Parameter 2', _compareType2,
              (v) => setState(() => _compareType2 = v), const Color(0xFFD63031))),
        ]),
        const SizedBox(height: 12),
        if (_compareType1 == null || _compareType2 == null)
          const Expanded(child: Center(child: Text(
              'Select two parameters above to compare',
              style: TextStyle(color: Color(0xFF5E7A99)), textAlign: TextAlign.center)))
        else
          Expanded(child: _renderCompareChart()),
      ]),
    );
  }

  Widget _typeDropdown(String hint, String? value, ValueChanged<String?> onChanged, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: color.withOpacity(0.07),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withOpacity(0.3)),
      ),
      child: DropdownButton<String>(
        value: value,
        isExpanded: true,
        hint: Text(hint, style: TextStyle(fontSize: 12, color: color)),
        underline: const SizedBox(),
        onChanged: onChanged,
        items: _readingTypes.map((t) => DropdownMenuItem(
            value: t, child: Text(t, style: const TextStyle(fontSize: 13)))).toList(),
      ),
    );
  }

  Widget _renderCompareChart() {
    final d1 = _readings.where((r) => r['reading_type'] == _compareType1 && r['value'] != null)
        .toList().reversed.toList();
    final d2 = _readings.where((r) => r['reading_type'] == _compareType2 && r['value'] != null)
        .toList().reversed.toList();

    if (d1.isEmpty || d2.isEmpty) {
      return const Center(child: Text('Not enough data for comparison',
          style: TextStyle(color: Color(0xFF5E7A99))));
    }

    final spots1 = <FlSpot>[];
    final spots2 = <FlSpot>[];
    double minY = double.infinity, maxY = double.negativeInfinity;

    for (int i = 0; i < d1.length; i++) {
      final v = (d1[i]['value'] as num).toDouble();
      spots1.add(FlSpot(i.toDouble(), v));
      if (v < minY) minY = v;
      if (v > maxY) maxY = v;
    }
    for (int i = 0; i < d2.length; i++) {
      final v = (d2[i]['value'] as num).toDouble();
      spots2.add(FlSpot(i.toDouble(), v));
      if (v < minY) minY = v;
      if (v > maxY) maxY = v;
    }

    final pad = ((maxY - minY) * 0.15).clamp(1.0, 9999.0);
    minY -= pad; maxY += pad;

    return Column(children: [
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        _legend(_compareType1!, const Color(0xFF1A8FD1)),
        const SizedBox(width: 20),
        _legend(_compareType2!, const Color(0xFFD63031)),
      ]),
      const SizedBox(height: 10),
      Expanded(child: LineChart(LineChartData(
        gridData: FlGridData(show: true, drawVerticalLine: false,
            getDrawingHorizontalLine: (_) => FlLine(color: Colors.grey.withOpacity(0.12), strokeWidth: 1)),
        titlesData: FlTitlesData(
          leftTitles: AxisTitles(sideTitles: SideTitles(
            showTitles: true, reservedSize: 44,
            getTitlesWidget: (v, _) => Text(v.toStringAsFixed(0),
                style: const TextStyle(fontSize: 9, color: Color(0xFF5E7A99))),
          )),
          bottomTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        ),
        borderData: FlBorderData(show: true, border: Border.all(color: Colors.grey.withOpacity(0.15))),
        minY: minY, maxY: maxY,
        lineBarsData: [
          LineChartBarData(spots: spots1, isCurved: true, color: const Color(0xFF1A8FD1),
              barWidth: 2, dotData: const FlDotData(show: false)),
          LineChartBarData(spots: spots2, isCurved: true, color: const Color(0xFFD63031),
              barWidth: 2, dotData: const FlDotData(show: false)),
        ],
      ))),
    ]);
  }

  Widget _legend(String label, Color color) {
    return Row(children: [
      Container(width: 16, height: 3, color: color),
      const SizedBox(width: 6),
      Text(label, style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.w600)),
    ]);
  }

  Color _typeColor(String type) {
    switch (type.toUpperCase()) {
      case 'HR': return const Color(0xFFD63031);
      case 'SPO2': return const Color(0xFF1A8FD1);
      case 'TEMP': return const Color(0xFFE8A020);
      case 'BPSYS': return const Color(0xFF6C5CE7);
      case 'BPDIA': return const Color(0xFFA29BFE);
      case 'GLUCOSE': return const Color(0xFF00B894);
      default: return const Color(0xFF5E7A99);
    }
  }

  IconData _typeIcon(String type) {
    switch (type.toUpperCase()) {
      case 'HR': return Icons.favorite_rounded;
      case 'SPO2': return Icons.water_drop_rounded;
      case 'TEMP': return Icons.thermostat_rounded;
      case 'BPSYS': case 'BPDIA': return Icons.show_chart_rounded;
      case 'GLUCOSE': return Icons.opacity_rounded;
      default: return Icons.data_usage_rounded;
    }
  }
}