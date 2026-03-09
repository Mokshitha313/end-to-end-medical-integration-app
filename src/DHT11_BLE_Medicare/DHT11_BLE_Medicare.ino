/*
 * MediCare — DHT11 BLE Sensor + Multi-User Counter
 * Team 18
 *
 * Wiring:
 *   DHT11 DATA → GPIO 4
 *   DHT11 VCC  → 3.3V
 *   DHT11 GND  → GND
 *   (Optional) 10kΩ pull-up between DATA and VCC
 *
 * ── What this firmware does ──────────────────────────────────────────────────
 *
 *  1. SENSOR STREAMING (automatic, every 2 s when connected):
 *       Sends:  TEMP:25.4,HUM:60.2
 *       Flutter live_data_screen.dart parses this and plots it.
 *
 *  2. MULTI-USER COUNTER (ported exactly from Medical_with_counter.ino):
 *       Send a number to start a counter for yourself:
 *         "Alice:10"   → Alice's counter starts at 10, increments every 10 s
 *         "Bob:5"      → Bob's counter starts at 5
 *       Send STOP to stop your counter:
 *         "Alice:stop" → stops Alice's counter only
 *         "stop"       → stops ALL counters + pauses DHT streaming
 *       Up to MAX_USERS (5) simultaneous counters.
 *
 *  3. CHAT (greetings, fallback — chat_screen.dart still works):
 *       "hi" / "hello" / "hey" / "morning" → greeting reply
 *       Anything else → "Message received from X 👍"
 *
 *  4. CONTROL COMMANDS:
 *       "START"  → resume DHT11 streaming
 *       "STOP"   → pause DHT11 streaming + stop all counters
 *       "STATUS" → one-shot DHT11 reading right now
 *
 * ── Required libraries (Arduino Library Manager) ─────────────────────────────
 *   1. "DHT sensor library" by Adafruit
 *   2. "Adafruit Unified Sensor" by Adafruit
 *   3. "ESP32 BLE Arduino" (comes with ESP32 board package)
 */

#include <BLEDevice.h>
#include <BLEServer.h>
#include <BLEUtils.h>
#include <BLE2902.h>
#include <DHT.h>

// ── DHT11 config ──────────────────────────────────────────────────────────────
#define DHTPIN    4
#define DHTTYPE   DHT11
DHT dht(DHTPIN, DHTTYPE);

// ── BLE NUS UUIDs — must match Flutter app exactly ────────────────────────────
#define SERVICE_UUID  "6e400001-b5a3-f393-e0a9-e50e24dcca9e"
#define CHAR_UUID_RX  "6e400002-b5a3-f393-e0a9-e50e24dcca9e"  // App -> ESP32
#define CHAR_UUID_TX  "6e400003-b5a3-f393-e0a9-e50e24dcca9e"  // ESP32 -> App

// ── Timing ────────────────────────────────────────────────────────────────────
#define DHT_INTERVAL_MS   2000   // Send DHT11 reading every 2 s
#define COUNTER_INTERVAL  10000  // Counter increments every 10 s

// ── Multi-user counter (ported from Medical_with_counter.ino) ─────────────────
#define MAX_USERS 5

struct UserCounter {
  String        name;
  int           value;
  unsigned long startTime;
  bool          active;
};

UserCounter users[MAX_USERS];

// ── BLE globals ───────────────────────────────────────────────────────────────
BLEServer*         pServer           = nullptr;
BLECharacteristic* pTxCharacteristic = nullptr;
bool               deviceConnected   = false;

// ── DHT streaming state ───────────────────────────────────────────────────────
bool          isSending   = true;
unsigned long lastDHTSend = 0;

