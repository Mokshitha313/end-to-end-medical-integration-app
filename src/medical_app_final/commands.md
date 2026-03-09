# ─────────────────────────────────────────────────────────────────────────────
# MediCare — Complete Run Commands Reference
# ─────────────────────────────────────────────────────────────────────────────


# ═════════════════════════════════════════════════════════════════════════════
# BACKEND — Run this FIRST in Terminal 1 (always required)
# ═════════════════════════════════════════════════════════════════════════════

cd ~/project-monorepo-team-18/src/backend
source venv/bin/activate
uvicorn main:app --reload --host 0.0.0.0 --port 8000

# ✅ Backend is working when you see:
#    "Connected to MongoDB Atlas"
#    "Uvicorn running on http://0.0.0.0:8000"

# ⚠️  If MongoDB fails to connect:
#    → Go to cloud.mongodb.com → Resume your cluster (free tier auto-pauses)

# ⚠️  If venv not found (first time setup):
#    python3 -m venv venv
#    source venv/bin/activate
#    pip install -r requirements.txt


# ═════════════════════════════════════════════════════════════════════════════
# FRONTEND — Run in Terminal 2
# ═════════════════════════════════════════════════════════════════════════════

cd ~/project-monorepo-team-18/src/medical
flutter pub get   # only needed first time or after pubspec.yaml changes


# ─────────────────────────────────────────────────────────────────────────────
# 1. CHROME / LINUX DESKTOP
# ─────────────────────────────────────────────────────────────────────────────

# config.dart settings:
#   const bool _kIsPhysicalPhone = false;
#   const bool _kIsAndroidEmulator = false;

flutter run -d chrome --web-port 8080
# App opens at: http://localhost:8080

# For Linux desktop instead of Chrome:
flutter run -d linux


# ─────────────────────────────────────────────────────────────────────────────
# 2. ANDROID EMULATOR
# ─────────────────────────────────────────────────────────────────────────────

# config.dart settings:
#   const bool _kIsPhysicalPhone = false;
#   const bool _kIsAndroidEmulator = true;

flutter run -d android


# ─────────────────────────────────────────────────────────────────────────────
# 3. PHYSICAL ANDROID PHONE (USB cable)
# ─────────────────────────────────────────────────────────────────────────────

# BEFORE RUNNING — do these steps:
#   a) Connect phone via USB cable
#   b) Enable USB Debugging on phone:
#      Settings → About Phone → tap Build Number 7 times
#      Settings → Developer Options → enable USB Debugging
#   c) Tap "Allow" on the USB debugging popup on phone
#   d) Make sure phone and laptop are on SAME WiFi
#   e) Get your laptop IP:
#      hostname -I   ← use the first IP shown e.g. 10.124.89.198

# config.dart settings:
#   const bool _kIsPhysicalPhone = true;
#   const bool _kIsAndroidEmulator = false;
#   const String _kPhysicalDeviceIp = 'YOUR_LAPTOP_IP'; ← from hostname -I

# Check phone is detected:
flutter devices

# Then run:
flutter run -d android


# ─────────────────────────────────────────────────────────────────────────────
# 4. PHYSICAL ANDROID PHONE (Wireless — no USB cable)
# ─────────────────────────────────────────────────────────────────────────────

# BEFORE RUNNING — do these steps:
#   a) Phone and laptop must be on SAME WiFi
#   b) On phone: Settings → Developer Options → enable Wireless Debugging
#   c) Tap "Pair device with pairing code" → note the IP:PORT and code

# Pair the device (run once):
adb pair IP:PORT   # enter pairing code when prompted

# Connect:
adb connect IP:PORT

# Check detected:
flutter devices

# config.dart settings: (same as USB phone above)
#   const bool _kIsPhysicalPhone = true;
#   const bool _kIsAndroidEmulator = false;
#   const String _kPhysicalDeviceIp = 'YOUR_LAPTOP_IP'; ← from hostname -I

flutter run -d android


# ─────────────────────────────────────────────────────────────────────────────
# 5. BUILD APK (share with anyone on same WiFi or after cloud deployment)
# ─────────────────────────────────────────────────────────────────────────────

flutter build apk --release

# APK location:
# build/app/outputs/flutter-apk/app-release.apk
# Share via WhatsApp / Google Drive / USB transfer


# ═════════════════════════════════════════════════════════════════════════════
# COMMON ISSUES & FIXES
# ═════════════════════════════════════════════════════════════════════════════

# ❌ "command not found: uvicorn"
#    → You forgot to activate venv: source venv/bin/activate

# ❌ MongoDB connection error
#    → Go to cloud.mongodb.com and Resume your cluster

# ❌ Timeout on phone
#    → Run hostname -I and update _kPhysicalDeviceIp in config.dart
#    → Make sure phone and laptop are on same WiFi
#    → Run: sudo ufw allow 8000

# ❌ "Failed to compile" Flutter error
#    → Run: flutter pub get

# ❌ Phone not detected
#    → Check USB debugging is enabled
#    → Run: adb devices

# ⚠️  Every time you change WiFi network:
#    1. Run hostname -I to get new laptop IP
#    2. Update _kPhysicalDeviceIp in config.dart
#    3. Restart flutter run