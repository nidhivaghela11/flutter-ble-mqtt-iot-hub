import 'dart:async';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/permissions/ble_permission_manager.dart';
import '../state/ble_scanner_state.dart';

class BleScannerCubit extends Cubit<BleScannerState> {
  BleScannerCubit({
    BlePermissionManager permissionManager = const BlePermissionManager(),
  })  : _permissions = permissionManager,
        super(const ScannerInitial());

  static const Duration scanDuration = Duration(seconds: 10);

  final BlePermissionManager _permissions;

  /// Keyed by device ID, so each device appears only once.
  /// A newer result for the same device replaces the old one (fresh RSSI).
  final Map<DeviceIdentifier, ScanResult> _devices = {};

  StreamSubscription<List<ScanResult>>? _resultsSub;
  StreamSubscription<bool>? _isScanningSub;

  Future<void> startScan() async {
    if (FlutterBluePlus.isScanningNow) return;

    if (!await FlutterBluePlus.isSupported) {
      _emitError('Bluetooth LE is not supported on this device.');
      return;
    }

    if (!await _permissions.requestPermissions()) {
      final blocked = await _permissions.isPermanentlyDenied();
      _emitError(
        blocked
            ? 'Bluetooth permission is blocked. Enable it in Settings.'
            : 'Bluetooth permission is needed to find nearby devices.',
        canOpenSettings: blocked,
      );
      return;
    }

    if (!await _isAdapterOn()) {
      _emitError('Bluetooth is off. Turn it on and try again.');
      return;
    }

    await _cancelSubscriptions();
    _devices.clear();
    _safeEmit(const ScannerScanning(devices: []));

    _resultsSub = FlutterBluePlus.onScanResults.listen(
      _onScanResults,
      onError: (Object e) => _emitError('Scan failed: $e'),
    );

    // FlutterBluePlus re-emits its current value on listen, so only treat
    // `false` as "scan finished" after we have seen it start.
    var hasStarted = false;
    _isScanningSub = FlutterBluePlus.isScanning.listen((scanning) {
      if (scanning) {
        hasStarted = true;
      } else if (hasStarted) {
        _markScanFinished();
      }
    });

    try {
      await FlutterBluePlus.startScan(timeout: scanDuration);
    } catch (e) {
      await _cancelSubscriptions();
      _emitError('Could not start scan: $e');
    }
  }

  Future<void> stopScan() async {
    try {
      await FlutterBluePlus.stopScan();
    } catch (_) {
      // Stopping an already-stopped scan is harmless.
    }
    _markScanFinished();
  }

  void _onScanResults(List<ScanResult> results) {
    for (final result in results) {
      if (result.deviceName.trim().isEmpty) continue; // skip unnamed devices
      _devices[result.device.remoteId] = result;
    }

    final sorted = _devices.values.toList()
      ..sort((a, b) => b.rssi.compareTo(a.rssi)); // strongest first

    final current = state;
    _safeEmit(ScannerScanning(
      devices: List.unmodifiable(sorted),
      isScanning: current is ScannerScanning ? current.isScanning : true,
    ));
  }

  void _markScanFinished() {
    final current = state;
    if (current is ScannerScanning && current.isScanning) {
      _safeEmit(current.copyWith(isScanning: false));
    }
  }

  /// Waits briefly for the real adapter state; it starts as `unknown`.
  Future<bool> _isAdapterOn() async {
    final adapterState = await FlutterBluePlus.adapterState
        .where((s) => s != BluetoothAdapterState.unknown)
        .first
        .timeout(
          const Duration(seconds: 3),
          onTimeout: () => BluetoothAdapterState.unknown,
        );
    return adapterState == BluetoothAdapterState.on;
  }

  void _emitError(String message, {bool canOpenSettings = false}) =>
      _safeEmit(ScannerError(message, canOpenSettings: canOpenSettings));

  void _safeEmit(BleScannerState newState) {
    if (!isClosed) emit(newState);
  }

  Future<void> openSettings() => _permissions.openSettings();

  Future<void> _cancelSubscriptions() async {
    await _resultsSub?.cancel();
    await _isScanningSub?.cancel();
    _resultsSub = null;
    _isScanningSub = null;
  }

  @override
  Future<void> close() async {
    await _cancelSubscriptions();
    if (FlutterBluePlus.isScanningNow) {
      await FlutterBluePlus.stopScan();
    }
    return super.close();
  }
}
