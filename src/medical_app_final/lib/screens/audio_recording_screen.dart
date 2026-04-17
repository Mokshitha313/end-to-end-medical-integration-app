import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../models/bluetooth_device.dart';
import '../models/patient_model.dart';
import '../models/wifi_device_model.dart';
import '../services/api_service.dart';
import '../services/audio_recording_service.dart';
import '../services/device_connection_service.dart';
import 'history_screen.dart';
import 'patient_history_screen.dart';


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

  // ── BLE audio source ──────────────────────────────────────────────────────
  /// When true the app will try to record from the BLE sensor instead of the
  /// phone microphone.  Flipped by the source toggle in the control card.
  bool _useBleSource = false;

  /// True once we have confirmed the sensor's audio characteristic exists
  /// on the connected device.  Null = not yet checked, false = not found.
  bool? _bleCharFound;

  /// Control characteristic for sending start/stop commands to BLE sensor
  BluetoothCharacteristic? _commandChar;

  /// True when audio streaming is active on the BLE sensor
  bool _isStreaming = false;

  BluetoothDeviceModel? get _device =>
      widget.device ?? DeviceConnectionService.instance.connectedDevice;

  WifiDeviceModel? get _wifiDevice =>
      DeviceConnectionService.instance.connectedWifiDevice;

  String get _effectiveDeviceId =>
      _device?.id ?? _wifiDevice?.id ?? 'phone';

  String get _effectiveDeviceName =>
      _device?.name ?? _wifiDevice?.name ?? 'Phone Mic';

  @override
  void initState() {
    super.initState();
    _selectedSeconds = 15;
  }

  // ─── Start recording ──────────────────────────────────────────────────────

  Future<void> _startRecording() async {
    if (_service.isRecording) return;
    setState(() => _loadingPermission = true);
    try {
      final draftLabel =
          widget.patient?.name ?? _device?.name ?? 'audio';

      if (_useBleSource) {
        await _startBleRecording(draftLabel);
      } else {
        await _service.startRecording(
          autoStopDuration: Duration(seconds: _selectedSeconds),
          draftLabel: draftLabel,
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(e.toString()),
        backgroundColor: const Color(0xFFD63031),
        behavior: SnackBarBehavior.floating,
      ));
    } finally {
      if (mounted) setState(() => _loadingPermission = false);
    }
  }

  /// Discovers the audio sensor characteristic and starts BLE recording.
  Future<void> _startBleRecording(String draftLabel) async {
    final device = _device;
    if (device == null) {
      throw Exception('No BLE device connected.');
    }

    // Use already-discovered services if available, otherwise discover now
    List<BluetoothService> services = device.bleDevice.servicesList;
    if (services.isEmpty) {
      services = await device.bleDevice.discoverServices();
    }

    final char =
        AudioRecordingService.findAudioSensorCharacteristic(services);

    if (!mounted) return;

    if (char == null) {
      setState(() => _bleCharFound = false);
      final discovered = _describeBleServices(services);
      throw Exception('Audio sensor characteristic not found on this device.\n'
          'Make sure the UUIDs in AudioRecordingService match your sensor firmware '
          '(kBleAudioServiceUuid / kBleAudioNotifyCharUuid).\n\n'
          'Discovered BLE services:\n$discovered');
    }

    final writeChar = AudioRecordingService.findAudioControlCharacteristic(services);
    if (writeChar != null) {
      setState(() => _commandChar = writeChar);
      // Send start command to sensor
      try {
        await writeChar.write(
          utf8.encode('start'),
          withoutResponse: false,
        );
        setState(() => _isStreaming = true);
      } catch (_) {
        // If the sensor does not accept the command, continue anyway
        setState(() => _isStreaming = false);
      }
    }

    setState(() => _bleCharFound = true);
    await _service.startBleAudioRecording(
      notifyCharacteristic: char,
      controlCharacteristic: writeChar,
      autoStopDuration: Duration(seconds: _selectedSeconds),
      draftLabel: draftLabel,
    );
  }

  // ─── Other controls (unchanged) ───────────────────────────────────────────

  String _describeBleServices(List<BluetoothService> services) {
    final buffer = StringBuffer();
    for (final svc in services) {
      buffer.writeln('- Service: ${svc.serviceUuid}');
      for (final c in svc.characteristics) {
        buffer.writeln('  - Char: ${c.characteristicUuid}');
        buffer.writeln('    properties: notify=${c.properties.notify}, '
            'indicate=${c.properties.indicate}, '
            'write=${c.properties.write}, '
            'writeWithoutResponse=${c.properties.writeWithoutResponse}');
      }
    }
    return buffer.toString();
  }

  Future<void> _stopRecording() async {
    // Send stop command to BLE sensor if characteristic is available
    if (_commandChar != null) {
      try {
        await _commandChar!.write(
          utf8.encode('stop'),
          withoutResponse: false,
        );
      } catch (e) {
        // Continue stopping even if command fails
        if (kDebugMode) print('Failed to send stop command: $e');
      }
    }
    setState(() => _isStreaming = false);
    setState(() => _commandChar = null);
    await _service.stopRecording();
  }

  Future<void> _discard() async {
    // Send stop command to BLE sensor if characteristic is available
    if (_commandChar != null) {
      try {
        await _commandChar!.write(
          utf8.encode('stop'),
          withoutResponse: false,
        );
      } catch (e) {
        // Continue discarding even if command fails
        if (kDebugMode) print('Failed to send stop command during discard: $e');
      }
    }
    setState(() => _isStreaming = false);
    setState(() => _commandChar = null);
    await _service.discardDraft();
    if (mounted) setState(() => _bleCharFound = null);
  }

  Future<void> _playback() async {
    await _service.togglePlayback();
  }

  Future<void> _submit() async {
    final draftPath = _service.draftPath;
    if (draftPath == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Record audio before submitting.'),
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
      // Ensure the device is registered before submitting
      final connMode = _useBleSource ? 'BLE' : (_wifiDevice != null ? 'WiFi' : 'MIC');
      final registerResult = await ApiService.registerDevice(
        deviceId: _effectiveDeviceId,
        deviceName: _effectiveDeviceName,
        connectionType: connMode,
      );
      if (!registerResult.success &&
          registerResult.error != null &&
          !registerResult.error!.toLowerCase().contains('already registered') &&
          !registerResult.error!.toLowerCase().contains('already exists')) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(registerResult.error ?? 'Failed to register device'),
            backgroundColor: const Color(0xFFD63031),
            behavior: SnackBarBehavior.floating,
          ));
        }
        return;
      }

      final bytes = await file.readAsBytes();
      final signalPoints = _computeWaveform(bytes);
      final result = await ApiService.submitAudioRecording(
        deviceId: _effectiveDeviceId,
        audioBytes: bytes,
        fileName: file.path.split(Platform.pathSeparator).last,
        patientId: widget.patient?.id,
        duration: _service.elapsed,
        signalPoints: signalPoints.isNotEmpty ? signalPoints : null,
        connectionMode: connMode,
      );

      if (!mounted) return;
      if (result.success) {
        await _service.discardDraft();
        if (!mounted) return;
        setState(() => _bleCharFound = null);
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Audio recording submitted successfully.'),
          backgroundColor: Color(0xFF0D9E8A),
          behavior: SnackBarBehavior.floating,
        ));
        if (widget.patient != null) {
          Navigator.pushReplacement(
            context,
            MaterialPageRoute(
              builder: (_) => PatientHistoryScreen(patient: widget.patient!),
            ),
          );
        } else {
          Navigator.pushReplacement(
            context,
            MaterialPageRoute(
              builder: (_) => const HistoryScreen(showUnassignedOnly: true),
            ),
          );
        }
      } else {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(result.error ?? 'Failed to submit audio recording'),
          backgroundColor: const Color(0xFFD63031),
          behavior: SnackBarBehavior.floating,
        ));
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
      _service.setSubmitting(false);
    }
  }

  // ─── Waveform helper ──────────────────────────────────────────────────────

  List<double> _computeWaveform(Uint8List wavBytes, {int numSamples = 40}) {
    if (wavBytes.length <= 44) return [];
    final pcmBytes = wavBytes.sublist(44);
    if (pcmBytes.isEmpty) return [];
    final samplesPerBucket = (pcmBytes.length / 2) ~/ numSamples;
    if (samplesPerBucket <= 0) return [];
    final result = <double>[];
    for (int bucket = 0; bucket < numSamples; bucket++) {
      final start = bucket * samplesPerBucket * 2;
      final end = ((bucket + 1) * samplesPerBucket * 2).clamp(0, pcmBytes.length);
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

  // ─── Build ────────────────────────────────────────────────────────────────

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
            title: const Row(children: [
              Icon(Icons.graphic_eq_rounded, color: Colors.white, size: 22),
              SizedBox(width: 10),
              Text('Audio Recording',
                  style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 18)),
            ]),
          ),
          body: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _infoCard(device),
                  const SizedBox(height: 16),
                  _controlCard(
                      isRecording: isRecording,
                      hasDraft: hasDraft,
                      isPlaying: isPlaying),
                  const SizedBox(height: 16),
                  _waveformCard(isRecording: isRecording, hasDraft: hasDraft),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  // ─── Info card (unchanged) ────────────────────────────────────────────────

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
              offset: const Offset(0, 4))
        ],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Audio Capture Session',
            style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Color(0xFF0D3B66))),
        const SizedBox(height: 8),
        Text(
          widget.patient != null
              ? 'Patient: ${widget.patient!.name}'
              : 'Patient: Unassigned',
          style: const TextStyle(color: Color(0xFF5E7A99)),
        ),
        const SizedBox(height: 4),
        Text(
          device != null
              ? 'Device: ${device.name}'
              : 'Device: Not connected',
          style: const TextStyle(color: Color(0xFF5E7A99)),
        ),
        const SizedBox(height: 4),
        Text(
          _useBleSource ? 'Source: BLE Sensor' : 'Source: Phone Mic',
          style: const TextStyle(color: Color(0xFF5E7A99)),
        ),
        const SizedBox(height: 4),
        Text(
          _service.statusMessage,
          style: const TextStyle(
              color: Color(0xFF0D9E8A), fontWeight: FontWeight.w600),
        ),
      ]),
    );
  }

  // ─── Control card ─────────────────────────────────────────────────────────

  Widget _controlCard({
    required bool isRecording,
    required bool hasDraft,
    required bool isPlaying,
  }) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final compactButtons = screenWidth < 390;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
              color: const Color(0xFF1A8FD1).withOpacity(0.08),
              blurRadius: 12,
              offset: const Offset(0, 4))
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ── Auto-stop row ──────────────────────────────────────────────
          Row(children: [
            const Icon(Icons.timer_rounded, color: Color(0xFF1A8FD1)),
            const SizedBox(width: 10),
            const Text('Auto stop',
                style: TextStyle(
                    color: Color(0xFF0D3B66), fontWeight: FontWeight.w600)),
            const Spacer(),
            DropdownButton<int>(
              value: _selectedSeconds,
              underline: const SizedBox.shrink(),
              items: _durationOptions
                  .map((s) => DropdownMenuItem<int>(
                      value: s, child: Text('$s s')))
                  .toList(),
              onChanged: isRecording
                  ? null
                  : (value) {
                      if (value == null) return;
                      setState(() => _selectedSeconds = value);
                    },
            ),
          ]),

          const SizedBox(height: 12),

          // ── BLE / Mic source toggle (only when BLE device is connected) ──
          if (!isRecording && !hasDraft && _device != null) ...[
            _buildSourceToggle(),
            const SizedBox(height: 12),
          ],

          // ── BLE sensor status hint ─────────────────────────────────────
          if (_useBleSource && _device != null && !isRecording && !hasDraft)
            _buildBleHint(),

          const SizedBox(height: 2),

          // ── Action buttons ─────────────────────────────────────────────
          if (!_loadingPermission && !isRecording && !hasDraft)
            ElevatedButton.icon(
              // onPressed: (!_useBleSource || _device != null) ? _startRecording : null,
              onPressed: (){
                if (_useBleSource && _device == null) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                    content: Text('Connect a BLE device to use BLE audio mode.'),
                    backgroundColor: Color(0xFFD63031),
                    behavior: SnackBarBehavior.floating,
                  ));
                } else {
                _startRecording();
                } 
              },
              icon: const Icon(Icons.fiber_manual_record_rounded),
              label: const Text('START',
                  style: TextStyle(fontWeight: FontWeight.bold)),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFD63031),
                foregroundColor: Colors.white,
                disabledBackgroundColor: Colors.grey.withOpacity(0.3),
                minimumSize: const Size(double.infinity, 50),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
            )
          else if (isRecording)
            ElevatedButton.icon(
              onPressed: _stopRecording,
              icon: const Icon(Icons.stop_rounded),
              label: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Text('STOP',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(width: 10),
                  Text(_service.elapsedLabel,
                      style: const TextStyle(fontFamily: 'monospace')),
                  if (_service.isBleAudioMode) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.2),
                          borderRadius: BorderRadius.circular(6)),
                      child: const Text('BLE',
                          style: TextStyle(
                              fontSize: 10, fontWeight: FontWeight.bold)),
                    ),
                  ],
                ],
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0D3B66),
                foregroundColor: Colors.white,
                minimumSize: const Size(double.infinity, 50),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
            )
          else
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _discard,
                  icon: Icon(
                    Icons.delete_outline_rounded,
                    size: compactButtons ? 18 : 20,
                  ),
                  label: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      'DISCARD',
                      maxLines: 1,
                      softWrap: false,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: compactButtons ? 12 : 14,
                      ),
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFD63031),
                    side: const BorderSide(color: Color(0xFFD63031)),
                    minimumSize: const Size(double.infinity, 48),
                    padding: EdgeInsets.symmetric(
                      horizontal: compactButtons ? 6 : 10,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _playback,
                  icon: Icon(isPlaying
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                      size: compactButtons ? 18 : 20),
                  label: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      isPlaying ? 'PAUSE' : 'PLAYBACK',
                      maxLines: 1,
                      softWrap: false,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: compactButtons ? 12 : 14,
                      ),
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF1A8FD1),
                    side: const BorderSide(color: Color(0xFF1A8FD1)),
                    minimumSize: const Size(double.infinity, 48),
                    padding: EdgeInsets.symmetric(
                      horizontal: compactButtons ? 6 : 10,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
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
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white))
                      : Icon(
                          Icons.cloud_upload_rounded,
                          size: compactButtons ? 18 : 20,
                        ),
                  label: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      'SUBMIT',
                      maxLines: 1,
                      softWrap: false,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: compactButtons ? 12 : 14,
                      ),
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0D9E8A),
                    foregroundColor: Colors.white,
                    minimumSize: const Size(double.infinity, 48),
                    padding: EdgeInsets.symmetric(
                      horizontal: compactButtons ? 6 : 10,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
            ]),

          if (_loadingPermission)
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: Center(child: CircularProgressIndicator(strokeWidth: 2.2)),
            ),
        ],
      ),
    );
  }

  // ─── BLE / Mic toggle row ─────────────────────────────────────────────────

  Widget _buildSourceToggle() {
    final canUseBle = _device != null;
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFFF0F6FC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFF1A8FD1).withOpacity(0.2)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 8,
        children: [
          Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.mic_rounded, size: 18, color: Color(0xFF5E7A99)),
            const SizedBox(width: 8),
            const Text('Audio source',
                style: TextStyle(
                    color: Color(0xFF0D3B66),
                    fontSize: 13,
                    fontWeight: FontWeight.w600)),
          ]),
          GestureDetector(
            onTap: () => setState(() => _useBleSource = false),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: !_useBleSource ? const Color(0xFF1A8FD1) : Colors.transparent,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: !_useBleSource ? const Color(0xFF1A8FD1) : Colors.grey.withOpacity(0.3),
                ),
              ),
              child: Text('Phone Mic',
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: !_useBleSource ? Colors.white : const Color(0xFF5E7A99))),
            ),
          ),
          GestureDetector(
            onTap: canUseBle
                ? () => setState(() {
                      _useBleSource = true;
                      _bleCharFound = null; // re-check on next start
                    })
                : null,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: _useBleSource
                    ? const Color(0xFF0D9E8A)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: _useBleSource
                      ? const Color(0xFF0D9E8A)
                      : canUseBle
                          ? Colors.grey.withOpacity(0.3)
                          : Colors.grey.withOpacity(0.15),
                ),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text('BLE Sensor',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: _useBleSource
                            ? Colors.white
                            : canUseBle
                                ? const Color(0xFF5E7A99)
                                : Colors.grey)),
                if (_bleCharFound == true) ...[
                  const SizedBox(width: 4),
                  const Icon(Icons.check_circle_rounded, size: 13, color: Colors.white),
                ] else if (_bleCharFound == false) ...[
                  const SizedBox(width: 4),
                  const Icon(Icons.error_rounded, size: 13, color: Colors.white),
                ],
              ]),
            ),
          ),
          if (!canUseBle)
            const Padding(
              padding: EdgeInsets.only(left: 4),
              child: Text('Connect a device for BLE mode',
                  style: TextStyle(fontSize: 11, color: Color(0xFF5E7A99))),
            ),
        ],
      ),
    );
  }

  /// Small info chip shown under the source toggle when BLE mode is selected.
  Widget _buildBleHint() {
    final found = _bleCharFound;
    if (_device == null) {
      return Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: const Color(0xFFD63031).withOpacity(0.07),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFFD63031).withOpacity(0.3)),
        ),
        child: const Row(children: [
          Icon(Icons.warning_amber_rounded,
              color: Color(0xFFD63031), size: 16),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'Connect a BLE device first to use BLE audio sensor mode.',
              style: TextStyle(fontSize: 11, color: Color(0xFFD63031)),
            ),
          ),
        ]),
      );
    }

    if (found == false) {
      return Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: const Color(0xFFD63031).withOpacity(0.07),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFFD63031).withOpacity(0.3)),
        ),
        child: const Row(children: [
          Icon(Icons.warning_amber_rounded,
              color: Color(0xFFD63031), size: 16),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'Audio sensor not detected. Fill in kBleAudioServiceUuid & '
              'kBleAudioNotifyCharUuid in AudioRecordingService once you have '
              'the sensor firmware UUIDs.',
              style: TextStyle(fontSize: 11, color: Color(0xFFD63031)),
            ),
          ),
        ]),
      );
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFF0D9E8A).withOpacity(0.07),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFF0D9E8A).withOpacity(0.3)),
      ),
      child: const Row(children: [
        Icon(Icons.sensors_rounded, color: Color(0xFF0D9E8A), size: 16),
        SizedBox(width: 8),
        Expanded(
          child: Text(
            'BLE audio sensor mode: audio will be captured from the '
            'connected sensor over BLE and saved as a single WAV file.',
            style: TextStyle(fontSize: 11, color: Color(0xFF0D9E8A)),
          ),
        ),
      ]),
    );
  }

  // ─── Waveform card (unchanged) ────────────────────────────────────────────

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
              offset: const Offset(0, 4))
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            const Icon(Icons.graphic_eq_rounded, color: Color(0xFF1A8FD1)),
            const SizedBox(width: 10),
            Text(
              isRecording
                  ? 'Live waveform'
                  : hasDraft
                      ? 'Recorded waveform'
                      : 'Waveform preview',
              style: const TextStyle(
                  color: Color(0xFF0D3B66), fontWeight: FontWeight.w600),
            ),
            if (isRecording && _service.isBleAudioMode) ...[
              const SizedBox(width: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                    color: const Color(0xFF0D9E8A).withOpacity(0.12),
                    borderRadius: BorderRadius.circular(6)),
                child: const Text('BLE SOURCE',
                    style: TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF0D9E8A))),
              ),
            ],
          ]),
          const SizedBox(height: 16),
          SizedBox(
            height: 110,
            child: samples.isEmpty
                ? Center(
                    child: Text(
                    isRecording
                        ? 'Listening for audio levels...'
                        : 'Start recording to see waveform',
                    style: const TextStyle(color: Color(0xFF5E7A99)),
                  ))
                : Builder(builder: (context) {
                    final displayCount = 40;
                    final displaySamples = samples.length <= displayCount
                        ? samples
                        : List<double>.generate(displayCount, (index) {
                            final pos = (index * (samples.length - 1) /
                                    (displayCount - 1))
                                .round();
                            return samples[pos];
                          });
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: List.generate(
                        displaySamples.length,
                        (index) {
                          final value = displaySamples[index].clamp(0.0, 1.0);
                          final barHeight = 12 + (value * 88);
                          return Expanded(
                            child: Container(
                              margin:
                                  const EdgeInsets.symmetric(horizontal: 1),
                              height: barHeight,
                              decoration: BoxDecoration(
                                color: isRecording
                                    ? const Color(0xFF1A8FD1)
                                    : const Color(0xFF0D9E8A),
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                          );
                        },
                      ),
                    );
                  }),
          ),
        ],
      ),
    );
  }

  // ─── Draft card (unchanged) ───────────────────────────────────────────────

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
              offset: const Offset(0, 4))
        ],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Draft stored locally',
            style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: Color(0xFF0D3B66))),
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
      ]),
    );
  }
}