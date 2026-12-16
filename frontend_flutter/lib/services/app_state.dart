import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import '../models/models.dart';
import 'api_client.dart';
import 'catalog_import.dart';
import 'catalog_service.dart';
import 'local_accounts.dart';
import 'local_store.dart';
import 'marking.dart';
import 'matching.dart';
import 'component_photo_check.dart';
import 'visual_match.dart';
import 'online_lookup.dart';
import '../widgets/app_logo.dart';
import 'app_icon.dart';
import 'biometric.dart';
import 'local_inspections.dart';

/// Where a result came from - shown on every result so a field user never
/// mistakes a device-only check for a centrally recorded one.
class ScanStatus {
  /// The server ran the cascade on its live catalogue and stored the record.
  static const onlineVerified = 'online_verified';
  /// Verdict computed on this device; queued, will be recorded on the server
  /// at the next sync.
  static const pendingSync = 'pending_sync';
  /// Not signed in: device-only result, never recorded centrally.
  static const localOnly = 'local_only';
}

class VerifyOutcome {
  final MatchResult match;
  /// The verdict computed on this device from its catalogue copy.
  final Verdict localVerdict;
  /// The server's verdict, when the scan was recorded online.
  final Verdict? serverVerdict;
  final int elapsedMs;
  final HistoryEntry entry;
  /// Anti-remark findings from the package's other marking lines. Empty for
  /// typed/barcode entries that carry only the part number.
  final MarkingAnalysis marking;
  final String status;
  final String scanId;
  final String clientUuid;
  final String operator;
  final DateTime at;
  /// Server-side notes (replay notice etc.) and any disagreement note.
  final List<String> serverNotes;
  /// A previous scan of the same marking in the last 10 minutes, if any.
  final HistoryEntry? repeatOf;
  final String syncError;
  VerifyOutcome(this.match, this.localVerdict, this.elapsedMs, this.entry, {
    MarkingAnalysis? marking, this.serverVerdict, this.status = ScanStatus.localOnly,
    this.scanId = '', this.clientUuid = '', this.operator = '', DateTime? at,
    this.serverNotes = const [], this.repeatOf, this.syncError = '',
  })  : marking = marking ?? MarkingAnalysis(),
        at = at ?? DateTime.now();

  /// What the result screen shows: the server's verdict when there is one
  /// (authoritative - live catalogue), otherwise the device's.
  Verdict get verdict => serverVerdict ?? localVerdict;
}

/// Single source of truth for the running app. Deliberately a plain
/// ChangeNotifier consumed via ListenableBuilder rather than a state
/// management package - the app's state shape is small enough that a
/// dependency isn't buying anything.
class AppState extends ChangeNotifier {
  final LocalStore store;
  final CatalogService catalog = CatalogService();
  late DcovApiClient api;
  final ComponentMatcher _matcher = ComponentMatcher();
  final _uuid = const Uuid();

  Session? session;

  /// Offline (device-only) account in use when there is no server session.
  /// See local_accounts.dart for what this does and does not protect.
  LocalUser? localUser;
  late final LocalAccounts localAccounts = LocalAccounts(store.readSecret, store.writeSecret);
  static const _kLocalSession = 'dcov.local_session.v1';
  /// True only when the backend actually answered /health recently - not
  /// merely "the phone has Wi-Fi". Every screen that calls the API keys off
  /// this; a phone on Wi-Fi with the server down is OFFLINE for our purposes.
  bool online = false;
  /// The OS reports some network interface up.
  bool networkUp = false;
  DateTime? lastServerContact;
  String serverStatusDetail = '';
  bool booting = true;
  Timer? _healthTimer;
  bool _syncing = false;
  String themeMode = 'system';
  /// Theme colour (ARGB, 0 = default azure), card tint (0 = plain) and how
  /// Home tiles are coloured ('colourful' or 'theme').
  int themeAccent = 0;
  int themeCardTint = 0;
  String tileStyle = 'colourful';
  bool presentationMode = false;
  /// Launcher icon: 'default' (main) or 'alt' (second icon).
  String appIcon = 'default';
  /// 'en' or 'hi'.
  String language = 'en';
  final List<HistoryEntry> history = [];
  String? lastError;
  final List<AppNotification> notifications = [];
  final Set<String> _notifiedUnknownMarkings = {};

  // The inspection new scans are attributed to, if any. Verify still works
  // exactly the same with no active inspection - this is purely additive
  // metadata threaded onto api.scan()'s inspection_id, for whoever wants to
  // group a teardown's scans under one inspection record and sign off on
  // them together (see inspections_screen.dart).
  String? activeInspectionId;
  String? activeInspectionNumber;

  // --------------------------------------------------------- screen lock -- //
  // Deliberately a *local* lock, not a forced server re-authentication -
  // see the comment on LocalStore.appLockPin for why: this has to work with
  // zero network, or it strands a field user at the exact moment they're
  // most likely to be out of signal. The server session/token is untouched
  // by locking; this only blocks the UI until the local PIN is re-entered.
  bool locked = false;
  Timer? _lockTimer;

  bool get appLockEnabled => _appLockPinCache != null;
  String? _appLockPinCache;
  int get autoLockMinutes => store.autoLockMinutes;

  Future<void> _loadAppLockState() async {
    _appLockPinCache = await store.appLockPin();
  }

  Future<void> setAppLockPin(String pin) async {
    await store.setAppLockPin(pin);
    _appLockPinCache = pin;
    _armInactivityTimer();
    notifyListeners();
  }

  Future<void> disableAppLock() async {
    await store.setAppLockPin(null);
    _appLockPinCache = null;
    _lockTimer?.cancel();
    notifyListeners();
  }

  Future<void> setAutoLockMinutes(int minutes) async {
    await store.setAutoLockMinutes(minutes);
    _armInactivityTimer();
    notifyListeners();
  }

  /// Called from the root activity gate (see main.dart) on any pointer
  /// event, and from anywhere else that counts as "the user is still here"
  /// (e.g. a completed scan). A no-op while already locked or app-lock
  /// isn't configured, so this is safe to call unconditionally and often.
  void recordActivity() {
    if (locked || !appLockEnabled) return;
    _armInactivityTimer();
  }

  void _armInactivityTimer() {
    _lockTimer?.cancel();
    if (!appLockEnabled || autoLockMinutes <= 0) return;
    _lockTimer = Timer(Duration(minutes: autoLockMinutes), _lock);
  }

