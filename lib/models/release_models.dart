import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show kIsWeb;

const String kAppVersion = '1.1.0';
const String kDefaultOwner = 'DALI951';
const String kSelfRepo = 'dalihub';
const String kPagesCatalogUrl = 'https://dali951.github.io/dalihub/catalog.json';

enum LockMode { vaultOnly, fullApp }

class ReleaseAsset {
  const ReleaseAsset({
    this.id,
    required this.name,
    required this.size,
    required this.downloadCount,
    required this.contentType,
    required this.downloadUrl,
    this.apiUrl = '',
    required this.platform,
    required this.isPrimaryCandidate,
  });

  final int? id;
  final String name;
  final int size;
  final int downloadCount;
  final String contentType;
  final String downloadUrl;
  final String apiUrl;
  final String platform;
  final bool isPrimaryCandidate;

  String get extensionLabel {
    final lower = name.toLowerCase();
    if (lower.endsWith('.apk')) return 'APK';
    if (lower.endsWith('.aab')) return 'AAB';
    if (lower.endsWith('.ipa')) return 'IPA';
    if (lower.endsWith('.exe')) return lower.contains('setup') ? 'SETUP' : 'EXE';
    if (lower.endsWith('.msi')) return 'MSI';
    if (lower.endsWith('.zip')) return 'ZIP';
    if (lower.endsWith('.dmg')) return 'DMG';
    if (lower.endsWith('.appimage')) return 'APPIMAGE';
    if (lower.endsWith('.deb')) return 'DEB';
    if (lower.endsWith('.tar.gz')) return 'TAR.GZ';
    if (lower.endsWith('.json')) return 'JSON';
    final dot = name.lastIndexOf('.');
    if (dot >= 0 && dot < name.length - 1) {
      return name.substring(dot + 1).toUpperCase();
    }
    return 'FILE';
  }

  factory ReleaseAsset.fromJson(Map<String, dynamic> j) {
    final name = (j['name'] ?? '').toString();
    return ReleaseAsset(
      id: j['id'] is int ? j['id'] as int : int.tryParse('${j['id'] ?? ''}'),
      name: name,
      size: (j['size'] as num?)?.toInt() ?? 0,
      downloadCount: (j['downloadCount'] as num?)?.toInt() ?? 0,
      contentType: (j['contentType'] ?? 'application/octet-stream').toString(),
      downloadUrl: (j['downloadUrl'] ?? '').toString(),
      apiUrl: (j['apiUrl'] ?? '').toString(),
      platform: (j['platform'] ?? detectAssetPlatform(name)).toString(),
      isPrimaryCandidate: j['isPrimaryCandidate'] is bool
          ? j['isPrimaryCandidate'] as bool
          : isBinaryAssetName(name),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'size': size,
        'downloadCount': downloadCount,
        'contentType': contentType,
        'downloadUrl': downloadUrl,
        'apiUrl': apiUrl,
        'platform': platform,
        'isPrimaryCandidate': isPrimaryCandidate,
      };
}

class AppRelease {
  const AppRelease({
    this.id,
    required this.tagName,
    required this.name,
    required this.body,
    required this.prerelease,
    this.publishedAt,
    required this.htmlUrl,
    required this.assets,
  });

  final int? id;
  final String tagName;
  final String name;
  final String body;
  final bool prerelease;
  final DateTime? publishedAt;
  final String htmlUrl;
  final List<ReleaseAsset> assets;

  List<ReleaseAsset> get binaryAssets =>
      assets.where((a) => a.isPrimaryCandidate).toList();

  ReleaseAsset? pickPrimaryAsset({String? overridePlatform}) {
    final list = binaryAssets;
    if (list.isEmpty) return assets.isNotEmpty ? assets.first : null;
    final pref = overridePlatform ?? currentHostPlatform();
    int score(ReleaseAsset a) {
      final n = a.name.toLowerCase();
      var s = 0;
      if (pref == 'android' && n.endsWith('.apk')) s += 80;
      if (pref == 'windows' &&
          (n.endsWith('.exe') ||
              n.endsWith('.msi') ||
              (n.contains('win') && n.endsWith('.zip')))) {
        s += 80;
      }
      if (n.contains('latest')) s += 16;
      if (n.contains('setup')) s += 12;
      if (n.contains('portable')) s += 8;
      if (n.endsWith('.apk')) s += 24;
      if (n.endsWith('.exe')) s += 22;
      if (n.endsWith('.zip')) s += 12;
      return s;
    }

    final sorted = [...list]..sort((a, b) => score(b).compareTo(score(a)));
    return sorted.first;
  }

