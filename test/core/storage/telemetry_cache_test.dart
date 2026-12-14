import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:smart_iot_hub/core/models/sensor_reading.dart';
import 'package:smart_iot_hub/core/storage/telemetry_cache.dart';

void main() {
  late Directory dir;
  late Box<Map> box;
  late TelemetryCache cache;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('hive_test');
    Hive.init(dir.path);
    box = await Hive.openBox<Map>('test_${DateTime.now().microsecondsSinceEpoch}');
    cache = TelemetryCache(box);
  });

  tearDown(() async {
    await box.deleteFromDisk();
    await dir.delete(recursive: true);
  });

  SensorReading reading(double t) => SensorReading(
        temperature: t,
        battery: 80,
        isAlert: t > 30,
        timestamp: DateTime.fromMillisecondsSinceEpoch(1700000000000),
      );

  test('saves readings as Pending Cloud Sync and reads them back', () async {
    await cache.savePending('AA:BB', [reading(21.5), reading(31.0)]);

    final pending = cache.pendingReadings().values.toList();
    expect(cache.pendingCount, 2);
    expect(pending.every((r) => r.syncStatus == SyncStatus.pendingCloudSync),
        isTrue);
    expect(pending.first.deviceId, 'AA:BB');
    expect(pending.first.reading, reading(21.5));
    expect(pending.last.reading.isAlert, isTrue);
  });

  test('removeSynced deletes uploaded readings', () async {
    await cache.savePending('AA:BB', [reading(20), reading(22)]);
    final firstKey = cache.pendingReadings().keys.first;

    await cache.removeSynced([firstKey]);

    expect(cache.pendingCount, 1);
    expect(cache.pendingReadings().values.single.reading.temperature, 22);
  });

  test('watchPendingCount reports saves and removals', () async {
    final counts = <int>[];
    final sub = cache.watchPendingCount().listen(counts.add);

    await cache.savePending('AA:BB', [reading(20)]);
    await cache.removeSynced(cache.pendingReadings().keys);
    await Future<void>.delayed(Duration.zero);

    expect(counts, [1, 0]);
    await sub.cancel();
  });
}
