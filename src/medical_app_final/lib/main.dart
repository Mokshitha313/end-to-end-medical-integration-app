import 'package:flutter/material.dart';
import 'dart:async';
import 'bluetooth_permission_page.dart';
import 'services/api_service.dart';
import 'services/device_connection_service.dart';
import 'services/recording_state_service.dart';
import 'screens/history_screen.dart';
import 'screens/sessions_screen.dart';
import 'screens/patient_selector_screen.dart';
import 'screens/add_edit_patient_screen.dart';
import 'screens/patient_detail_screen.dart';
import 'screens/patient_history_screen.dart';
import 'screens/audio_recording_screen.dart';
import 'screens/live_data_screen.dart';
import 'screens/required_device_connection_screen.dart';
import 'screens/connect_device_screen.dart';
import 'models/patient_model.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await ApiService.init();
  await DeviceConnectionService.instance.init();
  runApp(const MedicalApp());
}

class MedicalApp extends StatefulWidget {
  const MedicalApp({super.key});

  @override
  State<MedicalApp> createState() => _MedicalAppState();
}

class _MedicalAppState extends State<MedicalApp> {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  StreamSubscription<bool>? _connectionSubscription;

  @override
  void initState() {
    super.initState();
    _connectionSubscription =
        DeviceConnectionService.instance.connectionStateStream.listen((isConnected) {
      if (!mounted || isConnected || !ApiService.isLoggedIn) return;
      if (DeviceConnectionService.instance.intentionalDisconnect) return;

      final nav = _navigatorKey.currentState;
      final ctx = _navigatorKey.currentContext;
      if (ctx == null || nav == null) return;

      if (RecordingStateService.instance.isRecording) return;

      ScaffoldMessenger.of(ctx).showSnackBar(
        const SnackBar(
          content: Text('Device disconnected. Please reconnect to continue.'),
          backgroundColor: Color(0xFFD63031),
          behavior: SnackBarBehavior.floating,
          duration: Duration(seconds: 3),
        ),
      );

      nav.pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const RequiredDeviceConnectionScreen()),
        (route) => false,
      );
    });
  }

  @override
  void dispose() {
    _connectionSubscription?.cancel();
    super.dispose();
  }

  Widget _resolveHome() {
    if (!ApiService.isLoggedIn) return const AuthPage();
    if (DeviceConnectionService.instance.isConnected) return const DashboardPage();
    return const RequiredDeviceConnectionScreen();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: _navigatorKey,
      title: 'MediCare',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF1A8FD1)),
        useMaterial3: true,
      ),
      home: _resolveHome(),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Auth Page
// ─────────────────────────────────────────────────────────────────────────────

