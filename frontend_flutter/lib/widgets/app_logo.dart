import 'package:flutter/material.dart';

/// The app logo (made by tool/make_icons.py from tool/branding/app_icon_source.png).
/// Falls back to a plain shield if the picture is missing, so a build never breaks.
class AppLogo extends StatelessWidget {
  final double size;
  const AppLogo({super.key, this.size = 88});

  static const asset = 'assets/branding/app_logo.png';

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: Image.asset(asset,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.medium,
            semanticLabel: 'App logo',
            errorBuilder: (_, __, ___) =>
                Icon(Icons.shield, size: size * 0.8, color: Theme.of(context).colorScheme.primary)),
      );
}
