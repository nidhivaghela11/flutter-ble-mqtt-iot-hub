import 'package:equatable/equatable.dart';

/// One decoded reading from a BLE sensor.
class SensorReading extends Equatable {
  const SensorReading({
    required this.temperature,
    required this.battery,
    required this.isAlert,
    required this.timestamp,
  });

  /// Temperature in °C.
  final double temperature;

  /// Battery level as sent by the device (normally 0–100 %).
  final int battery;

  /// `true` when the device sets its alert bit.
  final bool isAlert;

  /// When the phone received the reading (the payload has no clock).
  final DateTime timestamp;

  @override
  List<Object?> get props => [temperature, battery, isAlert, timestamp];

  @override
  String toString() =>
      'SensorReading(${temperature.toStringAsFixed(1)} °C, $battery %, alert: $isAlert)';
}
