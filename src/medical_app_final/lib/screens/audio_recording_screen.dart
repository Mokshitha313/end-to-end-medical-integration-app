import 'dart:io';

import 'package:flutter/material.dart';

import '../models/bluetooth_device.dart';
import '../models/patient_model.dart';
import '../services/api_service.dart';
import '../services/audio_recording_service.dart';
import '../services/device_connection_service.dart';

class AudioRecordingScreen extends StatefulWidget {
  final BluetoothDeviceModel? device;
  final PatientModel? patient;

  const AudioRecordingScreen({super.key, this.device, this.patient});

  @override
  State<AudioRecordingScreen> createState() => _AudioRecordingScreenState();
}

class _AudioRecordingScreenState extends State<AudioRecordingScreen> {
  final AudioRecordingService _service = AudioRecordingService.instance;
  final List<int> _durationOptions = const [15, 30, 60];

  int _selectedSeconds = 15;
  bool _loadingPermission = false;
  bool _submitting = false;

  BluetoothDeviceModel? get _device =>
      widget.device ?? DeviceConnectionService.instance.connectedDevice;

  @override
  void initState() {
    super.initState();
    _selectedSeconds = 15;
  }

  Future<void> _startRecording() async {
    if (_service.isRecording) return;
    setState(() => _loadingPermission = true);
    try {
      final draftLabel = widget.patient?.name ?? _device?.name ?? 'audio';
      await _service.startRecording(
        autoStopDuration: Duration(seconds: _selectedSeconds),
        draftLabel: draftLabel,
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(e.toString()),
        backgroundColor: const Color(0xFFD63031),
        behavior: SnackBarBehavior.floating,
      ));
    } finally {
      if (mounted) {
        setState(() => _loadingPermission = false);
      }
    }
  }

  Future<void> _stopRecording() async {
    await _service.stopRecording();
  }

  Future<void> _discard() async {
    await _service.discardDraft();
  }

  Future<void> _playback() async {
    await _service.togglePlayback();
  }

  Future<void> _submit() async {
    final device = _device;
    final draftPath = _service.draftPath;
    if (device == null || draftPath == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Connect a device and record audio before submitting.'),
        backgroundColor: Color(0xFFD63031),
        behavior: SnackBarBehavior.floating,
      ));
      return;
    }

    final file = File(draftPath);
    if (!await file.exists()) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Recorded audio file is missing.'),
        backgroundColor: Color(0xFFD63031),
        behavior: SnackBarBehavior.floating,
      ));
      return;
    }

    setState(() => _submitting = true);
    _service.setSubmitting(true);
    try {
      final bytes = await file.readAsBytes();
      final result = await ApiService.submitAudioRecording(
        deviceId: device.id,
        audioBytes: bytes,
        fileName: file.path.split(Platform.pathSeparator).last,
        patientId: widget.patient?.id,
        duration: _service.elapsed,
      );

      if (!mounted) return;
      if (result.success) {
        await _service.discardDraft();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Audio recording submitted successfully.'),
          backgroundColor: Color(0xFF0D9E8A),
          behavior: SnackBarBehavior.floating,
        ));
        Navigator.pop(context, true);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(result.error ?? 'Failed to submit audio recording'),
          backgroundColor: const Color(0xFFD63031),
          behavior: SnackBarBehavior.floating,
        ));
      }
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
      _service.setSubmitting(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final device = _device;

    return AnimatedBuilder(
      animation: _service,
      builder: (context, _) {
        final hasDraft = _service.hasDraft;
        final isRecording = _service.isRecording;
        final isPlaying = _service.isPlaying;

        return Scaffold(
          backgroundColor: const Color(0xFFF0F6FC),
          appBar: AppBar(
            backgroundColor: const Color(0xFF1A8FD1),
            elevation: 0,
            title: const Row(
              children: [
                Icon(Icons.graphic_eq_rounded, color: Colors.white, size: 22),
                SizedBox(width: 10),
                Text(
                  'Audio Recording',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 18,
                  ),
                ),
              ],
            ),
          ),
          body: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _infoCard(device),
                  const SizedBox(height: 16),
                  _controlCard(isRecording: isRecording, hasDraft: hasDraft, isPlaying: isPlaying),
                  const SizedBox(height: 16),
                  _waveformCard(isRecording: isRecording, hasDraft: hasDraft),
                  const SizedBox(height: 16),
                  if (hasDraft) _draftCard(),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _infoCard(BluetoothDeviceModel? device) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF1A8FD1).withOpacity(0.08),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Audio Capture Session',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: Color(0xFF0D3B66),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            widget.patient != null
                ? 'Patient: ${widget.patient!.name}'
                : 'Patient: Unassigned',
            style: const TextStyle(color: Color(0xFF5E7A99)),
          ),
          const SizedBox(height: 4),
          Text(
            device != null ? 'Device: ${device.name}' : 'Device: Not connected',
            style: const TextStyle(color: Color(0xFF5E7A99)),
          ),
          const SizedBox(height: 4),
          Text(
            _service.statusMessage,
            style: const TextStyle(
              color: Color(0xFF0D9E8A),
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _controlCard({
    required bool isRecording,
    required bool hasDraft,
    required bool isPlaying,
  }) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF1A8FD1).withOpacity(0.08),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.timer_rounded, color: Color(0xFF1A8FD1)),
              const SizedBox(width: 10),
              const Text(
                'Auto stop',
                style: TextStyle(
                  color: Color(0xFF0D3B66),
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              DropdownButton<int>(
                value: _selectedSeconds,
                underline: const SizedBox.shrink(),
                items: _durationOptions
                    .map((seconds) => DropdownMenuItem<int>(
                          value: seconds,
                          child: Text('$seconds s'),
                        ))
                    .toList(),
                onChanged: isRecording
                    ? null
                    : (value) {
                        if (value == null) return;
                        setState(() => _selectedSeconds = value);
                      },
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (!_loadingPermission && !isRecording && !hasDraft)
            ElevatedButton.icon(
              onPressed: _device == null ? null : _startRecording,
              icon: const Icon(Icons.fiber_manual_record_rounded),
              label: const Text(
                'START',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFD63031),
                foregroundColor: Colors.white,
                minimumSize: const Size(double.infinity, 50),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            )
          else if (isRecording)
            ElevatedButton.icon(
              onPressed: _stopRecording,
              icon: const Icon(Icons.stop_rounded),
              label: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Text(
                    'STOP',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    _service.elapsedLabel,
                    style: const TextStyle(fontFeatures: [], fontFamily: 'monospace'),
                  ),
                ],
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0D3B66),
                foregroundColor: Colors.white,
                minimumSize: const Size(double.infinity, 50),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            )
          else
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _discard,
                    icon: const Icon(Icons.delete_outline_rounded),
                    label: const Text('DISCARD'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFD63031),
                      side: const BorderSide(color: Color(0xFFD63031)),
                      minimumSize: const Size(double.infinity, 48),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _playback,
                    icon: Icon(isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded),
                    label: Text(isPlaying ? 'PAUSE' : 'PLAYBACK'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF1A8FD1),
                      side: const BorderSide(color: Color(0xFF1A8FD1)),
                      minimumSize: const Size(double.infinity, 48),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: _submitting ? null : _submit,
                    icon: _submitting
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.cloud_upload_rounded),
                    label: const Text('SUBMIT'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0D9E8A),
                      foregroundColor: Colors.white,
                      minimumSize: const Size(double.infinity, 48),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ),
              ],
            ),
          if (_loadingPermission)
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: Center(
                child: CircularProgressIndicator(strokeWidth: 2.2),
              ),
            ),
        ],
      ),
    );
  }

  Widget _waveformCard({required bool isRecording, required bool hasDraft}) {
    final samples = _service.waveformSamples;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF1A8FD1).withOpacity(0.08),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.graphic_eq_rounded, color: Color(0xFF1A8FD1)),
              const SizedBox(width: 10),
              Text(
                isRecording ? 'Live waveform' : hasDraft ? 'Recorded waveform' : 'Waveform preview',
                style: const TextStyle(
                  color: Color(0xFF0D3B66),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 110,
            child: samples.isEmpty
                ? Center(
                    child: Text(
                      isRecording ? 'Listening for audio levels...' : 'Start recording to see waveform',
                      style: const TextStyle(color: Color(0xFF5E7A99)),
                    ),
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: samples.map((sample) {
                      final height = 18 + (sample * 82);
                      return AnimatedContainer(
                        duration: const Duration(milliseconds: 120),
                        margin: const EdgeInsets.symmetric(horizontal: 2),
                        width: 7,
                        height: height,
                        decoration: BoxDecoration(
                          color: sample > 0.7
                              ? const Color(0xFFD63031)
                              : sample > 0.35
                                  ? const Color(0xFFE8A020)
                                  : const Color(0xFF1A8FD1),
                          borderRadius: BorderRadius.circular(999),
                        ),
                      );
                    }).toList(),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _draftCard() {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF1A8FD1).withOpacity(0.08),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Draft stored locally',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: Color(0xFF0D3B66),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _service.draftPath ?? 'No local draft file',
            style: const TextStyle(color: Color(0xFF5E7A99), fontSize: 12),
          ),
          const SizedBox(height: 4),
          Text(
            'Duration: ${_service.elapsedLabel}  •  Playback: ${_service.playbackLabel}',
            style: const TextStyle(color: Color(0xFF5E7A99), fontSize: 12),
          ),
        ],
      ),
    );
  }
}