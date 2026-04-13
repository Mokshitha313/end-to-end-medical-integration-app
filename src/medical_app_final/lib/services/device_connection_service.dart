import 'dart:async';
import 'dart:convert';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/bluetooth_device.dart';

enum DeviceConnectionStatus {
  disconnected,
  connecting,
  connected,
  failed,
}

class SavedDeviceInfo {
  final String id;
  final String name;
  final DateTime lastConnectedAt;

  const SavedDeviceInfo({
    required this.id,
    required this.name,
    required this.lastConnectedAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'last_connected_at': lastConnectedAt.toIso8601String(),
      };

  factory SavedDeviceInfo.fromJson(Map<String, dynamic> json) {
    return SavedDeviceInfo(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? 'Unknown Device',
      lastConnectedAt: DateTime.tryParse(
            json['last_connected_at'] as String? ?? '',
          ) ??
          DateTime.now(),
    );
  }
}

class DeviceConnectionService {
  DeviceConnectionService._();
  static final DeviceConnectionService instance = DeviceConnectionService._();

  static const String _savedDevicesKey = 'saved_ble_devices';

  final StreamController<bool> _connectionStateController =
      StreamController<bool>.broadcast();
    final StreamController<DeviceConnectionStatus> _statusController =
      StreamController<DeviceConnectionStatus>.broadcast();

  List<SavedDeviceInfo> _savedDevices = const [];
  BluetoothDeviceModel? _connectedDevice;
    BluetoothDeviceModel? _pendingDevice;
  StreamSubscription<BluetoothConnectionState>? _connectionSubscription;
  bool _isConnected = false;
    DeviceConnectionStatus _status = DeviceConnectionStatus.disconnected;
  // True only when disconnect is user-initiated (logout / explicit disconnect).
  // Prevents the app-level listener from force-redirecting on transient BLE blips.
  bool _intentionalDisconnect = false;

  Stream<bool> get connectionStateStream => _connectionStateController.stream;
    Stream<DeviceConnectionStatus> get connectionStatusStream => _statusController.stream;
  bool get isConnected => _isConnected;
    DeviceConnectionStatus get connectionStatus => _status;
  bool get intentionalDisconnect => _intentionalDisconnect;
  BluetoothDeviceModel? get connectedDevice => _connectedDevice;
    BluetoothDeviceModel? get pendingDevice => _pendingDevice;
  List<SavedDeviceInfo> get savedDevices => List.unmodifiable(_savedDevices);

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = prefs.getString(_savedDevicesKey);
    if (encoded == null || encoded.isEmpty) {
      _savedDevices = const [];
      return;
    }

    try {
      final decoded = jsonDecode(encoded);
      if (decoded is List) {
        _savedDevices = decoded
            .whereType<Map>()
            .map((row) => SavedDeviceInfo.fromJson(
            Map<String, dynamic>.from(row)))
            .toList();
      }
    } catch (_) {
      _savedDevices = const [];
    }
  }

  Future<void> registerConnectedDevice(BluetoothDeviceModel device) async {
    _intentionalDisconnect = false; // fresh connection — clear the flag
    _pendingDevice = null;
    _connectedDevice = device;
    await _saveDevice(device);
    _setStatus(DeviceConnectionStatus.connected);
    _setConnected(true);

    await _connectionSubscription?.cancel();
    _connectionSubscription =
        device.bleDevice.connectionState.listen((BluetoothConnectionState s) {
      if (s == BluetoothConnectionState.connected) {
        _pendingDevice = null;
        _setStatus(DeviceConnectionStatus.connected);
        _setConnected(true);
      } else {
        _setStatus(DeviceConnectionStatus.disconnected);
        _setConnected(false);
      }
    });
  }

  Future<void> disconnectActiveDevice() async {
    _intentionalDisconnect = true;
    try {
      await _connectedDevice?.bleDevice.disconnect();
    } catch (_) {}
    _setStatus(DeviceConnectionStatus.disconnected);
    _setConnected(false);
  }

  void clearRuntimeConnection() {
    _intentionalDisconnect = true;
    _pendingDevice = null;
    _setStatus(DeviceConnectionStatus.disconnected);
    _setConnected(false);
    _connectedDevice = null;
    _connectionSubscription?.cancel();
    _connectionSubscription = null;
  }

  void markConnecting(BluetoothDeviceModel device) {
    _intentionalDisconnect = false;
    _pendingDevice = device;
    _setStatus(DeviceConnectionStatus.connecting);
  }

  void markConnectionFailed() {
    _pendingDevice = null;
    _setStatus(DeviceConnectionStatus.failed);
    _setConnected(false);
  }

  Future<void> _saveDevice(BluetoothDeviceModel device) async {
    final now = DateTime.now();
    final list = List<SavedDeviceInfo>.from(_savedDevices);
    list.removeWhere((entry) => entry.id == device.id);
    list.insert(
      0,
      SavedDeviceInfo(id: device.id, name: device.name, lastConnectedAt: now),
    );

    _savedDevices = list;

    final prefs = await SharedPreferences.getInstance();
    final payload = jsonEncode(_savedDevices.map((e) => e.toJson()).toList());
    await prefs.setString(_savedDevicesKey, payload);
  }

  Future<void> forgetSavedDevice(String deviceId) async {
    final list = List<SavedDeviceInfo>.from(_savedDevices);
    list.removeWhere((entry) => entry.id == deviceId);
    _savedDevices = list;
    final prefs = await SharedPreferences.getInstance();
    final payload = jsonEncode(_savedDevices.map((e) => e.toJson()).toList());
    await prefs.setString(_savedDevicesKey, payload);
  }

  void _setConnected(bool value) {
    if (_isConnected == value) return;

    _isConnected = value;
    if (!value) {
      _connectedDevice = null;
    }
    _connectionStateController.add(value);
  }

  void _setStatus(DeviceConnectionStatus value) {
    if (_status == value) return;
    _status = value;
    _statusController.add(value);
  }
}