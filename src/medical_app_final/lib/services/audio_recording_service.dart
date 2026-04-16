import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

class AudioRecordingService extends ChangeNotifier {
  AudioRecordingService._() {
    _player.onPlayerStateChanged.listen((state) {
      _isPlaying = state == PlayerState.playing;
      if (state == PlayerState.completed || state == PlayerState.stopped) {
        _isPlaying = false;
        _playbackPosition = Duration.zero;
      }
      notifyListeners();
    });

    _player.onPositionChanged.listen((position) {
      _playbackPosition = position;
      notifyListeners();
    });

    _player.onDurationChanged.listen((duration) {
      _playbackDuration = duration;
      notifyListeners();
    });
  }

  static final AudioRecordingService instance = AudioRecordingService._();

  final AudioRecorder _recorder = AudioRecorder();
  final AudioPlayer _player = AudioPlayer();

  StreamSubscription<Amplitude>? _amplitudeSub;
  Timer? _elapsedTimer;
  Timer? _autoStopTimer;

  String? _draftPath;
  String? _draftLabel;
  bool _isRecording = false;
  bool _isPlaying = false;
  bool _isSubmitting = false;
  Duration _elapsed = Duration.zero;
  Duration _autoStopDuration = const Duration(seconds: 30);
  Duration _playbackPosition = Duration.zero;
  Duration? _playbackDuration;
  double _currentAmplitude = -160.0;
  double _peakAmplitude = -160.0;
  final List<double> _waveformSamples = [];
  String _statusMessage = 'Ready to record';

  // ─────────────────────────────────────────────────────────────────────────
  // BLE AUDIO SENSOR INTEGRATION
  //
  // The sensor connects over BLE and streams raw PCM audio via a NOTIFY
  // characteristic.  Fill in the two UUIDs below once you have the sensor
  // firmware / hardware spec, then call [startBleAudioRecording] instead of
  // [startRecording] when you want to capture from the sensor.
  //
  // Nothing else in the app needs to change — the same stop / discard /
  // submit / playback flow works for both mic and BLE sources.
  // ─────────────────────────────────────────────────────────────────────────

  /// UUID of the BLE GATT *service* on the audio sensor (medicodevice).
  /// Confirmed from device scan — Service 3 on the sensor.
  static const String kBleAudioServiceUuid =
      '12345678-1234-1234-1234-1234567890ab';

  /// UUID of the BLE *characteristic* that streams audio data via NOTIFY.
  /// This is the TX/notify characteristic on the medicodevice sensor.
  /// The second characteristic (12345678-1234-1234-1234-1234567890ad) is RX/write — for commands.
  static const String kBleAudioNotifyCharUuid =
      '12345678-1234-1234-1234-1234567890ac';

  /// UUID of the write characteristic — use this to send commands TO the sensor
  /// e.g. start streaming, stop streaming, change sample rate, etc.
  /// Call: characteristic.write(utf8.encode("start")) to start
  static const String kBleAudioWriteCharUuid =
      '12345678-1234-1234-1234-1234567890ad';

  /// Sample rate the sensor streams at (Hz). Must match firmware setting.
  /// The sensor firmware currently streams at 1000 Hz.
  /// This is very low for speech, but the app must match it exactly.
  static const int kBleSampleRate = 1000;

  /// Bit depth of each PCM sample from the sensor.
  static const int kBleBitDepth = 16;

  /// BLE packet marker byte inserted by the firmware before each audio chunk.
  static const int kBlePacketMarker = 0xAA;

  /// Gain shift applied to 12-bit sensor samples encoded as 16-bit PCM.
  static const int kBleGainShift = 4;

  /// Number of channels (1 = mono, 2 = stereo).
  static const int kBleChannels = 1;

  bool _isBleAudioMode = false;
  StreamSubscription<List<int>>? _bleAudioNotifySub;
  RandomAccessFile? _bleWavFile;
  int _blePcmBytesWritten = 0;
  BluetoothCharacteristic? _bleControlChar;

  // ─── Public getters (all existing ones preserved) ────────────────────────

  bool get isRecording => _isRecording;
  bool get isPlaying => _isPlaying;
  bool get isSubmitting => _isSubmitting;
  bool get hasDraft => _draftPath != null;

