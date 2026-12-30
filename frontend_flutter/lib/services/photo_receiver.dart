import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Receives photos from a phone on the same Wi-Fi (or the laptop's own
/// hotspot) - no internet, no cloud, no app needed on the phone.
///
/// The laptop runs a tiny web server only while the "Receive from phone"
/// screen is open. The phone scans a QR code, opens the page in its browser,
/// takes or picks photos and they are saved in the app's own folder here.
/// A random key in the address means only someone who sees the QR code can
/// send; only real photos (JPEG/PNG/WebP) up to 30 MB are accepted.
class PhotoReceiver {
  static const maxBytes = 30 * 1024 * 1024;
  static const preferredPort = 8765;

  HttpServer? _server;
  late final String key = _randomKey();
  List<String> addresses = const [];
  late Directory folder;

  /// Fires with the saved file each time a photo arrives.
  final _arrivals = StreamController<File>.broadcast();
  Stream<File> get arrivals => _arrivals.stream;

  bool get running => _server != null;
  int get port => _server?.port ?? 0;

  /// Page addresses the phone can open, best first (Wi-Fi/hotspot style
  /// private addresses before others).
  List<String> get urls => [for (final a in addresses) 'http://$a:$port/$key'];

  static String _randomKey() {
    final r = Random.secure();
    const chars = 'abcdefghijkmnpqrstuvwxyz23456789';
    return List.generate(12, (_) => chars[r.nextInt(chars.length)]).join();
  }

  /// The folder received photos are kept in.
  static Future<Directory> receivedFolder() async {
    final d = Directory('${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}received_photos');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  /// Received photos, newest first.
  static Future<List<File>> list() async {
    final d = await receivedFolder();
    final files = <File>[
      await for (final e in d.list())
        if (e is File && photoExtension(e.path) != null) e,
    ];
    files.sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
    return files;
  }

  static String? photoExtension(String path) {
    final p = path.toLowerCase();
    for (final x in const ['.jpg', '.jpeg', '.png', '.webp']) {
      if (p.endsWith(x)) return x;
    }
    return null;
  }

  /// The file type from the first bytes, or null when it is not a photo.
  static String? sniff(Uint8List b) {
    if (b.length < 12) return null;
    if (b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) return '.jpg';
    if (b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) return '.png';
    if (b[0] == 0x52 && b[1] == 0x49 && b[2] == 0x46 && b[3] == 0x46 &&
        b[8] == 0x57 && b[9] == 0x45 && b[10] == 0x42 && b[11] == 0x50) {
      return '.webp';
    }
    if (b[4] == 0x66 && b[5] == 0x74 && b[6] == 0x79 && b[7] == 0x70) {
      final brand = String.fromCharCodes(b.sublist(8, 12));
      if (const ['heic', 'heix', 'mif1', 'msf1', 'heim', 'heis'].contains(brand)) return '.heic';
    }
    return null;
  }

  /// Orders addresses so the likely Wi-Fi/hotspot one comes first.
  @visibleForTesting
  static List<String> rankAddresses(List<String> ips) {
    int score(String ip) {
      if (ip.startsWith('192.168.137.')) return 0; // Windows mobile hotspot
      if (ip.startsWith('192.168.')) return 1;
      if (ip.startsWith('10.')) return 2;
      if (RegExp(r'^172\.(1[6-9]|2\d|3[01])\.').hasMatch(ip)) return 3;
      if (ip.startsWith('169.254.')) return 9; // no DHCP: rarely reachable
      return 5;
    }

    final l = ips.toSet().toList()..sort((a, b) => score(a).compareTo(score(b)));
    return l;
  }

  Future<void> start() async {
    if (_server != null) return;
    folder = await receivedFolder();
    HttpServer s;
    try {
      s = await HttpServer.bind(InternetAddress.anyIPv4, preferredPort);
    } on SocketException {
      s = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    }
    _server = s;
    final ifs = await NetworkInterface.list(type: InternetAddressType.IPv4, includeLoopback: false);
    addresses = rankAddresses([
      for (final i in ifs)
        for (final a in i.addresses) a.address,
    ]);
    s.listen(_handle, onError: (_) {});
  }

  Future<void> stop() async {
    final s = _server;
    _server = null;
    await s?.close(force: true);
  }

  Future<void> dispose() async {
    await stop();
    await _arrivals.close();
  }

  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    final seg = req.uri.pathSegments;
    try {
      if (seg.isEmpty || seg.first != key) {
        res.statusCode = HttpStatus.notFound;
        res.write('Not found');
      } else if (req.method == 'GET' && seg.length == 1) {
        res.headers.contentType = ContentType.html;
        res.headers.set('Cache-Control', 'no-store');
        res.write(uploadPage);
      } else if (req.method == 'POST' && seg.length == 2 && seg[1] == 'upload') {
        final declared = req.contentLength;
        if (declared > maxBytes) {
          res.statusCode = HttpStatus.requestEntityTooLarge;
          res.write('Too large');
        } else {
          final b = BytesBuilder(copy: false);
          var tooBig = false;
          await for (final chunk in req) {
            b.add(chunk);
            if (b.length > maxBytes) {
              tooBig = true;
              break;
            }
          }
          final bytes = b.takeBytes();
          final ext = tooBig ? null : sniff(bytes);
          if (ext == null || ext == '.heic') {
            res.statusCode = HttpStatus.unsupportedMediaType;
            res.write(tooBig
                ? 'Too large'
                : ext == '.heic'
                    ? 'HEIC photo: on iPhone set Settings > Camera > Formats > Most Compatible'
                    : 'Only photos (JPEG, PNG, WebP) are accepted');
          } else {
            final f = await _save(bytes, ext, req.uri.queryParameters['name'] ?? '');
            res.write('OK');
            _arrivals.add(f);
          }
        }
      } else {
        res.statusCode = HttpStatus.notFound;
        res.write('Not found');
      }
    } catch (_) {
      res.statusCode = HttpStatus.internalServerError;
    }
    try {
      await res.close();
    } catch (_) {/* phone went away */}
  }

  Future<File> _save(Uint8List bytes, String ext, String name) async {
    final t = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final stamp = '${t.year}${two(t.month)}${two(t.day)}_${two(t.hour)}${two(t.minute)}${two(t.second)}';
    var base = name.replaceAll(RegExp(r'\.[A-Za-z0-9]{1,5}$'), '').replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '');
    if (base.length > 40) base = base.substring(0, 40);
    var n = 0;
    File f;
    do {
      f = File('${folder.path}${Platform.pathSeparator}phone_${stamp}_${base.isEmpty ? 'photo' : base}${n == 0 ? '' : '_$n'}$ext');
      n++;
    } while (await f.exists());
    await f.writeAsBytes(bytes, flush: true);
    return f;
  }

  /// The page the phone sees. Plain HTML, no outside files, works offline.
  static const uploadPage = '''<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Send photos - Trishakti Kavach</title>
<style>
body{margin:0;font-family:system-ui,-apple-system,Segoe UI,Roboto,sans-serif;background:#0b1220;color:#e8edf7}
.w{max-width:520px;margin:0 auto;padding:22px}
h1{font-size:22px;margin:4px 0 6px}p{color:#a9b4cc;line-height:1.45}
label{display:block;text-align:center;padding:18px;border-radius:14px;font-weight:700;font-size:17px;margin:12px 0;cursor:pointer}
.a{background:#f5b000;color:#111}.b{background:#1b2740;color:#e8edf7;border:1px solid #33456b}
input{display:none}ul{list-style:none;padding:0}li{padding:10px 12px;border-radius:10px;background:#131d33;margin:6px 0;display:flex;justify-content:space-between;gap:8px;font-size:14px}
.ok{color:#22c55e}.no{color:#ff4d4f}.s{color:#f5b000}
</style></head><body><div class="w">
<h1>Send photos to the laptop</h1>
<p>Take photos of the component's label or chip, or pick photos you already have. They go straight to the Trishakti Kavach laptop on this Wi-Fi - not to the internet.</p>
<label class="a">&#128247; Take a photo<input id="cam" type="file" accept="image/*" capture="environment"></label>
<label class="b">&#128444; Choose photos from this phone<input id="pick" type="file" accept="image/*" multiple></label>
<ul id="list"></ul>
</div><script>
const list=document.getElementById('list');
async function send(files){for(const f of files){const li=document.createElement('li');
li.innerHTML='<span></span><span class="s">Sending...</span>';li.firstChild.textContent=f.name||'photo';list.prepend(li);
try{const r=await fetch(location.pathname.replace(/\\/\$/,'')+'/upload?name='+encodeURIComponent(f.name||'photo'),{method:'POST',body:f});
const t=await r.text();li.lastChild.textContent=r.ok?'Sent':t;li.lastChild.className=r.ok?'ok':'no';}
catch(e){li.lastChild.textContent='Not sent - check Wi-Fi';li.lastChild.className='no';}}}
for(const id of ['cam','pick']){const i=document.getElementById(id);i.addEventListener('change',()=>{send([...i.files]);i.value='';});}
</script></body></html>''';
}
