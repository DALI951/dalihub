import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/release_models.dart';
import '../state/hub_controller.dart';
import '../theme/cinema_theme.dart';
import 'cinema_markdown.dart';

Future<void> showAppDetailSheet(
  BuildContext context, {
  required HubController controller,
  required RepoApp app,
}) {
  final isWide = MediaQuery.sizeOf(context).width >= 760;
  if (isWide) {
    return showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(28),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 740, maxHeight: 780),
          child: _AppDetailBody(controller: controller, app: app),
        ),
      ),
    );
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => DraggableScrollableSheet(
      initialChildSize: 0.86,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      expand: false,
      builder: (_, scrollCtrl) => _AppDetailBody(
        controller: controller,
        app: app,
        scrollController: scrollCtrl,
      ),
    ),
  );
}

class _AppDetailBody extends StatefulWidget {
  const _AppDetailBody({
    required this.controller,
    required this.app,
    this.scrollController,
  });

  final HubController controller;
  final RepoApp app;
  final ScrollController? scrollController;

  @override
  State<_AppDetailBody> createState() => _AppDetailBodyState();
}

class _AppDetailBodyState extends State<_AppDetailBody> {
  int _relIdx = 0;

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final app = widget.app;
        final accent = parseHexColor(app.accentHex);
        final rels = app.releases;
        final rel = rels.isNotEmpty ? rels[_relIdx.clamp(0, rels.length - 1)] : null;
        final pinned = widget.controller.isPinned(app.name);
        final installedTag = widget.controller.installedTagFor(app.name);

        return Container(
          decoration: BoxDecoration(
            color: const Color(0xFF0D0D15),
            borderRadius: BorderRadius.circular(26),
            border: Border.all(color: accent.withValues(alpha: 0.35)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.7),
                blurRadius: 60,
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              // Header with ambient accent glow
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(24, 22, 16, 18),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topRight,
                    end: Alignment.bottomLeft,
                    colors: [
                      accent.withValues(alpha: 0.22),
                      const Color(0xFF0D0D15),
                    ],
                  ),
                  border: const Border(bottom: BorderSide(color: CinemaColors.border)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              StatusPill(label: app.category, color: accent),
                              StatusPill(label: app.language, color: CinemaColors.textMuted),
                              if (app.isPrivate)
                                const StatusPill(
                                  label: 'PRIVATE',
                                  icon: Icons.lock_rounded,
                                  color: CinemaColors.gold,
                                )
                              else
                                const StatusPill(
                                  label: 'PUBLIC',
                                  color: CinemaColors.mint,
                                ),
                              if (installedTag != null)
                                StatusPill(
                                  label: 'SAVED $installedTag',
                                  color: CinemaColors.sky,
                                ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: pinned ? 'Unpin' : 'Pin to top',
                          onPressed: () => widget.controller.togglePin(app.name),
                          icon: Icon(
                            pinned ? Icons.star_rounded : Icons.star_outline_rounded,
                            color: pinned ? CinemaColors.gold : CinemaColors.textMuted,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Close',
                          onPressed: () => Navigator.pop(context),
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      app.displayName,
                      style: const TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.7,
                        color: CinemaColors.text,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      app.fullName,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                        color: CinemaColors.textDim,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      app.description,
                      style: const TextStyle(
                        fontSize: 14,
                        color: CinemaColors.textMuted,
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _MiniLinkChip(
                          icon: Icons.code_rounded,
                          label: 'GitHub Repo',
                          onTap: () => widget.controller.platform.openExternalUrl(app.htmlUrl),
                        ),
                        if (rel != null)
                          _MiniLinkChip(
                            icon: Icons.local_offer_outlined,
                            label: 'Releases Page',
                            onTap: () => widget.controller.platform.openExternalUrl(rel.htmlUrl),
                          ),
                        if (app.homepage.isNotEmpty)
                          _MiniLinkChip(
                            icon: Icons.public_rounded,
                            label: 'Live Site',
                            onTap: () => widget.controller.platform.openExternalUrl(app.homepage),
                          ),
                      ],
                    ),
                  ],
                ),
              ),

