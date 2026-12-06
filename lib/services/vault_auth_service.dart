import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';

class BiometricCapability {
  const BiometricCapability({
    required this.isSupported,
    required this.canCheckBiometrics,
    required this.hasFingerprint,
    required this.hasFace,
    required this.label,
  });

  final bool isSupported;
  final bool canCheckBiometrics;
  final bool hasFingerprint;
  final bool hasFace;
  final String label;
}

class VaultAuthService {
  VaultAuthService({
    FlutterSecureStorage? storage,
    LocalAuthentication? localAuth,
  })  : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(encryptedSharedPreferences: true),
            ),
        _localAuth = localAuth ?? LocalAuthentication();

  final FlutterSecureStorage _storage;
  final LocalAuthentication _localAuth;

  static const _kTokenKey = 'dalihub_github_pat_v1';
  static const _kPinHashKey = 'dalihub_pin_hash_v1';
  static const _kPinSaltKey = 'dalihub_pin_salt_v1';

  Future<String?> readToken() async {
    try {
      final t = await _storage.read(key: _kTokenKey);
      return (t != null && t.trim().isNotEmpty) ? t.trim() : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> saveToken(String token) async {
    await _storage.write(key: _kTokenKey, value: token.trim());
  }

  Future<void> clearToken() async {
    await _storage.delete(key: _kTokenKey);
  }

  Future<bool> hasPin() async {
    try {
      final h = await _storage.read(key: _kPinHashKey);
      return h != null && h.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<void> savePin(String pin) async {
    final rng = Random.secure();
    final saltBytes = List<int>.generate(16, (_) => rng.nextInt(256));
    final salt = base64Encode(saltBytes);
    final hash = hashPin(pin, salt);
    await _storage.write(key: _kPinSaltKey, value: salt);
    await _storage.write(key: _kPinHashKey, value: hash);
  }

  Future<void> clearPin() async {
    await _storage.delete(key: _kPinSaltKey);
    await _storage.delete(key: _kPinHashKey);
  }

  Future<bool> verifyPin(String pin) async {
    final salt = await _storage.read(key: _kPinSaltKey);
    final expected = await _storage.read(key: _kPinHashKey);
    if (salt == null || expected == null) return false;
    final actual = hashPin(pin, salt);
    return _constantTimeEquals(actual, expected);
  }

  /// Stretched salted SHA-256 hash (10,000 rounds) for offline Master PIN protection.
  static String hashPin(String pin, String salt) {
    var digest = sha256.convert(utf8.encode('$salt::${pin.trim()}::dalihub')).bytes;
    for (var i = 0; i < 10000; i++) {
      digest = sha256.convert([...digest, ...utf8.encode(salt)]).bytes;
    }
    return base64Encode(digest);
  }

  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  Future<BiometricCapability> getBiometricCapability() async {
    try {
      final supported = await _localAuth.isDeviceSupported();
      final canCheck = await _localAuth.canCheckBiometrics;
      final available = await _localAuth.getAvailableBiometrics();
      final hasFp = available.contains(BiometricType.fingerprint) ||
          available.contains(BiometricType.strong);
      final hasFace = available.contains(BiometricType.face);
      final label = Platform.isWindows
          ? 'Windows Hello'
          : hasFp
              ? 'Fingerprint'
              : hasFace
                  ? 'Face Unlock'
                  : 'Device Biometrics';
      return BiometricCapability(
        isSupported: supported,
        canCheckBiometrics: canCheck,
        hasFingerprint: hasFp,
        hasFace: hasFace,
        label: label,
      );
    } catch (_) {
      return const BiometricCapability(
        isSupported: false,
        canCheckBiometrics: false,
        hasFingerprint: false,
        hasFace: false,
        label: 'Biometrics',
      );
    }
  }

  Future<({bool success, String? error})> authenticateBiometric({
    String reason = 'Verify your identity to unlock DaliHub Vault',
    bool biometricOnly = false,
  }) async {
    try {
      final ok = await _localAuth.authenticate(
        localizedReason: reason,
        options: AuthenticationOptions(
          stickyAuth: true,
          biometricOnly: biometricOnly,
          useErrorDialogs: true,
        ),
      );
      return (success: ok, error: ok ? null : 'Authentication cancelled.');
    } on PlatformException catch (e) {
      return (
        success: false,
        error: e.message ?? 'Biometric verification unavailable (${e.code}).',
      );
    } catch (e) {
      return (success: false, error: e.toString());
    }
  }

  /// Windows/Desktop convenience: explicitly invoked only when user clicks
  /// "Import from GitHub CLI (gh)" in Vault Setup.
  Future<String?> importFromGhCli() async {
    if (!Platform.isWindows && !Platform.isLinux && !Platform.isMacOS) return null;
    try {
      final res = await Process.run('gh', ['auth', 'token'])
          .timeout(const Duration(seconds: 6));
      if (res.exitCode == 0) {
        final token = res.stdout.toString().trim();
        if (token.isNotEmpty) return token;
      }
      return null;
    } catch (_) {
      return null;
    }
  }
}
