import 'package:flutter_blue_plus/flutter_blue_plus.dart';

class BluetoothDeviceModel {
  final String name;
  final String id;
  final int rssi;
  final bool isConnected;
  final BluetoothDevice bleDevice;

  BluetoothDeviceModel({
    required this.name,
    required this.id,
    required this.rssi,
    required this.bleDevice,
    this.isConnected = false,
  });

  factory BluetoothDeviceModel.fromScanResult(ScanResult result) {
    String deviceName = result.device.platformName;
    if (deviceName.isEmpty) {
      deviceName = result.advertisementData.advName;
    }
    if (deviceName.isEmpty) {
      deviceName = 'Unknown (${result.device.remoteId.str.substring(0, 8)}...)';
    }
    return BluetoothDeviceModel(
      name: deviceName,
      id: result.device.remoteId.str,
      rssi: result.rssi,
      bleDevice: result.device,
    );
  }

  /// Shows any medical / ESP32 device in the scan list.
  /// Includes audio sensor "medicodevice" alongside existing ESP32-MediCare.
  bool get isMedicalDevice {
    final nameLower = name.toLowerCase();
    return nameLower.contains('esp32') ||
        nameLower.contains('esp') ||
        nameLower.contains('arduino') ||
        nameLower.contains('medicare') ||
        nameLower.contains('medicodevice') || // ← audio sensor exact name
        nameLower.contains('medico') ||       // ← catches any medico variant
        nameLower.contains('medic') ||
        nameLower.contains('nus') ||
        nameLower.contains('audio_stream') || // ← Audio_Stream_Device
        nameLower.contains('audio stream');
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