import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:permission_handler/permission_handler.dart';
import 'screens/scan_device_screen.dart';
// Import DashboardPage — it lives in main.dart
import 'main.dart' show DashboardPage;

class BluetoothPermissionPage extends StatefulWidget {
  final bool requiredConnectionFlow;
  const BluetoothPermissionPage({
    super.key,
    this.requiredConnectionFlow = false,
  });

  @override
  State<BluetoothPermissionPage> createState() =>
      _BluetoothPermissionPageState();
}

class _BluetoothPermissionPageState extends State<BluetoothPermissionPage>
    with SingleTickerProviderStateMixin {
  PermissionStatus _bluetoothScanStatus    = PermissionStatus.denied;
  PermissionStatus _bluetoothConnectStatus = PermissionStatus.denied;
  PermissionStatus _locationStatus         = PermissionStatus.denied;

  bool _isChecking = false;
  bool _allGranted = false;

  BluetoothAdapterState _btAdapterState = BluetoothAdapterState.unknown;
  StreamSubscription<BluetoothAdapterState>? _btStateSubscription;

  late AnimationController _pulseCtrl;
  late Animation<double> _pulseAnim;

  bool get _isIOS => defaultTargetPlatform == TargetPlatform.iOS;

  @override
  void initState() {
    super.initState();

    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);

    _pulseAnim = Tween<double>(begin: 1.0, end: 1.08).animate(
      CurvedAnimation(parent: _pulseCtrl, curve: Curves.easeInOut),
    );

    _btStateSubscription = FlutterBluePlus.adapterState.listen((state) {
      if (!mounted) return;
      setState(() => _btAdapterState = state);
      if (_isIOS) _checkCurrentStatuses();
    });

    Future.delayed(const Duration(milliseconds: 500), () async {
      if (!mounted) return;
      final state = await FlutterBluePlus.adapterState.first;
      if (!mounted) return;
      setState(() => _btAdapterState = state);
      _checkCurrentStatuses();
    });
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    _btStateSubscription?.cancel();
    super.dispose();
  }

  bool get _isBluetoothOn => _btAdapterState == BluetoothAdapterState.on;

  // ─── Check current permission statuses ────────────────────────────────────

  Future<void> _checkCurrentStatuses() async {
    if (_isIOS) {
      if (!mounted) return;
      final granted = _isBluetoothOn;
      setState(() {
        _bluetoothScanStatus =
            granted ? PermissionStatus.granted : PermissionStatus.denied;
        _bluetoothConnectStatus =
            granted ? PermissionStatus.granted : PermissionStatus.denied;
        _locationStatus = PermissionStatus.granted;
        _allGranted     = granted;
      });
    } else {
      final scan     = await Permission.bluetoothScan.status;
      final connect  = await Permission.bluetoothConnect.status;
      final location = await Permission.location.status;
      if (!mounted) return;
      setState(() {
        _bluetoothScanStatus    = scan;
        _bluetoothConnectStatus = connect;
        _locationStatus         = location;
        _allGranted =
            scan.isGranted && connect.isGranted && location.isGranted;
      });
    }
  }

  // ─── Home button handler ───────────────────────────────────────────────────
  /// Pops all routes on top of DashboardPage so the user lands cleanly on it.
  void _goHome() {
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const DashboardPage()),
      (route) => false,
    );
  }

  // ─── Connect button pressed ────────────────────────────────────────────────

  Future<void> _onConnectPressed() async {
    if (!_isBluetoothOn) {
      _showSnack('Please turn on Bluetooth first.', isError: true);
      return;
    }

    if (!_allGranted) {
      await _requestPermissions();
    }

    if (_allGranted && _isBluetoothOn && mounted) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (context) => ScanDeviceScreen(
            requiredConnectionFlow: widget.requiredConnectionFlow,
          ),
        ),
      );
    }
  }

  // ─── Request permissions ───────────────────────────────────────────────────

  Future<void> _requestPermissions() async {
    setState(() => _isChecking = true);

    if (_isIOS) {
      await Future.delayed(const Duration(milliseconds: 300));
      if (!mounted) return;
      final granted = _isBluetoothOn;
      setState(() {
        _bluetoothScanStatus =
            granted ? PermissionStatus.granted : PermissionStatus.denied;
        _bluetoothConnectStatus =
            granted ? PermissionStatus.granted : PermissionStatus.denied;
        _locationStatus = PermissionStatus.granted;
        _allGranted     = granted;
        _isChecking     = false;
      });
      if (!granted) {
        _showSnack('Please turn on Bluetooth to continue.', isError: true);
      }
    } else {
      final results = await [
        Permission.bluetoothScan,
        Permission.bluetoothConnect,
        Permission.location,
      ].request();

      if (!mounted) return;

      final scan    = results[Permission.bluetoothScan]!;
      final connect = results[Permission.bluetoothConnect]!;
      final location = results[Permission.location]!;
      final granted =
          scan.isGranted && connect.isGranted && location.isGranted;

      setState(() {
        _bluetoothScanStatus    = scan;
        _bluetoothConnectStatus = connect;
        _locationStatus         = location;
        _allGranted             = granted;
        _isChecking             = false;
      });

      if (granted) {
        _showSnack('All permissions granted!', isError: false);
      } else {
        final anyPermanent = results.values.any((s) => s.isPermanentlyDenied);
        if (anyPermanent) {
          _showPermanentlyDeniedDialog();
        } else {
          _showSnack(
              'Some permissions were denied. Please grant all to continue.',
              isError: true);
        }
      }
    }
  }

  // ─── Dialogs & snackbar ────────────────────────────────────────────────────

  void _showPermanentlyDeniedDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(
          children: [
            Icon(Icons.settings_outlined, color: Color(0xFF1A8FD1)),
            SizedBox(width: 10),
            Text(
              'Open Settings',
              style: TextStyle(
                  color: Color(0xFF0D3B66),
                  fontWeight: FontWeight.bold,
                  fontSize: 17),
            ),
          ],
        ),
        content: const Text(
          'Some permissions were permanently denied.\n\n'
          'Please go to App Settings and enable Bluetooth '
          'and Location permissions manually.',
          style:
              TextStyle(color: Color(0xFF5E7A99), fontSize: 14, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel',
                style: TextStyle(color: Color(0xFF5E7A99))),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              openAppSettings();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF1A8FD1),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
            ),
            child: const Text('Open Settings'),
          ),
        ],
      ),
    );
  }

  void _showSnack(String msg, {required bool isError}) {
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, style: const TextStyle(fontSize: 14)),
        backgroundColor:
            isError ? const Color(0xFFD63031) : const Color(0xFF0D9E8A),
        behavior: SnackBarBehavior.floating,
        shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        margin: const EdgeInsets.all(16),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  // ─── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF0F6FC),
      appBar: _buildAppBar(),
      body: SafeArea(
        child: SingleChildScrollView(
          padding:
              const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildTopIcon(),
              const SizedBox(height: 20),
              if (!_isBluetoothOn) _buildBluetoothOffBanner(),
              if (!_isBluetoothOn) const SizedBox(height: 20),
              _buildStatusCard(),
              const SizedBox(height: 24),
              _buildConnectButton(),
              const SizedBox(height: 16),
              if (!_allGranted) _buildInfoNote(),
            ],
          ),
        ),
      ),
    );
  }

  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      backgroundColor: const Color(0xFF1A8FD1),
      elevation: 0,
      // ── HOME BUTTON (replaces default back arrow) ──────────────────────────
      leading: IconButton(
        icon: Icon(
          widget.requiredConnectionFlow
              ? Icons.arrow_back_rounded
              : Icons.home_rounded,
          color: Colors.white,
        ),
        tooltip: widget.requiredConnectionFlow ? 'Back' : 'Home',
        onPressed: widget.requiredConnectionFlow
            ? () => Navigator.pop(context)
            : _goHome,
      ),
      title: const Row(
        children: [
          Icon(Icons.medical_services_outlined,
              color: Colors.white, size: 22),
          SizedBox(width: 10),
          Text(
            'MediCare',
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
              fontSize: 20,
              letterSpacing: 1.2,
            ),
          ),
        ],
      ),
      actions: [
        Container(
          margin: const EdgeInsets.only(right: 12, top: 8, bottom: 8),
          padding:
              const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.2),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            children: [
              Icon(
                _isBluetoothOn
                    ? Icons.bluetooth
                    : Icons.bluetooth_disabled,
                color: Colors.white,
                size: 16,
              ),
              const SizedBox(width: 4),
              Text(
                _isBluetoothOn ? 'BT On' : 'BT Off',
                style:
                    const TextStyle(color: Colors.white, fontSize: 12),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildBluetoothOffBanner() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFD63031).withOpacity(0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
            color: const Color(0xFFD63031).withOpacity(0.30)),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: const Color(0xFFD63031).withOpacity(0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.bluetooth_disabled,
                color: Color(0xFFD63031), size: 22),
          ),
          const SizedBox(width: 14),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Bluetooth is OFF',
                  style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                      color: Color(0xFFD63031)),
                ),
                SizedBox(height: 3),
                Text(
                  'Please turn on Bluetooth to connect your device.',
                  style: TextStyle(
                      fontSize: 12,
                      color: Color(0xFF5E7A99),
                      height: 1.4),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopIcon() {
    final color = !_isBluetoothOn
        ? const Color(0xFF9E9E9E)
        : _allGranted
            ? const Color(0xFF0D9E8A)
            : const Color(0xFF1A8FD1);

    final icon = !_isBluetoothOn
        ? Icons.bluetooth_disabled
        : _allGranted
            ? Icons.bluetooth_connected
            : Icons.bluetooth;

    return Column(
      children: [
        ScaleTransition(
          scale: (_allGranted && _isBluetoothOn)
              ? _pulseAnim
              : const AlwaysStoppedAnimation(1.0),
          child: Container(
            width: 110,
            height: 110,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: color.withOpacity(0.40),
                  blurRadius: 24,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: Icon(icon, color: Colors.white, size: 52),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          !_isBluetoothOn
              ? 'Bluetooth is Off'
              : _allGranted
                  ? 'Device Ready to Connect'
                  : 'Bluetooth Setup',
          style: const TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.bold,
            color: Color(0xFF0D3B66),
            letterSpacing: 0.5,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          !_isBluetoothOn
              ? 'Turn on Bluetooth from your device settings'
              : _allGranted
                  ? 'All permissions granted successfully'
                  : 'Grant permissions to connect your medical device',
          textAlign: TextAlign.center,
          style:
              const TextStyle(fontSize: 13, color: Color(0xFF5E7A99)),
        ),
      ],
    );
  }

  Widget _buildStatusCard() {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF1A8FD1).withOpacity(0.10),
            blurRadius: 28,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 4,
                height: 18,
                decoration: BoxDecoration(
                  color: const Color(0xFF1A8FD1),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 10),
              const Text(
                'PERMISSION STATUS',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF0D3B66),
                  letterSpacing: 2,
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          _permissionRow(
            icon: Icons.search_rounded,
            label: 'Bluetooth Scan',
            subtitle: 'Discover nearby devices',
            status: _bluetoothScanStatus,
          ),
          _divider(),
          _permissionRow(
            icon: Icons.link_rounded,
            label: 'Bluetooth Connect',
            subtitle: 'Pair with your device',
            status: _bluetoothConnectStatus,
          ),
          _divider(),
          _permissionRow(
            icon: Icons.location_on_outlined,
            label: 'Location',
            subtitle: 'Required for Bluetooth scan',
            status: _locationStatus,
          ),
        ],
      ),
    );
  }

  Widget _divider() => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Divider(
            color: const Color(0xFF1A8FD1).withOpacity(0.10)),
      );

  Widget _permissionRow({
    required IconData icon,
    required String label,
    required String subtitle,
    required PermissionStatus status,
  }) {
    final isGranted   = status.isGranted;
    final isPermanent = status.isPermanentlyDenied;

    final Color statusColor;
    final IconData statusIcon;
    final String statusText;

    if (isGranted) {
      statusColor = const Color(0xFF0D9E8A);
      statusIcon  = Icons.check_circle_rounded;
      statusText  = 'Granted';
    } else if (isPermanent) {
      statusColor = const Color(0xFFD63031);
      statusIcon  = Icons.block_rounded;
      statusText  = 'Blocked';
    } else {
      statusColor = const Color(0xFFE8A020);
      statusIcon  = Icons.radio_button_unchecked_rounded;
      statusText  = 'Not granted';
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: const Color(0xFF1A8FD1).withOpacity(0.10),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: const Color(0xFF1A8FD1), size: 20),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                        color: Color(0xFF0D3B66))),
                const SizedBox(height: 2),
                Text(subtitle,
                    style: const TextStyle(
                        fontSize: 11, color: Color(0xFF5E7A99))),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: statusColor.withOpacity(0.12),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(statusIcon, color: statusColor, size: 13),
                const SizedBox(width: 4),
                Text(statusText,
                    style: TextStyle(
                        color: statusColor,
                        fontSize: 11,
                        fontWeight: FontWeight.bold)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildConnectButton() {
    return ElevatedButton(
      onPressed: _isChecking ? null : _onConnectPressed,
      style: ElevatedButton.styleFrom(
        backgroundColor: !_isBluetoothOn
            ? const Color(0xFF9E9E9E)
            : const Color(0xFF1A8FD1),
        foregroundColor: Colors.white,
        disabledBackgroundColor:
            const Color(0xFF1A8FD1).withOpacity(0.6),
        disabledForegroundColor: Colors.white70,
        padding: const EdgeInsets.symmetric(vertical: 16),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14)),
        elevation: 4,
        shadowColor: const Color(0xFF1A8FD1).withOpacity(0.4),
      ),
      child: _isChecking
          ? const SizedBox(
              height: 20,
              width: 20,
              child: CircularProgressIndicator(
                  color: Colors.white, strokeWidth: 2.5),
            )
          : Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  !_isBluetoothOn
                      ? Icons.bluetooth_disabled
                      : Icons.bluetooth_searching_rounded,
                  size: 20,
                ),
                const SizedBox(width: 10),
                Text(
                  !_isBluetoothOn
                      ? 'BLUETOOTH IS OFF'
                      : 'CONNECT DEVICE',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1.4,
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildInfoNote() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF1A8FD1).withOpacity(0.07),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
            color: const Color(0xFF1A8FD1).withOpacity(0.20)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline_rounded,
              color: Color(0xFF1A8FD1), size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              _isBluetoothOn
                  ? 'Tap "Connect Device" to proceed to device scan.'
                  : 'Please turn on Bluetooth first, then tap "Connect Device".',
              style: const TextStyle(
                  color: Color(0xFF5E7A99), fontSize: 13, height: 1.5),
            ),
          ),
        ],
      ),
    );
  }
}