class AuthPage extends StatefulWidget {
  const AuthPage({super.key});
  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> with SingleTickerProviderStateMixin {
  bool _isLogin = true;
  bool _isLoading = false;
  late AnimationController _animCtrl;
  late Animation<double> _fadeAnim;

  final _loginEmailCtrl = TextEditingController();
  final _loginPassCtrl  = TextEditingController();
  bool _loginObscure = true;

  final _signNameCtrl  = TextEditingController();
  final _signPhoneCtrl = TextEditingController();
  final _signEmailCtrl = TextEditingController();
  final _signPassCtrl  = TextEditingController();
  bool _signObscure = true;

  final _loginFormKey  = GlobalKey<FormState>();
  final _signupFormKey = GlobalKey<FormState>();

  @override
  void initState() {
    super.initState();
    _animCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 350));
    _fadeAnim = CurvedAnimation(parent: _animCtrl, curve: Curves.easeInOut);
    _animCtrl.forward();
  }

  @override
  void dispose() {
    _animCtrl.dispose();
    _loginEmailCtrl.dispose(); _loginPassCtrl.dispose();
    _signNameCtrl.dispose();   _signPhoneCtrl.dispose();
    _signEmailCtrl.dispose();  _signPassCtrl.dispose();
    super.dispose();
  }

  void _toggleMode() {
    _animCtrl.reverse().then((_) {
      setState(() => _isLogin = !_isLogin);
      _animCtrl.forward();
    });
  }

  Future<void> _doLogin() async {
    if (!_loginFormKey.currentState!.validate()) return;
    setState(() => _isLoading = true);
    try {
      final result = await ApiService.login(
          email: _loginEmailCtrl.text.trim(), password: _loginPassCtrl.text);
      if (!mounted) return;
      if (result.success) {
        Navigator.of(context).pushReplacement(
            MaterialPageRoute(builder: (_) => const RequiredDeviceConnectionScreen()));
      } else {
        _showSnack(result.error ?? 'Login failed', isError: true);
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _doSignup() async {
    if (!_signupFormKey.currentState!.validate()) return;
    setState(() => _isLoading = true);
    try {
      final result = await ApiService.register(
          name: _signNameCtrl.text.trim(), phone: _signPhoneCtrl.text.trim(),
          email: _signEmailCtrl.text.trim(), password: _signPassCtrl.text);
      if (!mounted) return;
      if (result.success) {
        _showSnack('Account created! Logging you in…', isError: false);
        await Future.delayed(const Duration(milliseconds: 600));
        if (!mounted) return;
        Navigator.of(context).pushReplacement(
            MaterialPageRoute(builder: (_) => const RequiredDeviceConnectionScreen()));
      } else {
        _showSnack(result.error ?? 'Registration failed', isError: true);
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _showSnack(String msg, {required bool isError}) {
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg, style: const TextStyle(fontSize: 14)),
      backgroundColor: isError ? const Color(0xFFD63031) : const Color(0xFF0D9E8A),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      margin: const EdgeInsets.all(16),
      duration: const Duration(seconds: 3),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF0F6FC),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildHeader(),
              const SizedBox(height: 32),
              FadeTransition(opacity: _fadeAnim,
                  child: _isLogin ? _buildLoginForm() : _buildSignupForm()),
              const SizedBox(height: 20),
              _buildToggleRow(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Column(children: [
      const SizedBox(height: 10),
      Container(
        width: 110, height: 110,
        decoration: BoxDecoration(
          color: const Color(0xFF1A8FD1), shape: BoxShape.circle,
          boxShadow: [BoxShadow(color: const Color(0xFF1A8FD1).withOpacity(0.40),
              blurRadius: 24, offset: const Offset(0, 10))],
        ),
        child: ClipOval(
          child: Image.network(
            'https://img.icons8.com/ios-filled/100/ffffff/stethoscope.png',
            width: 110, height: 110, fit: BoxFit.cover,
            loadingBuilder: (context, child, loadingProgress) {
              if (loadingProgress == null) return child;
              return const Center(child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5));
            },
            errorBuilder: (context, error, stackTrace) => const Center(child: _StethoscopeIcon()),
          ),
        ),
      ),
      const SizedBox(height: 16),
      const Text('MediCare', style: TextStyle(
          fontSize: 30, fontWeight: FontWeight.bold, color: Color(0xFF0D3B66), letterSpacing: 1.2)),
      const SizedBox(height: 5),
      Text(_isLogin ? 'Login to your account' : 'Create a new account',
          style: const TextStyle(fontSize: 14, color: Color(0xFF5E7A99))),
    ]);
  }

  Widget _buildLoginForm() {
    return _card(child: Form(
      key: _loginFormKey,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _sectionLabel('LOGIN'),
        const SizedBox(height: 20),
        _field(controller: _loginEmailCtrl, label: 'Email Address',
            icon: Icons.email_outlined, keyboardType: TextInputType.emailAddress,
            validator: (v) {
              if (v == null || v.trim().isEmpty) return 'Email is required';
              if (!v.contains('@')) return 'Enter a valid email';
              return null;
            }),
        const SizedBox(height: 16),
        _field(controller: _loginPassCtrl, label: 'Password',
            icon: Icons.lock_outline, obscure: _loginObscure,
            suffixIcon: _eyeIcon(obscure: _loginObscure,
                onTap: () => setState(() => _loginObscure = !_loginObscure)),
            validator: (v) {
              if (v == null || v.isEmpty) return 'Password is required';
              return null;
            }),
        const SizedBox(height: 24),
        _primaryButton('LOGIN', _doLogin),
        if (_isLoading) ...[const SizedBox(height: 12), const Center(child: CircularProgressIndicator(strokeWidth: 2))],
      ]),
    ));
  }

  Widget _buildSignupForm() {
    return _card(child: Form(
      key: _signupFormKey,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _sectionLabel('SIGN UP'),
        const SizedBox(height: 20),
        _field(controller: _signNameCtrl, label: 'Full Name', icon: Icons.person_outline,
            validator: (v) {
              if (v == null || v.trim().isEmpty) return 'Name is required';
              if (v.trim().length < 2) return 'Enter a valid name';
              return null;
            }),
        const SizedBox(height: 16),
        _field(controller: _signPhoneCtrl, label: 'Phone Number',
            icon: Icons.phone_outlined, keyboardType: TextInputType.phone,
            validator: (v) {
              if (v == null || v.trim().isEmpty) return 'Phone number is required';
              if (v.trim().length < 10) return 'Enter a valid 10-digit phone number';
              return null;
            }),
        const SizedBox(height: 16),
        _field(controller: _signEmailCtrl, label: 'Email Address',
            icon: Icons.email_outlined, keyboardType: TextInputType.emailAddress,
            validator: (v) {
              if (v == null || v.trim().isEmpty) return 'Email is required';
              if (!v.contains('@')) return 'Enter a valid email';
              return null;
            }),
        const SizedBox(height: 16),
        _field(controller: _signPassCtrl, label: 'Password',
            icon: Icons.lock_outline, obscure: _signObscure,
            suffixIcon: _eyeIcon(obscure: _signObscure,
                onTap: () => setState(() => _signObscure = !_signObscure)),
            validator: (v) {
              if (v == null || v.isEmpty) return 'Password is required';
              if (v.length < 6) return 'Password must be at least 6 characters';
              return null;
            }),
        const SizedBox(height: 24),
        _primaryButton('CREATE ACCOUNT', _doSignup),
        if (_isLoading) ...[const SizedBox(height: 12), const Center(child: CircularProgressIndicator(strokeWidth: 2))],
      ]),
    ));
  }

  Widget _card({required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white, borderRadius: BorderRadius.circular(20),
        boxShadow: [BoxShadow(color: const Color(0xFF1A8FD1).withOpacity(0.10),
            blurRadius: 28, offset: const Offset(0, 10))],
      ),
      child: child,
    );
  }

  Widget _sectionLabel(String text) {
    return Row(children: [
      Container(width: 4, height: 18,
          decoration: BoxDecoration(color: const Color(0xFF1A8FD1), borderRadius: BorderRadius.circular(2))),
      const SizedBox(width: 10),
      Text(text, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold,
          color: Color(0xFF0D3B66), letterSpacing: 2)),
    ]);
  }

  Widget _field({
    required TextEditingController controller, required String label, required IconData icon,
    TextInputType? keyboardType, bool obscure = false, Widget? suffixIcon,
    String? Function(String?)? validator,
  }) {
    return TextFormField(
      controller: controller, obscureText: obscure, keyboardType: keyboardType,
      validator: validator, autovalidateMode: AutovalidateMode.onUserInteraction,
      style: const TextStyle(color: Color(0xFF0D3B66), fontSize: 15),
      decoration: InputDecoration(
        labelText: label, labelStyle: const TextStyle(color: Color(0xFF5E7A99), fontSize: 14),
        prefixIcon: Icon(icon, color: const Color(0xFF1A8FD1), size: 20), suffixIcon: suffixIcon,
        filled: true, fillColor: const Color(0xFFF0F6FC),
        errorStyle: const TextStyle(color: Color(0xFFD63031), fontSize: 12),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Color(0xFF1A8FD1), width: 1.5)),
        errorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Color(0xFFD63031), width: 1.2)),
        focusedErrorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Color(0xFFD63031), width: 1.5)),
        contentPadding: const EdgeInsets.symmetric(vertical: 16, horizontal: 16),
      ),
    );
  }

  Widget _eyeIcon({required bool obscure, required VoidCallback onTap}) {
    return IconButton(
      icon: Icon(obscure ? Icons.visibility_off_outlined : Icons.visibility_outlined,
          color: const Color(0xFF5E7A99), size: 20),
      onPressed: onTap,
    );
  }

  Widget _primaryButton(String label, VoidCallback onPressed) {
    return ElevatedButton(
      onPressed: onPressed,
      style: ElevatedButton.styleFrom(
        backgroundColor: const Color(0xFF1A8FD1), foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(vertical: 15),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        elevation: 4, shadowColor: const Color(0xFF1A8FD1).withOpacity(0.4),
      ),
      child: Text(label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, letterSpacing: 1.4)),
    );
  }

  Widget _buildToggleRow() {
    return Row(mainAxisAlignment: MainAxisAlignment.center, children: [
      Text(_isLogin ? "Don't have an account? " : 'Already have an account? ',
          style: const TextStyle(color: Color(0xFF5E7A99), fontSize: 14)),
      GestureDetector(
        onTap: _toggleMode,
        child: Text(_isLogin ? 'Sign Up' : 'Login',
            style: const TextStyle(color: Color(0xFF1A8FD1), fontSize: 14, fontWeight: FontWeight.bold)),
      ),
    ]);
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Fallback stethoscope icon
// ─────────────────────────────────────────────────────────────────────────────

class _StethoscopeIcon extends StatelessWidget {
  const _StethoscopeIcon();
  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: const Size(70, 70), painter: _StethoscopePainter());
}