              // Body
              Expanded(
                child: ListView(
                  controller: widget.scrollController,
                  padding: const EdgeInsets.all(22),
                  children: [
                    if (rels.length > 1) ...[
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: List.generate(rels.length, (i) {
                          final active = i == _relIdx;
                          return ChoiceChip(
                            label: Text(
                              rels[i].tagName,
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: active ? Colors.black : CinemaColors.text,
                              ),
                            ),
                            selected: active,
                            selectedColor: Colors.white,
                            backgroundColor: Colors.white.withValues(alpha: 0.05),
                            side: const BorderSide(color: CinemaColors.border),
                            onSelected: (_) => setState(() => _relIdx = i),
                          );
                        }),
                      ),
                      const SizedBox(height: 18),
                    ],
                    if (rel == null)
                      Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          color: Colors.white.withValues(alpha: 0.03),
                          border: Border.all(color: CinemaColors.border),
                        ),
                        child: const Text(
                          'This repository has no published GitHub Release yet. Use "GitHub Repo" above to view source code.',
                          style: TextStyle(color: CinemaColors.textMuted),
                        ),
                      )
                    else ...[
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'DIRECT RELEASE FILES',
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 10.5,
                              letterSpacing: 1.5,
                              color: CinemaColors.textDim,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            formatRelativeTime(rel.publishedAt),
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 11,
                              color: CinemaColors.textDim,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      if (rel.assets.isEmpty)
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: CinemaColors.border),
                          ),
                          child: const Text(
                            'No attached binary assets (source archive only).',
                            style: TextStyle(color: CinemaColors.textDim, fontSize: 13),
                          ),
                        )
                      else
                        ...rel.assets.map((asset) {
                          final dl = widget.controller.activeDownloadFor(app.name, asset.name);
                          return _AssetTile(
                            app: app,
                            release: rel,
                            asset: asset,
                            accent: accent,
                            record: dl,
                            controller: widget.controller,
                            onMessage: _snack,
                          );
                        }),
                      const SizedBox(height: 22),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'RELEASE NOTES',
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 10.5,
                              letterSpacing: 1.5,
                              color: CinemaColors.textDim,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            rel.name,
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 11,
                              color: CinemaColors.textDim,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          color: Colors.white.withValues(alpha: 0.03),
                          border: Border.all(color: CinemaColors.border),
                        ),
                        child: CinemaMarkdown(
                          data: rel.body.trim().isEmpty
                              ? 'No release notes published for ${rel.tagName}.'
                              : rel.body.trim(),
                          accentColor: accent,
                          onTapLink: (url) => widget.controller.platform.openExternalUrl(url),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _AssetTile extends StatelessWidget {
  const _AssetTile({
    required this.app,
    required this.release,
    required this.asset,
    required this.accent,
    required this.record,
    required this.controller,
    required this.onMessage,
  });

  final RepoApp app;
  final AppRelease release;
  final ReleaseAsset asset;
  final Color accent;
  final DownloadRecord? record;
  final HubController controller;
  final ValueChanged<String> onMessage;

  @override
  Widget build(BuildContext context) {
    final dl = record;
    final isDownloading = dl?.status == DownloadStatus.downloading;
    final exists = dl?.status == DownloadStatus.completed && File(dl!.localPath).existsSync();
    final isZip = asset.name.toLowerCase().endsWith('.zip');
    final isApk = asset.name.toLowerCase().endsWith('.apk');

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        color: Colors.white.withValues(alpha: 0.04),
        border: Border.all(
          color: exists
              ? CinemaColors.mint.withValues(alpha: 0.4)
              : CinemaColors.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              StatusPill(
                label: asset.extensionLabel,
                color: isApk
                    ? CinemaColors.mint
                    : asset.platform == 'windows'
                        ? CinemaColors.sky
                        : CinemaColors.violet,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      asset.name,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: CinemaColors.text,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${formatBytes(asset.size)}  ·  ${asset.downloadCount} downloads',
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 10.5,
                        color: CinemaColors.textDim,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (isDownloading) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                value: dl!.totalBytes > 0 ? dl.progress : null,
                minHeight: 6,
                backgroundColor: Colors.white.withValues(alpha: 0.08),
                color: accent,
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${(dl.progress * 100).toStringAsFixed(0)}% · ${formatBytes(dl.receivedBytes)} / ${formatBytes(dl.totalBytes)}'
                        '${dl.bytesPerSec > 0 ? ' · ${formatBytes(dl.bytesPerSec.round())}/s' : ''}'
                        '${dl.etaLabel.isNotEmpty ? ' · ${dl.etaLabel}' : ''}',
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 10.5,
                          color: CinemaColors.textMuted,
                        ),
                      ),
                      if (Platform.isAndroid)
                        const Padding(
                          padding: EdgeInsets.only(top: 2),
                          child: Text(
                            'Continues in background if you switch apps',
                            style: TextStyle(fontSize: 10.5, color: CinemaColors.mint),
                          ),
                        ),
                    ],
                  ),
                ),
                TextButton.icon(
                  onPressed: () => controller.cancelDownload(dl.key),
                  style: TextButton.styleFrom(
                    foregroundColor: CinemaColors.crimson,
                    visualDensity: VisualDensity.compact,
                  ),
                  icon: const Icon(Icons.stop_circle_outlined, size: 15),
                  label: const Text('Stop'),
                ),
              ],
            ),
          ] else ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (exists) ...[
                  FilledButton.icon(
                    onPressed: () async {
                      try {
                        if (Platform.isAndroid && isApk) {
                          final r = await controller.installApkWithAutoLockGrace(
                            dl.localPath,
                            key: dl.key,
                          );
                          if (r == 'permission_required') {
                            onMessage('Enable "Install unknown apps" for DaliHub, then tap Install again.');
                          }
                        } else {
                          await controller.platform.openDownloadedFile(dl.localPath);
                        }
                      } catch (e) {
                        onMessage('Open failed: $e');
                      }
                    },
                    style: FilledButton.styleFrom(
                      backgroundColor: CinemaColors.mint,
                      foregroundColor: const Color(0xFF032117),
                      visualDensity: VisualDensity.compact,
                      shape: const StadiumBorder(),
                    ),
                    icon: Icon(
                      Platform.isAndroid && isApk
                          ? Icons.install_mobile_rounded
                          : Icons.play_arrow_rounded,
                      size: 16,
                    ),
                    label: Text(
                      Platform.isAndroid && isApk ? 'Install APK' : 'Open / Run',
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
                    ),
                  ),
                  if (Platform.isWindows && isZip)
                    OutlinedButton.icon(
                      onPressed: () async {
                        try {
                          final out = await controller.platform.extractZipOnWindows(dl.localPath);
                          if (out != null) onMessage('Extracted to $out');
                        } catch (e) {
                          onMessage('Extract failed: $e');
                        }
                      },
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        shape: const StadiumBorder(),
                      ),
                      icon: const Icon(Icons.unarchive_outlined, size: 15),
                      label: const Text('Extract', style: TextStyle(fontSize: 12)),
                    ),
                  if (Platform.isWindows)
                    OutlinedButton.icon(
                      onPressed: () => controller.platform.revealInExplorer(dl.localPath),
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        shape: const StadiumBorder(),
                      ),
                      icon: const Icon(Icons.folder_open_rounded, size: 15),
                      label: const Text('Folder', style: TextStyle(fontSize: 12)),
                    ),
                ],
                FilledButton.icon(
                  onPressed: controller.isDownloadInFlight('${app.name}::${asset.name}')
                      ? null
                      : () async {
                          final res = await controller.downloadAsset(app, release, asset);
                          if (res.status == DownloadStatus.completed) {
                            onMessage('Saved ${asset.name}');
                          } else if (res.status == DownloadStatus.failed) {
                            onMessage(res.errorMessage ?? 'Download failed.');
                          }
                        },
                  style: FilledButton.styleFrom(
                    backgroundColor: exists
                        ? Colors.white.withValues(alpha: 0.08)
                        : (dl?.status == DownloadStatus.failed ? CinemaColors.crimson : accent),
                    foregroundColor: Colors.white,
                    visualDensity: VisualDensity.compact,
                    shape: const StadiumBorder(),
                  ),
                  icon: Icon(
                    dl?.status == DownloadStatus.failed
                        ? Icons.refresh_rounded
                        : Icons.download_rounded,
                    size: 15,
                  ),
                  label: Text(
                    exists
                        ? 'Re-download'
                        : dl?.status == DownloadStatus.failed
                            ? 'Retry Download'
                            : (app.isPrivate ? 'Private Download' : 'Download'),
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
                  ),
                ),
                if (asset.downloadUrl.isNotEmpty)
                  IconButton(
                    tooltip: 'Copy release URL',
                    visualDensity: VisualDensity.compact,
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: asset.downloadUrl));
                      onMessage('Copied asset URL');
                    },
                    icon: const Icon(Icons.link_rounded, size: 17),
                  ),
              ],
            ),
          ],
          if (dl?.status == DownloadStatus.failed && dl?.errorMessage != null) ...[
            const SizedBox(height: 6),
            Text(
              dl!.errorMessage!,
              style: const TextStyle(fontSize: 11.5, color: Color(0xFFFDA4AF)),
            ),
          ],
        ],
      ),
    );
  }
}

class _MiniLinkChip extends StatelessWidget {
  const _MiniLinkChip({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(99),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(99),
          color: Colors.white.withValues(alpha: 0.06),
          border: Border.all(color: CinemaColors.borderBright),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13.5, color: CinemaColors.textMuted),
            const SizedBox(width: 6),
            Text(
              label,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
            const SizedBox(width: 3),
            const Icon(Icons.north_east_rounded, size: 11, color: CinemaColors.textDim),
          ],
        ),
      ),
    );
  }
}
