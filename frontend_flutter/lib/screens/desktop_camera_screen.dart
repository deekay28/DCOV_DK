import 'dart:async';

import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/strings.dart';

/// Takes a photo with any camera Windows can see: the laptop's webcam, a USB
/// camera or microscope, or a phone set up as a wireless camera (Windows 11
/// "Phone Link" connected camera, or a phone-webcam app). Returns the photo
/// as an [XFile], or null when cancelled.
class DesktopCameraScreen extends StatefulWidget {
  final String title;
  const DesktopCameraScreen({super.key, this.title = 'Take a photo'});

  static const prefKey = 'desktop_camera_name';

  /// The camera's name without the Windows device path Windows adds after it.
  static String label(String name) {
    final i = name.indexOf(' <');
    return (i > 0 ? name.substring(0, i) : name).trim();
  }

  @override
  State<DesktopCameraScreen> createState() => _DesktopCameraScreenState();
}

class _DesktopCameraScreenState extends State<DesktopCameraScreen> {
  List<CameraDescription> _cameras = const [];
  CameraDescription? _current;
  int? _id;
  Size? _size;
  String? _error;
  bool _busy = true, _taking = false;
  XFile? _shot;
  Future<List<int>>? _shotBytes;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _close();
    super.dispose();
  }

  Future<void> _close() async {
    final id = _id;
    _id = null;
    if (id != null) {
      try {
        await CameraPlatform.instance.dispose(id);
      } catch (_) {/* already gone */}
    }
  }

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final cams = await CameraPlatform.instance.availableCameras();
      final saved = (await SharedPreferences.getInstance()).getString(DesktopCameraScreen.prefKey);
      CameraDescription? pick;
      for (final c in cams) {
        if (c.name == saved) pick = c;
      }
      pick ??= cams.isEmpty ? null : cams.first;
      if (!mounted) return;
      setState(() => _cameras = cams);
      if (pick == null) {
        setState(() {
          _busy = false;
          _error = 'No camera found. Plug in a USB camera, or connect your phone as a camera '
              '(see "Use a phone as the camera" below), then tap REFRESH.';
        });
        return;
      }
      await _open(pick);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Cameras could not be listed: $e';
        });
      }
    }
  }

  Future<void> _open(CameraDescription cam) async {
    await _close();
    setState(() {
      _busy = true;
      _error = null;
      _current = cam;
      _size = null;
      _shot = null;
    });
    try {
      final id = await CameraPlatform.instance.createCameraWithSettings(
          cam, const MediaSettings(resolutionPreset: ResolutionPreset.veryHigh, enableAudio: false));
      final init = CameraPlatform.instance.onCameraInitialized(id).first;
      await CameraPlatform.instance.initializeCamera(id);
      final ev = await init.timeout(const Duration(seconds: 10));
      (await SharedPreferences.getInstance()).setString(DesktopCameraScreen.prefKey, cam.name);
      if (!mounted) {
        await CameraPlatform.instance.dispose(id);
        return;
      }
      setState(() {
        _id = id;
        _size = Size(ev.previewWidth, ev.previewHeight);
        _busy = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'This camera could not be opened. It may be in use by another program '
              '(close Teams, Zoom or the Camera app) or blocked in Windows Settings > Privacy & '
              'security > Camera.\n($e)';
        });
      }
    }
  }

  Future<void> _take() async {
    final id = _id;
    if (id == null || _taking) return;
    setState(() => _taking = true);
    try {
      final f = await CameraPlatform.instance.takePicture(id);
      if (mounted) {
        setState(() {
          _shot = f;
          _shotBytes = f.readAsBytes();
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('${context.tr('Photo not taken')}: $e')));
      }
    } finally {
      if (mounted) setState(() => _taking = false);
    }
  }

  void _phoneHelp() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.tr('Use a phone as the camera')),
        content: SingleChildScrollView(
          child: Text(ctx.tr(
              'Option 1 - Windows 11 with an Android phone (free, built in):\n'
              '1. On the laptop: Settings > Bluetooth & devices > Mobile devices > Manage devices, '
              'add your phone and turn on "Use as a connected camera".\n'
              '2. Your phone then appears in the camera list here. Tap REFRESH.\n\n'
              'Option 2 - any phone, any Windows: install a phone-webcam app (for example '
              'DroidCam or Iriun) on the phone and its small client on the laptop, on the same '
              'Wi-Fi. The phone appears in the camera list here.\n\n'
              'Option 3 - no setup: use "Receive from phone over Wi-Fi" instead. You take the '
              'photos with the phone\'s own camera and send them to this laptop.')),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final id = _id;
    final size = _size;
    Widget view;
    if (_shot != null) {
      view = FutureBuilder(
        future: _shotBytes,
        builder: (_, s) => s.hasData
            ? Image.memory(Uint8List.fromList(s.data!), fit: BoxFit.contain)
            : const Center(child: CircularProgressIndicator()),
      );
    } else if (_busy) {
      view = const Center(child: CircularProgressIndicator());
    } else if (id != null && size != null) {
      view = Center(
        child: AspectRatio(
          aspectRatio: size.width / size.height,
          child: CameraPlatform.instance.buildPreview(id),
        ),
      );
    } else {
      view = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(context.tr(_error ?? 'No camera'), textAlign: TextAlign.center),
        ),
      );
    }

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.space): () => _shot == null ? _take() : null,
        const SingleActivator(LogicalKeyboardKey.enter): () =>
            _shot == null ? _take() : Navigator.pop(context, _shot),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          appBar: AppBar(
            title: Text(context.tr(widget.title)),
            actions: [
              TextButton.icon(
                onPressed: _phoneHelp,
                icon: const Icon(Icons.phone_android_rounded),
                label: Text(context.tr('Use a phone as the camera')),
              ),
            ],
          ),
          body: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Row(children: [
                const Icon(Icons.videocam_rounded),
                const SizedBox(width: 12),
                Expanded(
                  child: DropdownButton<String>(
                    isExpanded: true,
                    value: _current?.name,
                    hint: Text(context.tr('Choose a camera')),
                    items: [
                      for (final c in _cameras)
                        DropdownMenuItem(value: c.name, child: Text(DesktopCameraScreen.label(c.name),
                            overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged: _busy
                        ? null
                        : (n) {
                            for (final c in _cameras) {
                              if (c.name == n) _open(c);
                            }
                          },
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _load,
                  icon: const Icon(Icons.refresh_rounded),
                  label: Text(context.tr('REFRESH')),
                ),
              ]),
            ),
            Expanded(
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  color: Colors.black,
                  borderRadius: BorderRadius.circular(16),
                ),
                clipBehavior: Clip.antiAlias,
                child: view,
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: _shot == null
                  ? Row(children: [
                      Expanded(
                        child: Text(
                          context.tr('Fill the frame with the label or chip, keep it sharp and '
                              'avoid glare. Space bar takes the photo.'),
                          style: TextStyle(color: cs.onSurfaceVariant),
                        ),
                      ),
                      const SizedBox(width: 12),
                      FilledButton.icon(
                        onPressed: id == null || _taking ? null : _take,
                        icon: const Icon(Icons.camera_rounded),
                        label: Text(context.tr('TAKE PHOTO')),
                      ),
                    ])
                  : Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                      OutlinedButton.icon(
                        onPressed: () => setState(() => _shot = null),
                        icon: const Icon(Icons.replay_rounded),
                        label: Text(context.tr('RETAKE')),
                      ),
                      const SizedBox(width: 12),
                      FilledButton.icon(
                        onPressed: () => Navigator.pop(context, _shot),
                        icon: const Icon(Icons.check_rounded),
                        label: Text(context.tr('USE THIS PHOTO')),
                      ),
                    ]),
            ),
          ]),
        ),
      ),
    );
  }
}
