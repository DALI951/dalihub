#!/usr/bin/env node
/**
 * Syncs public DALI951 GitHub repositories & releases into:
 *   - docs/catalog.json        (for the live GitHub Pages portfolio — zero rate-limit hits!)
 *   - assets/seed_catalog.json (bundled offline fallback for the Android & Windows app)
 *
 * Strictly writes PUBLIC repos only — private repos are NEVER written to any committed file.
 * Private repos are discovered exclusively on-device using the user's biometric-locked PAT.
 */

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(__dirname, '..');
const USERNAME = process.env.GITHUB_OWNER || 'DALI951';
const TOKEN = process.env.GITHUB_TOKEN || process.env.GH_TOKEN || '';

const HEADERS = {
  Accept: 'application/vnd.github+json',
  'User-Agent': 'DaliHub-Catalog-Sync/1.0',
  'X-GitHub-Api-Version': '2022-11-28',
};
if (TOKEN) {
  HEADERS.Authorization = `Bearer ${TOKEN}`;
}

// Optional display polish for repos with sparse GitHub descriptions (auto-detection covers all others!)
const CURATED = {
  dalihub: {
    displayName: 'DaliHub',
    tagline: 'Cinema-grade portfolio & biometric-locked GitHub release vault for Android and Windows.',
    category: 'Utilities',
    featured: true,
    accent: '#f43f5e',
    priority: 100,
  },
  lyricstage: {
    displayName: 'LyricStage',
    tagline: 'Mood-adaptive karaoke & lyric studio for Suno AI, YouTube & local audio with phonetic sing-along.',
    category: 'Music & Media',
    featured: true,
    accent: '#ff7ac6',
    priority: 99,
  },
  pinpulse: {
    displayName: 'PinPulse',
    tagline: 'Live friends & group location radar for Android with real-time presence and smart pings.',
    category: 'Social & Mobile',
    featured: true,
    accent: '#38bdf8',
    priority: 95,
  },
  mina: {
    displayName: 'Mina',
    tagline: 'Standalone BYOK Gemini voice & chat companion with live audio calls, 3D VRM avatar & local memory book.',
    category: 'AI & Voice',
    featured: true,
    accent: '#c084fc',
    priority: 94,
  },
  'futureself-open': {
    displayName: 'FutureSelf Open',
    tagline: '100% local-first BYOK lifetime habit & reflection coach with rolling 30-day chapters.',
    category: 'Focus & Habits',
    featured: true,
    accent: '#fbbf24',
    priority: 92,
  },
  'yt-karaoke-subtitles': {
    displayName: 'YT Karaoke Subtitles',
    tagline: 'BYOK Chrome/Edge extension rendering translated word-by-word karaoke subtitles with RTL Arabic support.',
    category: 'Music & Media',
    featured: true,
    accent: '#fb7185',
    priority: 90,
  },
  'insta-dm-guard': {
    displayName: 'InstaDM Guard',
    tagline: 'Turns official Instagram into a strict DM-only Android client — blocks Reels, Explore & Home feed.',
    category: 'Focus & Habits',
    featured: true,
    accent: '#a78bfa',
    priority: 88,
  },
  daymark: {
    displayName: 'DayMark',
    tagline: 'Offline-first native Android habit tracker with Jetpack Compose, Room, biometrics & Glance widgets.',
    category: 'Focus & Habits',
    featured: true,
    accent: '#34d399',
    priority: 86,
  },
  'aoe3-assistant': {
    displayName: 'AoE3 Assistant',
    tagline: 'Live telemetry, Russia coach HUD, web dashboard & Android companion APK for Age of Empires III.',
    category: 'Gaming & Mods',
    featured: true,
    accent: '#f59e0b',
    priority: 84,
  },
  budgetit: {
    displayName: 'BudgetIt',
    tagline: 'Clean personal finance & expense tracker designed for fast daily logging on Android.',
    category: 'Focus & Habits',
    featured: false,
    accent: '#10b981',
    priority: 80,
  },
  'still-launcher': {
    displayName: 'Still Launcher',
    tagline: 'Minimal, distraction-free Android home screen launcher built for intentional phone use.',
    category: 'Focus & Habits',
    featured: false,
    accent: '#94a3b8',
    priority: 79,
  },
  zerofeed: {
    displayName: 'ZEROFEED',
    tagline: 'In-app Instagram & YouTube feed guard with auto-updater and zero-distraction controls.',
    category: 'Focus & Habits',
    featured: false,
    accent: '#ef4444',
    priority: 78,
  },
  'quran-grandma': {
    displayName: 'Quran Grandma',
    tagline: 'Accessible, large-type, effortless Quran audio & reading app built with love for elders.',
    category: 'Social & Mobile',
    featured: false,
    accent: '#2dd4bf',
    priority: 77,
  },
  'antigravity-android': {
    displayName: 'Antigravity Android',
    tagline: 'Native Android client bringing agentic coding workflows straight to your pocket.',
    category: 'AI & Voice',
    featured: false,
    accent: '#60a5fa',
    priority: 76,
  },
  sitehub: {
    displayName: 'SiteHub',
    tagline: 'Auto-detected dashboard of every live deployed web project — PWA & Android APK.',
    category: 'Utilities',
    featured: false,
    accent: '#f43f5e',
    priority: 74,
  },
  looprunner: {
    displayName: 'LoopRunner',
    tagline: 'Personal automation & recurring loop runner built for reliable everyday tasks.',
    category: 'Utilities',
    featured: false,
    accent: '#22d3ee',
    priority: 72,
  },
  streakstake: {
    displayName: 'StreakStake',
    tagline: 'High-accountability streak & commitment tracker for locking in tough goals.',
    category: 'Focus & Habits',
    featured: false,
    accent: '#fb923c',
    priority: 71,
  },
  'pixel-dimmer': {
    displayName: 'Pixel Dimmer',
    tagline: 'Ultra-low brightness screen dimmer overlay for comfortable late-night use.',
    category: 'Utilities',
    featured: false,
    accent: '#818cf8',
    priority: 70,
  },
  snaptosell: {
    displayName: 'SnapToSell',
    tagline: 'Turn quick product photos into polished marketplace listings instantly.',
    category: 'AI & Voice',
    featured: false,
    accent: '#f472b6',
    priority: 69,
  },
  'opencode-voice': {
    displayName: 'OpenCode Voice',
    tagline: 'Hands-free voice input (Groq Whisper) & Piper TTS output for OpenCode on Windows.',
    category: 'AI & Voice',
    featured: false,
    accent: '#38bdf8',
    priority: 68,
  },
  'the-full-project': {
    displayName: 'MinAge Cinema Edition',
    tagline: 'Age of Empires-inspired miniature strategy experience — Cinema Edition.',
    category: 'Gaming & Mods',
    featured: false,
    accent: '#eab308',
    priority: 67,
  },
  'egydead-tv': {
    displayName: 'Egydead TV',
    tagline: 'Lean-back TV streaming client tuned for D-pad remote control navigation.',
    category: 'Music & Media',
    featured: false,
    accent: '#e11d48',
    priority: 66,
  },
  'egydead-brave-tv': {
    displayName: 'Egydead Brave TV',
    tagline: 'Ad-shielded TV browser launcher optimized for seamless streaming on big screens.',
    category: 'Music & Media',
    featured: false,
    accent: '#fb923c',
    priority: 65,
  },
  calisthenics_app: {
    displayName: 'Calisthenics',
    tagline: 'Bodyweight skill progressions, rep logging, and structured strength workouts.',
    category: 'Focus & Habits',
    featured: false,
    accent: '#4ade80',
    priority: 64,
  },
  NoShorts: {
    displayName: 'NoShorts',
    tagline: 'Lightweight short-form video blocker eliminating YouTube Shorts & scrolling traps.',
    category: 'Focus & Habits',
    featured: false,
    accent: '#f87171',
    priority: 63,
  },
  'file-drop': {
    displayName: 'File Drop',
    tagline: 'Fast local & cross-device file dropping without cloud upload friction.',
    category: 'Utilities',
    featured: false,
    accent: '#38bdf8',
    priority: 62,
  },
};

