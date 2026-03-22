import 'package:flutter/material.dart';
import '../models/patient_model.dart';
import '../services/api_service.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Edit Patient Screen — Allow parents to update patient details
// ─────────────────────────────────────────────────────────────────────────────

class EditPatientScreen extends StatefulWidget {
  final PatientModel patient;

  const EditPatientScreen({super.key, required this.patient});

  @override
  State<EditPatientScreen> createState() => _EditPatientScreenState();
}

class _EditPatientScreenState extends State<EditPatientScreen> {
  late TextEditingController _nameCtrl;
  late TextEditingController _ageCtrl;
  late TextEditingController _genderCtrl;
  late TextEditingController _bloodGroupCtrl;
  late TextEditingController _phoneCtrl;
  late TextEditingController _emailCtrl;
  late TextEditingController _addressCtrl;
  late TextEditingController _medicalHistoryCtrl;
  late TextEditingController _allergiesCtrl;
  late TextEditingController _emergencyContactCtrl;

  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.patient.name);
    _ageCtrl = TextEditingController(text: widget.patient.age.toString());
    _genderCtrl = TextEditingController(text: widget.patient.gender);
    _bloodGroupCtrl = TextEditingController(text: widget.patient.bloodGroup ?? '');
    _phoneCtrl = TextEditingController(text: widget.patient.phone ?? '');
    _emailCtrl = TextEditingController(text: widget.patient.email ?? '');
    _addressCtrl = TextEditingController(text: widget.patient.address ?? '');
    _medicalHistoryCtrl =
        TextEditingController(text: widget.patient.medicalHistory ?? '');
    _allergiesCtrl = TextEditingController(text: widget.patient.allergies ?? '');
    _emergencyContactCtrl = TextEditingController(
        text: widget.patient.emergencyContact ?? '');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _ageCtrl.dispose();
    _genderCtrl.dispose();
    _bloodGroupCtrl.dispose();
    _phoneCtrl.dispose();
    _emailCtrl.dispose();
    _addressCtrl.dispose();
    _medicalHistoryCtrl.dispose();
    _allergiesCtrl.dispose();
    _emergencyContactCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveChanges() async {
    if (_nameCtrl.text.isEmpty) {
      setState(() => _error = 'Name cannot be empty');
      return;
    }
    if (_ageCtrl.text.isEmpty) {
      setState(() => _error = 'Age cannot be empty');
      return;
    }

    setState(() { _saving = true; _error = null; });

    try {
      final updatedData = {
        'name': _nameCtrl.text.trim(),
        'age': int.parse(_ageCtrl.text.trim()),
        'gender': _genderCtrl.text.trim().isEmpty ? 'Other' : _genderCtrl.text.trim(),
        'blood_group': _bloodGroupCtrl.text.trim().isEmpty ? null : _bloodGroupCtrl.text.trim(),
        'phone': _phoneCtrl.text.trim().isEmpty ? null : _phoneCtrl.text.trim(),
        'email': _emailCtrl.text.trim().isEmpty ? null : _emailCtrl.text.trim(),
        'address': _addressCtrl.text.trim().isEmpty ? null : _addressCtrl.text.trim(),
        'medical_history': _medicalHistoryCtrl.text.trim().isEmpty ? null : _medicalHistoryCtrl.text.trim(),
        'allergies': _allergiesCtrl.text.trim().isEmpty ? null : _allergiesCtrl.text.trim(),
        'emergency_contact': _emergencyContactCtrl.text.trim().isEmpty ? null : _emergencyContactCtrl.text.trim(),
      };

      final result = await ApiService.updatePatient(widget.patient.id, updatedData);

      if (!mounted) return;
      if (result.success) {
        final updatedPatient = PatientModel.fromJson(result.data ?? {});
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Patient details updated successfully'),
            backgroundColor: Color(0xFF0D9E8A),
            behavior: SnackBarBehavior.floating,
          ),
        );
        Navigator.pop(context, updatedPatient);
      } else {
        setState(() => _error = result.error ?? 'Failed to update patient. Please try again.');
      }
    } catch (e) {
      setState(() => _error = 'Error: ${e.toString()}');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required String label,
    String? hint,
    int maxLines = 1,
    TextInputType keyboardType = TextInputType.text,
    bool readOnly = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: TextField(
        controller: controller,
        maxLines: maxLines,
        keyboardType: keyboardType,
        readOnly: readOnly,
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          labelStyle: const TextStyle(
            color: Color(0xFF5E7A99),
            fontWeight: FontWeight.w500,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: Color(0xFFDDE4EB)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: Color(0xFF1A8FD1), width: 2),
          ),
          filled: false,
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF0F6FC),
      appBar: AppBar(
        backgroundColor: const Color(0xFF1A8FD1),
        elevation: 0,
        title: const Row(
          children: [
            Icon(Icons.edit_rounded, color: Colors.white, size: 22),
            SizedBox(width: 10),
            Text('Edit Patient Details',
                style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 18)),
          ],
        ),
      ),
      body: _saving
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // ── Error message ──────────────────────────────────────
                  if (_error != null)
                    Container(
                      margin: const EdgeInsets.only(bottom: 16),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFD63031).withOpacity(0.1),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFD63031)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.error_rounded,
                              color: Color(0xFFD63031), size: 20),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              _error ?? '',
                              style: const TextStyle(
                                  color: Color(0xFFD63031),
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500),
                            ),
                          ),
                        ],
                      ),
                    ),

                  // ── Basic Information ──────────────────────────────────
                  Container(
                    padding: const EdgeInsets.all(16),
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
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Basic Information',
                          style: TextStyle(
                              fontSize: 14,
                              color: Color(0xFF0D3B66),
                              fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 16),
                        _buildTextField(
                          controller: _nameCtrl,
                          label: 'Patient Name *',
                          hint: 'e.g., John Doe',
                        ),
                        _buildTextField(
                          controller: _ageCtrl,
                          label: 'Age *',
                          hint: 'e.g., 12',
                          keyboardType: TextInputType.number,
                        ),
                        _buildTextField(
                          controller: _genderCtrl,
                          label: 'Gender',
                          hint: 'e.g., Male, Female, Other',
                        ),
                        _buildTextField(
                          controller: _bloodGroupCtrl,
                          label: 'Blood Group',
                          hint: 'e.g., O+, A-, AB+',
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // ── Contact Information ────────────────────────────────
                  Container(
                    padding: const EdgeInsets.all(16),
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
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Contact Information',
                          style: TextStyle(
                              fontSize: 14,
                              color: Color(0xFF0D3B66),
                              fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 16),
                        _buildTextField(
                          controller: _phoneCtrl,
                          label: 'Phone Number',
                          hint: 'e.g., +1 234 567 8900',
                          keyboardType: TextInputType.phone,
                        ),
                        _buildTextField(
                          controller: _emailCtrl,
                          label: 'Email Address',
                          hint: 'e.g., patient@example.com',
                          keyboardType: TextInputType.emailAddress,
                        ),
                        _buildTextField(
                          controller: _addressCtrl,
                          label: 'Address',
                          hint: 'e.g., 123 Main St, City',
                          maxLines: 2,
                        ),
                        _buildTextField(
                          controller: _emergencyContactCtrl,
                          label: 'Emergency Contact',
                          hint: 'Name and phone',
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // ── Medical Information ────────────────────────────────
                  Container(
                    padding: const EdgeInsets.all(16),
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
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Medical Information',
                          style: TextStyle(
                              fontSize: 14,
                              color: Color(0xFF0D3B66),
                              fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 16),
                        _buildTextField(
                          controller: _medicalHistoryCtrl,
                          label: 'Medical History',
                          hint: 'e.g., Asthma, Diabetes',
                          maxLines: 3,
                        ),
                        _buildTextField(
                          controller: _allergiesCtrl,
                          label: 'Allergies',
                          hint: 'e.g., Penicillin, Peanuts',
                          maxLines: 2,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),

                  // ── Action Buttons ─────────────────────────────────────
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: () => Navigator.pop(context),
                          icon: const Icon(Icons.cancel_rounded),
                          label: const Text('Cancel'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFFDDE4EB),
                            foregroundColor: const Color(0xFF5E7A99),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: _saveChanges,
                          icon: const Icon(Icons.save_rounded),
                          label: const Text('Save Changes'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF1A8FD1),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10)),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                ],
              ),
            ),
    );
  }
}
