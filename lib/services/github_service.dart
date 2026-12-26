import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;

import '../models/release_models.dart';

class TokenCheckResult {
  const TokenCheckResult({
    required this.ok,
    this.login = '',
    this.publicReleased = 0,
    this.privateReleased = 0,
    this.totalRepos = 0,
    this.message = '',
  });

  final bool ok;
  final String login;
  final int publicReleased;
  final int privateReleased;
  final int totalRepos;
  final String message;
}

class SyncResult {
  const SyncResult({
    required this.apps,
    required this.syncedAt,
    required this.source,
    this.viewerLogin,
  });

  final List<RepoApp> apps;
  final DateTime syncedAt;
  final String source; // 'graphql' | 'pages' | 'rest' | 'seed'
  final String? viewerLogin;
}

class DownloadCancelToken {
  bool isCancelled = false;
  HttpClient? _client;

  void attach(HttpClient client) => _client = client;

  void cancel() {
    isCancelled = true;
    try {
      _client?.close(force: true);
    } catch (_) {}
  }
}

class GitHubService {
  GitHubService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  static const _userAgent = 'DaliHub/$kAppVersion (DALI951)';

  static const _graphQlQuery = r'''
    query($cursor: String) {
      viewer {
        login
        repositories(
          first: 100
          after: $cursor
          ownerAffiliations: OWNER
          orderBy: {field: PUSHED_AT, direction: DESC}
        ) {
          pageInfo {
            hasNextPage
            endCursor
          }
          nodes {
            databaseId
            name
            nameWithOwner
            description
            isPrivate
            isArchived
            isFork
            url
            homepageUrl
            pushedAt
            stargazerCount
            forkCount
            primaryLanguage { name }
            repositoryTopics(first: 8) {
              nodes { topic { name } }
            }
            releases(first: 6, orderBy: {field: CREATED_AT, direction: DESC}) {
              nodes {
                databaseId
                tagName
                name
                description
                isPrerelease
                isDraft
                publishedAt
                createdAt
                url
                releaseAssets(first: 25) {
                  nodes {
                    name
                    size
                    downloadCount
                    contentType
                    downloadUrl
                  }
                }
              }
            }
          }
        }
      }
    }
  ''';

