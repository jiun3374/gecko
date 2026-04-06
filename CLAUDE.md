# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project

3D space-scanning app. Flutter client (Provider + GoRouter) → FastAPI/COLMAP server → Unity 3D viewer embedded via `flutter_unity_widget`. Output 3D format is **PLY** (point cloud). Android-first; `applicationId = com.gecko.scan`. iOS will come later.

Beginner-targeted onboarding lives in `docs/*_KR.md` (Korean). Prefer pointing teammates there rather than duplicating its content in code or comments.

## Commands

| Command | Purpose |
|---|---|
| `flutter pub get` | Install dependencies |
| `flutter run` | Run on connected device/emulator (debug) |
| `flutter run --release` | Run in release mode |
| `flutter build apk` | Build APK (arm64-v8a only — see Android notes) |
| `flutter analyze` | Static analysis (uses `package:flutter_lints/flutter.yaml`) |
| `flutter test` | Run all tests |
| `flutter test test/widget_test.dart` | Run a single test file |
| `flutter clean` | Nuke build cache (often needed after Unity / Gradle issues) |

There is no separate lint/format script and no CI workflow yet. `flutter analyze` is the only static check.

## Architecture

### Pipeline (route order, see `lib/app.dart`)

`/splash` → `/home` → `/capture/:scanId` → `/upload/:scanId` → `/processing/:id` → `/viewer/:id` (plus `/settings`)

### Data flow

1. `CaptureProvider` writes photos/video to `{app_docs}/gecko_scans/{scanId}/` via `LocalStorageService`.
2. `UploadProvider` calls `ScanRepository.createAndUploadScan()`, which uses `ApiService` (Dio) to:
   - `POST /v1/scans` → returns `scan_id`
   - `POST /v1/scans/{id}/photos` (multipart, field `files`, multi)
   - `POST /v1/scans/{id}/video` (multipart, field `file`, single)
   - `POST /v1/scans/{id}/process` to start COLMAP
3. `ProcessingProvider` polls `GET /v1/scans/{id}/status` every 5s, then downloads the PLY from `GET /v1/scans/{id}/model`.
4. `ViewerProvider` hands the local PLY path to Unity through `flutter_unity_widget`'s `postMessage()` to the `GeckoManager` GameObject. Supported commands: `LoadModel`, `ResetCamera`, `SetViewerMode`.

### State management

Provider, in two tiers:

- **Global** — initialized in `lib/main.dart` `MultiProvider`: `ApiService` singleton (its base URL is loaded from `SharedPreferences` *before* `runApp`) and `HomeProvider`.
- **Per-route** — created in `lib/app.dart` `GoRoute` builders and destroyed on pop: `CaptureProvider`, `UploadProvider`, `ProcessingProvider`, `ViewerProvider`. `UploadProvider` and `ProcessingProvider` are constructed with `ScanRepository(api: ctx.read<ApiService>())` injected from the route builder — keep that pattern when adding new routes that need server access.

### Files to read first

- `lib/app.dart` — GoRouter tree and per-route provider injection
- `lib/main.dart` — global provider setup, loads saved server URL before `runApp`
- `lib/core/constants/api_constants.dart` — base URL, endpoints, timeouts (`uploadTimeout = 300000` ms)
- `lib/core/constants/app_colors.dart` — the **only** allowed source of color values
- `lib/core/constants/app_dimensions.dart`, `lib/core/constants/app_text_styles.dart` — shared spacing/typography
- `lib/core/constants/feature_flags.dart` — `unityViewerEnabled` toggle
- `lib/services/api_service.dart` — Dio client, multipart upload, download, status polling
- `lib/services/local_storage_service.dart` — `SharedPreferences` (server URL, sessions) + file storage under `{app_docs}/gecko_scans/{scanId}/`
- `lib/repositories/scan_repository.dart` — orchestrates create → upload → process with aggregated 0.0→1.0 progress
- `lib/models/scan_session.dart`, `lib/models/processing_status.dart` — core data shapes
- `android/app/build.gradle.kts` — Android + Unity wiring (see below)
- `docs/PROJECT_STRUCTURE_KR.md` — full directory tree

