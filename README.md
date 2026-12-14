# Smart IoT Hub: BLE & MQTT Control Hub

A Flutter app that talks to an IoT sensor over **Bluetooth Low Energy**, decodes its raw bytes, charts the readings live, controls an LED on the device, and syncs data to the cloud over **MQTT**, even when it was offline at the time.

<p align="center">
  <img src="docs/demo/iot_demo.gif" alt="Demo: scanning, connecting, live temperature chart and LED control" width="320">
</p>

<p align="center"><sub>Real hardware test (2× speed): Android phone running the app ↔ second phone acting as an "ESP32" sensor via nRF Connect.
Full clip: <a href="docs/demo/iot_demo_highlights.mp4">MP4</a></sub></p>

## Features

- **BLE scanner:** 10-second scan, unnamed devices hidden, duplicates removed, strongest signal first, RSSI shown as signal bars.
- **Device control:**
  - Connects to the device and finds its GATT services.
  - Picks the sensor service (`0x1809`) and its notify and write characteristics.
  - Falls back to auto-detection for custom firmware.
- **Byte-level protocol:** decodes 4-byte little-endian sensor packets with `ByteData`, and encodes LED commands.
- **Live chart:** rolling window of the last 20 temperatures (`fl_chart`), with alert readings marked in red.
- **Raw byte log:** every transmitted and received packet in hex, e.g. `RX: [0x01, 0x68, 0x01, 0x50]`.
- **Offline-first:** if the BLE link drops, readings are saved locally in **Hive** as *Pending Cloud Sync*.
- **Cloud sync over MQTT:**
  - One tap uploads the offline queue in batches with QoS 1.
  - Each batch is deleted locally **only after the broker acknowledges it**, so nothing is lost if the network drops mid-sync.
- **Modern Android permissions:**
  - Android 12+ uses `BLUETOOTH_SCAN` (`neverForLocation`) and `BLUETOOTH_CONNECT`, with no location prompt.
  - Location is requested only on Android 11 and below.

## Architecture

Feature-first **Clean Architecture** with **flutter_bloc (Cubit)**:

```
lib/
├── core/
│   ├── ble/ble_config.dart                 # sensor service UUID, timeouts
│   ├── models/sensor_reading.dart
│   ├── permissions/ble_permission_manager.dart
│   ├── storage/telemetry_cache.dart        # Hive offline queue
│   └── utils/byte_parser.dart              # SensorByteParser (decode / encode)
└── features/
    ├── ble_scanner/     cubit/ state/ ui/  # scan, filter, list
    ├── device_control/  cubit/ state/ ui/  # GATT, notify stream, LED, chart, log
    └── mqtt_cloud/      cubit/ state/ ui/  # broker connection, status topic, sync
```

```
 BLE sensor ──notify──▶ DeviceControlCubit ──▶ SensorByteParser ──▶ chart + log
     ▲                        │      │
     └──── LED command ◀──────┘      └─ link drops ─▶ Hive (Pending Cloud Sync)
                                                          │
                                     MqttCubit ◀─ "Sync now" ┘ ──QoS 1──▶ MQTT broker
```

## BLE protocol

**Sensor → app** (notify, 4 bytes, little-endian):

| Byte | Field | Meaning |
|---|---|---|
| 0 | flags | bit 0 = alert |
| 1–2 | temperature | signed int16, tenths of a °C (`0x0168` = 360 → **36.0 °C**) |
| 3 | battery | percent (`0x50` = **80 %**) |

Packets that aren't exactly 4 bytes are logged and ignored.

**App → sensor** (write): `[0x01, 0x01]` = LED on, `[0x01, 0x00]` = LED off.

## MQTT

| Setting | Value |
|---|---|
| Broker | `broker.hivemq.com:1883` (random client ID per run) |
| Subscribes | `nidhi/iot/device01/status` |
| Publishes | `nidhi/iot/device01/command` (JSON) |

> ⚠️ `broker.hivemq.com` is a **public** test broker: anyone can read these topics. Use a private broker with TLS and credentials for real data.

## Tech stack

Flutter · Dart · flutter_bloc · equatable · flutter_blue_plus · mqtt_client · hive_flutter · fl_chart · permission_handler · device_info_plus

## Run it

```bash
flutter pub get
flutter run        # on a physical Android/iOS device; emulators have no Bluetooth
flutter test       # byte parser, Hive cache and MQTT cubit tests
```

### Test without hardware (two-phone method)

1. On a second phone, install **nRF Connect for Mobile**.
2. **Configure GATT server:**
   - Add service `0x1809`.
   - Add a **Notify** characteristic. nRF Connect adds its `0x2902` descriptor automatically.
   - Add a **Write** characteristic, with Write permission.
3. **Advertiser:** make it connectable and include the device name, then turn it on. Rename the phone's Bluetooth name to `ESP32_Temp_Sensor`.
4. In the app: **Scan → Connect**.
5. From nRF Connect, send `01-68-01-50`. The app shows **36.0 °C, 80 %, alert ON**.
6. Toggle the LED switch. nRF Connect receives `01-01`.

> Tip: if the app reports "Sensor service not found", restart nRF Connect after granting it the *Nearby devices* permission, then turn the advertiser on again.

## License note

[flutter_blue_plus](https://pub.dev/packages/flutter_blue_plus) 2.x is free for personal, nonprofit and educational use, and this project uses `License.nonprofit`. Commercial use requires a paid license; see `lib/core/ble/ble_config.dart`.
