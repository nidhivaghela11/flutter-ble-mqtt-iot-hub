import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/models/sensor_reading.dart';
import '../../mqtt_cloud/ui/cloud_sync_card.dart';
import '../cubit/device_control_cubit.dart';
import '../state/device_control_state.dart';

class DeviceControlScreen extends StatelessWidget {
  const DeviceControlScreen({super.key, required this.device, this.deviceName});

  final BluetoothDevice device;
  final String? deviceName;

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => DeviceControlCubit(device: device)..start(),
      child: _DeviceControlView(
        title: (deviceName?.isNotEmpty ?? false)
            ? deviceName!
            : device.remoteId.str,
      ),
    );
  }
}

class _DeviceControlView extends StatelessWidget {
  const _DeviceControlView({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return BlocListener<DeviceControlCubit, DeviceControlState>(
      listenWhen: (prev, curr) =>
          curr.errorMessage != null && curr.errorMessage != prev.errorMessage,
      listener: (context, state) => ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(state.errorMessage!))),
      child: Scaffold(
        appBar: AppBar(
          title: Text(title, overflow: TextOverflow.ellipsis),
          actions: [
            BlocSelector<DeviceControlCubit, DeviceControlState,
                ConnectionStatus>(
              selector: (s) => s.status,
              builder: (_, status) => Padding(
                padding: const EdgeInsets.only(right: 12),
                child: _ConnectionBadge(status: status),
              ),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(12),
          children: const [
            _ReconnectBanner(),
            _CloudSyncSection(),
            SizedBox(height: 12),
            _LatestReadingCard(),
            SizedBox(height: 12),
            _TemperatureChartCard(),
            SizedBox(height: 12),
            _LedCard(),
            SizedBox(height: 12),
            _ByteLogCard(),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- status ---

class _ConnectionBadge extends StatelessWidget {
  const _ConnectionBadge({required this.status});

  final ConnectionStatus status;

  @override
  Widget build(BuildContext context) {
    final (color, icon) = switch (status) {
      ConnectionStatus.connected => (Colors.green, Icons.bluetooth_connected),
      ConnectionStatus.disconnected => (Colors.red, Icons.bluetooth_disabled),
      _ => (Colors.orange, Icons.bluetooth_searching),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 4),
          Text(
            status.label,
            style: TextStyle(color: color, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

/// Shown only while the device is disconnected.
class _ReconnectBanner extends StatelessWidget {
  const _ReconnectBanner();

  @override
  Widget build(BuildContext context) {
    final isDisconnected = context.select<DeviceControlCubit, bool>(
      (c) => c.state.status == ConnectionStatus.disconnected,
    );
    if (!isDisconnected) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        margin: EdgeInsets.zero,
        child: ListTile(
          leading: const Icon(Icons.bluetooth_disabled, color: Colors.red),
          title: const Text('Device disconnected'),
          subtitle: const Text('Readings were saved on the phone.'),
          trailing: FilledButton.tonal(
            onPressed: context.read<DeviceControlCubit>().connect,
            child: const Text('Reconnect'),
          ),
        ),
      ),
    );
  }
}

class _CloudSyncSection extends StatelessWidget {
  const _CloudSyncSection();

  @override
  Widget build(BuildContext context) {
    final pendingCount = context.select<DeviceControlCubit, int>(
      (c) => c.state.pendingSyncCount,
    );
    return CloudSyncCard(
      pendingCount: pendingCount,
      beforeSync: context.read<DeviceControlCubit>().saveUnsyncedToCache,
    );
  }
}

// -------------------------------------------------------- latest reading ---

class _LatestReadingCard extends StatelessWidget {
  const _LatestReadingCard();

  @override
  Widget build(BuildContext context) {
    final latest = context.select<DeviceControlCubit, SensorReading?>(
      (c) => c.state.latest,
    );
    final textTheme = Theme.of(context).textTheme;

    Widget metric(IconData icon, String label, String value, {Color? color}) =>
        Expanded(
          child: Column(
            children: [
              Icon(icon, color: color),
              const SizedBox(height: 4),
              Text(value, style: textTheme.titleLarge?.copyWith(color: color)),
              Text(label, style: textTheme.bodySmall),
            ],
          ),
        );

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Row(
          children: [
            metric(
              Icons.thermostat,
              'Temperature',
              latest == null ? '--' : '${latest.temperature.toStringAsFixed(1)} °C',
            ),
            metric(
              Icons.battery_std,
              'Battery',
              latest == null ? '--' : '${latest.battery} %',
            ),
            metric(
              latest?.isAlert ?? false
                  ? Icons.warning_amber
                  : Icons.check_circle_outline,
              'Alert',
              latest == null ? '--' : (latest.isAlert ? 'ON' : 'OFF'),
              color: latest?.isAlert ?? false ? Colors.red : null,
            ),
          ],
        ),
      ),
    );
  }
}

// ----------------------------------------------------------------- chart ---

class _TemperatureChartCard extends StatelessWidget {
  const _TemperatureChartCard();

  @override
  Widget build(BuildContext context) {
    final readings = context.select<DeviceControlCubit, List<SensorReading>>(
      (c) => c.state.readings,
    );
    final colors = Theme.of(context).colorScheme;

    return _SectionCard(
      title: 'Live Temperature (last ${DeviceControlState.maxReadings})',
      child: SizedBox(
        height: 200,
        child: readings.isEmpty
            ? const Center(child: Text('Waiting for sensor data...'))
            : LineChart(
                _chartData(readings, colors),
                duration: const Duration(milliseconds: 250),
              ),
      ),
    );
  }

  LineChartData _chartData(List<SensorReading> readings, ColorScheme colors) {
    final temps = readings.map((r) => r.temperature);
    final minT = temps.reduce((a, b) => a < b ? a : b);
    final maxT = temps.reduce((a, b) => a > b ? a : b);
    final padding = (maxT - minT) < 1 ? 1.0 : (maxT - minT) * 0.2;

    return LineChartData(
      minX: 0,
      maxX: (DeviceControlState.maxReadings - 1).toDouble(),
      minY: (minT - padding).floorToDouble(),
      maxY: (maxT + padding).ceilToDouble(),
      gridData: const FlGridData(drawVerticalLine: false),
      borderData: FlBorderData(show: false),
      titlesData: FlTitlesData(
        topTitles: const AxisTitles(),
        rightTitles: const AxisTitles(),
        bottomTitles: const AxisTitles(),
        leftTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            reservedSize: 40,
            getTitlesWidget: (value, meta) => Text(
              '${value.toStringAsFixed(0)}°',
              style: const TextStyle(fontSize: 11),
            ),
          ),
        ),
      ),
      lineBarsData: [
        LineChartBarData(
          spots: [
            for (var i = 0; i < readings.length; i++)
              FlSpot(i.toDouble(), readings[i].temperature),
          ],
          isCurved: true,
          preventCurveOverShooting: true,
          color: colors.primary,
          barWidth: 3,
          dotData: FlDotData(
            // Mark alert readings with a red dot.
            checkToShowDot: (spot, _) => readings[spot.x.toInt()].isAlert,
            getDotPainter: (_, _, _, _) =>
                FlDotCirclePainter(radius: 4, color: Colors.red),
          ),
          belowBarData: BarAreaData(
            show: true,
            color: colors.primary.withValues(alpha: 0.15),
          ),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------- LED ---

class _LedCard extends StatelessWidget {
  const _LedCard();

  @override
  Widget build(BuildContext context) {
    final state = context.watch<DeviceControlCubit>().state;
    final enabled =
        state.isConnected && state.canControlLed && !state.isLedBusy;

    return Card(
      margin: EdgeInsets.zero,
      child: SwitchListTile(
        secondary: Icon(
          Icons.lightbulb,
          color: state.isLedOn ? Colors.amber : null,
        ),
        title: const Text('Device LED'),
        subtitle: Text(
          !state.isConnected
              ? 'Connect to control the LED'
              : !state.canControlLed
                  ? 'No writable characteristic found'
                  : state.isLedBusy
                      ? 'Sending...'
                      : (state.isLedOn ? 'ON' : 'OFF'),
        ),
        value: state.isLedOn,
        onChanged: enabled
            ? context.read<DeviceControlCubit>().toggleDeviceLed
            : null,
      ),
    );
  }
}

// --------------------------------------------------------------- byte log ---

class _ByteLogCard extends StatelessWidget {
  const _ByteLogCard();

  @override
  Widget build(BuildContext context) {
    final logs = context.select<DeviceControlCubit, List<ByteLogEntry>>(
      (c) => c.state.logs,
    );

    return _SectionCard(
      title: 'Raw Byte Log',
      action: IconButton(
        tooltip: 'Clear log',
        icon: const Icon(Icons.delete_sweep_outlined),
        onPressed: context.read<DeviceControlCubit>().clearLogs,
      ),
      child: Container(
        height: 240,
        decoration: BoxDecoration(
          color: const Color(0xFF1E1E1E),
          borderRadius: BorderRadius.circular(8),
        ),
        child: logs.isEmpty
            ? const Center(
                child: Text('No data yet', style: TextStyle(color: Colors.grey)),
              )
            : ListView.builder(
                padding: const EdgeInsets.all(8),
                itemCount: logs.length,
                itemBuilder: (_, i) => _LogLine(entry: logs[i]),
              ),
      ),
    );
  }
}

class _LogLine extends StatelessWidget {
  const _LogLine({required this.entry});

  final ByteLogEntry entry;

  @override
  Widget build(BuildContext context) {
    final (tag, color) = switch (entry.direction) {
      LogDirection.tx => ('TX', Colors.lightBlueAccent),
      LogDirection.rx => ('RX', Colors.greenAccent),
      LogDirection.info => ('--', Colors.grey),
      LogDirection.error => ('!!', Colors.redAccent),
    };
    final t = entry.time;
    String two(int n) => n.toString().padLeft(2, '0');
    final time = '${two(t.hour)}:${two(t.minute)}:${two(t.second)}.'
        '${t.millisecond.toString().padLeft(3, '0')}';

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: SelectableText.rich(
        TextSpan(
          style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
          children: [
            TextSpan(text: '$time  ', style: const TextStyle(color: Colors.grey)),
            TextSpan(
              text: '$tag: ',
              style: TextStyle(color: color, fontWeight: FontWeight.bold),
            ),
            TextSpan(text: entry.message, style: TextStyle(color: color)),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- shared ---

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.title, required this.child, this.action});

  final String title;
  final Widget child;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: 40,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  ?action,
                ],
              ),
            ),
            const SizedBox(height: 8),
            child,
          ],
        ),
      ),
    );
  }
}
