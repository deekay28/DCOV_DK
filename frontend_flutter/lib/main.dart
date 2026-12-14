import 'package:flutter/material.dart';
import 'services/app_state.dart';
import 'services/local_store.dart';
import 'screens/home_shell.dart';
import 'screens/tour_screen.dart';
import 'l10n/strings.dart';
import 'theme/dcov_theme.dart';
import 'widgets/app_logo.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = await LocalStore.open();
  final app = AppState(store);
  await app.boot();
  runApp(DcovApp(app: app));
}

/// Card tint from the settings: 0 plain, 1 the theme colour, else a colour.
Color? _cardTint(AppState app) => switch (app.themeCardTint) {
      0 => null,
      1 => Color(app.themeAccent == 0 ? 0xFF2563EB : app.themeAccent),
      final v => Color(v),
    };

class DcovApp extends StatelessWidget {
  final AppState app;
  const DcovApp({super.key, required this.app});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) => MaterialApp(
        title: 'Trishakti Kavach',
        debugShowCheckedModeBanner: false,
        theme: DcovTheme.light(accent: app.themeAccent == 0 ? null : Color(app.themeAccent),
            cardTint: _cardTint(app),
            colourfulTiles: app.tileStyle != 'theme'),
        darkTheme: DcovTheme.dark(accent: app.themeAccent == 0 ? null : Color(app.themeAccent),
            cardTint: _cardTint(app),
            colourfulTiles: app.tileStyle != 'theme'),
        themeMode: app.themeMode == 'light'
            ? ThemeMode.light
            : app.themeMode == 'dark'
                ? ThemeMode.dark
                : ThemeMode.system,
        // Wraps every route (this runs above the Navigator, so it survives
        // pushing/popping screens) in the activity listener and, when
        // locked, the lock overlay. See AppState's screen-lock section for
        // why this is a local PIN check rather than a server round trip.
        builder: (context, child) {
          final gated = LangScope(lang: app.language,
              child: _ActivityGate(app: app, child: child!));
          if (!app.presentationMode) return gated;
          // Presentation mode: everything 25% larger so an audience can read
          // it on a TV or projector.
          final mq = MediaQuery.of(context);
          return MediaQuery(
            data: mq.copyWith(textScaler: TextScaler.linear(
                (mq.textScaler.scale(16) / 16 * 1.25).clamp(1.0, 2.0))),
            child: gated);
        },
        home: app.booting
            ? const _SplashScreen()
            : app.tourDone
                ? HomeShell(app: app)
                : TourScreen(onDone: () => app.setTourDone(true)),
      ),
    );
  }
}

class _SplashScreen extends StatefulWidget {
  const _SplashScreen();
  @override
  State<_SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<_SplashScreen> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))
    ..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final grow = CurvedAnimation(parent: _c, curve: Curves.easeOutBack);
    final fade = CurvedAnimation(parent: _c, curve: const Interval(0.35, 1, curve: Curves.easeOut));
    return Scaffold(
      body: Container(
        decoration: BoxDecoration(gradient: t.heroGradient),
        child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
          ScaleTransition(scale: grow, child: const AppLogo(size: 120)),
          const SizedBox(height: 22),
          FadeTransition(opacity: fade, child: const Column(children: [
            Text('Trishakti Kavach', style: TextStyle(color: Colors.white, fontSize: 26,
                fontWeight: FontWeight.w800, letterSpacing: 0.5)),
            SizedBox(height: 4),
            Text('त्रिशक्ति कवच', style: TextStyle(color: Colors.white70, fontSize: 16)),
            SizedBox(height: 10),
            Text('DRONE COMPONENT ORIGIN VERIFICATION', style: TextStyle(color: Colors.white60,
                fontSize: 11, letterSpacing: 1.6, fontWeight: FontWeight.w600)),
            SizedBox(height: 28),
            SizedBox(width: 26, height: 26, child: CircularProgressIndicator(
                strokeWidth: 2.4, color: Colors.white70)),
          ])),
        ])),
      ),
    );
  }
}

class _ActivityGate extends StatelessWidget {
  final AppState app;
  final Widget child;
  const _ActivityGate({required this.app, required this.child});

  @override
  Widget build(BuildContext context) {
    return Listener(
      // translucent: records activity without intercepting the touch -
      // whatever's underneath still gets it too.
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => app.recordActivity(),
      child: Stack(children: [
        child,
        if (app.locked) _LockScreen(app: app),
      ]),
    );
  }
}

class _LockScreen extends StatefulWidget {
  final AppState app;
  const _LockScreen({required this.app});
  @override
  State<_LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<_LockScreen> {
  final _pin = TextEditingController();
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.app.biometricUnlock) {
      WidgetsBinding.instance.addPostFrameCallback((_) => widget.app.unlockWithBiometric());
    }
  }

  void _submit() {
    if (widget.app.tryUnlock(_pin.text.trim())) {
      _pin.clear();
      setState(() => _error = null);
    } else {
      setState(() => _error = 'Wrong PIN');
      _pin.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    // A dedicated Material ancestor, not just a colored box - this overlay
    // sits above MaterialApp's own Navigator/Scaffold via the builder hook,
    // so it needs its own Material/Directionality context for text fields
    // and buttons inside it to render correctly.
    return Material(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.lock_outline, size: 40, color: t.silk),
            const SizedBox(height: 16),
            Text(context.tr('Session locked'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text(context.tr('Enter your screen-lock PIN to continue.'),
                style: TextStyle(fontSize: 12.5, color: t.ink2)),
            const SizedBox(height: 20),
            SizedBox(width: 220, child: TextField(
              controller: _pin, obscureText: true, autofocus: true,
              keyboardType: TextInputType.number, maxLength: 12, textAlign: TextAlign.center,
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(labelText: 'PIN', counterText: '', errorText: _error),
            )),
            const SizedBox(height: 14),
            ElevatedButton(onPressed: _submit, child: Text(context.tr('UNLOCK'))),
            if (widget.app.biometricUnlock) ...[
              const SizedBox(height: 10),
              TextButton.icon(onPressed: () => widget.app.unlockWithBiometric(),
                  icon: const Icon(Icons.fingerprint_rounded, size: 28),
                  label: Text(context.tr('USE FINGERPRINT / FACE'))),
            ],
          ]),
        ),
      ),
    );
  }
}
