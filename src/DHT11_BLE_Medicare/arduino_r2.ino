/*
 * MediCare ESP32 — Multi-Sensor BLE NUS Server  (R2)
 * Team 18
 *
 * Supported sensors:
 *   1. DHT11  — Temperature & Humidity  (pins defined below)
 *   2. Audio  — Analog microphone / stethoscope on ADC pin
 *   3. Any analog sensor — map to a key in the data format
 *
 * BLE data format accepted by the Flutter app:
 *   Single:     TEMP:36.5
 *   Multi:      TEMP:36.5,HUMIDITY:60,HR:75
 *   JSON:       {"TEMP":36.5,"HUMIDITY":60}
 *   Audio:      AUDIO:0.82   (normalized -1 to 1 OR raw ADC 0-4095)
 *
 * Commands received from app:
 *   START   → begin streaming
 *   STOP    → pause streaming
 *   STATUS  → send a status message back
 */

#include <BLEDevice.h>
#include <BLEServer.h>
#include <BLEUtils.h>
#include <BLE2902.h>
#include <DHT.h>

// ── Pin config ────────────────────────────────────────────────────────────────
#define DHT_PIN       4       // GPIO4 — connect DHT11 DATA pin here
#define DHT_TYPE      DHT11
#define AUDIO_PIN     34      // GPIO34 — analog mic / stethoscope (ADC1_CH6)
                              // Set to -1 to disable audio

// ── Streaming config ──────────────────────────────────────────────────────────
#define SENSOR_INTERVAL_MS    2000   // How often to send sensor data (ms)
#define AUDIO_INTERVAL_MS     50     // How often to send audio sample (ms)
#define AUDIO_ENABLED         true   // Set false if no microphone connected

// ── NUS UUIDs (must match Flutter app) ───────────────────────────────────────
#define SERVICE_UUID    "6e400001-b5a3-f393-e0a9-e50e24dcca9e"
#define CHAR_UUID_RX    "6e400002-b5a3-f393-e0a9-e50e24dcca9e"
#define CHAR_UUID_TX    "6e400003-b5a3-f393-e0a9-e50e24dcca9e"

// ── Globals ───────────────────────────────────────────────────────────────────
BLEServer*          pServer          = nullptr;
BLECharacteristic*  pTxCharacteristic = nullptr;
bool deviceConnected = false;
bool streaming       = false;       // controlled by START/STOP from app

DHT dht(DHT_PIN, DHT_TYPE);

unsigned long lastSensorSend = 0;
unsigned long lastAudioSend  = 0;

// ── BLE callbacks ─────────────────────────────────────────────────────────────
class ServerCallbacks : public BLEServerCallbacks {
  void onConnect(BLEServer*) {
    deviceConnected = true;
    Serial.println("✅ Device connected!");
  }
  void onDisconnect(BLEServer* srv) {
    deviceConnected = false;
    streaming = false;
    Serial.println("❌ Disconnected. Restarting advertising...");
    delay(500);
    srv->startAdvertising();
  }
};

class RxCallbacks : public BLECharacteristicCallbacks {
  void onWrite(BLECharacteristic* pChar) {
    String cmd = pChar->getValue().c_str();
    cmd.trim();
    cmd.toUpperCase();
    Serial.print("📩 Received: "); Serial.println(cmd);

    if (cmd == "START") {
      streaming = true;
      sendText("STATUS:STREAMING_STARTED");
      Serial.println("▶ Streaming started");
    } else if (cmd == "STOP") {
      streaming = false;
      sendText("STATUS:STREAMING_STOPPED");
      Serial.println("⏹ Streaming stopped");
    } else if (cmd == "STATUS") {
      String msg = "STATUS:";
      msg += streaming ? "STREAMING" : "IDLE";
      msg += ",DEVICE:ESP32-MediCare";
      sendText(msg);
    } else {
      // Echo back unrecognised command
      String reply = "ESP32 got: " + cmd;
      sendText(reply);
    }
  }
};

// ── Helper: send text over BLE TX ─────────────────────────────────────────────
void sendText(const String& msg) {
  if (!deviceConnected || pTxCharacteristic == nullptr) return;
  String line = msg + "\n";
  // BLE MTU is ~20 bytes — chunk if needed
  const int mtu = 20;
  for (int i = 0; i < (int)line.length(); i += mtu) {
    String chunk = line.substring(i, min(i + mtu, (int)line.length()));
    pTxCharacteristic->setValue(chunk.c_str());
    pTxCharacteristic->notify();
    delay(10);  // small delay between chunks
  }
}

