import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../state/hub_controller.dart';
import '../theme/cinema_theme.dart';

Future<void> showVaultSetupDialog(
  BuildContext context, {
  required HubController controller,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _VaultSetupDialog(controller: controller),
  );
}

class _VaultSetupDialog extends StatefulWidget {
  const _VaultSetupDialog({required this.controller});
  final HubController controller;

  @override
  State<_VaultSetupDialog> createState() => _VaultSetupDialogState();
}

class _VaultSetupDialogState extends State<_VaultSetupDialog> {
  final _tokenCtrl = TextEditingController();
  final _pinCtrl = TextEditingController();
  bool _obscure = true;
  bool _busy = false;
  bool _ok = false;
  String? _status;

  @override
  void dispose() {
    _tokenCtrl.dispose();
    _pinCtrl.dispose();
    super.dispose();
  }

  Future<void> _pasteToken() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) {
      setState(() {
        _ok = false;
        _status = 'Clipboard is empty.';
      });
      return;
    }
    _tokenCtrl.text = text;
    setState(() {
      _ok = true;
      _status = 'Token pasted from clipboard.';
    });
  }

  Future<void> _importFromGh() async {
    setState(() {
      _busy = true;
      _status = 'Checking local GitHub CLI (gh auth token)…';
      _ok = false;
    });
    final token = await widget.controller.auth.importFromGhCli();
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (token != null && token.isNotEmpty) {
        _tokenCtrl.text = token;
        _ok = true;
        _status = 'Imported token from gh CLI — click Connect & Sync below.';
      } else {
        _ok = false;
        _status = 'Could not read gh auth token. Paste your PAT manually.';
      }
    });
  }

  Future<void> _connect() async {
    final token = _tokenCtrl.text.trim();
    if (token.isEmpty) {
      setState(() {
        _ok = false;
        _status = 'Paste your GitHub Personal Access Token first.';
      });
      return;
    }
    final pin = _pinCtrl.text.trim();
    if (pin.isNotEmpty && pin.length < 4) {
      setState(() {
        _ok = false;
        _status = 'Master PIN must be at least 4 digits (or leave empty).';
      });
      return;
    }

    setState(() {
      _busy = true;
      _ok = false;
      _status = 'Testing token via GitHub GraphQL…';
    });

    final res = await widget.controller.saveAndConnectToken(
      token,
      newPin: pin.isNotEmpty ? pin : null,
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      _ok = res.ok;
      _status = res.message;
    });

    if (res.ok) {
      await Future<void>.delayed(const Duration(milliseconds: 650));
      if (mounted) Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDesktop = Platform.isWindows || Platform.isLinux || Platform.isMacOS;
    return Dialog(
      backgroundColor: CinemaColors.surfaceSolid,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(26),
        side: const BorderSide(color: CinemaColors.borderBright),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      color: CinemaColors.crimson.withValues(alpha: 0.16),
                      border: Border.all(
                        color: CinemaColors.crimson.withValues(alpha: 0.45),
                      ),
                    ),
                    child: const Icon(Icons.key_rounded, color: Color(0xFFFDA4AF), size: 20),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Connect GitHub Vault',
                          style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
                        ),
                        Text(
                          'Stored encrypted on-device (Keystore / DPAPI)',
                          style: TextStyle(fontSize: 12, color: CinemaColors.textDim),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const Text(
                'Add a GitHub Personal Access Token with repo scope to automatically discover, search, and download both your public and private releases in a single request.',
                style: TextStyle(fontSize: 13, color: CinemaColors.textMuted, height: 1.48),
              ),
              const SizedBox(height: 18),
              const Text(
                'GitHub Personal Access Token',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _tokenCtrl,
                      obscureText: _obscure,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: InputDecoration(
                        hintText: 'ghp_… or github_pat_…',
                        suffixIcon: IconButton(
                          tooltip: _obscure ? 'Show' : 'Hide',
                          onPressed: () => setState(() => _obscure = !_obscure),
                          icon: Icon(
                            _obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                            size: 18,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.tonalIcon(
                    onPressed: _busy ? null : _pasteToken,
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    icon: const Icon(Icons.content_paste_rounded, size: 16),
                    label: const Text('Paste'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (isDesktop)
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _importFromGh,
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        shape: const StadiumBorder(),
                      ),
                      icon: const Icon(Icons.terminal_rounded, size: 15),
                      label: const Text('Import from gh CLI', style: TextStyle(fontSize: 12)),
                    ),
                  TextButton.icon(
                    onPressed: () => widget.controller.platform.openExternalUrl(
                      'https://github.com/settings/tokens/new?description=DaliHub+Vault&scopes=repo',
                    ),
                    style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                    icon: const Icon(Icons.open_in_new_rounded, size: 14),
                    label: const Text('Create token on GitHub', style: TextStyle(fontSize: 12)),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                widget.controller.hasPin
                    ? 'Replace Fallback Master PIN (optional)'
                    : 'Fallback Master PIN (optional, 4–8 digits)',
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _pinCtrl,
                obscureText: true,
                keyboardType: TextInputType.number,
                maxLength: 8,
                decoration: const InputDecoration(
                  hintText: 'Backup PIN if biometrics unavailable',
                  counterText: '',
                ),
              ),
              if (_status != null) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    color: (_ok ? CinemaColors.mint : CinemaColors.crimson)
                        .withValues(alpha: 0.13),
                    border: Border.all(
                      color: (_ok ? CinemaColors.mint : CinemaColors.crimson)
                          .withValues(alpha: 0.45),
                    ),
                  ),
                  child: Text(
                    _status!,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: _ok ? const Color(0xFFA7F3D0) : const Color(0xFFFECDD3),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 20),
              Row(
                children: [
                  if (widget.controller.hasToken)
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () async {
                              await widget.controller.disconnectToken();
                              if (context.mounted) Navigator.pop(context);
                            },
                      style: TextButton.styleFrom(foregroundColor: CinemaColors.crimson),
                      child: const Text('Disconnect'),
                    ),
                  const Spacer(),
                  TextButton(
                    onPressed: _busy ? null : () => Navigator.pop(context),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: _busy ? null : _connect,
                    style: FilledButton.styleFrom(
                      backgroundColor: CinemaColors.crimson,
                      foregroundColor: Colors.white,
                      shape: const StadiumBorder(),
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                    ),
                    icon: _busy
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.bolt_rounded, size: 17),
                    label: const Text('Connect & Sync', style: TextStyle(fontWeight: FontWeight.w700)),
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
