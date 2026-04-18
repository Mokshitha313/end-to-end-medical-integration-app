import 'package:flutter/material.dart';
import '../models/patient_model.dart';
import '../models/session_model.dart';
import '../services/api_service.dart';
import '../services/device_connection_service.dart';
import 'add_edit_patient_screen.dart';
import 'audio_recording_screen.dart';
import 'live_data_screen.dart';
import 'patient_history_screen.dart';
import 'required_device_connection_screen.dart';

class PatientDetailScreen extends StatefulWidget {
  final PatientModel patient;
  const PatientDetailScreen({super.key, required this.patient});

  @override
  State<PatientDetailScreen> createState() => _PatientDetailScreenState();
}

class _PatientDetailScreenState extends State<PatientDetailScreen> {
  List<SessionModel> _sessions = [];
  bool _loadingSessions = true;
  int _readingCount = 0;

  @override
  void initState() {
    super.initState();
    _loadSessions();
    _loadReadingCount();
  }

  Future<void> _loadSessions() async {
    final result = await ApiService.getSessions(patientId: widget.patient.id);
    if (!mounted) return;
    if (result.success) {
      setState(() {
        _sessions = (result.data as List)
            .map((j) => SessionModel.fromJson(j as Map<String, dynamic>))
            .toList();
        _loadingSessions = false;
      });
    } else {
      setState(() => _loadingSessions = false);
    }
  }

  Future<void> _loadReadingCount() async {
    final count = await ApiService.getPatientReadingCount(widget.patient.id);
    if (mounted) setState(() => _readingCount = count);
  }

