import 'dart:async';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/ble/ble_config.dart';
import '../../../core/models/sensor_reading.dart';
import '../../../core/storage/telemetry_cache.dart';
import '../../../core/utils/byte_parser.dart';
import '../state/device_control_state.dart';

/// Connects to one BLE device, streams its sensor data and controls its LED.
///
/// Characteristics come from the sensor service ([kSensorServiceUuid]) when
/// the device has it; otherwise they are found automatically: the first one that supports
/// notify/indicate, write and read, skipping the standard Generic Access
/// (0x1800) and Generic Attribute (0x1801) services.
///
/// Every reading is kept in an "unsynced" buffer. When the connection drops
/// (or the screen closes), the buffer is saved to Hive as
/// "Pending Cloud Sync", so the MQTT feature can upload it later.
class DeviceControlCubit extends Cubit<DeviceControlState> {
  DeviceControlCubit({required this.device, TelemetryCache? cache})
      : _cache = cache ?? TelemetryCache(),
        super(const DeviceControlState());

  final BluetoothDevice device;
  final TelemetryCache _cache;

  static final Set<Guid> _systemServices = {Guid('1800'), Guid('1801')};

  BluetoothCharacteristic? _notifyChar;
  BluetoothCharacteristic? _writeChar;
  BluetoothCharacteristic? _readChar;

  StreamSubscription<BluetoothConnectionState>? _connectionSub;
  StreamSubscription<List<int>>? _notifySub;
  StreamSubscription<int>? _pendingCountSub;
  bool _isConnecting = false;

  /// Readings not yet saved to Hive or sent to the cloud.
  final List<SensorReading> _unsynced = [];

  String get _deviceId => device.remoteId.str;

  /// Call once after creating the cubit.
  Future<void> start() async {
    _safeEmit(state.copyWith(pendingSyncCount: _cache.pendingCount));
    // Keeps the count right when the MQTT sync empties the queue.
    _pendingCountSub = _cache.watchPendingCount().listen(
      (count) => _safeEmit(state.copyWith(pendingSyncCount: count)),
    );
    _connectionSub = device.connectionState.listen(_onConnectionState);

    if (device.isConnected) {
      await _setupGatt();
    } else {
      await connect();
    }
  }

  /// Connects (or reconnects) and sets up the characteristics.
  Future<void> connect() async {
    if (_isConnecting) return; // ignore double taps on "Reconnect"
    _isConnecting = true;
    _safeEmit(state.copyWith(status: ConnectionStatus.connecting));
    _log(LogDirection.info, 'Connecting to $_deviceId...');

    try {
      await device.connect(
        license: kFlutterBluePlusLicense,
        timeout: kBleConnectTimeout,
      );
      await _setupGatt();
    } catch (e) {
      _log(LogDirection.error, 'Connection failed: $e');
      _safeEmit(state.copyWith(
        status: ConnectionStatus.disconnected,
        errorMessage: 'Could not connect to the device.',
      ));
    } finally {
      _isConnecting = false;
    }
  }

  Future<void> _setupGatt() async {
    _safeEmit(state.copyWith(status: ConnectionStatus.discovering));

    try {
      final services = await device.discoverServices();

      // Use the sensor service if the device has it. Otherwise fall back to
      // any non-system service (e.g. firmware with a custom service UUID).
      final sensorService =
          services.where((s) => s.uuid == kSensorServiceUuid).firstOrNull;
      final characteristics = sensorService?.characteristics ??
          services
              .where((s) => !_systemServices.contains(s.uuid))
              .expand((s) => s.characteristics)
              .toList();

      _log(
        LogDirection.info,
        'Services: ${services.map((s) => s.uuid.str).join(', ')}. '
        '${sensorService != null ? 'Using sensor service ${kSensorServiceUuid.str}.' : 'Sensor service not found, auto-detecting.'}',
      );

      _notifyChar = characteristics
          .where((c) => c.properties.notify || c.properties.indicate)
          .firstOrNull;
      _writeChar = characteristics
          .where((c) => c.properties.write || c.properties.writeWithoutResponse)
          .firstOrNull;
      _readChar = characteristics.where((c) => c.properties.read).firstOrNull;

      _log(
        LogDirection.info,
        'Notify:${_notifyChar?.uuid.str ?? '-'}, '
        'Write: ${_writeChar?.uuid.str ?? '-'}, '
        'Read: ${_readChar?.uuid.str ?? '-'}',
      );

      final notifyChar = _notifyChar;
      if (notifyChar != null) {
        await _notifySub?.cancel();
        _notifySub = notifyChar.onValueReceived.listen(_onBytesReceived);
        await notifyChar.setNotifyValue(true);
      }

      _safeEmit(state.copyWith(
        status: ConnectionStatus.connected,
        canControlLed: _writeChar != null,
        hasSensorStream: notifyChar != null,
      ));

      // One initial read. If it is the notify characteristic, the value
      // arrives through onValueReceived, so don't handle it twice.
      final readChar = _readChar;
      if (readChar != null) {
        final value = await readChar.read();
        if (readChar != notifyChar) _onBytesReceived(value);
      }
    } catch (e) {
      _log(LogDirection.error, 'Setup failed: $e');
      if (device.isConnected) {
        _safeEmit(state.copyWith(
          status: ConnectionStatus.connected,
          errorMessage: 'Connected, but setting up the device failed.',
        ));
      }
    }
  }

