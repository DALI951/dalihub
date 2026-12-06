import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/release_models.dart';
import '../services/github_service.dart';
import '../services/platform_service.dart';
import '../services/vault_auth_service.dart';

class DiffOutput {
  const DiffOutput({
    required this.events,
    required this.badges,
    required this.nextSnapshot,
  });

  final List<RadarEvent> events;
  final Map<String, String> badges;
  final Map<String, String> nextSnapshot;
}

class HubController extends ChangeNotifier {
  HubController({
    GitHubService? github,
    VaultAuthService? auth,
    PlatformService? platform,
  })  : github = github ?? GitHubService(),
        auth = auth ?? VaultAuthService(),
        platform = platform ?? PlatformService();

  final GitHubService github;
  final VaultAuthService auth;
  final PlatformService platform;

  // Prefs keys
  static const _kCachePublic = 'dalihub_pub_cache_v1';
  static const _kSeenSnap = 'dalihub_seen_snap_v1';
  static const _kRadar = 'dalihub_radar_v1';
  static const _kDownloads = 'dalihub_downloads_v1';
  static const _kInstalledTags = 'dalihub_installed_tags_v1';
  static const _kPinned = 'dalihub_pinned_v1';
  static const _kLockEnabled = 'dalihub_lock_enabled_v1';
  static const _kLockMode = 'dalihub_lock_mode_v1';
  static const _kAutoLockSec = 'dalihub_autolock_sec_v1';
  static const _kAutoSyncMin = 'dalihub_autosync_min_v1';
  static const _kSecureScreen = 'dalihub_secure_screen_v1';
  static const _kViewerLogin = 'dalihub_viewer_login_v1';

  SharedPreferences? _prefs;
  Timer? _syncTimer;
  DateTime? _backgroundedAt;

  // Data
  final Map<String, RepoApp> _seedByName = {};
  List<RepoApp> _publicApps = [];
  List<RepoApp> _allVaultApps = [];
  List<RadarEvent> _radar = [];
  Map<String, String> _newBadges = {};
  final Map<String, DownloadRecord> _downloads = {};
  final Map<String, DownloadCancelToken> _cancelTokens = {};
  Map<String, String> _installedTags = {};
  Set<String> _pinnedRepos = {};

  // Status
  bool _initialized = false;
  bool _syncing = false;
  String? _syncError;
  DateTime? _lastSyncedAt;
  String _syncSource = 'seed';
  String _viewerLogin = kDefaultOwner;

  // Auth / Security
  BiometricCapability _biometrics = const BiometricCapability(
    isSupported: false,
    canCheckBiometrics: false,
    hasFingerprint: false,
    hasFace: false,
    label: 'Fingerprint',
  );
  bool _hasToken = false;
  bool _hasPin = false;
  bool _lockEnabled = true;
  LockMode _lockMode = LockMode.vaultOnly;
  int _autoLockSeconds = 60; // 0 = immediate, -1 = never
  int _autoSyncMinutes = 15;
  bool _secureScreenEnabled = true;
  bool _vaultUnlocked = false;
  String? _sessionToken;

  // Self-updater
  SelfUpdateInfo? _selfUpdate;
  bool _checkingUpdate = false;
  DownloadRecord? _selfUpdateDownload;

  // Portfolio filters
  String portfolioSearch = '';
  String portfolioCategory = 'All';
  String portfolioPlatform = 'all';
  String portfolioSort = 'recent';
  bool portfolioShowUnreleased = false;

  // Vault filters
  String vaultSearch = '';
  String vaultVisibility = 'all'; // 'all' | 'public' | 'private'
  String vaultPlatform = 'all';
  String vaultSort = 'recent';
  bool vaultOnlyUpdates = false;
  bool vaultOnlyPinned = false;
  bool vaultShowUnreleased = false;

  // Getters
  bool get initialized => _initialized;
  bool get syncing => _syncing;
  String? get syncError => _syncError;
  DateTime? get lastSyncedAt => _lastSyncedAt;
  String get syncSource => _syncSource;
  String get viewerLogin => _viewerLogin;

