import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:multicast_dns/multicast_dns.dart';

import '../models/wifi_device_model.dart';
import '../services/device_connection_service.dart';
import '../services/wifi_connection_service.dart';
import '../main.dart' show DashboardPage;

const _kPort          = 8080;
const _kMdnsName      = 'esp32-medicare.local';
const _kMdnsTimeout   = Duration(seconds: 5);

// Subnet fallback — scanned only when mDNS finds nothing
const _kSubnets = [
  '192.168.43',
  '192.168.1',
  '192.168.0',
  '10.0.0',
  '172.20.10',
];

class WifiConnectScreen extends StatefulWidget {
  final String? initialSsid;
  const WifiConnectScreen({super.key, this.initialSsid});

  @override
  State<WifiConnectScreen> createState() => _WifiConnectScreenState();
}

class _WifiConnectScreenState extends State<WifiConnectScreen> {
  // ── state ──────────────────────────────────────────────────────────────────
  _Phase _phase         = _Phase.idle;
  List<_FoundDevice> _found = [];
  bool _isConnecting    = false;
  String? _connectingTo;
  String? _error;

  // subnet-scan progress
  int _scanned = 0;
  int _total   = 0;

  List<String> _phoneIps = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _startDiscovery());
  }

  // ── discovery ──────────────────────────────────────────────────────────────

  Future<void> _startDiscovery() async {
    if (_phase == _Phase.mdns || _phase == _Phase.subnet) return;
    setState(() {
      _phase   = _Phase.mdns;
      _found   = [];
      _error   = null;
      _scanned = 0;
      _total   = 0;
    });

    await _detectPhoneIps();

    // ── 1. mDNS lookup (fast path) ─────────────────────────────────────────
    final mdnsIp = await _mdnsLookup();
    if (!mounted) return;

    if (mdnsIp != null) {
      setState(() {
        _found = [_FoundDevice(ip: mdnsIp, viaMdns: true)];
        _phase = _Phase.done;
      });
      return;
    }

    // ── 2. Subnet scan fallback ────────────────────────────────────────────
    // Phone's own subnets first, then hardcoded fallbacks
    final detectedSubnets = _phoneIps
        .map((s) => s.contains(': ') ? s.split(': ').last : s)
        .map((ip) => ip.split('.').take(3).join('.'))
        .toSet()
        .toList();
    final allSubnets = [
      ...detectedSubnets,
      ..._kSubnets.where((s) => !detectedSubnets.contains(s)),
    ];

    setState(() {
      _phase = _Phase.subnet;
      _total = allSubnets.length * 254;
    });

    await Future.wait(allSubnets.map(_scanSubnet));
    if (mounted) setState(() => _phase = _Phase.done);
  }

  Future<String?> _mdnsLookup() async {
    final client = MDnsClient();
    try {
      await client.start();
      final completer = Completer<String?>();

      // Query for the A record of esp32-medicare.local
      final stream = client.lookup<IPAddressResourceRecord>(
        ResourceRecordQuery.addressIPv4(_kMdnsName),
      );

      late StreamSubscription sub;
      sub = stream.listen(
        (record) {
          if (!completer.isCompleted) {
            sub.cancel();
            completer.complete(record.address.address);
          }
        },
        onDone: () {
          if (!completer.isCompleted) completer.complete(null);
        },
        onError: (_) {
          if (!completer.isCompleted) completer.complete(null);
        },
      );

      final result = await completer.future.timeout(
        _kMdnsTimeout,
        onTimeout: () => null,
      );
      sub.cancel();
      return result;
    } catch (_) {
      return null;
    } finally {
      client.stop();
    }
  }

  Future<void> _scanSubnet(String subnet) async {
    const batchSize = 25;
    for (int start = 1; start <= 254; start += batchSize) {
      if (!mounted) return;
      final batch = <Future>[];
      for (int i = start; i < start + batchSize && i <= 254; i++) {
        batch.add(_probe('$subnet.$i'));
      }
      await Future.wait(batch);
    }
  }

  Future<void> _probe(String ip) async {
    try {
      final socket = await Socket.connect(ip, _kPort,
          timeout: const Duration(milliseconds: 800));
      await socket.close();
      if (mounted) setState(() => _found.add(_FoundDevice(ip: ip)));
    } catch (_) {
    } finally {
      if (mounted) setState(() => _scanned++);
    }
  }

  Future<void> _detectPhoneIps() async {
    final ips = <String>[];
    try {
      final interfaces = await NetworkInterface.list(
          includeLoopback: false, type: InternetAddressType.IPv4);
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          if (!addr.address.startsWith('127.')) {
            ips.add('${iface.name}: ${addr.address}');
          }
        }
      }
    } catch (_) {}
    if (mounted) setState(() => _phoneIps = ips);
  }

  // ── connect ────────────────────────────────────────────────────────────────

  Future<void> _connect(String ip) async {
    setState(() {
      _isConnecting = true;
      _connectingTo = ip;
      _error        = null;
    });

    final ok = await WifiConnectionService.instance.connect(ip, _kPort);
    if (!mounted) return;

    if (!ok) {
      setState(() {
        _error        = 'Cannot reach ESP32 at $ip:$_kPort.\nMake sure hotspot is ON and ESP32 is powered.';
        _isConnecting = false;
        _connectingTo = null;
      });
      return;
    }

    final device = WifiDeviceModel(name: 'ESP32-MediCare', ip: ip, port: _kPort);
    await DeviceConnectionService.instance.registerWifiConnection(device);
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const DashboardPage()),
      (route) => false,
    );
  }

  // ── build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final isScanning = _phase == _Phase.mdns || _phase == _Phase.subnet;
    final scanDone   = _phase == _Phase.done;
    final progress   = _total > 0 ? _scanned / _total : 0.0;

    return Scaffold(
      backgroundColor: const Color(0xFFF0F6FC),
      appBar: AppBar(
        backgroundColor: const Color(0xFF1A8FD1),
        iconTheme: const IconThemeData(color: Colors.white),
        title: const Text('Connect ESP32 via WiFi',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: Colors.white),
            onPressed: isScanning ? null : _startDiscovery,
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _infoCard(),
            const SizedBox(height: 16),

            if (_phoneIps.isNotEmpty) ...[
              _phoneIpBanner(),
              const SizedBox(height: 12),
            ],

            // ── Scan button ──────────────────────────────────────────────
            ElevatedButton.icon(
              onPressed: isScanning || _isConnecting ? null : _startDiscovery,
              icon: isScanning
                  ? const SizedBox(
                      width: 18, height: 18,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.search_rounded),
              label: Text(_scanLabel(_phase),
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF1A8FD1),
                foregroundColor: Colors.white,
                minimumSize: const Size(double.infinity, 52),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
            ),

            // ── mDNS status ──────────────────────────────────────────────
            if (_phase == _Phase.mdns) ...[
              const SizedBox(height: 12),
              _statusBanner(
                Icons.wifi_find_rounded,
                'Looking for esp32-medicare.local via mDNS…',
                const Color(0xFF1A8FD1),
              ),
            ],

            // ── Subnet scan progress ─────────────────────────────────────
            if (_phase == _Phase.subnet) ...[
              const SizedBox(height: 12),
              _statusBanner(
                Icons.radar_rounded,
                'mDNS not found — scanning subnets as fallback…',
                const Color(0xFFE8A020),
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: progress,
                  backgroundColor:
                      const Color(0xFF1A8FD1).withValues(alpha: 0.15),
                  color: const Color(0xFF1A8FD1),
                  minHeight: 8,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Checked $_scanned / $_total'
                '${_found.isNotEmpty ? '  •  ${_found.length} found' : ''}',
                style: const TextStyle(fontSize: 12, color: Color(0xFF5E7A99)),
                textAlign: TextAlign.center,
              ),
            ],

            // ── Error ────────────────────────────────────────────────────
            if (_error != null) ...[
              const SizedBox(height: 12),
              _errorBanner(_error!),
            ],

            // ── Found devices ────────────────────────────────────────────
            if (_found.isNotEmpty) ...[
              const SizedBox(height: 20),
              Text(
                '${_found.length} device${_found.length == 1 ? '' : 's'} found — tap Connect',
                style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF0D3B66)),
              ),
              const SizedBox(height: 10),
              ..._found.map((d) => _deviceTile(d)),
            ],

            // ── Not found ────────────────────────────────────────────────
            if (scanDone && _found.isEmpty) ...[
              const SizedBox(height: 16),
              _notFoundCard(),
            ],

            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  // ── widgets ────────────────────────────────────────────────────────────────

  String _scanLabel(_Phase p) {
    switch (p) {
      case _Phase.mdns:   return 'Searching via mDNS…';
      case _Phase.subnet: return 'Scanning subnets…';
      default:            return 'Scan for ESP32';
    }
  }

  Widget _infoCard() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF1A8FD1).withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF1A8FD1).withValues(alpha: 0.25)),
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(Icons.phone_android_rounded, color: Color(0xFF1A8FD1), size: 18),
            SizedBox(width: 8),
            Text('Steps to connect',
                style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF0D3B66),
                    fontSize: 13)),
          ]),
          SizedBox(height: 8),
          Text(
            '1. Enable your phone\'s Mobile Hotspot (name: Cherry)\n'
            '2. Power on ESP32 — it auto-joins your hotspot\n'
            '3. Wait ~10 seconds, then tap Scan',
            style: TextStyle(fontSize: 12, color: Color(0xFF5E7A99), height: 1.6),
          ),
        ],
      ),
    );
  }

  Widget _phoneIpBanner() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF0D9E8A).withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFF0D9E8A).withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Phone network interfaces:',
              style: TextStyle(
                  fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF0D9E8A))),
          const SizedBox(height: 4),
          ..._phoneIps.map((ip) => Text(ip,
              style: const TextStyle(
                  fontSize: 11, color: Color(0xFF5E7A99), fontFamily: 'monospace'))),
        ],
      ),
    );
  }

  Widget _statusBanner(IconData icon, String msg, Color color) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.2)),
      ),
      child: Row(children: [
        Icon(icon, color: color, size: 16),
        const SizedBox(width: 8),
        Expanded(child: Text(msg,
            style: TextStyle(fontSize: 12, color: color))),
      ]),
    );
  }

  Widget _deviceTile(_FoundDevice d) {
    final isThis = _connectingTo == d.ip && _isConnecting;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF0D9E8A).withValues(alpha: 0.5)),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 6)
        ],
      ),
      child: ListTile(
        leading: Container(
          width: 40, height: 40,
          decoration: BoxDecoration(
            color: const Color(0xFF0D9E8A).withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(10),
          ),
          child: const Icon(Icons.developer_board_rounded,
              color: Color(0xFF0D9E8A), size: 22),
        ),
        title: Row(children: [
          const Text('ESP32-MediCare',
              style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF0D3B66))),
          if (d.viaMdns) ...[
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: const Color(0xFF0D9E8A).withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(6),
              ),
              child: const Text('mDNS',
                  style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold,
                      color: Color(0xFF0D9E8A))),
            ),
          ],
        ]),
        subtitle: Text('${d.ip} : $_kPort',
            style: const TextStyle(fontSize: 12, color: Color(0xFF5E7A99))),
        trailing: isThis
            ? const SizedBox(
                width: 22, height: 22,
                child: CircularProgressIndicator(
                    strokeWidth: 2, color: Color(0xFF0D9E8A)))
            : ElevatedButton(
                onPressed: _isConnecting ? null : () => _connect(d.ip),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0D9E8A),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8)),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                ),
                child: const Text('Connect',
                    style: TextStyle(fontWeight: FontWeight.bold)),
              ),
      ),
    );
  }

  Widget _notFoundCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
          color: Colors.white, borderRadius: BorderRadius.circular(12)),
      child: Column(children: [
        const Icon(Icons.developer_board_rounded,
            size: 40, color: Color(0xFFB0BEC5)),
        const SizedBox(height: 10),
        const Text('ESP32 not found',
            style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF0D3B66))),
        const SizedBox(height: 8),
        const Text(
          '• Turn ON hotspot FIRST, then power ESP32\n'
          '• Hotspot name must be exactly "Cherry"\n'
          '• ESP32 only tries WiFi for 10 sec on boot\n'
          '• Open Serial Monitor (115200) to confirm connection',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: Color(0xFF5E7A99), height: 1.6),
        ),
        const SizedBox(height: 14),
        ElevatedButton.icon(
          onPressed: _startDiscovery,
          icon: const Icon(Icons.refresh_rounded, size: 16),
          label: const Text('Scan Again'),
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF1A8FD1),
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
        ),
      ]),
    );
  }

  Widget _errorBanner(String msg) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFD63031).withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFD63031).withValues(alpha: 0.3)),
      ),
      child: Row(children: [
        const Icon(Icons.error_outline_rounded, color: Color(0xFFD63031), size: 18),
        const SizedBox(width: 10),
        Expanded(child: Text(msg,
            style: const TextStyle(color: Color(0xFFD63031), fontSize: 13))),
      ]),
    );
  }
}

// ── helpers ──────────────────────────────────────────────────────────────────

enum _Phase { idle, mdns, subnet, done }

class _FoundDevice {
  final String ip;
  final bool viaMdns;
  _FoundDevice({required this.ip, this.viaMdns = false});
}
