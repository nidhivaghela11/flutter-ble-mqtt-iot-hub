import 'package:hive_flutter/hive_flutter.dart';

import '../models/sensor_reading.dart';

/// Sync status saved with each cached reading.
enum SyncStatus {
  pendingCloudSync('Pending Cloud Sync'),
  synced('Synced');

  const SyncStatus(this.label);
  final String label;
}

/// A reading stored on the phone, waiting to be sent to the cloud.
class CachedReading {
  const CachedReading({
    required this.deviceId,
    required this.reading,
    this.syncStatus = SyncStatus.pendingCloudSync,
  });

  final String deviceId;
  final SensorReading reading;
  final SyncStatus syncStatus;

  // Stored as a plain Map, so no Hive type adapters or code generation needed.
  Map<String, dynamic> toMap() => {
        'deviceId': deviceId,
        'temperature': reading.temperature,
        'battery': reading.battery,
        'isAlert': reading.isAlert,
        'timestamp': reading.timestamp.millisecondsSinceEpoch,
        'syncStatus': syncStatus.name,
      };

  factory CachedReading.fromMap(Map<dynamic, dynamic> map) => CachedReading(
        deviceId: map['deviceId'] as String,
        reading: SensorReading(
          temperature: (map['temperature'] as num).toDouble(),
          battery: map['battery'] as int,
          isAlert: map['isAlert'] as bool,
          timestamp:
              DateTime.fromMillisecondsSinceEpoch(map['timestamp'] as int),
        ),
        syncStatus: SyncStatus.values.byName(map['syncStatus'] as String),
      );
}

/// Offline storage for telemetry, backed by a Hive box.
class TelemetryCache {
  TelemetryCache([Box<Map>? box]) : _box = box ?? Hive.box<Map>(boxName);

  static const String boxName = 'telemetry_cache';

  final Box<Map> _box;

  /// Call once in `main()` before `runApp`.
  static Future<void> init() async {
    await Hive.initFlutter();
    await Hive.openBox<Map>(boxName);
  }

  /// Saves readings marked as "Pending Cloud Sync".
  Future<void> savePending(String deviceId, Iterable<SensorReading> readings) =>
      _box.addAll(readings.map(
        (r) => CachedReading(deviceId: deviceId, reading: r).toMap(),
      ));

  /// Pending readings with their Hive keys, oldest first.
  /// The MQTT feature uses the keys to mark them synced after upload.
  Map<dynamic, CachedReading> pendingReadings() => {
        for (final key in _box.keys)
          if (_box.get(key) case final Map map
              when map['syncStatus'] == SyncStatus.pendingCloudSync.name)
            key: CachedReading.fromMap(map),
      };

  int get pendingCount => pendingReadings().length;

  /// Emits the new pending count whenever the box changes (save or sync).
  Stream<int> watchPendingCount() => _box.watch().map((_) => pendingCount);

  /// Removes readings that have been uploaded.
  Future<void> removeSynced(Iterable<dynamic> keys) => _box.deleteAll(keys);
}