  Future<void> _deletePatient() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Delete Patient?'),
        content: Text('This will permanently delete ${widget.patient.name} and all their data.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete', style: TextStyle(color: Color(0xFFD63031))),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    final result = await ApiService.deletePatient(widget.patient.id);
    if (!mounted) return;
    if (result.success) {
      Navigator.pop(context, true);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(result.error ?? 'Delete failed'),
        backgroundColor: const Color(0xFFD63031),
      ));
    }
  }

  Future<void> _openRecordingFromFab() async {
    final deviceService = DeviceConnectionService.instance;
    final connectedDevice = deviceService.connectedDevice;

    if (deviceService.isConnected && connectedDevice != null) {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => LiveDataScreen(
            device: connectedDevice,
            patient: widget.patient,
          ),
        ),
      );
      if (mounted) {
        _loadSessions();
        _loadReadingCount();
      }
      return;
    }

    if (!mounted) return;
    final shouldConnect = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Device Not Connected'),
        content: const Text('Connect a device first to start recording for this patient.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Connect Device'),
          ),
        ],
      ),
    );

    if (shouldConnect == true && mounted) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => const RequiredDeviceConnectionScreen(),
        ),
      );
    }
  }

  Future<void> _showRecordingOptions() async {
    final deviceService = DeviceConnectionService.instance;

    await showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 36, height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey[300],
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Start Recording',
                style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF0D3B66)),
              ),
              const SizedBox(height: 4),
              Text(
                'for ${widget.patient.name}',
                style: const TextStyle(
                    fontSize: 13, color: Color(0xFF5E7A99)),
              ),
              const SizedBox(height: 20),
              // Sensor recording (numeric/DHT11)
              OutlinedButton.icon(
                onPressed: () async {
                  Navigator.pop(ctx);
                  await _openRecordingFromFab();
                },
                icon: const Icon(Icons.show_chart_rounded, size: 20),
                label: const Align(
                  alignment: Alignment.centerLeft,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Sensor Recording',
                          style: TextStyle(fontWeight: FontWeight.w600)),
                      Text('Temperature, HR, SpO2 etc.',
                          style: TextStyle(fontSize: 11,
                              color: Color(0xFF5E7A99))),
                    ],
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF1A8FD1),
                  side: BorderSide(
                      color: const Color(0xFF1A8FD1).withOpacity(0.4)),
                  padding: const EdgeInsets.symmetric(
                      horizontal: 16, vertical: 12),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
              ),
              const SizedBox(height: 10),
              // Audio recording (WAV waveform)
              OutlinedButton.icon(
                onPressed: () async {
                  Navigator.pop(ctx);
                  await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => AudioRecordingScreen(
                        device: deviceService.connectedDevice,
                        patient: widget.patient,
                      ),
                    ),
                  );
                  if (mounted) {
                    _loadSessions();
                    _loadReadingCount();
                  }
                },
                icon: const Icon(Icons.graphic_eq_rounded, size: 20),
                label: const Align(
                  alignment: Alignment.centerLeft,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Audio Recording',
                          style: TextStyle(fontWeight: FontWeight.w600)),
                      Text('Capture WAV audio from sensor or mic',
                          style: TextStyle(fontSize: 11,
                              color: Color(0xFF5E7A99))),
                    ],
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF5E7A99),
                  side: BorderSide(
                      color: const Color(0xFF5E7A99).withOpacity(0.4)),
                  padding: const EdgeInsets.symmetric(
                      horizontal: 16, vertical: 12),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.patient;
    return Scaffold(
      backgroundColor: const Color(0xFFF0F6FC),
      floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
      floatingActionButton: Padding(
        padding: const EdgeInsets.only(right: 8, bottom: 8),
        child: FloatingActionButton(
          onPressed: _showRecordingOptions,
          backgroundColor: const Color(0xFFD63031),
          foregroundColor: Colors.white,
          tooltip: 'Start Recording',
          child: const Icon(Icons.fiber_manual_record_rounded),
        ),
      ),
      appBar: AppBar(
        backgroundColor: const Color(0xFF1A8FD1),
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(p.name, style: const TextStyle(
            color: Colors.white, fontWeight: FontWeight.bold, fontSize: 17)),
        actions: [
          IconButton(
            icon: const Icon(Icons.edit_rounded, color: Colors.white),
            onPressed: () async {
              final updated = await Navigator.push<bool>(context,
                  MaterialPageRoute(builder: (_) => AddEditPatientScreen(patient: p)));
              if (updated == true && mounted) Navigator.pop(context, true);
            },
          ),
          IconButton(
            icon: const Icon(Icons.delete_rounded, color: Colors.white),
            onPressed: _deletePatient,
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(children: [
          _buildProfileCard(p),
          const SizedBox(height: 14),
          _buildStatsRow(),
          const SizedBox(height: 14),
          _buildInfoCard(p),
          const SizedBox(height: 14),
          _buildMedicalCard(p),
          const SizedBox(height: 14),
          _buildSessionsCard(),
          const SizedBox(height: 14),
          _buildActionButtons(),
          const SizedBox(height: 30),
        ]),
      ),
    );
  }

  Widget _buildProfileCard(PatientModel p) {
    final colors = [
      const Color(0xFF1A8FD1), const Color(0xFF0D9E8A),
      const Color(0xFF6C5CE7), const Color(0xFFE8A020),
    ];
    final color = colors[p.name.codeUnitAt(0) % colors.length];

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [color, color.withOpacity(0.75)],
            begin: Alignment.topLeft, end: Alignment.bottomRight),
        borderRadius: BorderRadius.circular(16),
        boxShadow: [BoxShadow(color: color.withOpacity(0.35), blurRadius: 16, offset: const Offset(0, 6))],
      ),
      child: Row(children: [
        CircleAvatar(
          radius: 34,
          backgroundColor: Colors.white.withOpacity(0.25),
          child: Text(p.initials, style: const TextStyle(
              color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold)),
        ),
        const SizedBox(width: 16),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(p.name, style: const TextStyle(
              color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text('${p.age} years  •  ${p.gender}',
              style: TextStyle(color: Colors.white.withOpacity(0.8), fontSize: 13)),
          if (p.bloodGroup != null) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.2),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text('Blood: ${p.bloodGroup}',
                  style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
            ),
          ],
        ])),
      ]),
    );
  }

  Widget _buildStatsRow() {
    return Row(children: [
      _statCard('Total Readings', '$_readingCount', Icons.analytics_rounded, const Color(0xFF1A8FD1)),
      const SizedBox(width: 10),
      _statCard('Sessions', '${_sessions.length}', Icons.timer_rounded, const Color(0xFF0D9E8A)),
      const SizedBox(width: 10),
      _statCard('Active', '${_sessions.where((s) => s.isActive).length}', Icons.play_circle_rounded, const Color(0xFFE8A020)),
    ]);
  }

  Widget _statCard(String label, String value, IconData icon, Color color) {
    return Expanded(child: Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [BoxShadow(color: color.withOpacity(0.08), blurRadius: 6, offset: const Offset(0, 2))],
      ),
      child: Column(children: [
        Icon(icon, color: color, size: 22),
        const SizedBox(height: 4),
        Text(value, style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: color)),
        Text(label, style: const TextStyle(fontSize: 10, color: Color(0xFF5E7A99)), textAlign: TextAlign.center),
      ]),
    ));
  }

  Widget _buildInfoCard(PatientModel p) {
    return _card('Contact Information', [
      if (p.phone != null) _infoRow(Icons.phone_rounded, 'Phone', p.phone!),
      if (p.email != null) _infoRow(Icons.email_rounded, 'Email', p.email!),
      if (p.address != null) _infoRow(Icons.location_on_rounded, 'Address', p.address!),
      if (p.emergencyContact != null)
        _infoRow(Icons.emergency_rounded, 'Emergency Contact', p.emergencyContact!, color: const Color(0xFFD63031)),
      if (p.phone == null && p.email == null && p.address == null)
        const Text('No contact details added', style: TextStyle(color: Color(0xFF5E7A99), fontSize: 13)),
    ]);
  }

  Widget _buildMedicalCard(PatientModel p) {
    return _card('Medical Information', [
      if (p.medicalHistory != null) _infoRow(Icons.medical_information_rounded, 'Medical History', p.medicalHistory!),
      if (p.allergies != null) _infoRow(Icons.warning_amber_rounded, 'Allergies', p.allergies!, color: const Color(0xFFE8A020)),
      if (p.medicalHistory == null && p.allergies == null)
        const Text('No medical information added', style: TextStyle(color: Color(0xFF5E7A99), fontSize: 13)),
    ]);
  }

  Widget _buildSessionsCard() {
    return _card('Recent Sessions', [
      if (_loadingSessions)
        const Center(child: CircularProgressIndicator())
      else if (_sessions.isEmpty)
        const Text('No sessions yet', style: TextStyle(color: Color(0xFF5E7A99), fontSize: 13))
      else
        ..._sessions.take(3).map(_sessionTile),
    ]);
  }

  Widget _sessionTile(SessionModel s) {
    final isCompleted = true;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isCompleted ? const Color(0xFF0D9E8A).withOpacity(0.06) : const Color(0xFFF0F6FC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isCompleted ? const Color(0xFF0D9E8A).withOpacity(0.3) : Colors.grey.withOpacity(0.15)),
      ),
      child: Row(children: [
        Container(
          width: 8, height: 8,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: isCompleted ? const Color(0xFF0D9E8A) : Colors.grey[400],
          ),
        ),
        const SizedBox(width: 10),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(s.sessionName ?? 'Session', style: const TextStyle(
              fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF0D3B66))),
          Text('${s.readingCount} readings  •  ${s.durationString}',
              style: TextStyle(fontSize: 11, color: Colors.grey[500])),
        ])),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: (isCompleted ? const Color(0xFF0D9E8A) : Colors.grey).withOpacity(0.12),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(isCompleted ? 'COMPLETED' : 'ENDED',
              style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold,
                  color: isCompleted ? const Color(0xFF0D9E8A) : Colors.grey[500])),
        ),
      ]),
    );
  }

  Widget _buildActionButtons() {
    return Column(children: [
      ElevatedButton.icon(
        onPressed: () => Navigator.push(context, MaterialPageRoute(
            builder: (_) => PatientHistoryScreen(patient: widget.patient))),
        icon: const Icon(Icons.show_chart_rounded),
        label: const Text('VIEW FULL HISTORY & CHARTS', style: TextStyle(fontWeight: FontWeight.bold)),
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xFF1A8FD1), foregroundColor: Colors.white,
          minimumSize: const Size(double.infinity, 50),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
    ]);
  }

  Widget _card(String title, List<Widget> children) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        boxShadow: [BoxShadow(
            color: const Color(0xFF1A8FD1).withOpacity(0.06),
            blurRadius: 8, offset: const Offset(0, 2))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(width: 4, height: 16,
              decoration: BoxDecoration(color: const Color(0xFF1A8FD1),
                  borderRadius: BorderRadius.circular(2))),
          const SizedBox(width: 8),
          Text(title, style: const TextStyle(
              fontSize: 13, fontWeight: FontWeight.bold,
              color: Color(0xFF0D3B66), letterSpacing: 1.2)),
        ]),
        const SizedBox(height: 12),
        ...children,
      ]),
    );
  }

  Widget _infoRow(IconData icon, String label, String value, {Color? color}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, size: 16, color: color ?? const Color(0xFF1A8FD1)),
        const SizedBox(width: 10),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: const TextStyle(fontSize: 11, color: Color(0xFF5E7A99))),
          Text(value, style: const TextStyle(fontSize: 13, color: Color(0xFF0D3B66))),
        ])),
      ]),
    );
  }
}