import 'dart:async';
import 'package:flutter/material.dart';

import '../models/release_models.dart';
import '../theme/cinema_theme.dart';

class SpotlightHero extends StatefulWidget {
  const SpotlightHero({
    super.key,
    required this.featured,
    required this.onInspect,
    required this.onDownload,
  });

  final List<RepoApp> featured;
  final ValueChanged<RepoApp> onInspect;
  final void Function(RepoApp app, AppRelease rel, ReleaseAsset asset) onDownload;

  @override
  State<SpotlightHero> createState() => _SpotlightHeroState();
}

class _SpotlightHeroState extends State<SpotlightHero> {
  int _index = 0;
  bool _hovered = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _startTimer();
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 7), (_) {
      if (!_hovered && mounted && widget.featured.length > 1) {
        setState(() => _index = (_index + 1) % widget.featured.length);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _jump(int next) {
    if (widget.featured.isEmpty) return;
    setState(() => _index = (next + widget.featured.length) % widget.featured.length);
    _startTimer();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.featured.isEmpty) return const SizedBox.shrink();
    final app = widget.featured[_index % widget.featured.length];
    final accent = parseHexColor(app.accentHex);
    final rel = app.latestRelease;
    final primary = rel?.pickPrimaryAsset();

    return MouseRegion(
      onEnter: (_) => _hovered = true,
      onExit: (_) => _hovered = false,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 500),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: accent.withValues(alpha: 0.35), width: 1.1),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color.lerp(CinemaColors.surfaceSolid, accent, 0.16)!,
              CinemaColors.bgElevated,
            ],
          ),
          boxShadow: [
            BoxShadow(
              color: accent.withValues(alpha: 0.18),
              blurRadius: 48,
              spreadRadius: -14,
              offset: const Offset(0, 22),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(27),
          child: Stack(
            children: [
              Positioned(
                top: -80,
                right: -60,
                child: IgnorePointer(
                  child: Container(
                    width: 260,
                    height: 260,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [accent.withValues(alpha: 0.34), Colors.transparent],
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: const [
                            Icon(Icons.auto_awesome, size: 13, color: CinemaColors.gold),
                            SizedBox(width: 6),
                            Text(
                              'FEATURED PREMIERE',
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.6,
                                color: CinemaColors.gold,
                              ),
                            ),
                          ],
                        ),
                        if (rel != null)
                          StatusPill(
                            label: rel.tagName,
                            color: Colors.white,
                            background: Colors.white.withValues(alpha: 0.1),
                            borderColor: Colors.white.withValues(alpha: 0.22),
                          ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 280),
                      layoutBuilder: (cur, prev) => Stack(
                        alignment: Alignment.centerLeft,
                        children: [...prev, ?cur],
                      ),
                      child: Column(
                        key: ValueKey(app.name),
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${app.category.toUpperCase()}  ·  ${app.language.toUpperCase()}',
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 10.5,
                              letterSpacing: 1.2,
                              color: CinemaColors.textDim,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            app.displayName,
                            style: const TextStyle(
                              fontSize: 30,
                              fontWeight: FontWeight.w900,
                              letterSpacing: -0.9,
                              height: 1.05,
                              color: CinemaColors.text,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            app.description,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14.5,
                              color: CinemaColors.textMuted,
                              height: 1.5,
                            ),
                          ),
                          const SizedBox(height: 14),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              ...app.platforms.map(buildPlatformPill),
                              if (rel?.publishedAt != null)
                                StatusPill(
                                  label: formatRelativeTime(rel!.publishedAt),
                                  color: CinemaColors.textMuted,
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 22),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (rel != null && primary != null)
                          FilledButton.icon(
                            onPressed: () => widget.onDownload(app, rel, primary),
                            style: FilledButton.styleFrom(
                              backgroundColor: accent,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                              shape: const StadiumBorder(),
                            ),
                            icon: const Icon(Icons.download_rounded, size: 17),
                            label: Text(
                              'Get ${primary.extensionLabel} · ${formatBytes(primary.size)}',
                              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                            ),
                          ),
                        OutlinedButton(
                          onPressed: () => widget.onInspect(app),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: CinemaColors.text,
                            side: const BorderSide(color: CinemaColors.borderBright),
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                            shape: const StadiumBorder(),
                          ),
                          child: const Text('Inspect Release', style: TextStyle(fontSize: 13)),
                        ),
                      ],
                    ),
                    if (widget.featured.length > 1) ...[
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          IconButton(
                            onPressed: () => _jump(_index - 1),
                            icon: const Icon(Icons.chevron_left_rounded, size: 20),
                            visualDensity: VisualDensity.compact,
                            style: IconButton.styleFrom(
                              backgroundColor: Colors.white.withValues(alpha: 0.06),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: List.generate(widget.featured.length, (i) {
                                final active = i == _index % widget.featured.length;
                                return GestureDetector(
                                  onTap: () => _jump(i),
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 220),
                                    margin: const EdgeInsets.symmetric(horizontal: 3),
                                    width: active ? 22 : 6,
                                    height: 6,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(99),
                                      color: active
                                          ? Colors.white
                                          : Colors.white.withValues(alpha: 0.22),
                                    ),
                                  ),
                                );
                              }),
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton(
                            onPressed: () => _jump(_index + 1),
                            icon: const Icon(Icons.chevron_right_rounded, size: 20),
                            visualDensity: VisualDensity.compact,
                            style: IconButton.styleFrom(
                              backgroundColor: Colors.white.withValues(alpha: 0.06),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
