import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:wifi_scan/wifi_scan.dart';
import 'package:wifi_iot/wifi_iot.dart';

import '../models/wifi_device_model.dart';
import '../services/device_connection_service.dart';
import '../services/wifi_connection_service.dart';
import '../main.dart' show DashboardPage;

const _kDefaultPort = 80;

// ─────────────────────────────────────────────────────────────────────────────
// Entry screen with two tabs: Scan WiFi  |  Phone Hotspot
// ─────────────────────────────────────────────────────────────────────────────

class WifiConnectScreen extends StatelessWidget {
  const WifiConnectScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: const Color(0xFFF0F6FC),
        appBar: AppBar(
          backgroundColor: const Color(0xFF1A8FD1),
          iconTheme: const IconThemeData(color: Colors.white),
          title: const Text(
            'Connect via WiFi',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
          ),
          bottom: const TabBar(
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white60,
            indicatorColor: Colors.white,
            tabs: [
              Tab(icon: Icon(Icons.wifi_rounded),       text: 'Scan WiFi'),
              Tab(icon: Icon(Icons.phone_android_rounded), text: 'Phone Hotspot'),
            ],
          ),
        ),
        body: const TabBarView(
          children: [
            _ScanWifiTab(),
            _HotspotTab(),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// TAB 1 — Scan & join a WiFi network
// ─────────────────────────────────────────────────────────────────────────────

class _ScanWifiTab extends StatefulWidget {
  const _ScanWifiTab();
  @override
  State<_ScanWifiTab> createState() => _ScanWifiTabState();
}

class _ScanWifiTabState extends State<_ScanWifiTab> {
  List<WiFiAccessPoint> _results = [];
  bool _isScanning   = false;
  bool _isConnecting = false;
  String? _connectingTo;
  String? _error;

  @override
  void initState() {
    super.initState();
    _startScan();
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
    setState(() { _isScanning = true; _error = null; });
    try {
      final canScan = await WiFiScan.instance.canStartScan();
      if (canScan != CanStartScan.yes) {
        setState(() { _error = 'WiFi scanning unavailable.'; _isScanning = false; });
        return;
      }
      await WiFiScan.instance.startScan();
      await Future.delayed(const Duration(seconds: 3));
      final canGet = await WiFiScan.instance.canGetScannedResults();
      if (canGet == CanGetScannedResults.yes) {
        final results = await WiFiScan.instance.getScannedResults();
        if (mounted) {
          results.sort((a, b) {
            final aM = _isMedical(a.ssid), bM = _isMedical(b.ssid);
            if (aM && !bM) return -1;
            if (!aM && bM) return 1;
            return b.level.compareTo(a.level);
          });
          setState(() => _results = results);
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
    return s.contains('esp32') || s.contains('medicare') ||
           s.contains('medico') || s.contains('medic') ||
           s.contains('arduino') || s.contains('audio');
  }

  bool _isSecured(WiFiAccessPoint ap) {
    final c = ap.capabilities.toUpperCase();
    return c.contains('WPA') || c.contains('WEP');
  }

  Future<void> _connectToNetwork(WiFiAccessPoint ap) async {
    final ssid = ap.ssid;
    if (ssid.isEmpty) return;

    final password = await _askPassword(ssid, secured: _isSecured(ap));
    if (password == null) return;

    setState(() { _isConnecting = true; _connectingTo = ssid; _error = null; });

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
          _isConnecting = false; _connectingTo = null;
        });
        return;
      }

      final device = WifiDeviceModel(name: ssid, ip: '', port: 0);
      await DeviceConnectionService.instance.registerWifiConnection(device);
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const DashboardPage()),
        (route) => false,
      );
    } catch (e) {
      if (mounted) setState(() { _error = 'Error: $e'; _isConnecting = false; _connectingTo = null; });
    }
  }

