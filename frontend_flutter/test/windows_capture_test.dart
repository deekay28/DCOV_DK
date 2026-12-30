import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dcov_field/screens/desktop_camera_screen.dart';
import 'package:dcov_field/services/photo_receiver.dart';
import 'package:dcov_field/services/windows_ocr.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class _FakePaths extends Fake with MockPlatformInterfaceMixin implements PathProviderPlatform {
  final String root;
  _FakePaths(this.root);
  @override
  Future<String?> getApplicationSupportPath() async => root;
}

void main() {
  test('PowerShell -EncodedCommand is base64 of UTF-16LE', () {
    final enc = WindowsOcr.encodeScript('Get-Date');
    final b = base64.decode(enc);
    expect(b.length, 16);
    expect(String.fromCharCodes([for (var i = 0; i < b.length; i += 2) b[i] | (b[i + 1] << 8)]), 'Get-Date');
  });

  test('OCR script asset exists and reads the photo path from the environment', () {
    final s = File('assets/windows/ocr.ps1').readAsStringSync();
    expect(s, contains('Windows.Media.Ocr.OcrEngine'));
    expect(s, contains(r'$env:TK_OCR_IMAGE'));
    // -EncodedCommand has a 32,767-character command-line limit.
    expect(WindowsOcr.encodeScript(s).length, lessThan(30000));
  });

  test('OCR output is split into trimmed non-blank lines', () {
    expect(WindowsOcr.parseOutput('STM32F446RCT7\r\n\r\n  GH22Q 93 \nCHN\n'),
        ['STM32F446RCT7', 'GH22Q 93', 'CHN']);
  });

  test('camera label drops the Windows device path', () {
    expect(DesktopCameraScreen.label(r'USB2.0 HD UVC WebCam <\\?\usb#vid_0c45&pid_6366>'), 'USB2.0 HD UVC WebCam');
    expect(DesktopCameraScreen.label('Integrated Camera'), 'Integrated Camera');
  });

  test('only real photos are accepted', () {
    final jpg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, ...List.filled(20, 0)]);
    final png = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, ...List.filled(8, 0)]);
    final exe = Uint8List.fromList([0x4D, 0x5A, ...List.filled(20, 0)]);
    expect(PhotoReceiver.sniff(jpg), '.jpg');
    expect(PhotoReceiver.sniff(png), '.png');
    expect(PhotoReceiver.sniff(exe), isNull);
    expect(PhotoReceiver.sniff(Uint8List.fromList(utf8.encode('<html><script></script></html>'))), isNull);
  });

  test('hotspot and Wi-Fi addresses come first', () {
    expect(PhotoReceiver.rankAddresses(['169.254.3.4', '10.0.0.5', '192.168.137.1', '192.168.1.20']),
        ['192.168.137.1', '192.168.1.20', '10.0.0.5', '169.254.3.4']);
  });

  test('receiver: page needs the key, saves photos, refuses other files', () async {
    final root = await Directory.systemTemp.createTemp('rx');
    PathProviderPlatform.instance = _FakePaths(root.path);
    final rx = PhotoReceiver();
    await rx.start();
    final arrived = <File>[];
    final sub = rx.arrivals.listen(arrived.add);
    final base = 'http://127.0.0.1:${rx.port}';
    try {
      expect((await http.get(Uri.parse('$base/wrongkey'))).statusCode, 404);
      final page = await http.get(Uri.parse('$base/${rx.key}'));
      expect(page.statusCode, 200);
      expect(page.body, contains('Send photos to the laptop'));

      final jpg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, ...List.filled(200, 7)]);
      final ok = await http.post(Uri.parse('$base/${rx.key}/upload?name=IMG_0012.jpg'), body: jpg);
      expect(ok.statusCode, 200);
      final bad = await http.post(Uri.parse('$base/${rx.key}/upload?name=x.exe'),
          body: Uint8List.fromList([0x4D, 0x5A, ...List.filled(50, 0)]));
      expect(bad.statusCode, 415);
      final noKey = await http.post(Uri.parse('$base/upload?name=a.jpg'), body: jpg);
      expect(noKey.statusCode, 404);

      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(arrived, hasLength(1));
      expect(arrived.single.path, contains('IMG_0012'));
      expect(arrived.single.readAsBytesSync(), jpg);
      final listed = await PhotoReceiver.list();
      expect(listed.map((f) => f.path), [arrived.single.path]);
    } finally {
      await sub.cancel();
      await rx.dispose();
      await root.delete(recursive: true);
    }
  });
}