  BiometricCapability get biometrics => _biometrics;
  bool get hasToken => _hasToken;
  bool get hasPin => _hasPin;
  bool get lockEnabled => _lockEnabled;
  LockMode get lockMode => _lockMode;
  int get autoLockSeconds => _autoLockSeconds;
  int get autoSyncMinutes => _autoSyncMinutes;
  bool get secureScreenEnabled => _secureScreenEnabled;
  bool get canLockWithAuth => _biometrics.isSupported || _hasPin;
  bool get isVaultUnlocked => _vaultUnlocked || (!_lockEnabled || !canLockWithAuth);
  bool get shouldLockEntireApp =>
      _lockEnabled && _lockMode == LockMode.fullApp && canLockWithAuth && !_vaultUnlocked;

  SelfUpdateInfo? get selfUpdate => _selfUpdate;
  bool get checkingUpdate => _checkingUpdate;
  DownloadRecord? get selfUpdateDownload => _selfUpdateDownload;

  List<RepoApp> get publicApps => _publicApps;
  List<RepoApp> get vaultApps => isVaultUnlocked && _allVaultApps.isNotEmpty
      ? _allVaultApps
      : _publicApps;

  List<RepoApp> get featuredApps {
    final list = _publicApps.where((a) => a.featured && a.hasRelease).toList()
      ..sort((a, b) => b.priority.compareTo(a.priority));
    if (list.isNotEmpty) return list;
    return _publicApps.where((a) => a.hasRelease).take(6).toList();
  }

  List<RadarEvent> get radarEvents => isVaultUnlocked
      ? _radar
      : _radar.where((e) => !e.isPrivate).toList();

  int get unseenRadarCount => radarEvents.where((e) => e.unseen).length;

  List<DownloadRecord> get downloadList {
    final list = _downloads.values.toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return list;
  }

  int get activeDownloadCount =>
      _downloads.values.where((d) => d.status == DownloadStatus.downloading).length;

  int get publicReleasedCount => _publicApps.where((a) => a.hasRelease).length;
  int get privateReleasedCount =>
      _allVaultApps.where((a) => a.isPrivate && a.hasRelease).length;
  int get privateTotalCount => _allVaultApps.where((a) => a.isPrivate).length;
  int get androidReleasedCount =>
      _publicApps.where((a) => a.hasRelease && a.platforms.contains('android')).length;
  int get totalBinaryAssetsCount => _publicApps
      .where((a) => a.hasRelease)
      .fold<int>(0, (s, a) => s + (a.latestRelease?.binaryAssets.length ?? 0));

  bool isPinned(String repoName) => _pinnedRepos.contains(repoName);
  String? badgeFor(String repoName) => _newBadges[repoName];
  String? installedTagFor(String repoName) => _installedTags[repoName];

  bool hasUpdateFor(RepoApp app) {
    final latest = app.latestRelease?.tagName;
    final inst = _installedTags[app.name];
    if (latest == null || inst == null || inst.isEmpty) return false;
    return compareSemver(latest, inst) > 0;
  }

  DownloadRecord? activeDownloadFor(String repoName, String assetName) {
    return _downloads['$repoName::$assetName'];
  }

  List<RepoApp> get filteredPortfolioApps {
    final list = _publicApps.where((a) {
      if (!portfolioShowUnreleased && !a.hasRelease) return false;
      if (portfolioCategory != 'All' && a.category != portfolioCategory) return false;
      if (!_matchesPlatform(a, portfolioPlatform)) return false;
      return a.matchesQuery(portfolioSearch);
    }).toList();
    return _applySort(list, portfolioSort);
  }

