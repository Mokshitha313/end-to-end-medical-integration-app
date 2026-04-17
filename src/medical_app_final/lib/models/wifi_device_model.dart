class WifiDeviceModel {
  final String name;
  final String ip;
  final int port;

  const WifiDeviceModel({
    required this.name,
    required this.ip,
    required this.port,
  });

  String get id => '$ip:$port';

  Map<String, dynamic> toJson() => {'name': name, 'ip': ip, 'port': port};

  factory WifiDeviceModel.fromJson(Map<String, dynamic> json) => WifiDeviceModel(
        name: json['name'] as String? ?? 'WiFi Device',
        ip: json['ip'] as String? ?? '',
        port: json['port'] as int? ?? 80,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is WifiDeviceModel && id == other.id;

  @override
  int get hashCode => id.hashCode;
}
