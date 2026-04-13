import 'package:flutter/material.dart';
import '../models/patient_model.dart';
import '../services/api_service.dart';

/// PatientSelectorScreen — Allows user to select a patient from their list
class PatientSelectorScreen extends StatefulWidget {
  final String title;
  final bool allowNoPatientSelection;
  final String noPatientTitle;
  final String noPatientSubtitle;

  const PatientSelectorScreen({
    super.key,
    this.title = 'Select Patient',
    this.allowNoPatientSelection = false,
    this.noPatientTitle = 'No Patient Selected',
    this.noPatientSubtitle = 'Record audio without assigning to a patient',
  });

  @override
  State<PatientSelectorScreen> createState() => _PatientSelectorScreenState();
}

class _PatientSelectorScreenState extends State<PatientSelectorScreen> {
  List<PatientModel> _patients = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _fetchPatients();
  }

  Future<void> _fetchPatients() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final result = await ApiService.getPatients();
    if (!mounted) return;
    if (result.success) {
      final rawList = result.data ?? [];
      final patients = rawList
          .map((p) => PatientModel.fromJson(p as Map<String, dynamic>))
          .toList();
      setState(() {
        _patients = patients;
        _loading = false;
      });
    } else {
      setState(() {
        _error = result.error ?? 'Failed to load patients';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF0F6FC),
      appBar: AppBar(
        backgroundColor: const Color(0xFF1A8FD1),
        elevation: 0,
        title: Text(widget.title),
        centerTitle: true,
      ),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF1A8FD1)),
              ),
            )
          : _error != null
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.error_outline,
                          color: Color(0xFFD63031), size: 48),
                      const SizedBox(height: 16),
                      Text(_error!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              color: Color(0xFF5E7A99), fontSize: 16)),
                      const SizedBox(height: 24),
                      ElevatedButton.icon(
                        onPressed: _fetchPatients,
                        icon: const Icon(Icons.refresh),
                        label: const Text('Retry'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF1A8FD1),
                          foregroundColor: Colors.white,
                        ),
                      ),
                    ],
                  ),
                )
              : _patients.isEmpty
                  ? widget.allowNoPatientSelection
                      ? SingleChildScrollView(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Container(
                                margin: const EdgeInsets.only(bottom: 12),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(12),
                                  boxShadow: [
                                    BoxShadow(
                                        color: const Color(0xFF1A8FD1)
                                            .withOpacity(0.08),
                                        blurRadius: 12,
                                        offset: const Offset(0, 4)),
                                  ],
                                ),
                                child: Material(
                                  color: Colors.transparent,
                                  child: InkWell(
                                    onTap: () => Navigator.pop(context, null),
                                    borderRadius: BorderRadius.circular(12),
                                    child: Padding(
                                      padding: const EdgeInsets.all(16),
                                      child: Row(
                                        children: [
                                          CircleAvatar(
                                            backgroundColor:
                                                const Color(0xFF1A8FD1)
                                                    .withOpacity(0.1),
                                            child: const Icon(
                                                Icons.person_off_rounded,
                                                color: Color(0xFF1A8FD1)),
                                          ),
                                          const SizedBox(width: 16),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(widget.noPatientTitle,
                                                    style: const TextStyle(
                                                        fontWeight:
                                                            FontWeight.w600,
                                                        color:
                                                            Color(0xFF0D3B66))),
                                                const SizedBox(height: 4),
                                                Text(widget.noPatientSubtitle,
                                                    style: const TextStyle(
                                                        color:
                                                            Color(0xFF5E7A99),
                                                        fontSize: 12)),
                                              ],
                                            ),
                                          ),
                                          const Icon(
                                              Icons.arrow_forward_ios_rounded,
                                              color: Color(0xFF5E7A99),
                                              size: 16),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 24),
                              const Text(
                                'No patients exist yet. You can still continue without selecting a patient.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                    color: Color(0xFF5E7A99), fontSize: 14),
                              ),
                              const SizedBox(height: 24),
                              ElevatedButton.icon(
                                onPressed: () => Navigator.pop(context, null),
                                icon: const Icon(Icons.arrow_back),
                                label: const Text('Go Back'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF0D9E8A),
                                  foregroundColor: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        )
                      : Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(Icons.person_off_rounded,
                                  color: Color(0xFF5E7A99), size: 48),
                              const SizedBox(height: 16),
                              const Text('No patients found',
                                  style: TextStyle(
                                      color: Color(0xFF5E7A99), fontSize: 16)),
                              const SizedBox(height: 24),
                              ElevatedButton.icon(
                                onPressed: () => Navigator.pop(context, null),
                                icon: const Icon(Icons.arrow_back),
                                label: const Text('Go Back'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF0D9E8A),
                                  foregroundColor: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        )
                  : ListView.builder(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 16),
                      itemCount: _patients.length + (widget.allowNoPatientSelection ? 1 : 0),
                      itemBuilder: (ctx, idx) {
                        // Add the optional "no patient" card at the top when allowed.
                        if (widget.allowNoPatientSelection && idx == 0) {
                          return Container(
                            margin: const EdgeInsets.only(bottom: 12),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(12),
                              boxShadow: [
                                BoxShadow(
                                    color: const Color(0xFF1A8FD1)
                                        .withOpacity(0.08),
                                    blurRadius: 12,
                                    offset: const Offset(0, 4)),
                              ],
                            ),
                            child: Material(
                              color: Colors.transparent,
                              child: InkWell(
                                onTap: () => Navigator.pop(context, null),
                                borderRadius: BorderRadius.circular(12),
                                child: Padding(
                                  padding: const EdgeInsets.all(16),
                                  child: Row(
                                    children: [
                                      CircleAvatar(
                                        backgroundColor: const Color(0xFF1A8FD1).withOpacity(0.1),
                                        child: const Icon(Icons.person_off_rounded, color: Color(0xFF1A8FD1)),
                                      ),
                                      const SizedBox(width: 16),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(widget.noPatientTitle,
                                                style: const TextStyle(
                                                    fontWeight: FontWeight.w600,
                                                    color: Color(0xFF0D3B66))),
                                            const SizedBox(height: 4),
                                            Text(widget.noPatientSubtitle,
                                                style: const TextStyle(
                                                    color: Color(0xFF5E7A99), fontSize: 12)),
                                          ],
                                        ),
                                      ),
                                      const Icon(Icons.arrow_forward_ios_rounded,
                                          color: Color(0xFF5E7A99), size: 16),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        }

                        final patient = _patients[idx - (widget.allowNoPatientSelection ? 1 : 0)];
                        return Container(
                          margin: const EdgeInsets.only(bottom: 12),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            boxShadow: [
                              BoxShadow(
                                  color: const Color(0xFF1A8FD1)
                                      .withOpacity(0.08),
                                  blurRadius: 12,
                                  offset: const Offset(0, 4)),
                            ],
                          ),
                          child: Material(
                            color: Colors.transparent,
                            child: InkWell(
                              onTap: () =>
                                  Navigator.pop(context, patient),
                              borderRadius: BorderRadius.circular(12),
                              child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: Row(
                                  children: [
                                    CircleAvatar(
                                      radius: 24,
                                      backgroundColor:
                                          const Color(0xFF1A8FD1)
                                              .withOpacity(0.15),
                                      child: Text(
                                        patient.name.isNotEmpty
                                            ? patient.name[0]
                                                .toUpperCase()
                                            : '?',
                                        style: const TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFF1A8FD1),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 16),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            patient.name,
                                            style: const TextStyle(
                                              fontSize: 16,
                                              fontWeight: FontWeight.w600,
                                              color: Color(0xFF0D3B66),
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            '${patient.age} yrs • ${patient.gender}',
                                            style: const TextStyle(
                                              fontSize: 12,
                                              color: Color(0xFF5E7A99),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const Icon(
                                      Icons.arrow_forward_ios_rounded,
                                      size: 16,
                                      color: Color(0xFF1A8FD1),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
    );
  }
}
