/*
 * MediCare — DHT11 BLE + WiFi Sensor + Multi-User Counter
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
 *  Supports TWO connection modes simultaneously:
 *    • BLE (Bluetooth) — existing Nordic UART Service
 *    • WiFi TCP        — connects to "Cherry" hotspot, TCP server on port 80
 *
 *  1. SENSOR STREAMING (automatic, every 2 s when connected):
 *       Sends:  TEMP:25.4,HUM:60.2
 *
 *  2. MULTI-USER COUNTER:
 *       "Alice:10"   → Alice's counter starts at 10, increments every 10 s
 *       "Alice:stop" → stops Alice's counter
 *       "stop"       → stops ALL counters + pauses DHT streaming
 *
 *  3. CHAT (greetings, fallback)
 *
 *  4. CONTROL COMMANDS:
 *       "START"  → resume DHT11 streaming
 *       "STOP"   → pause DHT11 streaming + stop all counters
 *       "STATUS" → one-shot DHT11 reading right now
 *
 * ── Required libraries ────────────────────────────────────────────────────────
 *   1. "DHT sensor library" by Adafruit
 *   2. "Adafruit Unified Sensor" by Adafruit
 *   3. "ESP32 BLE Arduino" (comes with ESP32 board package)
 */

#include <BLEDevice.h>
#include <BLEServer.h>
#include <BLEUtils.h>
#include <BLE2902.h>
#include <DHT.h>
#include <WiFi.h>

// ── WiFi credentials ──────────────────────────────────────────────────────────
const char* WIFI_SSID     = "Cherry";
const char* WIFI_PASSWORD = "Cherry12449";
const int   TCP_PORT      = 8080;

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

// ── Multi-user counter ────────────────────────────────────────────────────────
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

// ── WiFi / TCP globals ────────────────────────────────────────────────────────
WiFiServer  tcpServer(TCP_PORT);
WiFiClient  tcpClient;          // currently connected WiFi client
String      wifiRxBuffer = "";  // buffer for incoming WiFi data

// ── DHT streaming state ───────────────────────────────────────────────────────
bool          isSending   = true;
unsigned long lastDHTSend = 0;

// =============================================================================
// sendToApp — sends to BLE (if connected) AND WiFi client (if connected)
// =============================================================================
void sendToApp(String msg) {
  msg += "\n";  // Flutter splits on \n

  // ── BLE send ────────────────────────────────────────────────────────────────
  if (deviceConnected) {
    const int MTU = 20;
    int len = msg.length();
    for (int i = 0; i < len; i += MTU) {
      String chunk = msg.substring(i, min(i + MTU, len));
      pTxCharacteristic->setValue(chunk.c_str());
      pTxCharacteristic->notify();
      delay(10);
    }
  }

  // ── WiFi TCP send ────────────────────────────────────────────────────────────
  if (tcpClient && tcpClient.connected()) {
    tcpClient.print(msg);
  }

  Serial.print("Sent: ");
  Serial.print(msg);
}

