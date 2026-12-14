import 'package:equatable/equatable.dart';

import '../../../core/models/sensor_reading.dart';

enum ConnectionStatus {
  connecting('Connecting...'),
  discovering('Discovering...'),
  connected('Connected'),
  disconnected('Disconnected');

  const ConnectionStatus(this.label);
  final String label;
}

enum LogDirection { tx, rx, info, error }

/// One line in the raw byte log.
class ByteLogEntry extends Equatable {
  const ByteLogEntry(this.direction, this.message, this.time);

  final LogDirection direction;

  /// For TX/RX this is the hex dump, e.g. `[0x01, 0x6A, 0x01, 0x55]`.
  final String message;
  final DateTime time;

  @override
  List<Object?> get props => [direction, message, time];
}

class DeviceControlState extends Equatable {
  const DeviceControlState({
    this.status = ConnectionStatus.connecting,
    this.readings = const [],
    this.logs = const [],
    this.isLedOn = false,
    this.isLedBusy = false,
    this.canControlLed = false,
    this.hasSensorStream = false,
    this.pendingSyncCount = 0,
    this.errorMessage,
  });

  static const int maxReadings = 20;
  static const int maxLogs = 100;

  final ConnectionStatus status;

  /// The last [maxReadings] readings, oldest first (for the chart).
  final List<SensorReading> readings;

  /// Newest first.
  final List<ByteLogEntry> logs;

  final bool isLedOn;

  /// `true` while an LED write is in flight.
  final bool isLedBusy;

  /// A writable characteristic was found.
  final bool canControlLed;

  /// A notify/indicate characteristic was found and subscribed.
  final bool hasSensorStream;

  /// Readings saved in Hive, waiting for cloud sync.
  final int pendingSyncCount;

  /// One-off error to show in a SnackBar. Cleared on the next update.
  final String? errorMessage;

  bool get isConnected => status == ConnectionStatus.connected;
  SensorReading? get latest => readings.isEmpty ? null : readings.last;

  DeviceControlState copyWith({
    ConnectionStatus? status,
    List<SensorReading>? readings,
    List<ByteLogEntry>? logs,
    bool? isLedOn,
    bool? isLedBusy,
    bool? canControlLed,
    bool? hasSensorStream,
    int? pendingSyncCount,
    String? errorMessage,
  }) =>
      DeviceControlState(
        status: status ?? this.status,
        readings: readings ?? this.readings,
        logs: logs ?? this.logs,
        isLedOn: isLedOn ?? this.isLedOn,
        isLedBusy: isLedBusy ?? this.isLedBusy,
        canControlLed: canControlLed ?? this.canControlLed,
        hasSensorStream: hasSensorStream ?? this.hasSensorStream,
        pendingSyncCount: pendingSyncCount ?? this.pendingSyncCount,
        errorMessage: errorMessage,
      );

  @override
  List<Object?> get props => [
        status,
        readings,
        logs,
        isLedOn,
        isLedBusy,
        canControlLed,
        hasSensorStream,
        pendingSyncCount,
        errorMessage,
      ];
}
