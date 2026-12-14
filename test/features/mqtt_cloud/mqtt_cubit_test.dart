import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:smart_iot_hub/core/storage/telemetry_cache.dart';
import 'package:smart_iot_hub/features/mqtt_cloud/cubit/mqtt_cloud_cubit.dart';
import 'package:smart_iot_hub/features/mqtt_cloud/state/mqtt_cloud_state.dart';

void main() {
  test('client IDs are random and fit the 23-char MQTT 3.1.1 limit', () {
    final ids = {for (var i = 0; i < 50; i++) MqttCubit.generateClientId()};
    expect(ids.length, 50);
    for (final id in ids) {
      expect(id, matches(RegExp(r'^iothub_[0-9a-f]{16}$')));
      expect(id.length, lessThanOrEqualTo(23));
    }
  });

  group('syncPendingReadings', () {
    late Directory dir;
    late Box<Map> box;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('hive_mqtt_test');
      Hive.init(dir.path);
      box = await Hive.openBox<Map>('mqtt_${DateTime.now().microsecondsSinceEpoch}');
    });

    tearDown(() async {
      await box.deleteFromDisk();
      await dir.delete(recursive: true);
    });

    test('empty queue: shows a notice and never touches the network', () async {
      final cubit = MqttCubit(cache: TelemetryCache(box));

      await cubit.syncPendingReadings();

      expect(cubit.state.status, MqttStatus.disconnected);
      expect(cubit.state.isSyncing, isFalse);
      expect(cubit.state.notice, contains('Nothing to sync'));
      expect(cubit.state.noticeIsError, isFalse);
      await cubit.close();
    });
  });
}
