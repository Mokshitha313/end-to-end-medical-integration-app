#include <Arduino.h>
#include <BLEDevice.h>
#include <BLEServer.h>
#include <BLEUtils.h>
#include <BLE2902.h>

// ================= CONFIG =================
#define AUDIO_INPUT_PIN 4
#define SAMPLES_PER_BUFFER 256

#define SERVICE_UUID        "12345678-1234-1234-1234-1234567890ab"
#define AUDIO_CHAR_UUID     "12345678-1234-1234-1234-1234567890ac"
#define COMMAND_CHAR_UUID   "12345678-1234-1234-1234-1234567890ad"

// ================= BLE =================
BLECharacteristic* audioCharacteristic;
BLECharacteristic* commandCharacteristic;

bool deviceConnected = false;
bool isStreaming = false;

// ================= BLE SERVER CALLBACK =================
class ServerCallbacks : public BLEServerCallbacks {
  void onConnect(BLEServer* pServer) {
    deviceConnected = true;
    Serial.println("📱 BLE Connected");
  }a

  void onDisconnect(BLEServer* pServer) {
    deviceConnected = false;
    Serial.println("❌ BLE Disconnected");

    // 🔁 Restart advertising so app can reconnect
    BLEDevice::startAdvertising();
    Serial.println("📡 Advertising restarted");
  }
};

// ================= COMMAND CALLBACK =================
class CommandCallback : public BLECharacteristicCallbacks {
  void onWrite(BLECharacteristic *c) {
    String cmd = c->getValue().c_str();
    cmd.trim();
    cmd.toLowerCase();

    Serial.println("📩 Command: " + cmd);

    if (cmd == "start") {
      isStreaming = true;
      Serial.println("▶ Streaming started");
    } 
    else if (cmd == "stop") {
      isStreaming = false;
      Serial.println("⏹ Streaming stopped");
    }
  }
};

// ================= AUDIO STREAM =================
void streamRawAudio() {
  int16_t buffer[SAMPLES_PER_BUFFER];

  // Collect samples
  for (int i = 0; i < SAMPLES_PER_BUFFER; i++) {
    int raw = analogRead(AUDIO_INPUT_PIN);

    // Convert 12-bit (0–4095) → signed (-2048 to +2047)
    buffer[i] = raw - 2048;

    delayMicroseconds(1000); // 1kHz sampling
  }

  // Send via BLE
  if (deviceConnected && isStreaming) {
    uint8_t* ptr = (uint8_t*)buffer;
    int totalBytes = SAMPLES_PER_BUFFER * 2;

    const int chunkSize = 200;

    for (int i = 0; i < totalBytes; i += chunkSize) {
      int len = min(chunkSize, totalBytes - i);

      uint8_t packet[205];
      packet[0] = 0xAA; // audio marker

      memcpy(packet + 1, ptr + i, len);

      audioCharacteristic->setValue(packet, len + 1);
      audioCharacteristic->notify();

      delay(5); // ⚠ required for BLE stability
    }
  }
}

// ================= SETUP =================
void setup() {
  Serial.begin(115200);
  delay(1500);

  Serial.println("HELLO TEST");
  Serial.println("🚀 Starting BLE Audio Stream Device");

  analogReadResolution(12);
  analogSetAttenuation(ADC_11db);

  BLEDevice::init("Audio_Stream_Device");

  BLEServer *server = BLEDevice::createServer();
  server->setCallbacks(new ServerCallbacks());

  BLEService *service = server->createService(SERVICE_UUID);

  audioCharacteristic = service->createCharacteristic(
    AUDIO_CHAR_UUID,
    BLECharacteristic::PROPERTY_NOTIFY
  );
  audioCharacteristic->addDescriptor(new BLE2902());

  commandCharacteristic = service->createCharacteristic(
    COMMAND_CHAR_UUID,
    BLECharacteristic::PROPERTY_WRITE
  );
  commandCharacteristic->setCallbacks(new CommandCallback());

  service->start();

  BLEAdvertising *advertising = BLEDevice::getAdvertising();
  advertising->addServiceUUID(SERVICE_UUID);
  advertising->setScanResponse(true);

  BLEDevice::startAdvertising();

  Serial.println("✅ BLE Ready");
}

// ================= LOOP =================
void loop() {
  if (isStreaming) {
    streamRawAudio();
  }

  delay(1);
}