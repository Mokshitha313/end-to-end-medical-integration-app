import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Part 5 – Chat Interface (App ↔ ESP32)
//
// Uses the Nordic UART Service (NUS) — the standard BLE UART profile for ESP32:
//   Service  : 6E400001-B5A3-F393-E0A9-E50E24DCCA9E
//   TX (write): 6E400002-B5A3-F393-E0A9-E50E24DCCA9E  (App → ESP32)
//   RX (notify): 6E400003-B5A3-F393-E0A9-E50E24DCCA9E (ESP32 → App)
// ─────────────────────────────────────────────────────────────────────────────

const _uartServiceUuid = '6e400001-b5a3-f393-e0a9-e50e24dcca9e';
const _uartTxCharUuid = '6e400002-b5a3-f393-e0a9-e50e24dcca9e'; // write
const _uartRxCharUuid = '6e400003-b5a3-f393-e0a9-e50e24dcca9e'; // notify

class _ChatMessage {
  final String text;
  final bool fromApp; // true = sent by app, false = received from ESP32
  final DateTime time;

  const _ChatMessage({
    required this.text,
    required this.fromApp,
    required this.time,
  });
}

class ChatScreen extends StatefulWidget {
  final BluetoothDevice device;
  final String deviceName;

  const ChatScreen({
    super.key,
    required this.device,
    required this.deviceName,
  });

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final List<_ChatMessage> _messages = [];
  final TextEditingController _inputCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  final FocusNode _focusNode = FocusNode();

  BluetoothCharacteristic? _txChar; // app writes here  → ESP32
  BluetoothCharacteristic? _rxChar; // ESP32 notifies  → app reads here
  StreamSubscription<List<int>>? _rxSubscription;
  StreamSubscription<BluetoothConnectionState>? _connSubscription;

  bool _isReady = false; // UART characteristics found & subscribed
  bool _isConnected = true;
  String _initMessage = 'Setting up BLE UART…';

  // Buffer: ESP32 may send data in chunks – we reassemble per newline
  final StringBuffer _receiveBuffer = StringBuffer();

  @override
  void initState() {
    super.initState();

    _connSubscription =
        widget.device.connectionState.listen(_onConnectionStateChanged);

    _setupUart();
  }

  @override
  void dispose() {
    _rxSubscription?.cancel();
    _connSubscription?.cancel();
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  // ─── BLE setup ──────────────────────────────────────────────────────────────

  Future<void> _setupUart() async {
    try {
      // Services should already be discovered from ConnectDeviceScreen,
      // but call again if list is empty (safety).
      List<BluetoothService> services = widget.device.servicesList;
      if (services.isEmpty) {
        services = await widget.device.discoverServices();
      }

      BluetoothService? uartService;
      for (final svc in services) {
        if (svc.serviceUuid.toString().toLowerCase() == _uartServiceUuid) {
          uartService = svc;
          break;
        }
      }

      if (uartService == null) {
        // Try any service that has write + notify characteristics as fallback
        for (final svc in services) {
          bool hasWrite = false, hasNotify = false;
          for (final c in svc.characteristics) {
            if (c.properties.write || c.properties.writeWithoutResponse) {
              hasWrite = true;
            }
            if (c.properties.notify || c.properties.indicate) hasNotify = true;
          }
          if (hasWrite && hasNotify) {
            uartService = svc;
            break;
          }
        }
      }

      if (uartService == null) {
        if (!mounted) return;
        setState(() {
          _initMessage =
              'No compatible UART service found.\nMake sure the ESP32 is running NUS firmware.';
        });
        return;
      }

      // Locate TX and RX characteristics
      for (final c in uartService.characteristics) {
        final uuid = c.characteristicUuid.toString().toLowerCase();
        if (uuid == _uartTxCharUuid ||
            c.properties.write ||
            c.properties.writeWithoutResponse) {
          _txChar ??= c;
        }
        if (uuid == _uartRxCharUuid ||
            c.properties.notify ||
            c.properties.indicate) {
          _rxChar ??= c;
        }
      }

      // Subscribe to notifications from ESP32
      if (_rxChar != null) {
        //await _rxChar!.setNotifyValue(true);
        _rxSubscription = _rxChar!.onValueReceived.listen(_onDataReceived);
        await _rxChar!.setNotifyValue(true);
      }

      if (!mounted) return;
      setState(() {
        _isReady = _txChar != null;
        _initMessage =
            _txChar == null ? 'Write characteristic not found on ESP32.' : '';
      });

      if (_isReady) {
        _addSystemMessage('Connected to ${widget.deviceName}. Say hello! 👋');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _initMessage = 'BLE setup error: $e';
      });
    }
  }

