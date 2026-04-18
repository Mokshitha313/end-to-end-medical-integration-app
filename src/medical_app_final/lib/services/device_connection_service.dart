import 'dart:async';
import 'dart:convert';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/bluetooth_device.dart';
import '../models/wifi_device_model.dart';
import 'wifi_connection_service.dart';

enum DeviceConnectionStatus {
  disconnected,
  connecting,
  connected,
  failed,
}

enum ConnectionType { none, bluetooth, wifi }

class SavedDeviceInfo {
  static const String typeBle = 'ble';
  static const String typeWifi = 'wifi';

  final String id;
  final String name;
  final String type;
  final DateTime lastConnectedAt;

  const SavedDeviceInfo({
    required this.id,
    required this.name,
    required this.type,
    required this.lastConnectedAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'type': type,
        'last_connected_at': lastConnectedAt.toIso8601String(),
      };

  factory SavedDeviceInfo.fromJson(Map<String, dynamic> json) {
    return SavedDeviceInfo(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? 'Unknown Device',
      type: json['type'] as String? ?? SavedDeviceInfo.typeBle,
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

  static const String _savedDevicesKey = 'saved_devices';

  final StreamController<bool> _connectionStateController =
      StreamController<bool>.broadcast();
  final StreamController<DeviceConnectionStatus> _statusController =
      StreamController<DeviceConnectionStatus>.broadcast();

  List<SavedDeviceInfo> _savedDevices = const [];
  BluetoothDeviceModel? _connectedDevice;
  WifiDeviceModel? _connectedWifiDevice;
  BluetoothDeviceModel? _pendingDevice;
  StreamSubscription<BluetoothConnectionState>? _connectionSubscription;
  StreamSubscription<void>? _wifiDisconnectSubscription;
  bool _isConnected = false;
  DeviceConnectionStatus _status = DeviceConnectionStatus.disconnected;
  ConnectionType _connectionType = ConnectionType.none;
  bool _intentionalDisconnect = false;

  Stream<bool> get connectionStateStream => _connectionStateController.stream;
  Stream<DeviceConnectionStatus> get connectionStatusStream => _statusController.stream;
  bool get isConnected => _isConnected;
  DeviceConnectionStatus get connectionStatus => _status;
  ConnectionType get connectionType => _connectionType;
  bool get intentionalDisconnect => _intentionalDisconnect;
  BluetoothDeviceModel? get connectedDevice => _connectedDevice;
  WifiDeviceModel? get connectedWifiDevice => _connectedWifiDevice;
  BluetoothDeviceModel? get pendingDevice => _pendingDevice;
  List<SavedDeviceInfo> get savedDevices => List.unmodifiable(_savedDevices);
  List<SavedDeviceInfo> get savedBluetoothDevices =>
      _savedDevices.where((entry) => entry.type == SavedDeviceInfo.typeBle).toList();
  List<SavedDeviceInfo> get savedWifiDevices =>
      _savedDevices.where((entry) => entry.type == SavedDeviceInfo.typeWifi).toList();

  /// Display name of whatever device is currently connected (BLE or WiFi).
  String? get connectedDeviceName =>
      _connectedDevice?.name ?? _connectedWifiDevice?.name;

  /// Display id of whatever device is currently connected (BLE or WiFi).
  String? get connectedDeviceId =>
      _connectedDevice?.id ?? _connectedWifiDevice?.id;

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

  // ── BLE connection ──────────────────────────────────────────────────────────

  Future<void> registerConnectedDevice(BluetoothDeviceModel device) async {
    _intentionalDisconnect = false;
    _pendingDevice = null;
    _connectedDevice = device;
    _connectedWifiDevice = null;
    _connectionType = ConnectionType.bluetooth;
    await _saveSavedDevice(SavedDeviceInfo(
      id: device.id,
      name: device.name,
      type: SavedDeviceInfo.typeBle,
      lastConnectedAt: DateTime.now(),
    ));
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

  // ── WiFi connection ─────────────────────────────────────────────────────────

  Future<void> registerWifiConnection(WifiDeviceModel device) async {
    _intentionalDisconnect = false;
    _connectedDevice = null;
    _pendingDevice = null;
    _connectedWifiDevice = device;
    _connectionType = ConnectionType.wifi;
    await _saveSavedDevice(SavedDeviceInfo(
      id: device.name,
      name: device.name,
      type: SavedDeviceInfo.typeWifi,
      lastConnectedAt: DateTime.now(),
    ));
    _setStatus(DeviceConnectionStatus.connected);
    _setConnected(true);

    await _wifiDisconnectSubscription?.cancel();
    _wifiDisconnectSubscription =
        WifiConnectionService.instance.onDisconnected.listen((_) {
      if (!_intentionalDisconnect) {
        _setStatus(DeviceConnectionStatus.disconnected);
        _setConnected(false);
      }
    });
  }

  // ── Disconnect / clear ──────────────────────────────────────────────────────

  Future<void> disconnectActiveDevice() async {
    _intentionalDisconnect = true;
    if (_connectionType == ConnectionType.wifi) {
      await WifiConnectionService.instance.disconnect();
    } else {
      try {
        await _connectedDevice?.bleDevice.disconnect();
      } catch (_) {}
    }
    _setStatus(DeviceConnectionStatus.disconnected);
    _setConnected(false);
  }

  void clearRuntimeConnection() {
    _intentionalDisconnect = true;
    _pendingDevice = null;
    _connectionType = ConnectionType.none;
    _setStatus(DeviceConnectionStatus.disconnected);
    _setConnected(false);
    _connectedDevice = null;
    _connectedWifiDevice = null;
    _connectionSubscription?.cancel();
    _connectionSubscription = null;
    _wifiDisconnectSubscription?.cancel();
    _wifiDisconnectSubscription = null;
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

  Future<void> _saveSavedDevice(SavedDeviceInfo entry) async {
    final list = List<SavedDeviceInfo>.from(_savedDevices);
    list.removeWhere(
        (existing) => existing.id == entry.id && existing.type == entry.type);
    list.insert(0, entry);

    _savedDevices = list;

    final prefs = await SharedPreferences.getInstance();
    final payload = jsonEncode(_savedDevices.map((e) => e.toJson()).toList());
    await prefs.setString(_savedDevicesKey, payload);
  }

  Future<void> forgetSavedDevice(String deviceId, String type) async {
    final list = List<SavedDeviceInfo>.from(_savedDevices);
    list.removeWhere((entry) => entry.id == deviceId && entry.type == type);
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
      _connectedWifiDevice = null;
      _connectionType = ConnectionType.none;
    }
    _connectionStateController.add(value);
  }

  void _setStatus(DeviceConnectionStatus value) {
    if (_status == value) return;
    _status = value;
    _statusController.add(value);
  }
}
