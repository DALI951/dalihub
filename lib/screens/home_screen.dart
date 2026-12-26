import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/release_models.dart';
import '../state/hub_controller.dart';
import '../theme/cinema_theme.dart';
import '../widgets/app_card.dart';
import '../widgets/biometric_lock_gate.dart';
import '../widgets/command_palette.dart';
import '../widgets/detail_sheet.dart';
import '../widgets/spotlight_hero.dart';
import '../widgets/vault_setup_dialog.dart';

const _kCategories = [
  'All',
  'AI & Voice',
  'Music & Media',
  'Focus & Habits',
  'Gaming & Mods',
  'Social & Mobile',
  'Utilities',
];

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.controller});
  final HubController controller;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tab = 0; // 0: Portfolio, 1: Vault, 2: Radar & Downloads, 3: Settings
  int _lastOpenDownloadsSignal = 0;
  final _pubSearchCtrl = TextEditingController();
  final _vaultSearchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _lastOpenDownloadsSignal = widget.controller.openDownloadsSignal;
    widget.controller.addListener(_handleControllerSignals);
  }

  void _handleControllerSignals() {
    if (!mounted) return;
    final sig = widget.controller.openDownloadsSignal;
    if (sig != _lastOpenDownloadsSignal) {
      _lastOpenDownloadsSignal = sig;
      setState(() => _tab = 2);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_handleControllerSignals);
    _pubSearchCtrl.dispose();
    _vaultSearchCtrl.dispose();
    super.dispose();
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _openSearchPalette() async {
    final chosen = await showCommandPalette(context, controller: widget.controller);
    if (chosen != null && mounted) {
      await showAppDetailSheet(context, controller: widget.controller, app: chosen);
    }
  }

  Future<void> _quickDownload(RepoApp app, AppRelease rel, ReleaseAsset asset) async {
    final key = '${app.name}::${asset.name}';
    if (widget.controller.isDownloadInFlight(key)) {
      _snack('${asset.name} is already downloading.');
      return;
    }
    _snack(
      Platform.isAndroid
          ? 'Downloading ${asset.name} in background…'
          : 'Downloading ${asset.name}…',
    );
    final rec = await widget.controller.downloadAsset(app, rel, asset);
    if (!mounted) return;
    if (rec.status == DownloadStatus.completed) {
      if (Platform.isAndroid && asset.name.toLowerCase().endsWith('.apk')) {
        if (!rec.pendingInstall) {
          _snack('Downloaded ${asset.name} — opening installer.');
        }
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Saved ${asset.name}'),
            action: SnackBarAction(
              label: Platform.isWindows ? 'Reveal' : 'Open',
              onPressed: () {
                if (Platform.isWindows) {
                  widget.controller.platform.revealInExplorer(rec.localPath);
                } else {
                  widget.controller.platform.openDownloadedFile(rec.localPath);
                }
              },
            ),
          ),
        );
      }
    } else if (rec.status == DownloadStatus.failed) {
      _snack(rec.errorMessage ?? 'Download failed.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;

        if (!ctrl.initialized) {
          return const Scaffold(
            body: CinemaBackdrop(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _BrandCrest(size: 56),
                    SizedBox(height: 18),
                    SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: CinemaColors.crimson,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        if (ctrl.shouldLockEntireApp) {
          return BiometricLockGate(controller: ctrl, fullScreen: true);
        }

        final width = MediaQuery.sizeOf(context).width;
        final isDesktop = width >= 920;

        return CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.keyK, control: true): _openSearchPalette,
            const SingleActivator(LogicalKeyboardKey.keyK, meta: true): _openSearchPalette,
            const SingleActivator(LogicalKeyboardKey.keyR, control: true): () =>
                ctrl.syncNow(silent: false),
            const SingleActivator(LogicalKeyboardKey.keyL, control: true): () {
              if (ctrl.isVaultUnlocked && ctrl.canLockWithAuth && ctrl.lockEnabled) {
                ctrl.lockVault();
                _snack('Vault locked.');
              }
            },
          },
          child: Focus(
            autofocus: true,
            child: Scaffold(
              body: CinemaBackdrop(
                child: SafeArea(
                  child: Row(
                    children: [
                      if (isDesktop) _buildSideRail(ctrl),
                      Expanded(
                        child: Column(
                          children: [
                            _buildTopBar(ctrl, isDesktop),
                            if (ctrl.selfUpdate?.hasUpdate == true)
                              _buildUpdateBanner(ctrl),
                            if (ctrl.pendingInstallDownloads.isNotEmpty)
                              _buildPendingInstallBanner(ctrl),
                            Expanded(
                              child: IndexedStack(
                                index: _tab,
                                children: [
                                  _buildPortfolioTab(ctrl, width),
                                  _buildVaultTab(ctrl, width),
                                  _buildRadarAndDownloadsTab(ctrl),
                                  _buildSettingsTab(ctrl),
                                ],
                              ),
                            ),
                            if (ctrl.activeDownloads.isNotEmpty)
                              _buildActiveDownloadDock(ctrl),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              bottomNavigationBar: isDesktop ? null : _buildBottomNav(ctrl),
            ),
          ),
        );
      },
    );
  }

  Widget _buildSideRail(HubController ctrl) {
    final navItems = [
      (Icons.auto_awesome_mosaic_rounded, 'Portfolio', 0),
      (
        ctrl.isVaultUnlocked ? Icons.lock_open_rounded : Icons.fingerprint_rounded,
        'Vault',
        ctrl.privateReleasedCount,
      ),
      (
        Icons.radar_rounded,
        'Radar',
        ctrl.unseenRadarCount + ctrl.activeDownloadCount,
      ),
      (Icons.tune_rounded, 'Settings', ctrl.selfUpdate?.hasUpdate == true ? 1 : 0),
    ];

    return Container(
      width: 232,
      decoration: const BoxDecoration(
        color: Color(0xB808080E),
        border: Border(right: BorderSide(color: CinemaColors.border)),
      ),
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              _BrandCrest(size: 38),
              SizedBox(width: 11),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'DaliHub',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.4,
                    ),
                  ),
                  Text(
                    'DALI951 · v$kAppVersion',
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 9.5,
                      letterSpacing: 1.1,
                      color: CinemaColors.textDim,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 26),
          ...List.generate(navItems.length, (i) {
            final (icon, label, badge) = navItems[i];
            final active = _tab == i;
            return Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => setState(() => _tab = i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    color: active
                        ? CinemaColors.crimson.withValues(alpha: 0.16)
                        : Colors.transparent,
                    border: Border.all(
                      color: active
                          ? CinemaColors.crimson.withValues(alpha: 0.45)
                          : Colors.transparent,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        icon,
                        size: 19,
                        color: active ? const Color(0xFFFECDD3) : CinemaColors.textMuted,
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Text(
                          label,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                            color: active ? Colors.white : CinemaColors.textMuted,
                          ),
                        ),
                      ),
                      if (badge > 0)
                        StatusPill(
                          label: '$badge',
                          color: i == 1 ? CinemaColors.gold : CinemaColors.crimson,
                          filled: i != 1,
                        ),
                    ],
                  ),
                ),
              ),
            );
          }),
          const Spacer(),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              color: Colors.white.withValues(alpha: 0.03),
              border: Border.all(color: CinemaColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: ctrl.hasToken ? CinemaColors.mint : CinemaColors.gold,
                      ),
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        ctrl.hasToken ? '@${ctrl.viewerLogin}' : 'Public Mode',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  ctrl.lastSyncedAt != null
                      ? 'Synced ${formatRelativeTime(ctrl.lastSyncedAt)} (${ctrl.syncSource})'
                      : 'Ready to sync',
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 10,
                    color: CinemaColors.textDim,
                  ),
                ),
                if (ctrl.isVaultUnlocked && ctrl.canLockWithAuth && ctrl.lockEnabled) ...[
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () {
                        ctrl.lockVault();
                        _snack('Vault locked.');
                      },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFFDA4AF),
                        side: BorderSide(color: CinemaColors.crimson.withValues(alpha: 0.4)),
                        visualDensity: VisualDensity.compact,
                        shape: const StadiumBorder(),
                      ),
                      icon: const Icon(Icons.lock_rounded, size: 13.5),
                      label: const Text('Lock (Ctrl+L)', style: TextStyle(fontSize: 11.5)),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomNav(HubController ctrl) {
    return Container(
      decoration: const BoxDecoration(
        color: Color(0xEC09090F),
        border: Border(top: BorderSide(color: CinemaColors.border)),
      ),
      child: NavigationBar(
        selectedIndex: _tab,
        height: 66,
        backgroundColor: Colors.transparent,
        indicatorColor: CinemaColors.crimson.withValues(alpha: 0.2),
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.auto_awesome_mosaic_outlined),
            selectedIcon: Icon(Icons.auto_awesome_mosaic_rounded, color: Color(0xFFFECDD3)),
            label: 'Portfolio',
          ),
          NavigationDestination(
            icon: Icon(ctrl.isVaultUnlocked ? Icons.lock_open_rounded : Icons.fingerprint_rounded),
            selectedIcon: Icon(
              ctrl.isVaultUnlocked ? Icons.lock_open_rounded : Icons.fingerprint_rounded,
              color: CinemaColors.gold,
            ),
            label: 'Vault',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: (ctrl.unseenRadarCount + ctrl.activeDownloadCount) > 0,
              label: Text('${ctrl.unseenRadarCount + ctrl.activeDownloadCount}'),
              child: const Icon(Icons.radar_rounded),
            ),
            label: 'Radar',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: ctrl.selfUpdate?.hasUpdate == true,
              child: const Icon(Icons.tune_rounded),
            ),
            label: 'Settings',
          ),
        ],
      ),
    );
  }

  Widget _buildTopBar(HubController ctrl, bool isDesktop) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: isDesktop ? 28 : 16, vertical: 12),
      decoration: const BoxDecoration(
        color: Color(0x9906060A),
        border: Border(bottom: BorderSide(color: CinemaColors.border)),
      ),
      child: Row(
        children: [
          if (!isDesktop) ...[
            const _BrandCrest(size: 32),
            const SizedBox(width: 10),
            const Text(
              'DaliHub',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, letterSpacing: -0.4),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Align(
              alignment: isDesktop ? Alignment.centerLeft : Alignment.center,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: InkWell(
                  borderRadius: BorderRadius.circular(99),
                  onTap: _openSearchPalette,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(99),
                      color: Colors.white.withValues(alpha: 0.045),
                      border: Border.all(color: CinemaColors.border),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.search_rounded, size: 16, color: CinemaColors.textMuted),
                        const SizedBox(width: 9),
                        const Expanded(
                          child: Text(
                            'Quick jump: apps, .apk, .exe, tags…',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 13, color: CinemaColors.textDim),
                          ),
                        ),
                        if (isDesktop)
                          const StatusPill(label: 'CTRL K', color: CinemaColors.textDim),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          IconButton(
            tooltip: 'Sync GitHub releases now',
            onPressed: ctrl.syncing
                ? null
                : () async {
                    await ctrl.syncNow(silent: false);
                    if (ctrl.syncError != null) {
                      _snack('Sync error: ${ctrl.syncError}');
                    } else {
                      _snack('Synced ${ctrl.vaultApps.length} repos from GitHub.');
                    }
                  },
            icon: ctrl.syncing
                ? const SizedBox(
                    width: 17,
                    height: 17,
                    child: CircularProgressIndicator(strokeWidth: 2, color: CinemaColors.crimson),
                  )
                : const Icon(Icons.refresh_rounded, size: 20),
          ),
          if (!isDesktop && ctrl.isVaultUnlocked && ctrl.canLockWithAuth && ctrl.lockEnabled)
            IconButton(
              tooltip: 'Lock Vault',
              onPressed: () {
                ctrl.lockVault();
                _snack('Vault locked.');
              },
              icon: const Icon(Icons.lock_outline_rounded, size: 20, color: Color(0xFFFDA4AF)),
            ),
        ],
      ),
    );
  }

  Widget _buildUpdateBanner(HubController ctrl) {
    final upd = ctrl.selfUpdate!;
    final dl = ctrl.selfUpdateDownload;
    final busy = ctrl.isSelfUpdating;
    final ready = dl != null &&
        dl.status == DownloadStatus.completed &&
        File(dl.localPath).existsSync();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            CinemaColors.crimson.withValues(alpha: 0.24),
            CinemaColors.gold.withValues(alpha: 0.14),
          ],
        ),
        border: const Border(bottom: BorderSide(color: CinemaColors.borderBright)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Icon(Icons.system_update_rounded, size: 18, color: CinemaColors.gold),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  busy
                      ? 'Downloading DaliHub ${upd.latestTag} (${((dl?.progress ?? 0) * 100).toStringAsFixed(0)}%)'
                          '${(dl?.bytesPerSec ?? 0) > 0 ? ' · ${formatBytes(dl!.bytesPerSec.round())}/s' : ''}'
                          '${(dl?.etaLabel ?? '').isNotEmpty ? ' · ${dl!.etaLabel}' : ''}'
                      : ready
                          ? 'DaliHub ${upd.latestTag} downloaded — ready to install!'
                          : 'DaliHub ${upd.latestTag} is available (you have v$kAppVersion)',
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
              if (busy)
                TextButton.icon(
                  onPressed: ctrl.cancelSelfUpdate,
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFFFECDD3),
                    visualDensity: VisualDensity.compact,
                  ),
                  icon: const Icon(Icons.stop_circle_outlined, size: 15),
                  label: const Text('Stop', style: TextStyle(fontSize: 12)),
                )
              else if (ready && Platform.isAndroid)
                FilledButton.icon(
                  onPressed: () async {
                    final r = await ctrl.installApkWithAutoLockGrace(dl.localPath, key: dl.key);
                    if (r == 'permission_required') {
                      _snack('Allow "Install unknown apps" for DaliHub, then tap Install again.');
                    }
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: CinemaColors.mint,
                    foregroundColor: const Color(0xFF032117),
                    visualDensity: VisualDensity.compact,
                    shape: const StadiumBorder(),
                  ),
                  icon: const Icon(Icons.install_mobile_rounded, size: 15),
                  label: const Text('Install Now', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                )
              else
                FilledButton(
                  onPressed: busy
                      ? null
                      : () async {
                          final msg = await ctrl.downloadAndApplySelfUpdate();
                          _snack(msg);
                        },
                  style: FilledButton.styleFrom(
                    backgroundColor: CinemaColors.crimson,
                    foregroundColor: Colors.white,
                    visualDensity: VisualDensity.compact,
                    shape: const StadiumBorder(),
                  ),
                  child: const Text('Update Now', style: TextStyle(fontSize: 12)),
                ),
            ],
          ),
          if (busy) ...[
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                value: (dl != null && dl.totalBytes > 0) ? dl.progress : null,
                minHeight: 3.5,
                color: CinemaColors.gold,
                backgroundColor: Colors.white.withValues(alpha: 0.12),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPendingInstallBanner(HubController ctrl) {
    final pending = ctrl.pendingInstallDownloads;
    if (pending.isEmpty) return const SizedBox.shrink();
    final first = pending.first;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
      decoration: BoxDecoration(
        color: CinemaColors.mint.withValues(alpha: 0.14),
        border: Border(bottom: BorderSide(color: CinemaColors.mint.withValues(alpha: 0.4))),
      ),
      child: Row(
        children: [
          const Icon(Icons.install_mobile_rounded, size: 18, color: CinemaColors.mint),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              pending.length == 1
                  ? '${first.appTitle} ${first.tagName} finished downloading in background'
                  : '${pending.length} APKs finished downloading in background',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
          FilledButton(
            onPressed: () async {
              final r = await ctrl.installApkWithAutoLockGrace(first.localPath, key: first.key);
              if (r == 'permission_required') {
                _snack('Enable "Install unknown apps" for DaliHub, then tap Install again.');
              }
            },
            style: FilledButton.styleFrom(
              backgroundColor: CinemaColors.mint,
              foregroundColor: const Color(0xFF032117),
              visualDensity: VisualDensity.compact,
              shape: const StadiumBorder(),
            ),
            child: const Text('Install APK', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }

  Widget _buildActiveDownloadDock(HubController ctrl) {
    final active = ctrl.activeDownloads;
    if (active.isEmpty) return const SizedBox.shrink();
    final primary = active.first;
    final pct = (primary.progress * 100).toStringAsFixed(0);
    final speed = primary.bytesPerSec > 0 ? ' · ${formatBytes(primary.bytesPerSec.round())}/s' : '';
    final eta = primary.etaLabel.isNotEmpty ? ' · ${primary.etaLabel}' : '';

    return InkWell(
      onTap: () => setState(() => _tab = 2),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
        decoration: const BoxDecoration(
          color: Color(0xF010101A),
          border: Border(top: BorderSide(color: CinemaColors.borderBright)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const SizedBox(
                  width: 15,
                  height: 15,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: CinemaColors.mint,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        active.length == 1
                            ? 'Downloading ${primary.appTitle} ${primary.tagName}'
                            : 'Downloading ${active.length} files · ${primary.appTitle}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        '$pct% · ${formatBytes(primary.receivedBytes)} / ${formatBytes(primary.totalBytes)}$speed$eta'
                        '${Platform.isAndroid ? ' · Active in background' : ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 10.5,
                          color: CinemaColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton.icon(
                  onPressed: () => ctrl.cancelDownload(primary.key),
                  style: TextButton.styleFrom(
                    foregroundColor: CinemaColors.crimson,
                    visualDensity: VisualDensity.compact,
                  ),
                  icon: const Icon(Icons.stop_circle_outlined, size: 15),
                  label: const Text('Stop', style: TextStyle(fontSize: 11.5)),
                ),
              ],
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                value: primary.totalBytes > 0 ? primary.progress : null,
                minHeight: 3.5,
                color: CinemaColors.mint,
                backgroundColor: Colors.white.withValues(alpha: 0.08),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------- Tab 0: Public Cinema Portfolio ----------
  Widget _buildPortfolioTab(HubController ctrl, double screenW) {
    final apps = ctrl.filteredPortfolioApps;
    final isWide = screenW >= 1060;
    final padH = screenW >= 920 ? 28.0 : 16.0;

    return RefreshIndicator(
      color: CinemaColors.crimson,
      onRefresh: () => ctrl.syncNow(silent: false),
      child: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(padH, 24, padH, 12),
            sliver: SliverToBoxAdapter(
              child: isWide
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(flex: 11, child: _buildHeroCopy(ctrl)),
                        const SizedBox(width: 28),
                        Expanded(
                          flex: 10,
                          child: SpotlightHero(
                            featured: ctrl.featuredApps,
                            onInspect: (a) =>
                                showAppDetailSheet(context, controller: ctrl, app: a),
                            onDownload: _quickDownload,
                          ),
                        ),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildHeroCopy(ctrl),
                        const SizedBox(height: 22),
                        SpotlightHero(
                          featured: ctrl.featuredApps,
                          onInspect: (a) =>
                              showAppDetailSheet(context, controller: ctrl, app: a),
                          onDownload: _quickDownload,
                        ),
                      ],
                    ),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(padH, 18, padH, 14),
            sliver: SliverToBoxAdapter(
              child: _buildFilterContainer(
                searchController: _pubSearchCtrl,
                searchValue: ctrl.portfolioSearch,
                onSearchChanged: (v) => ctrl.updatePortfolioFilter(search: v),
                platformValue: ctrl.portfolioPlatform,
                onPlatformChanged: (v) => ctrl.updatePortfolioFilter(platform: v),
                sortValue: ctrl.portfolioSort,
                onSortChanged: (v) => ctrl.updatePortfolioFilter(sort: v),
                showUnreleased: ctrl.portfolioShowUnreleased,
                onUnreleasedChanged: (v) => ctrl.updatePortfolioFilter(showUnreleased: v),
                leadingChips: _kCategories.map((c) {
                  final active = ctrl.portfolioCategory == c;
                  return _FilterChipPill(
                    label: c,
                    active: active,
                    onTap: () => ctrl.updatePortfolioFilter(category: c),
                  );
                }).toList(),
                countLabel: '${apps.length} public ${apps.length == 1 ? 'app' : 'apps'}',
              ),
            ),
          ),
          _buildAppSliverGrid(
            ctrl: ctrl,
            apps: apps,
            padH: padH,
            showVisibility: false,
            allowPin: false,
            onReset: () {
              _pubSearchCtrl.clear();
              ctrl.resetPortfolioFilters();
            },
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 40)),
        ],
      ),
    );
  }

  Widget _buildHeroCopy(HubController ctrl) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const StatusPill(
          label: 'MOHAMED ALI OTHMAN · @DALI951',
          color: CinemaColors.crimson,
        ),
        const SizedBox(height: 16),
        ShaderMask(
          shaderCallback: (bounds) => const LinearGradient(
            colors: [Colors.white, Color(0xFFFDA4AF), Color(0xFFFDE68A)],
          ).createShader(bounds),
          child: const Text(
            'Software built like cinema.\nLocal-first. Yours.',
            style: TextStyle(
              fontSize: 38,
              fontWeight: FontWeight.w900,
              letterSpacing: -1.3,
              height: 1.04,
              color: Colors.white,
            ),
          ),
        ),
        const SizedBox(height: 14),
        const Text(
          'Every Android APK, Windows app, browser extension, and BYOK Gemini tool auto-detected directly from GitHub Releases — clean, fast, and zero middlemen.',
          style: TextStyle(fontSize: 15, color: CinemaColors.textMuted, height: 1.55),
        ),
        const SizedBox(height: 18),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            FilledButton.icon(
              onPressed: () => setState(() => _tab = 1),
              style: FilledButton.styleFrom(
                backgroundColor: CinemaColors.crimson,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
                shape: const StadiumBorder(),
              ),
              icon: const Icon(Icons.fingerprint_rounded, size: 18),
              label: const Text('Open Personal Vault', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
            OutlinedButton.icon(
              onPressed: () => ctrl.platform.openExternalUrl('https://github.com/DALI951'),
              style: OutlinedButton.styleFrom(
                foregroundColor: CinemaColors.text,
                side: const BorderSide(color: CinemaColors.borderBright),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                shape: const StadiumBorder(),
              ),
              icon: const Icon(Icons.north_east_rounded, size: 15),
              label: const Text('GitHub Profile'),
            ),
          ],
        ),
        const SizedBox(height: 24),
        const Divider(height: 1, color: CinemaColors.border),
        const SizedBox(height: 18),
        Wrap(
          spacing: 28,
          runSpacing: 14,
          children: [
            _StatBlock(value: '${ctrl.publicReleasedCount}', label: 'Public Releases'),
            _StatBlock(value: '${ctrl.publicApps.length}', label: 'Public Repos'),
            _StatBlock(value: '${ctrl.androidReleasedCount}', label: 'Android APKs'),
            _StatBlock(value: '${ctrl.totalBinaryAssetsCount}', label: 'Direct Binaries'),
          ],
        ),
      ],
    );
  }

  // ---------- Tab 1: Personal Fingerprint-Locked Release Vault ----------
  Widget _buildVaultTab(HubController ctrl, double screenW) {
    if (!ctrl.isVaultUnlocked) {
      return BiometricLockGate(controller: ctrl, fullScreen: false);
    }

    final apps = ctrl.filteredVaultApps;
    final padH = screenW >= 920 ? 28.0 : 16.0;

    return RefreshIndicator(
      color: CinemaColors.gold,
      onRefresh: () => ctrl.syncNow(silent: false),
      child: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(padH, 22, padH, 12),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Header banner
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(24),
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: ctrl.hasToken
                            ? [
                                CinemaColors.mint.withValues(alpha: 0.14),
                                CinemaColors.sky.withValues(alpha: 0.08),
                              ]
                            : [
                                CinemaColors.gold.withValues(alpha: 0.15),
                                CinemaColors.crimson.withValues(alpha: 0.10),
                              ],
                      ),
                      border: Border.all(
                        color: (ctrl.hasToken ? CinemaColors.mint : CinemaColors.gold)
                            .withValues(alpha: 0.35),
                      ),
                    ),
                    child: Wrap(
                      spacing: 16,
                      runSpacing: 14,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                StatusPill(
                                  label: ctrl.hasToken ? 'VAULT UNLOCKED' : 'TOKEN NEEDED',
                                  icon: ctrl.hasToken
                                      ? Icons.verified_user_rounded
                                      : Icons.key_rounded,
                                  color: ctrl.hasToken ? CinemaColors.mint : CinemaColors.gold,
                                ),
                                if (ctrl.biometrics.isSupported && ctrl.lockEnabled) ...[
                                  const SizedBox(width: 8),
                                  StatusPill(
                                    label: ctrl.biometrics.label.toUpperCase(),
                                    icon: Icons.fingerprint_rounded,
                                    color: CinemaColors.textMuted,
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 10),
                            Text(
                              ctrl.hasToken
                                  ? 'Personal Release Vault (@${ctrl.viewerLogin})'
                                  : 'Connect GitHub to unlock Private Releases',
                              style: const TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w900,
                                letterSpacing: -0.5,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              ctrl.hasToken
                                  ? '${ctrl.publicReleasedCount} public releases  ·  ${ctrl.privateReleasedCount} private releases (${ctrl.privateTotalCount} private repos total)'
                                  : 'Currently showing ${ctrl.publicReleasedCount} public releases. Add your local PAT to pull private apps (luna, futureself, arcade, LifeOS…) in 1 request.',
                              style: const TextStyle(
                                fontSize: 13,
                                color: CinemaColors.textMuted,
                              ),
                            ),
                          ],
                        ),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            FilledButton.icon(
                              onPressed: () => showVaultSetupDialog(context, controller: ctrl),
                              style: FilledButton.styleFrom(
                                backgroundColor: ctrl.hasToken
                                    ? Colors.white.withValues(alpha: 0.1)
                                    : CinemaColors.crimson,
                                foregroundColor: Colors.white,
                                shape: const StadiumBorder(),
                              ),
                              icon: const Icon(Icons.key_rounded, size: 16),
                              label: Text(ctrl.hasToken ? 'Manage Token' : 'Connect Token'),
                            ),
                            if (ctrl.canLockWithAuth && ctrl.lockEnabled)
                              OutlinedButton.icon(
                                onPressed: () {
                                  ctrl.lockVault();
                                  _snack('Vault locked.');
                                },
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: const Color(0xFFFDA4AF),
                                  side: BorderSide(
                                    color: CinemaColors.crimson.withValues(alpha: 0.45),
                                  ),
                                  shape: const StadiumBorder(),
                                ),
                                icon: const Icon(Icons.lock_rounded, size: 15),
                                label: const Text('Lock Now'),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  _buildFilterContainer(
                    searchController: _vaultSearchCtrl,
                    searchValue: ctrl.vaultSearch,
                    onSearchChanged: (v) => ctrl.updateVaultFilter(search: v),
                    platformValue: ctrl.vaultPlatform,
                    onPlatformChanged: (v) => ctrl.updateVaultFilter(platform: v),
                    sortValue: ctrl.vaultSort,
                    onSortChanged: (v) => ctrl.updateVaultFilter(sort: v),
                    showUnreleased: ctrl.vaultShowUnreleased,
                    onUnreleasedChanged: (v) => ctrl.updateVaultFilter(showUnreleased: v),
                    leadingChips: [
                      _FilterChipPill(
                        label: 'All',
                        active: ctrl.vaultVisibility == 'all',
                        onTap: () => ctrl.updateVaultFilter(visibility: 'all'),
                      ),
                      _FilterChipPill(
                        label: 'Public (${ctrl.publicReleasedCount})',
                        active: ctrl.vaultVisibility == 'public',
                        accent: CinemaColors.mint,
                        onTap: () => ctrl.updateVaultFilter(visibility: 'public'),
                      ),
                      _FilterChipPill(
                        label: 'Private (${ctrl.privateReleasedCount})',
                        active: ctrl.vaultVisibility == 'private',
                        accent: CinemaColors.gold,
                        icon: Icons.lock_rounded,
                        onTap: () => ctrl.updateVaultFilter(visibility: 'private'),
                      ),
                      _FilterChipPill(
                        label: 'Pinned ★',
                        active: ctrl.vaultOnlyPinned,
                        accent: CinemaColors.gold,
                        onTap: () =>
                            ctrl.updateVaultFilter(onlyPinned: !ctrl.vaultOnlyPinned),
                      ),
                      _FilterChipPill(
                        label: 'New / Updates',
                        active: ctrl.vaultOnlyUpdates,
                        accent: CinemaColors.sky,
                        onTap: () =>
                            ctrl.updateVaultFilter(onlyUpdates: !ctrl.vaultOnlyUpdates),
                      ),
                    ],
                    countLabel: '${apps.length} matching ${apps.length == 1 ? 'repo' : 'repos'}',
                  ),
                ],
              ),
            ),
          ),
          _buildAppSliverGrid(
            ctrl: ctrl,
            apps: apps,
            padH: padH,
            showVisibility: true,
            allowPin: true,
            onReset: () {
              _vaultSearchCtrl.clear();
              ctrl.resetVaultFilters();
            },
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 40)),
        ],
      ),
    );
  }

  // ---------- Tab 2: Auto-Detection Radar & Downloads Manager ----------
  Widget _buildRadarAndDownloadsTab(HubController ctrl) {
    final events = ctrl.radarEvents;
    final downloads = ctrl.downloadList;

    return ListView(
      padding: const EdgeInsets.all(22),
      children: [
        // Downloads Manager
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'LOCAL BINARIES',
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 10.5,
                    letterSpacing: 1.5,
                    color: CinemaColors.sky,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                const Text(
                  'Downloads & Installers',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
                ),
                if (ctrl.downloadsStorageBytes > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      'Cached on device: ${formatBytes(ctrl.downloadsStorageBytes)}'
                      '${Platform.isAndroid ? ' · Background service enabled' : ''}',
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11,
                        color: CinemaColors.textDim,
                      ),
                    ),
                  ),
              ],
            ),
            Wrap(
              spacing: 8,
              children: [
                if (downloads.any((d) => d.status != DownloadStatus.downloading))
                  OutlinedButton.icon(
                    onPressed: () async {
                      final count = await ctrl.clearCompletedDownloads();
                      _snack('Cleared $count downloaded ${count == 1 ? 'file' : 'files'}.');
                    },
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      shape: const StadiumBorder(),
                    ),
                    icon: const Icon(Icons.cleaning_services_outlined, size: 15),
                    label: const Text('Clear'),
                  ),
                if (Platform.isWindows)
                  OutlinedButton.icon(
                    onPressed: () async {
                      final dir = await ctrl.platform.getDownloadsRoot();
                      await Process.start('explorer.exe', [dir.path], mode: ProcessStartMode.detached);
                    },
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      shape: const StadiumBorder(),
                    ),
                    icon: const Icon(Icons.folder_open_rounded, size: 16),
                    label: const Text('Open Folder'),
                  ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (downloads.isEmpty)
          _EmptyBox(
            icon: Icons.download_for_offline_outlined,
            title: 'No downloaded files yet',
            subtitle: Platform.isAndroid
                ? 'Tap any release APK on Portfolio or Vault — downloads continue safely in the background even if you switch apps.'
                : 'Tap any release file on Portfolio or Vault to download & install directly here.',
          )
        else
          ...downloads.map((d) {
            final isDl = d.status == DownloadStatus.downloading;
            final isOk = d.status == DownloadStatus.completed;
            final isFailed = d.status == DownloadStatus.failed;
            final isCancelled = d.status == DownloadStatus.cancelled;
            final isApk = d.assetName.toLowerCase().endsWith('.apk');
            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                color: CinemaColors.surface,
                border: Border.all(
                  color: d.pendingInstall
                      ? CinemaColors.mint.withValues(alpha: 0.55)
                      : isFailed
                          ? CinemaColors.crimson.withValues(alpha: 0.45)
                          : CinemaColors.border,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  d.appTitle,
                                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                                ),
                                StatusPill(label: d.tagName, color: Colors.white),
                                if (d.pendingInstall)
                                  const StatusPill(
                                    label: 'READY TO INSTALL',
                                    color: CinemaColors.mint,
                                    filled: true,
                                  )
                                else if (isFailed)
                                  const StatusPill(
                                    label: 'FAILED',
                                    color: CinemaColors.crimson,
                                    filled: true,
                                  )
                                else if (isCancelled)
                                  const StatusPill(
                                    label: 'CANCELLED',
                                    color: CinemaColors.textDim,
                                  ),
                                if (d.isPrivate)
                                  const Icon(Icons.lock_rounded, size: 13, color: CinemaColors.gold),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '${d.assetName}  ·  ${formatBytes(d.totalBytes > 0 ? d.totalBytes : d.receivedBytes)}  ·  ${formatRelativeTime(d.updatedAt)}',
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 11,
                                color: CinemaColors.textDim,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (isDl)
                        TextButton.icon(
                          onPressed: () => ctrl.cancelDownload(d.key),
                          style: TextButton.styleFrom(
                            foregroundColor: CinemaColors.crimson,
                            visualDensity: VisualDensity.compact,
                          ),
                          icon: const Icon(Icons.stop_circle_outlined, size: 16),
                          label: const Text('Stop'),
                        )
                      else ...[
                        if (isOk)
                          FilledButton.tonal(
                            onPressed: () async {
                              try {
                                if (Platform.isAndroid && isApk) {
                                  final r = await ctrl.installApkWithAutoLockGrace(
                                    d.localPath,
                                    key: d.key,
                                  );
                                  if (r == 'permission_required') {
                                    _snack('Enable "Install unknown apps" for DaliHub, then tap Install again.');
                                  }
                                } else {
                                  await ctrl.platform.openDownloadedFile(d.localPath);
                                }
                              } catch (e) {
                                _snack('Could not open file: $e');
                              }
                            },
                            style: FilledButton.styleFrom(
                              backgroundColor: d.pendingInstall
                                  ? CinemaColors.mint
                                  : null,
                              foregroundColor: d.pendingInstall
                                  ? const Color(0xFF032117)
                                  : null,
                              visualDensity: VisualDensity.compact,
                              shape: const StadiumBorder(),
                            ),
                            child: Text(
                              Platform.isAndroid && isApk ? 'Install APK' : 'Open',
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ),
                        if (isFailed || isCancelled)
                          FilledButton.tonalIcon(
                            onPressed: () async {
                              final retried = await ctrl.retryDownload(d);
                              if (retried == null) {
                                _snack('Could not locate release to retry. Sync catalog first.');
                              }
                            },
                            style: FilledButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              shape: const StadiumBorder(),
                            ),
                            icon: const Icon(Icons.refresh_rounded, size: 15),
                            label: const Text('Retry'),
                          ),
                        if (isOk && Platform.isWindows)
                          IconButton(
                            tooltip: 'Show in Explorer',
                            onPressed: () => ctrl.platform.revealInExplorer(d.localPath),
                            icon: const Icon(Icons.folder_open_rounded, size: 18),
                          ),
                        IconButton(
                          tooltip: 'Delete file',
                          onPressed: () => ctrl.deleteDownload(d.key),
                          icon: const Icon(Icons.delete_outline_rounded, size: 18),
                        ),
                      ],
                    ],
                  ),
                  if (isDl) ...[
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: LinearProgressIndicator(
                        value: d.totalBytes > 0 ? d.progress : null,
                        minHeight: 5,
                        color: CinemaColors.mint,
                        backgroundColor: Colors.white.withValues(alpha: 0.08),
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      '${(d.progress * 100).toStringAsFixed(0)}% · ${formatBytes(d.receivedBytes)} / ${formatBytes(d.totalBytes)}'
                      '${d.bytesPerSec > 0 ? ' · ${formatBytes(d.bytesPerSec.round())}/s' : ''}'
                      '${d.etaLabel.isNotEmpty ? ' · ${d.etaLabel}' : ''}'
                      '${Platform.isAndroid ? ' · Continues in background' : ''}',
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 10.5,
                        color: CinemaColors.textMuted,
                      ),
                    ),
                  ],
                  if (isFailed && d.errorMessage != null && d.errorMessage!.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      d.errorMessage!,
                      style: const TextStyle(fontSize: 11.5, color: Color(0xFFFDA4AF)),
                    ),
                  ],
                ],
              ),
            );
          }),

        const SizedBox(height: 28),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'AUTO-DETECTION RADAR',
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 10.5,
                    letterSpacing: 1.5,
                    color: CinemaColors.crimson,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                SizedBox(height: 3),
                Text(
                  'Release Activity Feed',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              children: [
                if (ctrl.unseenRadarCount > 0)
                  OutlinedButton(
                    onPressed: ctrl.markAllRadarSeen,
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      shape: const StadiumBorder(),
                    ),
                    child: const Text('Mark Seen'),
                  ),
                FilledButton.tonalIcon(
                  onPressed: ctrl.syncing ? null : () => ctrl.syncNow(silent: false),
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    shape: const StadiumBorder(),
                  ),
                  icon: const Icon(Icons.radar_rounded, size: 16),
                  label: const Text('Scan Now'),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (events.isEmpty)
          _EmptyBox(
            icon: Icons.radar_rounded,
            title: 'Radar is listening',
            subtitle: 'New repositories and version bumps appear here automatically on every sync.',
          )
        else
          ...events.map((ev) {
            return InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () {
                final pool = ctrl.isVaultUnlocked ? ctrl.vaultApps : ctrl.publicApps;
                final match = pool.where((a) => a.name == ev.repo).firstOrNull;
                if (match != null) {
                  showAppDetailSheet(context, controller: ctrl, app: match);
                }
              },
              child: Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  color: CinemaColors.surface,
                  border: Border.all(
                    color: ev.unseen
                        ? CinemaColors.crimson.withValues(alpha: 0.5)
                        : CinemaColors.border,
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                ev.displayName,
                                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
                              ),
                              if (ev.isPrivate) ...[
                                const SizedBox(width: 6),
                                const Icon(Icons.lock_rounded, size: 12.5, color: CinemaColors.gold),
                              ],
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            ev.detail,
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 11.5,
                              color: CinemaColors.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        StatusPill(
                          label: ev.kind,
                          color: ev.kind == 'NEW APP'
                              ? CinemaColors.mint
                              : ev.kind == 'NEW RELEASE'
                                  ? CinemaColors.crimson
                                  : CinemaColors.textMuted,
                          filled: ev.unseen,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          formatRelativeTime(ev.at),
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 10,
                            color: CinemaColors.textDim,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }

  // ---------- Tab 3: Security, Sync & Self-Updater Settings ----------
  Widget _buildSettingsTab(HubController ctrl) {
    final upd = ctrl.selfUpdate;
    final updDl = ctrl.selfUpdateDownload;
    final updating = ctrl.isSelfUpdating;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 740),
        child: ListView(
          padding: const EdgeInsets.all(22),
          children: [
            const Text(
              'CONTROL CENTER',
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 10.5,
                letterSpacing: 1.5,
                color: CinemaColors.crimson,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Security, Sync & Updates',
              style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 20),

            // Security Card
            _SettingsSection(
              title: 'Biometric & Vault Lock',
              icon: Icons.fingerprint_rounded,
              children: [
                SwitchListTile(
                  value: ctrl.lockEnabled,
                  activeThumbColor: CinemaColors.crimson,
                  title: Text('Enable ${ctrl.biometrics.label} / PIN Lock'),
                  subtitle: Text(
                    ctrl.biometrics.isSupported
                        ? 'Hardware ${ctrl.biometrics.label} detected & ready.'
                        : 'No biometric sensor found — configure a Master PIN below.',
                  ),
                  onChanged: (v) => ctrl.setLockEnabled(v),
                ),
                const Divider(height: 1, color: CinemaColors.border),
                ListTile(
                  title: const Text('Protection Scope'),
                  subtitle: Text(
                    ctrl.lockMode == LockMode.vaultOnly
                        ? 'Portfolio stays public; Vault requires unlock'
                        : 'Entire app locked immediately on launch',
                  ),
                  trailing: SegmentedButton<LockMode>(
                    segments: const [
                      ButtonSegment(value: LockMode.vaultOnly, label: Text('Vault')),
                      ButtonSegment(value: LockMode.fullApp, label: Text('Full App')),
                    ],
                    selected: {ctrl.lockMode},
                    onSelectionChanged: (s) => ctrl.setLockMode(s.first),
                  ),
                ),
                const Divider(height: 1, color: CinemaColors.border),
                ListTile(
                  title: const Text('Auto-Lock Timeout'),
                  subtitle: const Text('Relock automatically after app moves to background'),
                  trailing: DropdownButton<int>(
                    value: ctrl.autoLockSeconds,
                    dropdownColor: CinemaColors.surfaceBright,
                    underline: const SizedBox.shrink(),
                    items: const [
                      DropdownMenuItem(value: 0, child: Text('Immediately')),
                      DropdownMenuItem(value: 60, child: Text('1 minute')),
                      DropdownMenuItem(value: 300, child: Text('5 minutes')),
                      DropdownMenuItem(value: -1, child: Text('Never')),
                    ],
                    onChanged: (v) {
                      if (v != null) ctrl.setAutoLockSeconds(v);
                    },
                  ),
                ),
                const Divider(height: 1, color: CinemaColors.border),
                ListTile(
                  title: const Text('Fallback Master PIN'),
                  subtitle: Text(
                    ctrl.hasPin
                        ? 'Salted SHA-256 PIN active in secure storage'
                        : 'Recommended backup if biometrics are unavailable',
                  ),
                  trailing: Wrap(
                    spacing: 6,
                    children: [
                      FilledButton.tonal(
                        onPressed: () => _showPinEditor(ctrl),
                        child: Text(ctrl.hasPin ? 'Change' : 'Set PIN'),
                      ),
                      if (ctrl.hasPin)
                        IconButton(
                          tooltip: 'Remove PIN',
                          onPressed: () async {
                            await ctrl.clearMasterPin();
                            _snack('Master PIN removed.');
                          },
                          icon: const Icon(Icons.delete_outline_rounded, size: 19),
                        ),
                    ],
                  ),
                ),
                if (Platform.isAndroid) ...[
                  const Divider(height: 1, color: CinemaColors.border),
                  SwitchListTile(
                    value: ctrl.secureScreenEnabled,
                    activeThumbColor: CinemaColors.crimson,
                    title: const Text('Privacy Recents Screen (FLAG_SECURE)'),
                    subtitle: const Text('Hide screen snapshot inside Android app switcher'),
                    onChanged: (v) => ctrl.setSecureScreenEnabled(v),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 16),

            // GitHub Token & Auto-Detection
            _SettingsSection(
              title: 'GitHub Connection & Auto-Sync',
              icon: Icons.hub_rounded,
              children: [
                ListTile(
                  title: const Text('GitHub Personal Access Token'),
                  subtitle: Text(
                    ctrl.hasToken
                        ? 'Connected as @${ctrl.viewerLogin} (public + private GraphQL)'
                        : 'Not connected — public catalog only',
                  ),
                  trailing: FilledButton.tonal(
                    onPressed: () => showVaultSetupDialog(context, controller: ctrl),
                    child: Text(ctrl.hasToken ? 'Update' : 'Connect'),
                  ),
                ),
                const Divider(height: 1, color: CinemaColors.border),
                ListTile(
                  title: const Text('Auto-Detect Interval'),
                  subtitle: const Text('Check for new repos and releases in background'),
                  trailing: DropdownButton<int>(
                    value: ctrl.autoSyncMinutes,
                    dropdownColor: CinemaColors.surfaceBright,
                    underline: const SizedBox.shrink(),
                    items: const [
                      DropdownMenuItem(value: 5, child: Text('Every 5 min')),
                      DropdownMenuItem(value: 15, child: Text('Every 15 min')),
                      DropdownMenuItem(value: 30, child: Text('Every 30 min')),
                      DropdownMenuItem(value: 60, child: Text('Every hour')),
                      DropdownMenuItem(value: 0, child: Text('Manual only')),
                    ],
                    onChanged: (v) {
                      if (v != null) ctrl.setAutoSyncMinutes(v);
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Background Downloads & Permissions Card
            _SettingsSection(
              title: 'Downloads & Storage',
              icon: Icons.downloading_rounded,
              children: [
                if (Platform.isAndroid) ...[
                  SwitchListTile(
                    value: ctrl.autoInstallOnAndroid,
                    activeThumbColor: CinemaColors.crimson,
                    title: const Text('Auto-Open APK Installer'),
                    subtitle: const Text(
                      'Opens Android installer right away when DaliHub is on screen; in background, posts a tap-to-install notification',
                    ),
                    onChanged: (v) => ctrl.setAutoInstallOnAndroid(v),
                  ),
                  const Divider(height: 1, color: CinemaColors.border),
                  ListTile(
                    title: const Text('Background Download Notifications'),
                    subtitle: Text(
                      ctrl.notificationsEnabled
                          ? 'Active — live progress bar and completion alerts enabled'
                          : 'Disabled — enable so Android shows live progress and install alerts',
                    ),
                    trailing: ctrl.notificationsEnabled
                        ? const StatusPill(label: 'ENABLED', color: CinemaColors.mint)
                        : FilledButton.tonal(
                            onPressed: () async {
                              final ok = await ctrl.requestAndroidNotifications();
                              if (!ok) {
                                await ctrl.platform.openNotificationSettings();
                              }
                            },
                            child: const Text('Enable'),
                          ),
                  ),
                  const Divider(height: 1, color: CinemaColors.border),
                  ListTile(
                    title: const Text('Install Unknown Apps Permission'),
                    subtitle: Text(
                      ctrl.canInstallPackages
                          ? 'Allowed — one-tap APK installs ready'
                          : 'Required by Android to install downloaded APKs',
                    ),
                    trailing: ctrl.canInstallPackages
                        ? const StatusPill(label: 'ALLOWED', color: CinemaColors.mint)
                        : FilledButton.tonal(
                            onPressed: () async {
                              ctrl.suppressAutoLockTemporarily();
                              await ctrl.platform.openInstallPermissionSettings();
                            },
                            child: const Text('Allow'),
                          ),
                  ),
                  const Divider(height: 1, color: CinemaColors.border),
                ],
                ListTile(
                  title: const Text('Downloaded Files Cache'),
                  subtitle: Text(
                    'Currently using ${formatBytes(ctrl.downloadsStorageBytes)} on this device',
                  ),
                  trailing: OutlinedButton.icon(
                    onPressed: ctrl.downloadsStorageBytes == 0
                        ? null
                        : () async {
                            final count = await ctrl.clearCompletedDownloads();
                            _snack('Cleared $count downloaded ${count == 1 ? 'file' : 'files'}.');
                          },
                    style: OutlinedButton.styleFrom(shape: const StadiumBorder()),
                    icon: const Icon(Icons.cleaning_services_outlined, size: 15),
                    label: const Text('Clear Cache'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Backup & Restore Card
            _SettingsSection(
              title: 'Metadata Backup & Restore',
              icon: Icons.backup_rounded,
              children: [
                ListTile(
                  title: const Text('Pinned Apps, Versions & Preferences'),
                  subtitle: const Text(
                    'Export or restore pins, tracked versions, and settings (GitHub token & PIN are never included)',
                  ),
                  trailing: Wrap(
                    spacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () async {
                          final json = ctrl.exportPreferencesBackupJson();
                          await Clipboard.setData(ClipboardData(text: json));
                          _snack('Backup JSON copied to clipboard.');
                        },
                        style: OutlinedButton.styleFrom(shape: const StadiumBorder()),
                        icon: const Icon(Icons.copy_rounded, size: 15),
                        label: const Text('Export'),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: () => _showBackupImportDialog(ctrl),
                        style: FilledButton.styleFrom(shape: const StadiumBorder()),
                        icon: const Icon(Icons.restore_rounded, size: 15),
                        label: const Text('Restore'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Self-Updater Card
            _SettingsSection(
              title: 'DaliHub App Updates',
              icon: Icons.system_update_rounded,
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const _BrandCrest(size: 40),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Installed: v$kAppVersion (${Platform.operatingSystem})',
                                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                                ),
                                Text(
                                  upd == null
                                      ? 'Tracks $kDefaultOwner/$kSelfRepo Releases'
                                      : upd.hasUpdate
                                          ? 'New release ready: ${upd.latestTag}'
                                          : 'Up to date (${upd.latestTag})',
                                  style: TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 11.5,
                                    color: upd?.hasUpdate == true
                                        ? CinemaColors.gold
                                        : CinemaColors.mint,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (updating) ...[
                        const SizedBox(height: 12),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(99),
                          child: LinearProgressIndicator(
                            value: updDl != null && updDl.totalBytes > 0 ? updDl.progress : null,
                            minHeight: 5,
                            color: CinemaColors.crimson,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              '${((updDl?.progress ?? 0) * 100).toStringAsFixed(0)}%'
                              '${(updDl?.bytesPerSec ?? 0) > 0 ? ' · ${formatBytes(updDl!.bytesPerSec.round())}/s' : ''}'
                              '${(updDl?.etaLabel ?? '').isNotEmpty ? ' · ${updDl!.etaLabel}' : ''}',
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 11,
                                color: CinemaColors.textMuted,
                              ),
                            ),
                            TextButton.icon(
                              onPressed: ctrl.cancelSelfUpdate,
                              style: TextButton.styleFrom(
                                foregroundColor: CinemaColors.crimson,
                                visualDensity: VisualDensity.compact,
                              ),
                              icon: const Icon(Icons.stop_circle_outlined, size: 15),
                              label: const Text('Stop'),
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        children: [
                          OutlinedButton.icon(
                            onPressed: ctrl.checkingUpdate
                                ? null
                                : () async {
                                    try {
                                      final info = await ctrl.checkForSelfUpdate(silent: false);
                                      if (info != null) {
                                        _snack(info.hasUpdate
                                            ? 'Update available: ${info.latestTag}'
                                            : 'You are on the latest version (${info.latestTag}).');
                                      }
                                    } catch (e) {
                                      _snack('Update check failed: $e');
                                    }
                                  },
                            style: OutlinedButton.styleFrom(shape: const StadiumBorder()),
                            icon: ctrl.checkingUpdate
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  )
                                : const Icon(Icons.refresh_rounded, size: 16),
                            label: const Text('Check for Updates'),
                          ),
                          if (upd?.hasUpdate == true && upd?.asset != null)
                            FilledButton.icon(
                              onPressed: updating
                                  ? null
                                  : () async {
                                      final msg = await ctrl.downloadAndApplySelfUpdate();
                                      _snack(msg);
                                    },
                              style: FilledButton.styleFrom(
                                backgroundColor: CinemaColors.crimson,
                                foregroundColor: Colors.white,
                                shape: const StadiumBorder(),
                              ),
                              icon: const Icon(Icons.download_rounded, size: 16),
                              label: Text('Install ${upd!.latestTag}'),
                            ),
                          TextButton.icon(
                            onPressed: () => ctrl.platform.openExternalUrl(
                              'https://dali951.github.io/dalihub/',
                            ),
                            icon: const Icon(Icons.public_rounded, size: 15),
                            label: const Text('Web Portfolio'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showBackupImportDialog(HubController ctrl) async {
    final textCtrl = TextEditingController();
    final imported = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: CinemaColors.surfaceSolid,
        title: const Text('Restore Backup JSON'),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Paste previously exported DaliHub backup JSON below.',
                style: TextStyle(fontSize: 12.5, color: CinemaColors.textMuted),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: textCtrl,
                maxLines: 7,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5),
                decoration: const InputDecoration(
                  hintText: '{"schema": "dalihub_backup_v1", ...}',
                ),
              ),
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: () async {
                  final clip = await Clipboard.getData(Clipboard.kTextPlain);
                  if (clip?.text != null) textCtrl.text = clip!.text!;
                },
                icon: const Icon(Icons.content_paste_rounded, size: 15),
                label: const Text('Paste from Clipboard'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, textCtrl.text.trim()),
            style: FilledButton.styleFrom(backgroundColor: CinemaColors.crimson),
            child: const Text('Restore'),
          ),
        ],
      ),
    );
    textCtrl.dispose();
    if (imported != null && imported.isNotEmpty) {
      try {
        final msg = await ctrl.importPreferencesBackupJson(imported);
        _snack(msg);
      } catch (e) {
        _snack('Restore failed: $e');
      }
    }
  }

  Future<void> _showPinEditor(HubController ctrl) async {
    final c1 = TextEditingController();
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: CinemaColors.surfaceSolid,
        title: const Text('Set Master PIN'),
        content: TextField(
          controller: c1,
          autofocus: true,
          obscureText: true,
          keyboardType: TextInputType.number,
          maxLength: 8,
          decoration: const InputDecoration(hintText: '4 to 8 digits…'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              if (c1.text.trim().length >= 4) Navigator.pop(ctx, true);
            },
            style: FilledButton.styleFrom(backgroundColor: CinemaColors.crimson),
            child: const Text('Save PIN'),
          ),
        ],
      ),
    );
    if (saved == true && c1.text.trim().length >= 4) {
      await ctrl.setMasterPin(c1.text.trim());
      _snack('Master PIN saved securely.');
    }
    c1.dispose();
  }

  // ---------- Shared Filter Bar & Sliver Grid ----------
  Widget _buildFilterContainer({
    required TextEditingController searchController,
    required String searchValue,
    required ValueChanged<String> onSearchChanged,
    required String platformValue,
    required ValueChanged<String> onPlatformChanged,
    required String sortValue,
    required ValueChanged<String> onSortChanged,
    required bool showUnreleased,
    required ValueChanged<bool> onUnreleasedChanged,
    required List<Widget> leadingChips,
    required String countLabel,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        color: const Color(0xC40E0E16),
        border: Border.all(color: CinemaColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: searchController,
            onChanged: onSearchChanged,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search_rounded, size: 19),
              hintText: 'Filter by app name, repo, tag, language, or .apk / .exe filename…',
              suffixIcon: searchValue.isNotEmpty
                  ? IconButton(
                      onPressed: () {
                        searchController.clear();
                        onSearchChanged('');
                      },
                      icon: const Icon(Icons.close_rounded, size: 17),
                    )
                  : Padding(
                      padding: const EdgeInsets.only(right: 12),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            countLabel,
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 10.5,
                              color: CinemaColors.textDim,
                            ),
                          ),
                        ],
                      ),
                    ),
            ),
          ),
          const SizedBox(height: 11),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ...leadingChips,
              const SizedBox(width: 4),
              _MiniDropdown(
                value: platformValue,
                items: const {
                  'all': 'All Platforms',
                  'android': 'Android (.apk)',
                  'windows': 'Windows (.exe)',
                  'extension': 'Ext / ZIP',
                  'ios': 'iOS (.ipa)',
                },
                onChanged: onPlatformChanged,
              ),
              _MiniDropdown(
                value: sortValue,
                items: const {
                  'recent': 'Latest Release',
                  'featured': 'Featured',
                  'downloads': 'Most Downloaded',
                  'name': 'Name A–Z',
                },
                onChanged: onSortChanged,
              ),
              _FilterChipPill(
                label: 'Unreleased',
                active: showUnreleased,
                onTap: () => onUnreleasedChanged(!showUnreleased),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAppSliverGrid({
    required HubController ctrl,
    required List<RepoApp> apps,
    required double padH,
    required bool showVisibility,
    required bool allowPin,
    required VoidCallback onReset,
  }) {
    if (apps.isEmpty) {
      return SliverPadding(
        padding: EdgeInsets.symmetric(horizontal: padH, vertical: 20),
        sliver: SliverToBoxAdapter(
          child: _EmptyBox(
            icon: Icons.search_off_rounded,
            title: 'No matching apps found',
            subtitle: 'Try clearing filters or toggling "Unreleased" repositories.',
            actionLabel: 'Reset Filters',
            onAction: onReset,
          ),
        ),
      );
    }

    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: padH),
      sliver: SliverGrid(
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 380,
          mainAxisExtent: 266,
          crossAxisSpacing: 16,
          mainAxisSpacing: 16,
        ),
        delegate: SliverChildBuilderDelegate(
          (context, index) {
            final app = apps[index];
            final primary = app.latestRelease?.pickPrimaryAsset();
            final dl = primary != null
                ? ctrl.activeDownloadFor(app.name, primary.name)
                : null;
            return AppReleaseCard(
              app: app,
              showVisibilityBadge: showVisibility,
              isPinned: ctrl.isPinned(app.name),
              hasUpdate: ctrl.hasUpdateFor(app),
              radarBadge: ctrl.badgeFor(app.name),
              activeDownload: dl,
              onTap: () => showAppDetailSheet(context, controller: ctrl, app: app),
              onQuickDownload: (rel, asset) => _quickDownload(app, rel, asset),
              onCancelDownload: (key) => ctrl.cancelDownload(key),
              onTogglePin: allowPin ? () => ctrl.togglePin(app.name) : null,
              onOpenDownloaded: dl != null && dl.status == DownloadStatus.completed
                  ? () async {
                      if (Platform.isAndroid && dl.assetName.toLowerCase().endsWith('.apk')) {
                        final r = await ctrl.installApkWithAutoLockGrace(dl.localPath, key: dl.key);
                        if (r == 'permission_required') {
                          _snack('Enable "Install unknown apps" for DaliHub, then tap Install again.');
                        }
                      } else {
                        await ctrl.platform.openDownloadedFile(dl.localPath);
                      }
                    }
                  : null,
            );
          },
          childCount: apps.length,
        ),
      ),
    );
  }
}

class _BrandCrest extends StatelessWidget {
  const _BrandCrest({required this.size});
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.28),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF1A1A2C), Color(0xFF07070D)],
        ),
        border: Border.all(
          color: CinemaColors.crimson.withValues(alpha: 0.65),
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: CinemaColors.crimson.withValues(alpha: 0.24),
            blurRadius: 18,
          ),
        ],
      ),
      alignment: Alignment.center,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Text(
            'D',
            style: TextStyle(
              fontSize: size * 0.56,
              fontWeight: FontWeight.w900,
              color: Colors.white,
              height: 1,
            ),
          ),
          Positioned(
            right: size * 0.16,
            bottom: size * 0.16,
            child: Container(
              width: size * 0.17,
              height: size * 0.17,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  colors: [CinemaColors.crimson, CinemaColors.gold],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatBlock extends StatelessWidget {
  const _StatBlock({required this.value, required this.label});
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: const TextStyle(
            fontSize: 26,
            fontWeight: FontWeight.w900,
            letterSpacing: -0.8,
            color: Colors.white,
          ),
        ),
        Text(
          label,
          style: const TextStyle(fontSize: 11.5, color: CinemaColors.textDim),
        ),
      ],
    );
  }
}

class _FilterChipPill extends StatelessWidget {
  const _FilterChipPill({
    required this.label,
    required this.active,
    required this.onTap,
    this.accent,
    this.icon,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;
  final Color? accent;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final activeBg = accent ?? Colors.white;
    final activeFg = (accent == null || accent == CinemaColors.gold || accent == CinemaColors.mint || accent == CinemaColors.sky)
        ? const Color(0xFF07070D)
        : Colors.white;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(99),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6.5),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(99),
          color: active ? activeBg : Colors.white.withValues(alpha: 0.04),
          border: Border.all(
            color: active ? activeBg : CinemaColors.border,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 12, color: active ? activeFg : CinemaColors.textMuted),
              const SizedBox(width: 4),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                color: active ? activeFg : CinemaColors.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniDropdown extends StatelessWidget {
  const _MiniDropdown({
    required this.value,
    required this.items,
    required this.onChanged,
  });

  final String value;
  final Map<String, String> items;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      height: 31,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(99),
        color: CinemaColors.bgElevated,
        border: Border.all(color: CinemaColors.border),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: value,
          isDense: true,
          dropdownColor: CinemaColors.surfaceBright,
          style: const TextStyle(fontSize: 12, color: CinemaColors.text),
          items: items.entries
              .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
              .toList(),
          onChanged: (v) {
            if (v != null) onChanged(v);
          },
        ),
      ),
    );
  }
}

class _SettingsSection extends StatelessWidget {
  const _SettingsSection({
    required this.title,
    required this.icon,
    required this.children,
  });

  final String title;
  final IconData icon;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        color: CinemaColors.surface,
        border: Border.all(color: CinemaColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 10),
            child: Row(
              children: [
                Icon(icon, size: 17, color: CinemaColors.crimson),
                const SizedBox(width: 8),
                Text(
                  title,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: CinemaColors.border),
          ...children,
        ],
      ),
    );
  }
}

class _EmptyBox extends StatelessWidget {
  const _EmptyBox({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 38),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        color: Colors.white.withValues(alpha: 0.025),
        border: Border.all(color: CinemaColors.border),
      ),
      child: Column(
        children: [
          Icon(icon, size: 32, color: CinemaColors.textDim),
          const SizedBox(height: 10),
          Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 13, color: CinemaColors.textMuted),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 14),
            OutlinedButton(
              onPressed: onAction,
              style: OutlinedButton.styleFrom(shape: const StadiumBorder()),
              child: Text(actionLabel!),
            ),
          ],
        ],
      ),
    );
  }
}
