# DaliHub

**Cinema-grade portfolio & biometric-locked GitHub release vault** for **Mohamed Ali Othman (`@DALI951`)** — shipping on **Web (GitHub Pages)**, **Android (`.apk`)**, and **Windows (`x64 .exe`)**.

> Live Public Portfolio: **[dali951.github.io/dalihub](https://dali951.github.io/dalihub/)**
> Latest Android & Windows Downloads: **[GitHub Releases](https://github.com/DALI951/dalihub/releases/latest)**

## Features

- **Absolute Cinema Public Portfolio (`docs/`):** Dark obsidian editorial showcase featuring volumetric Canvas 2D aurora lighting, auto-advancing **Featured Premiere** spotlight stage, live stats, instant `Ctrl+K` command palette, platform/category filters, release history & changelog viewer, and direct binary downloads. Auto-synced every **6 hours** via GitHub Actions (`sync-catalog.yml`) so anonymous visitors never hit API rate limits.
- **Biometric-Locked Personal Release Vault (Android & Windows):**
  - **Android:** Native `BiometricPrompt` (**Fingerprint / Face Unlock**) + optional `FLAG_SECURE` recents screen blur.
  - **Windows PC:** Native **Windows Hello** (Fingerprint / Face / PIN) + immersive dark Win32 titlebar.
  - **Fallback Master PIN:** Stretched salted SHA-256 PIN (10,000 rounds) stored in hardware-backed storage (`Android Keystore` / `Windows DPAPI`) so you are never locked out.
  - **Flexible Lock Modes:** Protect **Vault Only** (safe to hand your device to show your public portfolio) or **Full App Lock**, with configurable auto-lock timeout (`Immediate / 1m / 5m / Never`) and instant `Ctrl+L` lock.
- **Single-Shot Public + Private Auto-Detection:** Authenticated via your own local GitHub PAT (`repo` scope — never hardcoded or committed!), a single GitHub GraphQL query discovers **every public and private repository**, its latest 6 releases, and every release asset in under a second. Clearly labels **`PUBLIC`** vs **`PRIVATE`** repos.
- **Direct Release Downloads & One-Tap Installs (Including Private Assets!):**
  - Streams binaries directly with live progress, speed (`MB/s`), and cancel support — manually handling redirects so your `Authorization` header is **never** forwarded to GitHub's signed CDN host.
  - **Android:** One-tap native `.apk` installation via `FileProvider`.
  - **Windows:** Saves directly to `Downloads\DaliHub\<repo>\` with **Run / Open**, **Extract ZIP**, and **Reveal in Explorer**.
  - One-click **Import token from `gh` CLI** on desktop.
- **Auto-Detection Radar:** Diffs every sync against your previous snapshot to flag brand-new repositories (**`NEW APP`**) and version bumps (**`NEW RELEASE`**), logging everything in the Radar feed (with native Android notifications) and tracking `UPDATE` badges against versions you downloaded.
- **Built-In Self-Updater:** Tracks `DALI951/dalihub` Releases automatically on launch and in Settings:
  - **Android:** Downloads `dalihub-android.apk` (deterministically signed) and triggers in-place installation.
  - **Windows:** Downloads `dalihub-windows-x64.zip`, replaces the installation folder after exit via a hidden PowerShell updater, and relaunches automatically.

## Downloads

- **Android APK:** [`dalihub-android.apk`](https://github.com/DALI951/dalihub/releases/latest/download/dalihub-android.apk)
- **Windows x64 Portable:** [`dalihub-windows-x64.zip`](https://github.com/DALI951/dalihub/releases/latest/download/dalihub-windows-x64.zip)

## Security & Privacy

- Zero embedded tokens, zero telemetry, zero external backend servers.
- `docs/catalog.json` and `assets/seed_catalog.json` strictly contain **public repositories only**.
- Private repositories are held in RAM only while the Vault is unlocked and wiped immediately when locked.

## Build & Test

```sh
flutter pub get
flutter analyze
flutter test

# Signed Android release APK
flutter build apk --release

# Windows x64 native release (requires Visual Studio C++ workload)
flutter build windows --release

# Refresh public portfolio catalog snapshot locally
node scripts/sync-catalog.mjs
```
