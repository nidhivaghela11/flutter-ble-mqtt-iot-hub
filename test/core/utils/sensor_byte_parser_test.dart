import 'package:flutter_test/flutter_test.dart';
import 'package:smart_iot_hub/core/utils/byte_parser.dart';

void main() {
  group('SensorByteParser.decodeSensorReading', () {
    test('decodes temperature, battery and alert flag', () {
      // The nRF Connect test value: 0x0168 = 360 -> 36.0 °C, 0x50 = 80 %
      final r = SensorByteParser.decodeSensorReading([0x01, 0x68, 0x01, 0x50]);
      expect(r.temperature, closeTo(36.0, 0.0001));
      expect(r.battery, 80);
      expect(r.isAlert, isTrue);
    });

    test('alert is off when bit 0 is clear, other bits ignored', () {
      final r = SensorByteParser.decodeSensorReading([0xFE, 0x00, 0x00, 0x64]);
      expect(r.isAlert, isFalse);
      expect(r.temperature, 0);
      expect(r.battery, 100);
    });

    test('decodes negative temperatures (signed int16)', () {
      // 0xFF06 = -250 -> -25.0 °C
      final r = SensorByteParser.decodeSensorReading([0x00, 0x06, 0xFF, 0x10]);
      expect(r.temperature, closeTo(-25.0, 0.0001));
    });

    test('throws on short payload', () {
      expect(
        () => SensorByteParser.decodeSensorReading([0x01, 0x02, 0x03]),
        throwsFormatException,
      );
    });

    test('throws on long payload (e.g. a vendor data blob)', () {
      expect(
        () => SensorByteParser.decodeSensorReading(
          [0x64, 0x01, 0x00, 0x01, 0x4F, 0x41],
        ),
        throwsFormatException,
      );
    });
  });

  group('SensorByteParser.encodeLedCommand', () {
    test('on -> [0x01, 0x01]', () {
      expect(SensorByteParser.encodeLedCommand(true), [0x01, 0x01]);
    });

    test('off -> [0x01, 0x00]', () {
      expect(SensorByteParser.encodeLedCommand(false), [0x01, 0x00]);
    });
  });

  test('toHex formats bytes like the log viewer', () {
    expect(
      SensorByteParser.toHex([0x01, 0x6A, 0x01, 0x55]),
      '[0x01, 0x6A, 0x01, 0x55]',
    );
  });
}
