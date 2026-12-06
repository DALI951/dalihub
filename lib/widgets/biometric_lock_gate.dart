import 'package:flutter/material.dart';

import '../state/hub_controller.dart';
import '../theme/cinema_theme.dart';

class BiometricLockGate extends StatefulWidget {
  const BiometricLockGate({
    super.key,
    required this.controller,
    this.fullScreen = false,
    this.autoPrompt = true,
  });

  final HubController controller;
  final bool fullScreen;
  final bool autoPrompt;

  @override
  State<BiometricLockGate> createState() => _BiometricLockGateState();
}

class _BiometricLockGateState extends State<BiometricLockGate>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;
  final _pinCtrl = TextEditingController();
  bool _busy = false;
  String? _error;
  bool _promptedOnce = false;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat(reverse: true);

    if (widget.autoPrompt && widget.controller.biometrics.isSupported) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_promptedOnce) {
          _promptedOnce = true;
          _tryBiometrics();
        }
      });
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    _pinCtrl.dispose();
    super.dispose();
  }

  Future<void> _tryBiometrics() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final res = await widget.controller.unlockWithBiometrics();
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (!res.ok) _error = res.message;
    });
  }

  Future<void> _tryPin() async {
    final pin = _pinCtrl.text.trim();
    if (pin.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final ok = await widget.controller.unlockWithPin(pin);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (!ok) {
        _error = 'Incorrect Master PIN.';
        _pinCtrl.clear();
      }
    });
  }

  Future<void> _confirmReset() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: CinemaColors.surfaceSolid,
        title: const Text('Reset Vault?'),
        content: const Text(
          'This removes your saved GitHub token and Master PIN from this device so you can start fresh. Public portfolio data stays intact.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: CinemaColors.crimson),
            child: const Text('Erase & Reset'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await widget.controller.emergencyResetVault();
    }
  }

  @override
  Widget build(BuildContext context) {
    final bio = widget.controller.biometrics;
    final hasPin = widget.controller.hasPin;

    final card = Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 36),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(30),
              color: CinemaColors.surface,
              border: Border.all(
                color: CinemaColors.crimson.withValues(alpha: 0.34),
              ),
              boxShadow: [
                BoxShadow(
                  color: CinemaColors.crimson.withValues(alpha: 0.16),
                  blurRadius: 64,
                  spreadRadius: -16,
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'PROTECTED ARCHIVE',
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 10.5,
                    letterSpacing: 2.0,
                    color: CinemaColors.gold,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 22),
                GestureDetector(
                  onTap: bio.isSupported ? _tryBiometrics : null,
                  child: AnimatedBuilder(
                    animation: _pulse,
                    builder: (_, child) {
                      final v = _pulse.value;
                      return Container(
                        width: 112,
                        height: 112,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            colors: [
                              CinemaColors.crimson.withValues(alpha: 0.28 + 0.14 * v),
                              CinemaColors.crimson.withValues(alpha: 0.02),
                            ],
                          ),
                          border: Border.all(
                            color: CinemaColors.crimson.withValues(alpha: 0.45 + 0.35 * v),
                            width: 1.6,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: CinemaColors.crimson.withValues(alpha: 0.22 + 0.2 * v),
                              blurRadius: 34 + 14 * v,
                            ),
                          ],
                        ),
                        alignment: Alignment.center,
                        child: child,
                      );
                    },
                    child: _busy
                        ? const SizedBox(
                            width: 30,
                            height: 30,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.4,
                              color: Colors.white,
                            ),
                          )
                        : Icon(
                            bio.hasFace && !bio.hasFingerprint
                                ? Icons.face_unlock_rounded
                                : Icons.fingerprint_rounded,
                            size: 50,
                            color: const Color(0xFFFECDD3),
                          ),
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  widget.fullScreen ? 'DaliHub is Locked' : 'Vault Locked',
                  style: const TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.6,
                    color: CinemaColors.text,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  bio.isSupported
                      ? 'Authenticate with ${bio.label} to inspect private repositories and download protected releases.'
                      : 'Enter your Master PIN to unlock private repositories and direct release downloads.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 13.5,
                    color: CinemaColors.textMuted,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 24),
                if (bio.isSupported)
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _busy ? null : _tryBiometrics,
                      style: FilledButton.styleFrom(
                        backgroundColor: CinemaColors.crimson,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: const StadiumBorder(),
                      ),
                      icon: const Icon(Icons.fingerprint_rounded, size: 20),
                      label: Text(
                        'Unlock with ${bio.label}',
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
                      ),
                    ),
                  ),
                if (hasPin) ...[
                  if (bio.isSupported) ...[
                    const SizedBox(height: 16),
                    Row(
                      children: const [
                        Expanded(child: Divider(color: CinemaColors.border)),
                        Padding(
                          padding: EdgeInsets.symmetric(horizontal: 10),
                          child: Text(
                            'OR PIN',
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 10,
                              color: CinemaColors.textDim,
                            ),
                          ),
                        ),
                        Expanded(child: Divider(color: CinemaColors.border)),
                      ],
                    ),
                    const SizedBox(height: 14),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _pinCtrl,
                          obscureText: true,
                          keyboardType: TextInputType.number,
                          maxLength: 8,
                          onSubmitted: (_) => _tryPin(),
                          decoration: const InputDecoration(
                            hintText: 'Enter Master PIN…',
                            counterText: '',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.tonal(
                        onPressed: _busy ? null : _tryPin,
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: const Text('Unlock'),
                      ),
                    ],
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 14),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      color: CinemaColors.crimson.withValues(alpha: 0.14),
                      border: Border.all(
                        color: CinemaColors.crimson.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 12.5, color: Color(0xFFFECDD3)),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                TextButton(
                  onPressed: _confirmReset,
                  child: const Text(
                    'Reset stored token & PIN',
                    style: TextStyle(fontSize: 12, color: CinemaColors.textDim),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (widget.fullScreen) {
      return Scaffold(body: CinemaBackdrop(child: SafeArea(child: card)));
    }
    return card;
  }
}
