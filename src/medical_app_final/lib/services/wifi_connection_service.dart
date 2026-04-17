import 'dart:async';
import 'dart:convert';
import 'dart:io';

class WifiConnectionService {
  WifiConnectionService._();
  static final WifiConnectionService instance = WifiConnectionService._();

  Socket? _socket;
  StreamSubscription<List<int>>? _sub;

  final StreamController<List<int>> _dataController =
      StreamController<List<int>>.broadcast();
  final StreamController<void> _disconnectController =
      StreamController<void>.broadcast();

  Stream<List<int>> get dataStream => _dataController.stream;
  Stream<void> get onDisconnected => _disconnectController.stream;
  bool get isConnected => _socket != null;

  Future<bool> connect(
    String ip,
    int port, {
    Duration timeout = const Duration(seconds: 10),
  }) async {
    try {
      await disconnect();
      _socket = await Socket.connect(ip, port, timeout: timeout);
      _sub = _socket!.listen(
        (data) => _dataController.add(data),
        onError: (_) => _handleDisconnect(),
        onDone: _handleDisconnect,
        cancelOnError: false,
      );
      return true;
    } catch (_) {
      _socket = null;
      return false;
    }
  }

  void _handleDisconnect() {
    _sub?.cancel();
    _sub = null;
    _socket = null;
    _disconnectController.add(null);
  }

  Future<void> disconnect() async {
    _sub?.cancel();
    _sub = null;
    try {
      await _socket?.close();
    } catch (_) {}
    _socket = null;
  }

  Future<void> send(String data) async {
    if (_socket == null) return;
    try {
      _socket!.add(utf8.encode(data));
      await _socket!.flush();
    } catch (_) {}
  }
}
