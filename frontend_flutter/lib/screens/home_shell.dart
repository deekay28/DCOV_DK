import 'package:flutter/material.dart';
import '../services/app_state.dart';
import '../l10n/strings.dart';
import '../theme/dcov_theme.dart';
import '../widgets/app_logo.dart';
import 'analytics_screen.dart';
import 'catalog_screen.dart';
import 'dashboard_screen.dart';
import 'home_screen.dart';
import 'history_screen.dart';
import 'import_screen.dart';
import 'inspections_screen.dart';
import 'local_users_screen.dart';
import 'login_screen.dart';
import 'notifications_screen.dart';
import 'reports_screen.dart';
import 'settings_screen.dart';
import 'user_management_screen.dart';
import 'verify_screen.dart';

class HomeShell extends StatefulWidget {
  final AppState app;
  const HomeShell({super.key, required this.app});
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  // Tabs: 0 Home, 1 Verify, 2 Catalogue, 3 History, 4 Insights.
  int _tab = 0;
  String _pendingMarking = '';
  VerifyStart _pendingStart = VerifyStart.none;
  int _verifySeed = 0;

  static const _dest = [
    (Icons.space_dashboard_outlined, Icons.space_dashboard_rounded, 'Home'),
    (Icons.center_focus_weak_outlined, Icons.center_focus_strong_rounded, 'Check'),
    (Icons.manage_search_outlined, Icons.manage_search_rounded, 'Catalogue'),
    (Icons.history_outlined, Icons.history_rounded, 'History'),
    (Icons.insights_outlined, Icons.insights_rounded, 'Insights'),
  ];

  void _openInVerify(String marking) {
    setState(() {
      _pendingMarking = marking; _pendingStart = VerifyStart.none; _verifySeed++; _tab = 1;
    });
  }

  void _startVerify(VerifyStart start) {
    setState(() { _pendingMarking = ''; _pendingStart = start; _verifySeed++; _tab = 1; });
  }

