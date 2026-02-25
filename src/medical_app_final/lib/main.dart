import 'package:flutter/material.dart';
import 'bluetooth_permission_page.dart';

void main() {
  runApp(const MedicalApp());
}

// ─────────────────────────────────────────────────────────────────────────────
// In-memory user "database"
// ─────────────────────────────────────────────────────────────────────────────

class UserStore {
  UserStore._();
  static final Map<String, _User> _users = {};

  static bool register({
    required String name,
    required String phone,
    required String email,
    required String password,
  }) {
    if (_users.containsKey(email.toLowerCase())) return false;
    _users[email.toLowerCase()] = _User(
      name: name,
      phone: phone,
      email: email.toLowerCase(),
      password: password,
    );
    return true;
  }

  static _User? login({required String email, required String password}) {
    final user = _users[email.toLowerCase()];
    if (user == null) return null;
    if (user.password != password) return null;
    return user;
  }

  static bool emailExists(String email) =>
      _users.containsKey(email.toLowerCase());
}

class _User {
  final String name;
  final String phone;
  final String email;
  final String password;
  const _User({
    required this.name,
    required this.phone,
    required this.email,
    required this.password,
  });
}

// ─────────────────────────────────────────────────────────────────────────────
// App
// ─────────────────────────────────────────────────────────────────────────────

