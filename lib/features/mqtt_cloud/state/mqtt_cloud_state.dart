import 'package:equatable/equatable.dart';

enum MqttStatus {
  disconnected('Offline'),
  connecting('Connecting...'),
  connected('Online');

  const MqttStatus(this.label);
  final String label;
}

/// A message received on the status topic.
class MqttStatusMessage extends Equatable {
  const MqttStatusMessage(this.payload, this.receivedAt);

  final String payload;
  final DateTime receivedAt;

  @override
  List<Object?> get props => [payload, receivedAt];
}

class MqttState extends Equatable {
  const MqttState({
    required this.clientId,
    this.status = MqttStatus.disconnected,
    this.statusMessages = const [],
    this.isSyncing = false,
    this.notice,
    this.noticeIsError = false,
    this.noticeId = 0,
  });

  static const int maxStatusMessages = 10;

  final String clientId;
  final MqttStatus status;

  /// Newest first.
  final List<MqttStatusMessage> statusMessages;

  final bool isSyncing;

  /// One-off message for a SnackBar. [noticeId] changes every time, so the
  /// same text shown twice in a row still triggers the listener.
  final String? notice;
  final bool noticeIsError;
  final int noticeId;

  bool get isConnected => status == MqttStatus.connected;

  MqttState copyWith({
    MqttStatus? status,
    List<MqttStatusMessage>? statusMessages,
    bool? isSyncing,
  }) =>
      MqttState(
        clientId: clientId,
        status: status ?? this.status,
        statusMessages: statusMessages ?? this.statusMessages,
        isSyncing: isSyncing ?? this.isSyncing,
        notice: notice,
        noticeIsError: noticeIsError,
        noticeId: noticeId,
      );

  MqttState withNotice(String message, {bool isError = false}) => MqttState(
        clientId: clientId,
        status: status,
        statusMessages: statusMessages,
        isSyncing: isSyncing,
        notice: message,
        noticeIsError: isError,
        noticeId: noticeId + 1,
      );

  @override
  List<Object?> get props => [
        clientId,
        status,
        statusMessages,
        isSyncing,
        notice,
        noticeIsError,
        noticeId,
      ];
}
