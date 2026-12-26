import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dalihub/models/release_models.dart';
import 'package:dalihub/services/vault_auth_service.dart';
import 'package:dalihub/state/hub_controller.dart';
import 'package:dalihub/widgets/cinema_markdown.dart';

RepoApp _fakeApp({
  required String name,
  String? tag,
  bool isPrivate = false,
  List<ReleaseAsset> assets = const [],
  String desc = 'Test app',
  String lang = 'Dart',
}) {
  final rel = tag == null
      ? null
      : AppRelease(
          tagName: tag,
          name: tag,
          body: 'Notes',
          prerelease: false,
          publishedAt: DateTime.utc(2026, 12, 6, 12),
          htmlUrl: 'https://github.com/DALI951/$name/releases/$tag',
          assets: assets,
        );
  return RepoApp(
    name: name,
    fullName: 'DALI951/$name',
    displayName: prettifyRepoName(name),
    description: desc,
    isPrivate: isPrivate,
    isArchived: false,
    language: lang,
    stars: 0,
    forks: 0,
    topics: const [],
    htmlUrl: 'https://github.com/DALI951/$name',
    homepage: '',
    pushedAt: DateTime.utc(2026, 12, 6, 12),
    category: 'Utilities',
    accentHex: '#f43f5e',
    featured: false,
    priority: 0,
    platforms: assets.map((a) => a.platform).toSet().toList(),
    totalDownloads: 0,
    latestRelease: rel,
    releases: rel == null ? const [] : [rel],
  );
}