  void _onConnectionStateChanged(BluetoothConnectionState state) {
    if (!mounted) return;
    setState(() {
      _isConnected = state == BluetoothConnectionState.connected;
    });
    if (!_isConnected) {
      _addSystemMessage('⚠️ Disconnected from ${widget.deviceName}');
    }
  }

  void _onDataReceived(List<int> data) {
    
    debugPrint('📱 Raw data received: $data'); // ← add this
    if (data.isEmpty) return;
    final chunk = utf8.decode(data, allowMalformed: true);
    _receiveBuffer.write(chunk);

    // Flush complete lines; hold the last incomplete fragment
    final full = _receiveBuffer.toString();
    final lines = full.split('\n');
    _receiveBuffer.clear();

    for (int i = 0; i < lines.length - 1; i++) {
      final line = lines[i].trim();
      if (line.isNotEmpty) {
        _addMessage(line, fromApp: false);
      }
    }
    // Keep the last (possibly incomplete) fragment
    if (lines.last.isNotEmpty) {
      _receiveBuffer.write(lines.last);
    }
  }

  // ─── Messaging ───────────────────────────────────────────────────────────────

  Future<void> _sendMessage() async {
    final text = _inputCtrl.text.trim();
    if (text.isEmpty || !_isReady || !_isConnected) return;

    _addMessage(text, fromApp: true);
    _inputCtrl.clear();

    try {
      // Append newline so ESP32 knows message is complete
      final bytes = utf8.encode('$text\n');

      if (_txChar!.properties.writeWithoutResponse) {
        await _txChar!.write(bytes, withoutResponse: true);
      } else {
        // BLE MTU is typically 20 bytes; chunk large messages
        const mtu = 20;
        for (int i = 0; i < bytes.length; i += mtu) {
          final end = (i + mtu < bytes.length) ? i + mtu : bytes.length;
          await _txChar!.write(bytes.sublist(i, end), withoutResponse: false);
        }
      }
    } catch (e) {
      _addSystemMessage('Send failed: $e');
    }
  }

  void _addMessage(String text, {required bool fromApp}) {
    if (!mounted) return;
    setState(() {
      _messages.add(_ChatMessage(
        text: text,
        fromApp: fromApp,
        time: DateTime.now(),
      ));
    });
    _scrollToBottom();
  }