  factory AppRelease.fromJson(Map<String, dynamic> j) {
    final rawAssets = (j['assets'] as List?) ?? const [];
    return AppRelease(
      id: j['id'] is int ? j['id'] as int : int.tryParse('${j['id'] ?? ''}'),
      tagName: (j['tagName'] ?? '').toString(),
      name: (j['name'] ?? j['tagName'] ?? '').toString(),
      body: (j['body'] ?? '').toString(),
      prerelease: j['prerelease'] == true,
      publishedAt: j['publishedAt'] != null
          ? DateTime.tryParse(j['publishedAt'].toString())
          : null,
      htmlUrl: (j['htmlUrl'] ?? '').toString(),
      assets: rawAssets
          .whereType<Map>()
          .map((e) => ReleaseAsset.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'tagName': tagName,
        'name': name,
        'body': body,
        'prerelease': prerelease,
        'publishedAt': publishedAt?.toUtc().toIso8601String(),
        'htmlUrl': htmlUrl,
        'assets': assets.map((a) => a.toJson()).toList(),
      };
}

class RepoApp {
  const RepoApp({
    this.id,
    required this.name,
    required this.fullName,
    required this.displayName,
    required this.description,
    required this.isPrivate,
    required this.isArchived,
    required this.language,
    required this.stars,
    required this.forks,
    required this.topics,
    required this.htmlUrl,
    required this.homepage,
    this.pushedAt,
    required this.category,
    required this.accentHex,
    required this.featured,
    required this.priority,
    required this.platforms,
    required this.totalDownloads,
    this.latestRelease,
    required this.releases,
  });

  final int? id;
  final String name;
  final String fullName;
  final String displayName;
  final String description;
  final bool isPrivate;
  final bool isArchived;
  final String language;
  final int stars;
  final int forks;
  final List<String> topics;
  final String htmlUrl;
  final String homepage;
  final DateTime? pushedAt;
  final String category;
  final String accentHex;
  final bool featured;
  final int priority;
  final List<String> platforms;
  final int totalDownloads;
  final AppRelease? latestRelease;
  final List<AppRelease> releases;

  bool get hasRelease => latestRelease != null;

  DateTime? get sortTimestamp => latestRelease?.publishedAt ?? pushedAt;

  String get initials {
    final parts = displayName
        .split(RegExp(r'[\s\-_]+'))
        .where((p) => p.isNotEmpty)
        .take(2)
        .toList();
    if (parts.isEmpty) return 'D';
    return parts.map((p) => p[0].toUpperCase()).join();
  }

  bool matchesQuery(String rawQuery) {
    final q = rawQuery.trim().toLowerCase();
    if (q.isEmpty) return true;
    final terms = q.split(RegExp(r'\s+')).where((t) => t.isNotEmpty);
    final hay = StringBuffer()
      ..write(displayName.toLowerCase())
      ..write(' ')
      ..write(name.toLowerCase())
      ..write(' ')
      ..write(description.toLowerCase())
      ..write(' ')
      ..write(language.toLowerCase())
      ..write(' ')
      ..write(category.toLowerCase())
      ..write(' ')
      ..write(isPrivate ? 'private vault' : 'public open')
      ..write(' ')
      ..write(topics.join(' ').toLowerCase())
      ..write(' ')
      ..write((latestRelease?.tagName ?? '').toLowerCase())
      ..write(' ')
      ..write(
        (latestRelease?.assets ?? const [])
            .map((a) => a.name.toLowerCase())
            .join(' '),
      );
    final text = hay.toString();
    return terms.every(text.contains);
  }

  factory RepoApp.fromJson(Map<String, dynamic> j) {
    final rawRels = (j['releases'] as List?) ?? const [];
    final rels = rawRels
        .whereType<Map>()
        .map((e) => AppRelease.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final latest = j['latestRelease'] is Map
        ? AppRelease.fromJson(Map<String, dynamic>.from(j['latestRelease'] as Map))
        : (rels.isNotEmpty ? rels.first : null);
    return RepoApp(
      id: j['id'] is int ? j['id'] as int : int.tryParse('${j['id'] ?? ''}'),
      name: (j['name'] ?? '').toString(),
      fullName: (j['fullName'] ?? '$kDefaultOwner/${j['name'] ?? ''}').toString(),
      displayName: (j['displayName'] ?? prettifyRepoName('${j['name'] ?? ''}')).toString(),
      description: (j['description'] ?? '').toString(),
      isPrivate: j['isPrivate'] == true,
      isArchived: j['isArchived'] == true,
      language: (j['language'] ?? 'Multi').toString(),
      stars: (j['stars'] as num?)?.toInt() ?? 0,
      forks: (j['forks'] as num?)?.toInt() ?? 0,
      topics: ((j['topics'] as List?) ?? const []).map((e) => '$e').toList(),
      htmlUrl: (j['htmlUrl'] ?? '').toString(),
      homepage: (j['homepage'] ?? '').toString(),
      pushedAt: j['pushedAt'] != null ? DateTime.tryParse(j['pushedAt'].toString()) : null,
      category: (j['category'] ?? 'Utilities').toString(),
      accentHex: (j['accent'] ?? j['accentHex'] ?? '#f43f5e').toString(),
      featured: j['featured'] == true,
      priority: (j['priority'] as num?)?.toInt() ?? 0,
      platforms: ((j['platforms'] as List?) ?? const []).map((e) => '$e').toList(),
      totalDownloads: (j['totalDownloads'] as num?)?.toInt() ?? 0,
      latestRelease: latest,
      releases: rels,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'fullName': fullName,
        'displayName': displayName,
        'description': description,
        'isPrivate': isPrivate,
        'isArchived': isArchived,
        'language': language,
        'stars': stars,
        'forks': forks,
        'topics': topics,
        'htmlUrl': htmlUrl,
        'homepage': homepage,
        'pushedAt': pushedAt?.toUtc().toIso8601String(),
        'category': category,
        'accent': accentHex,
        'featured': featured,
        'priority': priority,
        'platforms': platforms,
        'totalDownloads': totalDownloads,
        'latestRelease': latestRelease?.toJson(),
        'releases': releases.map((r) => r.toJson()).toList(),
      };
}

class RadarEvent {
  const RadarEvent({
    required this.repo,
    required this.displayName,
    required this.kind,
    required this.detail,
    required this.isPrivate,
    required this.at,
    required this.unseen,
  });

  final String repo;
  final String displayName;
  final String kind; // 'NEW APP' | 'NEW RELEASE' | 'RELEASE'
  final String detail;
  final bool isPrivate;
  final DateTime at;
  final bool unseen;

  RadarEvent copyWith({bool? unseen}) => RadarEvent(
        repo: repo,
        displayName: displayName,
        kind: kind,
        detail: detail,
        isPrivate: isPrivate,
        at: at,
        unseen: unseen ?? this.unseen,
      );

  factory RadarEvent.fromJson(Map<String, dynamic> j) => RadarEvent(
        repo: (j['repo'] ?? '').toString(),
        displayName: (j['displayName'] ?? j['repo'] ?? '').toString(),
        kind: (j['kind'] ?? 'RELEASE').toString(),
        detail: (j['detail'] ?? '').toString(),
        isPrivate: j['isPrivate'] == true,
        at: DateTime.tryParse('${j['at'] ?? ''}') ?? DateTime.now().toUtc(),
        unseen: j['unseen'] == true,
      );

  Map<String, dynamic> toJson() => {
        'repo': repo,
        'displayName': displayName,
        'kind': kind,
        'detail': detail,
        'isPrivate': isPrivate,
        'at': at.toUtc().toIso8601String(),
        'unseen': unseen,
      };
}

enum DownloadStatus { downloading, completed, failed, cancelled }

class DownloadRecord {
  const DownloadRecord({
    required this.key,
    required this.repoName,
    required this.appTitle,
    required this.tagName,
    required this.assetName,
    required this.localPath,
    required this.receivedBytes,
    required this.totalBytes,
    required this.status,
    required this.updatedAt,
    this.isPrivate = false,
    this.isSelfUpdate = false,
    this.pendingInstall = false,
    this.errorMessage,
    this.bytesPerSec = 0,
  });

  final String key;
  final String repoName;
  final String appTitle;
  final String tagName;
  final String assetName;
  final String localPath;
  final int receivedBytes;
  final int totalBytes;
  final DownloadStatus status;
  final DateTime updatedAt;
  final bool isPrivate;
  final bool isSelfUpdate;
  final bool pendingInstall;
  final String? errorMessage;
  final double bytesPerSec;

  double get progress =>
      totalBytes > 0 ? (receivedBytes / totalBytes).clamp(0.0, 1.0) : 0.0;

  String get etaLabel => formatEta(receivedBytes, totalBytes, bytesPerSec);

  DownloadRecord copyWith({
    int? receivedBytes,
    int? totalBytes,
    DownloadStatus? status,
    DateTime? updatedAt,
    bool? isSelfUpdate,
    bool? pendingInstall,
    String? errorMessage,
    bool clearError = false,
    double? bytesPerSec,
  }) =>
      DownloadRecord(
        key: key,
        repoName: repoName,
        appTitle: appTitle,
        tagName: tagName,
        assetName: assetName,
        localPath: localPath,
        receivedBytes: receivedBytes ?? this.receivedBytes,
        totalBytes: totalBytes ?? this.totalBytes,
        status: status ?? this.status,
        updatedAt: updatedAt ?? this.updatedAt,
        isPrivate: isPrivate,
        isSelfUpdate: isSelfUpdate ?? this.isSelfUpdate,
        pendingInstall: pendingInstall ?? this.pendingInstall,
        errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
        bytesPerSec: bytesPerSec ?? this.bytesPerSec,
      );

  factory DownloadRecord.fromJson(Map<String, dynamic> j) {
    final updatedMs = (j['updatedAtMs'] as num?)?.toInt();
    return DownloadRecord(
      key: (j['key'] ?? '').toString(),
      repoName: (j['repoName'] ?? '').toString(),
      appTitle: (j['appTitle'] ?? '').toString(),
      tagName: (j['tagName'] ?? '').toString(),
      assetName: (j['assetName'] ?? '').toString(),
      localPath: (j['localPath'] ?? '').toString(),
      receivedBytes: (j['receivedBytes'] as num?)?.toInt() ?? 0,
      totalBytes: (j['totalBytes'] as num?)?.toInt() ?? 0,
      bytesPerSec: (j['bytesPerSec'] as num?)?.toDouble() ?? 0,
      status: DownloadStatus.values.firstWhere(
        (s) => s.name == j['status'],
        orElse: () => DownloadStatus.completed,
      ),
      updatedAt: updatedMs != null
          ? DateTime.fromMillisecondsSinceEpoch(updatedMs)
          : (DateTime.tryParse('${j['updatedAt'] ?? ''}') ?? DateTime.now()),
      isPrivate: j['isPrivate'] == true,
      isSelfUpdate: j['isSelfUpdate'] == true,
      pendingInstall: j['pendingInstall'] == true,
      errorMessage: j['errorMessage']?.toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'key': key,
        'repoName': repoName,
        'appTitle': appTitle,
        'tagName': tagName,
        'assetName': assetName,
        'localPath': localPath,
        'receivedBytes': receivedBytes,
        'totalBytes': totalBytes,
        'status': status.name,
        'updatedAt': updatedAt.toUtc().toIso8601String(),
        'isPrivate': isPrivate,
        'isSelfUpdate': isSelfUpdate,
        'pendingInstall': pendingInstall,
        if (errorMessage != null) 'errorMessage': errorMessage,
      };
}

class SelfUpdateInfo {
  const SelfUpdateInfo({
    required this.currentVersion,
    required this.latestTag,
    required this.releaseNotes,
    required this.releaseUrl,
    this.asset,
    required this.hasUpdate,
  });

  final String currentVersion;
  final String latestTag;
  final String releaseNotes;
  final String releaseUrl;
  final ReleaseAsset? asset;
  final bool hasUpdate;
}

// ---------- Utility Functions ----------

String currentHostPlatform() {
  if (kIsWeb) return 'web';
  if (Platform.isAndroid) return 'android';
  if (Platform.isWindows) return 'windows';
  if (Platform.isMacOS) return 'macos';
  if (Platform.isLinux) return 'linux';
  if (Platform.isIOS) return 'ios';
  return 'other';
}

String detectAssetPlatform(String assetName) {
  final n = assetName.toLowerCase();
  if (n.endsWith('.apk') || n.endsWith('.aab')) return 'android';
  if (n.endsWith('.ipa')) return 'ios';
  if (n.endsWith('.exe') ||
      n.endsWith('.msi') ||
      n.endsWith('.msix') ||
      n.contains('win')) {
    return 'windows';
  }
  if (n.endsWith('.dmg') || n.endsWith('.pkg') || n.contains('mac')) return 'macos';
  if (n.endsWith('.appimage') || n.endsWith('.deb') || n.contains('linux')) {
    return 'linux';
  }
  if (n.endsWith('.xpi') ||
      n.endsWith('.crx') ||
      n.contains('extension') ||
      n.contains('chrome')) {
    return 'extension';
  }
  if (n.endsWith('.zip') || n.endsWith('.7z') || n.endsWith('.tar.gz')) {
    return 'archive';
  }
  return 'other';
}

bool isBinaryAssetName(String assetName) {
  final n = assetName.toLowerCase();
  return !(n == 'version.json' ||
      n.endsWith('.sha256') ||
      n.endsWith('.sha256.txt') ||
      n.endsWith('.sig') ||
      n.endsWith('.blockmap'));
}

String prettifyRepoName(String repoName) {
  final spaced = repoName
      .replaceAll(RegExp(r'[-_]+'), ' ')
      .replaceAllMapped(RegExp(r'([a-z])([A-Z])'), (m) => '${m[1]} ${m[2]}')
      .trim();
  if (spaced.isEmpty) return repoName;
  return spaced
      .split(RegExp(r'\s+'))
      .map((w) => w.isEmpty ? '' : '${w[0].toUpperCase()}${w.substring(1)}')
      .join(' ');
}

String classifyRepoCategory(String name, String description, List<String> topics) {
  final hay = '$name $description ${topics.join(' ')}'.toLowerCase();
  if (RegExp(r'(gemini|ai|voice|whisper|tts|llm|neural|agent|mina|luna|antigravity|opencode|snap)')
      .hasMatch(hay)) {
    return 'AI & Voice';
  }
  if (RegExp(r'(karaoke|lyric|music|audio|tv|stream|video|egydead|blkom|media|remotion|intro|suno)')
      .hasMatch(hay)) {
    return 'Music & Media';
  }
  if (RegExp(r'(habit|focus|guard|short|feed|launcher|budget|task|study|streak|calisthenics|still|coach|checklist|life|future)')
      .hasMatch(hay)) {
    return 'Focus & Habits';
  }
  if (RegExp(r'(game|aoe|chess|card|mod|unity|minecraft|stickman|age|arcade|tortilla|score|duel)')
      .hasMatch(hay)) {
    return 'Gaming & Mods';
  }
  if (RegExp(r'(pinpulse|quran|social|chat|friend|family)').hasMatch(hay)) {
    return 'Social & Mobile';
  }
  return 'Utilities';
}

String accentForCategory(String category) {
  switch (category) {
    case 'AI & Voice':
      return '#a78bfa';
    case 'Music & Media':
      return '#fb7185';
    case 'Focus & Habits':
      return '#34d399';
    case 'Gaming & Mods':
      return '#fbbf24';
    case 'Social & Mobile':
      return '#38bdf8';
    default:
      return '#f43f5e';
  }
}

/// Compares version tags like `v1.2.10` vs `1.2.3+1`.
/// Returns positive if [a] > [b], negative if [a] < [b], 0 if equal.
int compareSemver(String a, String b) {
  List<int> parse(String raw) {
    final cleaned = raw.trim().replaceFirst(RegExp(r'^[vV]'), '');
    final main = cleaned.split(RegExp(r'[-+]')).first;
    final nums = RegExp(r'\d+')
        .allMatches(main)
        .map((m) => int.tryParse(m.group(0) ?? '0') ?? 0)
        .toList();
    while (nums.length < 3) {
      nums.add(0);
    }
    return nums;
  }

  final pa = parse(a);
  final pb = parse(b);
  final len = pa.length > pb.length ? pa.length : pb.length;
  for (var i = 0; i < len; i++) {
    final va = i < pa.length ? pa[i] : 0;
    final vb = i < pb.length ? pb[i] : 0;
    if (va != vb) return va.compareTo(vb);
  }
  return 0;
}

String formatBytes(int bytes) {
  if (bytes <= 0) return '0 B';
  const units = ['B', 'KB', 'MB', 'GB'];
  var value = bytes.toDouble();
  var idx = 0;
  while (value >= 1024 && idx < units.length - 1) {
    value /= 1024;
    idx++;
  }
  final decimals = (value >= 10 || idx == 0) ? 0 : 1;
  return '${value.toStringAsFixed(decimals)} ${units[idx]}';
}

String formatEta(int receivedBytes, int totalBytes, double bytesPerSec) {
  if (totalBytes <= 0 || receivedBytes >= totalBytes || bytesPerSec <= 1024) {
    return '';
  }
  final remainingSec = ((totalBytes - receivedBytes) / bytesPerSec).round();
  if (remainingSec <= 0 || remainingSec > 36000) return '';
  if (remainingSec < 60) return '~${remainingSec}s left';
  final m = remainingSec ~/ 60;
  final s = remainingSec % 60;
  return '~${m}m ${s}s left';
}

String formatRelativeTime(DateTime? dt) {
  if (dt == null) return '';
  final diff = DateTime.now().difference(dt.toLocal());
  if (diff.inSeconds < 60) return 'just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
  if (diff.inHours < 24) return '${diff.inHours}h ago';
  if (diff.inDays < 30) return '${diff.inDays}d ago';
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  final local = dt.toLocal();
  return '${months[local.month - 1]} ${local.day}, ${local.year}';
}
