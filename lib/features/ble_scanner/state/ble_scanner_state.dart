import 'package:equatable/equatable.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

sealed class BleScannerState extends Equatable {
  const BleScannerState();

  @override
  List<Object?> get props => [];
}

/// Nothing has happened yet.
final class ScannerInitial extends BleScannerState {
  const ScannerInitial();
}

/// A scan is running, or has finished, with the devices found so far.
///
/// [isScanning] becomes `false` when the 10-second scan ends or is stopped;
/// the list stays on screen so the user can still tap Connect.
final class ScannerScanning extends BleScannerState {
  const ScannerScanning({required this.devices, this.isScanning = true});

  /// Unique, named devices, strongest signal first.
  final List<ScanResult> devices;
  final bool isScanning;

  ScannerScanning copyWith({List<ScanResult>? devices, bool? isScanning}) =>
      ScannerScanning(
        devices: devices ?? this.devices,
        isScanning: isScanning ?? this.isScanning,
      );

  @override
  List<Object?> get props => [devices, isScanning];
}

/// Something went wrong (no permission, Bluetooth off, scan failed...).
final class ScannerError extends BleScannerState {
  const ScannerError(this.message, {this.canOpenSettings = false});

  final String message;

  /// `true` when the user blocked a permission, so the UI should offer
  /// a button to open the system settings.
  final bool canOpenSettings;

  @override
  List<Object?> get props => [message, canOpenSettings];
}

extension ScanResultName on ScanResult {
  /// Name from the advertisement, falling back to the OS-cached name.
  String get deviceName => advertisementData.advName.isNotEmpty
      ? advertisementData.advName
      : device.platformName;
}
