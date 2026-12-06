import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/release_models.dart';
import '../state/hub_controller.dart';
import '../theme/cinema_theme.dart';

Future<RepoApp?> showCommandPalette(
  BuildContext context, {
  required HubController controller,
}) {
  return showDialog<RepoApp>(
    context: context,
    builder: (_) => _CommandPaletteDialog(controller: controller),
  );
}

class _CommandPaletteDialog extends StatefulWidget {
  const _CommandPaletteDialog({required this.controller});
  final HubController controller;

  @override
  State<_CommandPaletteDialog> createState() => _CommandPaletteDialogState();
}

class _CommandPaletteDialogState extends State<_CommandPaletteDialog> {
  final _ctrl = TextEditingController();
  int _selected = 0;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  List<RepoApp> _results() {
    final pool = widget.controller.isVaultUnlocked
        ? widget.controller.vaultApps
        : widget.controller.publicApps;
    final q = _ctrl.text.trim();
    if (q.isEmpty) {
      return pool.where((a) => a.hasRelease).take(16).toList();
    }
    return pool.where((a) => a.matchesQuery(q)).take(20).toList();
  }

  @override
  Widget build(BuildContext context) {
    final hits = _results();
    final sel = hits.isEmpty ? 0 : _selected.clamp(0, hits.length - 1);

    return Dialog(
      alignment: Alignment.topCenter,
      insetPadding: const EdgeInsets.fromLTRB(20, 64, 20, 20),
      backgroundColor: const Color(0xFF0E0E17),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: const BorderSide(color: CinemaColors.borderBright),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620, maxHeight: 520),
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.arrowDown): () {
              if (hits.isNotEmpty) setState(() => _selected = (sel + 1) % hits.length);
            },
            const SingleActivator(LogicalKeyboardKey.arrowUp): () {
              if (hits.isNotEmpty) {
                setState(() => _selected = (sel - 1 + hits.length) % hits.length);
              }
            },
            const SingleActivator(LogicalKeyboardKey.enter): () {
              if (hits.isNotEmpty) Navigator.pop(context, hits[sel]);
            },
          },
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
                child: Row(
                  children: [
                    const Icon(Icons.search_rounded, color: CinemaColors.textMuted, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _ctrl,
                        autofocus: true,
                        onChanged: (_) => setState(() => _selected = 0),
                        onSubmitted: (_) {
                          if (hits.isNotEmpty) Navigator.pop(context, hits[sel]);
                        },
                        style: const TextStyle(fontSize: 15.5, color: Colors.white),
                        decoration: const InputDecoration(
                          hintText: 'Search any app, tag, private repo, .apk, .exe, .zip…',
                          filled: false,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                    ),
                    const StatusPill(label: 'ESC', color: CinemaColors.textDim),
                  ],
                ),
              ),
              const Divider(height: 1, color: CinemaColors.border),
              Flexible(
                child: hits.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.all(32),
                        child: Text(
                          'No matching apps or release binaries.',
                          style: TextStyle(color: CinemaColors.textDim),
                        ),
                      )
                    : ListView.builder(
                        shrinkWrap: true,
                        padding: const EdgeInsets.all(8),
                        itemCount: hits.length,
                        itemBuilder: (_, i) {
                          final app = hits[i];
                          final active = i == sel;
                          final primary = app.latestRelease?.pickPrimaryAsset();
                          final accent = parseHexColor(app.accentHex);
                          return InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () => Navigator.pop(context, app),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(14),
                                color: active
                                    ? Colors.white.withValues(alpha: 0.085)
                                    : Colors.transparent,
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 34,
                                    height: 34,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(10),
                                      gradient: LinearGradient(
                                        colors: [accent, const Color(0xFF141422)],
                                      ),
                                    ),
                                    alignment: Alignment.center,
                                    child: Text(
                                      app.initials,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Flexible(
                                              child: Text(
                                                app.displayName,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontWeight: FontWeight.w700,
                                                  fontSize: 14,
                                                ),
                                              ),
                                            ),
                                            if (app.isPrivate) ...[
                                              const SizedBox(width: 6),
                                              const Icon(
                                                Icons.lock_rounded,
                                                size: 13,
                                                color: CinemaColors.gold,
                                              ),
                                            ],
                                          ],
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          primary != null
                                              ? '${app.name}  ·  ${primary.name} (${formatBytes(primary.size)})'
                                              : '${app.name}  ·  source repository',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontFamily: 'monospace',
                                            fontSize: 11,
                                            color: CinemaColors.textDim,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  StatusPill(
                                    label: app.latestRelease?.tagName ?? 'REPO',
                                    color: app.hasRelease ? Colors.white : CinemaColors.textDim,
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
              const Divider(height: 1, color: CinemaColors.border),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                child: Row(
                  children: [
                    Text(
                      widget.controller.isVaultUnlocked
                          ? 'Searching public + private vault'
                          : 'Public releases only · unlock Vault for private apps',
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 10.5,
                        color: CinemaColors.textDim,
                      ),
                    ),
                    const Spacer(),
                    const Text(
                      '↑↓  ↵ Open',
                      style: TextStyle(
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
        ),
      ),
    );
  }
}