  void _addSystemMessage(String text) {
    if (!mounted) return;
    setState(() {
      _messages.add(_ChatMessage(
        text: text,
        fromApp: false,
        time: DateTime.now(),
      ));
    });
    _scrollToBottom();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  // ─── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF0F6FC),
      appBar: _buildAppBar(),
      body: SafeArea(
        child: Column(
          children: [
            if (!_isConnected) _buildDisconnectedBanner(),
            if (!_isReady && _initMessage.isNotEmpty) _buildInitBanner(),
            Expanded(child: _buildMessageList()),
            _buildInputRow(),
          ],
        ),
      ),
    );
  }

  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      backgroundColor: const Color(0xFF1A8FD1),
      elevation: 0,
      leading: IconButton(
        icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
        onPressed: () => Navigator.pop(context),
      ),
      title: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.2),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.memory, color: Colors.white, size: 20),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.deviceName,
                  style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 16),
                ),
                Text(
                  _isConnected
                      ? (_isReady ? 'Ready to chat' : 'Setting up…')
                      : 'Disconnected',
                  style: TextStyle(
                      color: Colors.white.withOpacity(0.75), fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        Container(
          margin: const EdgeInsets.only(right: 12),
          child: Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _isConnected
                      ? const Color(0xFF00E676)
                      : const Color(0xFFFF5252),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                _isConnected ? 'Live' : 'Off',
                style: const TextStyle(color: Colors.white, fontSize: 13),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDisconnectedBanner() {
    return Container(
      width: double.infinity,
      color: const Color(0xFFD63031),
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
      child: const Row(
        children: [
          Icon(Icons.bluetooth_disabled_rounded, color: Colors.white, size: 16),
          SizedBox(width: 8),
          Text(
            'Connection lost. Please reconnect.',
            style: TextStyle(color: Colors.white, fontSize: 13),
          ),
        ],
      ),
    );
  }

  Widget _buildInitBanner() {
    return Container(
      width: double.infinity,
      color: const Color(0xFFE8A020).withOpacity(0.9),
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
      child: Row(
        children: [
          const SizedBox(
            width: 14,
            height: 14,
            child:
                CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _initMessage,
              style: const TextStyle(color: Colors.white, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMessageList() {
    if (_messages.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.chat_bubble_outline_rounded,
                size: 60, color: Colors.grey[300]),
            const SizedBox(height: 14),
            Text('No messages yet',
                style: TextStyle(
                    fontSize: 17,
                    color: Colors.grey[500],
                    fontWeight: FontWeight.w500)),
            const SizedBox(height: 6),
            Text('Send something to your ESP32',
                style: TextStyle(fontSize: 13, color: Colors.grey[400])),
          ],
        ),
      );
    }

    return ListView.builder(
      controller: _scrollCtrl,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      itemCount: _messages.length,
      itemBuilder: (_, index) => _buildBubble(_messages[index]),
    );
  }

  Widget _buildBubble(_ChatMessage msg) {
    final isApp = msg.fromApp;
    final appColor = const Color(0xFF1A8FD1);
    final espColor = Colors.white;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        mainAxisAlignment:
            isApp ? MainAxisAlignment.end : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (!isApp) ...[
            Container(
              width: 30,
              height: 30,
              margin: const EdgeInsets.only(right: 8),
              decoration: BoxDecoration(
                color: const Color(0xFF1A8FD1).withOpacity(0.15),
                shape: BoxShape.circle,
              ),
              child:
                  const Icon(Icons.memory, color: Color(0xFF1A8FD1), size: 16),
            ),
          ],
          Flexible(
            child: Container(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.of(context).size.width * 0.72,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: isApp ? appColor : espColor,
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(18),
                  topRight: const Radius.circular(18),
                  bottomLeft: Radius.circular(isApp ? 18 : 4),
                  bottomRight: Radius.circular(isApp ? 4 : 18),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.06),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    msg.text,
                    style: TextStyle(
                      color: isApp ? Colors.white : const Color(0xFF0D3B66),
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _formatTime(msg.time),
                    style: TextStyle(
                      fontSize: 10,
                      color: isApp
                          ? Colors.white.withOpacity(0.65)
                          : Colors.grey[400],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (isApp) ...[
            Container(
              width: 30,
              height: 30,
              margin: const EdgeInsets.only(left: 8),
              decoration: BoxDecoration(
                color: const Color(0xFF1A8FD1).withOpacity(0.15),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.person_rounded,
                  color: Color(0xFF1A8FD1), size: 16),
            ),
          ],
        ],
      ),
    );
  }

  String _formatTime(DateTime t) {
    final h = t.hour.toString().padLeft(2, '0');
    final m = t.minute.toString().padLeft(2, '0');
    final s = t.second.toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  Widget _buildInputRow() {
    final canSend = _isReady && _isConnected;
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 14),
      child: Row(
        children: [
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: const Color(0xFFF0F6FC),
                borderRadius: BorderRadius.circular(26),
                border:
                    Border.all(color: const Color(0xFF1A8FD1).withOpacity(0.3)),
              ),
              child: Row(
                children: [
                  const SizedBox(width: 16),
                  Expanded(
                    child: TextField(
                      controller: _inputCtrl,
                      focusNode: _focusNode,
                      enabled: canSend,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _sendMessage(),
                      decoration: InputDecoration(
                        hintText: canSend
                            ? 'Message ESP32…'
                            : (_isConnected
                                ? 'Setting up BLE…'
                                : 'Not connected'),
                        hintStyle:
                            TextStyle(color: Colors.grey[400], fontSize: 14),
                        border: InputBorder.none,
                        contentPadding:
                            const EdgeInsets.symmetric(vertical: 12),
                      ),
                      style: const TextStyle(fontSize: 15),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
              ),
            ),
          ),
          const SizedBox(width: 10),
          GestureDetector(
            onTap: canSend ? _sendMessage : null,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: canSend
                    ? const Color(0xFF1A8FD1)
                    : const Color(0xFF1A8FD1).withOpacity(0.35),
                shape: BoxShape.circle,
                boxShadow: canSend
                    ? [
                        BoxShadow(
                          color: const Color(0xFF1A8FD1).withOpacity(0.4),
                          blurRadius: 8,
                          offset: const Offset(0, 3),
                        ),
                      ]
                    : [],
              ),
              child:
                  const Icon(Icons.send_rounded, color: Colors.white, size: 22),
            ),
          ),
        ],
      ),
    );
  }
}