void main() {
  group('compareSemver', () {
    test('handles v prefix, multi-digit components, and build suffixes', () {
      expect(compareSemver('v1.2.10', 'v1.2.3'), greaterThan(0));
      expect(compareSemver('2.0.0', 'v1.9.9'), greaterThan(0));
      expect(compareSemver('v1.0.0+1', '1.0.0'), equals(0));
      expect(compareSemver('v1.0.1', 'v1.1.0'), lessThan(0));
      expect(compareSemver('v4.9', 'v4.10'), lessThan(0));
    });
  });

  group('pickPrimaryAsset', () {
    const apk = ReleaseAsset(
      name: 'AoE3Assistant.apk',
      size: 1024,
      downloadCount: 5,
      contentType: 'application/vnd.android.package-archive',
      downloadUrl: 'https://example.com/app.apk',
      platform: 'android',
      isPrimaryCandidate: true,
    );
    const exe = ReleaseAsset(
      name: 'AoE3AssistantSetup.exe',
      size: 2048,
      downloadCount: 10,
      contentType: 'application/octet-stream',
      downloadUrl: 'https://example.com/setup.exe',
      platform: 'windows',
      isPrimaryCandidate: true,
    );
    const meta = ReleaseAsset(
      name: 'version.json',
      size: 120,
      downloadCount: 99,
      contentType: 'application/json',
      downloadUrl: 'https://example.com/version.json',
      platform: 'other',
      isPrimaryCandidate: false,
    );

    final rel = AppRelease(
      tagName: 'v2.1.1',
      name: 'v2.1.1',
      body: '',
      prerelease: false,
      htmlUrl: 'https://example.com',
      assets: const [meta, apk, exe],
    );

    test('prefers APK on Android and Setup EXE on Windows, skipping version.json', () {
      expect(rel.pickPrimaryAsset(overridePlatform: 'android')?.name, 'AoE3Assistant.apk');
      expect(rel.pickPrimaryAsset(overridePlatform: 'windows')?.name, 'AoE3AssistantSetup.exe');
    });
  });

  group('RepoApp.matchesQuery', () {
    test('matches across name, visibility keyword, tag, and binary filename', () {
      final luna = _fakeApp(
        name: 'luna',
        tag: 'v1.3.1',
        isPrivate: true,
        desc: 'Voice companion',
        assets: const [
          ReleaseAsset(
            name: 'luna-latest.apk',
            size: 500000,
            downloadCount: 2,
            contentType: 'application/octet-stream',
            downloadUrl: 'https://example.com/luna.apk',
            platform: 'android',
            isPrimaryCandidate: true,
          ),
        ],
      );
      expect(luna.matchesQuery('luna'), isTrue);
      expect(luna.matchesQuery('private apk'), isTrue);
      expect(luna.matchesQuery('v1.3.1'), isTrue);
      expect(luna.matchesQuery('public'), isFalse);
    });
  });

  group('HubController.computeReleaseDiffs', () {
    test('detects NEW APP and NEW RELEASE accurately', () {
      final prev = <String, String>{
        'mina': 'v1.1.0',
        'daymark': 'v1.0.3',
      };
      final current = [
        _fakeApp(name: 'mina', tag: 'v1.1.1'),
        _fakeApp(name: 'daymark', tag: 'v1.0.3'),
        _fakeApp(name: 'lyricstage', tag: 'v2.0.0'),
      ];
      final diff = HubController.computeReleaseDiffs(
        apps: current,
        previousSnapshot: prev,
        existingRadar: const [],
        now: DateTime.utc(2026, 12, 6, 16),
      );
      expect(diff.badges['mina'], 'NEW RELEASE');
      expect(diff.badges['lyricstage'], 'NEW APP');
      expect(diff.badges.containsKey('daymark'), isFalse);
      expect(diff.events.length, 2);
      expect(diff.events.every((e) => e.unseen), isTrue);
      expect(diff.nextSnapshot['lyricstage'], 'v2.0.0');
    });
  });

  group('VaultAuthService.hashPin & formatting', () {
    test('produces deterministic salted hash and distinct hashes across salts', () {
      final h1 = VaultAuthService.hashPin('2580', 'saltA');
      final h2 = VaultAuthService.hashPin('2580', 'saltA');
      final h3 = VaultAuthService.hashPin('2580', 'saltB');
      final h4 = VaultAuthService.hashPin('9999', 'saltA');
      expect(h1, equals(h2));
      expect(h1, isNot(equals(h3)));
      expect(h1, isNot(equals(h4)));
    });

    test('formats byte sizes cleanly', () {
      expect(formatBytes(0), '0 B');
      expect(formatBytes(512), '512 B');
      expect(formatBytes(1536), '1.5 KB');
      expect(formatBytes(36 * 1024 * 1024), '36 MB');
    });

    test('formats ETA labels accurately', () {
      expect(formatEta(0, 0, 100000), '');
      expect(formatEta(500, 1000, 500), ''); // below speed threshold
      expect(formatEta(5 * 1024 * 1024, 15 * 1024 * 1024, 1024 * 1024), '~10s left');
      expect(formatEta(0, 125 * 1024 * 1024, 1024 * 1024), '~2m 5s left');
    });
  });

  group('DownloadRecord background state serialization', () {
    test('parses native Android service payload fields cleanly', () {
      final rec = DownloadRecord.fromJson({
        'key': 'mina::mina.apk',
        'repoName': 'mina',
        'appTitle': 'Mina',
        'tagName': 'v1.2.0',
        'assetName': 'mina.apk',
        'localPath': '/storage/emulated/0/Android/data/com.dali951.dalihub/files/DaliHubDownloads/mina/mina.apk',
        'receivedBytes': 5242880,
        'totalBytes': 10485760,
        'bytesPerSec': 2097152.0,
        'status': 'completed',
        'updatedAtMs': 1798000000000,
        'isPrivate': false,
        'isSelfUpdate': false,
        'pendingInstall': true,
      });
      expect(rec.key, 'mina::mina.apk');
      expect(rec.status, DownloadStatus.completed);
      expect(rec.pendingInstall, isTrue);
      expect(rec.progress, closeTo(0.5, 0.001));
      expect(rec.updatedAt.millisecondsSinceEpoch, 1798000000000);
    });
  });

  group('HubController preferences backup & restore', () {
    test('exports and restores pinned repos and settings without leaking secrets', () async {
      SharedPreferences.setMockInitialValues({});
      final ctrl = HubController();
      ctrl.togglePin('mina');
      ctrl.togglePin('lyricstage');
      await ctrl.setAutoSyncMinutes(30);
      await ctrl.setAutoInstallOnAndroid(false);

      final exported = ctrl.exportPreferencesBackupJson();
      expect(exported, contains('dalihub_backup_v1'));
      expect(exported, contains('mina'));
      expect(exported, contains('lyricstage'));
      expect(exported, isNot(contains('ghp_')));

      final fresh = HubController();
      final msg = await fresh.importPreferencesBackupJson(exported);
      expect(msg, contains('2 pinned repos'));
      expect(fresh.isPinned('mina'), isTrue);
      expect(fresh.isPinned('lyricstage'), isTrue);
      expect(fresh.autoSyncMinutes, 30);
      expect(fresh.autoInstallOnAndroid, isFalse);
    });
  });

  group('CinemaMarkdown widget', () {
    testWidgets('renders headings, bullets, inline code, and links', (tester) async {
      String? tappedUrl;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CinemaMarkdown(
              data: '''
## What's New
- **Background Downloads**: APKs keep downloading when switching apps
- Verified via `PackageManager` and [Release Notes](https://github.com/DALI951/dalihub)
''',
              onTapLink: (u) => tappedUrl = u,
            ),
          ),
        ),
      );
      expect(find.textContaining("What's New"), findsOneWidget);
      expect(find.textContaining('Background Downloads'), findsOneWidget);
      expect(find.text('PackageManager'), findsOneWidget);
      expect(tappedUrl, isNull);
    });
  });
}
