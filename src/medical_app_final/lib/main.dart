import 'package:flutter/material.dart';
import 'dart:async';
import 'bluetooth_permission_page.dart';
import 'services/api_service.dart';
import 'services/device_connection_service.dart';
import 'screens/history_screen.dart';
import 'screens/sessions_screen.dart';
import 'screens/patient_selector_screen.dart';
import 'screens/add_edit_patient_screen.dart';
import 'screens/patient_detail_screen.dart';
import 'screens/patient_history_screen.dart';
import 'screens/live_data_screen.dart';
import 'screens/required_device_connection_screen.dart';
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

      final nav = _navigatorKey.currentState;
      final ctx = _navigatorKey.currentContext;
      if (ctx == null || nav == null) return;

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
    return const DashboardPage();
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

class _AuthPageState extends State<AuthPage>
    with SingleTickerProviderStateMixin {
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
    _animCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 350));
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
        email: _loginEmailCtrl.text.trim(),
        password: _loginPassCtrl.text,
      );
      if (!mounted) return;
      if (result.success) {
        Navigator.of(context).pushReplacement(
            MaterialPageRoute(builder: (_) => const DashboardPage()));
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
        name:     _signNameCtrl.text.trim(),
        phone:    _signPhoneCtrl.text.trim(),
        email:    _signEmailCtrl.text.trim(),
        password: _signPassCtrl.text,
      );
      if (!mounted) return;
      if (result.success) {
        _showSnack('Account created! Logging you in…', isError: false);
        await Future.delayed(const Duration(milliseconds: 600));
        if (!mounted) return;
        Navigator.of(context).pushReplacement(
            MaterialPageRoute(builder: (_) => const DashboardPage()));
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
      backgroundColor:
          isError ? const Color(0xFFD63031) : const Color(0xFF0D9E8A),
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
              FadeTransition(
                opacity: _fadeAnim,
                child: _isLogin ? _buildLoginForm() : _buildSignupForm(),
              ),
              const SizedBox(height: 20),
              _buildToggleRow(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Column(
      children: [
        const SizedBox(height: 10),
        Container(
          width: 110, height: 110,
          decoration: BoxDecoration(
            color: const Color(0xFF1A8FD1),
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF1A8FD1).withOpacity(0.40),
                blurRadius: 24, offset: const Offset(0, 10),
              ),
            ],
          ),
          child: ClipOval(
            child: Image.network(
              'https://img.icons8.com/ios-filled/100/ffffff/stethoscope.png',
              width: 110, height: 110, fit: BoxFit.cover,
              loadingBuilder: (context, child, loadingProgress) {
                if (loadingProgress == null) return child;
                return const Center(
                    child: CircularProgressIndicator(
                        color: Colors.white, strokeWidth: 2.5));
              },
              errorBuilder: (context, error, stackTrace) =>
                  const Center(child: _StethoscopeIcon()),
            ),
          ),
        ),
        const SizedBox(height: 16),
        const Text('MediCare',
            style: TextStyle(
                fontSize: 30, fontWeight: FontWeight.bold,
                color: Color(0xFF0D3B66), letterSpacing: 1.2)),
        const SizedBox(height: 5),
        Text(
          _isLogin ? 'Login to your account' : 'Create a new account',
          style: const TextStyle(fontSize: 14, color: Color(0xFF5E7A99)),
        ),
      ],
    );
  }

  Widget _buildLoginForm() {
    return _card(
      child: Form(
        key: _loginFormKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _sectionLabel('LOGIN'),
            const SizedBox(height: 20),
            _field(controller: _loginEmailCtrl, label: 'Email Address',
                icon: Icons.email_outlined,
                keyboardType: TextInputType.emailAddress,
                validator: (v) {
                  if (v == null || v.trim().isEmpty) return 'Email is required';
                  if (!v.contains('@')) return 'Enter a valid email';
                  return null;
                }),
            const SizedBox(height: 16),
            _field(controller: _loginPassCtrl, label: 'Password',
                icon: Icons.lock_outline, obscure: _loginObscure,
                suffixIcon: _eyeIcon(
                    obscure: _loginObscure,
                    onTap: () => setState(() => _loginObscure = !_loginObscure)),
                validator: (v) {
                  if (v == null || v.isEmpty) return 'Password is required';
                  return null;
                }),
            const SizedBox(height: 24),
            _primaryButton('LOGIN', _doLogin),
            if (_isLoading) ...[
              const SizedBox(height: 12),
              const Center(child: CircularProgressIndicator(strokeWidth: 2)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSignupForm() {
    return _card(
      child: Form(
        key: _signupFormKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _sectionLabel('SIGN UP'),
            const SizedBox(height: 20),
            _field(controller: _signNameCtrl, label: 'Full Name',
                icon: Icons.person_outline,
                validator: (v) {
                  if (v == null || v.trim().isEmpty) return 'Name is required';
                  if (v.trim().length < 2) return 'Enter a valid name';
                  return null;
                }),
            const SizedBox(height: 16),
            _field(controller: _signPhoneCtrl, label: 'Phone Number',
                icon: Icons.phone_outlined,
                keyboardType: TextInputType.phone,
                validator: (v) {
                  if (v == null || v.trim().isEmpty) return 'Phone number is required';
                  if (v.trim().length < 10) return 'Enter a valid 10-digit phone number';
                  return null;
                }),
            const SizedBox(height: 16),
            _field(controller: _signEmailCtrl, label: 'Email Address',
                icon: Icons.email_outlined,
                keyboardType: TextInputType.emailAddress,
                validator: (v) {
                  if (v == null || v.trim().isEmpty) return 'Email is required';
                  if (!v.contains('@')) return 'Enter a valid email';
                  return null;
                }),
            const SizedBox(height: 16),
            _field(controller: _signPassCtrl, label: 'Password',
                icon: Icons.lock_outline, obscure: _signObscure,
                suffixIcon: _eyeIcon(
                    obscure: _signObscure,
                    onTap: () => setState(() => _signObscure = !_signObscure)),
                validator: (v) {
                  if (v == null || v.isEmpty) return 'Password is required';
                  if (v.length < 6) return 'Password must be at least 6 characters';
                  return null;
                }),
            const SizedBox(height: 24),
            _primaryButton('CREATE ACCOUNT', _doSignup),
            if (_isLoading) ...[
              const SizedBox(height: 12),
              const Center(child: CircularProgressIndicator(strokeWidth: 2)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _card({required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
              color: const Color(0xFF1A8FD1).withOpacity(0.10),
              blurRadius: 28, offset: const Offset(0, 10)),
        ],
      ),
      child: child,
    );
  }

  Widget _sectionLabel(String text) {
    return Row(
      children: [
        Container(width: 4, height: 18,
            decoration: BoxDecoration(
                color: const Color(0xFF1A8FD1),
                borderRadius: BorderRadius.circular(2))),
        const SizedBox(width: 10),
        Text(text,
            style: const TextStyle(
                fontSize: 13, fontWeight: FontWeight.bold,
                color: Color(0xFF0D3B66), letterSpacing: 2)),
      ],
    );
  }

  Widget _field({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    TextInputType? keyboardType,
    bool obscure = false,
    Widget? suffixIcon,
    String? Function(String?)? validator,
  }) {
    return TextFormField(
      controller: controller,
      obscureText: obscure,
      keyboardType: keyboardType,
      validator: validator,
      autovalidateMode: AutovalidateMode.onUserInteraction,
      style: const TextStyle(color: Color(0xFF0D3B66), fontSize: 15),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(color: Color(0xFF5E7A99), fontSize: 14),
        prefixIcon: Icon(icon, color: const Color(0xFF1A8FD1), size: 20),
        suffixIcon: suffixIcon,
        filled: true,
        fillColor: const Color(0xFFF0F6FC),
        errorStyle: const TextStyle(color: Color(0xFFD63031), fontSize: 12),
        border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Color(0xFF1A8FD1), width: 1.5)),
        errorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Color(0xFFD63031), width: 1.2)),
        focusedErrorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Color(0xFFD63031), width: 1.5)),
        contentPadding:
            const EdgeInsets.symmetric(vertical: 16, horizontal: 16),
      ),
    );
  }

  Widget _eyeIcon({required bool obscure, required VoidCallback onTap}) {
    return IconButton(
      icon: Icon(
        obscure ? Icons.visibility_off_outlined : Icons.visibility_outlined,
        color: const Color(0xFF5E7A99), size: 20,
      ),
      onPressed: onTap,
    );
  }

  Widget _primaryButton(String label, VoidCallback onPressed) {
    return ElevatedButton(
      onPressed: onPressed,
      style: ElevatedButton.styleFrom(
        backgroundColor: const Color(0xFF1A8FD1),
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(vertical: 15),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        elevation: 4,
        shadowColor: const Color(0xFF1A8FD1).withOpacity(0.4),
      ),
      child: Text(label,
          style: const TextStyle(
              fontSize: 14, fontWeight: FontWeight.bold, letterSpacing: 1.4)),
    );
  }

  Widget _buildToggleRow() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          _isLogin ? "Don't have an account? " : 'Already have an account? ',
          style: const TextStyle(color: Color(0xFF5E7A99), fontSize: 14),
        ),
        GestureDetector(
          onTap: _toggleMode,
          child: Text(
            _isLogin ? 'Sign Up' : 'Login',
            style: const TextStyle(
                color: Color(0xFF1A8FD1),
                fontSize: 14, fontWeight: FontWeight.bold),
          ),
        ),
      ],
    );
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
      ..color = Colors.white
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final cx = size.width / 2;
    final cy = size.height / 2;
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
  static const bool _showPatientHistoryAction = true;
  static const bool _showRecordedSessionsAction = true;
  static const bool _showReadingHistoryAction = true;

  List<PatientModel> _patients = [];
  bool _loadingPatients = true;

  int  _readingCount = 0;
  bool _loadingCount = true;

  @override
  void initState() {
    super.initState();
    _loadStats();
    _loadPatients();
  }

  Future<void> _loadStats() async {
    final count = await ApiService.getReadingCount();
    if (mounted) setState(() { _readingCount = count; _loadingCount = false; });
  }

  Future<void> _loadPatients() async {
    final result = await ApiService.getPatients();
    if (!mounted) return;
    if (result.success) {
      setState(() {
        _patients = (result.data as List? ?? [])
            .map((p) => PatientModel.fromJson(p as Map<String, dynamic>))
            .toList();
        _loadingPatients = false;
      });
    } else {
      setState(() => _loadingPatients = false);
    }
  }

  Future<void> _refreshAll() async {
    await Future.wait([_loadStats(), _loadPatients()]);
  }

  Future<void> _logout() async {
    await ApiService.logout();
    DeviceConnectionService.instance.clearRuntimeConnection();
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const AuthPage()));
  }

  Future<void> _openRecordingFromFab() async {
    final deviceService = DeviceConnectionService.instance;
    final connectedDevice = deviceService.connectedDevice;

    if (deviceService.isConnected && connectedDevice != null) {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => LiveDataScreen(device: connectedDevice),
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
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Connect Device'),
          ),
        ],
      ),
    );

    if (shouldConnect == true && mounted) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => const RequiredDeviceConnectionScreen(),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final user  = ApiService.currentUser;
    final name  = user?['name']  as String? ?? 'User';
    final email = user?['email'] as String? ?? '';

    return Scaffold(
      backgroundColor: const Color(0xFFF0F6FC),
      floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
      floatingActionButton: Padding(
        padding: const EdgeInsets.only(right: 8, bottom: 8),
        child: FloatingActionButton(
          onPressed: _openRecordingFromFab,
          backgroundColor: const Color(0xFFD63031),
          foregroundColor: Colors.white,
          tooltip: 'Start Recording',
          child: const Icon(Icons.fiber_manual_record_rounded),
        ),
      ),
      appBar: AppBar(
        backgroundColor: const Color(0xFF1A8FD1),
        elevation: 0,
        automaticallyImplyLeading: false,
        title: const Row(
          children: [
            Icon(Icons.medical_services_rounded, color: Colors.white, size: 22),
            SizedBox(width: 10),
            Text('MediCare',
                style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 20)),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout, color: Colors.white),
            tooltip: 'Logout',
            onPressed: _logout,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refreshAll,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // ── Profile card ───────────────────────────────────────────
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF1A8FD1), Color(0xFF0D5C8E)],
                    begin: Alignment.topLeft, end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(18),
                  boxShadow: [
                    BoxShadow(
                        color: const Color(0xFF1A8FD1).withOpacity(0.35),
                        blurRadius: 18, offset: const Offset(0, 8)),
                  ],
                ),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 30,
                      backgroundColor: Colors.white.withOpacity(0.2),
                      child: Text(
                        name.isNotEmpty ? name[0].toUpperCase() : 'U',
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 26,
                            fontWeight: FontWeight.bold),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Welcome back,',
                              style: TextStyle(
                                  color: Colors.white.withOpacity(0.8),
                                  fontSize: 13)),
                          Text(name,
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 20,
                                  fontWeight: FontWeight.bold)),
                          const SizedBox(height: 2),
                          Text(email,
                              style: TextStyle(
                                  color: Colors.white.withOpacity(0.7),
                                  fontSize: 12)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 20),

              // ── Stats card ─────────────────────────────────────────────
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: [
                    BoxShadow(
                        color: const Color(0xFF1A8FD1).withOpacity(0.08),
                        blurRadius: 12, offset: const Offset(0, 4)),
                  ],
                ),
                child: Row(
                  children: [
                    Container(
                      width: 48, height: 48,
                      decoration: BoxDecoration(
                        color: const Color(0xFF1A8FD1).withOpacity(0.12),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(Icons.favorite_rounded,
                          color: Color(0xFF1A8FD1), size: 26),
                    ),
                    const SizedBox(width: 16),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Total Readings Stored',
                            style: TextStyle(color: Color(0xFF5E7A99), fontSize: 13)),
                        const SizedBox(height: 2),
                        _loadingCount
                            ? const SizedBox(
                                width: 20, height: 20,
                                child: CircularProgressIndicator(strokeWidth: 2))
                            : Text(
                                '$_readingCount',
                                style: const TextStyle(
                                    fontSize: 26,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF0D3B66)),
                              ),
                      ],
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 28),

              // ── Your Patients ────────────────────────────────────────
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'YOUR PATIENTS',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF5E7A99),
                        letterSpacing: 1.5),
                  ),
                  TextButton.icon(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const AddEditPatientScreen(),
                      ),
                    ).then((_) => _refreshAll()),
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('Add', style: TextStyle(fontSize: 12)),
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFF1A8FD1),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),

              if (_loadingPatients)
                const Center(
                  child: Padding(
                    padding: EdgeInsets.all(20),
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              else if (_patients.isEmpty)
                Container(
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: [
                      BoxShadow(
                          color: const Color(0xFF1A8FD1).withOpacity(0.06),
                          blurRadius: 8, offset: const Offset(0, 2)),
                    ],
                  ),
                  child: Column(children: [
                    const Icon(Icons.person_add_alt_1_rounded,
                        color: Color(0xFF5E7A99), size: 40),
                    const SizedBox(height: 10),
                    const Text('No patients yet',
                        style: TextStyle(
                            fontSize: 15, color: Color(0xFF5E7A99))),
                    const SizedBox(height: 6),
                    const Text('Add your first patient to get started',
                        style: TextStyle(
                            fontSize: 12, color: Color(0xFF5E7A99))),
                  ]),
                )
              else
                ...(_patients.map((patient) {
                  final colors = [
                    const Color(0xFF1A8FD1), const Color(0xFF0D9E8A),
                    const Color(0xFF6C5CE7), const Color(0xFFE8A020),
                  ];
                  final color = colors[patient.name.codeUnitAt(0) % colors.length];
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Material(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      elevation: 2,
                      shadowColor: color.withOpacity(0.12),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => PatientDetailScreen(patient: patient),
                            ),
                          );
                          if (mounted) _refreshAll();
                        },
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Row(children: [
                            CircleAvatar(
                              radius: 24,
                              backgroundColor: color.withOpacity(0.15),
                              child: Text(
                                patient.initials,
                                style: TextStyle(
                                    color: color,
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(patient.name,
                                      style: const TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w600,
                                          color: Color(0xFF0D3B66))),
                                  const SizedBox(height: 3),
                                  Row(children: [
                                    Text(
                                      '${patient.age} yrs  •  ${patient.gender}',
                                      style: TextStyle(
                                          fontSize: 12,
                                          color: Colors.grey[500]),
                                    ),
                                    if (patient.bloodGroup != null) ...[
                                      const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 6, vertical: 1),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFD63031)
                                              .withOpacity(0.1),
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: Text(patient.bloodGroup!,
                                            style: const TextStyle(
                                                fontSize: 10,
                                                fontWeight: FontWeight.bold,
                                                color: Color(0xFFD63031))),
                                      ),
                                    ],
                                  ]),
                                ],
                              ),
                            ),
                            Icon(Icons.chevron_right_rounded,
                                color: Colors.grey[400]),
                          ]),
                        ),
                      ),
                    ),
                  );
                }).toList()),

              // ── Unassigned Recordings (virtual patient) ────────────────
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Material(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  elevation: 2,
                  shadowColor: const Color(0xFF0D5C8E).withOpacity(0.12),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () async {
                      await Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const SessionsScreen(unassignedOnly: true),
                        ),
                      );
                      if (mounted) _refreshAll();
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(children: [
                        CircleAvatar(
                          radius: 24,
                          backgroundColor: const Color(0xFF0D5C8E).withOpacity(0.15),
                          child: const Icon(Icons.inventory_2_rounded,
                              color: Color(0xFF0D5C8E), size: 20),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Unassigned Recordings',
                                  style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF0D3B66))),
                              const SizedBox(height: 3),
                              Text('Recordings without a patient',
                                  style: TextStyle(
                                      fontSize: 12, color: Colors.grey[500])),
                            ],
                          ),
                        ),
                        Icon(Icons.chevron_right_rounded,
                            color: Colors.grey[400]),
                      ]),
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 28),

              const Text(
                'ACTIONS',
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF5E7A99),
                    letterSpacing: 1.5),
              ),
              const SizedBox(height: 12),

              // ── Scan & Connect ─────────────────────────────────────────
              _DashboardActionCard(
                icon: Icons.bluetooth_searching_rounded,
                color: const Color(0xFF1A8FD1),
                title: 'Scan & Connect Device',
                subtitle: 'Discover nearby BLE medical devices',
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const BluetoothPermissionPage()),
                ).then((_) => _refreshAll()),
              ),

              const SizedBox(height: 40),

              Center(
                child: Text(
                  'MediCare v1.1  •  Team 18',
                  style: TextStyle(color: Colors.grey[400], fontSize: 11),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DashboardActionCard extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _DashboardActionCard({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      elevation: 2,
      shadowColor: color.withOpacity(0.15),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Row(
            children: [
              Container(
                width: 52, height: 52,
                decoration: BoxDecoration(
                  color: color.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(icon, color: color, size: 28),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF0D3B66))),
                    const SizedBox(height: 2),
                    Text(subtitle,
                        style: TextStyle(
                            fontSize: 13, color: Colors.grey[500])),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: Colors.grey[400]),
            ],
          ),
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