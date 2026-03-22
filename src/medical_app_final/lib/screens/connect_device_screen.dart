import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import '../models/bluetooth_device.dart';
import '../models/patient_model.dart';
import '../services/api_service.dart';
import 'chat_screen.dart';
import 'live_data_screen.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Part 4 – Select & Connect to ESP32
// ─────────────────────────────────────────────────────────────────────────────

enum _ConnectionStatus {
  idle,
  connecting,
  discovering,
  connected,
  failed,
  disconnected
}

class ConnectDeviceScreen extends StatefulWidget {
  final BluetoothDeviceModel device;

  const ConnectDeviceScreen({super.key, required this.device});

  @override
  State<ConnectDeviceScreen> createState() => _ConnectDeviceScreenState();
}

class _ConnectDeviceScreenState extends State<ConnectDeviceScreen>
    with SingleTickerProviderStateMixin {
  _ConnectionStatus _status = _ConnectionStatus.idle;
  String _statusMessage = 'Tap "Connect" to start';

  List<BluetoothService> _services = [];
  String? _errorMessage;

  StreamSubscription<BluetoothConnectionState>? _connSubscription;

  late AnimationController _pulseCtrl;
  late Animation<double> _pulseAnim;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);
    _pulseAnim = Tween<double>(begin: 0.95, end: 1.05).animate(
      CurvedAnimation(parent: _pulseCtrl, curve: Curves.easeInOut),
    );

    // Listen to connection state changes from the BLE device
    _connSubscription = widget.device.bleDevice.connectionState
        .listen(_onConnectionStateChange);

    // Auto-attempt connection immediately
    WidgetsBinding.instance.addPostFrameCallback((_) => _connect());
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    _connSubscription?.cancel();
    super.dispose();
  }

  // ─── BLE helpers ────────────────────────────────────────────────────────────

  void _onConnectionStateChange(BluetoothConnectionState state) {
    if (!mounted) return;
    if (state == BluetoothConnectionState.disconnected) {
      setState(() {
        _status = _ConnectionStatus.disconnected;
        _statusMessage = 'Device disconnected';
        _services = [];
      });
    }
  }

  Future<void> _connect() async {
    setState(() {
      _status = _ConnectionStatus.connecting;
      _statusMessage = 'Connecting to ${widget.device.name}…';
      _errorMessage = null;
      _services = [];
    });

    try {
      await widget.device.bleDevice.connect(
        timeout: const Duration(seconds: 15),
        autoConnect: false,
      );

      // Discover services
      setState(() {
        _status = _ConnectionStatus.discovering;
        _statusMessage = 'Discovering services…';
      });

      final services = await widget.device.bleDevice.discoverServices();

      if (!mounted) return;
      setState(() {
        _services = services;
        _status = _ConnectionStatus.connected;
        _statusMessage = 'Connected! ${services.length} service(s) found';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _status = _ConnectionStatus.failed;
        _statusMessage = 'Connection failed';
        _errorMessage = e.toString();
      });
    }
  }

  Future<void> _disconnect() async {
    try {
      await widget.device.bleDevice.disconnect();
    } catch (_) {}
  }

  void _openChat() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ChatScreen(
          device: widget.device.bleDevice,
          deviceName: widget.device.name,
        ),
      ),
    );
  }

  Future<void> _openLiveMonitor() async {
    final patientsResult = await ApiService.getPatients();
    if (!mounted) return;

    if (!patientsResult.success) {
      _showSnack(
        patientsResult.error ?? 'Failed to load patients. Please try again.',
        isError: true,
      );
      return;
    }

    final patients = (patientsResult.data ?? const <dynamic>[])
        .whereType<Map>()
        .map((row) => PatientModel.fromJson(Map<String, dynamic>.from(row)))
        .where((patient) => patient.id.isNotEmpty)
        .toList();

    if (patients.isEmpty) {
      _showSnack('Add at least one patient before starting live monitoring.', isError: true);
      return;
    }

    final selectedPatient = await _pickPatient(patients);
    if (!mounted || selectedPatient == null) return;

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => LiveDataScreen(device: widget.device, patient: selectedPatient),
      ),
    );
  }

  Future<PatientModel?> _pickPatient(List<PatientModel> patients) async {
    return showModalBottomSheet<PatientModel>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Select Patient',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                const Text(
                  'All live readings will be assigned to this patient.',
                  style: TextStyle(fontSize: 13, color: Color(0xFF5E7A99)),
                ),
                const SizedBox(height: 12),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: patients.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final patient = patients[i];
                      return ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                        leading: CircleAvatar(
                          backgroundColor: const Color(0xFF1A8FD1).withOpacity(0.12),
                          child: Text(
                            patient.initials,
                            style: const TextStyle(
                              color: Color(0xFF1A8FD1),
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        title: Text(patient.name),
                        subtitle: Text('${patient.age} years • ${patient.gender}'),
                        onTap: () => Navigator.pop(sheetContext, patient),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showSnack(String msg, {required bool isError}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? const Color(0xFFD63031) : const Color(0xFF0D9E8A),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  // ─── UI helpers ─────────────────────────────────────────────────────────────

  Color get _statusColor {
    switch (_status) {
      case _ConnectionStatus.connected:
        return const Color(0xFF0D9E8A);
      case _ConnectionStatus.failed:
      case _ConnectionStatus.disconnected:
        return const Color(0xFFD63031);
      case _ConnectionStatus.connecting:
      case _ConnectionStatus.discovering:
        return const Color(0xFF1A8FD1);
      default:
        return Colors.grey;
    }
  }

  IconData get _statusIcon {
    switch (_status) {
      case _ConnectionStatus.connected:
        return Icons.check_circle_rounded;
      case _ConnectionStatus.failed:
        return Icons.cancel_rounded;
      case _ConnectionStatus.disconnected:
        return Icons.bluetooth_disabled_rounded;
      case _ConnectionStatus.connecting:
      case _ConnectionStatus.discovering:
        return Icons.bluetooth_searching_rounded;
      default:
        return Icons.bluetooth_rounded;
    }
  }

  bool get _isBusy =>
      _status == _ConnectionStatus.connecting ||
      _status == _ConnectionStatus.discovering;

  // ─── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF0F6FC),
      appBar: AppBar(
        backgroundColor: const Color(0xFF1A8FD1),
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
          onPressed: () async {
            if (_status == _ConnectionStatus.connected) {
              final disconnect = await showDialog<bool>(
                context: context,
                builder: (_) => AlertDialog(
                  title: const Text('Disconnect?'),
                  content: Text(
                      'Going back will disconnect from ${widget.device.name}.'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(context, false),
                        child: const Text('Stay')),
                    TextButton(
                        onPressed: () => Navigator.pop(context, true),
                        child: const Text('Disconnect',
                            style: TextStyle(color: Colors.red))),
                  ],
                ),
              );
              if (disconnect == true) {
                await _disconnect();
                if (mounted) {
                  // ignore: use_build_context_synchronously
                  Navigator.pop(context);
                }
              }
            } else {
              Navigator.pop(context);
            }
          },
        ),
        title: const Row(
          children: [
            Icon(Icons.memory, color: Colors.white, size: 22),
            SizedBox(width: 10),
            Text(
              'Connect ESP32',
              style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 18),
            ),
          ],
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildDeviceCard(),
              const SizedBox(height: 20),
              _buildStatusCard(),
              if (_services.isNotEmpty) ...[
                const SizedBox(height: 20),
                _buildServicesCard(),
              ],
              const SizedBox(height: 28),
              _buildActionButtons(),
            ],
          ),
        ),
      ),
    );
  }

  // ── Device info card ──────────────────────────────────────────────────────

  Widget _buildDeviceCard() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF1A8FD1).withOpacity(0.1),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          ScaleTransition(
            scale: _isBusy ? _pulseAnim : const AlwaysStoppedAnimation(1.0),
            child: Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: _statusColor.withOpacity(0.15),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Icon(Icons.memory, color: _statusColor, size: 34),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.device.name,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF0D3B66),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  widget.device.id,
                  style: TextStyle(fontSize: 11, color: Colors.grey[500]),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Icon(Icons.signal_cellular_alt,
                        size: 14, color: _signalColor(widget.device.rssi)),
                    const SizedBox(width: 4),
                    Text(
                      '${widget.device.rssi} dBm · ${widget.device.signalStrength}',
                      style: TextStyle(
                          fontSize: 12,
                          color: _signalColor(widget.device.rssi),
                          fontWeight: FontWeight.w500),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Color _signalColor(int rssi) {
    if (rssi >= -50) return const Color(0xFF0D9E8A);
    if (rssi >= -70) return const Color(0xFF1A8FD1);
    if (rssi >= -85) return const Color(0xFFE8A020);
    return const Color(0xFFD63001);
  }

  // ── Status card ───────────────────────────────────────────────────────────

  Widget _buildStatusCard() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: _statusColor.withOpacity(0.07),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _statusColor.withOpacity(0.3)),
      ),
      child: Row(
        children: [
          if (_isBusy)
            SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                valueColor: AlwaysStoppedAnimation<Color>(_statusColor),
              ),
            )
          else
            Icon(_statusIcon, color: _statusColor, size: 26),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _connectionLabel,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: _statusColor,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  _statusMessage,
                  style: TextStyle(fontSize: 13, color: Colors.grey[600]),
                ),
                if (_errorMessage != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    _errorMessage!,
                    style:
                        const TextStyle(fontSize: 11, color: Color(0xFFD63031)),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  String get _connectionLabel {
    switch (_status) {
      case _ConnectionStatus.connecting:
        return 'Connecting…';
      case _ConnectionStatus.discovering:
        return 'Discovering Services…';
      case _ConnectionStatus.connected:
        return 'Connected';
      case _ConnectionStatus.failed:
        return 'Failed';
      case _ConnectionStatus.disconnected:
        return 'Disconnected';
      default:
        return 'Ready';
    }
  }

  // ── Services card ─────────────────────────────────────────────────────────

  Widget _buildServicesCard() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF1A8FD1).withOpacity(0.08),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.settings_input_component_rounded,
                  color: Color(0xFF1A8FD1), size: 20),
              const SizedBox(width: 8),
              Text(
                '${_services.length} BLE Service${_services.length != 1 ? 's' : ''} Discovered',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF0D3B66),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          ..._services.map((svc) => _buildServiceTile(svc)),
        ],
      ),
    );
  }

  Widget _buildServiceTile(BluetoothService svc) {
    final uuidShort = svc.serviceUuid.toString().toUpperCase();
    final isUart = uuidShort.contains('6E400001');
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isUart
            ? const Color(0xFF0D9E8A).withOpacity(0.07)
            : const Color(0xFFF0F6FC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isUart
              ? const Color(0xFF0D9E8A).withOpacity(0.4)
              : Colors.grey.withOpacity(0.2),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                isUart ? Icons.chat_bubble_rounded : Icons.widgets_rounded,
                size: 16,
                color: isUart ? const Color(0xFF0D9E8A) : Colors.grey[500],
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  isUart ? 'UART Service (ESP32 Chat)' : 'Service',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: isUart ? const Color(0xFF0D9E8A) : Colors.grey[700],
                  ),
                ),
              ),
              if (isUart)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0D9E8A).withOpacity(0.15),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text('NUS',
                      style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF0D9E8A))),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            uuidShort,
            style: TextStyle(fontSize: 10, color: Colors.grey[400]),
          ),
          if (svc.characteristics.isNotEmpty) ...[
            const SizedBox(height: 8),
            ...svc.characteristics.map((c) => _buildCharTile(c)),
          ],
        ],
      ),
    );
  }

  Widget _buildCharTile(BluetoothCharacteristic c) {
    final props = <String>[];
    if (c.properties.read) props.add('READ');
    if (c.properties.write) props.add('WRITE');
    if (c.properties.notify) props.add('NOTIFY');
    if (c.properties.indicate) props.add('INDICATE');
    if (c.properties.writeWithoutResponse) props.add('WRITE-NR');

    return Padding(
      padding: const EdgeInsets.only(top: 5, left: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.arrow_right_rounded, size: 14, color: Colors.grey),
          const SizedBox(width: 4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  c.characteristicUuid.toString().toUpperCase(),
                  style: TextStyle(fontSize: 10, color: Colors.grey[500]),
                ),
                if (props.isNotEmpty)
                  Wrap(
                    spacing: 4,
                    runSpacing: 2,
                    children: props
                        .map((p) => Container(
                              margin: const EdgeInsets.only(top: 3),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 5, vertical: 1),
                              decoration: BoxDecoration(
                                color: const Color(0xFF1A8FD1).withOpacity(0.1),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                p,
                                style: const TextStyle(
                                    fontSize: 9,
                                    color: Color(0xFF1A8FD1),
                                    fontWeight: FontWeight.w600),
                              ),
                            ))
                        .toList(),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── Action buttons ────────────────────────────────────────────────────────

  Widget _buildActionButtons() {
    if (_status == _ConnectionStatus.connected) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ElevatedButton.icon(
            onPressed: _openLiveMonitor,
            icon: const Icon(Icons.monitor_heart_rounded),
            label: const Text('LIVE MONITOR',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF1A8FD1),
              foregroundColor: Colors.white,
              minimumSize: const Size(double.infinity, 54),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14)),
              elevation: 3,
            ),
          ),
          const SizedBox(height: 12),
          ElevatedButton.icon(
            onPressed: _openChat,
            icon: const Icon(Icons.chat_rounded),
            label: const Text('OPEN CHAT',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF0D9E8A),
              foregroundColor: Colors.white,
              minimumSize: const Size(double.infinity, 54),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14)),
              elevation: 3,
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _disconnect,
            icon: const Icon(Icons.bluetooth_disabled_rounded,
                color: Color(0xFFD63031)),
            label: const Text('DISCONNECT',
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFFD63031))),
            style: OutlinedButton.styleFrom(
              side: const BorderSide(color: Color(0xFFD63031)),
              minimumSize: const Size(double.infinity, 48),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14)),
            ),
          ),
        ],
      );
    }

    if (_status == _ConnectionStatus.failed ||
        _status == _ConnectionStatus.disconnected) {
      return ElevatedButton.icon(
        onPressed: _connect,
        icon: const Icon(Icons.refresh_rounded),
        label: const Text('RETRY',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xFF1A8FD1),
          foregroundColor: Colors.white,
          minimumSize: const Size(double.infinity, 54),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          elevation: 3,
        ),
      );
    }

    if (_isBusy) {
      return ElevatedButton.icon(
        onPressed: null,
        icon: const SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
        ),
        label: const Text('CONNECTING…',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xFF1A8FD1).withOpacity(0.6),
          foregroundColor: Colors.white,
          minimumSize: const Size(double.infinity, 54),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          elevation: 0,
        ),
      );
    }

    // idle
    return ElevatedButton.icon(
      onPressed: _connect,
      icon: const Icon(Icons.bluetooth_connected_rounded),
      label: const Text('CONNECT',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
      style: ElevatedButton.styleFrom(
        backgroundColor: const Color(0xFF1A8FD1),
        foregroundColor: Colors.white,
        minimumSize: const Size(double.infinity, 54),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        elevation: 3,
      ),
    );
  }
}
