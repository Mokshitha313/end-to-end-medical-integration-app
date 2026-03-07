import 'package:flutter_blue_plus/flutter_blue_plus.dart';

class BluetoothDeviceModel {
  final String name;
  final String id;
  final int rssi;
  final bool isConnected;
  final Map<String, dynamic>? advertisementData;
  final BluetoothDevice bleDevice;

  BluetoothDeviceModel({
    required this.name,
    required this.id,
    required this.rssi,
    required this.bleDevice,
    this.isConnected = false,
    this.advertisementData,
  });

  factory BluetoothDeviceModel.fromScanResult(dynamic result) {
    return BluetoothDeviceModel(
      name: result.device.platformName.isNotEmpty
          ? result.device.platformName
          : result.advertisementData?.localName?.isNotEmpty == true
              ? result.advertisementData.localName
              : 'Unknown (${result.device.remoteId.str.substring(0, 8)}...)',
      id: result.device.remoteId.str,
      rssi: result.rssi,
      bleDevice: result.device,
      advertisementData: result.advertisementData?.manufacturerData,
    );
  }

  bool get isESP32 {
    final nameLower = name.toLowerCase();
    // Check name keywords
    if (nameLower.contains('esp32') ||
        nameLower.contains('esp') ||
        nameLower.contains('arduino') ||
        nameLower.contains('medicare') ||
        nameLower.contains('nus')) {
      return true;
    }
    // Check if device advertises the NUS service UUID
    return false;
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