  List<RepoApp> get filteredVaultApps {
    final base = vaultApps;
    final list = base.where((a) {
      if (!vaultShowUnreleased && !a.hasRelease) return false;
      if (vaultVisibility == 'public' && a.isPrivate) return false;
      if (vaultVisibility == 'private' && !a.isPrivate) return false;
      if (vaultOnlyPinned && !_pinnedRepos.contains(a.name)) return false;
      if (vaultOnlyUpdates && !hasUpdateFor(a) && !_newBadges.containsKey(a.name)) {
        return false;
      }
      if (!_matchesPlatform(a, vaultPlatform)) return false;
      return a.matchesQuery(vaultSearch);
    }).toList();
    // Pinned items float gracefully to top inside Vault when sorting by recent
    final sorted = _applySort(list, vaultSort);
    if (vaultSort == 'recent') {
      sorted.sort((a, b) {
        final pa = _pinnedRepos.contains(a.name) ? 1 : 0;
        final pb = _pinnedRepos.contains(b.name) ? 1 : 0;
        if (pa != pb) return pb.compareTo(pa);
        final ta = a.sortTimestamp?.millisecondsSinceEpoch ?? 0;
        final tb = b.sortTimestamp?.millisecondsSinceEpoch ?? 0;
        return tb.compareTo(ta);
      });
    }
    return sorted;
  }

  static bool _matchesPlatform(RepoApp a, String filter) {
    if (filter == 'all') return true;
    if (filter == 'extension') {
      return a.platforms.contains('extension') || a.platforms.contains('archive');
    }
    return a.platforms.contains(filter);
  }

