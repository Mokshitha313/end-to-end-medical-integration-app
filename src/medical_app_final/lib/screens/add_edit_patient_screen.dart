import 'package:flutter/material.dart';
import '../models/patient_model.dart';
import '../services/api_service.dart';

class AddEditPatientScreen extends StatefulWidget {
  final PatientModel? patient; // null = add mode

  const AddEditPatientScreen({super.key, this.patient});

  @override
  State<AddEditPatientScreen> createState() => _AddEditPatientScreenState();
}

class _AddEditPatientScreenState extends State<AddEditPatientScreen> {
  final _formKey = GlobalKey<FormState>();
  bool _saving = false;

  // Controllers
  late TextEditingController _name;
  late TextEditingController _age;
  late TextEditingController _phone;
  late TextEditingController _email;
  late TextEditingController _address;
  late TextEditingController _medicalHistory;
  late TextEditingController _allergies;
  late TextEditingController _emergencyContact;

  String _gender = 'Male';
  String? _bloodGroup;

  final _bloodGroups = ['A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-'];
  final _genders = ['Male', 'Female', 'Other'];

  bool get _isEdit => widget.patient != null;

  @override
  void initState() {
    super.initState();
    final p = widget.patient;
    _name = TextEditingController(text: p?.name ?? '');
    _age = TextEditingController(text: p != null ? '${p.age}' : '');
    _phone = TextEditingController(text: p?.phone ?? '');
    _email = TextEditingController(text: p?.email ?? '');
    _address = TextEditingController(text: p?.address ?? '');
    _medicalHistory = TextEditingController(text: p?.medicalHistory ?? '');
    _allergies = TextEditingController(text: p?.allergies ?? '');
    _emergencyContact = TextEditingController(text: p?.emergencyContact ?? '');
    _gender = p?.gender ?? 'Male';
    _bloodGroup = p?.bloodGroup;
  }

  @override
  void dispose() {
    for (final c in [_name, _age, _phone, _email, _address,
      _medicalHistory, _allergies, _emergencyContact]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);

    final body = {
      'name': _name.text.trim(),
      'age': int.parse(_age.text.trim()),
      'gender': _gender,
      if (_bloodGroup != null) 'blood_group': _bloodGroup,
      if (_phone.text.trim().isNotEmpty) 'phone': _phone.text.trim(),
      if (_email.text.trim().isNotEmpty) 'email': _email.text.trim(),
      if (_address.text.trim().isNotEmpty) 'address': _address.text.trim(),
      if (_medicalHistory.text.trim().isNotEmpty) 'medical_history': _medicalHistory.text.trim(),
      if (_allergies.text.trim().isNotEmpty) 'allergies': _allergies.text.trim(),
      if (_emergencyContact.text.trim().isNotEmpty) 'emergency_contact': _emergencyContact.text.trim(),
    };

    dynamic result;
    if (_isEdit) {
      result = await ApiService.updatePatient(widget.patient!.id, body);
    } else {
      result = await ApiService.createPatient(body);
    }

    if (!mounted) return;
    setState(() => _saving = false);

    if (result.success) {
      _showSnack(_isEdit ? 'Patient updated!' : 'Patient added!', isError: false);
      await Future.delayed(const Duration(milliseconds: 600));
      if (mounted) {
        final patient = PatientModel.fromJson(result.data as Map<String, dynamic>);
        Navigator.pop(context, patient);
      }
    } else {
      _showSnack(result.error ?? 'Failed to save patient', isError: true);
    }
  }