function prettifyName(repoName) {
  if (CURATED[repoName]?.displayName) return CURATED[repoName].displayName;
  return repoName
    .replace(/[-_]+/g, ' ')
    .replace(/([a-z])([A-Z])/g, '$1 $2')
    .replace(/\b\w/g, (c) => c.toUpperCase())
    .trim();
}

function classifyCategory(repo) {
  if (CURATED[repo.name]?.category) return CURATED[repo.name].category;
  const hay = `${repo.name} ${repo.description || ''} ${(repo.topics || []).join(' ')}`.toLowerCase();
  if (/(gemini|ai|voice|whisper|tts|llm|neural|agent|mina|luna|antigravity|opencode|snap)/.test(hay)) {
    return 'AI & Voice';
  }
  if (/(karaoke|lyric|music|audio|tv|stream|video|egydead|blkom|media|remotion|intro|suno)/.test(hay)) {
    return 'Music & Media';
  }
  if (/(habit|focus|guard|short|feed|launcher|budget|task|study|streak|calisthenics|still|coach|checklist|life)/.test(hay)) {
    return 'Focus & Habits';
  }
  if (/(game|aoe|chess|card|mod|unity|minecraft|stickman|age|arcade|tortilla|score|duel)/.test(hay)) {
    return 'Gaming & Mods';
  }
  if (/(pinpulse|quran|social|chat|friend|family)/.test(hay)) {
    return 'Social & Mobile';
  }
  return 'Utilities';
}

