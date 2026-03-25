import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import '../models/bluetooth_device.dart';
import 'connect_device_screen.dart';
import 'package:flutter/foundation.dart';
class ScanDeviceScreen extends StatefulWidget {
  final bool requiredConnectionFlow;

  const ScanDeviceScreen({
    super.key,
    this.requiredConnectionFlow = false,
  });

  @override
  State<ScanDeviceScreen> createState() => _ScanDeviceScreenState();
}

class _ScanDeviceScreenState extends State<ScanDeviceScreen>
    with SingleTickerProviderStateMixin {
  final List<BluetoothDeviceModel> _devices = [];
  final Set<String> _deviceIds = {};
  bool _isScanning = false;
  String? _errorMessage;
  bool _isBluetoothOn = true;

  late AnimationController _pulseCtrl;
  late Animation<double> _pulseAnim;

  StreamSubscription<List<ScanResult>>? _scanSubscription;

  @override
  void initState() {
    super.initState();

    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);
    _pulseAnim = Tween<double>(begin: 1.0, end: 1.05).animate(
      CurvedAnimation(parent: _pulseCtrl, curve: Curves.easeInOut),
    );

    _checkBluetoothStatus();
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    _stopScan();
    super.dispose();
  }

  Future<void> _checkBluetoothStatus() async {
    try {
      var adapterState = await FlutterBluePlus.adapterState.first;
      setState(() {
        _isBluetoothOn = adapterState == BluetoothAdapterState.on;
      });

      FlutterBluePlus.adapterState.listen((state) {
        if (!mounted) return;
        setState(() {
          _isBluetoothOn = state == BluetoothAdapterState.on;
        });

        if (state == BluetoothAdapterState.off && _isScanning) {
          _stopScan();
          setState(() {
            _errorMessage = 'Bluetooth turned off. Please enable Bluetooth.';
          });
        }
      });
    } catch (e) {
      setState(() {
        _errorMessage = 'Error checking Bluetooth status';
      });
    }
  }

  Future<void> _startScan() async {
    setState(() {
      _devices.clear();
      _deviceIds.clear();
      _errorMessage = null;
    });

    if (!_isBluetoothOn) {
      setState(() {
        _errorMessage = 'Please turn on Bluetooth first';
      });
      return;
    }

    setState(() {
      _isScanning = true;
    });

    try {
      if (defaultTargetPlatform == TargetPlatform.android) {
        await FlutterBluePlus.startScan(
          timeout: const Duration(seconds: 30),
          androidUsesFineLocation: false,
        );
      } else {
        await FlutterBluePlus.startScan(
          timeout: const Duration(seconds: 30),
        );
      }

      _scanSubscription = FlutterBluePlus.onScanResults.listen((results) {
        for (var result in results) {
          final deviceId = result.device.remoteId.str;

          if (!_deviceIds.contains(deviceId)) {
            final device = BluetoothDeviceModel.fromScanResult(result);

            if (device.isESP32 && mounted) {
              setState(() {
                _deviceIds.add(deviceId);
                _devices.add(device);
                _devices.sort((a, b) => b.rssi.compareTo(a.rssi));
              });
            }
          }
        }
      });

      Future.delayed(const Duration(seconds: 15), () {
        if (mounted && _isScanning) {
          setState(() {
            _isScanning = false;
          });
        }
      });
    } catch (e) {
      setState(() {
        _errorMessage = 'Scan failed. Make sure Bluetooth is on and try again.';
        _isScanning = false;
      });
    }
  }

  void _stopScan() {
    FlutterBluePlus.stopScan();
    _scanSubscription?.cancel();
    setState(() {
      _isScanning = false;
    });
  }

  Color _getSignalColor(int rssi) {
    if (rssi >= -50) return const Color(0xFF0D9E8A);
    if (rssi >= -70) return const Color(0xFF1A8FD1);
    if (rssi >= -85) return const Color(0xFFE8A020);
    return const Color(0xFFD63031);
  }

  String _getSignalStrength(int rssi) {
    if (rssi >= -50) return 'Excellent';
    if (rssi >= -70) return 'Good';
    if (rssi >= -85) return 'Fair';
    return 'Poor';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF0F6FC),
      appBar: AppBar(
        backgroundColor: const Color(0xFF1A8FD1),
        elevation: 0,
        // ── FIXED: Flexible title prevents overflow into actions ──────────
        title: Row(
          children: const [
            Icon(Icons.bluetooth_searching, color: Colors.white, size: 20),
            SizedBox(width: 8),
            Flexible(
              child: Text(
                'Find ESP32 Device',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 17,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        actions: [
          // ── FIXED: shorter label so "BT Off" never overflows ─────────────
          Container(
            margin: const EdgeInsets.only(right: 12, top: 10, bottom: 10),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.2),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  _isBluetoothOn ? Icons.bluetooth : Icons.bluetooth_disabled,
                  color: Colors.white,
                  size: 15,
                ),
                const SizedBox(width: 4),
                Text(
                  _isBluetoothOn ? 'BT On' : 'BT Off',
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Container(
              margin: const EdgeInsets.all(16),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF1A8FD1).withOpacity(0.10),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Row(
                children: [
                  ScaleTransition(
                    scale: _isScanning
                        ? _pulseAnim
                        : const AlwaysStoppedAnimation(1.0),
                    child: Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: _isScanning
                            ? const Color(0xFF1A8FD1).withOpacity(0.15)
                            : Colors.grey[100],
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        _isScanning ? Icons.radar : Icons.bluetooth,
                        color: _isScanning
                            ? const Color(0xFF1A8FD1)
                            : Colors.grey[400],
                        size: 28,
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _isScanning
                              ? 'Scanning for ESP32...'
                              : 'Ready to scan',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: _isScanning
                                ? const Color(0xFF0D3B66)
                                : Colors.grey[600],
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _isScanning
                              ? 'Found ${_devices.length} ESP32 device${_devices.length != 1 ? 's' : ''}'
                              : 'Tap scan button to find ESP32 devices',
                          style: TextStyle(
                            fontSize: 13,
                            color: Colors.grey[500],
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_isScanning)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1A8FD1).withOpacity(0.1),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 12,
                            height: 12,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              valueColor: AlwaysStoppedAnimation<Color>(
                                const Color(0xFF1A8FD1),
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '${_devices.length}',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF1A8FD1),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            if (_errorMessage != null)
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFD63031).withOpacity(0.08),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                      color: const Color(0xFFD63031).withOpacity(0.3)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.error_outline,
                        color: Color(0xFFD63031), size: 20),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        _errorMessage!,
                        style: const TextStyle(
                          color: Color(0xFFD63031),
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: _devices.isEmpty && !_isScanning
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.bluetooth_searching,
                            size: 64,
                            color: Colors.grey[300],
                          ),
                          const SizedBox(height: 16),
                          Text(
                            'No ESP32 devices found',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                              color: Colors.grey[600],
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Make sure your ESP32 is powered on',
                            style: TextStyle(
                              fontSize: 14,
                              color: Colors.grey[500],
                            ),
                          ),
                        ],
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.all(16),
                      itemCount: _devices.length,
                      itemBuilder: (context, index) {
                        final device = _devices[index];
                        final signalColor = _getSignalColor(device.rssi);

                        return Container(
                          margin: const EdgeInsets.only(bottom: 12),
                          child: Material(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            elevation: 2,
                            shadowColor:
                                const Color(0xFF1A8FD1).withOpacity(0.1),
                            child: InkWell(
                              onTap: () {
                                _showDeviceDetails(device);
                              },
                              borderRadius: BorderRadius.circular(16),
                              child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 50,
                                      height: 50,
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF1A8FD1)
                                            .withOpacity(0.15),
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: const Icon(
                                        Icons.memory,
                                        color: Color(0xFF1A8FD1),
                                        size: 28,
                                      ),
                                    ),
                                    const SizedBox(width: 16),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            device.name,
                                            style: const TextStyle(
                                              fontSize: 16,
                                              fontWeight: FontWeight.w600,
                                              color: Color(0xFF0D3B66),
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            'ID: ${device.id.substring(0, 8)}...',
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: Colors.grey[500],
                                            ),
                                          ),
                                          const SizedBox(height: 8),
                                          Row(
                                            children: [
                                              Icon(
                                                Icons.signal_cellular_alt,
                                                size: 16,
                                                color: signalColor,
                                              ),
                                              const SizedBox(width: 4),
                                              Expanded(
                                                child: LinearProgressIndicator(
                                                  value:
                                                      (device.rssi + 100) / 100,
                                                  backgroundColor:
                                                      Colors.grey[200],
                                                  valueColor:
                                                      AlwaysStoppedAnimation<
                                                          Color>(signalColor),
                                                  minHeight: 4,
                                                  borderRadius:
                                                      BorderRadius.circular(2),
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              Text(
                                                '${device.rssi} dBm',
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w500,
                                                  color: signalColor,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                    Container(
                                      width: 32,
                                      height: 32,
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF1A8FD1)
                                            .withOpacity(0.1),
                                        shape: BoxShape.circle,
                                      ),
                                      child: const Icon(
                                        Icons.arrow_forward_rounded,
                                        color: Color(0xFF1A8FD1),
                                        size: 18,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _isScanning ? _stopScan : _startScan,
        icon: Icon(_isScanning ? Icons.stop : Icons.search),
        label: Text(_isScanning ? 'STOP SCAN' : 'START SCAN'),
        backgroundColor:
            _isScanning ? const Color(0xFFD63031) : const Color(0xFF1A8FD1),
        foregroundColor: Colors.white,
        elevation: 4,
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
    );
  }

  void _showDeviceDetails(BluetoothDeviceModel device) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return Container(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey[300],
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 20),
              Container(
                width: 70,
                height: 70,
                decoration: BoxDecoration(
                  color: const Color(0xFF1A8FD1).withOpacity(0.15),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.memory,
                  color: Color(0xFF1A8FD1),
                  size: 35,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                device.name,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF0D3B66),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                device.id,
                style: TextStyle(
                  fontSize: 12,
                  color: Colors.grey[500],
                ),
              ),
              const SizedBox(height: 24),
              const Divider(),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _buildDetailItem(
                    'Signal',
                    '${device.rssi} dBm',
                    _getSignalColor(device.rssi),
                  ),
                  _buildDetailItem(
                    'Quality',
                    _getSignalStrength(device.rssi),
                    _getSignalColor(device.rssi),
                  ),
                  _buildDetailItem(
                    'Type',
                    'ESP32',
                    const Color(0xFF1A8FD1),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              ElevatedButton(
                onPressed: () {
                  Navigator.pop(context);
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ConnectDeviceScreen(
                        device: device,
                        launchHomeOnConnect: widget.requiredConnectionFlow,
                      ),
                    ),
                  );
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF1A8FD1),
                  foregroundColor: Colors.white,
                  minimumSize: const Size(double.infinity, 50),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: const Text(
                  'CONNECT DEVICE',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }

  Widget _buildDetailItem(String label, String value, Color color) {
    return Column(
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
            color: color,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            color: Colors.grey[500],
          ),
        ),
      ],
    );
  }
}