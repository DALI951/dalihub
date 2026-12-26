import 'package:flutter/material.dart';

import '../models/release_models.dart';
import '../theme/cinema_theme.dart';

class AppReleaseCard extends StatefulWidget {
  const AppReleaseCard({
    super.key,
    required this.app,
    required this.showVisibilityBadge,
    required this.isPinned,
    required this.hasUpdate,
    this.radarBadge,
    this.activeDownload,
    required this.onTap,
    required this.onQuickDownload,
    this.onCancelDownload,
    this.onTogglePin,
    this.onOpenDownloaded,
  });

  final RepoApp app;
  final bool showVisibilityBadge;
  final bool isPinned;
  final bool hasUpdate;
  final String? radarBadge;
  final DownloadRecord? activeDownload;
  final VoidCallback onTap;
  final void Function(AppRelease rel, ReleaseAsset asset) onQuickDownload;
  final ValueChanged<String>? onCancelDownload;
  final VoidCallback? onTogglePin;
  final VoidCallback? onOpenDownloaded;

  @override
  State<AppReleaseCard> createState() => _AppReleaseCardState();
}

class _AppReleaseCardState extends State<AppReleaseCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    final accent = parseHexColor(app.accentHex);
    final rel = app.latestRelease;
    final primary = rel?.pickPrimaryAsset();
    final dl = widget.activeDownload;
    final isDownloading = dl != null && dl.status == DownloadStatus.downloading;
    final isDownloaded = dl != null && dl.status == DownloadStatus.completed;

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          transform: Matrix4.translationValues(0, _hover ? -3 : 0, 0),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            color: _hover
                ? Color.lerp(CinemaColors.surfaceSolid, accent, 0.08)
                : CinemaColors.surface,
            border: Border.all(
              color: _hover
                  ? accent.withValues(alpha: 0.48)
                  : app.isPrivate
                      ? CinemaColors.gold.withValues(alpha: 0.24)
                      : CinemaColors.border,
              width: _hover ? 1.2 : 1.0,
            ),
            boxShadow: _hover
                ? [
                    BoxShadow(
                      color: accent.withValues(alpha: 0.16),
                      blurRadius: 28,
                      spreadRadius: -8,
                      offset: const Offset(0, 14),
                    ),
                  ]
                : const [],
          ),
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Top: Crest + Badges + Optional Pin
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(13),
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [accent, const Color(0xFF151524)],
                      ),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.2)),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      app.initials,
                      style: const TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 14.5,
                        color: Colors.white,
                        letterSpacing: -0.4,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Wrap(
                      alignment: WrapAlignment.end,
                      spacing: 5,
                      runSpacing: 5,
                      children: [
                        if (widget.radarBadge != null)
                          StatusPill(
                            label: widget.radarBadge!,
                            color: CinemaColors.crimson,
                            filled: true,
                          ),
                        if (widget.hasUpdate)
                          const StatusPill(
                            label: 'UPDATE',
                            color: CinemaColors.sky,
                            filled: true,
                          ),
                        if (app.isPrivate)
                          const StatusPill(
                            label: 'PRIVATE',
                            icon: Icons.lock_rounded,
                            color: CinemaColors.gold,
                          )
                        else if (widget.showVisibilityBadge)
                          const StatusPill(
                            label: 'PUBLIC',
                            color: CinemaColors.mint,
                          ),
                        if (rel != null)
                          StatusPill(
                            label: rel.tagName,
                            color: Colors.white,
                            background: Colors.white.withValues(alpha: 0.08),
                            borderColor: Colors.white.withValues(alpha: 0.18),
                          )
                        else
                          const StatusPill(
                            label: 'SOURCE',
                            color: CinemaColors.textDim,
                          ),
                      ],
                    ),
                  ),
                  if (widget.onTogglePin != null) ...[
                    const SizedBox(width: 4),
                    InkWell(
                      onTap: widget.onTogglePin,
                      borderRadius: BorderRadius.circular(99),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(
                          widget.isPinned ? Icons.star_rounded : Icons.star_outline_rounded,
                          size: 18,
                          color: widget.isPinned ? CinemaColors.gold : CinemaColors.textDim,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 14),

              // Name & repo slug
              Text(
                app.displayName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.35,
                  color: CinemaColors.text,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '${app.name}  ·  ${app.language}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 11,
                  color: CinemaColors.textDim,
                ),
              ),
              const SizedBox(height: 9),

              // Description
              Expanded(
                child: Text(
                  app.description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    color: CinemaColors.textMuted,
                    height: 1.44,
                  ),
                ),
              ),

              // Platform & category pills
              Wrap(
                spacing: 5,
                runSpacing: 5,
                children: [
                  ...app.platforms.map(buildPlatformPill),
                  StatusPill(label: app.category, color: CinemaColors.textMuted),
                  if (app.totalDownloads > 0)
                    StatusPill(
                      label: '↓ ${app.totalDownloads}',
                      color: CinemaColors.textDim,
                    ),
                ],
              ),
              const SizedBox(height: 12),
              const Divider(height: 1, color: CinemaColors.border),
              const SizedBox(height: 10),

              // Bottom direct release action
              if (isDownloading)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${(dl.progress * 100).toStringAsFixed(0)}% · ${formatBytes(dl.receivedBytes)}'
                            '${dl.bytesPerSec > 0 ? ' · ${formatBytes(dl.bytesPerSec.round())}/s' : ''}'
                            '${dl.etaLabel.isNotEmpty ? ' · ${dl.etaLabel}' : ''}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 10.5,
                              color: CinemaColors.text,
                            ),
                          ),
                        ),
                        if (widget.onCancelDownload != null)
                          InkWell(
                            onTap: () => widget.onCancelDownload!(dl.key),
                            borderRadius: BorderRadius.circular(99),
                            child: const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              child: Text(
                                'Cancel',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: CinemaColors.crimson,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: LinearProgressIndicator(
                        value: dl.totalBytes > 0 ? dl.progress : null,
                        minHeight: 5,
                        backgroundColor: Colors.white.withValues(alpha: 0.08),
                        color: accent,
                      ),
                    ),
                  ],
                )
              else
                Row(
                  children: [
                    if (rel != null && primary != null)
                      Expanded(
                        child: InkWell(
                          onTap: isDownloaded && widget.onOpenDownloaded != null
                              ? widget.onOpenDownloaded
                              : () => widget.onQuickDownload(rel, primary),
                          borderRadius: BorderRadius.circular(99),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(99),
                              color: isDownloaded
                                  ? CinemaColors.mint.withValues(alpha: 0.16)
                                  : Colors.white.withValues(alpha: 0.08),
                              border: Border.all(
                                color: isDownloaded
                                    ? CinemaColors.mint.withValues(alpha: 0.45)
                                    : Colors.white.withValues(alpha: 0.16),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  isDownloaded
                                      ? Icons.check_circle_rounded
                                      : Icons.download_rounded,
                                  size: 14,
                                  color: isDownloaded ? CinemaColors.mint : Colors.white,
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    isDownloaded ? 'Open / Install' : primary.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: isDownloaded ? CinemaColors.mint : Colors.white,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      )
                    else
                      const Expanded(
                        child: Text(
                          'Inspect repository →',
                          style: TextStyle(
                            fontSize: 12,
                            color: CinemaColors.textDim,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    const SizedBox(width: 10),
                    Text(
                      formatRelativeTime(app.sortTimestamp),
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 10.5,
                        color: CinemaColors.textDim,
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