  void _lock() {
    if (!appLockEnabled) return; // never lock with no way to unlock again
    locked = true;
    notifyListeners();
  }

  /// True/false, not a throw - a wrong screen-lock PIN is an expected,
  /// frequent event (fat fingers), not an exceptional one.
  /// Fingerprint/face unlock of the screen lock (the PIN still works).
  bool get biometricUnlock => store.biometricUnlock;

  Future<void> setBiometricUnlock(bool on) async {
    await store.setBiometricUnlock(on);
    notifyListeners();
  }

  Future<bool> unlockWithBiometric() async {
    if (!locked || !store.biometricUnlock) return false;
    if (!await BiometricService.authenticate('Unlock Trishakti Kavach')) return false;
    locked = false;
    _armInactivityTimer();
    notifyListeners();
    return true;
  }

  bool get tourDone => store.tourDone;

  Future<void> setTourDone(bool done) async {
    await store.setTourDone(done);
    notifyListeners();
  }

  bool tryUnlock(String pin) {
    if (_appLockPinCache != null && pin == _appLockPinCache) {
      locked = false;
      _armInactivityTimer();
      notifyListeners();
      return true;
    }
    return false;
  }

  AppState(this.store) {
    api = DcovApiClient(baseUrl: store.baseUrl);
    themeMode = store.themeMode;
    themeAccent = store.themeAccent;
    unawaited(_thumbDir());
    themeCardTint = store.themeCardTint;
    tileStyle = store.tileStyle;
    presentationMode = store.presentationMode;
    language = store.language;
    localInspections.addAll(LocalInspection.decodeList(store.localInspectionsJson));
  }

  /// Signed in = holding a session that can still be renewed. An expired
  /// *access* token is not a sign-out: it is refreshed (ensureFreshToken).
  /// Treating it as one used to stop offline scans being queued at all once
  /// 30 minutes had passed since sign-in.
  bool get isLoggedIn => session != null;

  Future<void> boot() async {
    booting = true;
    notifyListeners();
    appIcon = await AppIconService.current();
    AppLogo.selected.value = appIcon;
    await catalog.loadBundled();
    await catalog.loadCached(); // last server catalogue, if this device has one
    history
      ..clear()
      ..addAll(store.loadHistory());
    notifications
      ..clear()
      ..addAll(store.loadNotifications());
    try {
      session = await store.loadSession();
    } catch (_) {
      session = null; // unreadable secure storage (e.g. restored backup): sign in again
    }
    if (session != null) api.accessToken = session!.accessToken;
    await localAccounts.load();
    try {
      final raw = await store.readSecret(_kLocalSession);
      final u = raw == null ? null : LocalUser.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      final rec = u == null ? null : localAccounts.find(u.username);
      // The account may have been disabled or deleted since this session began.
      localUser = (rec != null && !rec.disabled)
          ? LocalUser(rec.username, rec.role, mustChangePassword: rec.mustChangePassword)
          : null;
    } catch (_) {
      localUser = null;
    }
    await _loadAppLockState();
    _armInactivityTimer();
    makerKb.makers.addAll((await MakerKb.loadAsset()).makers);
    useComponentKb(await ComponentKb.loadAsset());

    try {
      Connectivity().onConnectivityChanged.listen((results) {
        networkUp = !results.contains(ConnectivityResult.none);
        unawaited(checkServer());
      });
      final results = await Connectivity().checkConnectivity();
      networkUp = !results.contains(ConnectivityResult.none);
    } catch (_) {
      networkUp = true; // plugin unavailable on this platform: just probe
    }
    booting = false;
    notifyListeners();
    // Probe after first frame; never block start-up on the network.
    unawaited(checkServer());
    _healthTimer = Timer.periodic(const Duration(seconds: 30), (_) => checkServer());
  }

  /// Probes the backend. Transitions to reachable trigger a catalogue sync
  /// and a flush of the offline queue; the access token is renewed shortly
  /// before it expires so screens calling the API directly keep working.
  Future<void> checkServer() async {
    final was = online;
    if (!store.hasBaseUrl) {
      online = false;
      serverStatusDetail = 'No server address set (Settings).';
    } else if (!networkUp) {
      online = false;
      serverStatusDetail = 'No network connection.';
    } else {
      try {
        await api.health();
        online = true;
        lastServerContact = DateTime.now();
        serverStatusDetail = 'Server reachable.';
      } catch (e) {
        online = false;
        serverStatusDetail = 'Server not reachable at ${store.baseUrl}.';
      }
    }
    if (online != was) notifyListeners();
    if (online) {
      if (session != null &&
          session!.expiresAt.difference(DateTime.now()) < const Duration(minutes: 3)) {
        await ensureFreshToken();
      }
      if (!was && isLoggedIn) await _onCameOnline();
    }
  }

