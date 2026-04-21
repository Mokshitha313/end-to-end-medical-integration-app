import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import '../config.dart';
import '../services/api_service.dart';
import '../services/recording_constants.dart';
import '../models/patient_model.dart';
import 'patient_selector_screen.dart';

// ─────────────────────────────────────────────────────────────────────────────
// SessionsScreen — list all recorded sessions, optionally filtered by patient
// Place at: lib/screens/sessions_screen.dart
// ─────────────────────────────────────────────────────────────────────────────

class SessionsScreen extends StatefulWidget {
  final PatientModel? preSelectedPatient;
  final bool unassignedOnly;

  const SessionsScreen({
    super.key,
    this.preSelectedPatient,
    this.unassignedOnly = false,
  });

  @override
  State<SessionsScreen> createState() => _SessionsScreenState();
}

class _SessionsScreenState extends State<SessionsScreen> {
  List<Map<String, dynamic>> _sessions = [];
  bool _loading = true;
  String? _error;
  PatientModel? _selectedPatient;

  @override
  void initState() {
    super.initState();
    _selectedPatient = widget.preSelectedPatient;
    _fetchSessions();
  }

  @override
  void dispose() {
    super.dispose();
  }

  Future<void> _fetchSessions() async {
    setState(() { _loading = true; _error = null; });
    final result = await ApiService.getSessions(
      patientId: widget.unassignedOnly ? null : _selectedPatient?.id,
      limit: 100,
    );
    if (!mounted) return;
    if (result.success) {
      final rows = result.data ?? <Map<String, dynamic>>[];
      final filtered = widget.unassignedOnly
          ? rows.where((s) {
              final pid = s['patient_id'];
              if (pid == null) return true;
              final normalized = pid.toString().trim();
              return normalized.isEmpty || normalized == kUnassignedPatientId;
            }).toList()
          : rows;
      setState(() { _sessions = filtered; _loading = false; });
    } else {
      setState(() { _error = result.error; _loading = false; });
    }
  }

  Future<void> _changePatient() async {
    final patient = await Navigator.push<PatientModel>(
      context,
      MaterialPageRoute(builder: (_) => const PatientSelectorScreen(
        title: 'Select Patient for Sessions',
      )),
    );
    if (patient != null) {
      setState(() => _selectedPatient = patient);
      await _fetchSessions();
    }
  }

  Future<void> _deleteSession(String sessionId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Delete Session',
            style: TextStyle(color: Color(0xFF0D3B66), fontWeight: FontWeight.bold)),
        content: const Text(
          'This will permanently delete this session and all its readings. Are you sure?',
          style: TextStyle(color: Color(0xFF5E7A99), height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel', style: TextStyle(color: Color(0xFF5E7A99))),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFD63031),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    final messenger = ScaffoldMessenger.maybeOf(context);
    
    final ok = await ApiService.deleteSession(sessionId);
    if (!mounted) return;
    
    if (ok) {
      setState(() => _sessions.removeWhere((s) {
        final id = (s['id'] ?? s['session_id'])?.toString();
        return id == sessionId;
      }));
      
      messenger?.showSnackBar(const SnackBar(
        content: Text('Session deleted'),
        backgroundColor: Color(0xFF0D9E8A),
        behavior: SnackBarBehavior.floating,
      ));
    } else {
      messenger?.showSnackBar(const SnackBar(
        content: Text('Failed to delete session'),
        backgroundColor: Color(0xFFD63031),
        behavior: SnackBarBehavior.floating,
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final patientName =
      widget.unassignedOnly ? 'Unassigned Recordings' : (_selectedPatient?.name ?? 'All Patients');
    
    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (_, __) {},
      child: Scaffold(
        backgroundColor: const Color(0xFFF0F6FC),
        appBar: AppBar(
          backgroundColor: const Color(0xFF1A8FD1),
          elevation: 0,
          title: const Row(
            children: [
              Icon(Icons.folder_special_rounded, color: Colors.white, size: 22),
              SizedBox(width: 10),
              Text('Recorded Sessions',
                  style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 18)),
            ],
          ),
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh_rounded, color: Colors.white),
              onPressed: _fetchSessions,
            ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ── Patient Filter Card ────────────────────────────────
          Container(
            margin: const EdgeInsets.all(16),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              boxShadow: [
                BoxShadow(
                    color: const Color(0xFF1A8FD1).withOpacity(0.08),
                    blurRadius: 12,
                    offset: const Offset(0, 4)),
              ],
            ),
            child: Row(
              children: [
                Icon(
                  widget.unassignedOnly ? Icons.inventory_2_rounded : Icons.person_rounded,
                  color: const Color(0xFF1A8FD1),
                  size: 20,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.unassignedOnly ? 'Showing' : 'Filter by Patient',
                        style: const TextStyle(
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
                if (!widget.unassignedOnly)
                  ElevatedButton.icon(
                    onPressed: _changePatient,
                    icon: const Icon(Icons.edit_rounded, size: 16),
                    label: const Text('Change', style: TextStyle(fontSize: 12)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF1A8FD1),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
              ],
            ),
          ),

          Expanded(
            child: RefreshIndicator(
              onRefresh: _fetchSessions,
              child: _loading
                  ? _buildLoadingState()
                  : _error != null
                      ? _buildError()
                      : _sessions.isEmpty
                          ? _buildEmpty()
                          : _buildList(),
            ),
          ),
        ],
      ),
    ),
    );
  }

  Widget _buildLoadingState() {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: const [
        SizedBox(height: 120),
        Center(
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: Color(0xFF1A8FD1),
          ),
        ),
        SizedBox(height: 16),
        Center(
          child: Text(
            'Loading recordings...',
            style: TextStyle(color: Color(0xFF5E7A99), fontSize: 14),
          ),
        ),
      ],
    );
  }