class _StethoscopePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white ..strokeWidth = 5 ..strokeCap = StrokeCap.round ..style = PaintingStyle.stroke;
    final cx = size.width / 2, cy = size.height / 2;
    canvas.drawCircle(Offset(cx, cy + 18), 10, paint);
    final path = Path();
    path.moveTo(cx, cy + 8);
    path.cubicTo(cx, cy - 5, cx + 20, cy - 5, cx + 20, cy - 18);
    path.cubicTo(cx + 20, cy - 30, cx + 10, cy - 34, cx, cy - 32);
    path.cubicTo(cx - 10, cy - 30, cx - 20, cy - 26, cx - 20, cy - 18);
    path.cubicTo(cx - 20, cy - 5, cx, cy - 5, cx, cy + 8);
    canvas.drawPath(path, paint);
    canvas.drawCircle(Offset(cx - 20, cy - 18), 3, paint..style = PaintingStyle.fill);
    canvas.drawCircle(Offset(cx + 20, cy - 18), 3, paint);
    paint.style = PaintingStyle.stroke;
  }
  @override
  bool shouldRepaint(covariant CustomPainter _) => false;
}

// ─────────────────────────────────────────────────────────────────────────────
// Dashboard
// ─────────────────────────────────────────────────────────────────────────────

