#include <BLEDevice.h>
#include <BLEServer.h>
#include <BLEUtils.h>
#include <BLE2902.h>
#include <DHT.h>
#include <WiFi.h>
#include <ESPmDNS.h>

// ── WiFi / hotspot credentials ────────────────────────────
const char* WIFI_SSID     = "Cherry";
const char* WIFI_PASSWORD = "Cherry12449";
const int   TCP_PORT      = 8080;

// ── WiFi connect timeout (ms) — BLE starts regardless ─────
#define WIFI_CONNECT_TIMEOUT_MS 10000

// ── Pin config ─────────────────────────────────────────────
#define DHT_PIN       4
#define DHT_TYPE      DHT11
#define AUDIO_PIN     34

// ── Config ────────────────────────────────────────────────
#define SENSOR_INTERVAL_MS    2000
#define AUDIO_INTERVAL_MS     50
#define AUDIO_ENABLED         true

#define SERVICE_UUID    "6e400001-b5a3-f393-e0a9-e50e24dcca9e"
#define CHAR_UUID_RX    "6e400002-b5a3-f393-e0a9-e50e24dcca9e"
#define CHAR_UUID_TX    "6e400003-b5a3-f393-e0a9-e50e24dcca9e"

// ── BLE globals ───────────────────────────────────────────
BLEServer* pServer = nullptr;
BLECharacteristic* pTxCharacteristic = nullptr;
bool deviceConnected = false;
bool streaming = false;

// ── WiFi / TCP globals ────────────────────────────────────
WiFiServer tcpServer(TCP_PORT);
WiFiClient tcpClient;
String     wifiRxBuffer = "";
bool       wifiReady = false;

DHT dht(DHT_PIN, DHT_TYPE);

unsigned long lastSensorSend = 0;
unsigned long lastAudioSend  = 0;

// ── Send to both BLE and WiFi ─────────────────────────────
void sendText(const String& msg) {
  String line = msg + "\n";

  // BLE send
  if (deviceConnected && pTxCharacteristic != nullptr) {
    const int mtu = 20;
    for (int i = 0; i < (int)line.length(); i += mtu) {
      String chunk = line.substring(i, min(i + mtu, (int)line.length()));
      pTxCharacteristic->setValue(chunk.c_str());
      pTxCharacteristic->notify();
      delay(10);
    }
  }

  // WiFi TCP send
  if (tcpClient && tcpClient.connected()) {
    tcpClient.print(line);
  }
}

// ── Command handler (shared for BLE and WiFi) ─────────────
void handleCommand(String cmd) {
  cmd.trim();
  cmd.toUpperCase();

  if (cmd == "START") {
    streaming = true;
    sendText("STATUS:STREAMING_STARTED");
  } else if (cmd == "STOP") {
    streaming = false;
    sendText("STATUS:STREAMING_STOPPED");
  } else if (cmd == "STATUS") {
    sendText("STATUS:OK");
  }
}

// ── BLE callbacks ─────────────────────────────────────────
class ServerCallbacks : public BLEServerCallbacks {
  void onConnect(BLEServer*) {
    deviceConnected = true;
    Serial.println("BLE device connected!");
  }
  void onDisconnect(BLEServer* srv) {
    deviceConnected = false;
    streaming = false;
    delay(500);
    srv->startAdvertising();
    Serial.println("BLE disconnected — advertising restarted.");
  }
};

class RxCallbacks : public BLECharacteristicCallbacks {
  void onWrite(BLECharacteristic* pChar) {
    String cmd = pChar->getValue().c_str();
    handleCommand(cmd);
  }
};