  Future<String?> _askPassword(String ssid, {required bool secured}) async {
    final ctrl = TextEditingController();
    bool obscure = true;
    return showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text('Join "$ssid"'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            if (!secured)
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text('Open network — leave blank to connect.',
                    style: TextStyle(fontSize: 12, color: Color(0xFF5E7A99))),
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
    return Column(children: [
      if (_isConnecting)
        _banner('Joining "$_connectingTo"…', const Color(0xFF0D9E8A), showSpinner: true),
      if (_error != null)
        _banner(_error!, const Color(0xFFD63031)),
      if (_results.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
          child: Row(children: [
            Text('${_results.length} networks',
                style: const TextStyle(fontSize: 12, color: Color(0xFF5E7A99), fontWeight: FontWeight.w600)),
            if (_isScanning) ...[
              const SizedBox(width: 8),
              const SizedBox(width: 11, height: 11,
                  child: CircularProgressIndicator(strokeWidth: 1.8, color: Color(0xFF1A8FD1))),
            ],
            const Spacer(),
            TextButton.icon(
              onPressed: _isScanning ? null : _startScan,
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: const Text('Rescan', style: TextStyle(fontSize: 12)),
            ),
          ]),
        ),
      if (_isScanning && _results.isEmpty)
        const Expanded(child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
          CircularProgressIndicator(color: Color(0xFF1A8FD1)),
          SizedBox(height: 14),
          Text('Scanning…', style: TextStyle(color: Color(0xFF5E7A99))),
        ])))
      else if (_results.isEmpty)
        Expanded(child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.wifi_off_rounded, size: 52, color: Color(0xFFB0BEC5)),
          const SizedBox(height: 12),
          const Text('No networks found.', style: TextStyle(color: Color(0xFF5E7A99))),
          const SizedBox(height: 8),
          ElevatedButton.icon(
            onPressed: _startScan,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Scan Again'),
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF1A8FD1), foregroundColor: Colors.white),
          ),
        ])))
      else
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            itemCount: _results.length,
            itemBuilder: (_, i) => _buildTile(_results[i]),
          ),
        ),
    ]);
  }

  Widget _buildTile(WiFiAccessPoint ap) {
    final isMedical = _isMedical(ap.ssid);
    final secured   = _isSecured(ap);
    final isThis    = _connectingTo == ap.ssid && _isConnecting;
    final ssid      = ap.ssid.isNotEmpty ? ap.ssid : '(Hidden)';

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: isMedical ? Border.all(color: const Color(0xFF0D9E8A).withValues(alpha: 0.5), width: 1.4) : null,
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 6, offset: const Offset(0, 2))],
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        leading: Icon(
          ap.level >= -50 ? Icons.wifi_rounded : ap.level >= -70 ? Icons.wifi_2_bar_rounded : Icons.wifi_1_bar_rounded,
          color: isMedical ? const Color(0xFF0D9E8A) : const Color(0xFF1A8FD1),
          size: 28,
        ),
        title: Row(children: [
          Expanded(child: Text(ssid, style: TextStyle(
              fontWeight: isMedical ? FontWeight.bold : FontWeight.w500,
              color: const Color(0xFF0D3B66)))),
          if (secured) const Icon(Icons.lock_rounded, size: 14, color: Color(0xFF5E7A99)),
        ]),
        subtitle: Row(children: [
          if (isMedical)
            Container(
              margin: const EdgeInsets.only(right: 6),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                  color: const Color(0xFF0D9E8A).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(4)),
              child: const Text('Medical Device',
                  style: TextStyle(fontSize: 10, color: Color(0xFF0D9E8A), fontWeight: FontWeight.bold)),
            ),
          Text(ap.level >= -50 ? 'Excellent' : ap.level >= -65 ? 'Good' : ap.level >= -80 ? 'Fair' : 'Weak',
              style: const TextStyle(fontSize: 12, color: Color(0xFF5E7A99))),
        ]),
        trailing: isThis
            ? const SizedBox(width: 20, height: 20,
                child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF0D9E8A)))
            : const Icon(Icons.chevron_right_rounded, color: Color(0xFF5E7A99)),
        onTap: (_isConnecting || ap.ssid.isEmpty) ? null : () => _connectToNetwork(ap),
      ),
    );
  }

  Widget _banner(String msg, Color color, {bool showSpinner = false}) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.3))),
      child: Row(children: [
        if (showSpinner)
          SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: color))
        else
          Icon(Icons.info_outline_rounded, color: color, size: 18),
        const SizedBox(width: 10),
        Expanded(child: Text(msg, style: TextStyle(color: color, fontSize: 13))),
      ]),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// TAB 2 — Phone Hotspot mode: scan subnet for ESP32
// ─────────────────────────────────────────────────────────────────────────────

class _HotspotTab extends StatelessWidget {
  const _HotspotTab();

  Future<void> _connect(BuildContext context) async {
    final device = WifiDeviceModel(name: 'Phone Hotspot', ip: '', port: 0);
    await DeviceConnectionService.instance.registerWifiConnection(device);
    if (!context.mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const DashboardPage()),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ── Info card ────────────────────────────────────────────────────
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: const Color(0xFF1A8FD1).withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFF1A8FD1).withValues(alpha: 0.25)),
            ),
            child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(Icons.phone_android_rounded, color: Color(0xFF1A8FD1), size: 22),
                SizedBox(width: 10),
                Text('Phone Hotspot Mode',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Color(0xFF0D3B66))),
              ]),
              SizedBox(height: 10),
              Text(
                '1. Turn on your phone\'s Mobile Hotspot\n'
                '2. Make sure your device is on the same network\n'
                '3. Tap Connect with Hotspot below',
                style: TextStyle(fontSize: 13, color: Color(0xFF5E7A99), height: 1.7),
              ),
            ]),
          ),

          const Spacer(),

          // ── WiFi icon ────────────────────────────────────────────────────
          const Icon(Icons.wifi_tethering_rounded, size: 90, color: Color(0xFF1A8FD1)),
          const SizedBox(height: 16),
          const Text(
            'Connect via your phone\'s hotspot',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: Color(0xFF0D3B66)),
          ),
          const SizedBox(height: 6),
          const Text(
            'No scanning needed — just tap below.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: Color(0xFF5E7A99)),
          ),

          const Spacer(),

          // ── Connect button ───────────────────────────────────────────────
          ElevatedButton.icon(
            onPressed: () => _connect(context),
            icon: const Icon(Icons.wifi_tethering_rounded),
            label: const Text('CONNECT WITH HOTSPOT',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF1A8FD1),
              foregroundColor: Colors.white,
              minimumSize: const Size(double.infinity, 56),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              elevation: 4,
              shadowColor: const Color(0xFF1A8FD1).withValues(alpha: 0.4),
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
