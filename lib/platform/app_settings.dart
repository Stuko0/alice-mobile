import 'package:flutter/services.dart';

/// Bridge to the Android side for things Flutter cannot do by itself.
///
/// Kept to a single channel: [openAppSettings] is what the scanner needs when
/// the camera permission was refused, and `url_launcher` cannot target the
/// per-app settings page on Android.
const MethodChannel appSettingsChannel =
    MethodChannel('io.github.stuko0.alice_mobile/settings');

/// Open this app's page in Android Settings.
///
/// Returns false when the platform has no handler (tests, iOS, a build without
/// the channel) so the caller can fall back to written instructions.
Future<bool> openAppSettings() async {
  try {
    return await appSettingsChannel.invokeMethod<bool>('openAppSettings') ??
        false;
  } on PlatformException {
    return false;
  } on MissingPluginException {
    return false;
  }
}
