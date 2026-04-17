import 'dart:async';

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:wifi_scan/wifi_scan.dart';
import 'package:wifi_iot/wifi_iot.dart';

import '../models/wifi_device_model.dart';
import '../services/device_connection_service.dart';
import '../services/wifi_connection_service.dart';
import '../main.dart' show DashboardPage;

const _kDefaultPort = 80;
const _kApGateway   = '192.168.4.1'; // ESP32 AP mode default gateway

class WifiConnectScreen extends StatefulWidget {
  const WifiConnectScreen({super.key});

  @override
  State<WifiConnectScreen> createState() => _WifiConnectScreenState();
}

class _WifiConnectScreenState extends State<WifiConnectScreen> {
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

  // ── Permissions ────────────────────────────────────────────────────────────

  Future<bool> _ensurePermissions() async {
    final loc = await Permission.locationWhenInUse.request();
    return loc.isGranted;
  }

  // ── Scan ───────────────────────────────────────────────────────────────────

  Future<void> _startScan() async {
    if (_isScanning) return;

    final ok = await _ensurePermissions();
    if (!ok) {
      if (mounted) setState(() => _error = 'Location permission is required to scan WiFi networks.');
      return;
    }

    setState(() { _isScanning = true; _error = null; });

    try {
      final canScan = await WiFiScan.instance.canStartScan();
      if (canScan != CanStartScan.yes) {
        setState(() { _error = 'WiFi scanning unavailable on this device.'; _isScanning = false; });
        return;
      }

      await WiFiScan.instance.startScan();
      await Future.delayed(const Duration(seconds: 3));

      final canGet = await WiFiScan.instance.canGetScannedResults();
      if (canGet == CanGetScannedResults.yes) {
        final results = await WiFiScan.instance.getScannedResults();
        if (mounted) {
          // Sort: medical devices first, then by signal strength
          results.sort((a, b) {
            final aM = _isMedical(a.ssid);
            final bM = _isMedical(b.ssid);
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
    return s.contains('esp32') || s.contains('medicare') || s.contains('medico') ||
           s.contains('medic') || s.contains('arduino') || s.contains('audio');
  }

  bool _isSecured(WiFiAccessPoint ap) {
    final caps = ap.capabilities.toUpperCase();
    return caps.contains('WPA') || caps.contains('WEP');
  }

  // ── Connect ────────────────────────────────────────────────────────────────

  Future<void> _connectToNetwork(WiFiAccessPoint ap) async {
    final ssid = ap.ssid;
    if (ssid.isEmpty) return;

    // Always ask for password (user can leave blank for open networks)
    final password = await _askPassword(ssid, secured: _isSecured(ap));
    if (password == null) return; // user cancelled

    setState(() { _isConnecting = true; _connectingTo = ssid; _error = null; });

    try {
      // Step 1 — join the WiFi network
      final joined = await WiFiForIoTPlugin.connect(
        ssid,
        password: password,
        security: password.isNotEmpty ? NetworkSecurity.WPA : NetworkSecurity.NONE,
        joinOnce: false,
        withInternet: false,
      );

      if (!joined) {
        setState(() {
          _error = 'Could not join "$ssid". Check the password and try again.';
          _isConnecting = false; _connectingTo = null;
        });
        return;
      }

      // Step 2 — connect to device at the fixed AP gateway IP
      const deviceIp   = _kApGateway;
      const devicePort = _kDefaultPort;

      // Step 3 — TCP connect to the device
      final tcpOk = await WifiConnectionService.instance.connect(deviceIp, devicePort);

      if (!mounted) return;

      if (!tcpOk) {
        setState(() {
          _error = 'Joined "$ssid" but could not reach device at $deviceIp:$devicePort.';
          _isConnecting = false; _connectingTo = null;
        });
        return;
      }

      final device = WifiDeviceModel(name: ssid, ip: deviceIp, port: devicePort);
      await DeviceConnectionService.instance.registerWifiConnection(device);

      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const DashboardPage()),
        (route) => false,
      );
    } catch (e) {
      if (mounted) {
        setState(() { _error = 'Error: $e'; _isConnecting = false; _connectingTo = null; });
      }
    }
  }

  /// Password dialog — shows hint for open networks
  Future<String?> _askPassword(String ssid, {required bool secured}) async {
    final ctrl = TextEditingController();
    bool obscure = true;
    return showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text('Join "$ssid"'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!secured)
                const Padding(
                  padding: EdgeInsets.only(bottom: 10),
                  child: Text(
                    'This network appears open. Leave password blank to connect.',
                    style: TextStyle(fontSize: 12, color: Color(0xFF5E7A99)),
                  ),
                ),
              TextField(
                controller: ctrl,
                obscureText: obscure,
                decoration: InputDecoration(
                  labelText: 'Password',
                  hintText: secured ? '' : '(leave blank for open network)',
                  suffixIcon: IconButton(
                    icon: Icon(obscure ? Icons.visibility_off : Icons.visibility),
                    onPressed: () => setS(() => obscure = !obscure),
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text),
              child: const Text('Join'),
            ),
          ],
        ),
      ),
    );
  }