// =============================================================================
// sendDHTReading
// =============================================================================
void sendDHTReading() {
  float humidity    = dht.readHumidity();
  float temperature = dht.readTemperature();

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
// Counter helpers
// =============================================================================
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

void stopAllCounters() {
  for (int i = 0; i < MAX_USERS; i++) {
    users[i].active = false;
  }
  sendToApp("All counters stopped!");
}

// =============================================================================
// processMessage — handles commands from both BLE and WiFi
// =============================================================================
void processMessage(String message) {
  Serial.print("Received: ");
  Serial.println(message);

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

  if (contentLower == "start") {
    isSending = true;
    sendToApp("STATUS:STREAMING_STARTED");
    return;
  }

  if (contentLower == "status") {
    sendDHTReading();
    return;
  }

  if (contentLower.indexOf("hi")      >= 0 ||
      contentLower.indexOf("hello")   >= 0 ||
      contentLower.indexOf("hey")     >= 0 ||
      contentLower.indexOf("morning") >= 0) {
    sendToApp("Hello " + senderName + ", Greetings from ESP32-MediCare!");
    return;
  }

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

  sendToApp("Message received from " + senderName + " 👍");
}

// =============================================================================
// BLE callbacks
// =============================================================================
class ServerCallbacks : public BLEServerCallbacks {
  void onConnect(BLEServer* pSrv) {
    deviceConnected = true;
    isSending       = true;
    Serial.println("BLE device connected!");
  }
  void onDisconnect(BLEServer* pSrv) {
    deviceConnected = false;
    Serial.println("BLE disconnected. Restarting advertising...");
    delay(500);
    pSrv->startAdvertising();
  }
};

class RxCallbacks : public BLECharacteristicCallbacks {
  void onWrite(BLECharacteristic* pCharacteristic) {
    String rxValue = pCharacteristic->getValue().c_str();
    static String buffer = "";
    buffer += rxValue;
    int newlineIdx;
    while ((newlineIdx = buffer.indexOf('\n')) >= 0) {
      String line = buffer.substring(0, newlineIdx);
      line.trim();
      buffer = buffer.substring(newlineIdx + 1);
      if (line.length() > 0) processMessage(line);
    }
  }
};

// =============================================================================
// setup
// =============================================================================
void setup() {
  Serial.begin(115200);
  Serial.println("MediCare DHT11 + BLE + WiFi starting...");

  // Init counter slots
  for (int i = 0; i < MAX_USERS; i++) {
    users[i].name      = "";
    users[i].value     = 0;
    users[i].startTime = 0;
    users[i].active    = false;
  }

  dht.begin();
  delay(2000);

  // ── WiFi setup ───────────────────────────────────────────────────────────────
  Serial.print("Connecting to hotspot: ");
  Serial.println(WIFI_SSID);
  WiFi.begin(WIFI_SSID, WIFI_PASSWORD);

  int wifiTries = 0;
  while (WiFi.status() != WL_CONNECTED && wifiTries < 20) {
    delay(500);
    Serial.print(".");
    wifiTries++;
  }

  if (WiFi.status() == WL_CONNECTED) {
    Serial.println("\nWiFi connected!");
    Serial.print("ESP32 IP Address: ");
    Serial.println(WiFi.localIP());   // <-- note this IP for the app
    tcpServer.begin();
    Serial.print("TCP server started on port ");
    Serial.println(TCP_PORT);
  } else {
    Serial.println("\nWiFi not found — running BLE only.");
  }

  // ── BLE setup ────────────────────────────────────────────────────────────────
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

  Serial.println("BLE advertising started.");
  Serial.println("Ready — waiting for BLE or WiFi connection.");
}

// =============================================================================
// loop
// =============================================================================
void loop() {
  unsigned long now = millis();

  // ── Handle new WiFi TCP client ───────────────────────────────────────────────
  if (WiFi.status() == WL_CONNECTED) {
    WiFiClient newClient = tcpServer.available();
    if (newClient) {
      tcpClient = newClient;
      isSending = true;
      Serial.print("WiFi client connected: ");
      Serial.println(tcpClient.remoteIP());
    }

    // Read commands from WiFi client
    if (tcpClient && tcpClient.connected() && tcpClient.available()) {
      while (tcpClient.available()) {
        char c = tcpClient.read();
        if (c == '\n') {
          wifiRxBuffer.trim();
          if (wifiRxBuffer.length() > 0) processMessage(wifiRxBuffer);
          wifiRxBuffer = "";
        } else {
          wifiRxBuffer += c;
        }
      }
    }
  }

  // ── DHT11 periodic streaming ─────────────────────────────────────────────────
  bool anyoneConnected = deviceConnected || (tcpClient && tcpClient.connected());
  if (anyoneConnected && isSending) {
    if (now - lastDHTSend >= DHT_INTERVAL_MS) {
      lastDHTSend = now;
      sendDHTReading();
    }
  }

  // ── Counter updates ───────────────────────────────────────────────────────────
  for (int i = 0; i < MAX_USERS; i++) {
    if (users[i].active &&
        (now - users[i].startTime >= COUNTER_INTERVAL)) {
      users[i].value++;
      sendToApp(users[i].name + ", updated value = " + String(users[i].value));
      users[i].startTime = now;
    }
  }

  delay(50);
}