  /// True when currently recording from the BLE sensor (not the phone mic).
  bool get isBleAudioMode => _isBleAudioMode;

  String? get draftPath => _draftPath;
  String? get draftLabel => _draftLabel;
  Duration get elapsed => _elapsed;
  Duration get autoStopDuration => _autoStopDuration;
  Duration get playbackPosition => _playbackPosition;
  Duration? get playbackDuration => _playbackDuration;
  double get currentAmplitude => _currentAmplitude;
  double get peakAmplitude => _peakAmplitude;
  String get statusMessage => _statusMessage;
  List<double> get waveformSamples => List.unmodifiable(_waveformSamples);

  String get elapsedLabel {
    final minutes = _elapsed.inMinutes.toString().padLeft(2, '0');
    final seconds = (_elapsed.inSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  String get playbackLabel {
    final total = _playbackDuration;
    if (total == null || total.inMilliseconds <= 0) return '00:00 / 00:00';
    final cm = _playbackPosition.inMinutes.toString().padLeft(2, '0');
    final cs = (_playbackPosition.inSeconds % 60).toString().padLeft(2, '0');
    final tm = total.inMinutes.toString().padLeft(2, '0');
    final ts = (total.inSeconds % 60).toString().padLeft(2, '0');
    return '$cm:$cs / $tm:$ts';
  }

  Future<bool> hasPermission() => _recorder.hasPermission();

  // ─── Private helpers ─────────────────────────────────────────────────────

  Future<String> _createDraftPath(String draftLabel) async {
    final directory = await getApplicationDocumentsDirectory();
    final draftsDir =
        Directory('${directory.path}${Platform.pathSeparator}audio_drafts');
    if (!await draftsDir.exists()) await draftsDir.create(recursive: true);
    final safeLabel = draftLabel
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'_+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    final fileName =
        'audio_${safeLabel.isEmpty ? 'draft' : safeLabel}_${DateTime.now().millisecondsSinceEpoch}.wav';
    return '${draftsDir.path}${Platform.pathSeparator}$fileName';
  }

  Future<void> _deleteCurrentDraft() async {
    final path = _draftPath;
    if (path == null) return;
    final file = File(path);
    if (await file.exists()) await file.delete();
  }

  Future<void> _stopPlaybackInternal({bool resetPosition = true}) async {
    await _player.stop();
    if (resetPosition) {
      _playbackPosition = Duration.zero;
      _playbackDuration = null;
    }
  }

  // ─── Common timer / state setup ──────────────────────────────────────────

  void _startTimers(Duration autoStopDuration) {
    _elapsedTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!_isRecording) return;
      _elapsed += const Duration(seconds: 1);
      notifyListeners();
    });