  Future<void> _openLogin() async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => LoginScreen(app: widget.app, onSkip: () => Navigator.pop(context)),
      fullscreenDialog: true,
    ));
  }

  Future<void> _openSettings() async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => SettingsScreen(app: widget.app),
    ));
  }

  void _openAccount() {
    final app = widget.app;
    if (!app.isLoggedIn && app.isLocalSignedIn) {
      showModalBottomSheet(context: context, isScrollControlled: true,
          builder: (_) => LocalAccountSheet(app: app));
    } else if (app.isLoggedIn) {
      // isScrollControlled: the sheet re-measures against the window on
      // resize instead of keeping a height fixed when it first opened.
      showModalBottomSheet(context: context, isScrollControlled: true,
          builder: (_) => _AccountSheet(app: app));
    } else {
      _openLogin();
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final app = widget.app;
    final width = MediaQuery.of(context).size.width;
    final wide = width >= 840;
    final screens = [
      HomeScreen(app: app, onStart: _startVerify, onOpen: _openInVerify,
          onTab: (i) => setState(() => _tab = i)),
      VerifyScreen(key: ValueKey('verify-$_verifySeed'), app: app,
          initialMarking: _pendingMarking, start: _pendingStart),
      CatalogScreen(app: app, onOpen: _openInVerify),
      HistoryScreen(app: app, onOpen: _openInVerify),
      DashboardScreen(app: app),
    ];

    // IndexedStack keeps every tab's state; each tab fades in when shown.
    final body = ListenableBuilder(listenable: app, builder: (_, __) => IndexedStack(
      index: _tab,
      children: [
        for (var i = 0; i < screens.length; i++) AnimatedOpacity(
          opacity: i == _tab ? 1 : 0,
          duration: Duration(milliseconds: i == _tab ? 240 : 0),
          curve: Curves.easeOut,
          child: screens[i]),
      ],
    ));

    final appBar = AppBar(
      titleSpacing: wide ? 20 : 16,
      title: Row(children: [
        if (!wide) ...[AppLogo(size: _tab == 0 ? 40 : 32), const SizedBox(width: 10)],
        Flexible(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft,
            child: Text(_tab == 0 ? 'Trishakti Kavach' : context.tr(_dest[_tab].$3), maxLines: 1,
                style: TextStyle(fontSize: _tab == 0 ? 22 : 20, fontWeight: FontWeight.w900))),
          if (_tab == 0) Text('\u0924\u094d\u0930\u093f\u0936\u0915\u094d\u0924\u093f \u0915\u0935\u091a \u00b7 Origin verification', maxLines: 1, overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, color: t.ink2, fontWeight: FontWeight.w500)),
        ])),
      ]),
      actions: [
        _StatusChip(online: app.online, pending: app.pendingSyncCount,
            source: width >= 600 ? app.catalog.source : null),
        const SizedBox(width: 4),
        if (width >= 480 || app.unreadNotificationCount > 0) IconButton(
          tooltip: context.tr('Notifications'),
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => NotificationsScreen(app: app))),
          icon: Badge(
            isLabelVisible: app.unreadNotificationCount > 0,
            label: Text('${app.unreadNotificationCount}'),
            backgroundColor: DcovColors.forBanner('RED', Theme.of(context).brightness),
            child: const Icon(Icons.notifications_none_rounded)),
        ),
        if (width >= 480) IconButton(
          icon: const Icon(Icons.settings_outlined),
          tooltip: 'Settings',
          onPressed: _openSettings,
        ),
        IconButton(
          tooltip: app.isLoggedIn
              ? app.session!.username
              : app.isLocalSignedIn ? '${app.localUser!.username} (this device)' : 'Sign in',
          onPressed: _openAccount,
          icon: CircleAvatar(
            radius: 15,
            backgroundColor: t.accent.withValues(alpha: 0.15),
            child: Icon(app.isLoggedIn || app.isLocalSignedIn
                ? Icons.person_rounded : Icons.person_outline_rounded, size: 18, color: t.accent)),
        ),
        if (width >= 600) IconButton(
          tooltip: 'Light / dark',
          icon: Icon(Theme.of(context).brightness == Brightness.dark
              ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
          onPressed: () => app.setThemeMode(
              Theme.of(context).brightness == Brightness.dark ? 'light' : 'dark'),
        ),
        const SizedBox(width: 6),
      ],
    );

    if (wide) {
      return Scaffold(
        appBar: appBar,
        body: Row(children: [
          NavigationRail(
            extended: width >= 1200,
            minExtendedWidth: 210,
            selectedIndex: _tab,
            onDestinationSelected: (i) => setState(() => _tab = i),
            labelType: width >= 1200 ? NavigationRailLabelType.none : NavigationRailLabelType.all,
            leading: Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 16),
              child: Column(children: [
                const AppLogo(size: 56),
                if (width >= 1200) ...[
                  const SizedBox(height: 8),
                  Text('Trishakti\nKavach', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16, height: 1.15, color: t.ink)),
                ],
                const SizedBox(height: 14),
                FloatingActionButton(
                  heroTag: 'rail-scan', elevation: 0,
                  backgroundColor: t.accent, foregroundColor: Colors.white,
                  tooltip: 'Scan code',
                  onPressed: () => _startVerify(VerifyStart.scan),
                  child: const Icon(Icons.qr_code_scanner_rounded)),
              ]),
            ),
            destinations: [
              for (final d in _dest) NavigationRailDestination(
                  icon: Icon(d.$1), selectedIcon: Icon(d.$2), label: Text(context.tr(d.$3))),
            ],
          ),
          VerticalDivider(width: 1, color: t.rule),
          Expanded(child: Align(alignment: Alignment.topCenter,
              child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1180), child: body))),
        ]),
      );
    }

    return Scaffold(
      appBar: appBar,
      body: body,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        destinations: [
          for (final d in _dest) NavigationDestination(
              icon: Icon(d.$1), selectedIcon: Icon(d.$2), label: context.tr(d.$3)),
        ],
      ),
    );
  }
}