  void _showSnack(String msg, {required bool isError}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: isError ? const Color(0xFFD63031) : const Color(0xFF0D9E8A),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      margin: const EdgeInsets.all(16),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF0F6FC),
      appBar: AppBar(
        backgroundColor: const Color(0xFF1A8FD1),
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          _isEdit ? 'Edit Patient' : 'Add Patient',
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(width: 20, height: 20,
                    child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                : const Text('SAVE', style: TextStyle(
                    color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15)),
          ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(children: [
            _section('Basic Information', [
              _field(_name, 'Full Name', Icons.person_outline, required: true,
                  validator: (v) => v == null || v.trim().isEmpty ? 'Name is required' : null),
              _row([
                Expanded(child: _field(_age, 'Age', Icons.cake_outlined,
                    keyboardType: TextInputType.number, required: true,
                    validator: (v) {
                      if (v == null || v.isEmpty) return 'Required';
                      final n = int.tryParse(v);
                      if (n == null || n < 0 || n > 150) return 'Invalid age';
                      return null;
                    })),
                const SizedBox(width: 12),
                Expanded(child: _dropdownField('Gender', _genders, _gender,
                    (v) => setState(() => _gender = v!), Icons.wc_rounded)),
              ]),
              _dropdownField('Blood Group', _bloodGroups, _bloodGroup,
                  (v) => setState(() => _bloodGroup = v), Icons.bloodtype_rounded,
                  nullable: true),
            ]),
            const SizedBox(height: 16),
            _section('Contact Details', [
              _field(_phone, 'Phone Number', Icons.phone_outlined,
                  keyboardType: TextInputType.phone),
              _field(_email, 'Email Address', Icons.email_outlined,
                  keyboardType: TextInputType.emailAddress),
              _field(_address, 'Address', Icons.location_on_outlined,
                  maxLines: 2),
            ]),
            const SizedBox(height: 16),
            _section('Medical Information', [
              _field(_medicalHistory, 'Medical History', Icons.medical_information_outlined,
                  maxLines: 3, hint: 'e.g. Diabetes, Hypertension...'),
              _field(_allergies, 'Allergies', Icons.warning_amber_rounded,
                  maxLines: 2, hint: 'e.g. Penicillin, Peanuts...'),
              _field(_emergencyContact, 'Emergency Contact', Icons.emergency_rounded,
                  hint: 'Name & Phone number'),
            ]),
            const SizedBox(height: 80),
          ]),
        ),
      ),
    );
  }

  Widget _section(String title, List<Widget> children) {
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
        const SizedBox(height: 14),
        ...children.map((w) => Padding(padding: const EdgeInsets.only(bottom: 12), child: w)),
      ]),
    );
  }

  Widget _field(
    TextEditingController ctrl,
    String label,
    IconData icon, {
    TextInputType? keyboardType,
    bool required = false,
    int maxLines = 1,
    String? hint,
    String? Function(String?)? validator,
  }) {
    return TextFormField(
      controller: ctrl,
      keyboardType: keyboardType,
      maxLines: maxLines,
      validator: validator,
      style: const TextStyle(color: Color(0xFF0D3B66), fontSize: 14),
      decoration: InputDecoration(
        labelText: label + (required ? ' *' : ''),
        hintText: hint,
        labelStyle: const TextStyle(color: Color(0xFF5E7A99), fontSize: 13),
        prefixIcon: Icon(icon, color: const Color(0xFF1A8FD1), size: 18),
        filled: true,
        fillColor: const Color(0xFFF0F6FC),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: Color(0xFF1A8FD1), width: 1.5)),
        errorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: Color(0xFFD63031))),
        contentPadding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
      ),
    );
  }

  Widget _dropdownField(
    String label,
    List<String> items,
    String? value,
    ValueChanged<String?> onChanged,
    IconData icon, {
    bool nullable = false,
  }) {
    return DropdownButtonFormField<String>(
      value: value,
      onChanged: onChanged,
      style: const TextStyle(color: Color(0xFF0D3B66), fontSize: 14),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(color: Color(0xFF5E7A99), fontSize: 13),
        prefixIcon: Icon(icon, color: const Color(0xFF1A8FD1), size: 18),
        filled: true,
        fillColor: const Color(0xFFF0F6FC),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: Color(0xFF1A8FD1), width: 1.5)),
        contentPadding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
      ),
      items: [
        if (nullable) const DropdownMenuItem(value: null, child: Text('Not specified')),
        ...items.map((s) => DropdownMenuItem(value: s, child: Text(s))),
      ],
    );
  }

  Widget _row(List<Widget> children) {
    return Row(children: children);
  }
}