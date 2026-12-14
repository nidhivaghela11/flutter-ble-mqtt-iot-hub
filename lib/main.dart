import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'core/storage/telemetry_cache.dart';
import 'features/mqtt_cloud/cubit/mqtt_cloud_cubit.dart';
import 'features/ble_scanner/ui/scanner_screen.dart';
import 'features/device_control/ui/device_control_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await TelemetryCache.init(); // open the Hive box before any screen uses it
  runApp(const SmartIotHubApp());
}

class SmartIotHubApp extends StatelessWidget {
  const SmartIotHubApp({super.key});

  @override
  Widget build(BuildContext context) {
    // One MQTT connection for the whole app, shared by every screen.
    return BlocProvider(
      create: (_) => MqttCubit()..connect(),
      lazy: false,
      child: _buildApp(),
    );
  }

  Widget _buildApp() {
    return MaterialApp(
      title: 'Smart IoT Hub',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo),
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.indigo,
          brightness: Brightness.dark,
        ),
      ),
      home: ScannerScreen(
        onConnect: (context, device) => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => DeviceControlScreen(
              device: device,
              deviceName: device.advName.isNotEmpty
                  ? device.advName
                  : device.platformName,
            ),
          ),
        ),
      ),
    );
  }
}
