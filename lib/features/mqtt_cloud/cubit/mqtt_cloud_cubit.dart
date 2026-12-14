import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';

import '../../../core/storage/telemetry_cache.dart';
import '../mqtt_config.dart';
import '../state/mqtt_cloud_state.dart';

/// Connects to the MQTT broker, listens to the status topic, publishes JSON
/// to the command topic, and uploads readings cached offline in Hive.
class MqttCubit extends Cubit<MqttState> {
  MqttCubit({TelemetryCache? cache})
      : _cache = cache ?? TelemetryCache(),
        super(MqttState(clientId: generateClientId()));

  final TelemetryCache _cache;

  MqttServerClient? _client;
  StreamSubscription<List<MqttReceivedMessage<MqttMessage>>>? _updatesSub;
  StreamSubscription<MqttPublishMessage>? _publishedSub;

  /// QoS 1 publishes waiting for the broker's PUBACK, by message ID.
  final Map<int, Completer<void>> _pendingAcks = {};

  Future<bool>? _connecting;

  /// Random ID, e.g. `iothub_3f9a0c7e1b2d4a68` (23 chars, the MQTT 3.1.1
  /// limit some brokers still enforce). Random per app run, so two phones
  /// never kick each other off the broker.
  static String generateClientId() {
    final random = Random.secure();
    final hex = List.generate(
      8,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    return 'iothub_$hex';
  }

  /// Connects and subscribes. Returns `true` when online.
  /// Safe to call repeatedly; parallel calls share one attempt.
  Future<bool> connect() {
    if (state.isConnected) return Future.value(true);
    return _connecting ??= _connect().whenComplete(() => _connecting = null);
  }

  Future<bool> _connect() async {
    _safeEmit(state.copyWith(status: MqttStatus.connecting));

    final client = MqttServerClient.withPort(
      MqttConfig.host,
      state.clientId,
      MqttConfig.port,
    )
      ..keepAlivePeriod = 30
      ..connectTimeoutPeriod = 5000
      ..logging(on: false)
      ..onDisconnected = _onDisconnected
      ..connectionMessage = MqttConnectMessage()
          .withClientIdentifier(state.clientId)
          .startClean();

    try {
      await client.connect();
    } catch (_) {
      // No internet, DNS failure, broker down... all mean "offline".
      client.disconnect();
    }

    if (client.connectionStatus?.state != MqttConnectionState.connected) {
      _safeEmit(state.copyWith(status: MqttStatus.disconnected));
      return false;
    }

    _client = client;
    _updatesSub = client.updates?.listen(_onMessages);
    _publishedSub = client.published?.listen(_onPublishConfirmed);
    client.subscribe(MqttConfig.statusTopic, MqttQos.atLeastOnce);

    _safeEmit(state.copyWith(status: MqttStatus.connected));
    return true;
  }

  void disconnect() => _client?.disconnect(); // triggers _onDisconnected

  /// Publishes [payload] as JSON to the command topic with QoS 1 and waits
  /// for the broker to confirm it. Throws if offline or not confirmed.
  Future<void> publishCommand(Map<String, dynamic> payload) =>
      _publishJson(MqttConfig.commandTopic, payload);

  /// Uploads every reading waiting in Hive, in batches. Each batch is
  /// deleted from Hive only after the broker confirms it, so nothing is
  /// lost if the connection drops halfway.
  Future<void> syncPendingReadings() async {
    if (state.isSyncing) return;

    final pending = _cache.pendingReadings();
    if (pending.isEmpty) {
      _safeEmit(state.withNotice('Nothing to sync. The offline queue is empty.'));
      return;
    }

    _safeEmit(state.copyWith(isSyncing: true));

    if (!await connect()) {
      _safeEmit(state.copyWith(isSyncing: false).withNotice(
            'No internet connection. ${pending.length} reading(s) stay saved '
            'on the phone.',
            isError: true,
          ));
      return;
    }

    final entries = pending.entries.toList();
    var synced = 0;
    try {
      for (var i = 0; i < entries.length; i += MqttConfig.syncBatchSize) {
        final batch = entries.sublist(
          i,
          min(i + MqttConfig.syncBatchSize, entries.length),
        );
        await _publishJson(MqttConfig.commandTopic, {
          'type': 'telemetry_sync',
          'clientId': state.clientId,
          'sentAt': DateTime.now().toUtc().toIso8601String(),
          'count': batch.length,
          'readings': [for (final e in batch) _readingJson(e.value)],
        });
        await _cache.removeSynced(batch.map((e) => e.key));
        synced += batch.length;
      }
      _safeEmit(state.copyWith(isSyncing: false).withNotice(
            'Synced $synced reading(s) to the cloud.',
          ));
    } catch (_) {
      _safeEmit(state.copyWith(isSyncing: false).withNotice(
            'Sync stopped after $synced of ${entries.length} reading(s). '
            'The rest stay saved on the phone.',
            isError: true,
          ));
    }
  }

  static Map<String, dynamic> _readingJson(CachedReading cached) => {
        'deviceId': cached.deviceId,
        'temperature': cached.reading.temperature,
        'battery': cached.reading.battery,
        'isAlert': cached.reading.isAlert,
        'timestamp': cached.reading.timestamp.toUtc().toIso8601String(),
      };

  Future<void> _publishJson(String topic, Map<String, dynamic> payload) async {
    final client = _client;
    if (client == null || !state.isConnected) {
      throw StateError('MQTT is not connected.');
    }

    final builder = MqttClientPayloadBuilder()..addUTF8String(jsonEncode(payload));
    final messageId =
        client.publishMessage(topic, MqttQos.atLeastOnce, builder.payload!);

    final ack = Completer<void>();
    _pendingAcks[messageId] = ack;
    try {
      await ack.future.timeout(MqttConfig.publishAckTimeout);
    } finally {
      _pendingAcks.remove(messageId);
    }
  }

  void _onPublishConfirmed(MqttPublishMessage message) {
    final id = message.variableHeader?.messageIdentifier;
    final ack = _pendingAcks.remove(id);
    if (ack != null && !ack.isCompleted) ack.complete();
  }

  void _onMessages(List<MqttReceivedMessage<MqttMessage>> messages) {
    final received = <MqttStatusMessage>[];
    for (final m in messages) {
      final publish = m.payload;
      if (m.topic != MqttConfig.statusTopic || publish is! MqttPublishMessage) {
        continue;
      }
      final text =
          MqttPublishPayload.bytesToStringAsString(publish.payload.message);
      received.add(MqttStatusMessage(text, DateTime.now()));
    }
    if (received.isEmpty) return;

    final all = [...received.reversed, ...state.statusMessages];
    _safeEmit(state.copyWith(
      statusMessages: all.take(MqttState.maxStatusMessages).toList(),
    ));
  }

  void _onDisconnected() {
    _updatesSub?.cancel();
    _publishedSub?.cancel();
    _updatesSub = null;
    _publishedSub = null;
    _client = null;

    for (final ack in _pendingAcks.values) {
      if (!ack.isCompleted) {
        ack.completeError(StateError('MQTT connection lost.'));
      }
    }
    _pendingAcks.clear();

    _safeEmit(state.copyWith(status: MqttStatus.disconnected));
  }

  void _safeEmit(MqttState newState) {
    if (!isClosed) emit(newState);
  }

  @override
  Future<void> close() {
    _client?.disconnect();
    return super.close();
  }
}