  // ── Build ──────────────────────────────────────────────────────────────────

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
        actions: [
          IconButton(
            icon: _isScanning
                ? const SizedBox(
                    width: 20, height: 20,
                    child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                  )
                : const Icon(Icons.refresh_rounded, color: Colors.white),
            onPressed: _isScanning ? null : _startScan,
            tooltip: 'Rescan',
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [

            // ── Status / error banners ─────────────────────────────────────
            if (_isConnecting)
              _banner(
                'Connecting to "$_connectingTo"…',
                const Color(0xFF0D9E8A),
                Icons.wifi_rounded,
                showSpinner: true,
              ),
            if (_error != null)
              _banner(_error!, const Color(0xFFD63031), Icons.error_outline_rounded),

            // ── Count row ─────────────────────────────────────────────────
            if (_results.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Row(
                  children: [
                    Text(
                      '${_results.length} network${_results.length == 1 ? '' : 's'}',
                      style: const TextStyle(
                        fontSize: 12, color: Color(0xFF5E7A99),
                        fontWeight: FontWeight.w600, letterSpacing: 0.4,
                      ),
                    ),
                    if (_isScanning) ...[
                      const SizedBox(width: 8),
                      const SizedBox(
                        width: 11, height: 11,
                        child: CircularProgressIndicator(strokeWidth: 1.8, color: Color(0xFF1A8FD1)),
                      ),
                    ],
                  ],
                ),
              ),

            // ── List / empty / loading ────────────────────────────────────
            if (_isScanning && _results.isEmpty)
              const Expanded(
                child: Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    CircularProgressIndicator(color: Color(0xFF1A8FD1)),
                    SizedBox(height: 16),
                    Text('Scanning…', style: TextStyle(color: Color(0xFF5E7A99))),
                  ]),
                ),
              )
            else if (_results.isEmpty)
              const Expanded(
                child: Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.wifi_off_rounded, size: 52, color: Color(0xFFB0BEC5)),
                    SizedBox(height: 12),
                    Text('No networks found.\nTap ↻ to scan again.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Color(0xFF5E7A99), fontSize: 14)),
                  ]),
                ),
              )
            else
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  itemCount: _results.length,
                  itemBuilder: (_, i) => _buildTile(_results[i]),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _banner(String msg, Color color, IconData icon, {bool showSpinner = false}) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          if (showSpinner)
            SizedBox(width: 18, height: 18,
                child: CircularProgressIndicator(strokeWidth: 2, color: color))
          else
            Icon(icon, color: color, size: 18),
          const SizedBox(width: 10),
          Expanded(child: Text(msg, style: TextStyle(color: color, fontSize: 13))),
        ],
      ),
    );
  }

  Widget _buildTile(WiFiAccessPoint ap) {
    final isMedical  = _isMedical(ap.ssid);
    final secured    = _isSecured(ap);
    final isThis     = _connectingTo == ap.ssid && _isConnecting;
    final ssid       = ap.ssid.isNotEmpty ? ap.ssid : '(Hidden network)';

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: isMedical
            ? Border.all(color: const Color(0xFF0D9E8A).withValues(alpha: 0.5), width: 1.4)
            : null,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 6, offset: const Offset(0, 2),
          ),
        ],
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        leading: _wifiIcon(ap.level, isMedical),
        title: Row(
          children: [
            Expanded(
              child: Text(
                ssid,
                style: TextStyle(
                  fontWeight: isMedical ? FontWeight.bold : FontWeight.w500,
                  color: const Color(0xFF0D3B66),
                ),
              ),
            ),
            if (secured)
              const Icon(Icons.lock_rounded, size: 14, color: Color(0xFF5E7A99)),
          ],
        ),
        subtitle: Row(
          children: [
            if (isMedical)
              Container(
                margin: const EdgeInsets.only(right: 6),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: const Color(0xFF0D9E8A).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: const Text('Medical Device',
                    style: TextStyle(fontSize: 10, color: Color(0xFF0D9E8A), fontWeight: FontWeight.bold)),
              ),
            Text(_signalLabel(ap.level),
                style: const TextStyle(fontSize: 12, color: Color(0xFF5E7A99))),
          ],
        ),
        trailing: isThis
            ? const SizedBox(width: 20, height: 20,
                child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF0D9E8A)))
            : const Icon(Icons.chevron_right_rounded, color: Color(0xFF5E7A99)),
        onTap: (_isConnecting || ap.ssid.isEmpty) ? null : () => _connectToNetwork(ap),
      ),
    );
  }

  Widget _wifiIcon(int level, bool isMedical) {
    final color = isMedical ? const Color(0xFF0D9E8A) : const Color(0xFF1A8FD1);
    final icon  = level >= -50 ? Icons.wifi_rounded
                : level >= -70 ? Icons.wifi_2_bar_rounded
                               : Icons.wifi_1_bar_rounded;
    return Icon(icon, color: color, size: 28);
  }

  String _signalLabel(int level) {
    if (level >= -50) return 'Excellent';
    if (level >= -65) return 'Good';
    if (level >= -80) return 'Fair';
    return 'Weak';
  }
}