function accentFor(repo, category) {
  if (CURATED[repo.name]?.accent) return CURATED[repo.name].accent;
  const map = {
    'AI & Voice': '#a78bfa',
    'Music & Media': '#fb7185',
    'Focus & Habits': '#34d399',
    'Gaming & Mods': '#fbbf24',
    'Social & Mobile': '#38bdf8',
    Utilities: '#f43f5e',
  };
  return map[category] || '#f43f5e';
}

function detectAssetPlatform(assetName) {
  const n = assetName.toLowerCase();
  if (n.endsWith('.apk') || n.endsWith('.aab')) return 'android';
  if (n.endsWith('.ipa')) return 'ios';
  if (n.endsWith('.exe') || n.endsWith('.msi') || n.endsWith('.msix') || n.includes('win')) return 'windows';
  if (n.endsWith('.dmg') || n.endsWith('.pkg') || n.includes('mac') || n.includes('darwin')) return 'macos';
  if (n.endsWith('.appimage') || n.endsWith('.deb') || n.endsWith('.rpm') || n.includes('linux')) return 'linux';
  if (n.endsWith('.xpi') || n.endsWith('.crx') || n.includes('extension') || n.includes('chrome')) return 'extension';
  if (n.endsWith('.zip') || n.endsWith('.7z') || n.endsWith('.tar.gz')) return 'archive';
  return 'other';
}

function isDownloadableBinary(assetName) {
  const n = assetName.toLowerCase();
  if (n === 'version.json' || n.endsWith('.sha256') || n.endsWith('.sha256.txt') || n.endsWith('.sig') || n.endsWith('.blockmap')) {
    return false;
  }
  return true;
}

async function fetchJson(url) {
  const res = await fetch(url, { headers: HEADERS });
  if (res.status === 404) return null;
  if (!res.ok) {
    const text = await res.text();
    throw new Error(`GitHub API ${res.status} for ${url}: ${text.slice(0, 200)}`);
  }
  return res.json();
}

async function fetchAllPublicRepos() {
  const all = [];
  for (let page = 1; page <= 10; page++) {
    const batch = await fetchJson(
      `https://api.github.com/users/${encodeURIComponent(USERNAME)}/repos?type=owner&sort=pushed&per_page=100&page=${page}`
    );
    if (!Array.isArray(batch) || batch.length === 0) break;
    all.push(...batch.filter((r) => !r.private)); // strictly public only!
    if (batch.length < 100) break;
  }
  return all;
}

async function mapConcurrent(items, limit, fn) {
  const out = new Array(items.length);
  let cursor = 0;
  async function worker() {
    while (cursor < items.length) {
      const idx = cursor++;
      out[idx] = await fn(items[idx], idx);
    }
  }
  await Promise.all(Array.from({ length: Math.min(limit, items.length) }, worker));
  return out;
}

