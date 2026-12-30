import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import '../l10n/strings.dart';
import '../screens/desktop_camera_screen.dart';
import '../screens/receive_photos_screen.dart';

bool get isWindowsDesktop => !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

/// Asks "Take photo" or "Choose from gallery", then returns the picked
/// image (or null). Falls back to the gallery when the camera is refused
/// or missing (desktop builds).
Future<XFile?> pickPhoto(BuildContext context, {String title = 'Add a photo'}) async {
  final picker = ImagePicker();
  final hasCamera = kIsWeb || defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;
  Future<XFile?> gallery() async {
    try {
      return await picker.pickImage(source: ImageSource.gallery, maxWidth: 2400, imageQuality: 92);
    } catch (_) {
      return null;
    }
  }

  if (isWindowsDesktop) return _pickOnWindows(context, title, gallery);
  if (!hasCamera) return gallery();
  final source = await showModalBottomSheet<ImageSource>(
    context: context,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(title: Text(ctx.tr(title), style: const TextStyle(fontWeight: FontWeight.w700))),
          ListTile(
            leading: const Icon(Icons.photo_camera_rounded),
            title: Text(ctx.tr('Take a photo')),
            onTap: () => Navigator.pop(ctx, ImageSource.camera),
          ),
          ListTile(
            leading: const Icon(Icons.photo_library_rounded),
            title: Text(ctx.tr('Choose from gallery')),
            subtitle: Text(ctx.tr('A photo already on this phone')),
            onTap: () => Navigator.pop(ctx, ImageSource.gallery),
          ),
        ]),
      ),
    ),
  );
  if (source == null) return null;
  if (source == ImageSource.gallery) return gallery();
  try {
    return await picker.pickImage(source: ImageSource.camera, maxWidth: 2400,
        imageQuality: 92, preferredCameraDevice: CameraDevice.rear);
  } on PlatformException catch (e) {
    if (!context.mounted) return null;
    final denied = e.code.contains('access_denied') || e.code.contains('permission');
    final again = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: Text(denied ? 'Camera permission needed' : 'Camera unavailable'),
      content: Text(denied
          ? 'Allow the camera in your phone\'s Settings > Apps > Trishakti Kavach > '
            'Permissions > Camera, or pick a photo from the gallery instead.'
          : 'The camera could not be opened (${e.message ?? e.code}). Pick a photo from '
            'the gallery instead.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('CANCEL')),
        TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('CHOOSE FROM GALLERY')),
      ],
    ));
    return again == true ? gallery() : null;
  } catch (_) {
    return gallery();
  }
}

/// Windows: the laptop's webcam / a USB camera / a phone used as a camera,
/// a photo file, or a photo sent from a phone over Wi-Fi.
Future<XFile?> _pickOnWindows(
    BuildContext context, String title, Future<XFile?> Function() file) async {
  final choice = await showModalBottomSheet<String>(
    context: context,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(title: Text(ctx.tr(title), style: const TextStyle(fontWeight: FontWeight.w700))),
          ListTile(
            leading: const Icon(Icons.videocam_rounded),
            title: Text(ctx.tr('Use a camera')),
            subtitle: Text(ctx.tr('Laptop webcam, USB camera or microscope, or a phone connected as a camera')),
            onTap: () => Navigator.pop(ctx, 'camera'),
          ),
          ListTile(
            leading: const Icon(Icons.phone_android_rounded),
            title: Text(ctx.tr('Receive from phone over Wi-Fi')),
            subtitle: Text(ctx.tr('Take the photo with any phone and send it here - no internet needed')),
            onTap: () => Navigator.pop(ctx, 'phone'),
          ),
          ListTile(
            leading: const Icon(Icons.folder_open_rounded),
            title: Text(ctx.tr('Choose a photo file')),
            subtitle: Text(ctx.tr('A photo already on this computer or a USB drive')),
            onTap: () => Navigator.pop(ctx, 'file'),
          ),
        ]),
      ),
    ),
  );
  if (!context.mounted) return null;
  switch (choice) {
    case 'camera':
      return Navigator.push<XFile>(context,
          MaterialPageRoute(builder: (_) => DesktopCameraScreen(title: title)));
    case 'phone':
      return Navigator.push<XFile>(context,
          MaterialPageRoute(builder: (_) => const ReceivePhotosScreen(pickOne: true)));
    case 'file':
      return file();
  }
  return null;
}
