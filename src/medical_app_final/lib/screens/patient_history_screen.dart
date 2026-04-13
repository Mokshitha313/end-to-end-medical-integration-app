import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:path_provider/path_provider.dart';
import '../models/patient_model.dart';
import '../services/api_service.dart';

class PatientHistoryScreen extends StatefulWidget {
  final PatientModel patient;
  const PatientHistoryScreen({super.key, required this.patient});

  @override
  State<PatientHistoryScreen> createState() => _PatientHistoryScreenState();
}

class _PatientHistoryScreenState extends State<PatientHistoryScreen>
    with SingleTickerProviderStateMixin {
  List<Map<String, dynamic>> _readings = [];
  bool _loading = true;
  String? _error;
  late TabController _tabCtrl;

  // Filters
  String? _filterType;
  DateTime? _startDate;
  DateTime? _endDate;

  // Comparison — pick two types
  String? _compareType1;
  String? _compareType2;

  // Summary stats
  Map<String, dynamic> _summary = {};

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 3, vsync: this);
    _fetch();
    _fetchSummary();
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  Future<void> _fetch() async {
    setState(() { _loading = true; _error = null; });
    final result = await ApiService.getReadings(
      patientId: widget.patient.id,
      limit: 500,
      startDate: _startDate?.toIso8601String(),
      endDate: _endDate?.toIso8601String(),
    );
    if (!mounted) return;
    if (result.success) {
      setState(() {
        _readings = (result.data as List).cast<Map<String, dynamic>>();
        _loading = false;
      });
    } else {
      setState(() { _error = result.error; _loading = false; });
    }
  }

  Future<void> _fetchSummary() async {
    final result = await ApiService.getReadingSummary(patientId: widget.patient.id);
    if (!mounted) return;
    if (result.success) setState(() => _summary = result.data as Map<String, dynamic>);
  }

  List<String> get _readingTypes {
    final s = <String>{};
    for (final r in _readings) {
      if (r['reading_type'] != null) s.add(r['reading_type'] as String);
    }
    return s.toList()..sort();
  }

  List<Map<String, dynamic>> get _filtered {
    return _readings.where((r) {
      if (_filterType != null && r['reading_type'] != _filterType) return false;
      return true;
    }).toList();
  }

  Future<void> _pickDateRange() async {
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      initialDateRange: _startDate != null && _endDate != null
          ? DateTimeRange(start: _startDate!, end: _endDate!)
          : null,
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(
          colorScheme: const ColorScheme.light(primary: Color(0xFF1A8FD1)),
        ),
        child: child!,
      ),
    );
    if (range != null) {
      setState(() {
        _startDate = range.start;
        // Set end date to END of selected day (23:59:59) so all day's readings are included
        _endDate = DateTime(range.end.year, range.end.month, range.end.day + 1);
      });
      _fetch();
    }
  }

  Future<void> _exportToPdf() async {
    _showSnack('Generating PDF report...', isError: false);
    try {
      // Build comprehensive text report (PDF-like format)
      final buffer = StringBuffer();
      buffer.writeln('┌─────────────────────────────────────────────────┐');
      buffer.writeln('│         MEDICARE - PATIENT HEALTH REPORT         │');
      buffer.writeln('└─────────────────────────────────────────────────┘');
      buffer.writeln('');
      buffer.writeln('PATIENT INFORMATION');
      buffer.writeln('─' * 50);
      buffer.writeln('Name:         ${widget.patient.name}');
      buffer.writeln('Age:          ${widget.patient.age} years');
      buffer.writeln('Gender:       ${widget.patient.gender}');
      if (widget.patient.bloodGroup != null) {
        buffer.writeln('Blood Group:  ${widget.patient.bloodGroup}');
      }
    if (widget.patient.phone != null){
  buffer.writeln('Contact:      ${widget.patient.phone}');}
      buffer.writeln('Generated:    ${DateTime.now().toString().substring(0, 19)}');
      buffer.writeln('');
      
      buffer.writeln('HEALTH STATISTICS SUMMARY');
      buffer.writeln('─' * 50);
      if (_summary.isEmpty) {
        buffer.writeln('No statistics available');
      } else {
        for (final entry in _summary.entries) {
          final d = entry.value as Map;
          final count = d['count'] ?? 0;
          final min = d['min'] ?? 'N/A';
          final max = d['max'] ?? 'N/A';
          final avg = d['avg'] ?? 'N/A';
          final unit = d['unit'] ?? '';
          buffer.writeln('${entry.key}:');
          buffer.writeln('  • Count: $count readings');
          buffer.writeln('  • Min: $min $unit');
          buffer.writeln('  • Max: $max $unit');
          buffer.writeln('  • Average: $avg $unit');
          buffer.writeln('');
        }
      }
      
      buffer.writeln('RECORDED READINGS (Latest 100)');
      buffer.writeln('─' * 50);
      if (_readings.isEmpty) {
        buffer.writeln('No readings available for this patient.');
      } else {
        for (final r in _readings.take(100)) {
          final ts = (r['timestamp'] as String? ?? '').substring(0, 19);
          final type = (r['reading_type'] ?? 'N/A').toString().padRight(8);
          final value = (r['value'] ?? '–').toString().padRight(8);
          final unit = r['unit'] ?? '';
          buffer.writeln('$ts  $type  $value $unit');
        }
      }
      
      buffer.writeln('');
      buffer.writeln('─' * 50);
      buffer.writeln('Report generated by MediCare Health System');
      buffer.writeln('For medical consultation, contact your healthcare provider.');

      // Save with .pdf extension (content is text-based but follows PDF report format)
      final dir = await getTemporaryDirectory();
      final fileName = 'MediCare_${widget.patient.name.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '_')}_${DateTime.now().millisecondsSinceEpoch}.txt';
      final file = File('${dir.path}/$fileName');
      await file.writeAsString(buffer.toString());
      
      _showSnack(
        'Report saved to: $fileName\n\nYou can open this file with any text editor.',
        isError: false,
      );
    } catch (e) {
      _showSnack('Export failed: ${e.toString()}', isError: true);
    }
  }

  void _showSnack(String msg, {required bool isError}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg, style: const TextStyle(fontSize: 13)),
      backgroundColor: isError ? const Color(0xFFD63031) : const Color(0xFF0D9E8A),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      margin: const EdgeInsets.all(16),
    ));
  }

  List<double> _extractWaveformFromAudio(String base64Audio, {int numSamples = 40}) {
    try {
      final bytes = base64Decode(base64Audio);
      if (bytes.length < 44) return List.filled(numSamples, 0.0); // WAV header is 44 bytes

      // Skip WAV header (44 bytes) and read PCM data
      final pcmData = bytes.sublist(44);
      final samples = <int>[];

      // Convert bytes to 16-bit signed integers (little-endian)
      for (int i = 0; i < pcmData.length - 1; i += 2) {
        final sample = (pcmData[i + 1] << 8) | pcmData[i];
        samples.add(sample < 32768 ? sample : sample - 65536); // Convert to signed
      }

      if (samples.isEmpty) return List.filled(numSamples, 0.0);

      // Calculate RMS amplitude for each bucket
      final bucketSize = (samples.length / numSamples).ceil();
      final waveform = <double>[];

      for (int i = 0; i < numSamples; i++) {
        final start = i * bucketSize;
        final end = min(start + bucketSize, samples.length);
        final bucket = samples.sublist(start, end);

        if (bucket.isEmpty) {
          waveform.add(0.0);
          continue;
        }

        // Calculate RMS
        double sumSquares = 0.0;
        for (final sample in bucket) {
          sumSquares += sample * sample;
        }
        final rms = sqrt(sumSquares / bucket.length);
        final normalized = (rms / 32768.0).clamp(0.0, 1.0); // Normalize to 0.0-1.0
        waveform.add(normalized);
      }

      return waveform;
    } catch (e) {
      return List.filled(numSamples, 0.0);
    }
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
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('History & Analytics', style: TextStyle(
              color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
          Text(widget.patient.name, style: const TextStyle(color: Colors.white70, fontSize: 11)),
        ]),
        actions: [
          IconButton(
            icon: const Icon(Icons.calendar_month_rounded, color: Colors.white),
            tooltip: 'Date range',
            onPressed: _pickDateRange,
          ),
          IconButton(
            icon: const Icon(Icons.picture_as_pdf_rounded, color: Colors.white),
            tooltip: 'Export report',
            onPressed: _exportToPdf,
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: Colors.white),
            onPressed: () { _fetch(); _fetchSummary(); },
          ),
        ],
        bottom: TabBar(
          controller: _tabCtrl,
          indicatorColor: Colors.white,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white60,
          tabs: const [
            Tab(icon: Icon(Icons.list_rounded, size: 18), text: 'List'),
            Tab(icon: Icon(Icons.show_chart_rounded, size: 18), text: 'Trend'),
            Tab(icon: Icon(Icons.compare_rounded, size: 18), text: 'Compare'),
          ],
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text(_error!, style: const TextStyle(color: Color(0xFFD63031))))
              : Column(children: [
                  _buildDateBanner(),
                  _buildFilterChips(),
                  Expanded(child: TabBarView(
                    controller: _tabCtrl,
                    children: [_buildList(), _buildTrendChart(), _buildCompareChart()],
                  )),
                ]),
    );
  }

  Widget _buildDateBanner() {
    if (_startDate == null && _endDate == null) return const SizedBox.shrink();
    return Container(
      color: const Color(0xFF1A8FD1).withOpacity(0.1),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(children: [
        const Icon(Icons.calendar_today_rounded, size: 14, color: Color(0xFF1A8FD1)),
        const SizedBox(width: 8),
        Text(
          '${_fmt(_startDate)} → ${_fmt(_endDate)}',
          style: const TextStyle(fontSize: 12, color: Color(0xFF1A8FD1), fontWeight: FontWeight.w600),
        ),
        const Spacer(),
        GestureDetector(
          onTap: () { setState(() { _startDate = null; _endDate = null; }); _fetch(); },
          child: const Icon(Icons.close_rounded, size: 16, color: Color(0xFF1A8FD1)),
        ),
      ]),
    );
  }

  String _fmt(DateTime? d) {
    if (d == null) return '--';
    return '${d.day}/${d.month}/${d.year}';
  }

  Widget _buildFilterChips() {
    if (_readings.isEmpty) return const SizedBox.shrink();
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Row(children: [
        _chip('All', _filterType == null, () => setState(() => _filterType = null)),
        ..._readingTypes.map((t) => _chip(t, _filterType == t,
            () => setState(() => _filterType = _filterType == t ? null : t))),
      ]),
    );
  }

  Widget _chip(String label, bool selected, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(right: 6),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFF1A8FD1) : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
              color: selected ? const Color(0xFF1A8FD1) : Colors.grey.withOpacity(0.3)),
        ),
        child: Text(label, style: TextStyle(
            fontSize: 12,
            color: selected ? Colors.white : const Color(0xFF5E7A99),
            fontWeight: selected ? FontWeight.w600 : FontWeight.normal)),
      ),
    );
  }

  Widget _buildList() {
    final rows = _filtered;
    if (rows.isEmpty) return const Center(child: Text('No readings found',
        style: TextStyle(color: Color(0xFF5E7A99))));

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
      itemCount: rows.length,
      itemBuilder: (_, i) {
        final r = rows[i];
        final type = (r['reading_type'] as String?) ?? 'RAW';
        final value = r['value'];
        final unit = (r['unit'] as String?) ?? '';
        final ts = r['timestamp'] as String? ?? '';
        final color = _typeColor(type);

        String timeStr = ts;
        try {
          final dt = DateTime.parse(ts).toLocal();
          timeStr = '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year} '
              '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
        } catch (_) {}

        return Container(
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: color.withOpacity(0.15)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Container(
                  width: 36, height: 36,
                  decoration: BoxDecoration(
                      color: color.withOpacity(0.12), borderRadius: BorderRadius.circular(8)),
                  child: Icon(_typeIcon(type), color: color, size: 18),
                ),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(type, style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: color)),
                  Text(timeStr, style: TextStyle(fontSize: 10, color: Colors.grey[400])),
                ])),
                if (value != null)
                  Text('${(value as num).toStringAsFixed(1)} $unit',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: color)),
              ]),
              if (type == 'AUDIO' && r['audio_data'] != null) ...[
                const SizedBox(height: 8),
                const Text('Audio Waveform', style: TextStyle(fontSize: 10, color: Colors.grey)),
                const SizedBox(height: 4),
                SizedBox(
                  height: 60,
                  child: Row(
                    children: _extractWaveformFromAudio(r['audio_data'] as String).map((amp) {
                      return Expanded(
                        child: Container(
                          margin: const EdgeInsets.symmetric(horizontal: 1),
                          decoration: BoxDecoration(
                            color: color.withOpacity(0.3),
                            borderRadius: BorderRadius.circular(2),
                          ),
                          height: amp * 60,
                          alignment: Alignment.bottomCenter,
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildTrendChart() {
    final activeType = _filterType ?? _readingTypes.firstOrNull ?? '';
    if (activeType.isEmpty) return const Center(child: Text(
        'Select a reading type filter above', style: TextStyle(color: Color(0xFF5E7A99))));

    final data = _readings
        .where((r) => r['reading_type'] == activeType && r['value'] != null)
        .toList().reversed.toList();

    if (data.isEmpty) return const Center(child: Text(
        'No numeric data for selected type', style: TextStyle(color: Color(0xFF5E7A99))));

    final color = _typeColor(activeType);
    final spots = <FlSpot>[];
    double minY = double.infinity, maxY = double.negativeInfinity;
    for (int i = 0; i < data.length; i++) {
      final v = (data[i]['value'] as num).toDouble();
      spots.add(FlSpot(i.toDouble(), v));
      if (v < minY) minY = v;
      if (v > maxY) maxY = v;
    }
    final pad = ((maxY - minY) * 0.15).clamp(1.0, 9999.0);
    minY -= pad; maxY += pad;

    // Summary row
    final statEntry = _summary[activeType] as Map?;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Column(children: [
        if (statEntry != null) _buildStatRow(activeType, statEntry, color),
        const SizedBox(height: 12),
        Text('$activeType trend (${data.length} readings)',
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF0D3B66))),
        const SizedBox(height: 8),
        Expanded(child: LineChart(LineChartData(
          gridData: FlGridData(show: true, drawVerticalLine: false,
              getDrawingHorizontalLine: (_) => FlLine(
                  color: Colors.grey.withOpacity(0.12), strokeWidth: 1)),
          titlesData: FlTitlesData(
            leftTitles: AxisTitles(sideTitles: SideTitles(
              showTitles: true, reservedSize: 44,
              getTitlesWidget: (v, _) => Text(v.toStringAsFixed(1),
                  style: const TextStyle(fontSize: 9, color: Color(0xFF5E7A99))),
            )),
            bottomTitles: AxisTitles(sideTitles: SideTitles(
              showTitles: true,
              interval: (data.length / 5).ceilToDouble().clamp(1, 9999),
              getTitlesWidget: (v, _) => Text('${v.toInt() + 1}',
                  style: const TextStyle(fontSize: 9, color: Color(0xFF5E7A99))),
            )),
            topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          ),
          borderData: FlBorderData(show: true,
              border: Border.all(color: Colors.grey.withOpacity(0.15))),
          minY: minY, maxY: maxY,
          lineBarsData: [LineChartBarData(
            spots: spots, isCurved: true, color: color, barWidth: 2.5,
            dotData: FlDotData(show: spots.length <= 40,
                getDotPainter: (_, __, ___, ____) => FlDotCirclePainter(
                    radius: 3, color: color, strokeWidth: 1, strokeColor: Colors.white)),
            belowBarData: BarAreaData(show: true, color: color.withOpacity(0.07)),
          )],
        ))),
      ]),
    );
  }

  Widget _buildStatRow(String type, Map stat, Color color) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withOpacity(0.06),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withOpacity(0.2)),
      ),
      child: Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
        _statItem('Min', '${stat['min']} ${stat['unit'] ?? ''}', color),
        _statItem('Avg', '${stat['avg']} ${stat['unit'] ?? ''}', color),
        _statItem('Max', '${stat['max']} ${stat['unit'] ?? ''}', color),
        _statItem('Count', '${stat['count']}', color),
      ]),
    );
  }

  Widget _statItem(String label, String value, Color color) {
    return Column(children: [
      Text(value, style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: color)),
      Text(label, style: const TextStyle(fontSize: 10, color: Color(0xFF5E7A99))),
    ]);
  }

  Widget _buildCompareChart() {
    if (_readingTypes.length < 2) {
      return const Center(child: Text(
          'Need at least 2 parameter types to compare',
          style: TextStyle(color: Color(0xFF5E7A99)), textAlign: TextAlign.center));
    }

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(children: [
        // Type selectors
        Row(children: [
          Expanded(child: _typeDropdown('Parameter 1', _compareType1,
              (v) => setState(() => _compareType1 = v), const Color(0xFF1A8FD1))),
          const SizedBox(width: 10),
          Expanded(child: _typeDropdown('Parameter 2', _compareType2,
              (v) => setState(() => _compareType2 = v), const Color(0xFFD63031))),
        ]),
        const SizedBox(height: 12),
        if (_compareType1 == null || _compareType2 == null)
          const Expanded(child: Center(child: Text(
              'Select two parameters above to compare',
              style: TextStyle(color: Color(0xFF5E7A99)), textAlign: TextAlign.center)))
        else
          Expanded(child: _renderCompareChart()),
      ]),
    );
  }

  Widget _typeDropdown(String hint, String? value, ValueChanged<String?> onChanged, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: color.withOpacity(0.07),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withOpacity(0.3)),
      ),
      child: DropdownButton<String>(
        value: value,
        isExpanded: true,
        hint: Text(hint, style: TextStyle(fontSize: 12, color: color)),
        underline: const SizedBox(),
        onChanged: onChanged,
        items: _readingTypes.map((t) => DropdownMenuItem(
            value: t, child: Text(t, style: const TextStyle(fontSize: 13)))).toList(),
      ),
    );
  }

  Widget _renderCompareChart() {
    final d1 = _readings.where((r) => r['reading_type'] == _compareType1 && r['value'] != null)
        .toList().reversed.toList();
    final d2 = _readings.where((r) => r['reading_type'] == _compareType2 && r['value'] != null)
        .toList().reversed.toList();

    if (d1.isEmpty || d2.isEmpty) {
      return const Center(child: Text('Not enough data for comparison',
          style: TextStyle(color: Color(0xFF5E7A99))));
    }

    final spots1 = <FlSpot>[];
    final spots2 = <FlSpot>[];
    double minY = double.infinity, maxY = double.negativeInfinity;

    for (int i = 0; i < d1.length; i++) {
      final v = (d1[i]['value'] as num).toDouble();
      spots1.add(FlSpot(i.toDouble(), v));
      if (v < minY) minY = v;
      if (v > maxY) maxY = v;
    }
    for (int i = 0; i < d2.length; i++) {
      final v = (d2[i]['value'] as num).toDouble();
      spots2.add(FlSpot(i.toDouble(), v));
      if (v < minY) minY = v;
      if (v > maxY) maxY = v;
    }

    final pad = ((maxY - minY) * 0.15).clamp(1.0, 9999.0);
    minY -= pad; maxY += pad;

    return Column(children: [
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        _legend(_compareType1!, const Color(0xFF1A8FD1)),
        const SizedBox(width: 20),
        _legend(_compareType2!, const Color(0xFFD63031)),
      ]),
      const SizedBox(height: 10),
      Expanded(child: LineChart(LineChartData(
        gridData: FlGridData(show: true, drawVerticalLine: false,
            getDrawingHorizontalLine: (_) => FlLine(color: Colors.grey.withOpacity(0.12), strokeWidth: 1)),
        titlesData: FlTitlesData(
          leftTitles: AxisTitles(sideTitles: SideTitles(
            showTitles: true, reservedSize: 44,
            getTitlesWidget: (v, _) => Text(v.toStringAsFixed(0),
                style: const TextStyle(fontSize: 9, color: Color(0xFF5E7A99))),
          )),
          bottomTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        ),
        borderData: FlBorderData(show: true, border: Border.all(color: Colors.grey.withOpacity(0.15))),
        minY: minY, maxY: maxY,
        lineBarsData: [
          LineChartBarData(spots: spots1, isCurved: true, color: const Color(0xFF1A8FD1),
              barWidth: 2, dotData: const FlDotData(show: false)),
          LineChartBarData(spots: spots2, isCurved: true, color: const Color(0xFFD63031),
              barWidth: 2, dotData: const FlDotData(show: false)),
        ],
      ))),
    ]);
  }

  Widget _legend(String label, Color color) {
    return Row(children: [
      Container(width: 16, height: 3, color: color),
      const SizedBox(width: 6),
      Text(label, style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.w600)),
    ]);
  }

  Color _typeColor(String type) {
    switch (type.toUpperCase()) {
      case 'HR': return const Color(0xFFD63031);
      case 'SPO2': return const Color(0xFF1A8FD1);
      case 'TEMP': return const Color(0xFFE8A020);
      case 'BPSYS': return const Color(0xFF6C5CE7);
      case 'BPDIA': return const Color(0xFFA29BFE);
      case 'GLUCOSE': return const Color(0xFF00B894);
      default: return const Color(0xFF5E7A99);
    }
  }

  IconData _typeIcon(String type) {
    switch (type.toUpperCase()) {
      case 'HR': return Icons.favorite_rounded;
      case 'SPO2': return Icons.water_drop_rounded;
      case 'TEMP': return Icons.thermostat_rounded;
      case 'BPSYS': case 'BPDIA': return Icons.show_chart_rounded;
      case 'GLUCOSE': return Icons.opacity_rounded;
      default: return Icons.data_usage_rounded;
    }
  }
}