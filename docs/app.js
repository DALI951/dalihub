/**
 * DaliHub — Cinema Web Portfolio & Optional Biometric/PIN Private Release Vault
 * Loads instantaneously from auto-synced ./catalog.json, refreshes live via GitHub API,
 * and supports local encrypted GitHub PAT vault unlock (GraphQL single-shot sync of public + private repos).
 */

const OWNER = 'DALI951';
const STORAGE_CACHE = 'dalihub_catalog_cache_v1';
const STORAGE_SEEN = 'dalihub_seen_snapshot_v1';
const STORAGE_RADAR = 'dalihub_radar_v1';
const STORAGE_VAULT = 'dalihub_vault_blob_v1';

const state = {
  apps: [],
  featured: [],
  spotIdx: 0,
  spotTimer: null,
  spotPaused: false,
  category: 'All',
  visibility: 'all',
  platform: 'all',
  sort: 'recent',
  search: '',
  showUnreleased: false,
  vaultUnlocked: false,
  vaultToken: '',
  vaultUser: '',
  radar: [],
  newBadges: new Map(), // repoName -> 'NEW APP' | 'NEW RELEASE'
  paletteIdx: 0,
  detailApp: null,
  detailRelIdx: 0,
  generatedAt: null,
};

const $ = (id) => document.getElementById(id);

// ---------- Cinema Atmospheric Canvas ----------
function initCinemaCanvas() {
  const canvas = $('cinema-canvas');
  if (!canvas || window.matchMedia('(prefers-reduced-motion: reduce)').matches) return;
  const ctx = canvas.getContext('2d');
  let w = 0, h = 0;
  let mx = 0.5, my = 0.2;
  const orbs = [
    { x: 0.2, y: 0.18, r: 420, color: 'rgba(244, 63, 94, 0.14)', vx: 0.00018, vy: 0.00011 },
    { x: 0.82, y: 0.22, r: 460, color: 'rgba(56, 189, 248, 0.11)', vx: -0.00014, vy: 0.00016 },
    { x: 0.55, y: 0.78, r: 480, color: 'rgba(167, 139, 250, 0.09)', vx: 0.00012, vy: -0.00013 },
    { x: 0.72, y: 0.52, r: 340, color: 'rgba(251, 191, 36, 0.06)', vx: -0.00011, vy: -0.00009 },
  ];
  const dust = Array.from({ length: 42 }, () => ({
    x: Math.random(),
    y: Math.random(),
    r: 0.7 + Math.random() * 1.4,
    vy: 0.00008 + Math.random() * 0.00018,
    alpha: 0.12 + Math.random() * 0.35,
  }));

  const resize = () => {
    const dpr = Math.min(window.devicePixelRatio || 1, 1.5);
    w = window.innerWidth;
    h = window.innerHeight;
    canvas.width = w * dpr;
    canvas.height = h * dpr;
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
  };
  resize();
  window.addEventListener('resize', resize, { passive: true });
  window.addEventListener('pointermove', (e) => {
    mx = e.clientX / Math.max(1, w);
    my = e.clientY / Math.max(1, h);
  }, { passive: true });

  let last = performance.now();
  function frame(now) {
    const dt = Math.min(40, now - last);
    last = now;
    ctx.clearRect(0, 0, w, h);

    for (const o of orbs) {
      o.x += o.vx * dt * 0.35;
      o.y += o.vy * dt * 0.35;
      if (o.x < 0.05 || o.x > 0.95) o.vx *= -1;
      if (o.y < 0.05 || o.y > 0.95) o.vy *= -1;
      const cx = (o.x + (mx - 0.5) * 0.04) * w;
      const cy = (o.y + (my - 0.5) * 0.04) * h;
      const g = ctx.createRadialGradient(cx, cy, 0, cx, cy, o.r);
      g.addColorStop(0, o.color);
      g.addColorStop(1, 'rgba(5,5,8,0)');
      ctx.fillStyle = g;
      ctx.beginPath();
      ctx.arc(cx, cy, o.r, 0, Math.PI * 2);
      ctx.fill();
    }

    ctx.fillStyle = '#fff';
    for (const d of dust) {
      d.y -= d.vy * dt * 0.5;
      if (d.y < -0.02) { d.y = 1.02; d.x = Math.random(); }
      ctx.globalAlpha = d.alpha;
      ctx.beginPath();
      ctx.arc(d.x * w, d.y * h, d.r, 0, Math.PI * 2);
      ctx.fill();
    }
    ctx.globalAlpha = 1;
    requestAnimationFrame(frame);
  }
  requestAnimationFrame(frame);
}

// ---------- Helpers ----------
function toast(msg, ms = 3200) {
  const el = $('toast');
  el.textContent = msg;
  el.classList.remove('hidden');
  clearTimeout(toast._t);
  toast._t = setTimeout(() => el.classList.add('hidden'), ms);
}

function fmtBytes(bytes) {
  if (!bytes || bytes <= 0) return '0 B';
  const units = ['B', 'KB', 'MB', 'GB'];
  let i = 0, v = bytes;
  while (v >= 1024 && i < units.length - 1) { v /= 1024; i++; }
  return `${v.toFixed(v >= 10 || i === 0 ? 0 : 1)} ${units[i]}`;
}

function relTime(iso) {
  if (!iso) return '';
  const diff = (Date.now() - Date.parse(iso)) / 1000;
  if (Number.isNaN(diff)) return '';
  if (diff < 60) return 'just now';
  if (diff < 3600) return `${Math.floor(diff / 60)}m ago`;
  if (diff < 86400) return `${Math.floor(diff / 3600)}h ago`;
  if (diff < 86400 * 30) return `${Math.floor(diff / 86400)}d ago`;
  const d = new Date(iso);
  return d.toLocaleDateString('en-US', { month: 'short', day: 'numeric', year: 'numeric' });
}