/// Compact connection status: a coloured dot plus ONLINE / OFFLINE.
class _StatusChip extends StatelessWidget {
  final bool online;
  final int pending;
  final String? source;
  const _StatusChip({required this.online, required this.pending, this.source});

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final b = Theme.of(context).brightness;
    final dot = online ? DcovColors.forBanner('GREEN', b) : t.silk;
    final extra = [
      if (pending > 0) '$pending pending',
      if (source != null) source == 'bundled' ? 'DB bundled'
          : source == 'device_import' ? 'DB imported' : 'DB synced',
    ];
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: t.panel, borderRadius: BorderRadius.circular(999),
          border: Border.all(color: t.rule)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (online)
          Container(width: 8, height: 8,
              decoration: BoxDecoration(color: dot, shape: BoxShape.circle,
                  boxShadow: [BoxShadow(color: dot.withValues(alpha: 0.6), blurRadius: 6)]))
        else
          Icon(Icons.check_circle_rounded, size: 16, color: DcovColors.forBanner('GREEN', b)),
        const SizedBox(width: 6),
        Text([context.tr(online ? 'Online' : 'Offline ready'), ...extra].join(' · '),
            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700,
                color: t.ink)),
      ]),
    );
  }
}

class _AccountSheet extends StatelessWidget {
  final AppState app;
  const _AccountSheet({required this.app});
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final s = app.session!;
    return SafeArea(child: SingleChildScrollView(child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(s.username, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
        Text(s.role.toUpperCase(), style: TextStyle(fontFamily: 'RobotoMono', fontSize: 11,
            letterSpacing: 1.4, color: t.silk)),
        const SizedBox(height: 6),
        Text('Server: ${app.store.baseUrl}', style: TextStyle(fontSize: 12, color: t.ink2)),
        if (app.pendingSyncCount > 0)
          Padding(padding: const EdgeInsets.only(top: 6),
              child: Text('${app.pendingSyncCount} scan(s) waiting to sync',
                  style: TextStyle(fontSize: 12, color: DcovColors.forBanner('YELLOW', Theme.of(context).brightness)))),
        const SizedBox(height: 16),
        if (const {'administrator', 'database_manager'}.contains(s.role)) ...[
          OutlinedButton.icon(
            onPressed: () {
              Navigator.pop(context);
              Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => ImportScreen(app: app)));
            },
            icon: const Icon(Icons.upload_file_outlined, size: 18),
            label: const Text('IMPORT DATABASE'),
          ),
          const SizedBox(height: 8),
        ],
        if (s.role == 'administrator') ...[
          OutlinedButton.icon(
            onPressed: () {
              Navigator.pop(context);
              Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => UserManagementScreen(app: app)));
            },
            icon: const Icon(Icons.people_outline, size: 18),
            label: const Text('USERS'),
          ),
          const SizedBox(height: 8),
        ],
        OutlinedButton.icon(
          onPressed: () {
            Navigator.pop(context);
            Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => AnalyticsScreen(app: app)));
          },
          icon: const Icon(Icons.insights_outlined, size: 18),
          label: const Text('ANALYTICS'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () {
            Navigator.pop(context);
            Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => InspectionsScreen(app: app)));
          },
          icon: const Icon(Icons.assignment_outlined, size: 18),
          label: const Text('INSPECTIONS'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () {
            Navigator.pop(context);
            Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => ReportsScreen(app: app)));
          },
          icon: const Icon(Icons.description_outlined, size: 18),
          label: const Text('REPORTS'),
        ),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: OutlinedButton(
              onPressed: () {
                Navigator.pop(context);
                Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => SettingsScreen(app: app)));
              },
              child: const Text('SETTINGS'))),
          const SizedBox(width: 8),
          Expanded(child: OutlinedButton(onPressed: () { app.logout(); Navigator.pop(context); },
              child: const Text('SIGN OUT'))),
        ]),
      ]),
    )));
  }
}
