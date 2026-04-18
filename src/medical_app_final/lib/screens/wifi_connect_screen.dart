import 'dart:async';

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:wifi_scan/wifi_scan.dart';
import 'package:wifi_iot/wifi_iot.dart';

import '../models/wifi_device_model.dart';
import '../services/device_connection_service.dart';
import '../main.dart' show DashboardPage;

const _kDefaultPort = 80;

class WifiConnectScreen extends StatefulWidget {
  final String? initialSsid;
  const WifiConnectScreen({super.key, this.initialSsid});

  @override
  State<WifiConnectScreen> createState() => _WifiConnectScreenState();
}

class _WifiConnectScreenState extends State<WifiConnectScreen> {
  List<WiFiAccessPoint> _results = [];
  bool _isScanning = false;
  bool _isConnecting = false;
  String? _connectingTo;
  String? _error;
  List<SavedDeviceInfo> _savedWifi = [];

  @override
  void initState() {
    super.initState();
    _loadSavedDevices();
    _startScan();
    if (widget.initialSsid != null && widget.initialSsid!.isNotEmpty) {
      Future.microtask(() => _connectToSsid(widget.initialSsid!));
    }
  }

  void _loadSavedDevices() {
    setState(() {
      _savedWifi = DeviceConnectionService.instance.savedWifiDevices;
    });
  }

  Future<bool> _ensurePermissions() async {
    final loc = await Permission.locationWhenInUse.request();
    return loc.isGranted;
  }

  Future<void> _startScan() async {
    if (_isScanning) return;
    final ok = await _ensurePermissions();
    if (!ok) {
      if (mounted) setState(() => _error = 'Location permission required to scan WiFi.');
      return;
    }
    setState(() { _isScanning = true; _error = null; _results = []; });

    try {
      final canScan = await WiFiScan.instance.canStartScan();
      if (canScan != CanStartScan.yes) {
        if (mounted) setState(() {
          _error = 'WiFi scanning unavailable.';
          _isScanning = false;
        });
        return;
      }
      await WiFiScan.instance.startScan();
      await Future.delayed(const Duration(seconds: 3));
      final canGet = await WiFiScan.instance.canGetScannedResults();
      if (canGet == CanGetScannedResults.yes) {
        final results = await WiFiScan.instance.getScannedResults();
        if (mounted) {
          final filtered = results
              .where((ap) => ap.ssid.isNotEmpty && _isMedical(ap.ssid))
              .toList();
          filtered.sort((a, b) => b.level.compareTo(a.level));
          setState(() => _results = filtered);
        }
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'Scan error: $e');
    } finally {
      if (mounted) setState(() => _isScanning = false);
    }
  }

  bool _isMedical(String ssid) {
    final s = ssid.toLowerCase();
    return s.contains('esp32') || s.contains('esp') || s.contains('medicare') ||
        s.contains('medico') || s.contains('medic') || s.contains('arduino') ||
        s.contains('audio') || s.contains('sensor') || s.contains('device');
  }

