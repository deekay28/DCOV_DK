import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Switches the Android launcher icon between the two icons built into the
/// APK (tool/branding/app_icon_source.png and app_icon_source_2.png).
/// Android cannot use a picture that is not inside the APK, so a brand-new
/// picture still needs a rebuild (docs/CHANGE_APP_ICON.md).
class AppIconService {
  static const _channel = MethodChannel('dcov/app_icon');

  /// Only Android supports changing the launcher icon at run time here.
  static bool get supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// 'default' or 'alt'.
  static Future<String> current() async {
    if (!supported) return 'default';
    try {
      return await _channel.invokeMethod<String>('get') ?? 'default';
    } on PlatformException {
      return 'default';
    } on MissingPluginException {
      return 'default';
    }
  }

  static Future<void> set(String variant) async {
    if (!supported) return;
    await _channel.invokeMethod<void>('set', variant);
  }
}
