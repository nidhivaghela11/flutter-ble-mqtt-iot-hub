import 'dart:typed_data';

import '../models/sensor_reading.dart';

/// Converts between raw BLE bytes and app data.
///
/// Sensor payload (4 bytes, little-endian):
///
/// | Byte | Field     | Meaning                                       |
/// |------|-----------|-----------------------------------------------|
/// | 0    | flags     | bit 0 = alert                                 |
/// | 1    | temp_low  | int16 temperature, low byte                   |
/// | 2    | temp_high | int16 temperature, high byte (0.1 °C steps)   |
/// | 3    | battery   | uint8, percent                                |
///
/// Example: `[0x01, 0x68, 0x01, 0x50]` → 36.0 °C, 80 %, alert on.
abstract final class SensorByteParser {
  static const int payloadLength = 4;

  /// Bit in the flags byte that means "alert".
  static const int alertFlagMask = 0x01;

  /// The raw temperature is in tenths of a degree (360 → 36.0 °C).
  /// Change this if your firmware uses another unit.
  static const int temperatureDivisor = 10;

  /// First byte of the LED command: tells the device which command this is.
  static const int ledCommandId = 0x01;

  /// Decodes a 4-byte sensor payload.
  ///
  /// Throws [FormatException] unless the payload is exactly 4 bytes, so
  /// unrelated data (e.g. a long vendor blob) never becomes a fake reading.
  static SensorReading decodeSensorReading(
    List<int> payload, {
    DateTime? receivedAt,
  }) {
    if (payload.length != payloadLength) {
      throw FormatException(
        'Sensor payload must be $payloadLength bytes, got ${payload.length}.',
        payload,
      );
    }

    final data = ByteData.sublistView(Uint8List.fromList(payload));

    final flags = data.getUint8(0);
    final rawTemperature = data.getInt16(1, Endian.little); // signed: < 0 °C works
    final battery = data.getUint8(3);

    return SensorReading(
      temperature: rawTemperature / temperatureDivisor, // divide, not * 0.1: exact result
      battery: battery,
      isAlert: (flags & alertFlagMask) != 0,
      timestamp: receivedAt ?? DateTime.now(),
    );
  }

  /// Formats bytes for logs: `[0x01, 0x6A, 0x01, 0x55]`.
  static String toHex(List<int> bytes) => '[${bytes.map((b) {
        final hex = (b & 0xFF).toRadixString(16).toUpperCase().padLeft(2, '0');
        return '0x$hex';
      }).join(', ')}]';

  /// Encodes the LED command: on → `[0x01, 0x01]`, off → `[0x01, 0x00]`.
  static List<int> encodeLedCommand(bool isOn) =>
      Uint8List.fromList([ledCommandId, isOn ? 0x01 : 0x00]);
}
