#include <BLEDevice.h>
#include <BLEServer.h>
#include <BLEUtils.h>
#include <BLE2902.h>

// Nordic UART Service UUIDs — must match your Flutter app exactly
#define SERVICE_UUID        "6e400001-b5a3-f393-e0a9-e50e24dcca9e"
#define CHAR_UUID_RX        "6e400002-b5a3-f393-e0a9-e50e24dcca9e"  // App writes here
#define CHAR_UUID_TX        "6e400003-b5a3-f393-e0a9-e50e24dcca9e"  // ESP32 notifies here

BLEServer* pServer = nullptr;
BLECharacteristic* pTxCharacteristic = nullptr;
bool deviceConnected = false;
String receivedMessage = "";

// ── Connection callbacks ──────────────────────────────────────────
class ServerCallbacks : public BLEServerCallbacks {
  void onConnect(BLEServer* pServer) {
    deviceConnected = true;
    Serial.println("✅ Device connected!");
  }
  void onDisconnect(BLEServer* pServer) {
    deviceConnected = false;
    Serial.println("❌ Device disconnected. Restarting advertising...");
    delay(500);
    pServer->startAdvertising();
  }
};

// ── Write callbacks (App → ESP32) ────────────────────────────────
class RxCallbacks : public BLECharacteristicCallbacks {
  void onWrite(BLECharacteristic* pCharacteristic) {
    String rxValue = pCharacteristic->getValue().c_str();
    rxValue.trim();  // Remove newline/whitespace

    if (rxValue.length() > 0) {
      Serial.print("📩 Received from app: ");
      Serial.println(rxValue);

      // Build a reply
      String reply = "ESP32 got: " + rxValue;

      // Send reply back to app via TX characteristic
      if (deviceConnected) {
        pTxCharacteristic->setValue(reply.c_str());
        pTxCharacteristic->notify();
        Serial.print("📤 Sent reply: ");
        Serial.println(reply);
      }
    }
  }
};

void setup() {
  Serial.begin(115200);
  Serial.println("🚀 Starting BLE NUS Server...");

  // Init BLE with a name your Flutter app can detect
  // Must contain "esp32", "esp", "arduino", or "medicare" (see isESP32 in your model)
  BLEDevice::init("ESP32-MediCare");

  pServer = BLEDevice::createServer();
  pServer->setCallbacks(new ServerCallbacks());

  // Create NUS service
  BLEService* pService = pServer->createService(SERVICE_UUID);

  // TX characteristic (ESP32 → App, notify)
  pTxCharacteristic = pService->createCharacteristic(
    CHAR_UUID_TX,
    BLECharacteristic::PROPERTY_NOTIFY
  );
  pTxCharacteristic->addDescriptor(new BLE2902());

  // RX characteristic (App → ESP32, write)
  BLECharacteristic* pRxCharacteristic = pService->createCharacteristic(
    CHAR_UUID_RX,
    BLECharacteristic::PROPERTY_WRITE | BLECharacteristic::PROPERTY_WRITE_NR
  );
  pRxCharacteristic->setCallbacks(new RxCallbacks());

  pService->start();

  // Start advertising
  BLEAdvertising* pAdvertising = BLEDevice::getAdvertising();
  pAdvertising->addServiceUUID(SERVICE_UUID);
  pAdvertising->setScanResponse(true);
  pAdvertising->setMinPreferred(0x06);
  BLEDevice::startAdvertising();

  Serial.println("✅ BLE NUS ready. Waiting for connection...");
}

void loop() {
  // Nothing needed — all handled via callbacks
  delay(100);
}
