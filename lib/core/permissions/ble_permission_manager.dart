import 'dart:io' show Platform;

import 'package:device_info_plus/device_info_plus.dart';
import 'package:permission_handler/permission_handler.dart';

/// Requests and checks the runtime permissions needed for BLE.
///
/// Android 12+ (API 31+):
/// - `bluetoothScan` and `bluetoothConnect` only. The manifest flags
///   BLUETOOTH_SCAN with `neverForLocation`, so location is NOT needed.
///
/// Android 11 and below (API 30-):
/// - `locationWhenInUse`: Android requires it for BLE scanning.
/// - permission_handler reports `bluetoothScan`/`bluetoothConnect` as
///   granted here (they are covered by the manifest-only BLUETOOTH and
///   BLUETOOTH_ADMIN permissions).
///
/// iOS:
/// - BLE uses one `bluetooth` permission. iOS does not need location for BLE.
class BlePermissionManager {
  const BlePermissionManager();

  /// First Android version with BLUETOOTH_SCAN / BLUETOOTH_CONNECT.
  static const int _android12Sdk = 31;

  static int? _androidSdkCache;

  Future<int> _androidSdk() async =>
      _androidSdkCache ??= (await DeviceInfoPlugin().androidInfo).version.sdkInt;

  Future<List<Permission>> _requiredPermissions() async {
    if (Platform.isAndroid) {
      return await _androidSdk() >= _android12Sdk
          ? const [Permission.bluetoothScan, Permission.bluetoothConnect]
          : const [Permission.locationWhenInUse];
    }
    if (Platform.isIOS) {
      return const [Permission.bluetooth];
    }
    return const [];
  }

  /// Returns `true` if every required permission is already granted.
  /// Does not show any system dialog.
  Future<bool> hasPermissions() async {
    for (final permission in await _requiredPermissions()) {
      if (!await _isGranted(permission)) return false;
    }
    return true;
  }

  /// Requests any permission that is still missing.
  /// Returns `true` only if all of them end up granted.
  Future<bool> requestPermissions() async {
    final missing = <Permission>[];
    for (final permission in await _requiredPermissions()) {
      if (!await _isGranted(permission)) missing.add(permission);
    }
    if (missing.isEmpty) return true;

    final results = await missing.request();
    return results.values.every(_isGrantedStatus);
  }

  /// Returns `true` if the user blocked any required permission
  /// ("Don't ask again"). After that the app can't show the dialog again;
  /// call [openSettings] so the user can turn the permission on there.
  Future<bool> isPermanentlyDenied() async {
    for (final permission in await _requiredPermissions()) {
      if (await permission.status.isPermanentlyDenied) return true;
    }
    return false;
  }

  /// Opens this app's page in the system settings.
  Future<bool> openSettings() => openAppSettings();

  Future<bool> _isGranted(Permission permission) async =>
      _isGrantedStatus(await permission.status);

  // `limited` is iOS-only. It still lets the app use the feature.
  static bool _isGrantedStatus(PermissionStatus status) =>
      status.isGranted || status.isLimited;
}