  Future<SyncResult> loadBundledSeed() async {
    final raw = await rootBundle.loadString('assets/seed_catalog.json');
    final parsed = jsonDecode(raw) as Map<String, dynamic>;
    final apps = ((parsed['apps'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => RepoApp.fromJson(Map<String, dynamic>.from(e)))
        .where((a) => !a.isPrivate)
        .toList();
    return SyncResult(
      apps: _sortApps(apps),
      syncedAt: DateTime.tryParse('${parsed['generatedAt'] ?? ''}') ?? DateTime.now(),
      source: 'seed',
    );
  }

  /// Fetches live public catalog from auto-synced GitHub Pages JSON (zero rate-limit hits!).
  Future<SyncResult> fetchPublicPagesCatalog() async {
    final uri = Uri.parse('$kPagesCatalogUrl?t=${DateTime.now().millisecondsSinceEpoch ~/ 30000}');
    final res = await _client
        .get(uri, headers: {'User-Agent': _userAgent})
        .timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) {
      throw HttpException('Catalog HTTP ${res.statusCode}');
    }
    final parsed = jsonDecode(res.body) as Map<String, dynamic>;
    final apps = ((parsed['apps'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => RepoApp.fromJson(Map<String, dynamic>.from(e)))
        .where((a) => !a.isPrivate)
        .toList();
    return SyncResult(
      apps: _sortApps(apps),
      syncedAt: DateTime.tryParse('${parsed['generatedAt'] ?? ''}') ?? DateTime.now(),
      source: 'pages',
    );
  }

  /// Single-shot paginated GraphQL sync — pulls ALL public + private repos & latest 6 releases each!
  Future<SyncResult> syncAuthenticatedGraphQL(
    String token, {
    Map<String, RepoApp> seedMetadata = const {},
  }) async {
    final cleanToken = token.trim();
    if (cleanToken.isEmpty) {
      throw StateError('Missing GitHub token.');
    }

    final nodes = <Map<String, dynamic>>[];
    String? cursor;
    var viewerLogin = kDefaultOwner;

    for (var page = 0; page < 5; page++) {
      final res = await _client
          .post(
            Uri.parse('https://api.github.com/graphql'),
            headers: {
              'Authorization': 'Bearer $cleanToken',
              'Content-Type': 'application/json',
              'User-Agent': _userAgent,
            },
            body: jsonEncode({
              'query': _graphQlQuery,
              'variables': {'cursor': cursor},
            }),
          )
          .timeout(const Duration(seconds: 25));

      if (res.statusCode == 401 || res.statusCode == 403) {
        throw const HttpException('Unauthorized GitHub token. Check token scopes (needs repo).');
      }
      if (res.statusCode != 200) {
        throw HttpException('GitHub GraphQL error (HTTP ${res.statusCode}).');
      }

      final payload = jsonDecode(res.body) as Map<String, dynamic>;
      final errors = payload['errors'] as List?;
      if (errors != null && errors.isNotEmpty) {
        final msg = (errors.first as Map)['message'] ?? 'GraphQL query failed';
        throw HttpException(msg.toString());
      }

      final viewer = (payload['data'] as Map)['viewer'] as Map<String, dynamic>;
      viewerLogin = (viewer['login'] ?? kDefaultOwner).toString();
      final conn = viewer['repositories'] as Map<String, dynamic>;
      final pageNodes = (conn['nodes'] as List?) ?? const [];
      for (final n in pageNodes) {
        if (n is Map) nodes.add(Map<String, dynamic>.from(n));
      }

      final pageInfo = conn['pageInfo'] as Map<String, dynamic>?;
      if (pageInfo?['hasNextPage'] != true) break;
      cursor = pageInfo?['endCursor']?.toString();
    }

    final apps = <RepoApp>[];
    for (final r in nodes) {
      if (r['isFork'] == true) continue;
      final name = (r['name'] ?? '').toString();
      final isPrivate = r['isPrivate'] == true;
      final seed = seedMetadata[name];
      final lang = ((r['primaryLanguage'] as Map?)?['name'] ?? 'Multi').toString();
      final topics = (((r['repositoryTopics'] as Map?)?['nodes'] as List?) ?? const [])
          .whereType<Map>()
          .map((t) => ((t['topic'] as Map?)?['name'] ?? '').toString())
          .where((s) => s.isNotEmpty)
          .toList();

      final rawRels = (((r['releases'] as Map?)?['nodes'] as List?) ?? const []);
      final releases = <AppRelease>[];
      for (final item in rawRels) {
        if (item is! Map) continue;
        if (item['isDraft'] == true) continue;
        final rawAssets = (((item['releaseAssets'] as Map?)?['nodes'] as List?) ?? const []);
        final assets = rawAssets.whereType<Map>().map((a) {
          final aName = (a['name'] ?? '').toString();
          return ReleaseAsset(
            name: aName,
            size: (a['size'] as num?)?.toInt() ?? 0,
            downloadCount: (a['downloadCount'] as num?)?.toInt() ?? 0,
            contentType: (a['contentType'] ?? 'application/octet-stream').toString(),
            downloadUrl: (a['downloadUrl'] ?? '').toString(),
            platform: detectAssetPlatform(aName),
            isPrimaryCandidate: isBinaryAssetName(aName),
          );
        }).toList();

        final tag = (item['tagName'] ?? '').toString();
        releases.add(AppRelease(
          id: (item['databaseId'] as num?)?.toInt(),
          tagName: tag,
          name: (item['name'] ?? tag).toString().trim().isEmpty
              ? tag
              : item['name'].toString(),
          body: (item['description'] ?? '').toString(),
          prerelease: item['isPrerelease'] == true,
          publishedAt: DateTime.tryParse(
            '${item['publishedAt'] ?? item['createdAt'] ?? ''}',
          ),
          htmlUrl: (item['url'] ?? '').toString(),
          assets: assets,
        ));
      }

      final latest = releases.isNotEmpty ? releases.first : null;
      final platforms = <String>{
        for (final a in (latest?.binaryAssets ?? const <ReleaseAsset>[]))
          if (a.platform != 'other') a.platform,
      }.toList();
      final desc = (r['description'] ?? '').toString().trim();
      final category = seed?.category ?? classifyRepoCategory(name, desc, topics);
      final totalDl = releases.fold<int>(
        0,
        (sum, rel) => sum + rel.assets.fold<int>(0, (s, a) => s + a.downloadCount),
      );

      apps.add(RepoApp(
        id: (r['databaseId'] as num?)?.toInt(),
        name: name,
        fullName: (r['nameWithOwner'] ?? '$viewerLogin/$name').toString(),
        displayName: seed?.displayName ?? prettifyRepoName(name),
        description: seed?.description.isNotEmpty == true
            ? seed!.description
            : (desc.isNotEmpty
                ? desc
                : '${isPrivate ? 'Private' : 'Open-source'} $lang release by @$viewerLogin.'),
        isPrivate: isPrivate,
        isArchived: r['isArchived'] == true,
        language: lang,
        stars: (r['stargazerCount'] as num?)?.toInt() ?? 0,
        forks: (r['forkCount'] as num?)?.toInt() ?? 0,
        topics: topics,
        htmlUrl: (r['url'] ?? '').toString(),
        homepage: (r['homepageUrl'] ?? seed?.homepage ?? '').toString(),
        pushedAt: DateTime.tryParse('${r['pushedAt'] ?? ''}'),
        category: category,
        accentHex: seed?.accentHex ?? accentForCategory(category),
        featured: (seed?.featured ?? false) && !isPrivate && latest != null,
        priority: seed?.priority ?? 0,
        platforms: platforms,
        totalDownloads: totalDl,
        latestRelease: latest,
        releases: releases,
      ));
    }

    return SyncResult(
      apps: _sortApps(apps),
      syncedAt: DateTime.now(),
      source: 'graphql',
      viewerLogin: viewerLogin,
    );
  }

  /// Light public REST fallback when Pages JSON isn't published yet.
  Future<SyncResult> syncPublicRestQuick({
    String owner = kDefaultOwner,
    Map<String, RepoApp> seedMetadata = const {},
  }) async {
    final res = await _client
        .get(
          Uri.parse('https://api.github.com/users/$owner/repos?type=owner&sort=pushed&per_page=100'),
          headers: {
            'Accept': 'application/vnd.github+json',
            'User-Agent': _userAgent,
          },
        )
        .timeout(const Duration(seconds: 20));
    if (res.statusCode != 200) {
      throw HttpException('GitHub REST error (HTTP ${res.statusCode}).');
    }
    final list = (jsonDecode(res.body) as List).whereType<Map>();
    final merged = <RepoApp>[];
    for (final raw in list) {
      if (raw['fork'] == true || raw['private'] == true) continue;
      final name = (raw['name'] ?? '').toString();
      final seed = seedMetadata[name];
      if (seed != null) {
        merged.add(seed);
      } else {
        final desc = (raw['description'] ?? '').toString();
        final cat = classifyRepoCategory(name, desc, const []);
        merged.add(RepoApp(
          id: (raw['id'] as num?)?.toInt(),
          name: name,
          fullName: (raw['full_name'] ?? '$owner/$name').toString(),
          displayName: prettifyRepoName(name),
          description: desc.isNotEmpty ? desc : 'Open-source repository by @$owner.',
          isPrivate: false,
          isArchived: raw['archived'] == true,
          language: (raw['language'] ?? 'Multi').toString(),
          stars: (raw['stargazers_count'] as num?)?.toInt() ?? 0,
          forks: (raw['forks_count'] as num?)?.toInt() ?? 0,
          topics: ((raw['topics'] as List?) ?? const []).map((e) => '$e').toList(),
          htmlUrl: (raw['html_url'] ?? '').toString(),
          homepage: (raw['homepage'] ?? '').toString(),
          pushedAt: DateTime.tryParse('${raw['pushed_at'] ?? ''}'),
          category: cat,
          accentHex: accentForCategory(cat),
          featured: false,
          priority: 0,
          platforms: const [],
          totalDownloads: 0,
          releases: const [],
        ));
      }
    }
    return SyncResult(
      apps: _sortApps(merged),
      syncedAt: DateTime.now(),
      source: 'rest',
    );
  }

  Future<TokenCheckResult> testToken(String token) async {
    try {
      final result = await syncAuthenticatedGraphQL(token);
      final pubRel = result.apps.where((a) => !a.isPrivate && a.hasRelease).length;
      final privRel = result.apps.where((a) => a.isPrivate && a.hasRelease).length;
      return TokenCheckResult(
        ok: true,
        login: result.viewerLogin ?? kDefaultOwner,
        publicReleased: pubRel,
        privateReleased: privRel,
        totalRepos: result.apps.length,
        message: 'Connected as @${result.viewerLogin} · $pubRel public + $privRel private releases',
      );
    } catch (e) {
      return TokenCheckResult(ok: false, message: e.toString());
    }
  }

  /// Checks `DALI951/dalihub` latest GitHub Release for self-updating!
  Future<SelfUpdateInfo> checkSelfUpdate({String? token}) async {
    final headers = <String, String>{
      'Accept': 'application/vnd.github+json',
      'User-Agent': _userAgent,
    };
    if (token != null && token.trim().isNotEmpty) {
      headers['Authorization'] = 'Bearer ${token.trim()}';
    }
    final res = await _client
        .get(
          Uri.parse('https://api.github.com/repos/$kDefaultOwner/$kSelfRepo/releases/latest'),
          headers: headers,
        )
        .timeout(const Duration(seconds: 15));

    if (res.statusCode == 404) {
      return const SelfUpdateInfo(
        currentVersion: kAppVersion,
        latestTag: 'v$kAppVersion',
        releaseNotes: 'No GitHub release published yet.',
        releaseUrl: 'https://github.com/$kDefaultOwner/$kSelfRepo/releases',
        hasUpdate: false,
      );
    }
    if (res.statusCode != 200) {
      throw HttpException('Update check failed (HTTP ${res.statusCode}).');
    }

    final j = jsonDecode(res.body) as Map<String, dynamic>;
    final tag = (j['tag_name'] ?? 'v$kAppVersion').toString();
    final assets = ((j['assets'] as List?) ?? const []).whereType<Map>().map((a) {
      final aName = (a['name'] ?? '').toString();
      return ReleaseAsset(
        id: (a['id'] as num?)?.toInt(),
        name: aName,
        size: (a['size'] as num?)?.toInt() ?? 0,
        downloadCount: (a['download_count'] as num?)?.toInt() ?? 0,
        contentType: (a['content_type'] ?? 'application/octet-stream').toString(),
        downloadUrl: (a['browser_download_url'] ?? '').toString(),
        apiUrl: (a['url'] ?? '').toString(),
        platform: detectAssetPlatform(aName),
        isPrimaryCandidate: isBinaryAssetName(aName),
      );
    }).toList();

    final rel = AppRelease(
      id: (j['id'] as num?)?.toInt(),
      tagName: tag,
      name: (j['name'] ?? tag).toString(),
      body: (j['body'] ?? '').toString(),
      prerelease: j['prerelease'] == true,
      publishedAt: DateTime.tryParse('${j['published_at'] ?? ''}'),
      htmlUrl: (j['html_url'] ?? '').toString(),
      assets: assets,
    );

    final matchAsset = rel.pickPrimaryAsset();
    return SelfUpdateInfo(
      currentVersion: kAppVersion,
      latestTag: tag,
      releaseNotes: rel.body,
      releaseUrl: rel.htmlUrl,
      asset: matchAsset,
      hasUpdate: compareSemver(tag, kAppVersion) > 0,
    );
  }

  /// Resolves the numeric REST API asset URL needed to download PRIVATE release binaries.
  Future<String> resolvePrivateAssetApiUrl({
    required String fullName,
    required String tagName,
    required String assetName,
    required String token,
  }) async {
    final encodedTag = Uri.encodeComponent(tagName);
    final res = await _client
        .get(
          Uri.parse('https://api.github.com/repos/$fullName/releases/tags/$encodedTag'),
          headers: {
            'Authorization': 'Bearer ${token.trim()}',
            'Accept': 'application/vnd.github+json',
            'User-Agent': _userAgent,
          },
        )
        .timeout(const Duration(seconds: 20));
    if (res.statusCode != 200) {
      throw HttpException('Could not locate private release $tagName (HTTP ${res.statusCode}).');
    }
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    final assets = (data['assets'] as List?) ?? const [];
    for (final a in assets) {
      if (a is Map && a['name'] == assetName) {
        final url = (a['url'] ?? '').toString();
        if (url.isNotEmpty) return url;
      }
    }
    throw HttpException('Asset "$assetName" not found in release $tagName.');
  }

  /// Streams a release binary (PUBLIC or PRIVATE!) to [destPath] with progress, HTTP Range
  /// resume/retry, rolling speed calculation, and cancel support.
  /// Handles HTTP 301/302/303/307/308 redirects manually so `Authorization` is NEVER forwarded
  /// to GitHub's signed Azure/S3 blob CDN (which rejects auth headers with 400/401!).
  Future<File> downloadReleaseAsset({
    required String repoFullName,
    required String tagName,
    required ReleaseAsset asset,
    required bool isPrivate,
    required String destPath,
    String? token,
    DownloadCancelToken? cancelToken,
    void Function(int received, int total, double bytesPerSec)? onProgress,
  }) async {
    Uri initialUri;
    var useGitHubApiAuth = false;

    if (isPrivate) {
      if (token == null || token.trim().isEmpty) {
        throw StateError('Unlock Vault with a GitHub token to download private release files.');
      }
      final apiUrl = asset.apiUrl.isNotEmpty
          ? asset.apiUrl
          : await resolvePrivateAssetApiUrl(
              fullName: repoFullName,
              tagName: tagName,
              assetName: asset.name,
              token: token,
            );
      initialUri = Uri.parse(apiUrl);
      useGitHubApiAuth = true;
    } else {
      initialUri = Uri.parse(asset.downloadUrl);
    }

    final destFile = File(destPath);
    await destFile.parent.create(recursive: true);
    final tmpFile = File('$destPath.part');

    const maxRetries = 3;
    Object? lastError;

    for (var attempt = 0; attempt <= maxRetries; attempt++) {
      if (cancelToken?.isCancelled == true) {
        await _safeDelete(tmpFile);
        throw StateError('Download cancelled.');
      }
      if (attempt > 0) {
        await Future<void>.delayed(Duration(milliseconds: 1200 * attempt));
        if (cancelToken?.isCancelled == true) {
          await _safeDelete(tmpFile);
          throw StateError('Download cancelled.');
        }
      }

      final httpClient = HttpClient()
        ..connectionTimeout = const Duration(seconds: 25)
        ..idleTimeout = const Duration(seconds: 30)
        ..userAgent = _userAgent;
      cancelToken?.attach(httpClient);

      try {
        var currentUri = initialUri;
        var resumeFrom = await tmpFile.exists() ? await tmpFile.length() : 0;
        HttpClientResponse? response;

        for (var hop = 0; hop < 10; hop++) {
          if (cancelToken?.isCancelled == true) {
            throw StateError('Download cancelled.');
          }
          final req = await httpClient.getUrl(currentUri);
          req.followRedirects = false;
          req.headers.set(HttpHeaders.userAgentHeader, _userAgent);

          final isApiHost = currentUri.host == 'api.github.com';
          if (useGitHubApiAuth && isApiHost) {
            req.headers.set(HttpHeaders.authorizationHeader, 'Bearer ${token!.trim()}');
            req.headers.set(HttpHeaders.acceptHeader, 'application/octet-stream');
          } else {
            req.headers.set(HttpHeaders.acceptHeader, '*/*');
            if (resumeFrom > 0) {
              req.headers.set(HttpHeaders.rangeHeader, 'bytes=$resumeFrom-');
            }
          }

          final res = await req.close();
          if (res.statusCode == 301 ||
              res.statusCode == 302 ||
              res.statusCode == 303 ||
              res.statusCode == 307 ||
              res.statusCode == 308) {
            final loc = res.headers.value(HttpHeaders.locationHeader);
            await res.drain<void>();
            if (loc == null || loc.isEmpty) {
              throw const HttpException('Redirect missing Location header.');
            }
            currentUri = currentUri.resolve(loc);
            continue;
          }
          response = res;
          break;
        }

        if (response == null) {
          throw const HttpException('Too many redirects while downloading file.');
        }
        if (response.statusCode == 416 && resumeFrom > 0) {
          await response.drain<void>();
          await _safeDelete(tmpFile);
          throw const HttpException('Range mismatch; retrying from start.');
        }
        if (response.statusCode == 401 ||
            response.statusCode == 403 ||
            response.statusCode == 404) {
          await response.drain<void>();
          await _safeDelete(tmpFile);
          throw HttpException('Download failed (HTTP ${response.statusCode}).');
        }
        if (response.statusCode != 200 && response.statusCode != 206) {
          await response.drain<void>();
          throw HttpException('Download failed (HTTP ${response.statusCode}).');
        }

        final isResume = response.statusCode == 206 && resumeFrom > 0;
        if (!isResume) {
          resumeFrom = 0;
        }

        final contentLen = response.contentLength;
        final total = isResume && contentLen > 0
            ? resumeFrom + contentLen
            : (contentLen > 0 ? contentLen : asset.size);

        final sink = tmpFile.openWrite(mode: isResume ? FileMode.append : FileMode.write);
        var received = resumeFrom;
        final sw = Stopwatch()..start();
        var lastEmitMs = 0;
        var winStartMs = 0;
        var winBytes = 0;
        var smoothedBps = 0.0;

        try {
          await for (final chunk in response) {
            if (cancelToken?.isCancelled == true) {
              throw StateError('Download cancelled.');
            }
            sink.add(chunk);
            received += chunk.length;
            winBytes += chunk.length;

            final elapsed = sw.elapsedMilliseconds;
            final winElapsed = elapsed - winStartMs;
            if (winElapsed >= 450) {
              final instant = winBytes * 1000.0 / winElapsed;
              smoothedBps = smoothedBps <= 0 ? instant : (smoothedBps * 0.65 + instant * 0.35);
              winStartMs = elapsed;
              winBytes = 0;
            }
            if (elapsed - lastEmitMs >= 120) {
              lastEmitMs = elapsed;
              onProgress?.call(received, total, smoothedBps);
            }
          }
          await sink.flush();
          await sink.close();
        } catch (e) {
          await sink.close();
          if (cancelToken?.isCancelled == true) {
            await _safeDelete(tmpFile);
          }
          rethrow;
        }

        if (total > 0 && received < total) {
          throw HttpException('Connection closed early ($received / $total bytes).');
        }

        if (await destFile.exists()) {
          await destFile.delete();
        }
        await tmpFile.rename(destPath);
        onProgress?.call(received, total > 0 ? total : received, 0);
        return destFile;
      } catch (e) {
        lastError = e;
        if (cancelToken?.isCancelled == true) {
          await _safeDelete(tmpFile);
          rethrow;
        }
        // Do not retry auth/not-found errors
        final msg = e.toString();
        if (msg.contains('HTTP 401') || msg.contains('HTTP 403') || msg.contains('HTTP 404')) {
          await _safeDelete(tmpFile);
          rethrow;
        }
        if (attempt == maxRetries) {
          await _safeDelete(tmpFile);
          rethrow;
        }
      } finally {
        httpClient.close(force: false);
      }
    }

    await _safeDelete(tmpFile);
    throw lastError ?? const HttpException('Download failed.');
  }

  static Future<void> _safeDelete(File file) async {
    try {
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
  }

  static List<RepoApp> _sortApps(List<RepoApp> list) {
    final copy = [...list];
    copy.sort((a, b) {
      if (a.hasRelease != b.hasRelease) return a.hasRelease ? -1 : 1;
      final ta = a.sortTimestamp?.millisecondsSinceEpoch ?? 0;
      final tb = b.sortTimestamp?.millisecondsSinceEpoch ?? 0;
      return tb.compareTo(ta);
    });
    return copy;
  }
}