    _autoStopTimer = Timer(autoStopDuration, () async {
      if (_isRecording) await stopRecording(autoStopped: true);
    });
  }

  void _resetRecordingState(String label) {
    _elapsed = Duration.zero;
    _currentAmplitude = -160.0;
    _peakAmplitude = -160.0;
    _blePcmBytesWritten = 0;
    _waveformSamples.clear();
    _draftLabel = label;
    _isRecording = true;
  }

  // ─── MICROPHONE RECORDING (existing — unchanged) ─────────────────────────

  Future<void> startRecording({
    required Duration autoStopDuration,
    required String draftLabel,
  }) async {
    if (_isRecording) return;

    final allowed = await hasPermission();
    if (!allowed) {
      throw Exception('Microphone permission is required to record audio.');
    }

    await _stopPlaybackInternal();
    await _amplitudeSub?.cancel();
    _amplitudeSub = null;
    _autoStopTimer?.cancel();
    _elapsedTimer?.cancel();
    await _deleteCurrentDraft();

    _autoStopDuration = autoStopDuration;
    _draftPath = await _createDraftPath(draftLabel);
    _isBleAudioMode = false;
    _resetRecordingState(draftLabel);
    _statusMessage = 'Recording in progress';
    notifyListeners();

    const config = RecordConfig(
      encoder: AudioEncoder.wav,
      numChannels: 1,
      sampleRate: 44100,
    );
    await _recorder.start(config, path: _draftPath!);

    _amplitudeSub = _recorder
        .onAmplitudeChanged(const Duration(milliseconds: 120))
        .listen((amplitude) {
      _currentAmplitude = amplitude.current;
      if (amplitude.max > _peakAmplitude) _peakAmplitude = amplitude.max;
      final normalized =
          ((amplitude.current + 160.0) / 160.0).clamp(0.0, 1.0);
      _waveformSamples.add(normalized);
      if (_waveformSamples.length > 40) _waveformSamples.removeAt(0);
      notifyListeners();
    });

    _startTimers(autoStopDuration);
  }

  // ─── BLE AUDIO SENSOR RECORDING ──────────────────────────────────────────
  //
  // How to wire this up once you have the sensor:
  //
  //   1. In ConnectDeviceScreen (after discoverServices), keep a reference to
  //      the discovered BLE services and pass them to AudioRecordingScreen.
  //
  //   2. Call [findAudioSensorCharacteristic] to get the NOTIFY characteristic.
  //
  //   3. Instead of [startRecording], call [startBleAudioRecording] with that
  //      characteristic.
  //
  //   Everything else (stop / playback / discard / submit) is identical.
  // ─────────────────────────────────────────────────────────────────────────

  /// Starts recording audio streamed from the BLE audio sensor.
  ///
  /// [notifyCharacteristic] – the BLE NOTIFY characteristic that the sensor
  ///   uses to send raw PCM samples (UUID = [kBleAudioNotifyCharUuid]).
  ///
  /// [controlCharacteristic] – optional BLE WRITE characteristic for sending
  ///   commands to the sensor (start/stop streaming).
  ///
  /// The output is a valid WAV file stored in the same local drafts folder
  /// as microphone recordings, ready for playback and server upload.
  Future<void> startBleAudioRecording({
    required BluetoothCharacteristic notifyCharacteristic,
    BluetoothCharacteristic? controlCharacteristic,
    required Duration autoStopDuration,
    required String draftLabel,
  }) async {
    if (_isRecording) return;

    await _stopPlaybackInternal();
    await _bleAudioNotifySub?.cancel();
    _bleAudioNotifySub = null;
    _autoStopTimer?.cancel();
    _elapsedTimer?.cancel();
    await _bleWavFile?.close();
    _bleWavFile = null;
    await _deleteCurrentDraft();

    _autoStopDuration = autoStopDuration;
    _draftPath = await _createDraftPath(draftLabel);
    _isBleAudioMode = true;
    _bleControlChar = controlCharacteristic;
    _resetRecordingState(draftLabel);
    _statusMessage = 'Recording from BLE audio sensor';
    notifyListeners();

    // Open WAV file and write a placeholder header (sizes filled in on stop)
    _bleWavFile = await File(_draftPath!).open(mode: FileMode.write);
    _writeBleWavHeader(0);

    // Subscribe to BLE notifications
    await notifyCharacteristic.setNotifyValue(true);
    _bleAudioNotifySub =
        notifyCharacteristic.onValueReceived.listen(_onBlePcmChunk);

    _startTimers(autoStopDuration);
  }

  /// Handles each chunk of raw PCM bytes arriving from the BLE sensor.
  void _onBlePcmChunk(List<int> pcmBytes) {
    if (!_isRecording || !_isBleAudioMode || _bleWavFile == null) return;

    // Some BLE firmware sends a packet marker prefix.
    if (pcmBytes.isNotEmpty && pcmBytes[0] == kBlePacketMarker) {
      pcmBytes = pcmBytes.sublist(1);
    }

    if (pcmBytes.length >= 2) {
      final sampleCount = pcmBytes.length ~/ 2;
      final scaledBytes = Uint8List(sampleCount * 2);
      double sumSq = 0.0;

      for (int i = 0; i < sampleCount * 2; i += 2) {
        int sample = (pcmBytes[i] & 0xFF) | ((pcmBytes[i + 1] & 0xFF) << 8);
        if (sample >= 0x8000) sample -= 0x10000; // sign-extend to int16

        // BLE audio sensor sends 12-bit data packed into 16-bit samples.
        // Boost the amplitude to use the full signed 16-bit range.
        sample = sample << kBleGainShift;
        if (sample > 0x7FFF) sample = 0x7FFF;
        if (sample < -0x8000) sample = -0x8000;

        scaledBytes[i] = sample & 0xFF;
        scaledBytes[i + 1] = (sample >> 8) & 0xFF;
        sumSq += sample * sample;
      }

      final rms = sqrt(sumSq / sampleCount);
      final normalized = (rms / 32768.0).clamp(0.0, 1.0);

      _currentAmplitude = normalized;
      _waveformSamples.add(normalized);
      if (_waveformSamples.length > 40) _waveformSamples.removeAt(0);
      if (normalized > _peakAmplitude) _peakAmplitude = normalized;

      _bleWavFile!.writeFromSync(scaledBytes);
      _blePcmBytesWritten += scaledBytes.length;
    }

    notifyListeners();
  }

  /// Writes (or overwrites) the 44-byte WAV header at position 0.
  /// Call with [pcmDataSize] = 0 before streaming starts, then call again
  /// with the real byte count when recording stops.
  void _writeBleWavHeader(int pcmDataSize) {
    final wav = _bleWavFile;
    if (wav == null) return;

    final byteRate = kBleSampleRate * kBleChannels * (kBleBitDepth ~/ 8);
    final blockAlign = kBleChannels * (kBleBitDepth ~/ 8);
    final chunkSize = pcmDataSize + 36;

    wav.setPositionSync(0);

    final h = ByteData(44);
    // RIFF descriptor
    h.setUint8(0,  0x52); h.setUint8(1,  0x49); // R I
    h.setUint8(2,  0x46); h.setUint8(3,  0x46); // F F
    h.setUint32(4, chunkSize, Endian.little);
    h.setUint8(8,  0x57); h.setUint8(9,  0x41); // W A
    h.setUint8(10, 0x56); h.setUint8(11, 0x45); // V E
    // fmt sub-chunk
    h.setUint8(12, 0x66); h.setUint8(13, 0x6D); // f m
    h.setUint8(14, 0x74); h.setUint8(15, 0x20); // t ' '
    h.setUint32(16, 16, Endian.little);          // sub-chunk1 size
    h.setUint16(20, 1,  Endian.little);          // PCM format
    h.setUint16(22, kBleChannels, Endian.little);
    h.setUint32(24, kBleSampleRate, Endian.little);
    h.setUint32(28, byteRate, Endian.little);
    h.setUint16(32, blockAlign, Endian.little);
    h.setUint16(34, kBleBitDepth, Endian.little);
    // data sub-chunk
    h.setUint8(36, 0x64); h.setUint8(37, 0x61); // d a
    h.setUint8(38, 0x74); h.setUint8(39, 0x61); // t a
    h.setUint32(40, pcmDataSize, Endian.little);

    wav.writeFromSync(h.buffer.asUint8List());
  }

  /// Scans a list of already-discovered BLE services and returns the audio
  /// sensor's NOTIFY characteristic, or null if not found.
  ///
  /// Usage (in AudioRecordingScreen once sensor is integrated):
  /// ```dart
  /// final char = AudioRecordingService.findAudioSensorCharacteristic(
  ///   device.bleDevice.servicesList,
  /// );
  /// if (char != null) {
  ///   await _service.startBleAudioRecording(
  ///     notifyCharacteristic: char,
  ///     autoStopDuration: Duration(seconds: _selectedSeconds),
  ///     draftLabel: patientName,
  ///   );
  /// }
  /// ```
  static String _normalizeUuid(String uuid) =>
      uuid.replaceAll('-', '').toUpperCase();

  static BluetoothCharacteristic? findAudioSensorCharacteristic(
      List<BluetoothService> services) {
    final targetService = _normalizeUuid(kBleAudioServiceUuid);
    final targetChar = _normalizeUuid(kBleAudioNotifyCharUuid);

    for (final svc in services) {
      if (_normalizeUuid(svc.serviceUuid.toString()) != targetService) {
        continue;
      }
      for (final c in svc.characteristics) {
        if (_normalizeUuid(c.characteristicUuid.toString()) == targetChar &&
            (c.properties.notify || c.properties.indicate)) {
          return c;
        }
      }
    }
    return null;
  }

  static BluetoothCharacteristic? findAudioControlCharacteristic(
      List<BluetoothService> services) {
    final targetService = _normalizeUuid(kBleAudioServiceUuid);
    final targetControlChar = _normalizeUuid(kBleAudioWriteCharUuid);

    for (final svc in services) {
      if (_normalizeUuid(svc.serviceUuid.toString()) != targetService) {
        continue;
      }
      for (final c in svc.characteristics) {
        if (_normalizeUuid(c.characteristicUuid.toString()) ==
                targetControlChar &&
            (c.properties.write || c.properties.writeWithoutResponse)) {
          return c;
        }
      }
    }
    return null;
  }

  // ─── UNIFIED STOP (works for both mic and BLE) ───────────────────────────

  Future<String?> stopRecording({bool autoStopped = false}) async {
    if (!_isRecording) return _draftPath;

    _autoStopTimer?.cancel();
    _elapsedTimer?.cancel();

    if (_isBleAudioMode) {
      // 1. Send stop command to sensor if control characteristic available
      if (_bleControlChar != null) {
        try {
          await _bleControlChar!.write([0x00], withoutResponse: false);
        } catch (_) {
          // If the sensor does not accept the stop command, continue anyway
        }
      }

      // 2. Unsubscribe from BLE notifications
      await _bleAudioNotifySub?.cancel();
      _bleAudioNotifySub = null;

      // 3. Finalise WAV header with actual PCM byte count
      if (_bleWavFile != null) {
        _writeBleWavHeader(_blePcmBytesWritten);
        await _bleWavFile!.flush();
        await _bleWavFile!.close();
        _bleWavFile = null;
      }

      _isBleAudioMode = false;
      _bleControlChar = null;
    } else {
      // Microphone mode
      await _amplitudeSub?.cancel();
      _amplitudeSub = null;
      final path = await _recorder.stop();
      _draftPath = path ?? _draftPath;
    }

    _isRecording = false;
    _statusMessage =
        autoStopped ? 'Recording stopped automatically' : 'Recording stopped';
    _currentAmplitude = -160.0;
    notifyListeners();
    return _draftPath;
  }

  // ─── PLAYBACK (unchanged) ────────────────────────────────────────────────

  Future<void> togglePlayback() async {
    final path = _draftPath;
    if (path == null || _isRecording) return;
    if (_isPlaying) {
      await _player.pause();
      return;
    }
    await _player.play(DeviceFileSource(path));
  }

  // ─── DISCARD (handles both modes) ────────────────────────────────────────

  Future<void> discardDraft() async {
    if (_isRecording) {
      if (_isBleAudioMode) {
        await _bleAudioNotifySub?.cancel();
        _bleAudioNotifySub = null;
        await _bleWavFile?.close();
        _bleWavFile = null;
        _isBleAudioMode = false;
        _bleControlChar = null;
      } else {
        await _recorder.cancel();
      }
      _isRecording = false;
    }

    await _stopPlaybackInternal();
    _autoStopTimer?.cancel();
    _elapsedTimer?.cancel();
    await _amplitudeSub?.cancel();
    _amplitudeSub = null;
    await _deleteCurrentDraft();

    _draftPath = null;
    _draftLabel = null;
    _elapsed = Duration.zero;
    _currentAmplitude = -160.0;
    _peakAmplitude = -160.0;
    _blePcmBytesWritten = 0;
    _waveformSamples.clear();
    _statusMessage = 'Draft discarded';
    notifyListeners();
  }

  // ─── Utility (unchanged) ─────────────────────────────────────────────────

  Future<Uint8List?> readDraftBytes() async {
    final path = _draftPath;
    if (path == null) return null;
    final file = File(path);
    if (!await file.exists()) return null;
    return file.readAsBytes();
  }

  void setSubmitting(bool value) {
    _isSubmitting = value;
    notifyListeners();
  }

  void clearDraftMetadata() {
    _draftPath = null;
    _draftLabel = null;
    _elapsed = Duration.zero;
    _currentAmplitude = -160.0;
    _peakAmplitude = -160.0;
    _waveformSamples.clear();
    _statusMessage = 'Ready to record';
    notifyListeners();
  }
}