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
    required this.readingCount,
  });

  factory SessionModel.fromJson(Map<String, dynamic> json) {
    return SessionModel(
      id: json['id'] as String,
      userId: json['user_id'] as String,
      patientId: json['patient_id'] as String,
      deviceId: json['device_id'] as String,
      sessionName: json['session_name'] as String?,
      notes: json['notes'] as String?,
      startTime: DateTime.parse(json['start_time'] as String),
      endTime: json['end_time'] != null
          ? DateTime.parse(json['end_time'] as String)
          : null,
      isActive: json['is_active'] as bool,
      readingCount: json['reading_count'] as int? ?? 0,
    );
  }

  Duration? get duration {
    if (endTime == null) return DateTime.now().difference(startTime);
    return endTime!.difference(startTime);
  }

  String get durationString {
    final d = duration;
    if (d == null) return '--';
    final h = d.inHours;
    final m = d.inMinutes % 60;
    final s = d.inSeconds % 60;
    if (h > 0) return '${h}h ${m}m';
    if (m > 0) return '${m}m ${s}s';
    return '${s}s';
  }
}