class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key});
  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  static const bool _showPatientHistoryAction    = false;
  static const bool _showRecordedSessionsAction  = false;
  static const bool _showReadingHistoryAction     = false;

  int  _readingCount = 0;
  bool _loadingCount = true;

  StreamSubscription<bool>? _recordingSub;
  StreamSubscription<bool>? _connectionSub;
  Timer? _elapsedTimer;

  @override
  void initState() {
    super.initState();
    _loadStats();

    _recordingSub = RecordingStateService.instance.recordingStream.listen((_) {
      if (!mounted) return;
      setState(() {});
      if (RecordingStateService.instance.isRecording) {
        _elapsedTimer?.cancel();
        _elapsedTimer = Timer.periodic(const Duration(seconds: 1), (_) {
          if (mounted) setState(() {});
        });
      } else {
        _elapsedTimer?.cancel();
        _elapsedTimer = null;
      }
    });

    _connectionSub = DeviceConnectionService.instance.connectionStateStream.listen((_) {
      if (mounted) setState(() {});
    });

    if (RecordingStateService.instance.isRecording) {
      _elapsedTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _recordingSub?.cancel();
    _connectionSub?.cancel();
    _elapsedTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadStats() async {
    final count = await ApiService.getReadingCount();
    if (mounted) setState(() { _readingCount = count; _loadingCount = false; });
  }

  Future<void> _logout() async {
    if (RecordingStateService.instance.isRecording) {
      RecordingStateService.instance.onRecordingStopped();
    }
    await ApiService.logout();
    DeviceConnectionService.instance.clearRuntimeConnection();
    if (!mounted) return;
    Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const AuthPage()));
  }

  Future<void> _openRecordingFromFab() async {
    final rs = RecordingStateService.instance;

    if (rs.isRecording && (rs.recordingDevice != null || rs.recordingWifiDevice != null)) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => LiveDataScreen(
            device: rs.recordingDevice,
            wifiDevice: rs.recordingWifiDevice,
            patient: rs.recordingPatient,
          ),
        ),
      ).then((_) => _loadStats());
      return;
    }

    final deviceService = DeviceConnectionService.instance;
    final connectedDevice = deviceService.connectedDevice;
    final connectedWifi = deviceService.connectedWifiDevice;

    if (deviceService.isConnected) {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => LiveDataScreen(
            device: connectedDevice,
            wifiDevice: connectedWifi,
          ),
        ),
      ).then((_) => _loadStats());
      return;
    }

    if (!mounted) return;
    final shouldConnect = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Device Not Connected'),
        content: const Text('Connect a device to start recording.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(context, true), child: const Text('Connect Device')),
        ],
      ),
    );
    if (shouldConnect == true && mounted) {
      Navigator.push(context,
          MaterialPageRoute(builder: (_) => const RequiredDeviceConnectionScreen()));
    }
  }

  // ── Navigate to device screen ──────────────────────────────────────────────
  // CHANGED: if a device is already connected, open its management screen
  // directly instead of the BLE permission / scan flow.
  void _openDeviceScreen() {
    final ds = DeviceConnectionService.instance;
    if (ds.isConnected && ds.connectedDevice != null) {
      // BLE connected — show device management screen
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ConnectDeviceScreen(device: ds.connectedDevice!),
        ),
      ).then((_) => setState(() {}));
    } else if (ds.isConnected && ds.connectedWifiDevice != null) {
      // WiFi connected — go to RequiredDeviceConnectionScreen so user can switch/disconnect
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const RequiredDeviceConnectionScreen()),
      ).then((_) => setState(() {}));
    } else {
      // Not connected — go through the normal BLE scan flow
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const BluetoothPermissionPage()),
      ).then((_) => setState(() {}));
    }
  }

  @override
  Widget build(BuildContext context) {
    final user  = ApiService.currentUser;
    final name  = user?['name']  as String? ?? 'User';
    final email = user?['email'] as String? ?? '';

    final rs = RecordingStateService.instance;
    final ds = DeviceConnectionService.instance;
    final isRecording = rs.isRecording;

    return Scaffold(
      backgroundColor: const Color(0xFFF0F6FC),
      floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
      floatingActionButton: Padding(
        padding: const EdgeInsets.only(right: 8, bottom: 8),
        child: FloatingActionButton(
          onPressed: _openRecordingFromFab,
          backgroundColor: isRecording ? const Color(0xFF0D3B66) : const Color(0xFFD63031),
          foregroundColor: Colors.white,
          tooltip: isRecording ? 'Back to Recording' : 'Start Recording',
          child: Icon(
            isRecording ? Icons.stop_rounded : Icons.fiber_manual_record_rounded,
          ),
        ),
      ),
      appBar: AppBar(
        backgroundColor: const Color(0xFF1A8FD1),
        elevation: 0,
        automaticallyImplyLeading: false,
        title: const Row(children: [
          Icon(Icons.medical_services_rounded, color: Colors.white, size: 22),
          SizedBox(width: 10),
          Text('MediCare', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 20)),
        ]),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout, color: Colors.white),
            tooltip: 'Logout',
            onPressed: _logout,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadStats,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [

              // ── 🔴 ACTIVE RECORDING BANNER ─────────────────────────────
              if (isRecording) ...[
                _buildRecordingBanner(rs),
                const SizedBox(height: 14),
              ],

              // ── 📡 CONNECTED DEVICE CARD ────────────────────────────────
              StreamBuilder<DeviceConnectionStatus>(
                stream: ds.connectionStatusStream,
                initialData: ds.connectionStatus,
                builder: (context, snapshot) {
                  return _buildDeviceCard(ds, snapshot.data ?? DeviceConnectionStatus.disconnected);
                },
              ),
              const SizedBox(height: 14),

              // ── Profile card ─────────────────────────────────────────────
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF1A8FD1), Color(0xFF0D5C8E)],
                    begin: Alignment.topLeft, end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(18),
                  boxShadow: [BoxShadow(
                      color: const Color(0xFF1A8FD1).withOpacity(0.35),
                      blurRadius: 18, offset: const Offset(0, 8))],
                ),
                child: Row(children: [
                  CircleAvatar(
                    radius: 30,
                    backgroundColor: Colors.white.withOpacity(0.2),
                    child: Text(name.isNotEmpty ? name[0].toUpperCase() : 'U',
                        style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.bold)),
                  ),
                  const SizedBox(width: 16),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Welcome back,', style: TextStyle(color: Colors.white.withOpacity(0.8), fontSize: 13)),
                    Text(name, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 2),
                    Text(email, style: TextStyle(color: Colors.white.withOpacity(0.7), fontSize: 12)),
                  ])),
                ]),
              ),

              const SizedBox(height: 14),

              // ── Stats card ────────────────────────────────────────────────
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                decoration: BoxDecoration(
                  color: Colors.white, borderRadius: BorderRadius.circular(14),
                  boxShadow: [BoxShadow(color: const Color(0xFF1A8FD1).withOpacity(0.08),
                      blurRadius: 12, offset: const Offset(0, 4))],
                ),
                child: Row(children: [
                  Container(width: 48, height: 48,
                      decoration: BoxDecoration(
                          color: const Color(0xFF1A8FD1).withOpacity(0.12),
                          borderRadius: BorderRadius.circular(12)),
                      child: const Icon(Icons.favorite_rounded, color: Color(0xFF1A8FD1), size: 26)),
                  const SizedBox(width: 16),
                  Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('Total Readings Stored',
                        style: TextStyle(color: Color(0xFF5E7A99), fontSize: 13)),
                    const SizedBox(height: 2),
                    _loadingCount
                        ? const SizedBox(width: 20, height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : Text('$_readingCount',
                            style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold,
                                color: Color(0xFF0D3B66))),
                  ]),
                ]),
              ),

              const SizedBox(height: 28),

              const Text('ACTIONS', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold,
                  color: Color(0xFF5E7A99), letterSpacing: 1.5)),
              const SizedBox(height: 12),

              // ── "Scan & Connect Device" card REMOVED ─────────────────────
              // (scanning happens before the home page now)

              if (_showRecordedSessionsAction) ...[
                _DashboardActionCard(
                  icon: Icons.folder_special_rounded, color: const Color(0xFFD63031),
                  title: 'Recorded Sessions', subtitle: 'View sessions recorded from START to STOP',
                  onTap: () async {
                    final patient = await Navigator.push<PatientModel>(context,
                        MaterialPageRoute(builder: (_) => const PatientSelectorScreen(
                            title: 'Select Patient for Sessions')));
                    if (patient != null && mounted) {
                      await Navigator.push(context,
                          MaterialPageRoute(builder: (_) => SessionsScreen(preSelectedPatient: patient)))
                          .then((_) => _loadStats());
                    }
                  },
                ),
                const SizedBox(height: 14),
              ],

              _DashboardActionCard(
                icon: Icons.inventory_2_rounded, color: const Color(0xFF0D5C8E),
                title: 'Unassigned Recordings', subtitle: 'View recordings saved without patient assignment',
                onTap: () async {
                  await Navigator.push(context,
                      MaterialPageRoute(builder: (_) => const SessionsScreen(unassignedOnly: true)))
                      .then((_) => _loadStats());
                },
              ),
              const SizedBox(height: 14),

              _DashboardActionCard(
                icon: Icons.graphic_eq_rounded,
                color: const Color(0xFF1A8FD1),
                title: 'Audio Recording',
                subtitle: 'Capture one WAV draft, preview locally, then submit',
                onTap: () async {
                  // Make patient selection optional
                  final patient = await Navigator.push<PatientModel>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const PatientSelectorScreen(
                        title: 'Select Patient for Audio Recording (Optional)',
                        allowNoPatientSelection: true,
                        noPatientTitle: 'No Patient Selected',
                        noPatientSubtitle: 'Record audio without assigning to a patient',
                      ),
                    ),
                  );
                  if (!mounted) return;
                  await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => AudioRecordingScreen(
                        device: DeviceConnectionService.instance.connectedDevice,
                        patient: patient, // Can be null
                      ),
                    ),
                  ).then((_) => _loadStats());
                },
              ),
              const SizedBox(height: 14),

              if (_showReadingHistoryAction) ...[
                _DashboardActionCard(
                  icon: Icons.history_rounded, color: const Color(0xFF0D9E8A),
                  title: 'View Reading History', subtitle: 'Browse all stored medical readings',
                  onTap: () async {
                    // Make patient selection optional for history
                    final patient = await Navigator.push<PatientModel>(context,
                        MaterialPageRoute(builder: (_) => const PatientSelectorScreen(
                            title: 'Select Patient for History (Optional)',
                            allowNoPatientSelection: true,
                            noPatientTitle: 'All Patients',
                            noPatientSubtitle: 'Show readings for every patient',
                          )));
                    if (mounted) {
                      await Navigator.push(context,
                          MaterialPageRoute(builder: (_) => HistoryScreen(preSelectedPatient: patient)))
                          .then((_) => _loadStats());
                    }
                  },
                ),
                const SizedBox(height: 14),
              ],

              _DashboardActionCard(
                icon: Icons.person_add_alt_1_rounded, color: const Color(0xFF6C5CE7),
                title: 'Add Patient', subtitle: 'Create new patient record',
                onTap: () => Navigator.push(context,
                    MaterialPageRoute(builder: (_) => const AddEditPatientScreen()))
                    .then((_) => _loadStats()),
              ),
              const SizedBox(height: 14),

              _DashboardActionCard(
                icon: Icons.person_rounded, color: const Color(0xFF0D9E8A),
                title: 'Patient Details', subtitle: 'View individual patient information',
                onTap: () async {
                  final patient = await Navigator.push<PatientModel>(context,
                      MaterialPageRoute(builder: (_) => const PatientSelectorScreen(title: 'Select Patient')));
                  if (patient != null && mounted) {
                    await Navigator.push(context,
                        MaterialPageRoute(builder: (_) => PatientDetailScreen(patient: patient)));
                  }
                },
              ),
              const SizedBox(height: 14),

              if (_showPatientHistoryAction)
                _DashboardActionCard(
                  icon: Icons.show_chart_rounded, color: const Color(0xFFE8A020),
                  title: 'Patient History', subtitle: 'View patient analytics & trends',
                  onTap: () async {
                    final patient = await Navigator.push<PatientModel>(context,
                        MaterialPageRoute(builder: (_) => const PatientSelectorScreen(title: 'Select Patient')));
                    if (patient != null && mounted) {
                      await Navigator.push(context,
                          MaterialPageRoute(builder: (_) => PatientHistoryScreen(patient: patient)));
                    }
                  },
                ),

              const SizedBox(height: 40),
              Center(child: Text('MediCare v1.1  •  Team 18',
                  style: TextStyle(color: Colors.grey[400], fontSize: 11))),
            ],
          ),
        ),
      ),
    );
  }

  // ── Active recording banner ────────────────────────────────────────────────
  Widget _buildRecordingBanner(RecordingStateService rs) {
    final elapsed = rs.elapsedString;
    final patientName = rs.recordingPatient?.name;
    final deviceName  = rs.recordingDevice?.name ?? 'Device';

    return GestureDetector(
      onTap: _openRecordingFromFab,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: const Color(0xFFD63031),
          borderRadius: BorderRadius.circular(14),
          boxShadow: [BoxShadow(
              color: const Color(0xFFD63031).withOpacity(0.35),
              blurRadius: 12, offset: const Offset(0, 4))],
        ),
        child: Row(children: [
          _PulsingDot(),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Recording in Progress',
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14)),
            const SizedBox(height: 2),
            Text(
              patientName != null ? '$deviceName  •  $patientName' : deviceName,
              style: TextStyle(color: Colors.white.withOpacity(0.85), fontSize: 12),
            ),
          ])),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.2), borderRadius: BorderRadius.circular(8)),
            child: Text(elapsed,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold,
                    fontSize: 14, fontFamily: 'monospace')),
          ),
          const SizedBox(width: 8),
          const Icon(Icons.chevron_right_rounded, color: Colors.white),
        ]),
      ),
    );
  }

  // ── Connected device card ──────────────────────────────────────────────────
  // CHANGED: label text now reflects the action available on tap
  Widget _buildDeviceCard(DeviceConnectionService ds, DeviceConnectionStatus status) {
    final isConnected = status == DeviceConnectionStatus.connected;
    final isConnecting = status == DeviceConnectionStatus.connecting;
    final isWifi = ds.connectionType == ConnectionType.wifi;
    final device = ds.connectedDevice ?? ds.pendingDevice;
    final deviceName = device?.name ?? ds.connectedWifiDevice?.name ??
        (ds.savedDevices.isNotEmpty ? ds.savedDevices.first.name : null);
    final statusColor = isConnected
        ? const Color(0xFF0D9E8A)
        : isConnecting
            ? const Color(0xFF1A8FD1)
            : Colors.grey;

    return GestureDetector(
      onTap: _openDeviceScreen,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: statusColor.withOpacity(0.4),
          ),
          boxShadow: [BoxShadow(color: statusColor.withOpacity(0.08), blurRadius: 8, offset: const Offset(0, 3))],
        ),
        child: Row(children: [
          Container(
            width: 40, height: 40,
            decoration: BoxDecoration(
              color: statusColor.withOpacity(0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: isConnecting
                ? const Padding(
                    padding: EdgeInsets.all(10),
                    child: CircularProgressIndicator(strokeWidth: 2.2),
                  )
                : Icon(
                    isConnected
                        ? (isWifi ? Icons.wifi_rounded : Icons.bluetooth_connected_rounded)
                        : Icons.bluetooth_disabled_rounded,
                    color: statusColor,
                    size: 22,
                  ),
          ),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              isConnected
                  ? (isWifi ? 'WiFi Device Connected' : 'Device Connected')
                  : isConnecting
                      ? 'Connecting to Device'
                      : 'No Device Connected',
              style: TextStyle(
                fontSize: 13, fontWeight: FontWeight.w600,
                color: statusColor,
              ),
            ),
            if (deviceName != null) ...[
              const SizedBox(height: 2),
              Text(deviceName, style: TextStyle(fontSize: 12, color: Colors.grey[500]),
                  overflow: TextOverflow.ellipsis),
            ],
            if (isConnecting) ...[
              const SizedBox(height: 2),
              Text(
                'Connecting\u2026',
                style: TextStyle(fontSize: 11, color: Colors.grey[500]),
              ),
            ],
          ])),
          // Action hint — "View Status" when connected, "Connect" otherwise
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: const Color(0xFF1A8FD1).withOpacity(0.10),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              isConnected
                  ? 'View Status'
                  : isConnecting
                      ? 'Connecting'
                      : 'Connect',
              style: const TextStyle(fontSize: 11, color: Color(0xFF1A8FD1), fontWeight: FontWeight.w600),
            ),
          ),
        ]),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Pulsing red dot widget for the recording banner