class MedicalApp extends StatelessWidget {
  const MedicalApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MediCare',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF1A8FD1)),
        useMaterial3: true,
      ),
      home: const AuthPage(),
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
  late AnimationController _animCtrl;
  late Animation<double> _fadeAnim;

  // Login fields
  final _loginEmailCtrl = TextEditingController();
  final _loginPassCtrl = TextEditingController();
  bool _loginObscure = true;

  // Signup fields
  final _signNameCtrl = TextEditingController();
  final _signPhoneCtrl = TextEditingController();
  final _signEmailCtrl = TextEditingController();
  final _signPassCtrl = TextEditingController();
  bool _signObscure = true;

  final _loginFormKey = GlobalKey<FormState>();
  final _signupFormKey = GlobalKey<FormState>();

  @override
  void initState() {
    super.initState();
    _animCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 350));
    _fadeAnim =
        CurvedAnimation(parent: _animCtrl, curve: Curves.easeInOut);
    _animCtrl.forward();
  }

  @override
  void dispose() {
    _animCtrl.dispose();
    _loginEmailCtrl.dispose();
    _loginPassCtrl.dispose();
    _signNameCtrl.dispose();
    _signPhoneCtrl.dispose();
    _signEmailCtrl.dispose();
    _signPassCtrl.dispose();
    super.dispose();
  }

  void _toggleMode() {
    _animCtrl.reverse().then((_) {
      setState(() => _isLogin = !_isLogin);
      _animCtrl.forward();
    });
  }

  void _doLogin() {
    if (!_loginFormKey.currentState!.validate()) return;

    final email = _loginEmailCtrl.text.trim();
    final password = _loginPassCtrl.text;

    if (!UserStore.emailExists(email)) {
      _showSnack('No account found. Please sign up first.', isError: true);
      return;
    }

    final user = UserStore.login(email: email, password: password);
    if (user == null) {
      _showSnack('Incorrect password. Please try again.', isError: true);
      return;
    }

    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const HomePage()),
    );
  }

  void _doSignup() {
    if (!_signupFormKey.currentState!.validate()) return;

    final success = UserStore.register(
      name: _signNameCtrl.text.trim(),
      phone: _signPhoneCtrl.text.trim(),
      email: _signEmailCtrl.text.trim(),
      password: _signPassCtrl.text,
    );

    if (!success) {
      _showSnack(
        'An account with this email already exists. Please login.',
        isError: true,
      );
      return;
    }

    _showSnack('Account created! You can now login.', isError: false);
    _signNameCtrl.clear();
    _signPhoneCtrl.clear();
    _signEmailCtrl.clear();
    _signPassCtrl.clear();
    Future.delayed(const Duration(milliseconds: 800), _toggleMode);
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF0F6FC),
      body: SafeArea(
        child: SingleChildScrollView(
          padding:
          const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildHeader(),
              const SizedBox(height: 32),
              FadeTransition(
                opacity: _fadeAnim,
                child:
                _isLogin ? _buildLoginForm() : _buildSignupForm(),
              ),
              const SizedBox(height: 20),
              _buildToggleRow(),
            ],
          ),
        ),
      ),
    );
  }

  // ── Header with stethoscope image ──────────────────────────────────────────

  Widget _buildHeader() {
    return Column(
      children: [
        const SizedBox(height: 10),

        // Circular container with stethoscope/heart image
        Container(
          width: 110,
          height: 110,
          decoration: BoxDecoration(
            color: const Color(0xFF1A8FD1),
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF1A8FD1).withOpacity(0.40),
                blurRadius: 24,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: ClipOval(
            child: Image.network(
              // Stethoscope SVG rendered as PNG via open-source CDN
              'https://img.icons8.com/ios-filled/100/ffffff/stethoscope.png',
              width: 110,
              height: 110,
              fit: BoxFit.cover,
              // Fallback: show heart icon while loading or on error
              loadingBuilder: (context, child, loadingProgress) {
                if (loadingProgress == null) return child;
                return const Center(
                  child: CircularProgressIndicator(
                    color: Colors.white,
                    strokeWidth: 2.5,
                  ),
                );
              },
              errorBuilder: (context, error, stackTrace) {
                // Fallback to a painted stethoscope using CustomPaint
                return const Center(
                  child: _StethoscopeIcon(),
                );
              },
            ),
          ),
        ),

        const SizedBox(height: 16),
        const Text(
          'MediCare',
          style: TextStyle(
            fontSize: 30,
            fontWeight: FontWeight.bold,
            color: Color(0xFF0D3B66),
            letterSpacing: 1.2,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          _isLogin ? 'Login to your account' : 'Create a new account',
          style:
          const TextStyle(fontSize: 14, color: Color(0xFF5E7A99)),
        ),
      ],
    );
  }

  // ── Login Form ─────────────────────────────────────────────────────────────

  Widget _buildLoginForm() {
    return _card(
      child: Form(
        key: _loginFormKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _sectionLabel('LOGIN'),
            const SizedBox(height: 20),
            _field(
              controller: _loginEmailCtrl,
              label: 'Email Address',
              icon: Icons.email_outlined,
              keyboardType: TextInputType.emailAddress,
              validator: (v) {
                if (v == null || v.trim().isEmpty) return 'Email is required';
                if (!v.contains('@')) return 'Enter a valid email';
                return null;
              },
            ),
            const SizedBox(height: 16),
            _field(
              controller: _loginPassCtrl,
              label: 'Password',
              icon: Icons.lock_outline,
              obscure: _loginObscure,
              suffixIcon: _eyeIcon(
                obscure: _loginObscure,
                onTap: () =>
                    setState(() => _loginObscure = !_loginObscure),
              ),
              validator: (v) {
                if (v == null || v.isEmpty) return 'Password is required';
                return null;
              },
            ),
            const SizedBox(height: 24),
            _primaryButton('LOGIN', _doLogin),
          ],
        ),
      ),
    );
  }

  // ── Signup Form ────────────────────────────────────────────────────────────

  Widget _buildSignupForm() {
    return _card(
      child: Form(
        key: _signupFormKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _sectionLabel('SIGN UP'),
            const SizedBox(height: 20),
            _field(
              controller: _signNameCtrl,
              label: 'Full Name',
              icon: Icons.person_outline,
              validator: (v) {
                if (v == null || v.trim().isEmpty) return 'Name is required';
                if (v.trim().length < 2) return 'Enter a valid name';
                return null;
              },
            ),
            const SizedBox(height: 16),
            _field(
              controller: _signPhoneCtrl,
              label: 'Phone Number',
              icon: Icons.phone_outlined,
              keyboardType: TextInputType.phone,
              validator: (v) {
                if (v == null || v.trim().isEmpty)
                  return 'Phone number is required';
                if (v.trim().length < 10)
                  return 'Enter a valid 10-digit phone number';
                return null;
              },
            ),
            const SizedBox(height: 16),
            _field(
              controller: _signEmailCtrl,
              label: 'Email Address',
              icon: Icons.email_outlined,
              keyboardType: TextInputType.emailAddress,
              validator: (v) {
                if (v == null || v.trim().isEmpty) return 'Email is required';
                if (!v.contains('@')) return 'Enter a valid email';
                return null;
              },
            ),
            const SizedBox(height: 16),
            _field(
              controller: _signPassCtrl,
              label: 'Password',
              icon: Icons.lock_outline,
              obscure: _signObscure,
              suffixIcon: _eyeIcon(
                obscure: _signObscure,
                onTap: () =>
                    setState(() => _signObscure = !_signObscure),
              ),
              validator: (v) {
                if (v == null || v.isEmpty) return 'Password is required';
                if (v.length < 6)
                  return 'Password must be at least 6 characters';
                return null;
              },
            ),
            const SizedBox(height: 24),
            _primaryButton('CREATE ACCOUNT', _doSignup),
          ],
        ),
      ),
    );
  }

  // ── Shared Widgets ─────────────────────────────────────────────────────────

  Widget _card({required Widget child}) {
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
      child: child,
    );
  }

  Widget _sectionLabel(String text) {
    return Row(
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
        Text(
          text,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.bold,
            color: Color(0xFF0D3B66),
            letterSpacing: 2,
          ),
        ),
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
        labelStyle:
        const TextStyle(color: Color(0xFF5E7A99), fontSize: 14),
        prefixIcon:
        Icon(icon, color: const Color(0xFF1A8FD1), size: 20),
        suffixIcon: suffixIcon,
        filled: true,
        fillColor: const Color(0xFFF0F6FC),
        errorStyle:
        const TextStyle(color: Color(0xFFD63031), fontSize: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide:
          const BorderSide(color: Color(0xFF1A8FD1), width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide:
          const BorderSide(color: Color(0xFFD63031), width: 1.2),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide:
          const BorderSide(color: Color(0xFFD63031), width: 1.5),
        ),
        contentPadding:
        const EdgeInsets.symmetric(vertical: 16, horizontal: 16),
      ),
    );
  }

  Widget _eyeIcon(
      {required bool obscure, required VoidCallback onTap}) {
    return IconButton(
      icon: Icon(
        obscure
            ? Icons.visibility_off_outlined
            : Icons.visibility_outlined,
        color: const Color(0xFF5E7A99),
        size: 20,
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
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14)),
        elevation: 4,
        shadowColor: const Color(0xFF1A8FD1).withOpacity(0.4),
      ),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.bold,
          letterSpacing: 1.4,
        ),
      ),
    );
  }

  Widget _buildToggleRow() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          _isLogin
              ? "Don't have an account? "
              : 'Already have an account? ',
          style:
          const TextStyle(color: Color(0xFF5E7A99), fontSize: 14),
        ),
        GestureDetector(
          onTap: _toggleMode,
          child: Text(
            _isLogin ? 'Sign Up' : 'Login',
            style: const TextStyle(
              color: Color(0xFF1A8FD1),
              fontSize: 14,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Fallback stethoscope icon (CustomPaint — no internet needed)
// ─────────────────────────────────────────────────────────────────────────────

class _StethoscopeIcon extends StatelessWidget {
  const _StethoscopeIcon();

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: const Size(70, 70),
      painter: _StethoscopePainter(),
    );
  }
}

class _StethoscopePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    final double cx = size.width / 2;
    final double cy = size.height / 2;

    // Chest piece (circle at bottom)
    canvas.drawCircle(Offset(cx, cy + 18), 10, paint);

    // Tube going up from chest piece
    final tubePath = Path();
    tubePath.moveTo(cx, cy + 8);
    tubePath.cubicTo(cx, cy - 5, cx + 20, cy - 5, cx + 20, cy - 18);
    tubePath.cubicTo(cx + 20, cy - 30, cx + 10, cy - 34, cx, cy - 32);
    tubePath.cubicTo(cx - 10, cy - 30, cx - 20, cy - 26, cx - 20, cy - 18);
    tubePath.cubicTo(cx - 20, cy - 5, cx, cy - 5, cx, cy + 8);
    canvas.drawPath(tubePath, paint);

    // Left ear tip
    canvas.drawCircle(Offset(cx - 20, cy - 18), 3, paint..style = PaintingStyle.fill);
    // Right ear tip
    canvas.drawCircle(Offset(cx + 20, cy - 18), 3, paint);

    // Reset to stroke for remaining
    paint.style = PaintingStyle.stroke;
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// ─────────────────────────────────────────────────────────────────────────────
// Home Page — points to Bluetooth Permission Page
// ─────────────────────────────────────────────────────────────────────────────

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return const BluetoothPermissionPage();   // ← Points to permission page
  }
}