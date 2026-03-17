class PatientModel {
  final String id;
  final String userId;
  final String name;
  final int age;
  final String gender;
  final String? bloodGroup;
  final String? phone;
  final String? email;
  final String? address;
  final String? medicalHistory;
  final String? allergies;
  final String? emergencyContact;
  final DateTime? createdAt;

  const PatientModel({
    required this.id,
    required this.userId,
    required this.name,
    required this.age,
    required this.gender,
    this.bloodGroup,
    this.phone,
    this.email,
    this.address,
    this.medicalHistory,
    this.allergies,
    this.emergencyContact,
    this.createdAt,
  });

  factory PatientModel.fromJson(Map<String, dynamic> json) {
    return PatientModel(
      id: (json['id'] ?? '').toString(),
      userId: (json['user_id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      age: (json['age'] as num?)?.toInt() ?? 0,
      gender: (json['gender'] ?? '').toString(),
      bloodGroup: json['blood_group'] as String?,
      phone: json['phone'] as String?,
      email: json['email'] as String?,
      address: json['address'] as String?,
      medicalHistory: json['medical_history'] as String?,
      allergies: json['allergies'] as String?,
      emergencyContact: json['emergency_contact'] as String?,
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString())
          : null,
    );
  }

  String get initials {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }
}