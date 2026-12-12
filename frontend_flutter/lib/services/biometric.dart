import 'package:flutter/foundation.dart';
import 'package:local_auth/local_auth.dart';

/// Fingerprint / face unlock for the screen lock. Uses the phone's own
/// biometric sensor through Android/iOS: the app never sees the fingerprint,
/// only a yes/no from the system. The PIN always remains as the fallback.
class BiometricService {
  static final _auth = LocalAuthentication();

  static bool get platformSupported =>
      !kIsWeb && (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  /// True when the phone has a sensor and at least one fingerprint/face enrolled.
  static Future<bool> available() async {
    if (!platformSupported) return false;
    try {
      if (!await _auth.isDeviceSupported()) return false;
      if (!await _auth.canCheckBiometrics) return false;
      return (await _auth.getAvailableBiometrics()).isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> authenticate(String reason) async {
    if (!platformSupported) return false;
    try {
      return await _auth.authenticate(localizedReason: reason, biometricOnly: true);
    } catch (_) {
      return false;
    }
  }
}