  void _onBytesReceived(List<int> bytes) {
    _log(LogDirection.rx, SensorByteParser.toHex(bytes));

    final SensorReading reading;
    try {
      reading = SensorByteParser.decodeSensorReading(bytes);
    } on FormatException catch (e) {
      _log(LogDirection.error, 'Ignored: ${e.message}');
      return;
    }

    // A late notification after the link dropped goes straight to Hive.
    if (state.status == ConnectionStatus.disconnected) {
      unawaited(_savePending([reading]));
    } else {
      _unsynced.add(reading);
    }

    final readings = [...state.readings, reading];
    _safeEmit(state.copyWith(
      readings: readings.length > DeviceControlState.maxReadings
          ? readings.sublist(readings.length - DeviceControlState.maxReadings)
          : readings,
    ));
  }

  Future<void> toggleDeviceLed(bool turnOn) async {
    final writeChar = _writeChar;
    if (writeChar == null || !state.isConnected || state.isLedBusy) return;

    final previous = state.isLedOn;
    final command = SensorByteParser.encodeLedCommand(turnOn);

    // Update the switch right away; roll back if the write fails.
    _safeEmit(state.copyWith(isLedOn: turnOn, isLedBusy: true));
    _log(LogDirection.tx, SensorByteParser.toHex(command));

    try {
      await writeChar.write(
        command,
        // Use "write with response" when the device supports it.
        withoutResponse: !writeChar.properties.write,
      );
      _safeEmit(state.copyWith(isLedBusy: false));
    } catch (e) {
      _log(LogDirection.error, 'Write failed: $e');
      _safeEmit(state.copyWith(
        isLedOn: previous,
        isLedBusy: false,
        errorMessage: 'Could not switch the LED.',
      ));
    }
  }

  void clearLogs() => _safeEmit(state.copyWith(logs: const []));

  /// Moves live readings (not yet in Hive) into the offline queue, so a
  /// cloud sync while connected uploads them too.
  Future<void> saveUnsyncedToCache() => _flushUnsynced();

  void _onConnectionState(BluetoothConnectionState connectionState) {
    if (connectionState != BluetoothConnectionState.disconnected) return;

    // The stream first reports "disconnected" before we connect; ignore that.
    if (state.status == ConnectionStatus.connecting ||
        state.status == ConnectionStatus.disconnected) {
      return;
    }
    unawaited(_handleDisconnect());
  }

  Future<void> _handleDisconnect() async {
    await _notifySub?.cancel();
    _notifySub = null;
    _notifyChar = _writeChar = _readChar = null;

    _log(LogDirection.info, 'Connection lost.');
    _safeEmit(state.copyWith(
      status: ConnectionStatus.disconnected,
      isLedBusy: false,
      canControlLed: false,
      hasSensorStream: false,
    ));

    await _flushUnsynced();
  }

  /// Moves the unsynced buffer into Hive as "Pending Cloud Sync".
  Future<void> _flushUnsynced() async {
    if (_unsynced.isEmpty) return;
    final batch = List<SensorReading>.of(_unsynced);
    _unsynced.clear();
    await _savePending(batch);
  }

  Future<void> _savePending(List<SensorReading> readings) async {
    try {
      await _cache.savePending(_deviceId, readings);
      _log(
        LogDirection.info,
        'Saved ${readings.length} reading(s) to Hive: '
        '${SyncStatus.pendingCloudSync.label}',
      );
      _safeEmit(state.copyWith(pendingSyncCount: _cache.pendingCount));
    } catch (e) {
      _unsynced.insertAll(0, readings); // keep them for the next try
      _log(LogDirection.error, 'Hive save failed: $e');
    }
  }

  void _log(LogDirection direction, String message) {
    final entry = ByteLogEntry(direction, message, DateTime.now());
    final logs = [entry, ...state.logs];
    _safeEmit(state.copyWith(
      logs: logs.length > DeviceControlState.maxLogs
          ? logs.sublist(0, DeviceControlState.maxLogs)
          : logs,
    ));
  }

  void _safeEmit(DeviceControlState newState) {
    if (!isClosed) emit(newState);
  }

  @override
  Future<void> close() async {
    await _connectionSub?.cancel();
    await _notifySub?.cancel();
    await _pendingCountSub?.cancel();
    await _flushUnsynced(); // leaving the screen also ends the session
    try {
      await device.disconnect();
    } catch (_) {
      // Already disconnected.
    }
    return super.close();
  }
}