  Widget _buildError() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.cloud_off_rounded, size: 60, color: Color(0xFFD63031)),
          const SizedBox(height: 16),
          Text(_error!, textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFFD63031), fontSize: 15)),
          const SizedBox(height: 20),
          ElevatedButton.icon(
            onPressed: _fetchSessions,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Retry'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF1A8FD1),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmpty() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 90,
            height: 90,
            decoration: BoxDecoration(
              color: const Color(0xFF1A8FD1).withOpacity(0.1),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.folder_open_rounded,
                size: 48, color: Color(0xFF1A8FD1)),
          ),
          const SizedBox(height: 20),
          const Text('No sessions recorded yet',
              style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF0D3B66))),
          const SizedBox(height: 8),
          Text(
            'Connect a device and tap\n"START RECORDING" to begin',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, color: Colors.grey[500], height: 1.5),
          ),
        ],
      ),
    );
  }

  Widget _buildList() {
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      physics: const AlwaysScrollableScrollPhysics(),
      itemCount: _sessions.length,
      itemBuilder: (_, i) => _buildSessionCard(_sessions[i]),
    );
  }

  Widget _buildSessionCard(Map<String, dynamic> session) {
    final sessionId   = (session['id'] ?? session['session_id'])?.toString() ?? '';
    final params = (session['params_recorded'] as List?)?.cast<String>() ?? [];
    final rawSessionName = session['session_name'] as String?;
    final startStr = (session['start_time'] ?? session['started_at']) as String? ?? '';
    String timeLabel = '';
    try {
      final dt = DateTime.parse(startStr).toLocal();
      timeLabel = '${dt.day.toString().padLeft(2,'0')}/${dt.month.toString().padLeft(2,'0')}/${dt.year} '
          '${dt.hour.toString().padLeft(2,'0')}:${dt.minute.toString().padLeft(2,'0')}';
    } catch (_) {}

    final bool isAudio = params.contains('AUDIO') ||
        (rawSessionName?.toLowerCase().contains('audio') ?? false);
    final bool isEsp = !isAudio && params.any((p) =>
        ['TEMP','HUM','HR','SPO2','BPSYS','BPDIA','GLUCOSE'].contains(p.toUpperCase()));

    final deviceName = isAudio
        ? 'Audio Session $timeLabel'
        : isEsp
            ? 'ESP Session $timeLabel'
            : (rawSessionName != null && rawSessionName.isNotEmpty)
                ? rawSessionName
                : 'Session $timeLabel';
    final endStr      = (session['end_time'] ?? session['ended_at']) as String?;
    final notes = (session['notes'] as String?) ?? '';
    final durationFromNotes = RegExp(r'Duration:\s*(\d+)s', caseSensitive: false)
      .firstMatch(notes)
      ?.group(1);
    final durationFromNotesS = durationFromNotes == null ? null : int.tryParse(durationFromNotes);
    final durationS   =
      (session['duration_seconds'] as num?)?.toInt() ??
      (session['duration'] as num?)?.toInt() ??
      durationFromNotesS;

    final isRecording = false;
    final status = 'completed';
    final count       = (session['reading_count'] as num?)?.toInt() ?? 0;

    // Determine session type
    String? typeLabel;
    Color? typeColor;
    if (params.contains('AUDIO') || deviceName.toLowerCase().contains('audio')) {
      typeLabel = 'AUDIO';
      typeColor = const Color(0xFF6C5CE7);
    } else if (params.any((p) => ['TEMP', 'HUM', 'HR', 'SPO2', 'BPSYS', 'BPDIA'].contains(p))) {
      typeLabel = 'ESP';
      typeColor = const Color(0xFF0D9E8A);
    }

    final isCompleted  = true;
    final statusColor  = isCompleted
        ? const Color(0xFF0D9E8A)
        : isRecording
            ? const Color(0xFFD63031)
            : const Color(0xFFE8A020);

    String startLabel = startStr;
    String endLabel   = endStr ?? '—';
    try {
      final dt = DateTime.parse(startStr).toLocal();
      startLabel =
          '${dt.day.toString().padLeft(2,'0')}/${dt.month.toString().padLeft(2,'0')}/${dt.year}  '
          '${dt.hour.toString().padLeft(2,'0')}:${dt.minute.toString().padLeft(2,'0')}';
      if (endStr != null) {
        final de = DateTime.parse(endStr).toLocal();
        endLabel = '${de.hour.toString().padLeft(2,'0')}:${de.minute.toString().padLeft(2,'0')}';
      }
    } catch (_) {}

    String durationLabel = '00:00';
    int? effectiveDurationS = durationS;
    
    // If duration is missing or 0, try to calculate from start/end times
    if ((effectiveDurationS == null || effectiveDurationS <= 0) && 
        startStr.isNotEmpty && endStr != null) {
      try {
        final ds = DateTime.parse(startStr);
        final de = DateTime.parse(endStr);
        final calculated = de.difference(ds).inSeconds;
        if (calculated > 0) {
          effectiveDurationS = calculated;
        }
      } catch (_) {}
    }
    
    // Display duration only if valid (> 0)
    if (effectiveDurationS != null && effectiveDurationS > 0) {
      final m = (effectiveDurationS ~/ 60).toString().padLeft(2, '0');
      final s = (effectiveDurationS % 60).toString().padLeft(2, '0');
      durationLabel = '$m:$s';
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: statusColor.withOpacity(0.2), width: 1.2),
        boxShadow: [
          BoxShadow(
            color: statusColor.withOpacity(0.08),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => SessionDetailScreen(
                sessionId:  sessionId,
                deviceName: deviceName,
                startLabel: startLabel,
                startTimeStr: startStr,
                endTimeStr: endStr ?? '',
                params:     params,
                initialTabIndex: 0,
                unassignedOnly: widget.unassignedOnly,
              ),
            ),
          ),
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // ── Header row ───────────────────────────────────────────
                Row(
                  children: [
                    Container(
                      width: 42, height: 42,
                      decoration: BoxDecoration(
                        color: statusColor.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: Icon(
                        isCompleted
                            ? Icons.check_circle_rounded
                            : isRecording
                                ? Icons.fiber_manual_record
                                : Icons.warning_rounded,
                        color: statusColor, size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(deviceName,
                              style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF0D3B66))),
                          const SizedBox(height: 2),
                          Text(startLabel,
                              style: TextStyle(fontSize: 12, color: Colors.grey[500])),
                        ],
                      ),
                    ),
                    // Status badge
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(
                        color: statusColor.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        isRecording ? 'LIVE' : status.toUpperCase(),
                        style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: statusColor),
                      ),
                    ),
                    if (typeLabel != null) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(
                          color: typeColor!.withOpacity(0.13),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          typeLabel!,
                          style: const TextStyle(fontSize: 9, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 14),
                // ── Stats row ─────────────────────────────────────────────
                Row(
                  children: [
                    _statChip(Icons.data_usage_rounded, '$count readings',
                        const Color(0xFF1A8FD1)),
                    const SizedBox(width: 8),
                    _statChip(Icons.timer_rounded, durationLabel,
                        const Color(0xFF6C5CE7)),
                    const SizedBox(width: 8),
                    if (endStr != null)
                      _statChip(Icons.stop_circle_outlined, 'End $endLabel',
                          const Color(0xFF0D9E8A)),
                  ],
                ),
                // ── Param tags ────────────────────────────────────────────
                if (params.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6, runSpacing: 4,
                    children: params.map((p) => Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: _paramColor(p).withOpacity(0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(p,
                          style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: _paramColor(p))),
                    )).toList(),
                  ),
                ],
                // ── Actions row ───────────────────────────────────────────
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => SessionDetailScreen(
                              sessionId:  sessionId,
                              deviceName: deviceName,
                              startLabel: startLabel,
                              startTimeStr: startStr,
                              endTimeStr: endStr ?? '',
                              params:     params,
                              initialTabIndex: 0,
                              unassignedOnly: widget.unassignedOnly,
                            ),
                          ),
                        ),
                        icon: const Icon(Icons.play_circle_outline_rounded, size: 16),
                        label: const Text('Playback'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF1A8FD1),
                          side: BorderSide(
                              color: const Color(0xFF1A8FD1).withOpacity(0.4)),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10)),
                          padding: const EdgeInsets.symmetric(vertical: 8),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    OutlinedButton.icon(
                      onPressed: () => _deleteSession(sessionId),
                      icon: const Icon(Icons.delete_outline_rounded, size: 16),
                      label: const Text('Delete'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFD63031),
                        side: BorderSide(
                            color: const Color(0xFFD63031).withOpacity(0.4)),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                        padding:
                            const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _statChip(IconData icon, String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 4),
          Text(label,
              style: TextStyle(
                  fontSize: 11, color: color, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  Color _paramColor(String p) {
    switch (p.toUpperCase()) {
      case 'TEMP':    return const Color(0xFFE8A020);
      case 'HUM':     return const Color(0xFF1A8FD1);
      case 'HR':      return const Color(0xFFD63031);
      case 'SPO2':    return const Color(0xFF0D9E8A);
      case 'BPSYS':   return const Color(0xFF6C5CE7);
      case 'BPDIA':   return const Color(0xFFA29BFE);
      case 'GLUCOSE': return const Color(0xFF00B894);
      default:        return const Color(0xFF5E7A99);
    }
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// SessionDetailScreen — charts + list of readings for one session
// ─────────────────────────────────────────────────────────────────────────────

class SessionDetailScreen extends StatefulWidget {
  final String sessionId;
  final String deviceName;
  final String startLabel;
  final String startTimeStr;  // ISO format start time for time-window matching
  final String endTimeStr;
  final List<String> params;
  final bool unassignedOnly;
  final int initialTabIndex;

  const SessionDetailScreen({
    super.key,
    required this.sessionId,
    required this.deviceName,
    required this.startLabel,
    required this.startTimeStr,
    required this.endTimeStr,
    required this.params,
    this.initialTabIndex = 0,
    this.unassignedOnly = false,
  });

  @override
  State<SessionDetailScreen> createState() => _SessionDetailScreenState();
}

class _SessionDetailScreenState extends State<SessionDetailScreen>
    with SingleTickerProviderStateMixin {
  List<Map<String, dynamic>> _readings = [];
  bool _loading = true;
  String? _error;

  final AudioPlayer _audioPlayer = AudioPlayer();
  String? _playingId;
  bool _audioPlaying = false;
  Duration _audioPosition = Duration.zero;
  Duration _audioDuration = Duration.zero;
  Future<Map<String, dynamic>?>? _latestDeviceAudioFuture;
  final Map<String, Future<List<double>>> _samplesFutureByReadingId = {};

  late TabController _tabCtrl;
  String? _selectedParam;

  @override
  void initState() {
    super.initState();
    final initialIndex = widget.initialTabIndex.clamp(0, 2);
    // For sessions opened from AudioRecordingScreen submit, start on Chart tab.
    // For all other cases, use the passed initialTabIndex.
    _tabCtrl = TabController(
      length: 2,
      vsync: this,
      initialIndex: initialIndex.clamp(0, 1),
    );
    if (widget.params.isNotEmpty) {
      final nonAudio = widget.params.where((p) => p.toUpperCase() != 'AUDIO').toList();
      _selectedParam = nonAudio.isNotEmpty ? nonAudio.first : widget.params.first;
    }
    _audioPlayer.onPlayerStateChanged.listen((state) {
      if (!mounted) return;
      setState(() {
        _audioPlaying = state == PlayerState.playing;
        if (state == PlayerState.completed || state == PlayerState.stopped) {
          _playingId = null;
          _audioPlaying = false;
          _audioPosition = Duration.zero;
          _audioDuration = Duration.zero;
        }
      });
    });
    _audioPlayer.onPositionChanged.listen((position) {
      if (!mounted) return;
      setState(() => _audioPosition = position);
    });
    _audioPlayer.onDurationChanged.listen((duration) {
      if (!mounted) return;
      setState(() => _audioDuration = duration);
    });
    _fetchReadings();
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _audioPlayer.dispose();
    super.dispose();
  }

  Future<void> _toggleAudio(String readingId, String audioFilePath) async {
    final path = audioFilePath.trim();
    final url = path.startsWith('http://') || path.startsWith('https://')
        ? path
        : '$kApiBaseUrl$path';

    try {
      if (_playingId == readingId) {
        if (_audioPlaying) {
          await _audioPlayer.pause();
        } else {
          await _audioPlayer.resume();
        }
        return;
      }

      _playingId = readingId;
        _audioPosition = Duration.zero;
        _audioDuration = Duration.zero;
      // Prefer bytes playback for faster startup and fewer platform URL issues.
      final response = await http
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 4));
      if (response.statusCode == 200 && response.bodyBytes.isNotEmpty) {
        await _audioPlayer.play(BytesSource(response.bodyBytes));
      } else {
        await _audioPlayer.play(UrlSource(url));
      }
    } catch (_) {
      try {
        final response = await http
            .get(Uri.parse(url))
            .timeout(const Duration(seconds: 4));
        if (response.statusCode == 200 && response.bodyBytes.isNotEmpty) {
          await _audioPlayer.play(BytesSource(response.bodyBytes));
          return;
        }
      } catch (_) {}

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Unable to play this audio recording.'),
        backgroundColor: Color(0xFFD63031),
        behavior: SnackBarBehavior.floating,
      ));
    }
  }

  Future<void> _restartAudio(String readingId, String audioFilePath) async {
    // If this recording is not active yet, start it fresh.
    if (_playingId != readingId) {
      await _toggleAudio(readingId, audioFilePath);
      return;
    }

    try {
      await _audioPlayer.seek(Duration.zero);
      if (!_audioPlaying) {
        await _audioPlayer.resume();
      }
    } catch (_) {
      // Fallback to normal play path if seek/resume fails on this platform state.
      await _toggleAudio(readingId, audioFilePath);
    }
  }

  Future<void> _fetchReadings() async {
    setState(() { _loading = true; _error = null; });
    final result = await ApiService.getSessionReadings(widget.sessionId);
    if (!mounted) return;
    if (result.success) {
      final readings = result.data!;
      final types = readings.map((r) => r['reading_type'] as String? ?? '').toSet();
      final nonAudioTypes = types.where((t) => t.toUpperCase() != 'AUDIO').toList()..sort();
      setState(() {
        _readings = readings;
        _loading = false;
        _latestDeviceAudioFuture = _fetchLatestDeviceAudioReading();
        _samplesFutureByReadingId.clear();
        if (_selectedParam == null || !types.contains(_selectedParam)) {
          _selectedParam = nonAudioTypes.isNotEmpty ? nonAudioTypes.first
              : (types.isNotEmpty ? types.first : null);
        }
      });
    } else {
      setState(() { _error = result.error; _loading = false; });
    }
  }

  Future<List<double>> _samplesFutureFor(Map<String, dynamic> rec) {
    final recId = rec['id'] as String? ?? '';
    if (recId.isEmpty) {
      return _resolveLiveAnalysisSamples(rec);
    }
    return _samplesFutureByReadingId.putIfAbsent(
      recId,
      () => _resolveLiveAnalysisSamples(rec),
    );
  }

  Future<Map<String, dynamic>?> _fetchLatestDeviceAudioReading() async {
    final deviceId = _readings.isNotEmpty
        ? (_readings.first['device_id'] as String?)
        : null;
    if (deviceId == null || deviceId.isEmpty) return null;

    DateTime? sessionStartTime;
    DateTime? sessionEndTime;
    try {
      if (widget.startTimeStr.isNotEmpty) {
        sessionStartTime = DateTime.parse(widget.startTimeStr).toUtc();
      }
    } catch (_) {}
    try {
      if (widget.endTimeStr.isNotEmpty) {
        sessionEndTime = DateTime.parse(widget.endTimeStr).toUtc();
      }
    } catch (_) {}

    if (sessionStartTime == null) return null;
    final startTime = sessionStartTime;

    final startAfter = sessionStartTime.subtract(const Duration(minutes: 1));
    final endBefore = (sessionEndTime ?? sessionStartTime)
        .add(const Duration(minutes: 10));

    Future<Map<String, dynamic>?> pickClosest(List<Map<String, dynamic>> rows) async {
      final viable = rows.where((rec) => _resolveAudioPathFromReading(rec) != null).toList();
      if (viable.isEmpty) return null;

      Map<String, dynamic>? closestAfterEnd;
      int? bestAfterEndDeltaMs;
      Map<String, dynamic>? closestOverall;
      int? bestOverallDeltaMs;

      for (final rec in viable) {
        final tsStr = rec['timestamp'] as String?;
        if (tsStr == null) continue;
        try {
          final ts = DateTime.parse(tsStr).toUtc();
          final overallDelta = ts.difference(startTime).inMilliseconds.abs();
          if (bestOverallDeltaMs == null || overallDelta < bestOverallDeltaMs) {
            bestOverallDeltaMs = overallDelta;
            closestOverall = rec;
          }

          final endTime = sessionEndTime;
          if (endTime != null && ts.isAfter(endTime)) {
            final afterEndDelta = ts.difference(endTime).inMilliseconds;
            if (bestAfterEndDeltaMs == null || afterEndDelta < bestAfterEndDeltaMs) {
              bestAfterEndDeltaMs = afterEndDelta;
              closestAfterEnd = rec;
            }
          }
        } catch (_) {}
      }

      return closestAfterEnd ?? closestOverall ?? viable.first;
    }

    final bleResult = await ApiService.getReadings(
      deviceId: deviceId,
      readingType: 'AUDIO',
      connectionMode: 'BLE',
      audioOnly: true,
      startDate: startAfter.toIso8601String(),
      endDate: endBefore.toIso8601String(),
      limit: 50,
      skip: 0,
    );
    if (bleResult.success && bleResult.data != null && bleResult.data!.isNotEmpty) {
      final match = await pickClosest(bleResult.data!);
      if (match != null) return match;
    }

    final anyResult = await ApiService.getReadings(
      deviceId: deviceId,
      readingType: 'AUDIO',
      audioOnly: true,
      startDate: startAfter.toIso8601String(),
      endDate: endBefore.toIso8601String(),
      limit: 50,
      skip: 0,
    );
    if (anyResult.success && anyResult.data != null && anyResult.data!.isNotEmpty) {
      final match = await pickClosest(anyResult.data!);
      if (match != null) return match;
    }

    return null;
  }

  List<String> get _availableParams {
    final s = <String>{};
    for (final r in _readings) {
      final t = r['reading_type'] as String?;
      if (t != null) s.add(t);
    }
    return s.toList()..sort();
  }

  List<Map<String, dynamic>> get _paramReadings {
    if (_selectedParam == null) return _readings;
    return _readings.where((r) => r['reading_type'] == _selectedParam).toList();
  }

  bool get _isAudioOnlySession {
    if (_readings.isEmpty) return false;
    return _readings.every((r) {
      final type = (r['reading_type'] as String?)?.toUpperCase() ?? '';
      final hasAudioPath = (r['audio_file_path'] as String?)?.trim().isNotEmpty == true;
      return type == 'AUDIO' || hasAudioPath;
    });
  }

  Future<void> _exportSessionToPdf() async {
    _showSnack('Generating session report...', isError: false);
    try {
      // Build report content
      final buffer = StringBuffer();
      buffer.writeln('MEDICARE - SESSION REPORT');
      buffer.writeln('=' * 50);
      buffer.writeln('');
      buffer.writeln('SESSION INFORMATION');
      buffer.writeln('-' * 50);
      buffer.writeln('Session ID:   ${widget.sessionId}');
      buffer.writeln('Device:       ${widget.deviceName}');
      buffer.writeln('Start Time:   ${widget.startTimeStr}');
      buffer.writeln('End Time:     ${widget.endTimeStr}');
      buffer.writeln('Generated:    ${DateTime.now().toString().substring(0, 19)}');
      buffer.writeln('');

      buffer.writeln('RECORDED READINGS');
      buffer.writeln('-' * 50);
      if (_readings.isEmpty) {
        buffer.writeln('No readings available for this session.');
      } else {
        for (final r in _readings) {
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

      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final fileName = 'MediCare_Session_${widget.sessionId}_$timestamp.txt';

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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF0F6FC),
      appBar: AppBar(
        backgroundColor: const Color(0xFF1A8FD1),
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.deviceName,
                style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 16)),
            Text(widget.startLabel,
                style: const TextStyle(color: Colors.white70, fontSize: 11)),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.picture_as_pdf_rounded, color: Colors.white),
            tooltip: 'Export session',
            onPressed: _exportSessionToPdf,
          ),
        ],
        bottom: TabBar(
          controller: _tabCtrl,
          indicatorColor: Colors.white,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white60,
          tabs: const [
            Tab(icon: Icon(Icons.show_chart_rounded), text: 'Chart'),
            Tab(icon: Icon(Icons.list_rounded), text: 'Readings'),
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
              ? _buildError()
              : Column(
                  children: [
                    _buildParamSelector(),
                    Expanded(
                      child: TabBarView(
                        controller: _tabCtrl,
                        children: [_buildChart(), _buildList()],
                      ),
                    ),
                  ],
                ),
    );
  }

  Widget _buildError() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.cloud_off_rounded, size: 60, color: Color(0xFFD63031)),
          const SizedBox(height: 16),
          Text(_error!, textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFFD63031))),
          const SizedBox(height: 20),
          ElevatedButton.icon(
            onPressed: _fetchReadings,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Retry'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF1A8FD1),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildParamSelector() {
    final params = _availableParams;
    if (params.isEmpty) return const SizedBox.shrink();
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
      child: Row(
        children: params.map((p) {
          final selected = _selectedParam == p;
          final color = _paramColor(p);
          return GestureDetector(
            onTap: () => setState(() => _selectedParam = p),
            child: Container(
              margin: const EdgeInsets.only(right: 8),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              decoration: BoxDecoration(
                color: selected ? color : Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                    color: selected ? color : Colors.grey.withOpacity(0.3)),
              ),
              child: Text(p,
                  style: TextStyle(
                      fontSize: 12,
                      color: selected ? Colors.white : const Color(0xFF5E7A99),
                      fontWeight:
                          selected ? FontWeight.w600 : FontWeight.normal)),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildChart() {
    // If user selected AUDIO param (or session is audio-only), show waveform.
    // Otherwise show a numeric line chart for the selected ESP reading (TEMP/HUMIDITY/etc).
    final selectedIsAudio = (_selectedParam?.toUpperCase() == 'AUDIO') || _isAudioOnlySession;
    if (selectedIsAudio) {
      return _buildAudioChartView();
    }

    // ── Numeric chart path ──────────────────────────────────────────────
    final data = _paramReadings;
    if (data.isEmpty) {
      return Center(
        child: Text(
          _selectedParam == null
              ? 'No data in this session'
              : 'No data for $_selectedParam',
          style: const TextStyle(color: Color(0xFF5E7A99), fontSize: 15),
        ),
      );
    }

    final color = _paramColor(_selectedParam ?? '');
    final spots = <FlSpot>[];
    double minY = double.infinity;
    double maxY = double.negativeInfinity;
    final times = <String>[];

    for (int i = 0; i < data.length; i++) {
      final v = (data[i]['value'] as num?)?.toDouble();
      if (v == null) continue;
      spots.add(FlSpot(i.toDouble(), v));
      if (v < minY) minY = v;
      if (v > maxY) maxY = v;
      times.add(data[i]['timestamp'] as String? ?? '');
    }

    if (spots.isEmpty) {
      return const Center(
          child: Text('No numeric data',
              style: TextStyle(color: Color(0xFF5E7A99))));
    }

    final pad = ((maxY - minY) * 0.15).clamp(1.0, double.infinity);
    final values = spots.map((s) => s.y).toList();
    final avg = values.reduce((a, b) => a + b) / values.length;
    final unit = (data.first['unit'] as String?) ?? '';

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Column(
        children: [
          Row(
            children: [
              _miniStat('Min', minY.toStringAsFixed(1), color),
              const SizedBox(width: 8),
              _miniStat('Avg', avg.toStringAsFixed(1), color),
              const SizedBox(width: 8),
              _miniStat('Max', maxY.toStringAsFixed(1), color),
              const Spacer(),
              Text('${spots.length} pts · $unit',
                  style: TextStyle(color: Colors.grey[400], fontSize: 12)),
            ],
          ),
          const SizedBox(height: 14),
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
                      interval: (spots.length / 5).ceilToDouble().clamp(1, 9999),
                      getTitlesWidget: (v, _) {
                        final idx = v.toInt();
                        if (idx < 0 || idx >= times.length) return const Text('');
                        try {
                          final dt = DateTime.parse(times[idx]).toLocal();
                          return Text(
                            '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}',
                            style: const TextStyle(fontSize: 9, color: Color(0xFF5E7A99)),
                          );
                        } catch (_) {
                          return Text('${idx + 1}',
                              style: const TextStyle(fontSize: 9, color: Color(0xFF5E7A99)));
                        }
                      },
                    ),
                  ),
                  topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                ),
                borderData: FlBorderData(
                    show: true,
                    border: Border.all(color: Colors.grey.withOpacity(0.2), width: 1)),
                minY: minY - pad,
                maxY: maxY + pad,
                lineBarsData: [
                  LineChartBarData(
                    spots: spots,
                    isCurved: true,
                    color: color,
                    barWidth: 2.5,
                    dotData: FlDotData(
                      show: spots.length <= 40,
                      getDotPainter: (_, __, ___, ____) => FlDotCirclePainter(
                          radius: 3,
                          color: color,
                          strokeWidth: 1.5,
                          strokeColor: Colors.white),
                    ),
                    belowBarData: BarAreaData(show: true, color: color.withOpacity(0.1)),
                  ),
                ],
                lineTouchData: const LineTouchData(enabled: false),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _miniStat(String label, String value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        children: [
          Text(value,
              style: TextStyle(
                  fontSize: 14, fontWeight: FontWeight.bold, color: color)),
          Text(label,
              style: TextStyle(fontSize: 10, color: color.withOpacity(0.75))),
        ],
      ),
    );
  }

  String _formatDuration(Duration d) {
    final minutes = d.inMinutes.toString().padLeft(2, '0');
    final seconds = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  double _playbackProgressFor(String readingId) {
    if (_playingId != readingId) return 0.0;
    final totalMs = _audioDuration.inMilliseconds;
    if (totalMs <= 0) return 0.0;
    final progress = _audioPosition.inMilliseconds / totalMs;
    return progress.clamp(0.0, 1.0);
  }

  Widget _buildAudioWaveform(
    List<double> samples,
    Color color, {
    required String readingId,
    double height = 56,
  }) {
    final progress = _playbackProgressFor(readingId);
    return SizedBox(
      height: height,
      child: LayoutBuilder(
        builder: (_, constraints) {
            final markerLeft = (((constraints.maxWidth - 2) * progress)
                .clamp(0.0, max(0.0, constraints.maxWidth - 2)))
              .toDouble();
          return Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: List.generate(samples.length, (i) {
                  final v = samples[i].clamp(0.0, 1.0);
                  final barProgress = samples.length <= 1
                      ? progress
                      : i / (samples.length - 1);
                  final isPlayed = barProgress <= progress;
                  return Expanded(
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 1),
                      height: 8 + (v * (height - 10)),
                      decoration: BoxDecoration(
                        color: isPlayed ? color : color.withOpacity(0.28),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  );
                }),
              ),
              if (_playingId == readingId)
                Positioned(
                  left: markerLeft,
                  top: 6,
                  bottom: 6,
                  child: Container(
                    width: 2,
                    decoration: BoxDecoration(
                      color: color.withOpacity(0.9),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildSignalChart(List<double> samples, Color color) {
    if (samples.isEmpty) {
      return const Center(
        child: Text(
          'No graph data',
          style: TextStyle(color: Color(0xFF5E7A99), fontSize: 12),
        ),
      );
    }

    final spots = <FlSpot>[];
    double minY = double.infinity;
    double maxY = double.negativeInfinity;
    for (int i = 0; i < samples.length; i++) {
      final v = samples[i].clamp(0.0, 1.0);
      spots.add(FlSpot(i.toDouble(), v));
      if (v < minY) minY = v;
      if (v > maxY) maxY = v;
    }
    final pad = ((maxY - minY) * 0.15).clamp(0.05, double.infinity);

    return LineChart(
      LineChartData(
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          getDrawingHorizontalLine: (_) => FlLine(
            color: Colors.grey.withOpacity(0.14),
            strokeWidth: 1,
          ),
        ),
        titlesData: const FlTitlesData(
          leftTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
          topTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
          bottomTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
        ),
        borderData: FlBorderData(
          show: true,
          border: Border.all(color: Colors.grey.withOpacity(0.18), width: 1),
        ),
        minY: minY - pad,
        maxY: maxY + pad,
        lineBarsData: [
          LineChartBarData(
            spots: spots,
            isCurved: true,
            color: color,
            barWidth: 2.5,
            dotData: const FlDotData(show: false),
            belowBarData: BarAreaData(show: true, color: color.withOpacity(0.10)),
          ),
        ],
        lineTouchData: const LineTouchData(enabled: false),
      ),
    );
  }

  /// Shared audio waveform view used by BOTH Chart tab and Live Analysis tab.
  /// This is the single source of truth for audio display so both tabs
  /// always show the same data.
  Widget _buildAudioChartView() {
    final audioReadings = _readings.where((r) {
      final type = (r['reading_type'] as String?)?.toUpperCase() ?? '';
      return type == 'AUDIO';
    }).toList();

    final viableReadings = audioReadings.where((r) {
      final rawSignal = r['signal_points'];
      final hasSignal = rawSignal is List && rawSignal.isNotEmpty;
      final hasPath = _resolveAudioPathFromReading(r) != null;
      return hasSignal || hasPath;
    }).toList();

    if (viableReadings.isNotEmpty) {
      return _buildAudioWaveformCard(
        viableReadings.first,
        isAudioOnlySession: true,
      );
    }
    if (audioReadings.isNotEmpty) {
      return _buildAudioWaveformCard(
        audioReadings.first,
        isAudioOnlySession: true,
      );
    }

    return FutureBuilder<Map<String, dynamic>?>(
      future: _latestDeviceAudioFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: Color(0xFF1A8FD1),
            ),
          );
        }
        final fallback = snapshot.data;
        if (fallback == null) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.graphic_eq_rounded,
                    size: 56, color: Color(0xFFDDE4EB)),
                const SizedBox(height: 16),
                const Text(
                  'No audio waveform available\nfor this session.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      color: Color(0xFF5E7A99), fontSize: 15),
                ),
              ],
            ),
          );
        }
        return _buildAudioWaveformCard(
          fallback,
          isAudioOnlySession: true,
        );
      },
    );
  }

  Widget _buildAudioOnlyChart() {
    // For audio-only sessions in Chart tab, show waveform + playback buttons
    final audioReadings = _readings.where((r) {
      final type = (r['reading_type'] as String?)?.toUpperCase() ?? '';
      return type == 'AUDIO' || (r['audio_file_path'] as String?)?.isNotEmpty == true;
    }).toList();

    final viableReadings = audioReadings.where((r) {
      final rawSignal = r['signal_points'];
      final hasSignal = rawSignal is List && rawSignal.isNotEmpty;
      return hasSignal || _resolveAudioPathFromReading(r) != null;
    }).toList();

    if (audioReadings.isEmpty || viableReadings.isEmpty) {
      return FutureBuilder<Map<String, dynamic>?>(
        future: _latestDeviceAudioFuture,
        builder: (context, snapshot) {
          final fallback = snapshot.data;
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator(strokeWidth: 2));
          }
          if (fallback == null) {
            return const Center(
              child: Text(
                'No audio found for this session',
                style: TextStyle(color: Color(0xFF5E7A99), fontSize: 15),
              ),
            );
          }
          return _buildAudioWaveformCard(fallback, isAudioOnlySession: true);
        },
      );
    }

    final selected = viableReadings.first;
    return _buildAudioWaveformCard(selected, isAudioOnlySession: true);
  }

  Widget _buildAudioWaveformCard(
    Map<String, dynamic> selected, {
    bool isAudioOnlySession = false,
    String cardTitle = 'Waveform',
  }) {
    return FutureBuilder<List<double>>(
      future: _samplesFutureFor(selected),
      builder: (context, snapshot) {
        final recId = selected['id'] as String? ?? 'audio-chart';
        final audioPath = _resolveAudioPathFromReading(selected);
        final dur = (selected['value'] as num?)?.toDouble();
        final ts = selected['timestamp'] as String? ?? '';
        final color = _paramColor('AUDIO');

        String timeLabel = ts;
        try {
          final dt = DateTime.parse(ts).toLocal();
          timeLabel = '${dt.day.toString().padLeft(2, '0')}/'
              '${dt.month.toString().padLeft(2, '0')}/${dt.year} '
              '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
        } catch (_) {}

        final samples = snapshot.data ?? const <double>[];

        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: color.withOpacity(0.2)),
                boxShadow: [
                  BoxShadow(
                    color: color.withOpacity(0.06),
                    blurRadius: 8,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.graphic_eq_rounded, color: color, size: 16),
                      const SizedBox(width: 6),
                      Text(
                        cardTitle,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: color,
                        ),
                      ),
                      const Spacer(),
                      if (dur != null)
                        Text(
                          '${dur.toStringAsFixed(0)} sec',
                          style: TextStyle(fontSize: 12, color: Colors.grey[500]),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(timeLabel, style: TextStyle(fontSize: 11, color: Colors.grey[400])),
                  if (snapshot.connectionState == ConnectionState.waiting) ...[
                    const SizedBox(height: 12),
                    const Center(child: CircularProgressIndicator(strokeWidth: 2)),
                  ] else ...[
                    const SizedBox(height: 10),
                    _buildAudioWaveform(
                      samples,
                      color,
                      readingId: recId,
                      height: 56,
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 180,
                      child: _buildSignalChart(samples, color),
                    ),
                    if (_playingId == recId) ...[
                      const SizedBox(height: 6),
                      Text(
                        '${_formatDuration(_audioPosition)} / ${_formatDuration(_audioDuration)}',
                        style: TextStyle(fontSize: 11, color: Colors.grey[500]),
                      ),
                    ],
                  ],
                  if (audioPath != null && audioPath.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        ElevatedButton.icon(
                          onPressed: () => _toggleAudio(recId, audioPath),
                          icon: Icon(
                            _playingId == recId && _audioPlaying
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            size: 16,
                          ),
                          label: Text(
                            _playingId == recId && _audioPlaying ? 'Pause' : 'Playback',
                            style: const TextStyle(fontSize: 12),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: color,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton.icon(
                          onPressed: () => _restartAudio(recId, audioPath),
                          icon: const Icon(Icons.replay_rounded, size: 16),
                          label: const Text('Start Over', style: TextStyle(fontSize: 12)),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: color,
                            side: BorderSide(color: color.withOpacity(0.45)),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildLiveAnalysis() {
    return _buildAudioChartView();
  }

  Widget _buildFallbackDeviceAudio(Map<String, dynamic> selected) {
    return FutureBuilder<List<double>>(
      future: _samplesFutureFor(selected),
      builder: (context, snapshot) {
        final recId = selected['id'] as String? ?? 'latest-device-audio';
        final audioPath = _resolveAudioPathFromReading(selected);
        final dur = (selected['value'] as num?)?.toDouble();
        final ts = selected['timestamp'] as String? ?? '';
        final color = _paramColor('AUDIO');

        String timeLabel = ts;
        try {
          final dt = DateTime.parse(ts).toLocal();
          timeLabel = '${dt.day.toString().padLeft(2, '0')}/'
              '${dt.month.toString().padLeft(2, '0')}/${dt.year} '
              '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
        } catch (_) {}

        final samples = snapshot.data ?? const <double>[];

        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: color.withOpacity(0.2)),
                boxShadow: [
                  BoxShadow(
                    color: color.withOpacity(0.06),
                    blurRadius: 8,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.graphic_eq_rounded, color: color, size: 16),
                      const SizedBox(width: 6),
                      Text(
                        'Matched Audio',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: color,
                        ),
                      ),
                      const Spacer(),
                      if (dur != null)
                        Text(
                          '${dur.toStringAsFixed(0)} sec',
                          style: TextStyle(fontSize: 12, color: Colors.grey[500]),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'This session has no embedded audio; showing the matched recording from the same session time window.',
                    style: TextStyle(fontSize: 11, color: Colors.grey[500]),
                  ),
                  const SizedBox(height: 2),
                  Text(timeLabel, style: TextStyle(fontSize: 11, color: Colors.grey[400])),
                  if (snapshot.connectionState == ConnectionState.waiting) ...[
                    const SizedBox(height: 12),
                    const Center(child: CircularProgressIndicator(strokeWidth: 2)),
                  ] else ...[
                    const SizedBox(height: 10),
                    _buildAudioWaveform(
                      samples,
                      color,
                      readingId: recId,
                      height: 56,
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 180,
                      child: _buildSignalChart(samples, color),
                    ),
                  ],
                  if (audioPath != null && audioPath.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        ElevatedButton.icon(
                          onPressed: () => _toggleAudio(recId, audioPath),
                          icon: Icon(
                            _playingId == recId && _audioPlaying
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            size: 16,
                          ),
                          label: Text(
                            _playingId == recId && _audioPlaying ? 'Pause' : 'Playback',
                            style: const TextStyle(fontSize: 12),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: color,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton.icon(
                          onPressed: () => _restartAudio(recId, audioPath),
                          icon: const Icon(Icons.replay_rounded, size: 16),
                          label: const Text('Start Over', style: TextStyle(fontSize: 12)),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: color,
                            side: BorderSide(color: color.withOpacity(0.45)),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  String? _resolveAudioPathFromReading(Map<String, dynamic> rec) {
    final direct = (rec['audio_file_path'] as String?)?.trim();
    if (direct != null && direct.isNotEmpty) return direct;

    final raw = (rec['raw_value'] as String?)?.trim() ?? '';
    if (raw.isEmpty) return null;

    final filename = raw.split('/').last;
    if (filename.toLowerCase().endsWith('.wav')) {
      return '/uploads/audio/$filename';
    }

    // Legacy records may store only UUID-like name without extension.
    final uuidLike = RegExp(r'^[a-fA-F0-9-]{16,}$').hasMatch(filename);
    if (uuidLike) {
      return '/uploads/audio/$filename.wav';
    }

    // Numeric or arbitrary sensor strings are not audio filenames.
    return null;
  }

  Future<List<double>> _resolveLiveAnalysisSamples(Map<String, dynamic> rec) async {
    // First, try stored signal_points
    final rawSignal = rec['signal_points'];
    if (rawSignal is List && rawSignal.isNotEmpty) {
      return rawSignal.map((e) => (e as num).toDouble()).toList();
    }

    final audioPath = _resolveAudioPathFromReading(rec);
    if (audioPath != null && audioPath.isNotEmpty) {
      final waveform = await _fetchWaveformFromUrl(audioPath);
      if (waveform.isNotEmpty) return waveform;
    }

    return <double>[];
  }

  Future<List<double>> _fetchWaveformFromUrl(String audioPath) async {
    try {
      final path = audioPath.trim();
      final url = path.startsWith('http://') || path.startsWith('https://')
          ? path
          : '$kApiBaseUrl$path';
      final response = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 4));
      if (response.statusCode != 200 || response.bodyBytes.isEmpty) {
        return <double>[];
      }
      final waveform = _extractWaveformFromWavBytes(response.bodyBytes);
      return waveform;
    } catch (_) {
      return <double>[];
    }
  }

  List<double> _extractWaveformFromWavBytes(Uint8List wavBytes, {int numSamples = 40}) {
    List<double> decodeAsPcm(List<int> pcmBytes, int frameSize) {
      if (pcmBytes.isEmpty) return const <double>[];
      final samplesPerBucket = (pcmBytes.length / frameSize) ~/ numSamples;
      if (samplesPerBucket <= 0) return const <double>[];

      final result = <double>[];
      for (int bucket = 0; bucket < numSamples; bucket++) {
        final start = bucket * samplesPerBucket * frameSize;
        final end = ((bucket + 1) * samplesPerBucket * frameSize).clamp(0, pcmBytes.length);
        if (start >= pcmBytes.length) break;

        double sumSq = 0.0;
        int sampleCount = 0;
        for (int i = start; i + 1 < end; i += 2) {
          int sample = (pcmBytes[i] & 0xFF) | ((pcmBytes[i + 1] & 0xFF) << 8);
          if (sample >= 0x8000) sample -= 0x10000;
          sumSq += sample * sample;
          sampleCount++;
        }

        if (sampleCount > 0) {
          final rms = sqrt(sumSq / sampleCount);
          result.add((rms / 32768.0).clamp(0.0, 1.0));
        }
      }
      return result;
    }

    List<double> decodeGenericBytes(List<int> bytes) {
      if (bytes.isEmpty) return const <double>[];
      final bucketSize = (bytes.length / numSamples).ceil();
      final result = <double>[];
      for (int bucket = 0; bucket < numSamples; bucket++) {
        final start = bucket * bucketSize;
        final end = min(start + bucketSize, bytes.length);
        if (start >= bytes.length) break;
        double sum = 0.0;
        int count = 0;
        for (int i = start; i < end; i++) {
          sum += (bytes[i] - 128).abs().toDouble();
          count++;
        }
        result.add(count > 0 ? (sum / (count * 128.0)).clamp(0.0, 1.0) : 0.0);
      }
      return result;
    }

    // Check for valid WAV header
    if (wavBytes.length > 44) {
      final riff = String.fromCharCodes(wavBytes.sublist(0, 4));
      final wave = String.fromCharCodes(wavBytes.sublist(8, 12));
      if (riff == 'RIFF' && wave == 'WAVE') {
        final pcmBytes = wavBytes.sublist(44);
        final parsed = decodeAsPcm(pcmBytes, 2);
        if (parsed.isNotEmpty) return parsed;
      }
    }

    final fallback = decodeGenericBytes(wavBytes);
    if (fallback.isNotEmpty) return fallback;

    return List.filled(numSamples, 0.0);
  }

  Widget _buildList() {
    if (_isAudioOnlySession) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.graphic_eq_rounded, size: 54, color: Color(0xFF1A8FD1)),
              const SizedBox(height: 12),
              const Text(
                'Audio session — use the Chart tab to view waveform and play back the recording.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Color(0xFF0D3B66),
                  fontWeight: FontWeight.w600,
                  fontSize: 15,
                ),
              ),
              const SizedBox(height: 20),
              OutlinedButton.icon(
                onPressed: () => _tabCtrl.animateTo(0),
                icon: const Icon(Icons.show_chart_rounded, size: 18),
                label: const Text('Go to Chart'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF1A8FD1),
                  side: const BorderSide(color: Color(0xFF1A8FD1)),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final data = _paramReadings;
    if (data.isEmpty) {
      return const Center(
          child: Text('No readings found',
              style: TextStyle(color: Color(0xFF5E7A99), fontSize: 15)));
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
      itemCount: data.length,
      itemBuilder: (_, i) => _buildReadingTile(data[i], i),
    );
  }

  Widget _buildReadingTile(Map<String, dynamic> r, int index) {
    final type  = (r['reading_type'] as String?) ?? 'RAW';
    final value = r['value'];
    final unit  = (r['unit'] as String?)      ?? '';
    final raw   = (r['raw_value'] as String?) ?? '';
    final ts    = (r['timestamp'] as String?) ?? '';

    final color = _paramColor(type);

    String timeStr = ts;
    try {
      final dt = DateTime.parse(ts).toLocal();
      timeStr =
          '${dt.hour.toString().padLeft(2,'0')}:'
          '${dt.minute.toString().padLeft(2,'0')}:'
          '${dt.second.toString().padLeft(2,'0')}';
    } catch (_) {}

    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withOpacity(0.15)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34, height: 34,
                decoration: BoxDecoration(
                  color: color.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Center(
                  child: Text('${index + 1}',
                      style: TextStyle(
                          fontSize: 12, fontWeight: FontWeight.bold, color: color)),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(raw,
                        style: TextStyle(
                            fontSize: 11,
                            color: Colors.grey[500],
                            fontFamily: 'monospace'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
              if (value != null) ...[
                Text(
                  '${(value as num).toStringAsFixed(1)} $unit',
                  style: TextStyle(
                      fontSize: 15, fontWeight: FontWeight.bold, color: color),
                ),
                const SizedBox(width: 12),
              ],
              Text(timeStr,
                  style: TextStyle(fontSize: 11, color: Colors.grey[400])),
            ],
          ),
        ],
      ),
    );
  }

  Color _paramColor(String p) {
    switch (p.toUpperCase()) {
      case 'TEMP':    return const Color(0xFFE8A020);
      case 'HUM':     return const Color(0xFF1A8FD1);
      case 'HR':      return const Color(0xFFD63031);
      case 'SPO2':    return const Color(0xFF0D9E8A);
      case 'BPSYS':   return const Color(0xFF6C5CE7);
      case 'BPDIA':   return const Color(0xFFA29BFE);
      case 'GLUCOSE': return const Color(0xFF00B894);
      default:        return const Color(0xFF5E7A99);
    }
  }
}