function escHtml(s) {
  return String(s || '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

function renderMarkdownLite(md) {
  const raw = String(md || '').trim();
  if (!raw) return '<p>No release notes written for this tag.</p>';
  const fmtInline = (line) =>
    escHtml(line)
      .replace(/`([^`]+)`/g, '<code>$1</code>')
      .replace(/\*\*([^*]+)\*\*/g, '<strong>$1</strong>')
      .replace(/\[([^\]]+)\]\((https?:\/\/[^\s)]+)\)/g, '<a href="$2" target="_blank" rel="noreferrer">$1</a>')
      .replace(/(^|[\s(])(https?:\/\/[^\s<)]+)/g, '$1<a href="$2" target="_blank" rel="noreferrer">$2</a>');

  const lines = raw.replace(/\r\n?/g, '\n').split('\n');
  const out = [];
  let inList = false;
  for (const line of lines) {
    const t = line.trim();
    if (!t) {
      if (inList) { out.push('</ul>'); inList = false; }
      continue;
    }
    if (/^#{1,4}\s+/.test(t)) {
      if (inList) { out.push('</ul>'); inList = false; }
      out.push(`<h4>${fmtInline(t.replace(/^#{1,4}\s+/, ''))}</h4>`);
    } else if (/^[-*•]\s+/.test(t)) {
      if (!inList) { out.push('<ul>'); inList = true; }
      out.push(`<li>${fmtInline(t.replace(/^[-*•]\s+/, ''))}</li>`);
    } else {
      if (inList) { out.push('</ul>'); inList = false; }
      out.push(`<p>${fmtInline(t)}</p>`);
    }
  }
  if (inList) out.push('</ul>');
  return out.join('');
}

function detectPlatform(name) {
  const n = String(name || '').toLowerCase();
  if (n.endsWith('.apk') || n.endsWith('.aab')) return 'android';
  if (n.endsWith('.ipa')) return 'ios';
  if (n.endsWith('.exe') || n.endsWith('.msi') || n.includes('win')) return 'windows';
  if (n.endsWith('.dmg') || n.includes('mac')) return 'macos';
  if (n.endsWith('.appimage') || n.endsWith('.deb') || n.includes('linux')) return 'linux';
  if (n.endsWith('.zip') || n.endsWith('.crx') || n.endsWith('.xpi')) return 'extension';
  return 'other';
}

function isBinaryAsset(name) {
  const n = String(name || '').toLowerCase();
  return !(n === 'version.json' || n.endsWith('.sha256') || n.endsWith('.sha256.txt') || n.endsWith('.sig') || n.endsWith('.blockmap'));
}

function pickPrimaryAsset(rel) {
  const assets = (rel?.assets || []).filter((a) => isBinaryAsset(a.name));
  if (!assets.length) return null;
  const isAndroid = /android/i.test(navigator.userAgent);
  const isWin = /windows/i.test(navigator.userAgent);
  const score = (a) => {
    const n = a.name.toLowerCase();
    let s = 0;
    if (isAndroid && n.endsWith('.apk')) s += 50;
    if (isWin && (n.endsWith('.exe') || n.endsWith('.msi') || n.includes('windows'))) s += 50;
    if (n.includes('latest')) s += 12;
    if (n.includes('setup')) s += 8;
    if (n.endsWith('.apk')) s += 20;
    if (n.endsWith('.exe')) s += 18;
    if (n.endsWith('.zip')) s += 10;
    return s;
  };
  return [...assets].sort((a, b) => score(b) - score(a))[0];
}

function initials(name) {
  return String(name || 'D')
    .split(/[\s-_]+/)
    .filter(Boolean)
    .slice(0, 2)
    .map((p) => p[0].toUpperCase())
    .join('') || 'D';
}

function platformPill(p) {
  if (p === 'android') return '<span class="pill pill-android">APK</span>';
  if (p === 'windows') return '<span class="pill pill-win">WIN</span>';
  if (p === 'extension' || p === 'archive') return '<span class="pill pill-ext">ZIP</span>';
  if (p === 'ios') return '<span class="pill">iOS</span>';
  if (p === 'macos') return '<span class="pill">MAC</span>';
  if (p === 'linux') return '<span class="pill">LNX</span>';
  return '';
}

function classifyRepo(name, desc, topics = []) {
  const hay = `${name} ${desc || ''} ${topics.join(' ')}`.toLowerCase();
  if (/(gemini|ai|voice|whisper|tts|llm|neural|agent|mina|luna|antigravity|opencode|snap)/.test(hay)) return 'AI & Voice';
  if (/(karaoke|lyric|music|audio|tv|stream|video|egydead|blkom|media|remotion|intro|suno)/.test(hay)) return 'Music & Media';
  if (/(habit|focus|guard|short|feed|launcher|budget|task|study|streak|calisthenics|still|coach|checklist|life|future)/.test(hay)) return 'Focus & Habits';
  if (/(game|aoe|chess|card|mod|unity|minecraft|stickman|age|arcade|tortilla|score|duel)/.test(hay)) return 'Gaming & Mods';
  if (/(pinpulse|quran|social|chat|friend|family)/.test(hay)) return 'Social & Mobile';
  return 'Utilities';
}

const ACCENT_BY_CAT = {
  'AI & Voice': '#a78bfa',
  'Music & Media': '#fb7185',
  'Focus & Habits': '#34d399',
  'Gaming & Mods': '#fbbf24',
  'Social & Mobile': '#38bdf8',
  Utilities: '#f43f5e',
};

// ---------- Web Crypto Vault Encryption (PBKDF2 + AES-GCM) ----------
async function deriveKey(pin, saltBytes) {
  const enc = new TextEncoder();
  const base = await crypto.subtle.importKey('raw', enc.encode(pin), 'PBKDF2', false, ['deriveKey']);
  return crypto.subtle.deriveKey(
    { name: 'PBKDF2', salt: saltBytes, iterations: 120000, hash: 'SHA-256' },
    base,
    { name: 'AES-GCM', length: 256 },
    false,
    ['encrypt', 'decrypt']
  );
}

function toB64(bytes) {
  return btoa(String.fromCharCode(...new Uint8Array(bytes)));
}
function fromB64(str) {
  return Uint8Array.from(atob(str), (c) => c.charCodeAt(0));
}

async function encryptVaultToken(token, pin) {
  const salt = crypto.getRandomValues(new Uint8Array(16));
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const key = await deriveKey(pin, salt);
  const cipher = await crypto.subtle.encrypt({ name: 'AES-GCM', iv }, key, new TextEncoder().encode(token));
  return { salt: toB64(salt), iv: toB64(iv), cipher: toB64(cipher) };
}

async function decryptVaultToken(blob, pin) {
  const key = await deriveKey(pin, fromB64(blob.salt));
  const plain = await crypto.subtle.decrypt({ name: 'AES-GCM', iv: fromB64(blob.iv) }, key, fromB64(blob.cipher));
  return new TextDecoder().decode(plain);
}

async function canUseWebAuthn() {
  try {
    return Boolean(
      window.isSecureContext &&
      window.PublicKeyCredential &&
      await PublicKeyCredential.isUserVerifyingPlatformAuthenticatorAvailable()
    );
  } catch {
    return false;
  }
}

async function registerWebAuthnPasskey() {
  const challenge = crypto.getRandomValues(new Uint8Array(32));
  const userId = crypto.getRandomValues(new Uint8Array(16));
  const cred = await navigator.credentials.create({
    publicKey: {
      challenge,
      rp: { name: 'DaliHub Vault' },
      user: { id: userId, name: OWNER, displayName: 'DaliHub Owner' },
      pubKeyCredParams: [{ type: 'public-key', alg: -7 }, { type: 'public-key', alg: -257 }],
      authenticatorSelection: { authenticatorAttachment: 'platform', userVerification: 'required' },
      timeout: 60000,
    },
  });
  return toB64(cred.rawId);
}

async function verifyWebAuthnPasskey(credIdB64) {
  const challenge = crypto.getRandomValues(new Uint8Array(32));
  await navigator.credentials.get({
    publicKey: {
      challenge,
      allowCredentials: [{ type: 'public-key', id: fromB64(credIdB64) }],
      userVerification: 'required',
      timeout: 60000,
    },
  });
  return true;
}

// ---------- Data Loading & GraphQL Single-Shot Sync ----------
async function fetchSeedCatalog() {
  const res = await fetch(`./catalog.json?t=${Math.floor(Date.now() / 60000)}`);
  if (!res.ok) throw new Error('Seed catalog unavailable');
  return res.json();
}

async function syncViaGraphQL(token) {
  const query = `
    query($cursor: String) {
      viewer {
        login
        repositories(first: 100, after: $cursor, ownerAffiliations: OWNER, orderBy: {field: PUSHED_AT, direction: DESC}) {
          pageInfo { hasNextPage endCursor }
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
            updatedAt
            createdAt
            stargazerCount
            forkCount
            primaryLanguage { name }
            repositoryTopics(first: 8) { nodes { topic { name } } }
            releases(first: 5, orderBy: {field: CREATED_AT, direction: DESC}) {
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
  `;
  const nodes = [];
  let cursor = null;
  let login = OWNER;
  for (let i = 0; i < 4; i++) {
    const res = await fetch('https://api.github.com/graphql', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${token}`,
      },
      body: JSON.stringify({ query, variables: { cursor } }),
    });
    if (!res.ok) throw new Error(`GitHub GraphQL error (${res.status})`);
    const json = await res.json();
    if (json.errors?.length) throw new Error(json.errors[0].message);
    login = json.data.viewer.login;
    const conn = json.data.viewer.repositories;
    nodes.push(...conn.nodes);
    if (!conn.pageInfo.hasNextPage) break;
    cursor = conn.pageInfo.endCursor;
  }

  const existingByName = new Map(state.apps.map((a) => [a.name, a]));
  const apps = nodes
    .filter((r) => !r.isFork)
    .map((r) => {
      const seed = existingByName.get(r.name);
      const topics = (r.repositoryTopics?.nodes || []).map((t) => t.topic.name);
      const releases = (r.releases?.nodes || [])
        .filter((rel) => !rel.isDraft)
        .map((rel) => ({
          id: rel.databaseId,
          tagName: rel.tagName,
          name: rel.name || rel.tagName,
          body: (rel.description || '').slice(0, 4000),
          prerelease: Boolean(rel.isPrerelease),
          publishedAt: rel.publishedAt || rel.createdAt,
          htmlUrl: rel.url,
          assets: (rel.releaseAssets?.nodes || []).map((a) => ({
            name: a.name,
            size: a.size,
            downloadCount: a.downloadCount || 0,
            contentType: a.contentType || 'application/octet-stream',
            downloadUrl: a.downloadUrl,
            platform: detectPlatform(a.name),
            isPrimaryCandidate: isBinaryAsset(a.name),
          })),
        }));
      const latestRelease = releases[0] || null;
      const category = seed?.category || classifyRepo(r.name, r.description, topics);
      const platforms = Array.from(
        new Set(
          (latestRelease?.assets || [])
            .filter((a) => a.isPrimaryCandidate)
            .map((a) => a.platform)
            .filter((p) => p !== 'other')
        )
      );
      return {
        id: r.databaseId,
        name: r.name,
        fullName: r.nameWithOwner,
        displayName:
          seed?.displayName ||
          r.name.replace(/[-_]+/g, ' ').replace(/([a-z])([A-Z])/g, '$1 $2').replace(/\b\w/g, (c) => c.toUpperCase()),
        description: seed?.description || r.description || `${r.isPrivate ? 'Private' : 'Open-source'} ${r.primaryLanguage?.name || 'software'} repository.`,
        isPrivate: Boolean(r.isPrivate),
        isArchived: Boolean(r.isArchived),
        language: r.primaryLanguage?.name || 'Multi',
        stars: r.stargazerCount || 0,
        forks: r.forkCount || 0,
        topics,
        htmlUrl: r.url,
        homepage: r.homepageUrl || seed?.homepage || '',
        pushedAt: r.pushedAt,
        category,
        accent: seed?.accent || ACCENT_BY_CAT[category] || '#f43f5e',
        featured: Boolean(seed?.featured && latestRelease && !r.isPrivate),
        priority: seed?.priority || 0,
        platforms,
        totalDownloads: releases.reduce((s, rel) => s + rel.assets.reduce((x, a) => x + a.downloadCount, 0), 0),
        hasRelease: Boolean(latestRelease),
        latestRelease,
        releases,
      };
    });

  apps.sort((a, b) => {
    if (a.hasRelease !== b.hasRelease) return a.hasRelease ? -1 : 1;
    return Date.parse(b.latestRelease?.publishedAt || b.pushedAt || 0) - Date.parse(a.latestRelease?.publishedAt || a.pushedAt || 0);
  });

  return { login, apps };
}

function detectDiffs(apps) {
  let prev = null;
  try { prev = JSON.parse(localStorage.getItem(STORAGE_SEEN) || 'null'); } catch {}
  let radar = [];
  try { radar = JSON.parse(localStorage.getItem(STORAGE_RADAR) || '[]'); } catch {}

  const nextSnap = {};
  for (const app of apps) {
    nextSnap[app.name] = app.latestRelease?.tagName || '';
  }

  if (prev && Object.keys(prev).length > 0) {
    const nowIso = new Date().toISOString();
    for (const app of apps) {
      if (!(app.name in prev)) {
        state.newBadges.set(app.name, 'NEW APP');
        radar.unshift({
          repo: app.name,
          displayName: app.displayName,
          kind: 'NEW APP',
          detail: app.latestRelease ? `Launched ${app.latestRelease.tagName}` : 'New repository detected',
          isPrivate: app.isPrivate,
          at: app.latestRelease?.publishedAt || app.pushedAt || nowIso,
          unseen: true,
        });
      } else if (app.latestRelease && prev[app.name] && prev[app.name] !== app.latestRelease.tagName) {
        state.newBadges.set(app.name, 'NEW RELEASE');
        radar.unshift({
          repo: app.name,
          displayName: app.displayName,
          kind: 'NEW RELEASE',
          detail: `${prev[app.name]} → ${app.latestRelease.tagName}`,
          isPrivate: app.isPrivate,
          at: app.latestRelease.publishedAt || nowIso,
          unseen: true,
        });
      }
    }
  } else if (radar.length === 0) {
    // Seed radar with 12 most recent releases
    radar = apps
      .filter((a) => a.hasRelease)
      .slice(0, 12)
      .map((a) => ({
        repo: a.name,
        displayName: a.displayName,
        kind: 'RELEASE',
        detail: `${a.latestRelease.tagName} · ${a.latestRelease.assets.filter((x) => x.isPrimaryCandidate).length} files`,
        isPrivate: a.isPrivate,
        at: a.latestRelease.publishedAt,
        unseen: false,
      }));
  }

  radar = radar.slice(0, 40);
  state.radar = radar;
  try {
    localStorage.setItem(STORAGE_SEEN, JSON.stringify(nextSnap));
    localStorage.setItem(STORAGE_RADAR, JSON.stringify(radar));
  } catch {}
  renderRadarBadge();
}

// ---------- Direct Asset Download (Public & Private!) ----------
async function downloadAsset(app, release, asset) {
  if (!app.isPrivate) {
    window.open(asset.downloadUrl, '_blank', 'noopener');
    return;
  }
  if (!state.vaultUnlocked || !state.vaultToken) {
    toast('Unlock your Vault to download private release files.');
    openVaultModal();
    return;
  }
  try {
    toast(`Fetching private asset ${asset.name}…`, 5000);
    // Look up numeric REST asset ID for the release tag
    const relRes = await fetch(
      `https://api.github.com/repos/${encodeURIComponent(OWNER)}/${encodeURIComponent(app.name)}/releases/tags/${encodeURIComponent(release.tagName)}`,
      { headers: { Authorization: `Bearer ${state.vaultToken}`, Accept: 'application/vnd.github+json' } }
    );
    if (!relRes.ok) throw new Error(`HTTP ${relRes.status}`);
    const relJson = await relRes.json();
    const match = (relJson.assets || []).find((a) => a.name === asset.name);
    if (!match) throw new Error('Asset not found in release.');

    const binRes = await fetch(match.url, {
      headers: { Authorization: `Bearer ${state.vaultToken}`, Accept: 'application/octet-stream' },
    });
    if (!binRes.ok) {
      // Browser CORS on private S3 redirect fallback -> open GitHub release page directly
      window.open(release.htmlUrl, '_blank', 'noopener');
      toast('Opened GitHub release (use DaliHub native Android/PC app for direct private streaming).', 4500);
      return;
    }
    const blob = await binRes.blob();
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = asset.name;
    document.body.appendChild(a);
    a.click();
    a.remove();
    setTimeout(() => URL.revokeObjectURL(url), 10000);
    toast(`Downloaded ${asset.name}`);
  } catch {
    window.open(release.htmlUrl, '_blank', 'noopener');
    toast('Browser CORS blocked private blob redirect — use DaliHub Android/PC app for 1-tap private download.', 4500);
  }
}

// ---------- Rendering ----------
function renderStats() {
  const released = state.apps.filter((a) => a.hasRelease);
  const privCount = state.apps.filter((a) => a.isPrivate && a.hasRelease).length;
  const androidCount = released.filter((a) => a.platforms.includes('android')).length;
  const assets = released.reduce((s, a) => s + (a.latestRelease?.assets?.filter((x) => x.isPrimaryCandidate).length || 0), 0);

  const vals = {
    releasedApps: released.length,
    publicRepos: state.apps.length,
    androidApps: androidCount,
    latestBinaryAssets: assets,
  };
  for (const [k, v] of Object.entries(vals)) {
    const el = document.querySelector(`[data-stat="${k}"]`);
    if (el) el.textContent = String(v);
  }
  $('stat-repos-lbl').textContent = state.vaultUnlocked ? `Repos (${privCount} priv rel)` : 'Public Repos';

  // Update DaliHub self-download links if DaliHub release exists in catalog
  const selfApp = state.apps.find((a) => a.name.toLowerCase() === 'dalihub' && a.hasRelease);
  if (selfApp?.latestRelease) {
    const apk = selfApp.latestRelease.assets.find((a) => a.name.toLowerCase().endsWith('.apk'));
    const win = selfApp.latestRelease.assets.find((a) => a.name.toLowerCase().includes('win') && a.name.toLowerCase().endsWith('.zip'));
    if (apk) {
      $('dl-android-btn').href = apk.downloadUrl;
      $('android-release-meta').textContent = `${selfApp.latestRelease.tagName} · ${fmtBytes(apk.size)} · Signed APK`;
    }
    if (win) {
      $('dl-win-btn').href = win.downloadUrl;
      $('win-release-meta').textContent = `${selfApp.latestRelease.tagName} · ${fmtBytes(win.size)} · Windows x64`;
    }
  }

  if (state.generatedAt) {
    $('footer-meta').textContent = `Indexed ${relTime(state.generatedAt)} · Auto-refreshed via GitHub Actions · Zero tracking`;
  }
}

function renderSpotlight() {
  const list = state.featured;
  if (!list.length) return;
  const app = list[state.spotIdx % list.length];
  const card = $('spotlight-card');
  card.style.setProperty('--spot-accent', `${app.accent}52`);
  $('spotlight-tag').textContent = app.latestRelease?.tagName || 'LATEST';
  $('spotlight-cat').textContent = `${app.category} · ${app.language}`;
  $('spotlight-name').textContent = app.displayName;
  $('spotlight-desc').textContent = app.description;
  $('spotlight-platforms').innerHTML =
    app.platforms.map(platformPill).join('') +
    (app.latestRelease ? `<span class="pill">${relTime(app.latestRelease.publishedAt)}</span>` : '');

  const primary = pickPrimaryAsset(app.latestRelease);
  const actions = $('spotlight-actions');
  actions.innerHTML = '';
  if (primary) {
    const btn = document.createElement('button');
    btn.className = 'btn-primary';
    btn.style.padding = '10px 18px';
    btn.style.fontSize = '13px';
    btn.textContent = `Download ${primary.name}`;
    btn.onclick = () => downloadAsset(app, app.latestRelease, primary);
    actions.appendChild(btn);
  }
  const infoBtn = document.createElement('button');
  infoBtn.className = 'btn-glass';
  infoBtn.style.padding = '10px 16px';
  infoBtn.style.fontSize = '13px';
  infoBtn.textContent = 'Inspect Release';
  infoBtn.onclick = () => openDetailModal(app);
  actions.appendChild(infoBtn);

  const dots = $('spot-dots');
  dots.innerHTML = '';
  list.forEach((_, i) => {
    const d = document.createElement('button');
    d.className = `spot-dot ${i === state.spotIdx ? 'active' : ''}`;
    d.setAttribute('aria-label', `Featured ${i + 1}`);
    d.onclick = () => { state.spotIdx = i; renderSpotlight(); restartSpotlightProgress(); };
    dots.appendChild(d);
  });
}

function restartSpotlightProgress() {
  const bar = $('spotlight-progress-bar');
  if (!bar) return;
  bar.style.transition = 'none';
  bar.style.width = '0%';
  requestAnimationFrame(() => {
    requestAnimationFrame(() => {
      bar.style.transition = 'width 6.5s linear';
      bar.style.width = '100%';
    });
  });
  clearInterval(state.spotTimer);
  state.spotTimer = setInterval(() => {
    if (!state.spotPaused && state.featured.length > 1) {
      state.spotIdx = (state.spotIdx + 1) % state.featured.length;
      renderSpotlight();
      restartSpotlightProgress();
    }
  }, 6500);
}

function renderCategories() {
  const cats = ['All', 'AI & Voice', 'Music & Media', 'Focus & Habits', 'Gaming & Mods', 'Social & Mobile', 'Utilities'];
  const el = $('category-chips');
  el.innerHTML = cats
    .map((c) => `<button type="button" class="chip ${state.category === c ? 'active' : ''}" data-cat="${escHtml(c)}">${escHtml(c)}</button>`)
    .join('');
  el.querySelectorAll('.chip').forEach((btn) => {
    btn.onclick = () => {
      state.category = btn.dataset.cat;
      renderCategories();
      renderGrid();
    };
  });
}

function filteredApps() {
  const q = state.search.trim().toLowerCase();
  const list = state.apps.filter((app) => {
    if (!state.showUnreleased && !app.hasRelease) return false;
    if (state.category !== 'All' && app.category !== state.category) return false;
    if (state.visibility === 'public' && app.isPrivate) return false;
    if (state.visibility === 'private' && !app.isPrivate) return false;
    if (state.platform !== 'all') {
      if (state.platform === 'extension') {
        if (!app.platforms.includes('extension') && !app.platforms.includes('archive')) return false;
      } else if (!app.platforms.includes(state.platform)) {
        return false;
      }
    }
    if (!q) return true;
    const assetNames = (app.latestRelease?.assets || []).map((a) => a.name).join(' ').toLowerCase();
    return (
      app.displayName.toLowerCase().includes(q) ||
      app.name.toLowerCase().includes(q) ||
      app.description.toLowerCase().includes(q) ||
      app.language.toLowerCase().includes(q) ||
      app.category.toLowerCase().includes(q) ||
      (app.latestRelease?.tagName || '').toLowerCase().includes(q) ||
      assetNames.includes(q)
    );
  });

  if (state.sort === 'featured') {
    list.sort((a, b) => (b.priority - a.priority) || (Date.parse(b.latestRelease?.publishedAt || b.pushedAt || 0) - Date.parse(a.latestRelease?.publishedAt || a.pushedAt || 0)));
  } else if (state.sort === 'downloads') {
    list.sort((a, b) => b.totalDownloads - a.totalDownloads);
  } else if (state.sort === 'name') {
    list.sort((a, b) => a.displayName.localeCompare(b.displayName));
  } else {
    list.sort((a, b) => {
      if (a.hasRelease !== b.hasRelease) return a.hasRelease ? -1 : 1;
      return Date.parse(b.latestRelease?.publishedAt || b.pushedAt || 0) - Date.parse(a.latestRelease?.publishedAt || a.pushedAt || 0);
    });
  }
  return list;
}

function renderGrid() {
  const list = filteredApps();
  const grid = $('apps-grid');
  const empty = $('empty-state');
  $('catalog-count').textContent = `${list.length} ${list.length === 1 ? 'app' : 'apps'}`;

  if (!list.length) {
    grid.innerHTML = '';
    empty.classList.remove('hidden');
    return;
  }
  empty.classList.add('hidden');
  grid.innerHTML = '';

  const frag = document.createDocumentFragment();
  for (const app of list) {
    const card = document.createElement('article');
    card.className = 'app-card';
    card.style.setProperty('--card-glow', `${app.accent}2b`);
    const primary = pickPrimaryAsset(app.latestRelease);
    const newBadge = state.newBadges.get(app.name);
    const visPill = app.isPrivate
      ? '<span class="pill pill-private">🔒 PRIVATE</span>'
      : state.vaultUnlocked
        ? '<span class="pill pill-public">PUBLIC</span>'
        : '';

    card.innerHTML = `
      <div class="ac-top">
        <div class="ac-avatar" style="background: linear-gradient(135deg, ${app.accent}, #13131f);">${escHtml(initials(app.displayName))}</div>
        <div class="ac-badges">
          ${newBadge ? `<span class="pill pill-new">${newBadge}</span>` : ''}
          ${visPill}
          ${app.latestRelease ? `<span class="pill pill-ver">${escHtml(app.latestRelease.tagName)}</span>` : '<span class="pill">SOURCE</span>'}
        </div>
      </div>
      <div>
        <h3 class="ac-title">${escHtml(app.displayName)}</h3>
        <div class="ac-repo">${escHtml(app.name)} · ${escHtml(app.language)}</div>
      </div>
      <p class="ac-desc">${escHtml(app.description)}</p>
      <div class="ac-meta-row">
        ${app.platforms.map(platformPill).join('')}
        <span class="pill">${escHtml(app.category)}</span>
        ${app.totalDownloads > 0 ? `<span class="pill">↓ ${app.totalDownloads}</span>` : ''}
      </div>
      <div class="ac-foot">
        ${
          primary
            ? `<button type="button" class="ac-dl-btn" data-dl="1" title="Download ${escHtml(primary.name)}">↓ ${escHtml(primary.name)}</button>`
            : `<span class="ac-date">View repository →</span>`
        }
        <span class="ac-date">${escHtml(relTime(app.latestRelease?.publishedAt || app.pushedAt))}</span>
      </div>
    `;

    card.addEventListener('pointermove', (e) => {
      const r = card.getBoundingClientRect();
      card.style.setProperty('--mx', `${e.clientX - r.left}px`);
      card.style.setProperty('--my', `${e.clientY - r.top}px`);
    });

    card.onclick = (e) => {
      if (e.target.closest('[data-dl]') && primary) {
        e.stopPropagation();
        downloadAsset(app, app.latestRelease, primary);
        return;
      }
      openDetailModal(app);
    };

    frag.appendChild(card);
  }
  grid.appendChild(frag);
}

// ---------- Detail Modal ----------
function openDetailModal(app) {
  state.detailApp = app;
  state.detailRelIdx = 0;
  $('dm-glow').style.background = app.accent;
  $('dm-title').textContent = app.displayName;
  $('dm-desc').textContent = app.description;
  $('dm-badges').innerHTML = `
    <span class="pill">${escHtml(app.category)}</span>
    <span class="pill">${escHtml(app.language)}</span>
    ${app.isPrivate ? '<span class="pill pill-private">🔒 PRIVATE REPO</span>' : '<span class="pill pill-public">PUBLIC REPO</span>'}
    ${app.platforms.map(platformPill).join('')}
  `;
  $('dm-links').innerHTML = `
    <a href="${escHtml(app.htmlUrl)}" target="_blank" rel="noreferrer" class="btn-xs">Open GitHub ↗</a>
    ${app.latestRelease ? `<a href="${escHtml(app.latestRelease.htmlUrl)}" target="_blank" rel="noreferrer" class="btn-xs">Releases Page ↗</a>` : ''}
    ${app.homepage ? `<a href="${escHtml(app.homepage)}" target="_blank" rel="noreferrer" class="btn-xs">Live Site ↗</a>` : ''}
  `;
  renderDetailRelease();
  $('detail-modal').classList.remove('hidden');
}

function renderDetailRelease() {
  const app = state.detailApp;
  const rels = app.releases || [];
  const tabs = $('dm-release-tabs');
  if (!rels.length) {
    tabs.innerHTML = '';
    $('dm-rel-date').textContent = `Updated ${relTime(app.pushedAt)}`;
    $('dm-rel-tag').textContent = 'NO RELEASE';
    $('dm-assets').innerHTML = '<div class="asset-row"><div class="asset-info"><div class="asset-name">No compiled release assets yet</div><div class="asset-meta">Open the GitHub repo to browse source code.</div></div></div>';
    $('dm-notes').textContent = 'This repository currently has no published GitHub Release.';
    return;
  }

  tabs.innerHTML = rels
    .map((r, i) => `<button type="button" class="chip ${i === state.detailRelIdx ? 'active' : ''}" data-ri="${i}">${escHtml(r.tagName)}</button>`)
    .join('');
  tabs.querySelectorAll('.chip').forEach((b) => {
    b.onclick = () => { state.detailRelIdx = Number(b.dataset.ri); renderDetailRelease(); };
  });

  const rel = rels[state.detailRelIdx];
  $('dm-rel-date').textContent = relTime(rel.publishedAt);
  $('dm-rel-tag').textContent = rel.tagName;

  const list = $('dm-assets');
  list.innerHTML = '';
  if (!rel.assets.length) {
    list.innerHTML = '<div class="asset-row"><div class="asset-info"><div class="asset-name">Source archive only</div></div></div>';
  } else {
    for (const a of rel.assets) {
      const row = document.createElement('div');
      row.className = 'asset-row';
      row.innerHTML = `
        <div class="asset-info">
          <div class="asset-name">${escHtml(a.name)}</div>
          <div class="asset-meta">${fmtBytes(a.size)} · ${a.downloadCount} ${a.downloadCount === 1 ? 'download' : 'downloads'} · ${escHtml(a.platform.toUpperCase())}</div>
        </div>
        <div class="asset-actions">
          <button type="button" class="btn-xs" data-copy="1">Copy URL</button>
          <button type="button" class="btn-xs" style="background:var(--accent);border-color:var(--accent);color:#fff" data-get="1">Download</button>
        </div>
      `;
      row.querySelector('[data-copy]').onclick = async () => {
        try {
          await navigator.clipboard.writeText(a.downloadUrl);
          toast('Copied release URL');
        } catch { toast('Clipboard blocked'); }
      };
      row.querySelector('[data-get]').onclick = () => downloadAsset(app, rel, a);
      list.appendChild(row);
    }
  }
  $('dm-notes').innerHTML = renderMarkdownLite(rel.body);
}

// ---------- Command Palette ----------
function openPalette() {
  $('palette-modal').classList.remove('hidden');
  const inp = $('palette-input');
  inp.value = '';
  state.paletteIdx = 0;
  renderPalette('');
  setTimeout(() => inp.focus(), 20);
}

function renderPalette(query) {
  const q = query.trim().toLowerCase();
  const hits = state.apps
    .filter((a) => {
      if (!q) return a.hasRelease;
      const assets = (a.latestRelease?.assets || []).map((x) => x.name).join(' ').toLowerCase();
      return (
        a.displayName.toLowerCase().includes(q) ||
        a.name.toLowerCase().includes(q) ||
        a.description.toLowerCase().includes(q) ||
        (a.latestRelease?.tagName || '').toLowerCase().includes(q) ||
        assets.includes(q)
      );
    })
    .slice(0, 14);

  const box = $('palette-results');
  box.innerHTML = '';
  if (!hits.length) {
    box.innerHTML = '<div style="padding:24px;text-align:center;color:var(--text-dim);font-size:13px;">No matching apps or files</div>';
    return;
  }
  state.paletteIdx = Math.min(state.paletteIdx, hits.length - 1);
  hits.forEach((app, i) => {
    const primary = pickPrimaryAsset(app.latestRelease);
    const btn = document.createElement('button');
    btn.className = `pal-item ${i === state.paletteIdx ? 'selected' : ''}`;
    btn.innerHTML = `
      <div>
        <div class="pal-title">${escHtml(app.displayName)} ${app.isPrivate ? '🔒' : ''}</div>
        <div class="pal-sub">${escHtml(app.name)} ${primary ? `· ${escHtml(primary.name)}` : '· source only'}</div>
      </div>
      <span class="pill pill-ver">${escHtml(app.latestRelease?.tagName || 'REPO')}</span>
    `;
    btn.onclick = () => {
      $('palette-modal').classList.add('hidden');
      openDetailModal(app);
    };
    box.appendChild(btn);
  });
  box._hits = hits;
}

// ---------- Radar ----------
function renderRadarBadge() {
  const unseen = state.radar.filter((r) => r.unseen).length;
  const count = $('radar-count');
  const dot = $('radar-dot');
  if (unseen > 0) {
    count.textContent = String(unseen);
    count.classList.remove('hidden');
    dot.classList.add('alert');
  } else {
    count.classList.add('hidden');
    dot.classList.remove('alert');
  }
}

function openRadarModal() {
  const box = $('radar-list');
  box.innerHTML = '';
  if (!state.radar.length) {
    box.innerHTML = '<p style="color:var(--text-dim);font-size:13px;">No activity yet.</p>';
  } else {
    for (const item of state.radar) {
      const row = document.createElement('div');
      row.className = 'radar-row';
      row.innerHTML = `
        <div>
          <div style="font-weight:600;font-size:14px;">${escHtml(item.displayName)} ${item.isPrivate ? '🔒' : ''}</div>
          <div class="mono" style="font-size:11.5px;color:var(--text-muted);margin-top:2px;">${escHtml(item.detail)}</div>
        </div>
        <div style="text-align:right">
          <span class="pill ${item.unseen ? 'pill-new' : ''}">${escHtml(item.kind)}</span>
          <div class="mono" style="font-size:10.5px;color:var(--text-dim);margin-top:4px;">${escHtml(relTime(item.at))}</div>
        </div>
      `;
      row.onclick = () => {
        const match = state.apps.find((a) => a.name === item.repo);
        if (match) {
          $('radar-modal').classList.add('hidden');
          openDetailModal(match);
        }
      };
      box.appendChild(row);
    }
  }
  $('radar-modal').classList.remove('hidden');
}

// ---------- Vault Modal ----------
function getSavedVault() {
  try { return JSON.parse(localStorage.getItem(STORAGE_VAULT) || 'null'); } catch { return null; }
}

async function openVaultModal(forceSetup = false) {
  const saved = getSavedVault();
  const hasBio = await canUseWebAuthn();
  $('vault-view-setup').classList.add('hidden');
  $('vault-view-locked').classList.add('hidden');
  $('vm-setup-status').classList.add('hidden');
  $('vm-lock-status').classList.add('hidden');

  if (!saved || forceSetup) {
    $('vault-view-setup').classList.remove('hidden');
    $('vm-bio-setup-row').classList.toggle('hidden', !hasBio);
    $('vm-wipe-btn').classList.toggle('hidden', !saved);
    $('vm-token').value = '';
    $('vm-pin').value = '';
  } else {
    $('vault-view-locked').classList.remove('hidden');
    const canQuickBio = Boolean(saved.credId && hasBio && saved.bioSecret);
    $('vm-bio-btn').classList.toggle('hidden', !canQuickBio);
    $('vm-unlock-pin').value = '';
    setTimeout(() => $('vm-unlock-pin').focus(), 20);
  }
  $('vault-modal').classList.remove('hidden');
}

function setStatus(id, msg, kind) {
  const el = $(id);
  el.textContent = msg;
  el.className = `vm-status ${kind || ''}`;
  el.classList.remove('hidden');
}

async function unlockWithToken(token) {
  const icon = document.querySelector('.icon-sync');
  icon?.classList.add('spinning');
  try {
    const { login, apps } = await syncViaGraphQL(token);
    state.vaultUnlocked = true;
    state.vaultToken = token;
    state.vaultUser = login;
    state.apps = apps;
    state.generatedAt = new Date().toISOString();
    detectDiffs(apps);
    const privRel = apps.filter((a) => a.isPrivate && a.hasRelease).length;
    const pubRel = apps.filter((a) => !a.isPrivate && a.hasRelease).length;
    $('vault-btn').classList.add('unlocked');
    $('vault-btn-label').textContent = 'Unlocked';
    $('vault-banner').classList.remove('hidden');
    $('vault-banner-text').textContent = `Connected as @${login} · ${pubRel} public + ${privRel} private released apps`;
    $('visibility-chips').classList.remove('hidden');
    renderStats();
    renderGrid();
    toast(`Vault unlocked — ${privRel} private releases loaded.`);
  } finally {
    icon?.classList.remove('spinning');
  }
}

function lockVault() {
  state.vaultUnlocked = false;
  state.vaultToken = '';
  state.visibility = 'all';
  $('vault-btn').classList.remove('unlocked');
  $('vault-btn-label').textContent = 'Vault';
  $('vault-banner').classList.add('hidden');
  $('visibility-chips').classList.add('hidden');
  document.querySelectorAll('#visibility-chips .chip').forEach((c) => c.classList.toggle('active', c.dataset.vis === 'all'));
  loadPublicCatalog(false);
  toast('Vault locked — private apps hidden.');
}

async function loadPublicCatalog(showSpinner = true) {
  const icon = document.querySelector('.icon-sync');
  if (showSpinner) icon?.classList.add('spinning');
  try {
    const data = await fetchSeedCatalog();
    state.apps = (data.apps || []).filter((a) => !a.isPrivate);
    state.generatedAt = data.generatedAt;
    state.featured = state.apps
      .filter((a) => a.featured && a.hasRelease)
      .sort((a, b) => b.priority - a.priority);
    if (!state.featured.length) state.featured = state.apps.filter((a) => a.hasRelease).slice(0, 6);
    try { localStorage.setItem(STORAGE_CACHE, JSON.stringify(data)); } catch {}
    detectDiffs(state.apps);
    renderStats();
    renderSpotlight();
    restartSpotlightProgress();
    renderCategories();
    renderGrid();
  } catch (err) {
    try {
      const cached = JSON.parse(localStorage.getItem(STORAGE_CACHE) || 'null');
      if (cached?.apps) {
        state.apps = cached.apps;
        state.generatedAt = cached.generatedAt;
        state.featured = state.apps.filter((a) => a.hasRelease).slice(0, 6);
        renderStats(); renderSpotlight(); renderCategories(); renderGrid();
        toast('Loaded cached offline catalog.');
        return;
      }
    } catch {}
    toast(`Could not load catalog: ${err.message}`);
  } finally {
    icon?.classList.remove('spinning');
  }
}

// ---------- Wire Events ----------
function wireEvents() {
  $('open-palette-btn').onclick = openPalette;
  $('dm-close').onclick = () => $('detail-modal').classList.add('hidden');
  $('vm-close').onclick = () => $('vault-modal').classList.add('hidden');
  $('rm-close').onclick = () => $('radar-modal').classList.add('hidden');
  for (const id of ['detail-modal', 'palette-modal', 'vault-modal', 'radar-modal']) {
    $(id).addEventListener('click', (e) => { if (e.target === $(id)) $(id).classList.add('hidden'); });
  }

  $('spot-prev').onclick = () => {
    state.spotIdx = (state.spotIdx - 1 + state.featured.length) % Math.max(1, state.featured.length);
    renderSpotlight(); restartSpotlightProgress();
  };
  $('spot-next').onclick = () => {
    state.spotIdx = (state.spotIdx + 1) % Math.max(1, state.featured.length);
    renderSpotlight(); restartSpotlightProgress();
  };
  $('spotlight-card').addEventListener('mouseenter', () => { state.spotPaused = true; });
  $('spotlight-card').addEventListener('mouseleave', () => { state.spotPaused = false; });

  const searchInp = $('filter-search');
  searchInp.oninput = () => {
    state.search = searchInp.value;
    $('clear-search').classList.toggle('hidden', !state.search);
    renderGrid();
  };
  $('clear-search').onclick = () => {
    searchInp.value = ''; state.search = '';
    $('clear-search').classList.add('hidden');
    renderGrid();
  };
  $('platform-select').onchange = (e) => { state.platform = e.target.value; renderGrid(); };
  $('sort-select').onchange = (e) => { state.sort = e.target.value; renderGrid(); };
  $('show-unreleased').onchange = (e) => { state.showUnreleased = e.target.checked; renderGrid(); };
  $('reset-filters-btn').onclick = () => {
    state.category = 'All'; state.platform = 'all'; state.visibility = 'all'; state.search = ''; state.showUnreleased = false;
    searchInp.value = ''; $('platform-select').value = 'all'; $('show-unreleased').checked = false;
    $('clear-search').classList.add('hidden');
    renderCategories(); renderGrid();
  };
  document.querySelectorAll('#visibility-chips .chip').forEach((btn) => {
    btn.onclick = () => {
      state.visibility = btn.dataset.vis;
      document.querySelectorAll('#visibility-chips .chip').forEach((c) => c.classList.toggle('active', c === btn));
      renderGrid();
    };
  });

  $('sync-btn').onclick = async () => {
    if (state.vaultUnlocked && state.vaultToken) {
      await unlockWithToken(state.vaultToken);
    } else {
      await loadPublicCatalog(true);
      toast('Public catalog refreshed.');
    }
  };

  $('radar-btn').onclick = openRadarModal;
  $('rm-mark-read').onclick = () => {
    state.radar = state.radar.map((r) => ({ ...r, unseen: false }));
    state.newBadges.clear();
    try { localStorage.setItem(STORAGE_RADAR, JSON.stringify(state.radar)); } catch {}
    renderRadarBadge(); renderGrid(); openRadarModal();
  };
  $('rm-sync-now').onclick = () => { $('radar-modal').classList.add('hidden'); $('sync-btn').click(); };

  $('vault-btn').onclick = () => {
    if (state.vaultUnlocked) lockVault();
    else openVaultModal(false);
  };
  $('vault-lock-btn').onclick = lockVault;
  $('vault-settings-btn').onclick = () => openVaultModal(true);

  $('vm-paste-token').onclick = async () => {
    try {
      const t = (await navigator.clipboard.readText()).trim();
      if (t) { $('vm-token').value = t; toast('Pasted from clipboard.'); }
    } catch { toast('Clipboard permission blocked — press Ctrl+V.'); }
  };

  $('vm-save-btn').onclick = async () => {
    const token = $('vm-token').value.trim();
    const pin = $('vm-pin').value.trim();
    if (!token) return setStatus('vm-setup-status', 'Paste your GitHub Personal Access Token first.', 'err');
    if (pin.length < 4) return setStatus('vm-setup-status', 'Choose a Master PIN of at least 4 digits.', 'err');
    setStatus('vm-setup-status', 'Verifying token against GitHub GraphQL…');
    try {
      const encrypted = await encryptVaultToken(token, pin);
      let credId = null;
      let bioSecret = null;
      if ($('vm-enable-webauthn').checked && await canUseWebAuthn()) {
        try {
          credId = await registerWebAuthnPasskey();
          // Gate-wrapped pin key for local WebAuthn convenience
          const deviceKey = credId.slice(0, 24);
          bioSecret = await encryptVaultToken(token, deviceKey);
        } catch {
          // User cancelled biometric prompt — keep PIN unlock working
        }
      }
      await unlockWithToken(token);
      localStorage.setItem(STORAGE_VAULT, JSON.stringify({ ...encrypted, credId, bioSecret, createdAt: Date.now() }));
      $('vault-modal').classList.add('hidden');
    } catch (err) {
      setStatus('vm-setup-status', `Token check failed: ${err.message}`, 'err');
    }
  };

  const triggerBioUnlock = async () => {
    const saved = getSavedVault();
    if (!saved?.credId || !saved?.bioSecret) return;
    setStatus('vm-lock-status', 'Waiting for fingerprint / Windows Hello…');
    try {
      await verifyWebAuthnPasskey(saved.credId);
      const token = await decryptVaultToken(saved.bioSecret, saved.credId.slice(0, 24));
      await unlockWithToken(token);
      $('vault-modal').classList.add('hidden');
    } catch (err) {
      setStatus('vm-lock-status', `Biometric unlock cancelled or failed. Use your PIN.`, 'err');
    }
  };
  $('vm-bio-btn').onclick = triggerBioUnlock;
  $('vm-bio-trigger').onclick = triggerBioUnlock;

  const tryPinUnlock = async () => {
    const saved = getSavedVault();
    const pin = $('vm-unlock-pin').value.trim();
    if (!saved || !pin) return;
    try {
      const token = await decryptVaultToken(saved, pin);
      setStatus('vm-lock-status', 'Unlocked! Loading repositories…', 'ok');
      await unlockWithToken(token);
      $('vault-modal').classList.add('hidden');
    } catch {
      setStatus('vm-lock-status', 'Incorrect PIN.', 'err');
    }
  };
  $('vm-unlock-pin-btn').onclick = tryPinUnlock;
  $('vm-unlock-pin').onkeydown = (e) => { if (e.key === 'Enter') tryPinUnlock(); };

  const wipeVault = () => {
    localStorage.removeItem(STORAGE_VAULT);
    $('vault-modal').classList.add('hidden');
    if (state.vaultUnlocked) lockVault();
    toast('Stored Vault token erased from this browser.');
  };
  $('vm-wipe-btn').onclick = wipeVault;
  $('vm-reset-link').onclick = wipeVault;

  // Palette keys
  const pInp = $('palette-input');
  pInp.oninput = () => { state.paletteIdx = 0; renderPalette(pInp.value); };
  pInp.onkeydown = (e) => {
    const hits = $('palette-results')._hits || [];
    if (e.key === 'ArrowDown') { e.preventDefault(); state.paletteIdx = (state.paletteIdx + 1) % Math.max(1, hits.length); renderPalette(pInp.value); }
    else if (e.key === 'ArrowUp') { e.preventDefault(); state.paletteIdx = (state.paletteIdx - 1 + hits.length) % Math.max(1, hits.length); renderPalette(pInp.value); }
    else if (e.key === 'Enter' && hits[state.paletteIdx]) {
      e.preventDefault();
      $('palette-modal').classList.add('hidden');
      openDetailModal(hits[state.paletteIdx]);
    }
  };

  window.addEventListener('keydown', (e) => {
    if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'k') {
      e.preventDefault();
      openPalette();
    } else if ((e.ctrlKey || e.metaKey) && e.shiftKey && e.key.toLowerCase() === 'v') {
      e.preventDefault();
      $('vault-btn').click();
    } else if (e.key === 'Escape') {
      for (const id of ['detail-modal', 'palette-modal', 'vault-modal', 'radar-modal']) $(id).classList.add('hidden');
    }
  });

  // Auto-poll every 15 minutes while open
  setInterval(() => {
    if (document.visibilityState !== 'visible') return;
    if (state.vaultUnlocked && state.vaultToken) unlockWithToken(state.vaultToken).catch(() => {});
    else loadPublicCatalog(false).catch(() => {});
  }, 15 * 60 * 1000);
}

initCinemaCanvas();
wireEvents();
loadPublicCatalog(true);