// ── Setup ─────────────────────────────────────────────────────────────────────
void setup() {
  Serial.begin(115200);
  Serial.println("🚀 MediCare ESP32 starting...");

  dht.begin();
  Serial.println("✅ DHT11 initialized");

  if (AUDIO_ENABLED && AUDIO_PIN >= 0) {
    pinMode(AUDIO_PIN, INPUT);
    Serial.println("✅ Audio/Microphone pin configured");
  }

  // BLE init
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
  BLEDevice::startAdvertising();

  Serial.println("✅ BLE ready — waiting for connection...");
  Serial.println("   Connect from MediCare app, then send START");
}

// ── Loop ──────────────────────────────────────────────────────────────────────
void loop() {
  if (!deviceConnected) { delay(100); return; }

  unsigned long now = millis();

  // ── Sensor data (TEMP, HUMIDITY) every SENSOR_INTERVAL_MS ────────────────
  if (streaming && (now - lastSensorSend >= SENSOR_INTERVAL_MS)) {
    lastSensorSend = now;
    sendSensorData();
  }

  // ── Audio data every AUDIO_INTERVAL_MS ───────────────────────────────────
  if (AUDIO_ENABLED && AUDIO_PIN >= 0 && streaming && (now - lastAudioSend >= AUDIO_INTERVAL_MS)) {
    lastAudioSend = now;
    sendAudioSample();
  }

  delay(10);
}

// ── Read and send DHT11 temperature + humidity ─────────────────────────────
void sendSensorData() {
  float temp = dht.readTemperature();
  float humidity = dht.readHumidity();

  if (isnan(temp) || isnan(humidity)) {
    Serial.println("⚠️ DHT11 read failed — check wiring on GPIO" + String(DHT_PIN));
    // Send simulated data for testing if sensor not connected
    // Comment out the next 3 lines when real sensor is connected:
    temp     = 36.5 + (random(-10, 10) / 10.0);
    humidity = 60.0 + (random(-5, 5));
    Serial.println("   (Using simulated data)");
  }

  // Format: TEMP:36.5,HUMIDITY:60.2
  String msg = "TEMP:" + String(temp, 1) + ",HUMIDITY:" + String(humidity, 1);
  sendText(msg);
  Serial.print("📤 Sent: "); Serial.println(msg);

  // ── Add more sensors here ────────────────────────────────────────────────
  // Example: pulse oximeter on I2C
  // float hr = readHeartRate();
  // float spo2 = readSpO2();
  // String msg2 = "HR:" + String(hr, 0) + ",SPO2:" + String(spo2, 1);
  // sendText(msg2);
  //
  // Example: glucose sensor on SPI
  // float glucose = readGlucose();
  // sendText("GLUCOSE:" + String(glucose, 1));
  //
  // Example: blood pressure
  // sendText("BPSYS:120,BPDIA:80");
}

// ── Read and send audio sample (stethoscope / microphone) ─────────────────
void sendAudioSample() {
  // Read ADC (0–4095 on ESP32)
  int raw = analogRead(AUDIO_PIN);

  // Normalize to -1.0 to 1.0
  float normalized = ((float)raw / 2047.5f) - 1.0f;

  String msg = "AUDIO:" + String(normalized, 3);
  sendText(msg);
  // Don't print every audio sample — it floods Serial
}

/*
 * ── HOW TO ADD A NEW SENSOR ────────────────────────────────────────────────
 *
 * 1. Include the sensor library at the top
 * 2. Initialize it in setup()
 * 3. In sendSensorData() (or a new timed block), read the value
 * 4. Format as: "KEY:VALUE\n" using one of these keys:
 *      HR      → Heart Rate (BPM)
 *      SPO2    → Blood Oxygen (%)
 *      TEMP    → Temperature (°C)
 *      BPSYS   → Blood Pressure Systolic (mmHg)
 *      BPDIA   → Blood Pressure Diastolic (mmHg)
 *      GLUCOSE → Blood Glucose (mg/dL)
 *      AUDIO   → Stethoscope audio sample
 *      HUMIDITY→ Humidity (%RH)
 *      RAW     → Any numeric value
 *
 * The Flutter app automatically displays, color-codes, and saves any key it receives.
 * No app changes needed — just send the right key!
 *
 * ── STETHOSCOPE WIRING ─────────────────────────────────────────────────────
 * MAX9814 microphone amplifier:
 *   VDD  → 3.3V
 *   GND  → GND
 *   OUT  → GPIO34 (AUDIO_PIN)
 *   AR   → leave floating (auto gain)
 *   GAIN → leave floating (60dB gain)
 *
 * ── DHT11 WIRING ───────────────────────────────────────────────────────────
 *   VCC  → 3.3V or 5V
 *   DATA → GPIO4 (DHT_PIN)  + 10kΩ pull-up to VCC
 *   GND  → GND
 */