// ─────────────────────────────────────────────────────────────────────────────
class _PulsingDot extends StatefulWidget {
  @override
  State<_PulsingDot> createState() => _PulsingDotState();
}

class _PulsingDotState extends State<_PulsingDot> with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  late Animation<double> _anim;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 800))
      ..repeat(reverse: true);
    _anim = Tween<double>(begin: 0.5, end: 1.0).animate(_ctrl);
  }

  @override
  void dispose() { _ctrl.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _anim,
      child: Container(
        width: 10, height: 10,
        decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Dashboard action card
// ─────────────────────────────────────────────────────────────────────────────

class _DashboardActionCard extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _DashboardActionCard({
    required this.icon, required this.color, required this.title,
    required this.subtitle, required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white, borderRadius: BorderRadius.circular(14),
      elevation: 2, shadowColor: color.withOpacity(0.15),
      child: InkWell(
        onTap: onTap, borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Row(children: [
            Container(width: 52, height: 52,
                decoration: BoxDecoration(color: color.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(13)),
                child: Icon(icon, color: color, size: 28)),
            const SizedBox(width: 16),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600,
                  color: Color(0xFF0D3B66))),
              const SizedBox(height: 2),
              Text(subtitle, style: TextStyle(fontSize: 13, color: Colors.grey[500])),
            ])),
            Icon(Icons.chevron_right_rounded, color: Colors.grey[400]),
          ]),
        ),
      ),
    );
  }
}

class HomePage extends StatelessWidget {
  const HomePage({super.key});
  @override
  Widget build(BuildContext context) => const DashboardPage();
}