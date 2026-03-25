class SessionModel {
  final String id;
  final String userId;
  final String patientId;
  final String deviceId;
  final String? sessionName;
  final String? notes;
  final DateTime startTime;
  final DateTime? endTime;
  final bool isActive;
  final int? durationSeconds;
  final int readingCount;

  SessionModel({
    required this.id,
    required this.userId,
    required this.patientId,
    required this.deviceId,
    this.sessionName,
    this.notes,
    required this.startTime,
    this.endTime,
    required this.isActive,
    this.durationSeconds,
    required this.readingCount,
  });

  factory SessionModel.fromJson(Map<String, dynamic> json) {
    final endTimeRaw = json['end_time'] as String?;
    final endTime = (endTimeRaw != null && endTimeRaw.isNotEmpty)
        ? DateTime.parse(endTimeRaw)
        : null;
    final notes = json['notes'] as String?;
    final durationFromNotes = RegExp(r'Duration:\s*(\d+)s', caseSensitive: false)
        .firstMatch(notes ?? '')
        ?.group(1);
    final parsedDuration =
        (json['duration_seconds'] as num?)?.toInt() ??
        (json['duration'] as num?)?.toInt() ??
        (durationFromNotes == null ? null : int.tryParse(durationFromNotes));
    final rawActive = json['is_active'] as bool? ?? false;
    final effectiveIsActive = endTime == null && rawActive && ((parsedDuration ?? 0) <= 0);

    return SessionModel(
      id: json['id'] as String,
      userId: json['user_id'] as String,
      patientId: json['patient_id'] as String,
      deviceId: json['device_id'] as String,
      sessionName: json['session_name'] as String?,
      notes: notes,
      startTime: DateTime.parse(json['start_time'] as String),
      endTime: endTime,
      isActive: effectiveIsActive,
      durationSeconds: parsedDuration,
      readingCount: json['reading_count'] as int? ?? 0,
    );
  }

  Duration? get duration {
    if (endTime != null) return endTime!.difference(startTime);
    if (isActive) return DateTime.now().difference(startTime);
    if (durationSeconds != null && durationSeconds! > 0) {
      return Duration(seconds: durationSeconds!);
    }
    return null;
  }

  String get durationString {
    final d = duration;
    if (d == null) return '00:00';
    final totalMinutes = d.inMinutes;
    final s = d.inSeconds % 60;
    final m = totalMinutes.toString().padLeft(2, '0');
    final sec = s.toString().padLeft(2, '0');
    return '$m:$sec';
  }
}