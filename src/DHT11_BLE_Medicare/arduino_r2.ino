#include <BLEDevice.h>
#include <BLEServer.h>
#include <BLEUtils.h>
#include <BLE2902.h>
#include <DHT.h>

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

// ── Globals ───────────────────────────────────────────────
BLEServer* pServer = nullptr;
BLECharacteristic* pTxCharacteristic = nullptr;
bool deviceConnected = false;
bool streaming = false;

DHT dht(DHT_PIN, DHT_TYPE);

unsigned long lastSensorSend = 0;
unsigned long lastAudioSend  = 0;

// ── BLE callbacks ─────────────────────────────────────────
class ServerCallbacks : public BLEServerCallbacks {
  void onConnect(BLEServer*) {
    deviceConnected = true;
    Serial.println("Device connected!");
  }
  void onDisconnect(BLEServer* srv) {
    deviceConnected = false;
    streaming = false;
    delay(500);
    srv->startAdvertising();
  }
};

void sendText(const String& msg);

class RxCallbacks : public BLECharacteristicCallbacks {
  void onWrite(BLECharacteristic* pChar) {
    String cmd = pChar->getValue().c_str();
    cmd.trim();
    cmd.toUpperCase();

    if (cmd == "START") {
      streaming = true;
      sendText("STATUS:STREAMING_STARTED");
    } 
    else if (cmd == "STOP") {
      streaming = false;
      sendText("STATUS:STREAMING_STOPPED");
    } 
    else if (cmd == "STATUS") {
      sendText("STATUS:OK");
    }
  }
};

// ── BLE send helper ───────────────────────────────────────
void sendText(const String& msg) {
  if (!deviceConnected || pTxCharacteristic == nullptr) return;

  String line = msg + "\n";
  const int mtu = 20;

  for (int i = 0; i < line.length(); i += mtu) {
    String chunk = line.substring(i, min(i + mtu, (int)line.length()));
    pTxCharacteristic->setValue(chunk.c_str());
    pTxCharacteristic->notify();
    delay(10);
  }
}

// ── Setup ─────────────────────────────────────────────────
void setup() {
  Serial.begin(115200);

  dht.begin();

  if (AUDIO_ENABLED && AUDIO_PIN >= 0) {
    pinMode(AUDIO_PIN, INPUT);
  }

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
  BLEDevice::startAdvertising();

  Serial.println("Ready. Waiting for connection...");
}

// ── Loop ──────────────────────────────────────────────────
void loop() {
  if (!deviceConnected) {
    delay(100);
    return;
  }

  unsigned long now = millis();

  if (streaming && (now - lastSensorSend >= SENSOR_INTERVAL_MS)) {
    lastSensorSend = now;
    sendSensorData();
  }

  if (AUDIO_ENABLED && streaming && (now - lastAudioSend >= AUDIO_INTERVAL_MS)) {
    lastAudioSend = now;
    sendAudioSample();
  }

  delay(10);
}

// ── DHT11 read ────────────────────────────────────────────
void sendSensorData() {
  float temp = dht.readTemperature();
  float humidity = dht.readHumidity();

  if (isnan(temp) || isnan(humidity)) {
    Serial.println("DHT read failed");

    // fallback test values
    temp = 36.5;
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