## Server integration

- Default base URL is `http://localhost:8000/v1` (`ApiConstants.devBaseUrl`), but the *runtime* URL is whatever was saved in `SharedPreferences` by the **Settings screen** (`lib/features/settings/settings_screen.dart`). `_normalizeUrl()` auto-prepends `http://` and appends `/v1`, so users can paste a bare host.
- Dev workflow uses **ngrok** — see `docs/SERVER_TUNNEL_GUIDE.md`. ngrok free tier rotates the URL on every restart, so the Flutter team has to re-enter it in Settings whenever the server team restarts the tunnel. On the same Wi-Fi, the server PC's LAN IP works without ngrok (e.g. `http://192.168.0.100:8000`).
- The HTTP contract is documented in `docs/SERVER_TUNNEL_GUIDE.md`. **If the server-side contract changes, mirror it in `lib/services/api_service.dart`** — that's the only HTTP layer.

## Android / Unity

**Read `docs/UNITY_INTEGRATION_KR.md` first** — it has the full setup, the 5 patches that must be re-applied every time 김은서 sends a new export, the required `strings.xml`, the troubleshooting guide, and the standing requests to 김은서. The notes below are just the highlights.

- `applicationId = com.gecko.scan`, `minSdk = 24`, `ndkVersion = "27.0.12077973"`, ABI filter `arm64-v8a` only. The APK will not run on 32-bit ARM or x86 emulators — use an arm64 device or arm64 emulator image.
- `android/unityLibrary/` is **gitignored** (`# Unity export (별도 배포)`). 김은서 ships the folder out-of-band via KakaoTalk; expect a vanilla Unity Android Project export each time and re-apply the 5 patches + `strings.xml` from `docs/UNITY_INTEGRATION_KR.md` §3-4.
- Current integration approach is **standalone activity launch**, not inline embed. The cube icon at `lib/features/home/home_screen.dart:43` calls `MethodChannel('gecko/unity').invokeMethod('launchUnity')` → `MainActivity.kt` fires an `Intent` for `com.unity3d.player.UnityPlayerActivity` which runs in a separate `:Unity` process. Confirmed working on Samsung SM-S906N (arm64) as of 2026-04-07.
- Inline `UnityWidget` (`viewer_screen.dart`) is **disabled** (`FeatureFlags.unityViewerEnabled = false`) and falls back to a placeholder. It cannot be enabled until 김은서 installs the `FlutterUnityIntegration` Unity plugin and re-exports — see `docs/UNITY_INTEGRATION_KR.md` §6 for the exact request to send. Until then the cube icon is the **only** Unity entry point — do not delete it even though `home_screen.dart:43` is annotated "나중에 제거".
- Flutter UI controls in `viewer_screen.dart` (orbit/pan/path/reset buttons) are **dead code** while we're on the standalone-activity approach — `_unityController` is `null`, so `postMessage()` calls go nowhere. They become live again only after the FlutterUnityIntegration export.

## Conventions

From `docs/GIT_GUIDE_KR.md` and `docs/PROJECT_STRUCTURE_KR.md`:

- **Branches**: `main` is protected. `dev` is the integration branch. Feature work branches off `dev` as `feature/<name>`, `fix/<name>`, or `docs/<name>`. **Base every PR on `dev`, never `main`.**
- **Commit prefixes**: `feat:`, `fix:`, `docs:`, `style:`, `refactor:`. Korean descriptions are normal in this repo's history.
- **No hardcoded colors.** Always use `GeckoColors` from `lib/core/constants/app_colors.dart`. `Color(0xFF...)` literals and `Colors.teal`-style Material shortcuts are explicitly forbidden in `PROJECT_STRUCTURE_KR.md`.
- **Ownership** (useful when judging blast radius of a change):
  - `lib/` — 천지운, 이정민 (Flutter client)
  - `android/unityLibrary/` and Unity scenes — 김은서
  - FastAPI / COLMAP server — 이호경, 송승호
