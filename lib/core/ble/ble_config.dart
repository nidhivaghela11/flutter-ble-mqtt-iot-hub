import 'package:flutter_blue_plus/flutter_blue_plus.dart';

/// flutter_blue_plus 2.x requires a license choice when connecting.
///
/// - [License.nonprofit]: free; for personal projects, nonprofits and
///   education. Used here because this is a personal portfolio project.
/// - [License.commercial]: paid; required for ANY use by a for-profit
///   organization. See the package's LICENSE file before shipping this
///   in a company product.
const License kFlutterBluePlusLicense = License.nonprofit;

/// The sensor's GATT service (0x1809 = Health Thermometer).
/// Characteristics are taken from this service first; other services on the
/// device (e.g. a phone's own vendor services) are only used as a fallback.
final Guid kSensorServiceUuid = Guid('1809');

/// How long to wait for a BLE connection before giving up.
const Duration kBleConnectTimeout = Duration(seconds: 15);
