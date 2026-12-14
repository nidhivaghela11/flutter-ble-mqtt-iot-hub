import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../cubit/mqtt_cloud_cubit.dart';
import '../mqtt_config.dart';
import '../state/mqtt_cloud_state.dart';

/// Shows the MQTT connection, the offline queue size and a "Sync now" button.
///
/// Needs a [MqttCubit] above it in the widget tree.
class CloudSyncCard extends StatelessWidget {
  const CloudSyncCard({
    super.key,
    required this.pendingCount,
    this.beforeSync,
  });

  /// Readings waiting in the Hive offline queue.
  final int pendingCount;

  /// Runs before syncing, e.g. to move live readings into the queue.
  final Future<void> Function()? beforeSync;

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<MqttCubit, MqttState>(
      listenWhen: (prev, curr) =>
          curr.notice != null && curr.noticeId != prev.noticeId,
      listener: (context, state) => ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text(state.notice!),
          backgroundColor:
              state.noticeIsError ? Theme.of(context).colorScheme.error : null,
        )),
      builder: (context, state) {
        final textTheme = Theme.of(context).textTheme;
        final statusColor = switch (state.status) {
          MqttStatus.connected => Colors.green,
          MqttStatus.connecting => Colors.orange,
          MqttStatus.disconnected => Colors.grey,
        };
        final latestStatus =
            state.statusMessages.isEmpty ? null : state.statusMessages.first;

        return Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.cloud, color: statusColor),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text('Cloud (MQTT)', style: textTheme.titleMedium),
                    ),
                    Text(
                      state.status.label,
                      style: TextStyle(
                        color: statusColor,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '${MqttConfig.host} · ${state.clientId}',
                  style: textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        pendingCount > 0
                            ? '$pendingCount reading(s) waiting in the offline queue'
                            : 'Offline queue is empty',
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      onPressed: state.isSyncing
                          ? null
                          : () => _sync(context),
                      icon: state.isSyncing
                          ? const SizedBox.square(
                              dimension: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.cloud_upload),
                      label: Text(state.isSyncing ? 'Syncing...' : 'Sync now'),
                    ),
                  ],
                ),
                if (latestStatus != null) ...[
                  const Divider(height: 24),
                  Text('Latest device status', style: textTheme.labelMedium),
                  const SizedBox(height: 4),
                  Text(
                    latestStatus.payload,
                    style: const TextStyle(fontFamily: 'monospace'),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _sync(BuildContext context) async {
    final mqtt = context.read<MqttCubit>();
    await beforeSync?.call();
    await mqtt.syncPendingReadings();
  }
}
