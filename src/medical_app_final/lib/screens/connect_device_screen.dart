import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import '../models/bluetooth_device.dart';
import '../models/patient_model.dart';
import '../services/api_service.dart';
import '../services/device_connection_service.dart';
import '../main.dart' show DashboardPage;
import 'chat_screen.dart';
import 'live_data_screen.dart';
import 'required_device_connection_screen.dart';

enum _ConnectionStatus {
  idle, connecting, discovering, connected, failed, disconnected
}

class ConnectDeviceScreen extends StatefulWidget {
  final BluetoothDeviceModel device;
  final bool launchHomeOnConnect;

  const ConnectDeviceScreen({
    super.key,
    required this.device,
    this.launchHomeOnConnect = false,
  });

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
        vsync: this, duration: const Duration(milliseconds: 900))
      ..repeat(reverse: true);
    _pulseAnim = Tween<double>(begin: 0.95, end: 1.05).animate(
        CurvedAnimation(parent: _pulseCtrl, curve: Curves.easeInOut));

    _connSubscription =
        widget.device.bleDevice.connectionState.listen(_onConnectionStateChange);
    WidgetsBinding.instance.addPostFrameCallback((_) => _connect());
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    _connSubscription?.cancel();
    super.dispose();
  }

  void _onConnectionStateChange(BluetoothConnectionState state) {
    if (!mounted) return;
    if (_isBusy) {
      return;
    }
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
    DeviceConnectionService.instance.markConnecting(widget.device);
    try {
      await widget.device.bleDevice.connect(
        timeout: const Duration(seconds: 15),
        autoConnect: false,
        license: License.free,
      );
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
      await DeviceConnectionService.instance.registerConnectedDevice(widget.device);

      if (!mounted) return;
      if (widget.launchHomeOnConnect) {
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const DashboardPage()),
          (route) => false,
        );
        return;
      }
    } catch (e) {
      if (!mounted) return;
      DeviceConnectionService.instance.markConnectionFailed();
      setState(() {
        _status = _ConnectionStatus.failed;
        _statusMessage = 'Connection failed';
        _errorMessage = e.toString();
      });
    }
  }

  Future<void> _disconnect() async {
    // Mark as intentional so the global listener doesn't force-redirect
    DeviceConnectionService.instance.clearRuntimeConnection();
    try { await widget.device.bleDevice.disconnect(); } catch (_) {}
  }

  /// Disconnect and navigate all the way back to the connect-device screen.
  Future<void> _disconnectAndGoToConnect() async {
    await _disconnect();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const RequiredDeviceConnectionScreen()),
      (route) => false,
    );
  }

  // ── Patient picker → Live Monitor ────────────────────────────────────────
  Future<void> _openLiveMonitor() async {
    if (!mounted) return;

    final result = await ApiService.getPatients();
    if (!mounted) return;

    List<PatientModel> patients = [];
    if (result.success && result.data != null) {
      patients = (result.data as List)
          .map((j) => PatientModel.fromJson(j as Map<String, dynamic>))
          .toList();
    }

    if (!mounted) return;
    final selected = await showModalBottomSheet<PatientModel>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _PatientPickerSheet(patients: patients),
    );

    if (!mounted) return;

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => LiveDataScreen(
          device: widget.device,
          patient: selected,
        ),
      ),
    );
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

  Color get _statusColor {
    switch (_status) {
      case _ConnectionStatus.connected:    return const Color(0xFF0D9E8A);
      case _ConnectionStatus.failed:
      case _ConnectionStatus.disconnected: return const Color(0xFFD63031);
      case _ConnectionStatus.connecting:
      case _ConnectionStatus.discovering:  return const Color(0xFF1A8FD1);
      default:                             return Colors.grey;
    }
  }

  IconData get _statusIcon {
    switch (_status) {
      case _ConnectionStatus.connected:    return Icons.check_circle_rounded;
      case _ConnectionStatus.failed:       return Icons.cancel_rounded;
      case _ConnectionStatus.disconnected: return Icons.bluetooth_disabled_rounded;
      default:                             return Icons.bluetooth_searching_rounded;
    }
  }

  bool get _isBusy =>
      _status == _ConnectionStatus.connecting ||
      _status == _ConnectionStatus.discovering;

  String get _connectionLabel {
    switch (_status) {
      case _ConnectionStatus.connecting:   return 'Connecting…';
      case _ConnectionStatus.discovering:  return 'Discovering Services…';
      case _ConnectionStatus.connected:    return 'Connected';
      case _ConnectionStatus.failed:       return 'Failed';
      case _ConnectionStatus.disconnected: return 'Disconnected';
      default:                             return 'Ready';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF0F6FC),
      appBar: AppBar(
        backgroundColor: const Color(0xFF1A8FD1),
        elevation: 0,
        // ── Back button: just pop, never force-disconnect ─────────────────
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Row(children: [
          Icon(Icons.memory, color: Colors.white, size: 22),
          SizedBox(width: 10),
          Text('Device Status',
              style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 18)),
        ]),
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

  Widget _buildDeviceCard() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(color: const Color(0xFF1A8FD1).withOpacity(0.1),
              blurRadius: 12, offset: const Offset(0, 4))
        ],
      ),
      child: Row(children: [
        ScaleTransition(
          scale: _isBusy ? _pulseAnim : const AlwaysStoppedAnimation(1.0),
          child: Container(
            width: 64, height: 64,
            decoration: BoxDecoration(
                color: _statusColor.withOpacity(0.15),
                borderRadius: BorderRadius.circular(16)),
            child: Icon(Icons.memory, color: _statusColor, size: 34),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(widget.device.name,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold,
                  color: Color(0xFF0D3B66))),
          const SizedBox(height: 4),
          Text(widget.device.id,
              style: TextStyle(fontSize: 11, color: Colors.grey[500])),
          const SizedBox(height: 8),
          Row(children: [
            Icon(Icons.signal_cellular_alt, size: 14,
                color: _signalColor(widget.device.rssi)),
            const SizedBox(width: 4),
            Text('${widget.device.rssi} dBm · ${widget.device.signalStrength}',
                style: TextStyle(fontSize: 12,
                    color: _signalColor(widget.device.rssi),
                    fontWeight: FontWeight.w500)),
          ]),
        ])),
      ]),
    );
  }

  Color _signalColor(int rssi) {
    if (rssi >= -50) return const Color(0xFF0D9E8A);
    if (rssi >= -70) return const Color(0xFF1A8FD1);
    if (rssi >= -85) return const Color(0xFFE8A020);
    return const Color(0xFFD63001);
  }

  Widget _buildStatusCard() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: _statusColor.withOpacity(0.07),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _statusColor.withOpacity(0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            if (_isBusy)
              SizedBox(
                width: 24, height: 24,
                child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    valueColor: AlwaysStoppedAnimation<Color>(_statusColor)))
            else
              Icon(_statusIcon, color: _statusColor, size: 26),
            const SizedBox(width: 14),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_connectionLabel,
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700,
                      color: _statusColor)),
              const SizedBox(height: 3),
              Text(_statusMessage,
                  style: TextStyle(fontSize: 13, color: Colors.grey[600])),
              if (_errorMessage != null) ...[
                const SizedBox(height: 6),
                Text(_errorMessage!,
                    style: const TextStyle(fontSize: 11, color: Color(0xFFD63031)),
                    maxLines: 3, overflow: TextOverflow.ellipsis),
              ],
            ])),
          ]),
          const SizedBox(height: 16),
          _buildConnectionStatusIndicators(),
        ],
      ),
    );
  }

  Widget _buildConnectionStatusIndicators() {
    return Row(
      children: [
        Expanded(
          child: _buildStatusIndicator(
            'Connecting',
            _status == _ConnectionStatus.connecting,
            const Color(0xFF1A8FD1),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _buildStatusIndicator(
            'Discovery',
            _status == _ConnectionStatus.discovering,
            const Color(0xFF1A8FD1),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _buildStatusIndicator(
            'Connected',
            _status == _ConnectionStatus.connected,
            const Color(0xFF0D9E8A),
          ),
        ),
      ],
    );
  }

  Widget _buildStatusIndicator(String label, bool isActive, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 0),
      decoration: BoxDecoration(
        color: isActive ? color.withOpacity(0.15) : Colors.grey.withOpacity(0.05),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isActive ? color : Colors.grey.withOpacity(0.2),
          width: 1.5,
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: isActive ? color : Colors.grey[400],
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: isActive ? color : Colors.grey[600],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildServicesCard() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(color: const Color(0xFF1A8FD1).withOpacity(0.08),
              blurRadius: 10, offset: const Offset(0, 3))
        ],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.settings_input_component_rounded,
              color: Color(0xFF1A8FD1), size: 20),
          const SizedBox(width: 8),
          Text(
            '${_services.length} BLE Service${_services.length != 1 ? 's' : ''} Discovered',
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold,
                color: Color(0xFF0D3B66)),
          ),
        ]),
        const SizedBox(height: 14),
        ..._services.map((svc) => _buildServiceTile(svc)),
      ]),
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
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(isUart ? Icons.chat_bubble_rounded : Icons.widgets_rounded,
              size: 16,
              color: isUart ? const Color(0xFF0D9E8A) : Colors.grey[500]),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              isUart ? 'UART Service (NUS)' : 'Service',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600,
                  color: isUart ? const Color(0xFF0D9E8A) : Colors.grey[700]),
            ),
          ),
          if (isUart)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                  color: const Color(0xFF0D9E8A).withOpacity(0.15),
                  borderRadius: BorderRadius.circular(8)),
              child: const Text('NUS',
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold,
                      color: Color(0xFF0D9E8A))),
            ),
        ]),
        const SizedBox(height: 4),
        Text(uuidShort,
            style: TextStyle(fontSize: 10, color: Colors.grey[400])),
        if (svc.characteristics.isNotEmpty) ...[
          const SizedBox(height: 8),
          ...svc.characteristics.map((c) => _buildCharTile(c)),
        ],
      ]),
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
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Icon(Icons.arrow_right_rounded, size: 14, color: Colors.grey),
        const SizedBox(width: 4),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(c.characteristicUuid.toString().toUpperCase(),
              style: TextStyle(fontSize: 10, color: Colors.grey[500])),
          if (props.isNotEmpty)
            Wrap(spacing: 4, runSpacing: 2, children: props.map((p) =>
              Container(
                margin: const EdgeInsets.only(top: 3),
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                    color: const Color(0xFF1A8FD1).withOpacity(0.1),
                    borderRadius: BorderRadius.circular(4)),
                child: Text(p, style: const TextStyle(
                    fontSize: 9, color: Color(0xFF1A8FD1),
                    fontWeight: FontWeight.w600)),
              )).toList()),
        ])),
      ]),
    );
  }

  Widget _buildActionButtons() {
    if (_status == _ConnectionStatus.connected) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (widget.launchHomeOnConnect) ...[
          ElevatedButton.icon(
            onPressed: () {
              Navigator.of(context).pushAndRemoveUntil(
                MaterialPageRoute(builder: (_) => const DashboardPage()),
                (route) => false,
              );
            },
            icon: const Icon(Icons.home_rounded),
            label: const Text('CONTINUE TO HOME',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF0D9E8A),
              foregroundColor: Colors.white,
              minimumSize: const Size(double.infinity, 54),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              elevation: 3,
            ),
          ),
          const SizedBox(height: 12),
        ],
        ElevatedButton.icon(
          onPressed: _openLiveMonitor,
          icon: const Icon(Icons.monitor_heart_rounded),
          label: const Text('LIVE MONITOR',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF1A8FD1), foregroundColor: Colors.white,
            minimumSize: const Size(double.infinity, 54),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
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
            backgroundColor: const Color(0xFF0D9E8A), foregroundColor: Colors.white,
            minimumSize: const Size(double.infinity, 54),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            elevation: 3,
          ),
        ),
        const SizedBox(height: 12),
        // ── Explicit disconnect ─────────────────────────────────────────────
        // Tapping this disconnects AND navigates to the connect screen.
        OutlinedButton.icon(
          onPressed: _disconnectAndGoToConnect,
          icon: const Icon(Icons.bluetooth_disabled_rounded,
              color: Color(0xFFD63031)),
          label: const Text('DISCONNECT',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600,
                  color: Color(0xFFD63031))),
          style: OutlinedButton.styleFrom(
            side: const BorderSide(color: Color(0xFFD63031)),
            minimumSize: const Size(double.infinity, 48),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
        ),
      ]);
    }

    if (_status == _ConnectionStatus.failed ||
        _status == _ConnectionStatus.disconnected) {
      return ElevatedButton.icon(
        onPressed: _connect,
        icon: const Icon(Icons.refresh_rounded),
        label: const Text('RETRY',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xFF1A8FD1), foregroundColor: Colors.white,
          minimumSize: const Size(double.infinity, 54),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          elevation: 3,
        ),
      );
    }

    if (_isBusy) {
      return ElevatedButton.icon(
        onPressed: null,
        icon: const SizedBox(width: 18, height: 18,
            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)),
        label: const Text('CONNECTING…',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xFF1A8FD1).withOpacity(0.6),
          foregroundColor: Colors.white,
          minimumSize: const Size(double.infinity, 54),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          elevation: 0,
        ),
      );
    }

    return ElevatedButton.icon(
      onPressed: _connect,
      icon: const Icon(Icons.bluetooth_connected_rounded),
      label: const Text('CONNECT',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
      style: ElevatedButton.styleFrom(
        backgroundColor: const Color(0xFF1A8FD1), foregroundColor: Colors.white,
        minimumSize: const Size(double.infinity, 54),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        elevation: 3,
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Patient Picker Bottom Sheet
// ─────────────────────────────────────────────────────────────────────────────

class _PatientPickerSheet extends StatelessWidget {
  final List<PatientModel> patients;

  const _PatientPickerSheet({required this.patients});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFFF0F6FC),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 40, height: 4,
              decoration: BoxDecoration(
                color: Colors.grey[300],
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 16),
          const Row(children: [
            Icon(Icons.person_search_rounded,
                color: Color(0xFF1A8FD1), size: 22),
            SizedBox(width: 10),
            Text('Select Patient',
                style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF0D3B66))),
          ]),
          const SizedBox(height: 4),
          const Text('Choose the patient for this recording session',
              style: TextStyle(fontSize: 13, color: Color(0xFF5E7A99))),
          const SizedBox(height: 16),
          if (patients.isEmpty)
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(children: [
                Icon(Icons.person_off_rounded,
                    size: 44, color: Colors.grey[300]),
                const SizedBox(height: 12),
                const Text('No patients found',
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF5E7A99))),
                const SizedBox(height: 4),
                const Text('Add patients from the Dashboard first',
                    style: TextStyle(fontSize: 12, color: Color(0xFF5E7A99))),
              ]),
            )
          else
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(context).size.height * 0.45,
              ),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: patients.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (_, i) {
                  final p = patients[i];
                  final colors = [
                    const Color(0xFF1A8FD1),
                    const Color(0xFF0D9E8A),
                    const Color(0xFF6C5CE7),
                    const Color(0xFFE8A020),
                    const Color(0xFFD63031),
                  ];
                  final color = colors[p.name.codeUnitAt(0) % colors.length];
                  return Material(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    elevation: 1,
                    shadowColor: color.withOpacity(0.15),
                    child: InkWell(
                      onTap: () => Navigator.pop(context, p),
                      borderRadius: BorderRadius.circular(14),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Row(children: [
                          CircleAvatar(
                            radius: 24,
                            backgroundColor: color.withOpacity(0.15),
                            child: Text(p.initials,
                                style: TextStyle(
                                    color: color,
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold)),
                          ),
                          const SizedBox(width: 14),
                          Expanded(child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(p.name,
                                  style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF0D3B66))),
                              const SizedBox(height: 2),
                              Text(
                                '${p.age} yrs  •  ${p.gender}'
                                '${p.bloodGroup != null ? '  •  ${p.bloodGroup}' : ''}',
                                style: TextStyle(
                                    fontSize: 12, color: Colors.grey[500]),
                              ),
                            ],
                          )),
                          Icon(Icons.chevron_right_rounded,
                              color: color, size: 22),
                        ]),
                      ),
                    ),
                  );
                },
              ),
            ),
          const SizedBox(height: 14),
          OutlinedButton.icon(
            onPressed: () => Navigator.pop(context, null),
            icon: const Icon(Icons.skip_next_rounded,
                color: Color(0xFF5E7A99), size: 18),
            label: const Text('Skip — Record without patient',
                style: TextStyle(
                    color: Color(0xFF5E7A99),
                    fontSize: 13)),
            style: OutlinedButton.styleFrom(
              side: BorderSide(color: Colors.grey.withOpacity(0.3)),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
              padding: const EdgeInsets.symmetric(vertical: 12),
            ),
          ),
        ],
      ),
    );
  }
}