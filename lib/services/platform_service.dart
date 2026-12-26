import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/release_models.dart';

class ApkInfo {
  const ApkInfo({
    required this.packageName,
    required this.versionName,
    required this.versionCode,
    required this.sizeBytes,
  });

  final String packageName;
  final String versionName;
  final int versionCode;
  final int sizeBytes;
}

class PlatformService {
  static const _channel = MethodChannel('com.dali951.dalihub/platform');
  static const _downloadEventsChannel = EventChannel('com.dali951.dalihub/download_events');

  Stream<Map<String, dynamic>>? _downloadEventsStream;

  /// Stream of live Android native foreground-service download events.
  Stream<Map<String, dynamic>> get androidDownloadEvents {
    if (!Platform.isAndroid) {
      return const Stream.empty();
    }
    _downloadEventsStream ??= _downloadEventsChannel
        .receiveBroadcastStream()
        .where((e) => e is Map)
        .map((e) => Map<String, dynamic>.from(e as Map));
    return _downloadEventsStream!;
  }

  Future<Directory> getDownloadsRoot() async {
    if (Platform.isWindows) {
      final profile = Platform.environment['USERPROFILE'];
      if (profile != null && profile.isNotEmpty) {
        final dir = Directory('$profile\\Downloads\\DaliHub');
        await dir.create(recursive: true);
        return dir;
      }
    }
    if (Platform.isAndroid) {
      final ext = await getExternalStorageDirectory();
      final base = ext ?? await getApplicationDocumentsDirectory();
      final dir = Directory('${base.path}/DaliHubDownloads');
      await dir.create(recursive: true);
      return dir;
    }
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}${Platform.pathSeparator}DaliHub');
    await dir.create(recursive: true);
    return dir;
  }

  Future<String> buildAssetDestPath(String repoName, String assetName) async {
    final root = await getDownloadsRoot();
    final safeRepo = repoName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final safeFile = assetName.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), '_');
    final dir = Directory('${root.path}${Platform.pathSeparator}$safeRepo');
    await dir.create(recursive: true);
    return '${dir.path}${Platform.pathSeparator}$safeFile';
  }

  Future<int> calculateDownloadsStorageBytes() async {
    try {
      final root = await getDownloadsRoot();
      if (!await root.exists()) return 0;
      var total = 0;
      await for (final entity in root.list(recursive: true, followLinks: false)) {
        if (entity is File) {
          try {
            total += await entity.length();
          } catch (_) {}
        }
      }
      return total;
    } catch (_) {
      return 0;
    }
  }

  /// Starts a persistent Android Foreground Service download that keeps running
  /// uninterrupted even when the user switches to another app or turns off the screen.
  Future<bool> startAndroidBackgroundDownload({
    required String key,
    required String repoName,
    required String appTitle,
    required String tagName,
    required String assetName,
    required String destPath,
    required String url,
    required int totalBytes,
    required bool isPrivate,
    required bool isSelfUpdate,
    required bool autoInstall,
    String? token,
  }) async {
    if (!Platform.isAndroid) return false;
    final ok = await _channel.invokeMethod<bool>('startBackgroundDownload', {
      'key': key,
      'repoName': repoName,
      'appTitle': appTitle,
      'tagName': tagName,
      'assetName': assetName,
      'destPath': destPath,
      'url': url,
      'totalBytes': totalBytes,
      'isPrivate': isPrivate,
      'isSelfUpdate': isSelfUpdate,
      'autoInstall': autoInstall,
      'token': token,
      'userAgent': 'DaliHub/$kAppVersion (DALI951)',
    });
    return ok == true;
  }

  Future<void> cancelAndroidBackgroundDownload(String? key) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('cancelBackgroundDownload', {'key': key});
    } catch (_) {}
  }

  Future<List<Map<String, dynamic>>> getAndroidBackgroundDownloads() async {
    if (!Platform.isAndroid) return const [];
    try {
      final list = await _channel.invokeMethod<List<dynamic>>('getBackgroundDownloads');
      if (list == null) return const [];
      return list
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> clearAndroidBackgroundDownloadRecord(String key) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('clearBackgroundDownloadRecord', {'key': key});
    } catch (_) {}
  }

  Future<bool> canInstallPackages() async {
    if (!Platform.isAndroid) return true;
    try {
      return (await _channel.invokeMethod<bool>('canInstallPackages')) == true;
    } catch (_) {
      return true;
    }
  }

  Future<bool> areNotificationsEnabled() async {
    if (!Platform.isAndroid) return true;
    try {
      return (await _channel.invokeMethod<bool>('areNotificationsEnabled')) == true;
    } catch (_) {
      return true;
    }
  }

  Future<bool> requestNotificationPermission() async {
    if (!Platform.isAndroid) return true;
    try {
      return (await _channel.invokeMethod<bool>('requestNotificationPermission')) == true;
    } catch (_) {
      return false;
    }
  }

  Future<void> openNotificationSettings() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('openNotificationSettings');
    } catch (_) {}
  }

  Future<void> openInstallPermissionSettings() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('openInstallPermissionSettings');
    } catch (_) {}
  }

  Future<ApkInfo?> inspectApk(String filePath) async {
    if (!Platform.isAndroid) return null;
    try {
      final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>('inspectApk', {'path': filePath});
      if (raw == null) return null;
      return ApkInfo(
        packageName: (raw['packageName'] ?? '').toString(),
        versionName: (raw['versionName'] ?? '').toString(),
        versionCode: (raw['versionCode'] as num?)?.toInt() ?? 0,
        sizeBytes: (raw['sizeBytes'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      return null;
    }
  }

  /// Installs APK on Android (returns 'launched' or 'permission_required').
  Future<String> installApk(String filePath) async {
    if (!Platform.isAndroid) return 'unsupported';
    final res = await _channel.invokeMethod<String>('installApk', {'path': filePath});
    return res ?? 'launched';
  }

  /// Opens any downloaded file using the OS handler.
  Future<void> openDownloadedFile(String filePath) async {
    if (Platform.isAndroid) {
      if (filePath.toLowerCase().endsWith('.apk')) {
        await installApk(filePath);
        return;
      }
      await _channel.invokeMethod('openFile', {'path': filePath, 'mime': '*/*'});
      return;
    }
    if (Platform.isWindows) {
      await Process.start(
        'cmd',
        ['/c', 'start', '', filePath],
        mode: ProcessStartMode.detached,
      );
      return;
    }
    await launchUrl(Uri.file(filePath));
  }

  Future<void> revealInExplorer(String filePath) async {
    if (!Platform.isWindows) return;
    await Process.start(
      'explorer.exe',
      ['/select,$filePath'],
      mode: ProcessStartMode.detached,
    );
  }

  Future<String?> extractZipOnWindows(String zipPath) async {
    if (!Platform.isWindows) return null;
    final outDir = zipPath.replaceAll(RegExp(r'\.zip$', caseSensitive: false), '');
    final escapedZip = zipPath.replaceAll("'", "''");
    final escapedOut = outDir.replaceAll("'", "''");
    final res = await Process.run('powershell', [
      '-NoProfile',
      '-ExecutionPolicy',
      'Bypass',
      '-Command',
      "Expand-Archive -LiteralPath '$escapedZip' -DestinationPath '$escapedOut' -Force",
    ]);
    if (res.exitCode != 0) {
      throw ProcessException('powershell', ['Expand-Archive'], res.stderr.toString(), res.exitCode);
    }
    await Process.start('explorer.exe', [outDir], mode: ProcessStartMode.detached);
    return outDir;
  }

  /// Launches a downloaded Windows Setup `.exe` installer and closes DaliHub cleanly so files can update.
  Future<void> launchWindowsSetupInstaller(String exePath) async {
    if (!Platform.isWindows) return;
    await Process.start(
      exePath,
      const ['/CLOSEAPPLICATIONS', '/RESTARTAPPLICATIONS'],
      mode: ProcessStartMode.detached,
    );
    exit(0);
  }

  /// Applies an in-place Windows update from a downloaded `dalihub-windows-x64.zip`,
  /// replacing the current installation folder after `dalihub.exe` exits and relaunching it.
  Future<void> applyWindowsSelfUpdate(String zipPath) async {
    if (!Platform.isWindows) return;
    final exePath = Platform.resolvedExecutable;
    final installDir = File(exePath).parent.path;
    final currentPid = pid;
    final tempDir = await getTemporaryDirectory();
    final scriptPath = '${tempDir.path}\\dalihub_apply_update.ps1';
    final stageDir = '${tempDir.path}\\dalihub_update_stage';

    final ps = '''
\$ErrorActionPreference = 'Stop'
\$targetPid = $currentPid
for (\$i = 0; \$i -lt 40; \$i++) {
  if (-not (Get-Process -Id \$targetPid -ErrorAction SilentlyContinue)) { break }
  Start-Sleep -Milliseconds 250
}
if (Test-Path -LiteralPath '$stageDir') { Remove-Item -LiteralPath '$stageDir' -Recurse -Force }
Expand-Archive -LiteralPath '${zipPath.replaceAll("'", "''")}' -DestinationPath '$stageDir' -Force
\$src = '$stageDir'
\$sub = Get-ChildItem -LiteralPath \$src
if (\$sub.Count -eq 1 -and \$sub[0].PSIsContainer -and (Test-Path (Join-Path \$sub[0].FullName 'dalihub.exe'))) {
  \$src = \$sub[0].FullName
}
Copy-Item -Path (Join-Path \$src '*') -Destination '${installDir.replaceAll("'", "''")}' -Recurse -Force
Start-Process -FilePath '${exePath.replaceAll("'", "''")}'
Remove-Item -LiteralPath '$stageDir' -Recurse -Force -ErrorAction SilentlyContinue
''';

    await File(scriptPath).writeAsString(ps);
    await Process.start(
      'powershell',
      ['-NoProfile', '-WindowStyle', 'Hidden', '-ExecutionPolicy', 'Bypass', '-File', scriptPath],
      mode: ProcessStartMode.detached,
    );
    exit(0);
  }

  Future<void> setAndroidSecureFlag(bool enabled) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('setSecureFlag', {'enabled': enabled});
    } catch (_) {}
  }

  Future<void> showRadarNotification(String title, String body, {int id = 1001}) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('showNotification', {
        'title': title,
        'body': body,
        'id': id,
      });
    } catch (_) {}
  }

  Future<void> openExternalUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}