  Future<void> _connectToSsid(String ssid) async {
    final password = await _askPassword(ssid);
    if (password == null) return;

    setState(() {
      _isConnecting = true;
      _connectingTo = ssid;
      _error = null;
    });

    try {
      final joined = await WiFiForIoTPlugin.connect(
        ssid,
        password: password,
        security: password.isNotEmpty ? NetworkSecurity.WPA : NetworkSecurity.NONE,
        joinOnce: false,
        withInternet: false,
      );

      if (!mounted) return;
      if (!joined) {
        setState(() {
          _error = 'Could not join "$ssid". Check the password.';
          _isConnecting = false;
          _connectingTo = null;
        });
        return;
      }

      final device = WifiDeviceModel(name: ssid, ip: '', port: _kDefaultPort);
      await DeviceConnectionService.instance.registerWifiConnection(device);
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const DashboardPage()),
        (route) => false,
      );
    } catch (e) {
      if (mounted) setState(() {
        _error = 'Error: $e';
        _isConnecting = false;
        _connectingTo = null;
      });
    }
  }

  Future<String?> _askPassword(String ssid) async {
    final ctrl = TextEditingController();
    bool obscure = true;
    return showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text('Join "$ssid"'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text(
                'Enter password or leave blank to connect to an open network.',
                style: TextStyle(fontSize: 12, color: Color(0xFF5E7A99)),
              ),
            ),
            TextField(
              controller: ctrl,
              obscureText: obscure,
              decoration: InputDecoration(
                labelText: 'Password',
                suffixIcon: IconButton(
                  icon: Icon(obscure ? Icons.visibility_off : Icons.visibility),
                  onPressed: () => setS(() => obscure = !obscure),
                ),
              ),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('Join')),
          ],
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
        iconTheme: const IconThemeData(color: Colors.white),
        title: const Text(
          'Connect via WiFi',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (_isConnecting)
              _banner('Joining "$_connectingTo"…', const Color(0xFF0D9E8A), showSpinner: true),
            if (_error != null) _banner(_error!, const Color(0xFFD63031)),
            if (_savedWifi.isNotEmpty) _buildSavedDevicesSection(),
            Expanded(
              child: _results.isNotEmpty ? _buildScanResults() : _buildEmptyState(),
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _isScanning ? null : _startScan,
        icon: const Icon(Icons.refresh_rounded),
        label: Text(_isScanning ? 'Scanning...' : 'Rescan'),
        backgroundColor: const Color(0xFF1A8FD1),
        foregroundColor: Colors.white,
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
    );
  }

  Widget _buildSavedDevicesSection() {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF1A8FD1).withOpacity(0.08),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Saved WiFi devices',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Color(0xFF0D3B66)),
          ),
          const SizedBox(height: 12),
          ..._savedWifi.map((saved) {
            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              child: Material(
                color: const Color(0xFFF7FBFD),
                borderRadius: BorderRadius.circular(12),
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  leading: const Icon(Icons.wifi_rounded, color: Color(0xFF1A8FD1)),
                  title: Text(saved.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: const Text('Tap to reconnect', style: TextStyle(color: Color(0xFF5E7A99))),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline, color: Color(0xFF1A8FD1)),
                    onPressed: () async {
                      await DeviceConnectionService.instance.forgetSavedDevice(saved.id, saved.type);
                      if (!mounted) return;
                      _loadSavedDevices();
                    },
                    tooltip: 'Forget device',
                  ),
                  onTap: () => _connectToSsid(saved.name),
                ),
              ),
            );
          }).toList(),
        ],
      ),
    );
  }

  Widget _buildScanResults() {
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
      itemCount: _results.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final ap = _results[index];
        return _buildNetworkTile(ap);
      },
    );
  }

  Widget _buildNetworkTile(WiFiAccessPoint ap) {
    final ssid = ap.ssid.isNotEmpty ? ap.ssid : '(Hidden)';

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        leading: Icon(
          ap.level >= -50 ? Icons.wifi_rounded : ap.level >= -70 ? Icons.wifi_2_bar_rounded : Icons.wifi_1_bar_rounded,
          color: const Color(0xFF1A8FD1),
          size: 28,
        ),
        title: Text(ssid, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(
          'Signal: ${ap.level} dBm',
          style: const TextStyle(color: Color(0xFF5E7A99)),
        ),
        trailing: ElevatedButton(
          onPressed: () => _connectToSsid(ap.ssid),
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF1A8FD1),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          child: const Text('Connect'),
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.wifi_off_rounded, size: 64, color: Colors.grey[300]),
            const SizedBox(height: 16),
            Text(
              _isScanning ? 'Scanning WiFi networks...' : 'No medical WiFi networks found.',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: Colors.grey[600]),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            const Text(
              'Only networks matching your device name are shown.',
              style: TextStyle(fontSize: 14, color: Color(0xFF5E7A99)),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: _isScanning ? null : _startScan,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Scan Again'),
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF1A8FD1), foregroundColor: Colors.white),
            ),
          ],
        ),
      ),
    );
  }

  Widget _banner(String text, Color color, {bool showSpinner = false}) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: color.withOpacity(0.10),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withOpacity(0.3)),
      ),
      child: Row(children: [
        if (showSpinner)
          SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: color))
        else
          Icon(Icons.info_outline_rounded, color: color, size: 18),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: TextStyle(color: color, fontSize: 13))),
      ]),
    );
  }
}
