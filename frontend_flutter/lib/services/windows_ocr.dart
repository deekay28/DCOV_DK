import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

/// Reads text from a photo on Windows with the OCR engine built into
/// Windows 10/11 (Windows.Media.Ocr). Runs offline through Windows
/// PowerShell 5.1: no extra download, no internet, nothing leaves the laptop.
///
/// The script is the asset assets/windows/ocr.ps1. It is passed with
/// -EncodedCommand (so an execution policy that blocks .ps1 files does not
/// stop it) and the photo path goes in an environment variable (so no path
/// can be mis-quoted on the command line).
class WindowsOcr {
  static String? _encoded;

  /// The PowerShell script as -EncodedCommand expects it: base64 of UTF-16LE.
  static String encodeScript(String script) {
    final units = script.codeUnits;
    final bytes = Uint8List(units.length * 2);
    for (var i = 0; i < units.length; i++) {
      bytes[2 * i] = units[i] & 0xff;
      bytes[2 * i + 1] = units[i] >> 8;
    }
    return base64.encode(bytes);
  }

  /// Splits the script's output into recognised lines (blank lines dropped).
  static List<String> parseOutput(String out) => [
        for (final l in const LineSplitter().convert(out))
          if (l.trim().isNotEmpty) l.trim(),
      ];

  /// The recognised lines, or throws with a message the user can act on.
  static Future<List<String>> readLines(String path) async {
    _encoded ??= encodeScript(await rootBundle.loadString('assets/windows/ocr.ps1'));
    final r = await Process.run(
      'powershell.exe',
      ['-NoProfile', '-NonInteractive', '-EncodedCommand', _encoded!],
      environment: {'TK_OCR_IMAGE': File(path).absolute.path},
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    ).timeout(const Duration(seconds: 60));
    if (r.exitCode == 3) {
      throw StateError('Windows has no OCR language installed. Add "English (United States)" '
          'in Settings > Time & language > Language & region, then try again.');
    }
    if (r.exitCode != 0) {
      final err = '${r.stderr}'.trim();
      throw StateError('Windows OCR failed${err.isEmpty ? '' : ': ${err.split('\n').first}'}');
    }
    return parseOutput('${r.stdout}');
  }
}
