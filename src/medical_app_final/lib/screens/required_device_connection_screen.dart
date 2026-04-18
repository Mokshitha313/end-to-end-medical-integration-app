import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../bluetooth_permission_page.dart';
import '../models/bluetooth_device.dart';
import '../services/api_service.dart';
import '../services/device_connection_service.dart';
import '../main.dart' show DashboardPage, AuthPage;
import 'connect_device_screen.dart';
import 'wifi_connect_screen.dart';

class RequiredDeviceConnectionScreen extends StatefulWidget {
  const RequiredDeviceConnectionScreen({super.key});

  @override
  State<RequiredDeviceConnectionScreen> createState() =>
      _RequiredDeviceConnectionScreenState();
}

class _RequiredDeviceConnectionScreenState
    extends State<RequiredDeviceConnectionScreen> {
  bool _isNavigating = false;

  Future<void> _openScanAndConnect() async {
    if (_isNavigating) return;
    _isNavigating = true;

    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            const BluetoothPermissionPage(requiredConnectionFlow: true),
      ),
    );

    _isNavigating = false;
    if (!mounted) return;

    if (DeviceConnectionService.instance.isConnected) {
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const DashboardPage()),
        (route) => false,
      );
    } else {
      setState(() {});
    }
  }

  Future<void> _connectSavedDevice(SavedDeviceInfo saved) async {
    if (saved.type == SavedDeviceInfo.typeWifi) {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => WifiConnectScreen(initialSsid: saved.id),
        ),
      );
      return;
    }

    final model = BluetoothDeviceModel(
      name: saved.name,
      id: saved.id,
      rssi: -100,
      bleDevice: BluetoothDevice.fromId(saved.id),
    );

    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ConnectDeviceScreen(
          device: model,
          launchHomeOnConnect: true,
        ),
      ),
    );

    if (!mounted) return;
    if (DeviceConnectionService.instance.isConnected) {
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const DashboardPage()),
        (route) => false,
      );
    }
  }

  Future<void> _openWifiConnect([String? initialSsid]) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => WifiConnectScreen(initialSsid: initialSsid)),
    );
    // WifiConnectScreen navigates to DashboardPage directly on success,
    // so no further navigation needed here.
  }

  Future<void> _logout() async {
    await ApiService.logout();
    DeviceConnectionService.instance.clearRuntimeConnection();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const AuthPage()),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final savedDevices = DeviceConnectionService.instance.savedDevices;

    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: const Color(0xFFF0F6FC),
        appBar: AppBar(
          automaticallyImplyLeading: false,
          backgroundColor: const Color(0xFF1A8FD1),
          title: const Text(
            'Connect Device',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
          ),
          actions: [
            IconButton(
              icon: const Icon(Icons.logout, color: Colors.white),
              onPressed: _logout,
              tooltip: 'Logout',
            ),
          ],
        ),
        body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: [
                    BoxShadow(
                        color: const Color(0xFF1A8FD1).withValues(alpha: 0.08),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Device connection is required',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF0D3B66),
                      ),
                    ),
                    SizedBox(height: 8),
                    Text(
                      'Connect your medical device via Bluetooth or WiFi to continue.',
                      style: TextStyle(fontSize: 13, color: Color(0xFF5E7A99)),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              ElevatedButton.icon(
                onPressed: _openScanAndConnect,
                icon: const Icon(Icons.bluetooth_searching_rounded),
                label: const Text(
                  'SCAN AND CONNECT (BLUETOOTH)',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF1A8FD1),
                  foregroundColor: Colors.white,
                  minimumSize: const Size(double.infinity, 52),
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _openWifiConnect,
                icon: const Icon(Icons.wifi_rounded),
                label: const Text(
                  'CONNECT VIA WIFI',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF1A8FD1),
                  side: const BorderSide(color: Color(0xFF1A8FD1), width: 1.5),
                  minimumSize: const Size(double.infinity, 52),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                'Saved Devices',
                style: TextStyle(
                  color: Colors.grey[700],
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              if (savedDevices.isEmpty)
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Text(
                    'No previously connected devices yet.',
                    style: TextStyle(color: Color(0xFF5E7A99)),
                  ),
                )
              else
                ...savedDevices.map((saved) {
                  final isWifi = saved.type == SavedDeviceInfo.typeWifi;
                  return Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    child: Material(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      child: ListTile(
                        leading: Icon(
                          isWifi ? Icons.wifi_rounded : Icons.memory_rounded,
                          color: const Color(0xFF1A8FD1),
                        ),
                        title: Text(saved.name),
                        subtitle: Text(
                          isWifi ? 'WiFi network' : 'Bluetooth device',
                          style: const TextStyle(color: Color(0xFF5E7A99)),
                        ),
                        trailing: PopupMenuButton<String>(
                          onSelected: (value) async {
                            if (value == 'forget') {
                              await DeviceConnectionService.instance.forgetSavedDevice(
                                  saved.id, saved.type);
                              if (!mounted) return;
                              setState(() {});
                            }
                          },
                          itemBuilder: (_) => [
                            const PopupMenuItem(
                              value: 'forget',
                              child: Text('Forget device'),
                            ),
                          ],
                          icon: const Icon(Icons.more_vert, color: Color(0xFF1A8FD1)),
                        ),
                        onTap: () => _connectSavedDevice(saved),
                      ),
                    ),
                  );
                }),
            ],
          ),
        ),
      ),
      ),
    );
  }
}
