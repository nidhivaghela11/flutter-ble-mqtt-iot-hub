/// MQTT broker and topic settings.
///
/// broker.hivemq.com is a free PUBLIC test broker: no login, no encryption,
/// and anyone who knows a topic name can read or write it. Fine for a demo;
/// use a private broker with TLS (port 8883) and credentials for real data.
abstract final class MqttConfig {
  static const String host = 'broker.hivemq.com';
  static const int port = 1883;

  /// The device/cloud reports its status here; the app listens.
  static const String statusTopic = 'nidhi/iot/device01/status';

  /// The app publishes JSON here: commands and offline telemetry syncs.
  static const String commandTopic = 'nidhi/iot/device01/command';

  /// Readings per published message during a sync.
  static const int syncBatchSize = 50;

  /// How long to wait for the broker to confirm a publish (QoS 1 PUBACK).
  static const Duration publishAckTimeout = Duration(seconds: 10);
}
