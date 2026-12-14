import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../cubit/ble_scanner_cubit.dart';
import '../state/ble_scanner_state.dart';

/// Lists nearby BLE devices with their signal strength and a Connect button.
class ScannerScreen extends StatelessWidget {
  const ScannerScreen({super.key, this.onConnect});

  /// Called when the user taps Connect. The scan is stopped first.
  final void Function(BuildContext context, BluetoothDevice device)? onConnect;

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => BleScannerCubit(),
      child: _ScannerView(onConnect: onConnect),
    );
  }
}

class _ScannerView extends StatelessWidget {
  const _ScannerView({this.onConnect});

  final void Function(BuildContext context, BluetoothDevice device)? onConnect;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<BleScannerCubit>();

    return BlocBuilder<BleScannerCubit, BleScannerState>(
      builder: (context, state) {
        final isScanning = state is ScannerScanning && state.isScanning;

        return Scaffold(
          appBar: AppBar(
            title: const Text('Nearby Devices'),
            bottom: isScanning
                ? const PreferredSize(
                    preferredSize: Size.fromHeight(4),
                    child: LinearProgressIndicator(),
                  )
                : null,
          ),
          body: switch (state) {
            ScannerInitial() => _MessageView(
                icon: Icons.bluetooth_searching,
                message: 'Tap Scan to find nearby Bluetooth devices.',
              ),
            ScannerError(:final message, :final canOpenSettings) =>
              _MessageView(
                icon: Icons.error_outline,
                message: message,
                isError: true,
                action: canOpenSettings
                    ? TextButton(
                        onPressed: cubit.openSettings,
                        child: const Text('Open Settings'),
                      )
                    : null,
              ),
            ScannerScanning(:final devices) when devices.isEmpty =>
              _MessageView(
                icon: isScanning ? Icons.radar : Icons.bluetooth_disabled,
                message: isScanning
                    ? 'Searching for devices...'
                    : 'No devices found. Make sure your device is on and nearby.',
              ),
            ScannerScanning(:final devices) => ListView.separated(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
                itemCount: devices.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, i) => _DeviceTile(
                  result: devices[i],
                  onConnect: () => _connect(context, devices[i].device),
                ),
              ),
          },
          floatingActionButton: FloatingActionButton.extended(
            onPressed: isScanning ? cubit.stopScan : cubit.startScan,
            icon: Icon(isScanning ? Icons.stop : Icons.search),
            label: Text(isScanning ? 'Stop' : 'Scan'),
          ),
        );
      },
    );
  }

  Future<void> _connect(BuildContext context, BluetoothDevice device) async {
    await context.read<BleScannerCubit>().stopScan();
    if (!context.mounted) return;

    if (onConnect != null) {
      onConnect!(context, device);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Selected ${device.remoteId}')),
      );
    }
  }
}

class _DeviceTile extends StatelessWidget {
  const _DeviceTile({required this.result, required this.onConnect});

  final ScanResult result;
  final VoidCallback onConnect;

  @override
  Widget build(BuildContext context) {
    final signal = _SignalLevel.fromRssi(result.rssi);
    final textTheme = Theme.of(context).textTheme;

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(signal.icon, color: signal.color),
                const SizedBox(height: 2),
                Text('${result.rssi} dBm', style: textTheme.labelSmall),
              ],
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    result.deviceName,
                    style: textTheme.titleMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    result.device.remoteId.str,
                    style: textTheme.bodySmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.tonal(
              // Some devices only broadcast and can't be connected to.
              onPressed: result.advertisementData.connectable ? onConnect : null,
              child: const Text('Connect'),
            ),
          ],
        ),
      ),
    );
  }
}

enum _SignalLevel {
  strong(Icons.signal_cellular_alt, Colors.green),
  medium(Icons.signal_cellular_alt_2_bar, Colors.orange),
  weak(Icons.signal_cellular_alt_1_bar, Colors.red);

  const _SignalLevel(this.icon, this.color);

  final IconData icon;
  final Color color;

  static _SignalLevel fromRssi(int rssi) => rssi >= -60
      ? strong
      : rssi >= -80
          ? medium
          : weak;
}

class _MessageView extends StatelessWidget {
  const _MessageView({
    required this.icon,
    required this.message,
    this.isError = false,
    this.action,
  });

  final IconData icon;
  final String message;
  final bool isError;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 64, color: isError ? colors.error : colors.primary),
            const SizedBox(height: 16),
            Text(message, textAlign: TextAlign.center),
            if (action != null) ...[const SizedBox(height: 8), action!],
          ],
        ),
      ),
    );
  }
}