// =============================================================================
// sendToApp
// Replaces SerialBT.println() from original counter code.
// Chunks output at 20 bytes to respect BLE MTU.
// All ESP32->App messages go through here.
// =============================================================================
void sendToApp(String msg) {
  if (!deviceConnected) return;

  msg += "\n";               // Flutter splits on \n to form complete messages
  const int MTU = 20;
  int len = msg.length();

  for (int i = 0; i < len; i += MTU) {
    String chunk = msg.substring(i, min(i + MTU, len));
    pTxCharacteristic->setValue(chunk.c_str());
    pTxCharacteristic->notify();
    delay(10);               // small gap prevents BLE buffer overflow
  }

  Serial.print("Sent: ");
  Serial.println(msg);
}

// =============================================================================
// sendDHTReading
// Reads DHT11 and sends TEMP:xx.x,HUM:xx.x — the exact format that
// live_data_screen.dart parses with its KEY:VALUE splitter.
// =============================================================================
void sendDHTReading() {
  float humidity    = dht.readHumidity();
  float temperature = dht.readTemperature();  // Celsius

  if (isnan(humidity) || isnan(temperature)) {
    Serial.println("DHT11 read failed - check wiring");
    sendToApp("ERROR:DHT_READ_FAILED");
    return;
  }

  String payload = "TEMP:" + String(temperature, 1) +
                   ",HUM:"  + String(humidity,    1);
  sendToApp(payload);

  Serial.print("Temp: ");  Serial.print(temperature);
  Serial.print(" C  Hum: "); Serial.print(humidity);
  Serial.println(" %");
}

// =============================================================================
// Counter helpers — copied directly from Medical_with_counter.ino
// =============================================================================

// Find slot for existing user, or create a new one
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
  return -1;  // all slots full
}

// Stop every active counter
void stopAllCounters() {
  for (int i = 0; i < MAX_USERS; i++) {
    users[i].active = false;
  }
  sendToApp("All counters stopped!");
}

// =============================================================================
// processMessage
// Single entry point for everything received from the app.
// Combines: DHT control, counter protocol, chat greetings, fallback.
// =============================================================================
void processMessage(String message) {
  Serial.print("Received: ");
  Serial.println(message);

  // -- Parse optional "Name:content" prefix (counter protocol) ---------------
  String senderName   = "Friend";
  String content      = message;
  bool   nameProvided = false;

  int colonIndex = message.indexOf(":");
  if (colonIndex > 0) {
    nameProvided = true;
    senderName   = message.substring(0, colonIndex);
    content      = message.substring(colonIndex + 1);
    content.trim();
  }

  String contentLower = content;
  contentLower.toLowerCase();

  // -- 1. STOP ----------------------------------------------------------------
  // "stop"        -> stop ALL counters + pause DHT streaming
  // "Alice:stop"  -> stop Alice's counter only
  if (contentLower.indexOf("stop") >= 0) {
    if (nameProvided) {
      int idx = getUserIndex(senderName);
      if (idx != -1 && users[idx].active) {
        users[idx].active = false;
        sendToApp(senderName + "'s counter stopped!");
      }
    } else {
      stopAllCounters();
      isSending = false;
      sendToApp("STATUS:STREAMING_STOPPED");
    }
    return;
  }

  // -- 2. START — resume DHT streaming ----------------------------------------
  if (contentLower == "start") {
    isSending = true;
    sendToApp("STATUS:STREAMING_STARTED");
    return;
  }

  // -- 3. STATUS — one-shot DHT reading ---------------------------------------
  if (contentLower == "status") {
    sendDHTReading();
    return;
  }

  // -- 4. Greeting (chat mode) ------------------------------------------------
  if (contentLower.indexOf("hi")      >= 0 ||
      contentLower.indexOf("hello")   >= 0 ||
      contentLower.indexOf("hey")     >= 0 ||
      contentLower.indexOf("morning") >= 0) {
    sendToApp("Hello " + senderName + ", Greetings from ESP32-MediCare!");
    return;
  }

  // -- 5. Number -> start/reset a named user counter --------------------------
  // e.g. "Alice:10" -> Alice's counter starts at 10, increments every 10 s
  // e.g. "42"       -> Friend's counter starts at 42
  if (content.toInt() != 0 || content == "0") {
    int idx = getUserIndex(senderName);
    if (idx != -1) {
      users[idx].value     = content.toInt();
      users[idx].startTime = millis();
      users[idx].active    = true;
      sendToApp(senderName + ", counter started at " + String(users[idx].value));
    } else {
      sendToApp("Max users reached (" + String(MAX_USERS) + ")");
    }
    return;
  }

  // -- 6. Fallback (chat mode) ------------------------------------------------
  sendToApp("Message received from " + senderName + " 👍");
}

