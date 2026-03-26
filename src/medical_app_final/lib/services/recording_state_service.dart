import 'dart:async';
import '../models/bluetooth_device.dart';
import '../models/patient_model.dart';

/// Singleton that tracks whether a live recording session is in progress.
/// This lets any screen check if recording is active and navigate back to it.
class RecordingStateService {
  RecordingStateService._();
  static final RecordingStateService instance = RecordingStateService._();

  // ── State ────────────────────────────────────────────────────────────────

  bool _isRecording = false;
  DateTime? _recordingStartedAt;
  BluetoothDeviceModel? _recordingDevice;
  PatientModel? _recordingPatient;

  // Stream so UI can reactively update (e.g. dashboard banner)
  final StreamController<bool> _controller =
      StreamController<bool>.broadcast();

  // ── Public getters ───────────────────────────────────────────────────────

  bool get isRecording => _isRecording;
  DateTime? get recordingStartedAt => _recordingStartedAt;
  BluetoothDeviceModel? get recordingDevice => _recordingDevice;
  PatientModel? get recordingPatient => _recordingPatient;

  Stream<bool> get recordingStream => _controller.stream;

  /// Elapsed time since recording started, or null if not recording.
  Duration? get elapsed =>
      _isRecording && _recordingStartedAt != null
          ? DateTime.now().difference(_recordingStartedAt!)
          : null;

  String get elapsedString {
    final d = elapsed;
    if (d == null) return '00:00';
    final m = d.inMinutes.toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  // ── Mutators (called by LiveDataScreen) ──────────────────────────────────

  void onRecordingStarted({
    required BluetoothDeviceModel device,
    PatientModel? patient,
  }) {
    _isRecording = true;
    _recordingStartedAt = DateTime.now();
    _recordingDevice = device;
    _recordingPatient = patient;
    _controller.add(true);
  }

  void onRecordingStopped() {
    _isRecording = false;
    _recordingStartedAt = null;
    _recordingDevice = null;
    _recordingPatient = null;
    _controller.add(false);
  }
}