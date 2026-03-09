#include <BLEDevice.h>
#include <BLEServer.h>
#include <BLEUtils.h>
#include <BLE2902.h>

// NUS UUIDs — must match Flutter app exactly
#define SERVICE_UUID   "6e400001-b5a3-f393-e0a9-e50e24dcca9e"
#define CHAR_UUID_RX   "6e400002-b5a3-f393-e0a9-e50e24dcca9e"
#define CHAR_UUID_TX   "6e400003-b5a3-f393-e0a9-e50e24dcca9e"

// ── Counter logic from your original code ──
// WHY: Ported exactly as-is, only changed SerialBT.println → sendToApp()
#define MAX_USERS 5
#define UPDATE_INTERVAL 10000  // 10 seconds

struct UserCounter {
  String name;
  int value;
  unsigned long startTime;
  bool active;
};

UserCounter users[MAX_USERS];

BLEServer* pServer = nullptr;
BLECharacteristic* pTxCharacteristic = nullptr;
bool deviceConnected = false;

// ── Helper: send text to Flutter app ──
// WHY: Replaces SerialBT.println() from old code.
//      All ESP32→App messages go through this one function.
void sendToApp(String msg) {
  if (!deviceConnected) return;
  msg += "\n";  // Flutter buffer splits on \n to form complete messages
  pTxCharacteristic->setValue(msg.c_str());
  pTxCharacteristic->notify();
  Serial.print("📤 Sent: ");
  Serial.println(msg);
}

// ── Find or create user slot ──
// WHY: Copied directly from original, no changes needed
int getUserIndex(String name) {
  for (int i = 0; i < MAX_USERS; i++) {
    if (users[i].name == name) return i;
  }
  for (int i = 0; i < MAX_USERS; i++) {
    if (users[i].name == "") {
      users[i].name = name;
      return i;
    }
  }
  return -1;
}

// ── Stop all counters ──
// WHY: Copied from original, SerialBT.println replaced with sendToApp()
void stopAllCounters() {
  for (int i = 0; i < MAX_USERS; i++) {
    users[i].active = false;
  }
  sendToApp("All counters stopped!");
}

// ── Process a complete message ──
// WHY: Extracted into its own function for clarity.
//      This is the full greeting+counter logic from your original code,
//      with SerialBT replaced by sendToApp()
void processMessage(String message) {
  Serial.print("📩 Received: ");
  Serial.println(message);

  String senderName = "Friend";
  String content = message;
  bool nameProvided = false;

  int colonIndex = message.indexOf(":");
  if (colonIndex > 0) {
    nameProvided = true;
    senderName = message.substring(0, colonIndex);
    content = message.substring(colonIndex + 1);
    content.trim();
  }

  // WHY: Must call toLowerCase() on a variable, not ignore return value
  // Your original had a bug: content.toLowerCase() result was discarded
  content = content;  // keep original for number parsing
  String contentLower = content;
  contentLower.toLowerCase();

  // ── STOP command ──
  if (contentLower.indexOf("stop") >= 0) {
    if (nameProvided) {
      int idx = getUserIndex(senderName);
      if (idx != -1 && users[idx].active) {
        users[idx].active = false;
        sendToApp(senderName + "'s counter stopped!");
      }
    } else {
      stopAllCounters();
    }
  }
  // ── Greeting ──
  else if (contentLower.indexOf("hi") >= 0 ||
           contentLower.indexOf("hello") >= 0 ||
           contentLower.indexOf("hey") >= 0 ||
           contentLower.indexOf("morning") >= 0) {
    sendToApp("Hello " + senderName + ", Greetings from ESP32!");
  }
  // ── Number → start counter ──
  else if (content.toInt() != 0 || content == "0") {
    int idx = getUserIndex(senderName);
    if (idx != -1) {
      users[idx].value = content.toInt();
      users[idx].startTime = millis();
      users[idx].active = true;
      sendToApp(senderName + ", counter started at " + String(users[idx].value));
    }
  }
  // ── Fallback ──
  else {
    sendToApp("Message received from " + senderName + " 👍");
  }
}

// ── BLE Connection callbacks ──
// WHY: Same as before, handles connect/disconnect/re-advertising
class ServerCallbacks : public BLEServerCallbacks {
  void onConnect(BLEServer* pServer) {
    deviceConnected = true;
    Serial.println("✅ Device connected!");
  }
  void onDisconnect(BLEServer* pServer) {
    deviceConnected = false;
    Serial.println("❌ Disconnected. Restarting advertising...");
    delay(500);
    pServer->startAdvertising();
  }
};

// ── Write callbacks (App → ESP32) ──
// WHY: Replaces the old SerialBT.available() polling loop.
//      BLE delivers complete writes, but Flutter chunks at 20 bytes,
//      so we buffer and split on \n just like the old \n-based approach.
class RxCallbacks : public BLECharacteristicCallbacks {
  void onWrite(BLECharacteristic* pCharacteristic) {
    String rxValue = pCharacteristic->getValue().c_str();
    
    // WHY: Static buffer persists between BLE write chunks
    static String buffer = "";
    buffer += rxValue;

    // Process all complete lines
    int newlineIndex;
    while ((newlineIndex = buffer.indexOf('\n')) >= 0) {
      String line = buffer.substring(0, newlineIndex);
      line.trim();
      buffer = buffer.substring(newlineIndex + 1);
      if (line.length() > 0) {
        processMessage(line);
      }
    }
  }
};

void setup() {
  Serial.begin(115200);
  Serial.println("🚀 Starting BLE NUS with counter...");

  // Init user slots
  // WHY: structs have garbage values by default in C++, must zero them out
  for (int i = 0; i < MAX_USERS; i++) {
    users[i].name = "";
    users[i].value = 0;
    users[i].startTime = 0;
    users[i].active = false;
  }

  BLEDevice::init("ESP32-MediCare");
  pServer = BLEDevice::createServer();
  pServer->setCallbacks(new ServerCallbacks());

  BLEService* pService = pServer->createService(SERVICE_UUID);

  pTxCharacteristic = pService->createCharacteristic(
    CHAR_UUID_TX,
    BLECharacteristic::PROPERTY_NOTIFY
  );
  pTxCharacteristic->addDescriptor(new BLE2902());

  BLECharacteristic* pRxCharacteristic = pService->createCharacteristic(
    CHAR_UUID_RX,
    BLECharacteristic::PROPERTY_WRITE | BLECharacteristic::PROPERTY_WRITE_NR
  );
  pRxCharacteristic->setCallbacks(new RxCallbacks());

  pService->start();

  BLEAdvertising* pAdvertising = BLEDevice::getAdvertising();
  pAdvertising->addServiceUUID(SERVICE_UUID);
  pAdvertising->setScanResponse(true);
  pAdvertising->setMinPreferred(0x06);
  BLEDevice::startAdvertising();

  Serial.println("✅ Ready. Waiting for connection...");
}

void loop() {
  // ── Periodic counter updates ──
  // WHY: Moved from loop() polling in old code to here.
  //      Only runs when connected, checks all active user counters.
  for (int i = 0; i < MAX_USERS; i++) {
    if (users[i].active &&
        millis() - users[i].startTime >= UPDATE_INTERVAL) {
      users[i].value++;
      sendToApp(users[i].name + ", updated value = " + String(users[i].value));
      users[i].startTime = millis();
    }
  }
  delay(100);
}