async function main() {
  console.log(`Syncing public GitHub catalog for @${USERNAME}...`);
  const profile = await fetchJson(`https://api.github.com/users/${encodeURIComponent(USERNAME)}`);
  const repos = await fetchAllPublicRepos();
  console.log(`Found ${repos.length} public repositories.`);

  const nonForks = repos.filter((r) => !r.fork);
  const enriched = await mapConcurrent(nonForks, 8, async (repo) => {
    let releases = [];
    try {
      const relList = await fetchJson(
        `https://api.github.com/repos/${encodeURIComponent(USERNAME)}/${encodeURIComponent(repo.name)}/releases?per_page=5`
      );
      if (Array.isArray(relList)) {
        releases = relList
          .filter((rel) => !rel.draft)
          .map((rel) => ({
            id: rel.id,
            tagName: rel.tag_name,
            name: rel.name || rel.tag_name,
            body: (rel.body || '').slice(0, 4000),
            prerelease: Boolean(rel.prerelease),
            publishedAt: rel.published_at || rel.created_at,
            htmlUrl: rel.html_url,
            assets: (rel.assets || []).map((a) => ({
              id: a.id,
              name: a.name,
              size: a.size,
              downloadCount: a.download_count || 0,
              contentType: a.content_type || 'application/octet-stream',
              downloadUrl: a.browser_download_url,
              apiUrl: a.url,
              platform: detectAssetPlatform(a.name),
              isPrimaryCandidate: isDownloadableBinary(a.name),
            })),
          }));
      }
    } catch (err) {
      console.warn(`Warning: releases failed for ${repo.name}: ${err.message}`);
    }

    const latestRelease = releases[0] || null;
    const platforms = Array.from(
      new Set(
        (latestRelease?.assets || [])
          .filter((a) => a.isPrimaryCandidate)
          .map((a) => a.platform)
          .filter((p) => p !== 'other')
      )
    );
    const totalDownloads = releases.reduce(
      (sum, rel) => sum + rel.assets.reduce((s, a) => s + (a.downloadCount || 0), 0),
      0
    );
    const category = classifyCategory(repo);
    const curated = CURATED[repo.name] || {};

    return {
      id: repo.id,
      name: repo.name,
      fullName: repo.full_name,
      displayName: prettifyName(repo.name),
      description: curated.tagline || repo.description || `Open-source ${repo.language || 'software'} release by ${USERNAME}.`,
      rawDescription: repo.description || '',
      isPrivate: false,
      isArchived: Boolean(repo.archived),
      language: repo.language || 'Multi',
      stars: repo.stargazers_count || 0,
      forks: repo.forks_count || 0,
      topics: repo.topics || [],
      htmlUrl: repo.html_url,
      homepage: repo.homepage || (repo.has_pages ? `https://${USERNAME.toLowerCase()}.github.io/${repo.name}/` : ''),
      hasPages: Boolean(repo.has_pages),
      pushedAt: repo.pushed_at,
      updatedAt: repo.updated_at,
      createdAt: repo.created_at,
      category,
      accent: accentFor(repo, category),
      featured: Boolean(curated.featured && latestRelease),
      priority: curated.priority || 0,
      platforms,
      totalDownloads,
      hasRelease: Boolean(latestRelease),
      latestRelease,
      releases,
    };
  });

  // Sort: released apps by recency/priority first, then unreleased
  enriched.sort((a, b) => {
    if (a.hasRelease !== b.hasRelease) return a.hasRelease ? -1 : 1;
    const timeA = Date.parse(a.latestRelease?.publishedAt || a.pushedAt || 0);
    const timeB = Date.parse(b.latestRelease?.publishedAt || b.pushedAt || 0);
    return timeB - timeA;
  });

  const releasedCount = enriched.filter((r) => r.hasRelease).length;
  const totalAssets = enriched.reduce(
    (s, r) => s + (r.latestRelease?.assets?.filter((a) => a.isPrimaryCandidate).length || 0),
    0
  );
  const totalDownloads = enriched.reduce((s, r) => s + r.totalDownloads, 0);

  const catalog = {
    schemaVersion: 1,
    generatedAt: new Date().toISOString(),
    owner: {
      login: profile?.login || USERNAME,
      name: (profile?.name || 'Mohamed Ali Othman').trim(),
      bio:
        profile?.bio ||
        'Builder of local-first, privacy-respecting, BYOK AI apps, mobile tools, karaoke engines & focused software.',
      avatarUrl: profile?.avatar_url || `https://github.com/${USERNAME}.png`,
      htmlUrl: profile?.html_url || `https://github.com/${USERNAME}`,
      publicRepos: enriched.length,
    },
    stats: {
      publicRepos: enriched.length,
      releasedApps: releasedCount,
      latestBinaryAssets: totalAssets,
      totalDownloads,
      androidApps: enriched.filter((r) => r.platforms.includes('android')).length,
      windowsApps: enriched.filter((r) => r.platforms.includes('windows')).length,
    },
    apps: enriched,
  };

  const json = JSON.stringify(catalog, null, 2);
  const targets = [
    path.join(ROOT, 'docs', 'catalog.json'),
    path.join(ROOT, 'assets', 'seed_catalog.json'),
  ];
  for (const t of targets) {
    fs.mkdirSync(path.dirname(t), { recursive: true });
    fs.writeFileSync(t, json, 'utf8');
    console.log(`Wrote ${path.relative(ROOT, t)} (${(Buffer.byteLength(json) / 1024).toFixed(1)} KB)`);
  }
  console.log(`Summary: ${releasedCount} released public apps out of ${enriched.length} repos.`);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
