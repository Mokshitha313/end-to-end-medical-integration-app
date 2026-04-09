import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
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

  bool get isRecording => _isRecording;
  bool get isPlaying => _isPlaying;
  bool get isSubmitting => _isSubmitting;
  bool get hasDraft => _draftPath != null;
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
    if (total == null || total.inMilliseconds <= 0) {
      return '00:00 / 00:00';
    }
    final currentMinutes = _playbackPosition.inMinutes.toString().padLeft(2, '0');
    final currentSeconds = (_playbackPosition.inSeconds % 60).toString().padLeft(2, '0');
    final totalMinutes = total.inMinutes.toString().padLeft(2, '0');
    final totalSeconds = (total.inSeconds % 60).toString().padLeft(2, '0');
    return '$currentMinutes:$currentSeconds / $totalMinutes:$totalSeconds';
  }

  Future<bool> hasPermission() => _recorder.hasPermission();

  Future<String> _createDraftPath(String draftLabel) async {
    final directory = await getApplicationDocumentsDirectory();
    final draftsDir = Directory('${directory.path}${Platform.pathSeparator}audio_drafts');
    if (!await draftsDir.exists()) {
      await draftsDir.create(recursive: true);
    }
    final safeLabel = draftLabel
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'_+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
    final fileName = 'audio_${safeLabel.isEmpty ? 'draft' : safeLabel}_${DateTime.now().millisecondsSinceEpoch}.wav';
    return '${draftsDir.path}${Platform.pathSeparator}$fileName';
  }

  Future<void> _deleteCurrentDraft() async {
    final path = _draftPath;
    if (path == null) return;
    final file = File(path);
    if (await file.exists()) {
      await file.delete();
    }
  }

  Future<void> _stopPlaybackInternal({bool resetPosition = true}) async {
    await _player.stop();
    if (resetPosition) {
      _playbackPosition = Duration.zero;
      _playbackDuration = null;
    }
  }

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
    _draftLabel = draftLabel;
    _draftPath = await _createDraftPath(draftLabel);
    _elapsed = Duration.zero;
    _currentAmplitude = -160.0;
    _peakAmplitude = -160.0;
    _waveformSamples.clear();
    _isRecording = true;
    _statusMessage = 'Recording in progress';
    notifyListeners();

    const config = RecordConfig(
      encoder: AudioEncoder.wav,
      numChannels: 1,
      sampleRate: 44100,
    );

    await _recorder.start(config, path: _draftPath!);

    _amplitudeSub = _recorder.onAmplitudeChanged(const Duration(milliseconds: 120)).listen((amplitude) {
      _currentAmplitude = amplitude.current;
      if (amplitude.max > _peakAmplitude) {
        _peakAmplitude = amplitude.max;
      }
      final normalized = ((amplitude.current + 160.0) / 160.0).clamp(0.0, 1.0);
      _waveformSamples.add(normalized);
      if (_waveformSamples.length > 40) {
        _waveformSamples.removeAt(0);
      }
      notifyListeners();
    });

    _elapsedTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!_isRecording) return;
      _elapsed += const Duration(seconds: 1);
      notifyListeners();
    });

    _autoStopTimer = Timer(autoStopDuration, () async {
      if (_isRecording) {
        await stopRecording(autoStopped: true);
      }
    });
  }

  Future<String?> stopRecording({bool autoStopped = false}) async {
    if (!_isRecording) return _draftPath;

    _autoStopTimer?.cancel();
    _elapsedTimer?.cancel();
    await _amplitudeSub?.cancel();
    _amplitudeSub = null;

    final path = await _recorder.stop();
    _draftPath = path ?? _draftPath;
    _isRecording = false;
    _statusMessage = autoStopped ? 'Recording stopped automatically' : 'Recording stopped';
    _currentAmplitude = -160.0;
    notifyListeners();
    return _draftPath;
  }

  Future<void> togglePlayback() async {
    final path = _draftPath;
    if (path == null || _isRecording) return;

    if (_isPlaying) {
      await _player.pause();
      return;
    }

    await _player.play(DeviceFileSource(path));
  }

  Future<void> discardDraft() async {
    if (_isRecording) {
      await _recorder.cancel();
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
    _waveformSamples.clear();
    _statusMessage = 'Draft discarded';
    notifyListeners();
  }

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