// =============================================================================
// BLE callbacks
// =============================================================================
class ServerCallbacks : public BLEServerCallbacks {
  void onConnect(BLEServer* pSrv) {
    deviceConnected = true;
    isSending       = true;   // auto-start DHT streaming on connect
    Serial.println("Device connected!");
  }
  void onDisconnect(BLEServer* pSrv) {
    deviceConnected = false;
    Serial.println("Disconnected. Restarting advertising...");
    delay(500);
    pSrv->startAdvertising();
  }
};

// Receives text from Flutter app, buffers BLE chunks, fires processMessage
// per complete line (split on \n — same approach as Medical_with_counter.ino)
class RxCallbacks : public BLECharacteristicCallbacks {
  void onWrite(BLECharacteristic* pCharacteristic) {
    String rxValue = pCharacteristic->getValue().c_str();

    // Static buffer persists between chunked BLE writes
    static String buffer = "";
    buffer += rxValue;

    int newlineIdx;
    while ((newlineIdx = buffer.indexOf('\n')) >= 0) {
      String line = buffer.substring(0, newlineIdx);
      line.trim();
      buffer = buffer.substring(newlineIdx + 1);
      if (line.length() > 0) {
        processMessage(line);
      }
    }
  }
};

// =============================================================================
// setup
// =============================================================================
void setup() {
  Serial.begin(115200);
  Serial.println("MediCare DHT11 + Counter BLE starting...");

  // Init counter slots (C++ structs have garbage values by default)
  for (int i = 0; i < MAX_USERS; i++) {
    users[i].name      = "";
    users[i].value     = 0;
    users[i].startTime = 0;
    users[i].active    = false;
  }

  dht.begin();
  delay(2000);  // DHT11 needs ~1 s to stabilise after power-on

  BLEDevice::init("ESP32-MediCare");
  pServer = BLEDevice::createServer();
  pServer->setCallbacks(new ServerCallbacks());

  BLEService* pService = pServer->createService(SERVICE_UUID);

  // TX: ESP32 -> App (NOTIFY)
  pTxCharacteristic = pService->createCharacteristic(
    CHAR_UUID_TX,
    BLECharacteristic::PROPERTY_NOTIFY
  );
  pTxCharacteristic->addDescriptor(new BLE2902());

  // RX: App -> ESP32 (WRITE)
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

  Serial.println("Ready. Waiting for connection...");
  Serial.println("DHT11 streams TEMP+HUM every 2 s.");
  Serial.println("Send 'Name:number' to start a counter.");
}

// =============================================================================
// loop
// =============================================================================
void loop() {
  unsigned long now = millis();

  // -- 1. DHT11 periodic streaming -------------------------------------------
  if (deviceConnected && isSending) {
    if (now - lastDHTSend >= DHT_INTERVAL_MS) {
      lastDHTSend = now;
      sendDHTReading();
    }
  }

  // -- 2. Counter periodic updates (from Medical_with_counter.ino) -----------
  // Runs independently of isSending; checks all active user counters.
  for (int i = 0; i < MAX_USERS; i++) {
    if (users[i].active &&
        (now - users[i].startTime >= COUNTER_INTERVAL)) {
      users[i].value++;
      sendToApp(users[i].name + ", updated value = " + String(users[i].value));
      users[i].startTime = now;  // reset window for next increment
    }
  }

  delay(50);  // yield CPU
}
