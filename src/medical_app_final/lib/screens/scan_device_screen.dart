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
      final adapterState = await FlutterBluePlus.adapterState.first;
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

  /// Returns true if a raw scan result is from a medical device.
  /// Checks BOTH the device name AND the advertised service UUIDs.
  /// The UUID check is the KEY fix — Android often omits the device name
  /// from advertisement packets, so name-only checks silently drop devices.
  bool _isMedicalScanResult(ScanResult result) {
    // Check 1 — name based (works when name is present in the packet)
    final name = (result.device.platformName.isNotEmpty
            ? result.device.platformName
            : result.advertisementData.advName)
        .toLowerCase();

    final nameMatch = name.contains('esp32') ||
        name.contains('esp') ||
        name.contains('arduino') ||
        name.contains('medicare') ||
        name.contains('medicodevice') ||
        name.contains('medico') ||
        name.contains('medic') ||
        name.contains('nus') ||
        name.contains('audio_stream') ||
        name.contains('audio stream');

    if (nameMatch) return true;

    // Check 2 — service UUID based (fallback when name is missing/empty)
    // Android BLE frequently sends advertisement packets without the device
    // name. Matching on the known service UUID guarantees we still catch it.
    final uuids = result.advertisementData.serviceUuids
        .map((u) => u.toString().toUpperCase())
        .toList();

    return uuids.any((uuid) =>
        uuid.contains('BDF0FF00') ||       // MedicoDevice audio sensor service
        uuid.contains('6E400001') ||       // Nordic UART service (ESP32-MediCare)
        uuid.contains('6E400002') ||
        uuid.contains('6E400003') ||
        uuid.contains('12345678-1234-1234-1234-1234567890AB')); // Audio_Stream_Device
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

    setState(() => _isScanning = true);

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
        for (final result in results) {
          final deviceId = result.device.remoteId.str;
          if (!_deviceIds.contains(deviceId)) {
            // Use raw ScanResult for filtering (has service UUIDs + name)
            // then build the model only for devices that pass
            if (_isMedicalScanResult(result) && mounted) {
              final device = BluetoothDeviceModel.fromScanResult(result);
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
        if (mounted && _isScanning) setState(() => _isScanning = false);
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
    if (mounted) setState(() => _isScanning = false);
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
      appBar: _buildAppBar(),
      body: SafeArea(
        child: Column(
          children: [
            _buildScanCard(),
            if (_errorMessage != null) _buildErrorBanner(),
            Expanded(
              child: _devices.isEmpty && !_isScanning
                  ? _buildEmptyState()
                  : _buildDeviceList(),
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

  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      backgroundColor: const Color(0xFF1A8FD1),
      elevation: 0,
      title: Row(
        children: [
          const Icon(Icons.bluetooth_searching, color: Colors.white, size: 20),
          const SizedBox(width: 8),
          const Flexible(
            child: Text(
              'Find Devices',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 18,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 10),
          _BtBadge(isOn: _isBluetoothOn),
        ],
      ),
    );
  }

  Widget _buildScanCard() {
    return Container(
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
                      ? 'Scanning for medical devices...'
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
                      ? 'Found ${_devices.length} device${_devices.length != 1 ? 's' : ''}'
                      : 'Tap scan to find ESP32 & audio sensor',
                  style: TextStyle(fontSize: 13, color: Colors.grey[500]),
                ),
              ],
            ),
          ),
          if (_isScanning)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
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
                      valueColor: const AlwaysStoppedAnimation<Color>(
                          Color(0xFF1A8FD1)),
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
    );
  }

  Widget _buildErrorBanner() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFD63031).withOpacity(0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFD63031).withOpacity(0.3)),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline, color: Color(0xFFD63031), size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              _errorMessage!,
              style: const TextStyle(color: Color(0xFFD63031), fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.bluetooth_searching, size: 64, color: Colors.grey[300]),
          const SizedBox(height: 16),
          Text(
            'No medical devices found',
            style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: Colors.grey[600]),
          ),
          const SizedBox(height: 8),
          Text(
            'Make sure your ESP32 or audio sensor is powered on',
            style: TextStyle(fontSize: 14, color: Colors.grey[500]),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _buildDeviceList() {
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
      itemCount: _devices.length,
      itemBuilder: (context, index) {
        final device = _devices[index];
        final signalColor = _getSignalColor(device.rssi);
        final isAudio = device.isAudioSensor;

        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          child: Material(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            elevation: 2,
            shadowColor: (isAudio
                    ? const Color(0xFF0D9E8A)
                    : const Color(0xFF1A8FD1))
                .withOpacity(0.1),
            child: InkWell(
              onTap: () => _showDeviceDetails(device),
              borderRadius: BorderRadius.circular(16),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Container(
                      width: 50,
                      height: 50,
                      decoration: BoxDecoration(
                        color: (isAudio
                                ? const Color(0xFF0D9E8A)
                                : const Color(0xFF1A8FD1))
                            .withOpacity(0.15),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        isAudio ? Icons.graphic_eq_rounded : Icons.memory,
                        color: isAudio
                            ? const Color(0xFF0D9E8A)
                            : const Color(0xFF1A8FD1),
                        size: 28,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  device.name,
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF0D3B66),
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: (isAudio
                                          ? const Color(0xFF0D9E8A)
                                          : const Color(0xFF1A8FD1))
                                      .withOpacity(0.12),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  isAudio ? 'AUDIO SENSOR' : 'ESP32',
                                  style: TextStyle(
                                    fontSize: 9,
                                    fontWeight: FontWeight.bold,
                                    color: isAudio
                                        ? const Color(0xFF0D9E8A)
                                        : const Color(0xFF1A8FD1),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'ID: ${device.id.substring(0, 8)}...',
                            style: TextStyle(
                                fontSize: 12, color: Colors.grey[500]),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Icon(Icons.signal_cellular_alt,
                                  size: 16, color: signalColor),
                              const SizedBox(width: 4),
                              Expanded(
                                child: LinearProgressIndicator(
                                  value: (device.rssi + 100) / 100,
                                  backgroundColor: Colors.grey[200],
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                      signalColor),
                                  minHeight: 4,
                                  borderRadius: BorderRadius.circular(2),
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
                        color: const Color(0xFF1A8FD1).withOpacity(0.1),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.arrow_forward_rounded,
                          color: Color(0xFF1A8FD1), size: 18),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  void _showDeviceDetails(BluetoothDeviceModel device) {
    final isAudio = device.isAudioSensor;
    final accentColor =
        isAudio ? const Color(0xFF0D9E8A) : const Color(0xFF1A8FD1);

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
                  color: accentColor.withOpacity(0.15),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  isAudio ? Icons.graphic_eq_rounded : Icons.memory,
                  color: accentColor,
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
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: accentColor.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  isAudio ? 'Audio Sensor' : 'ESP32 Device',
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: accentColor),
                ),
              ),
              const SizedBox(height: 8),
              Text(device.id,
                  style: TextStyle(fontSize: 12, color: Colors.grey[500])),
              const SizedBox(height: 24),
              const Divider(),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _buildDetailItem('Signal', '${device.rssi} dBm',
                      _getSignalColor(device.rssi)),
                  _buildDetailItem('Quality', _getSignalStrength(device.rssi),
                      _getSignalColor(device.rssi)),
                  _buildDetailItem(
                      'Type', isAudio ? 'Audio' : 'ESP32', accentColor),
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
                  backgroundColor: accentColor,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(double.infinity, 50),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: Text(
                  isAudio ? 'CONNECT AUDIO SENSOR' : 'CONNECT DEVICE',
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.bold),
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
        Text(value,
            style: TextStyle(
                fontSize: 16, fontWeight: FontWeight.bold, color: color)),
        const SizedBox(height: 4),
        Text(label, style: TextStyle(fontSize: 12, color: Colors.grey[500])),
      ],
    );
  }
}

class _BtBadge extends StatelessWidget {
  final bool isOn;
  const _BtBadge({required this.isOn});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.20),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isOn ? Icons.bluetooth : Icons.bluetooth_disabled,
            color: Colors.white,
            size: 14,
          ),
          const SizedBox(width: 4),
          Text(
            isOn ? 'On' : 'Off',
            style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}