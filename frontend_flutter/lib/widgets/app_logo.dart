import 'package:flutter/material.dart';

/// The app logo (made by tool/make_icons.py). Shows whichever of the two
/// built-in icons is selected in Settings -> App icon.
/// Falls back to a plain shield if the picture is missing, so a build never breaks.
class AppLogo extends StatelessWidget {
  final double size;
  /// Force one variant ('default' / 'alt'); null follows the selected icon.
  final String? variant;
  const AppLogo({super.key, this.size = 88, this.variant});

  static const asset = 'assets/branding/app_logo.png';
  static const assetAlt = 'assets/branding/app_logo_alt.png';

  /// Selected icon, set by AppState at start-up and when the user switches.
  static final selected = ValueNotifier<String>('default');

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String>(
        valueListenable: selected,
        builder: (context, sel, _) => SizedBox(
          width: size,
          height: size,
          child: Image.asset((variant ?? sel) == 'alt' ? assetAlt : asset,
              fit: BoxFit.contain,
              filterQuality: FilterQuality.medium,
              semanticLabel: 'App logo',
              errorBuilder: (_, __, ___) =>
                  Icon(Icons.shield, size: size * 0.8, color: Theme.of(context).colorScheme.primary)),
        ),
      );
}
