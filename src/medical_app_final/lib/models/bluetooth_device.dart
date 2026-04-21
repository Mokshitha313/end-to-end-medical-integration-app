import 'package:flutter_blue_plus/flutter_blue_plus.dart';

// Known service UUIDs for medical devices
const _kAudioSensorServiceUuid = '12345678-1234-1234-1234-1234567890ab';
const _kEsp32NusServiceUuid    = '6e400001-b5a3-f393-e0a9-e50e24dcca9e';

class BluetoothDeviceModel {
  final String name;
  final String id;
  final int rssi;
  final bool isConnected;
  final BluetoothDevice bleDevice;
  final List<String> serviceUuids;

  BluetoothDeviceModel({
    required this.name,
    required this.id,
    required this.rssi,
    required this.bleDevice,
    this.isConnected = false,
    this.serviceUuids = const [],
  });

  factory BluetoothDeviceModel.fromScanResult(ScanResult result) {
    String deviceName = result.device.platformName;
    if (deviceName.isEmpty) {
      deviceName = result.advertisementData.advName;
    }
    if (deviceName.isEmpty) {
      deviceName = 'Unknown (${result.device.remoteId.str.substring(0, 8)}...)';
    }
    final uuids = result.advertisementData.serviceUuids
        .map((u) => u.toString().toLowerCase())
        .toList();
    return BluetoothDeviceModel(
      name: deviceName,
      id: result.device.remoteId.str,
      rssi: result.rssi,
      bleDevice: result.device,
      serviceUuids: uuids,
    );
  }

  /// Shows any medical / ESP32 device in the scan list.
  /// Checks both device name and advertised service UUIDs so devices
  /// whose names arrive empty (scan response not yet received) still appear.
  bool get isMedicalDevice {
    final nameLower = name.toLowerCase();
    final nameMatch =
        nameLower.contains('esp32') ||
        nameLower.contains('esp') ||
        nameLower.contains('arduino') ||
        nameLower.contains('medicare') ||
        nameLower.contains('medicodevice') ||
        nameLower.contains('medico') ||
        nameLower.contains('medic') ||
        nameLower.contains('nus') ||
        nameLower.contains('audio_stream') ||
        nameLower.contains('audio stream') ||
        nameLower.contains('audio');
    if (nameMatch) return true;
    // Fallback: match by advertised service UUID even when name is empty
    final uuidMatch = serviceUuids.any((u) =>
        u == _kAudioSensorServiceUuid || u == _kEsp32NusServiceUuid);
    return uuidMatch;
  }

  /// Alias kept so no other file breaks — isESP32 still works everywhere.
  bool get isESP32 => isMedicalDevice;

  /// True specifically for the audio sensor box.
  bool get isAudioSensor {
    final nameLower = name.toLowerCase();
    return nameLower.contains('medicodevice') ||
        nameLower.contains('audio_stream') ||
        nameLower.contains('audio stream') ||
        (nameLower.contains('medico') && !nameLower.contains('medicare'));
  }

  String get signalStrength {
    if (rssi >= -50) return 'Excellent';
    if (rssi >= -70) return 'Good';
    if (rssi >= -85) return 'Fair';
    return 'Poor';
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BluetoothDeviceModel &&
          runtimeType == other.runtimeType &&
          id == other.id;

  @override
  int get hashCode => id.hashCode;
}