  /// Renews the access token with the refresh token when it is expired or
  /// about to be. Returns false if the session can no longer be renewed (the
  /// user must sign in again - queued scans are kept for them).
  Future<bool> ensureFreshToken() async {
    final s = session;
    if (s == null) return false;
    if (s.expiresAt.difference(DateTime.now()) > const Duration(minutes: 2)) return true;
    if (!online) return false;
    try {
      final next = await api.refresh(s);
      session = next;
      await store.saveSession(next);
      notifyListeners();
      return true;
    } on ApiException catch (e) {
      if (e.statusCode == 401) {
        session = null;
        api.accessToken = null;
        await store.clearSession();
        final n = pendingSyncCount;
        pushNotification(level: 'warning', title: 'Signed out - session expired',
            body: n > 0 ? 'Sign in again to upload $n scan(s) waiting on this device.'
                        : 'Sign in again to record scans centrally.',
            route: 'settings');
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<void> _onCameOnline() async {
    if (isLoggedIn) {
      await _trySyncCatalog();
      await flushPendingScans();
    }
  }

  Future<void> _trySyncCatalog() async {
    try {
      if (!await ensureFreshToken()) return;
      final before = catalog.counts['total'] ?? 0;
      final wasDeviceImport = catalog.source == 'device_import';
      final n = await catalog.refreshFromServer(api);
      if (n > 0 && wasDeviceImport) {
        pushNotification(level: 'warning', title: 'Server catalogue now in use',
            body: 'The catalogue imported on this device was replaced by the server\'s '
                '($n components). The server is authoritative when signed in.',
            route: 'dashboard');
      }
      lastError = null;
      if (n > 0) {
        // Row-count changed is a coarse proxy for "the catalogue changed" -
        // there's no client-side db_revision tracking to compare against
        // yet, so this can miss a same-count edit (e.g. one component's
        // origin flipped, nothing added or removed) and can't distinguish
        // growth from a wholesale reimport. Good enough to prompt "you may
        // want to know the catalogue moved"; not a precise diff.
        if (before != 0 && n != before) {
          pushNotification(level: 'info', title: 'Database updated',
              body: '$before \u2192 $n components synced from the server.',
              route: 'dashboard');
        }
        notifyListeners();
      }
    } catch (e) {
      // Non-fatal: keep serving the cached/bundled catalogue offline.
      lastError = 'Catalogue refresh failed: $e';
    }
  }

  /// "UPDATE CATALOGUE NOW" in Settings. The automatic sync on sign-in /
  /// reconnect is silent, so the first device test reported "no option of
  /// updating the catalogue" - this makes the update visible and explains
  /// why it cannot happen while signed out.
  Future<String> updateCatalogueNow() async {
    if (!isLoggedIn) {
      return 'NOT UPDATED - sign in to a DCOV server first. The catalogue is maintained '
          'on the server (admin: Import); the app downloads it from there.';
    }
    try {
      if (!await ensureFreshToken()) {
        return 'NOT UPDATED - session expired. Sign in again.';
      }
      final n = await catalog.refreshFromServer(api);
      lastError = null;
      notifyListeners();
      return n > 0
          ? 'CATALOGUE UPDATED - $n components downloaded from the server and saved for offline use.'
          : 'NOT UPDATED - the server returned an empty catalogue; keeping the current one.';
    } catch (e) {
      return 'UPDATE FAILED - $e. Keeping the current catalogue.';
    }
  }

  // ------------------------------------------- offline accounts & import -- //
  /// Who scans are attributed to: the server user if signed in, else the
  /// offline account, else nobody (anonymous offline use).
  String get currentOperator => session?.username ?? localUser?.username ?? '';
  bool get isLocalSignedIn => session == null && localUser != null;
  String get currentRole => session?.role ?? localUser?.role ?? '';
  bool get canImportOnDevice =>
      const {'administrator', 'database_manager'}.contains(currentRole);
  bool get canManageLocalUsers => localUser?.canManageUsers ?? false;

  Future<void> _persistLocalUser() =>
      store.writeSecret(_kLocalSession, localUser == null ? null : jsonEncode(localUser!.toJson()));

  Future<LocalUser> localSignIn(String username, String password) async {
    final u = await localAccounts.authenticate(username, password);
    localUser = u;
    await _persistLocalUser();
    recordActivity();
    notifyListeners();
    return u;
  }

  /// First run with no server: creates the device's first administrator.
  Future<LocalUser> createFirstLocalAdmin(String username, String password) async {
    if (localAccounts.hasAccounts) {
      throw LocalAuthException('This device already has offline accounts - sign in instead.');
    }
    await localAccounts.create(username, password, 'administrator');
    return localSignIn(username, password);
  }

  Future<void> changeLocalPassword(String current, String next) async {
    final u = localUser;
    if (u == null) throw LocalAuthException('Not signed in on this device.');
    await localAccounts.changePassword(u.username, current, next);
    localUser = LocalUser(u.username, u.role);
    await _persistLocalUser();
    notifyListeners();
  }

  Future<void> localSignOut() async {
    localUser = null;
    await _persistLocalUser();
    notifyListeners();
  }

  /// Refreshes [localUser] after an admin edits accounts (role, disable).
  Future<void> refreshLocalUser() async {
    final u = localUser;
    if (u == null) return;
    final rec = localAccounts.find(u.username);
    localUser = (rec == null || rec.disabled)
        ? null
        : LocalUser(rec.username, rec.role, mustChangePassword: rec.mustChangePassword);
    await _persistLocalUser();
    notifyListeners();
  }

  Future<ImportPreview> previewDeviceImport(String filename, List<int> bytes) {
    if (!canImportOnDevice) {
      throw LocalAuthException('Only an administrator or database manager can import a catalogue.');
    }
    final current = catalog.index.rows.map((r) => Map<String, dynamic>.from(r)).toList();
    return compute(_previewEntry, (filename, bytes, current));
  }

  Future<void> applyDeviceImport(ImportPreview p, {required bool replace}) async {
    if (!canImportOnDevice) {
      throw LocalAuthException('Only an administrator or database manager can import a catalogue.');
    }
    final rows = p.resultRows(catalog.index.rows, replace: replace);
    final info = <String, dynamic>{
      'filename': p.filename, 'sha256': p.sha256, 'format': p.format,
      'mode': replace ? 'replace' : 'merge', 'by': currentOperator,
      'new': p.newCount, 'updated': p.updatedCount, 'unchanged': p.unchangedCount,
      'rejected': p.errors.map((e) => e.row).toSet().length,
      'origin_flips': p.originFlips.length,
      'removed': replace ? p.missingFromFile : 0,
    };
    await catalog.applyDeviceImport(rows, info);
    pushNotification(level: 'info', title: 'Catalogue imported on this device',
        body: '${p.filename}: ${rows.length} components now active '
            '(${p.newCount} new, ${p.updatedCount} updated'
            '${replace && p.missingFromFile > 0 ? ', ${p.missingFromFile} removed' : ''}).',
        route: 'dashboard');
    notifyListeners();
  }

  Future<void> undoDeviceImport() async {
    if (!canImportOnDevice) {
      throw LocalAuthException('Only an administrator or database manager can undo an import.');
    }
    await catalog.rollbackDeviceImport(currentOperator);
    pushNotification(level: 'info', title: 'Catalogue import undone',
        body: '${catalog.count} components active (${catalog.source}).', route: 'dashboard');
    notifyListeners();
  }

  // -------------------------------------------------------- notifications -- //
  int get unreadNotificationCount => notifications.where((n) => !n.read).length;

  void pushNotification({
    required String level, required String title, String body = '', String route = '',
  }) {
    notifications.insert(0, AppNotification(
      id: _uuid.v4(), at: DateTime.now(), level: level, title: title, body: body, route: route,
    ));
    if (notifications.length > 100) notifications.removeRange(100, notifications.length);
    store.saveNotifications(notifications);
    notifyListeners();
  }

  void markNotificationRead(String id) {
    AppNotification? target;
    for (final n in notifications) {
      if (n.id == id) { target = n; break; }
    }
    if (target == null || target.read) return;
    target.read = true;
    store.saveNotifications(notifications);
    notifyListeners();
  }

  void markAllNotificationsRead() {
    if (notifications.every((n) => n.read)) return;
    for (final n in notifications) {
      n.read = true;
    }
    store.saveNotifications(notifications);
    notifyListeners();
  }

  void clearNotifications() {
    notifications.clear();
    store.saveNotifications(notifications);
    notifyListeners();
  }

  // ------------------------------------------------------------- auth -- //
  Future<void> login(String username, String password) async {
    final s = await api.login(username, password, store.deviceId);
    session = s;
    await store.saveSession(s);
    online = true;
    lastServerContact = DateTime.now();
    unawaited(_trySyncCatalog());
    unawaited(flushPendingScans());
    notifyListeners();
  }

  Future<void> logout() async {
    await api.logout();
    session = null;
    api.accessToken = null;
    await store.clearSession();
    // A PIN is meaningless without a session to unlock, and leaving it
    // enrolled would let the *next* person to open the app on this device
    // see "sign in with PIN for <departed user>" - clear it on sign-out.
    await store.setPinUsername(null);
    // Same reasoning: an active inspection is tied to whoever created it -
    // the next person to sign in on this device should not silently start
    // attributing scans to a departed inspector's open inspection.
    activeInspectionId = null;
    activeInspectionNumber = null;
    notifyListeners();
  }

  /// Whether this device can offer a PIN quick-login for the given username
  /// (i.e. a PIN was previously enrolled here and nobody has signed out
  /// since). Does not by itself prove the server will still accept it - the
  /// server is the source of truth for trusted_device_ids; this is purely a
  /// "should the login screen show the PIN field" hint.
  String? get pinEnrolledUsername => store.pinUsername;

  /// Enrolls a PIN for quick unlock on this device. Requires an active
  /// password-authenticated session - see api.setPin's doc comment.
  Future<void> setupPin(String pin) async {
    if (!isLoggedIn) {
      throw StateError('Sign in with your password before setting up a PIN.');
    }
    await api.setPin(pin);
    await store.setPinUsername(session!.username);
    notifyListeners();
  }

  Future<void> disablePin() async {
    await store.setPinUsername(null);
    notifyListeners();
  }

  Future<void> loginWithPin(String username, String pin) async {
    try {
      final s = await api.loginPin(username, pin, store.deviceId);
      session = s;
      await store.saveSession(s);
      unawaited(_trySyncCatalog());
      unawaited(flushPendingScans());
      notifyListeners();
    } on ApiException catch (e) {
      if (e.statusCode == 401) {
        // Either the PIN was wrong, or the server no longer trusts this
        // device for this user (e.g. an admin reset their account). Either
        // way, offering PIN login again would just repeat the same failure -
        // fall back to full password login on the next attempt.
        await store.setPinUsername(null);
      }
      rethrow;
    }
  }

  /// Normalises what a user typically types ("192.168.1.20:8000") into a
  /// usable URL. Returns null if it cannot be one.
  static String? normaliseServerUrl(String input) {
    var u = input.trim();
    if (u.isEmpty) return '';
    if (!u.startsWith('http://') && !u.startsWith('https://')) u = 'http://$u';
    while (u.endsWith('/')) {
      u = u.substring(0, u.length - 1);
    }
    if (u.endsWith('/api/v1')) u = u.substring(0, u.length - 7);
    final parsed = Uri.tryParse(u);
    if (parsed == null || parsed.host.isEmpty) return null;
    return u;
  }

  Future<void> setBaseUrl(String url) async {
    final clean = normaliseServerUrl(url) ?? url.trim();
    await store.setBaseUrl(clean);
    api.baseUrl = clean;
    notifyListeners();
    unawaited(checkServer());
  }

  /// "Test connection" in Settings: probes [url] without saving it.
  Future<String> testServer(String url) async {
    final clean = normaliseServerUrl(url);
    if (clean == null || clean.isEmpty) return 'CONNECTION FAILED - not a valid address.';
    final probe = DcovApiClient(baseUrl: clean);
    try {
      final h = await probe.health(within: const Duration(seconds: 6));
      final rows = (h['index'] as Map?)?['rows'];
      return 'CONNECTED - DCOV ${h['version'] ?? ''} answering'
          '${rows != null ? ', $rows components in its catalogue' : ''}.';
    } catch (e) {
      return 'CONNECTION FAILED - no answer from $clean. Same Wi-Fi as the server? Server started with '
          'run_lan_server? Firewall allowing the port? ($e)';
    } finally {
      probe.close();
    }
  }

  Future<void> changePassword(String current, String next) async {
    await api.changePassword(current, next);
    final s = session;
    if (s != null) {
      session = Session(userId: s.userId, username: s.username, role: s.role,
          accessToken: s.accessToken, refreshToken: s.refreshToken,
          expiresAt: s.expiresAt, mustChangePassword: false);
      await store.saveSession(session!);
    }
    notifyListeners();
  }

  Future<void> setThemeColours({int? accent, int? cardTint, String? tiles}) async {
    if (accent != null) {
      themeAccent = accent;
      await store.setThemeAccent(accent);
    }
    if (cardTint != null) {
      themeCardTint = cardTint;
      await store.setThemeCardTint(cardTint);
    }
    if (tiles != null) {
      tileStyle = tiles;
      await store.setTileStyle(tiles);
    }
    notifyListeners();
  }

  Future<void> setThemeMode(String mode) async {
    themeMode = mode;
    await store.setThemeMode(mode);
    notifyListeners();
  }

  /// Switches the launcher icon (Android). Some launchers take a few
  /// seconds to show the new icon; a few close the app once.
  Future<void> setAppIcon(String variant) async {
    await AppIconService.set(variant);
    appIcon = variant;
    AppLogo.selected.value = variant;
    notifyListeners();
  }

  Future<void> setLanguage(String lang) async {
    language = lang;
    await store.setLanguage(lang);
    notifyListeners();
  }

  /// Presentation mode: larger text for demos on a TV, projector or laptop.
  Future<void> setPresentationMode(bool on) async {
    presentationMode = on;
    await store.setPresentationMode(on);
    notifyListeners();
  }

  // ------------------------------------------------------------ verify -- //
  /// Runs the identical offline cascade used by the backend, then - when
  /// signed in and the server is reachable - records the scan on the server
  /// and shows the server's verdict (live catalogue, authoritative). Offline,
  /// the device verdict is shown, clearly marked PENDING SYNC, and the scan is
  /// queued with its capture time and evidence for upload later.
  Future<VerifyOutcome> verify(String raw, {String mode = 'manual', String ocrText = '',
      String imageRef = '', String symbology = ''}) async {
    recordActivity();
    final sw = Stopwatch()..start();
    final at = DateTime.now();
    final match = _matcher.match(raw, catalog.index);
    final c = match.component;
    // Same check the server runs (backend/app/services/marking.py), so the
    // offline verdict matches the online one for the same marking.
    final marking = analyseMarking(ocrText.isNotEmpty ? ocrText : raw,
        manufacturer: c?['manufacturer']?.toString(),
        partKey: (c?['chip_number']?.toString().isNotEmpty ?? false)
            ? c!['chip_number'].toString() : c?['part_number']?.toString(),
        catalogueIsChinese: c?['is_chinese']?.toString());
    final local = applyMarkingToVerdict(verdictFor(c, match.score, match.method), marking);

    // Repeated scan of the same marking: flagged, never silently merged -
    // a second identical part on the same board is a legitimate new scan.
    HistoryEntry? repeatOf;
    for (final h in history) {
      if (at.difference(h.at) > const Duration(minutes: 10)) break;
      if (h.normalized.isNotEmpty && h.normalized == match.normalizedInput) {
        repeatOf = h;
        break;
      }
    }

    final clientUuid = _uuid.v4();
    final operator = currentOperator;
    var status = ScanStatus.localOnly;
    Verdict? serverVerdict;
    var scanId = '';
    var syncError = '';
    final serverNotes = <String>[];
    final payload = <String, dynamic>{
      'client_uuid': clientUuid, 'input_mode': mode, 'raw_input': raw,
      'ocr_text': ocrText, 'device_id': store.deviceId,
      'scanned_at': at.toUtc().toIso8601String(),
      if (_serverInspectionId != null) 'inspection_id': _serverInspectionId,
      if (imageRef.isNotEmpty) 'image_ref': imageRef,
      if (symbology.isNotEmpty) 'barcode_symbology': symbology,
      'operator': operator,
    };

    if (session != null) {
      if (online && await ensureFreshToken()) {
        try {
          final res = await api.scan(
            clientUuid: clientUuid, inputMode: mode, rawInput: raw, ocrText: ocrText,
            deviceId: store.deviceId, inspectionId: _serverInspectionId,
            imageRef: imageRef, barcodeSymbology: symbology,
            scannedAt: at.toUtc().toIso8601String());
          serverVerdict = Verdict.fromServer(res);
          scanId = res['scan_id']?.toString() ?? '';
          status = ScanStatus.onlineVerified;
          serverNotes.addAll(((res['notes'] as List?) ?? const []).map((e) => e.toString()));
          if (serverVerdict.banner != local.banner) {
            serverNotes.add('This device\'s catalogue copy gave ${local.banner}; the server\'s '
                'live catalogue gives ${serverVerdict.banner}. The server result is shown. '
                'Sync the catalogue (it refreshes automatically when online).');
            unawaited(_trySyncCatalog());
          }
        } on ApiException catch (e) {
          if (e.statusCode == 401 || e.statusCode >= 500 || e.statusCode == 429) {
            await _queuePendingScan(payload);
            status = ScanStatus.pendingSync;
            syncError = e.message;
          } else {
            // 4xx: the server refused this request as given - retrying the
            // same payload would fail forever, so it is not queued.
            syncError = 'Not recorded on the server: ${e.message}';
          }
        } catch (e) {
          await _queuePendingScan(payload);
          status = ScanStatus.pendingSync;
          syncError = 'Server unreachable - queued.';
        }
      } else {
        await _queuePendingScan(payload);
        status = ScanStatus.pendingSync;
      }
    }
    sw.stop();
    final shown = serverVerdict ?? local;

    final entry = HistoryEntry(
      at: at, raw: raw, normalized: match.normalizedInput,
      result: shown.result, method: match.method, score: match.score,
      componentId: match.component?['component_id']?.toString() ?? '',
      componentName: match.component?['component_name']?.toString() ?? '',
      mode: mode, synced: status == ScanStatus.onlineVerified,
      clientUuid: clientUuid, scanId: scanId, status: status,
      banner: shown.banner, operator: operator,
      inspectionId: activeInspectionId ?? '',
    );
    history.insert(0, entry);
    if (history.length > 2000) history.removeRange(2000, history.length);
    await store.saveHistory(history);

    if (shown.result == 'not_found' && match.normalizedInput.isNotEmpty
        && _notifiedUnknownMarkings.add(match.normalizedInput)) {
      // .add() returns false if already present - the dedupe and the
      // "should I notify" check are the same operation, on purpose, so a
      // repeatedly-rescanned unknown part doesn't spam the notification
      // center every time someone re-tries the same marking.
      pushNotification(level: 'warning', title: 'Unknown component',
          body: '"${entry.raw}" was not found in the catalogue.'
              '${status == ScanStatus.onlineVerified ? ' Queued for review.' : ''}',
          route: 'catalog');
    }
    notifyListeners();

    return VerifyOutcome(match, local, sw.elapsedMilliseconds, entry,
        marking: marking, serverVerdict: serverVerdict, status: status, scanId: scanId,
        clientUuid: clientUuid, operator: operator, at: at, serverNotes: serverNotes,
        repeatOf: repeatOf, syncError: syncError);
  }

  // ------------------------------------------------- free origin lookup -- //
  // For markings the catalogue does not know. Free and keyless: an offline
  // maker table on the phone, then (with internet) a DuckDuckGo / Wikidata
  // search of the marking TEXT only - photos never leave the device. See
  // services/online_lookup.dart.
  final MakerKb makerKb = MakerKb([]); // growable: filled in boot()
  late final FreeOriginLookup freeLookup = FreeOriginLookup(makerKb);

  /// Drone part types and module brands (whole-component photo check).
  final ComponentKb componentKb = ComponentKb([], [], []); // filled in boot()
  final List<ComponentBrand> _builtinBrands = [];

  /// Loads part types and brands (called by boot(); tests pass their own).
  void useComponentKb(ComponentKb ck) {
    componentKb.types
      ..clear()
      ..addAll(ck.types);
    componentKb.classes
      ..clear()
      ..addAll(ck.classes);
    _builtinBrands
      ..clear()
      ..addAll(ck.brands);
    _rebuildBrands();
  }

  /// Brands and models added on this phone (the unit's own watchlist).
  List<ComponentBrand> get customBrands {
    try {
      return [
        for (final j in (jsonDecode(store.customBrandsJson) as List).whereType<Map>())
          ComponentBrand.fromJson(j, custom: true),
      ];
    } catch (_) {
      return [];
    }
  }

  // ------------------------------------------------ look-alike photos -- //
  final ImageEmbedder embedder = ImageEmbedder();
  ReferenceLibrary? _refs;
  /// For tests: where reference photos are kept (default: the app's folder).
  Directory? referenceDirOverride;

  Future<ReferenceLibrary> references() async {
    if (_refs != null) return _refs!;
    final base = referenceDirOverride ??
        Directory('${(await getApplicationDocumentsDirectory()).path}/reference_photos');
    return _refs = await ReferenceLibrary.open(base);
  }

  /// Reference photos that look like this one (best first), as look-alikes.
  Future<List<LookAlike>> lookAlikesFor(Float32List embedding) async {
    final lib = await references();
    final own = [for (final (r, s) in lib.matches(embedding)) r.toLookAlike(s)];
    // Makers' product photos shipped with the app: only close matches count
    // (studio photos of different products can score up to ~0.7).
    final pack = await BuiltinReferences.load();
    final builtin = [for (final (r, s, so) in pack.matches(embedding, max: 2)) r.toLookAlike(s, so)];
    return [...own, ...builtin.where((b) => !own.any((o) => o.name.toLowerCase() == b.name.toLowerCase()))];
  }

  /// Saves [photo] as a reference photo of a known model.
  Future<ReferencePhoto?> addReference(Uint8List photo, {Float32List? embedding,
      required String brand, String model = '', String typeId = '', String note = ''}) async {
    final e = embedding ?? await embedder.embed(photo);
    if (e == null) return null;
    final b = componentKb.brandNamed(brand);
    final r = ReferencePhoto(id: _uuid.v4(), brand: b?.name ?? brand.trim(), model: model.trim(),
        company: b?.company ?? '', country: b?.country ?? '',
        origin: b?.origin ?? 'chinese', typeId: typeId, note: note, addedBy: currentOperator,
        addedAt: DateTime.now(), embedding: e);
    await (await references()).add(r, await thumbnailJpeg(photo));
    notifyListeners();
    return r;
  }

  Future<void> removeReference(String id) async {
    await (await references()).remove(id);
    notifyListeners();
  }

  /// Phone entries for a brand already in the list add their models to it;
  /// other phone entries are new brands.
  void _rebuildBrands() {
    final custom = customBrands;
    final merged = <ComponentBrand>[];
    final used = <String>{};
    for (final b in _builtinBrands) {
      final extra = custom.where((c) => c.name.toLowerCase() == b.name.toLowerCase()).toList();
      if (extra.isEmpty) {
        merged.add(b);
        continue;
      }
      used.addAll(extra.map((e) => e.id));
      merged.add(ComponentBrand(b.name, b.country, b.origin, b.aliases, b.weak,
          {...b.types, for (final e in extra) ...e.types}.toList(),
          [b.note, for (final e in extra) if (e.note.isNotEmpty) e.note].where((x) => x.isNotEmpty).join(' '),
          company: b.company.isNotEmpty ? b.company : extra.first.company,
          models: {...b.models, for (final e in extra) ...e.models}.toList(),
          weakModels: b.weakModels, source: '${b.source} + added on this phone', id: b.id));
    }
    final hidden = hiddenBrands.map((h) => h.toLowerCase()).toSet();
    componentKb.brands
      ..clear()
      ..addAll(custom.where((c) => !used.contains(c.id)))
      ..addAll(merged.where((b) => !hidden.contains(b.name.toLowerCase())));
  }

  /// Built-in brands removed from the watchlist on this phone.
  List<String> get hiddenBrands {
    try {
      return (jsonDecode(store.hiddenBrandsJson) as List).whereType<String>().toList();
    } catch (_) {
      return [];
    }
  }

  /// Built-in entries that are removed on this phone (for "restore").
  List<ComponentBrand> get removedBrands {
    final hidden = hiddenBrands.map((h) => h.toLowerCase()).toSet();
    return _builtinBrands.where((b) => hidden.contains(b.name.toLowerCase())).toList();
  }

  /// Removing or restoring watchlist entries changes what is flagged, so it
  /// needs an administrator or database manager (server or offline account).
  bool get canEditWatchlist => canImportOnDevice;

  /// Removes a watchlist entry: a phone entry is deleted, a built-in one is
  /// hidden (it can be restored). Returns false without the right sign-in.
  Future<bool> removeBrand(ComponentBrand b) async {
    if (!canEditWatchlist) return false;
    if (b.custom) {
      await deleteCustomBrand(b.id);
      return true;
    }
    final names = {...hiddenBrands, b.name}.toList();
    await store.setHiddenBrandsJson(jsonEncode(names));
    // Models added on this phone to that brand go with it.
    final rest = customBrands.where((c) => c.name.toLowerCase() != b.name.toLowerCase()).toList();
    await store.setCustomBrandsJson(jsonEncode([for (final x in rest) x.toJson()]));
    _rebuildBrands();
    notifyListeners();
    return true;
  }

  Future<bool> restoreBrand(String name) async {
    if (!canEditWatchlist) return false;
    final names = hiddenBrands.where((h) => h.toLowerCase() != name.toLowerCase()).toList();
    await store.setHiddenBrandsJson(jsonEncode(names));
    _rebuildBrands();
    notifyListeners();
    return true;
  }

  /// The phone entries that add models to a built-in brand.
  bool isBuiltinBrand(String name) =>
      _builtinBrands.any((b) => b.name.toLowerCase() == name.trim().toLowerCase());

  /// Adds or replaces (same id) a watchlist entry made on this phone.
  Future<void> saveCustomBrand(ComponentBrand b) async {
    final list = customBrands.where((x) => x.id != b.id).toList()..insert(0, b);
    await store.setCustomBrandsJson(jsonEncode([for (final x in list) x.toJson()]));
    _rebuildBrands();
    notifyListeners();
  }

  Future<void> deleteCustomBrand(String id) async {
    final list = customBrands.where((x) => x.id != id).toList();
    await store.setCustomBrandsJson(jsonEncode([for (final x in list) x.toJson()]));
    _rebuildBrands();
    notifyListeners();
  }

  /// Catalogue result for one marking ('chinese', 'non_chinese', ...).
  String catalogueResult(String marking) => quickCheck(marking).$2.result;

  /// Analyse the text read off a whole component (flight controller, motor,
  /// remote...). No side effects.
  ComponentAnalysis analyseComponentText(String text, {String? typeId,
      ImageSearchFinding imageFinding = ImageSearchFinding.none, String imageNote = '',
      List<LabelFinding> extra = const [], List<LookAlike> lookAlikes = const []}) =>
      analyseComponent(text, kb: componentKb, makers: makerKb, typeId: typeId,
          catalogueCheck: catalogueResult, imageFinding: imageFinding,
          imageFindingNote: imageNote, extraFindings: extra, lookAlikes: lookAlikes);

  /// Saves a component photo check to History (and the active inspection).
  // --------------------------------------------- history photo thumbs -- //
  /// Folder for small photos of checked parts (History and Home show them).
  Directory? historyThumbDir;
  Future<Directory?> _thumbDir() async {
    if (historyThumbDir != null) return historyThumbDir;
    try {
      final d = Directory('${(await getApplicationDocumentsDirectory()).path}/history_thumbs');
      await d.create(recursive: true);
      return historyThumbDir = d;
    } catch (_) {
      return null;
    }
  }

  /// The photo thumbnail of a history entry, or null.
  File? historyThumb(HistoryEntry h) {
    final d = historyThumbDir;
    if (d == null || h.clientUuid.isEmpty) return null;
    final f = File('${d.path}/${h.clientUuid}.jpg');
    return f.existsSync() ? f : null;
  }

  Future<HistoryEntry> recordComponentCheck(ComponentAnalysis a, {Uint8List? photo}) async {
    recordActivity();
    final v = a.verdict;
    final key = a.findings.where((f) => f.level != 'info').firstOrNull;
    final entry = HistoryEntry(
      remarks: '${v.confidenceLabel}${key == null ? '' : ': ${key.title}'}',
      at: DateTime.now(), raw: a.label, normalized: normalizePart(a.label),
      result: v.result == 'chinese' ? 'chinese' : 'unknown_origin',
      method: 'component_photo', score: 0,
      componentName: '${a.type?.name ?? 'Component'} - ${v.headline}',
      mode: 'component_photo', status: ScanStatus.localOnly, banner: v.banner,
      operator: currentOperator, inspectionId: activeInspectionId ?? '',
      clientUuid: _uuid.v4(),
    );
    if (photo != null) {
      final d = await _thumbDir();
      final jpg = d == null ? null : await thumbnailJpeg(photo, maxSide: 240);
      if (d != null && jpg != null) {
        await File('${d.path}/${entry.clientUuid}.jpg').writeAsBytes(jpg, flush: true);
      }
    }
    history.insert(0, entry);
    if (history.length > 2000) history.removeRange(2000, history.length);
    await store.saveHistory(history);
    if (v.result == 'chinese') {
      pushNotification(level: 'error', title: 'Chinese origin found',
          body: '${a.label}: ${v.detail}', route: 'history');
    }
    notifyListeners();
    return entry;
  }

  bool get onlineAutoSearch => store.onlineAutoSearch;

  Future<void> setOnlineAutoSearch(bool v) async {
    await store.setOnlineAutoSearch(v);
    notifyListeners();
  }

  /// Catalogue check with no side effects (no history, no scan record) - used
  /// for the several markings read from one photo of a board.
  (MatchResult, Verdict) quickCheck(String raw) {
    final match = _matcher.match(raw, catalog.index);
    return (match, verdictFor(match.component, match.score, match.method));
  }

  /// [web] false = offline maker table only (no network traffic at all).
  Future<OnlineLookupResult> onlineLookupMarking(String marking,
      {bool web = true, bool notify = true}) async {
    recordActivity();
    // The connectivity flag can say "none" on a working network (VPN,
    // captive Wi-Fi, some phones): when web search is wanted, just try it.
    final r = await freeLookup.lookupMarking(marking, online: web);
    await _noteLookupInHistory(marking, r);
    if (notify && r.chineseFound) {
      pushNotification(level: 'error', title: 'Chinese origin found',
          body: '"$marking": ${r.verdict.headline}. ${r.summary}', route: 'history');
    }
    return r;
  }

  /// Origin lookup from a results page the inspector opened in the app.
  Future<OnlineLookupResult> onlineLookupFromPage(String marking, String pageText,
      {String engine = 'Google'}) async {
    recordActivity();
    final r = await freeLookup.lookupFromPageText(marking, pageText, engine: engine);
    await _noteLookupInHistory(marking, r);
    if (r.chineseFound) {
      pushNotification(level: 'error', title: 'Chinese origin found',
          body: '"$marking": ${r.verdict.headline}. ${r.summary}', route: 'history');
    }
    return r;
  }

  /// Writes the lookup result into the History entry of that marking (the
  /// latest one not found in the catalogue), so History, Insights and reports
  /// show what was found instead of "no catalogue match".
  Future<void> _noteLookupInHistory(String marking, OnlineLookupResult r) async {
    final n = normalizePart(marking);
    final i = history.indexWhere((h) => h.normalized == n &&
        DateTime.now().difference(h.at).inHours < 24 &&
        (h.result == 'not_found' || h.remarks.isNotEmpty));
    if (i < 0) return;
    final c = r.components.isEmpty ? null : r.components.first;
    final who = c == null || c.manufacturer.isEmpty ? ''
        : '${c.manufacturer}${c.manufacturerCountry.isEmpty ? '' : ' (${c.manufacturerCountry})'}';
    final src = r.via == 'web' ? 'Online search' : 'Offline maker table';
    final String remark;
    switch (r.verdict.result) {
      case 'chinese':
        remark = '$src: CHINESE - ${who.isEmpty ? r.verdict.headline : 'made by $who'}';
      case 'non_chinese_online':
        remark = '$src: ${who.isEmpty ? 'non-Chinese maker' : 'made by $who'} - no Chinese link '
            'found (not in catalogue, not a clearance)';
      case 'unknown_origin':
        remark = '$src: ${who.isEmpty ? 'maker found' : who} - origin unknown';
      default:
        remark = '$src: no maker or origin found${r.notes.isEmpty ? '' : ' (${r.notes.first})'}';
    }
    final h = history[i];
    history[i] = h.copyWith(
      remarks: remark,
      componentName: h.componentName.isEmpty && who.isNotEmpty ? who : null,
      result: r.chineseFound ? 'chinese' : r.verdict.result == 'unknown_origin' ? 'unknown_origin' : null,
      banner: r.chineseFound ? 'RED' : r.verdict.banner == 'YELLOW' ? 'YELLOW' : null,
    );
    await store.saveHistory(history);
    notifyListeners();
  }

  Future<void> _queuePendingScan(Map<String, dynamic> payload) async {
    final pending = store.loadPendingScans();
    if (pending.any((p) => p['client_uuid'] == payload['client_uuid'])) return;
    pending.add(payload);
    await store.savePendingScans(pending);
  }

  /// Uploads queued scans through /sync/push (batched, idempotent by
  /// client_uuid). Only scans captured by the signed-in user are sent, so a
  /// scan is never attributed to a different inspector than the one who made
  /// it; others stay queued until their own operator signs in.
  Future<int> flushPendingScans() async {
    if (_syncing || session == null || !online) return 0;
    _syncing = true;
    var uploaded = 0;
    try {
      if (!await ensureFreshToken()) return 0;
      final me = session!.username;
      var pending = store.loadPendingScans();
      final mine = pending.where((p) => (p['operator'] ?? me) == me).toList();
      for (var i = 0; i < mine.length; i += 100) {
        final batch = mine.sublist(i, i + 100 > mine.length ? mine.length : i + 100);
        final body = batch.map((p) => Map<String, dynamic>.from(p)..remove('operator')).toList();
        final res = await api.syncPush(store.deviceId, body);
        final details = (res['details'] as Map?) ?? const {};
        final done = <String, String>{}; // client_uuid -> scan_id ('' for duplicates)
        for (final a in (details['accepted'] as List? ?? const [])) {
          done[(a as Map)['client_uuid'].toString()] = a['scan_id']?.toString() ?? '';
        }
        for (final d in (details['duplicates'] as List? ?? const [])) {
          done[d.toString()] = '';
        }
        pending = pending.where((p) => !done.containsKey(p['client_uuid'])).toList();
        await store.savePendingScans(pending);
        for (var h = 0; h < history.length; h++) {
          final e = history[h];
          if (done.containsKey(e.clientUuid)) {
            history[h] = e.copyWith(synced: true, status: ScanStatus.onlineVerified,
                scanId: done[e.clientUuid]!.isNotEmpty ? done[e.clientUuid] : e.scanId);
          }
        }
        uploaded += done.length;
      }
      if (uploaded > 0) {
        await store.saveHistory(history);
        pushNotification(level: 'info', title: 'Offline scans synchronised',
            body: '$uploaded scan(s) recorded on the server.', route: 'history');
      }
    } catch (e) {
      lastError = 'Sync failed: $e'; // stays queued; retried on next contact
    } finally {
      _syncing = false;
      notifyListeners();
    }
    return uploaded;
  }

  // ------------------------------------------------------- inspections -- //
  /// Creates an inspection server-side and makes it the active one - every
  /// scan from here on (online or queued offline) carries its inspection_id
  /// until [clearActiveInspection] or [setActiveInspection] changes it.
  Future<Map<String, dynamic>> startInspection({
    String title = '', String platform = '', String serialNumber = '',
    String location = '', double? latitude, double? longitude, String remarks = '',
  }) async {
    final insp = await api.createInspection(
      title: title, platform: platform, serialNumber: serialNumber,
      location: location, latitude: latitude, longitude: longitude, remarks: remarks,
    );
    activeInspectionId = insp['id'] as String;
    activeInspectionNumber = insp['inspection_number'] as String;
    notifyListeners();
    return insp;
  }

  /// Points new scans at an inspection that already exists (e.g. resuming
  /// one picked from the list) without creating a new one.
  void setActiveInspection(String id, String number) {
    activeInspectionId = id;
    activeInspectionNumber = number;
    notifyListeners();
  }

  // ---- inspections kept on this phone (no server, no sign-in) ----------- //
  final List<LocalInspection> localInspections = [];

  /// The active inspection id only if it is a server one - local ids never
  /// go to the server.
  String? get serverInspectionId => _serverInspectionId;
  String? get _serverInspectionId =>
      (activeInspectionId == null || activeInspectionId!.startsWith('L-')) ? null : activeInspectionId;

  Future<void> _saveLocalInspections() =>
      store.setLocalInspectionsJson(LocalInspection.encodeList(localInspections));

  /// Creates an inspection on this phone and makes it active, so the next
  /// checks are tagged to it.
  Future<LocalInspection> startLocalInspection({String title = '', String platform = '',
      String serialNumber = '', String location = '', String remarks = ''}) async {
    final now = DateTime.now();
    final day = '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
    final sameDay = localInspections.where((i) => i.number.startsWith('INS-$day-')).length;
    final insp = LocalInspection(
      id: 'L-${_uuid.v4()}', number: 'INS-$day-${(sameDay + 1).toString().padLeft(2, '0')}',
      title: title, platform: platform, serialNumber: serialNumber, location: location,
      remarks: remarks, createdAt: now, createdBy: currentOperator,
    );
    localInspections.insert(0, insp);
    await _saveLocalInspections();
    setActiveInspection(insp.id, insp.number);
    return insp;
  }

  List<HistoryEntry> checksFor(String inspectionId) =>
      history.where((h) => h.inspectionId == inspectionId).toList();

  Future<void> signLocalInspection(LocalInspection insp,
      {required String signedBy, required bool escalate, String remarks = ''}) async {
    insp.status = escalate ? 'escalated' : 'completed';
    insp.signedBy = signedBy;
    insp.signedAt = DateTime.now();
    insp.signRemarks = remarks;
    if (activeInspectionId == insp.id) clearActiveInspection();
    await _saveLocalInspections();
    notifyListeners();
  }

  Future<void> deleteLocalInspection(LocalInspection insp) async {
    localInspections.removeWhere((i) => i.id == insp.id);
    if (activeInspectionId == insp.id) clearActiveInspection();
    await _saveLocalInspections();
    notifyListeners();
  }

  void clearActiveInspection() {
    activeInspectionId = null;
    activeInspectionNumber = null;
    notifyListeners();
  }

  Future<void> clearHistory() async {
    history.clear();
    await store.saveHistory(history);
    notifyListeners();
  }

  int get pendingSyncCount => store.loadPendingScans().length;

  @override
  void dispose() {
    _lockTimer?.cancel();
    _healthTimer?.cancel();
    super.dispose();
  }
}

ImportPreview _previewEntry((String, List<int>, List<Map<String, dynamic>>) a) =>
    buildImportPreview(a.$1, a.$2, a.$3);