  static List<RepoApp> _applySort(List<RepoApp> list, String mode) {
    final copy = [...list];
    switch (mode) {
      case 'featured':
        copy.sort((a, b) {
          final p = b.priority.compareTo(a.priority);
          if (p != 0) return p;
          return (b.sortTimestamp?.millisecondsSinceEpoch ?? 0)
              .compareTo(a.sortTimestamp?.millisecondsSinceEpoch ?? 0);
        });
        break;
      case 'downloads':
        copy.sort((a, b) => b.totalDownloads.compareTo(a.totalDownloads));
        break;
      case 'name':
        copy.sort((a, b) => a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase()));
        break;
      default:
        copy.sort((a, b) {
          if (a.hasRelease != b.hasRelease) return a.hasRelease ? -1 : 1;
          return (b.sortTimestamp?.millisecondsSinceEpoch ?? 0)
              .compareTo(a.sortTimestamp?.millisecondsSinceEpoch ?? 0);
        });
    }
    return copy;
  }

  /// Pure diff calculator detecting brand-new repos & bumped release tags.
  static DiffOutput computeReleaseDiffs({
    required List<RepoApp> apps,
    required Map<String, String> previousSnapshot,
    required List<RadarEvent> existingRadar,
    DateTime? now,
  }) {
    final ts = now ?? DateTime.now().toUtc();
    final nextSnap = <String, String>{};
    for (final app in apps) {
      nextSnap[app.name] = app.latestRelease?.tagName ?? '';
    }

    final events = <RadarEvent>[...existingRadar];
    final badges = <String, String>{};

    if (previousSnapshot.isNotEmpty) {
      for (final app in apps) {
        final latestTag = app.latestRelease?.tagName ?? '';
        if (!previousSnapshot.containsKey(app.name)) {
          badges[app.name] = 'NEW APP';
          events.insert(
            0,
            RadarEvent(
              repo: app.name,
              displayName: app.displayName,
              kind: 'NEW APP',
              detail: latestTag.isNotEmpty
                  ? 'Launched $latestTag'
                  : 'New repository detected',
              isPrivate: app.isPrivate,
              at: app.latestRelease?.publishedAt ?? app.pushedAt ?? ts,
              unseen: true,
            ),
          );
        } else {
          final oldTag = previousSnapshot[app.name] ?? '';
          if (latestTag.isNotEmpty && oldTag != latestTag) {
            badges[app.name] = 'NEW RELEASE';
            events.insert(
              0,
              RadarEvent(
                repo: app.name,
                displayName: app.displayName,
                kind: 'NEW RELEASE',
                detail: oldTag.isEmpty
                    ? 'First release $latestTag'
                    : '$oldTag → $latestTag',
                isPrivate: app.isPrivate,
                at: app.latestRelease?.publishedAt ?? ts,
                unseen: true,
              ),
            );
          }
        }
      }
    } else if (events.isEmpty) {
      for (final app in apps.where((a) => a.hasRelease).take(15)) {
        final count = app.latestRelease?.binaryAssets.length ?? 0;
        events.add(RadarEvent(
          repo: app.name,
          displayName: app.displayName,
          kind: 'RELEASE',
          detail: '${app.latestRelease!.tagName} · $count ${count == 1 ? 'file' : 'files'}',
          isPrivate: app.isPrivate,
          at: app.latestRelease!.publishedAt ?? ts,
          unseen: false,
        ));
      }
    }

    return DiffOutput(
      events: events.take(60).toList(),
      badges: badges,
      nextSnapshot: nextSnap,
    );
  }

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();

    _lockEnabled = _prefs?.getBool(_kLockEnabled) ?? true;
    final modeStr = _prefs?.getString(_kLockMode) ?? LockMode.vaultOnly.name;
    _lockMode = LockMode.values.firstWhere(
      (m) => m.name == modeStr,
      orElse: () => LockMode.vaultOnly,
    );
    _autoLockSeconds = _prefs?.getInt(_kAutoLockSec) ?? 60;
    _autoSyncMinutes = _prefs?.getInt(_kAutoSyncMin) ?? 15;
    _secureScreenEnabled = _prefs?.getBool(_kSecureScreen) ?? true;
    _viewerLogin = _prefs?.getString(_kViewerLogin) ?? kDefaultOwner;

    _pinnedRepos = (_prefs?.getStringList(_kPinned) ?? const []).toSet();
    _loadJsonPrefs();

    // Load bundled seed immediately for zero-latency startup
    try {
      final seed = await github.loadBundledSeed();
      for (final a in seed.apps) {
        _seedByName[a.name] = a;
      }
      if (_publicApps.isEmpty) {
        _publicApps = seed.apps;
        _lastSyncedAt = seed.syncedAt;
        _syncSource = 'seed';
      }
    } catch (_) {}

    // Check hardware auth state
    _biometrics = await auth.getBiometricCapability();
    _hasPin = await auth.hasPin();
    final savedToken = await auth.readToken();
    _hasToken = savedToken != null && savedToken.isNotEmpty;

    if (!_lockEnabled || !canLockWithAuth) {
      _vaultUnlocked = true;
      _sessionToken = savedToken;
    }

    await platform.setAndroidSecureFlag(_secureScreenEnabled && !isVaultUnlocked);

    _initialized = true;
    notifyListeners();

    _restartAutoSyncTimer();

    // Kick off non-blocking refresh & self-update check
    unawaited(syncNow(silent: true));
    unawaited(checkForSelfUpdate(silent: true));
  }

  void _loadJsonPrefs() {
    try {
      final rawPub = _prefs?.getString(_kCachePublic);
      if (rawPub != null && rawPub.isNotEmpty) {
        final decoded = jsonDecode(rawPub) as Map<String, dynamic>;
        _publicApps = ((decoded['apps'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => RepoApp.fromJson(Map<String, dynamic>.from(e)))
            .where((a) => !a.isPrivate)
            .toList();
        _lastSyncedAt = DateTime.tryParse('${decoded['syncedAt'] ?? ''}');
      }
    } catch (_) {}

    try {
      final rawRadar = _prefs?.getString(_kRadar);
      if (rawRadar != null && rawRadar.isNotEmpty) {
        _radar = (jsonDecode(rawRadar) as List)
            .whereType<Map>()
            .map((e) => RadarEvent.fromJson(Map<String, dynamic>.from(e)))
            .toList();
      }
    } catch (_) {}

    try {
      final rawDl = _prefs?.getString(_kDownloads);
      if (rawDl != null && rawDl.isNotEmpty) {
        for (final item in (jsonDecode(rawDl) as List).whereType<Map>()) {
          final rec = DownloadRecord.fromJson(Map<String, dynamic>.from(item));
          if (rec.status == DownloadStatus.completed && File(rec.localPath).existsSync()) {
            _downloads[rec.key] = rec;
          }
        }
      }
    } catch (_) {}

    try {
      final rawInst = _prefs?.getString(_kInstalledTags);
      if (rawInst != null && rawInst.isNotEmpty) {
        _installedTags = Map<String, String>.from(jsonDecode(rawInst) as Map);
      }
    } catch (_) {}
  }

  void _persistDownloads() {
    final completed = _downloads.values
        .where((d) => d.status == DownloadStatus.completed)
        .take(50)
        .map((d) => d.toJson())
        .toList();
    _prefs?.setString(_kDownloads, jsonEncode(completed));
  }

  void _restartAutoSyncTimer() {
    _syncTimer?.cancel();
    if (_autoSyncMinutes <= 0) return;
    _syncTimer = Timer.periodic(
      Duration(minutes: _autoSyncMinutes),
      (_) => unawaited(syncNow(silent: true)),
    );
  }

  /// Called by `WidgetsBindingObserver` when app goes to background or resumes.
  void handleLifecycleChanged(bool isPaused) {
    if (isPaused) {
      _backgroundedAt = DateTime.now();
      if (_lockEnabled && _autoLockSeconds == 0 && canLockWithAuth) {
        lockVault();
      }
    } else {
      final bg = _backgroundedAt;
      _backgroundedAt = null;
      if (bg != null &&
          _lockEnabled &&
          _autoLockSeconds >= 0 &&
          canLockWithAuth &&
          DateTime.now().difference(bg).inSeconds >= _autoLockSeconds) {
        lockVault();
      }
      // Gently refresh on resume if stale > 5 minutes
      if (_lastSyncedAt == null ||
          DateTime.now().difference(_lastSyncedAt!).inMinutes >= 5) {
        unawaited(syncNow(silent: true));
      }
    }
  }

  // ---------- Biometric & PIN Lock ----------

  Future<({bool ok, String? message})> unlockWithBiometrics() async {
    final res = await auth.authenticateBiometric(
      reason: 'Unlock DaliHub Vault to access private releases',
    );
    if (!res.success) return (ok: false, message: res.error);
    await _completeUnlock();
    return (ok: true, message: null);
  }

  Future<bool> unlockWithPin(String pin) async {
    final ok = await auth.verifyPin(pin);
    if (!ok) return false;
    await _completeUnlock();
    return true;
  }

  Future<void> _completeUnlock() async {
    _vaultUnlocked = true;
    _sessionToken = await auth.readToken();
    _hasToken = _sessionToken != null && _sessionToken!.isNotEmpty;
    await platform.setAndroidSecureFlag(_secureScreenEnabled && _hasToken);
    notifyListeners();
    if (_hasToken && _allVaultApps.isEmpty) {
      unawaited(syncNow(silent: true));
    }
  }

  void lockVault() {
    if (!canLockWithAuth || !_lockEnabled) return;
    _vaultUnlocked = false;
    _sessionToken = null;
    _allVaultApps = []; // Clear private repo list from memory while locked!
    vaultVisibility = 'all';
    unawaited(platform.setAndroidSecureFlag(_secureScreenEnabled));
    notifyListeners();
  }

  Future<void> emergencyResetVault() async {
    await auth.clearToken();
    await auth.clearPin();
    _hasToken = false;
    _hasPin = false;
    _sessionToken = null;
    _allVaultApps = [];
    _vaultUnlocked = true;
    notifyListeners();
  }

  // ---------- Token & Settings ----------

  Future<TokenCheckResult> saveAndConnectToken(String token, {String? newPin}) async {
    final check = await github.testToken(token);
    if (!check.ok) return check;
    await auth.saveToken(token);
    if (newPin != null && newPin.trim().length >= 4) {
      await auth.savePin(newPin.trim());
      _hasPin = true;
    }
    _hasToken = true;
    _sessionToken = token.trim();
    _vaultUnlocked = true;
    _viewerLogin = check.login;
    await _prefs?.setString(_kViewerLogin, _viewerLogin);
    notifyListeners();
    await syncNow(silent: false);
    return check;
  }

  Future<void> disconnectToken() async {
    await auth.clearToken();
    _hasToken = false;
    _sessionToken = null;
    _allVaultApps = [];
    vaultVisibility = 'all';
    notifyListeners();
  }

  Future<void> setMasterPin(String pin) async {
    await auth.savePin(pin);
    _hasPin = true;
    notifyListeners();
  }

  Future<void> clearMasterPin() async {
    await auth.clearPin();
    _hasPin = false;
    notifyListeners();
  }

  Future<void> setLockEnabled(bool value) async {
    _lockEnabled = value;
    await _prefs?.setBool(_kLockEnabled, value);
    if (!value) {
      _vaultUnlocked = true;
      _sessionToken = await auth.readToken();
    }
    notifyListeners();
  }

  Future<void> setLockMode(LockMode mode) async {
    _lockMode = mode;
    await _prefs?.setString(_kLockMode, mode.name);
    notifyListeners();
  }

  Future<void> setAutoLockSeconds(int sec) async {
    _autoLockSeconds = sec;
    await _prefs?.setInt(_kAutoLockSec, sec);
    notifyListeners();
  }

  Future<void> setAutoSyncMinutes(int min) async {
    _autoSyncMinutes = min;
    await _prefs?.setInt(_kAutoSyncMin, min);
    _restartAutoSyncTimer();
    notifyListeners();
  }

  Future<void> setSecureScreenEnabled(bool enabled) async {
    _secureScreenEnabled = enabled;
    await _prefs?.setBool(_kSecureScreen, enabled);
    await platform.setAndroidSecureFlag(enabled);
    notifyListeners();
  }

  // ---------- GitHub Sync & Diff Radar ----------

  Future<void> syncNow({bool silent = false}) async {
    if (_syncing) return;
    _syncing = true;
    if (!silent) _syncError = null;
    notifyListeners();

    try {
      SyncResult result;
      final token = isVaultUnlocked ? (_sessionToken ?? await auth.readToken()) : null;

      if (token != null && token.isNotEmpty) {
        result = await github.syncAuthenticatedGraphQL(
          token,
          seedMetadata: _seedByName,
        );
        _allVaultApps = result.apps;
        _publicApps = result.apps.where((a) => !a.isPrivate).toList();
        if (result.viewerLogin != null && result.viewerLogin!.isNotEmpty) {
          _viewerLogin = result.viewerLogin!;
          _prefs?.setString(_kViewerLogin, _viewerLogin);
        }
      } else {
        try {
          result = await github.fetchPublicPagesCatalog();
        } catch (_) {
          result = await github.syncPublicRestQuick(seedMetadata: _seedByName);
        }
        _publicApps = result.apps.where((a) => !a.isPrivate).toList();
      }

      _lastSyncedAt = result.syncedAt;
      _syncSource = result.source;
      _syncError = null;

      // Persist ONLY public apps to SharedPreferences cache — private repos stay strictly in RAM!
      await _prefs?.setString(
        _kCachePublic,
        jsonEncode({
          'syncedAt': _lastSyncedAt!.toUtc().toIso8601String(),
          'apps': _publicApps.map((a) => a.toJson()).toList(),
        }),
      );

      // Compute auto-detection diff
      Map<String, String> prevSnap = {};
      try {
        final rawSnap = _prefs?.getString(_kSeenSnap);
        if (rawSnap != null && rawSnap.isNotEmpty) {
          prevSnap = Map<String, String>.from(jsonDecode(rawSnap) as Map);
        }
      } catch (_) {}

      final targetApps = _allVaultApps.isNotEmpty ? _allVaultApps : _publicApps;
      final diff = computeReleaseDiffs(
        apps: targetApps,
        previousSnapshot: prevSnap,
        existingRadar: _radar,
      );
      _radar = diff.events;
      if (diff.badges.isNotEmpty) {
        _newBadges = {..._newBadges, ...diff.badges};
        final first = diff.events.first;
        final count = diff.badges.length;
        unawaited(platform.showRadarNotification(
          count == 1 ? '${first.kind}: ${first.displayName}' : '$count new GitHub updates detected',
          count == 1 ? first.detail : 'Open DaliHub Radar to download the latest releases.',
        ));
      }

      await _prefs?.setString(_kSeenSnap, jsonEncode(diff.nextSnapshot));
      await _prefs?.setString(
        _kRadar,
        jsonEncode(_radar.where((e) => !e.isPrivate).map((e) => e.toJson()).toList()),
      );
    } catch (e) {
      if (!silent) {
        _syncError = e.toString().replaceFirst('HttpException: ', '');
      }
    } finally {
      _syncing = false;
      notifyListeners();
    }
  }

  void markAllRadarSeen() {
    _radar = _radar.map((e) => e.copyWith(unseen: false)).toList();
    _newBadges.clear();
    _prefs?.setString(
      _kRadar,
      jsonEncode(_radar.where((e) => !e.isPrivate).map((e) => e.toJson()).toList()),
    );
    notifyListeners();
  }

  void togglePin(String repoName) {
    if (_pinnedRepos.contains(repoName)) {
      _pinnedRepos.remove(repoName);
    } else {
      _pinnedRepos.add(repoName);
    }
    _prefs?.setStringList(_kPinned, _pinnedRepos.toList());
    notifyListeners();
  }

  // ---------- Direct Asset Downloads & Install ----------

  Future<DownloadRecord> downloadAsset(
    RepoApp app,
    AppRelease release,
    ReleaseAsset asset, {
    bool autoInstallOnAndroid = true,
  }) async {
    final key = '${app.name}::${asset.name}';
    final existing = _downloads[key];
    if (existing != null && existing.status == DownloadStatus.downloading) {
      return existing;
    }

    final destPath = await platform.buildAssetDestPath(app.name, asset.name);
    final cancelToken = DownloadCancelToken();
    _cancelTokens[key] = cancelToken;

    var rec = DownloadRecord(
      key: key,
      repoName: app.name,
      appTitle: app.displayName,
      tagName: release.tagName,
      assetName: asset.name,
      localPath: destPath,
      receivedBytes: 0,
      totalBytes: asset.size,
      status: DownloadStatus.downloading,
      updatedAt: DateTime.now(),
      isPrivate: app.isPrivate,
    );
    _downloads[key] = rec;
    notifyListeners();

    try {
      final token = app.isPrivate
          ? (_sessionToken ?? (isVaultUnlocked ? await auth.readToken() : null))
          : null;

      await github.downloadReleaseAsset(
        repoFullName: app.fullName,
        tagName: release.tagName,
        asset: asset,
        isPrivate: app.isPrivate,
        destPath: destPath,
        token: token,
        cancelToken: cancelToken,
        onProgress: (received, total, bps) {
          rec = rec.copyWith(
            receivedBytes: received,
            totalBytes: total,
            bytesPerSec: bps,
            updatedAt: DateTime.now(),
          );
          _downloads[key] = rec;
          notifyListeners();
        },
      );

      final actualSize = await File(destPath).length();
      rec = rec.copyWith(
        receivedBytes: actualSize,
        totalBytes: actualSize,
        status: DownloadStatus.completed,
        bytesPerSec: 0,
        updatedAt: DateTime.now(),
      );
      _downloads[key] = rec;
      _installedTags[app.name] = release.tagName;
      _prefs?.setString(_kInstalledTags, jsonEncode(_installedTags));
      _persistDownloads();
      notifyListeners();

      if (autoInstallOnAndroid &&
          Platform.isAndroid &&
          asset.name.toLowerCase().endsWith('.apk')) {
        await platform.installApk(destPath);
      }
      return rec;
    } catch (e) {
      final cancelled = cancelToken.isCancelled;
      rec = rec.copyWith(
        status: cancelled ? DownloadStatus.cancelled : DownloadStatus.failed,
        errorMessage: cancelled ? 'Cancelled' : e.toString(),
        bytesPerSec: 0,
        updatedAt: DateTime.now(),
      );
      _downloads[key] = rec;
      notifyListeners();
      return rec;
    } finally {
      _cancelTokens.remove(key);
    }
  }

  void cancelDownload(String key) {
    _cancelTokens[key]?.cancel();
  }

  Future<void> deleteDownload(String key) async {
    final rec = _downloads.remove(key);
    if (rec != null) {
      final f = File(rec.localPath);
      if (await f.exists()) {
        await f.delete().catchError((_) => f);
      }
    }
    _persistDownloads();
    notifyListeners();
  }

  // ---------- Self-Updater ----------

  Future<SelfUpdateInfo?> checkForSelfUpdate({bool silent = false}) async {
    if (_checkingUpdate) return _selfUpdate;
    _checkingUpdate = true;
    notifyListeners();
    try {
      final info = await github.checkSelfUpdate(token: _sessionToken);
      _selfUpdate = info;
      return info;
    } catch (_) {
      if (!silent) rethrow;
      return null;
    } finally {
      _checkingUpdate = false;
      notifyListeners();
    }
  }

  Future<String> downloadAndApplySelfUpdate() async {
    final info = _selfUpdate;
    final asset = info?.asset;
    if (info == null || asset == null) {
      return 'No compatible release asset found for this platform.';
    }

    final destPath = await platform.buildAssetDestPath(kSelfRepo, asset.name);
    var rec = DownloadRecord(
      key: 'self::${asset.name}',
      repoName: kSelfRepo,
      appTitle: 'DaliHub Update',
      tagName: info.latestTag,
      assetName: asset.name,
      localPath: destPath,
      receivedBytes: 0,
      totalBytes: asset.size,
      status: DownloadStatus.downloading,
      updatedAt: DateTime.now(),
    );
    _selfUpdateDownload = rec;
    notifyListeners();

    try {
      await github.downloadReleaseAsset(
        repoFullName: '$kDefaultOwner/$kSelfRepo',
        tagName: info.latestTag,
        asset: asset,
        isPrivate: false,
        destPath: destPath,
        onProgress: (r, t, bps) {
          rec = rec.copyWith(receivedBytes: r, totalBytes: t, bytesPerSec: bps);
          _selfUpdateDownload = rec;
          notifyListeners();
        },
      );
      rec = rec.copyWith(status: DownloadStatus.completed, bytesPerSec: 0);
      _selfUpdateDownload = rec;
      notifyListeners();

      if (Platform.isAndroid && asset.name.toLowerCase().endsWith('.apk')) {
        final status = await platform.installApk(destPath);
        if (status == 'permission_required') {
          return 'Allow "Install unknown apps" for DaliHub, then tap Install again.';
        }
        return 'Android installer launched for ${info.latestTag}.';
      }
      if (Platform.isWindows && asset.name.toLowerCase().endsWith('.zip')) {
        await platform.applyWindowsSelfUpdate(destPath);
        return 'Applying Windows update and relaunching…';
      }
      await platform.openDownloadedFile(destPath);
      return 'Downloaded ${asset.name}.';
    } catch (e) {
      rec = rec.copyWith(status: DownloadStatus.failed, errorMessage: e.toString());
      _selfUpdateDownload = rec;
      notifyListeners();
      return 'Update failed: $e';
    }
  }

  // ---------- Filter Mutators ----------
  void updatePortfolioFilter({
    String? search,
    String? category,
    String? platform,
    String? sort,
    bool? showUnreleased,
  }) {
    if (search != null) portfolioSearch = search;
    if (category != null) portfolioCategory = category;
    if (platform != null) portfolioPlatform = platform;
    if (sort != null) portfolioSort = sort;
    if (showUnreleased != null) portfolioShowUnreleased = showUnreleased;
    notifyListeners();
  }

  void resetPortfolioFilters() {
    portfolioSearch = '';
    portfolioCategory = 'All';
    portfolioPlatform = 'all';
    portfolioSort = 'recent';
    portfolioShowUnreleased = false;
    notifyListeners();
  }

  void updateVaultFilter({
    String? search,
    String? visibility,
    String? platform,
    String? sort,
    bool? onlyUpdates,
    bool? onlyPinned,
    bool? showUnreleased,
  }) {
    if (search != null) vaultSearch = search;
    if (visibility != null) vaultVisibility = visibility;
    if (platform != null) vaultPlatform = platform;
    if (sort != null) vaultSort = sort;
    if (onlyUpdates != null) vaultOnlyUpdates = onlyUpdates;
    if (onlyPinned != null) vaultOnlyPinned = onlyPinned;
    if (showUnreleased != null) vaultShowUnreleased = showUnreleased;
    notifyListeners();
  }

  void resetVaultFilters() {
    vaultSearch = '';
    vaultVisibility = 'all';
    vaultPlatform = 'all';
    vaultSort = 'recent';
    vaultOnlyUpdates = false;
    vaultOnlyPinned = false;
    vaultShowUnreleased = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _syncTimer?.cancel();
    for (final ct in _cancelTokens.values) {
      ct.cancel();
    }
    super.dispose();
  }
}