// ── Setup ─────────────────────────────────────────────────
void setup() {
  Serial.begin(115200);
  delay(500);

  dht.begin();

  if (AUDIO_ENABLED && AUDIO_PIN >= 0) {
    pinMode(AUDIO_PIN, INPUT);
  }

  // ── WiFi connect with timeout (non-blocking for BLE) ─────
  Serial.print("Connecting to hotspot: ");
  Serial.println(WIFI_SSID);
  WiFi.mode(WIFI_STA);
  WiFi.disconnect();
  delay(100);
  WiFi.begin(WIFI_SSID, WIFI_PASSWORD);

  unsigned long wifiStart = millis();
  while (WiFi.status() != WL_CONNECTED) {
    if (millis() - wifiStart >= WIFI_CONNECT_TIMEOUT_MS) {
      Serial.println("\nWiFi timeout — continuing in BLE-only mode.");
      WiFi.disconnect(true);
      break;
    }
    delay(500);
    Serial.print(".");
  }

  if (WiFi.status() == WL_CONNECTED) {
    wifiReady = true;
    Serial.println("\nWiFi connected!");
    Serial.print("ESP32 IP: ");
    Serial.println(WiFi.localIP());
    tcpServer.begin();
    Serial.print("TCP server on port ");
    Serial.println(TCP_PORT);
    MDNS.begin("esp32-medicare");
    MDNS.addService("tcp", "tcp", TCP_PORT);
    Serial.println("mDNS: esp32-medicare.local");
  } else {
    Serial.println("WiFi not available — BLE only mode.");
  }

  // ── BLE setup (always runs regardless of WiFi) ────────────
  BLEDevice::init("ESP32-MediCare");
  pServer = BLEDevice::createServer();
  pServer->setCallbacks(new ServerCallbacks());

  BLEService* pService = pServer->createService(SERVICE_UUID);

  pTxCharacteristic = pService->createCharacteristic(
    CHAR_UUID_TX, BLECharacteristic::PROPERTY_NOTIFY);
  pTxCharacteristic->addDescriptor(new BLE2902());

  BLECharacteristic* pRxChar = pService->createCharacteristic(
    CHAR_UUID_RX,
    BLECharacteristic::PROPERTY_WRITE | BLECharacteristic::PROPERTY_WRITE_NR);
  pRxChar->setCallbacks(new RxCallbacks());

  pService->start();

  BLEAdvertising* pAdv = BLEDevice::getAdvertising();
  pAdv->addServiceUUID(SERVICE_UUID);
  pAdv->setScanResponse(true);
  pAdv->setMinPreferred(0x06);
  pAdv->setMinPreferred(0x12);
  BLEDevice::startAdvertising();

  Serial.println("BLE advertising started — device name: ESP32-MediCare");
  Serial.println("Ready. Waiting for BLE or WiFi connection...");
}

// ── Loop ──────────────────────────────────────────────────
void loop() {
  unsigned long now = millis();

  // ── Accept new WiFi client ────────────────────────────────
  if (wifiReady && WiFi.status() == WL_CONNECTED) {
    WiFiClient newClient = tcpServer.available();
    if (newClient) {
      tcpClient = newClient;
      streaming = true;
      Serial.print("WiFi client connected: ");
      Serial.println(tcpClient.remoteIP());
    }

    // Read commands from WiFi client
    if (tcpClient && tcpClient.connected() && tcpClient.available()) {
      while (tcpClient.available()) {
        char c = tcpClient.read();
        if (c == '\n') {
          if (wifiRxBuffer.length() > 0) handleCommand(wifiRxBuffer);
          wifiRxBuffer = "";
        } else {
          wifiRxBuffer += c;
        }
      }
    }
  }

  // ── Stream sensor data if anyone is connected ─────────────
  bool anyConnected = deviceConnected || (tcpClient && tcpClient.connected());

  if (anyConnected && streaming && (now - lastSensorSend >= SENSOR_INTERVAL_MS)) {
    lastSensorSend = now;
    sendSensorData();
  }

  if (AUDIO_ENABLED && anyConnected && streaming && (now - lastAudioSend >= AUDIO_INTERVAL_MS)) {
    lastAudioSend = now;
    sendAudioSample();
  }

  delay(10);
}

// ── DHT11 read ────────────────────────────────────────────
void sendSensorData() {
  float temp     = dht.readTemperature();
  float humidity = dht.readHumidity();

  if (isnan(temp) || isnan(humidity)) {
    Serial.println("DHT read failed");
    temp     = 36.5;
    humidity = 60.0;
  }

  String msg = "TEMP:" + String(temp, 1) +
               ",HUMIDITY:" + String(humidity, 1);
  sendText(msg);
  Serial.println(msg);
}

// ── Audio read ────────────────────────────────────────────
void sendAudioSample() {
  int raw = analogRead(AUDIO_PIN);
  float normalized = ((float)raw / 2047.5f) - 1.0f;
  String msg = "AUDIO:" + String(normalized, 3);
  sendText(msg);
}
