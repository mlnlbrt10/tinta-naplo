import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/token_storage_service.dart';
import '../theme/oled_theme.dart';
import '../utils/platform_support.dart';
import '../utils/uwu_helper.dart';
import '../widgets/animation_helpers.dart';
import '../widgets/frosted_inspection_modal.dart';
import '../widgets/glass_card.dart';
import '../widgets/simple_markdown_body.dart';
import '../widgets/tinta_toast.dart';

/// Parsed metadata from `https://api.github.com/repos/mlnlbrt10/tinta-naplo/releases/latest`.
class GitHubReleaseInfo {
  final String tagName;
  final String title;
  final String releaseNotes;
  final String htmlUrl;
  final String? apkDownloadUrl;
  final DateTime? publishedAt;
  final int? apkSizeBytes;

  const GitHubReleaseInfo({
    required this.tagName,
    required this.title,
    required this.releaseNotes,
    required this.htmlUrl,
    this.apkDownloadUrl,
    this.publishedAt,
    this.apkSizeBytes,
  });

  factory GitHubReleaseInfo.fromJson(Map<String, dynamic> json) {
    final tag = (json['tag_name'] ?? '').toString().trim();
    final name = (json['name'] ?? tag).toString().trim();
    final body = (json['body'] ?? '').toString().trim();
    final html = (json['html_url'] ??
            'https://github.com/mlnlbrt10/tinta-naplo/releases')
        .toString()
        .trim();
    final publishedAt =
        DateTime.tryParse((json['published_at'] ?? '').toString().trim())
            ?.toLocal();

    String? apkUrl;
    int? apkSizeBytes;
    final assets = json['assets'];
    if (assets is List) {
      final cleanVer = GitHubUpdaterService._stripPrefix(tag).toLowerCase();
      final displayVer =
          GitHubUpdaterService.formatDisplayVersion(tag).toLowerCase();
      final expectedAndroidApk = cleanVer.isNotEmpty
          ? 'tinta-naplo-android-v$cleanVer.apk'
          : GitHubUpdaterService.defaultApkFileName.toLowerCase();
      final expectedAndroidArm64Apk = cleanVer.isNotEmpty
          ? 'tinta-naplo-android-v$cleanVer-arm64-v8a.apk'
          : GitHubUpdaterService.defaultApkFileName.toLowerCase();
      final expectedDisplayAndroidArm64Apk = displayVer.isNotEmpty
          ? 'tinta-naplo-android-v$displayVer-arm64-v8a.apk'
          : GitHubUpdaterService.defaultApkFileName.toLowerCase();
      final expectedVersionedApk = cleanVer.isNotEmpty
          ? 'tinta-naplo-v$cleanVer.apk'
          : 'tinta-naplo-v${GitHubUpdaterService.fallbackAppVersion}.apk';
      final expectedArm64Apk = cleanVer.isNotEmpty
          ? 'tinta-naplo-v$cleanVer-arm64-v8a.apk'
          : 'tinta-naplo-v${GitHubUpdaterService.fallbackAppVersion}-arm64-v8a.apk';
      final sizeByUrl = <String, int>{};
      String? androidArm64ExactApkUrl;
      String? versionedUniversalApkUrl;
      String? arm64ExactApkUrl;
      String? tintaAndroidApkUrl;
      String? tintaArm64ApkUrl;
      String? appReleaseApkUrl;
      String? appArm64ReleaseApkUrl;
      String? anyArm64ApkUrl;
      String? brandedApkUrl;
      String? anyApkUrl;
      for (final item in assets) {
        if (item is Map<String, dynamic>) {
          final assetName = (item['name'] ?? '').toString().trim().toLowerCase();
          final downloadUrl =
              (item['browser_download_url'] ?? '').toString().trim();
          if (downloadUrl.isEmpty || !assetName.endsWith('.apk')) continue;
          if (_isWearAssetName(assetName)) continue;
          final rawSize = item['size'];
          if (rawSize is num && rawSize > 0) {
            sizeByUrl[downloadUrl] = rawSize.toInt();
          }
          if (assetName == expectedAndroidApk) {
            apkUrl = downloadUrl;
            break;
          }
          if (assetName == expectedAndroidArm64Apk ||
              assetName == expectedDisplayAndroidArm64Apk) {
            androidArm64ExactApkUrl ??= downloadUrl;
          } else if (assetName == expectedVersionedApk) {
            versionedUniversalApkUrl ??= downloadUrl;
          } else if (assetName == expectedArm64Apk) {
            arm64ExactApkUrl ??= downloadUrl;
          } else if (assetName.startsWith('tinta') &&
              assetName.contains('android')) {
            tintaAndroidApkUrl ??= downloadUrl;
          } else if (assetName.startsWith('tinta') &&
              assetName.contains('arm64-v8a')) {
            tintaArm64ApkUrl ??= downloadUrl;
          } else if (assetName == 'app-release.apk') {
            appReleaseApkUrl ??= downloadUrl;
          } else if (assetName == 'app-arm64-v8a-release.apk') {
            appArm64ReleaseApkUrl ??= downloadUrl;
          } else if (assetName.contains('arm64-v8a')) {
            anyArm64ApkUrl ??= downloadUrl;
          } else if (assetName.startsWith('tinta-naplo-v') ||
              assetName.startsWith('tinta_naplo') ||
              assetName.startsWith('tinta')) {
            brandedApkUrl ??= downloadUrl;
          } else {
            anyApkUrl ??= downloadUrl;
          }
        }
      }
      apkUrl ??= androidArm64ExactApkUrl ??
          versionedUniversalApkUrl ??
          arm64ExactApkUrl ??
          tintaAndroidApkUrl ??
          tintaArm64ApkUrl ??
          appReleaseApkUrl ??
          appArm64ReleaseApkUrl ??
          anyArm64ApkUrl ??
          brandedApkUrl ??
          anyApkUrl;
      if (apkUrl != null) {
        apkSizeBytes = sizeByUrl[apkUrl];
      }
    }

    return GitHubReleaseInfo(
      tagName: tag,
      title: name.isNotEmpty ? name : tag,
      releaseNotes: body.isNotEmpty
          ? body
          : 'Hibajavítások és teljesítménybeli fejlesztések.',
      htmlUrl: html,
      apkDownloadUrl: apkUrl,
      publishedAt: publishedAt,
      apkSizeBytes: apkSizeBytes,
    );
  }

  static bool _isWearAssetName(String lowerName) {
    return lowerName.contains('wear') || lowerName.contains('watch');
  }
}

/// Service that checks GitHub Releases for `mlnlbrt10/tinta-naplo` and presents
/// an in-app frosted-glass OTA APK updater dialog for Tinta Napló.
class GitHubUpdaterService {
  static const String repoUrl = 'https://github.com/mlnlbrt10/tinta-naplo';
  static const String latestReleaseApiUrl =
      'https://api.github.com/repos/mlnlbrt10/tinta-naplo/releases/latest';
  static const String fallbackAppVersion = '4.1';
  static const String fallbackBuildNumber = '7002';
  static const String defaultApkFileName = 'tinta-naplo-android-v3.1-arm64-v8a.apk';

  static const Set<String> allowedDownloadHosts = <String>{
    'github.com',
    'api.github.com',
    'objects.githubusercontent.com',
    'release-assets.githubusercontent.com',
  };

  /// Enforces HTTPS and exact GitHub release/asset host allowlisting.
  static bool isAllowedDownloadUri(Uri? uri) {
    if (uri == null) return false;
    return uri.scheme.toLowerCase() == 'https' &&
        allowedDownloadHosts.contains(uri.host.toLowerCase());
  }

  static bool _hasCheckedOnStartup = false;

  /// Formats any raw semantic version (`3.1.0`, `v3.1.0+7002`, `3.1.1`) using
  /// the clean `X.Y` scheme when patch == 0 (`3.1`), keeping the third
  /// segment only when patch > 0 (`3.1.1`).
  static String formatDisplayVersion(String version) {
    final stripped = _stripPrefix(version);
    if (stripped.isEmpty) return fallbackAppVersion;
    final dashIdx = stripped.indexOf('-');
    final main = dashIdx == -1 ? stripped : stripped.substring(0, dashIdx);
    final suffix = dashIdx == -1 ? '' : stripped.substring(dashIdx);
    final parts = main.split('.').map((p) => p.trim()).where((p) => p.isNotEmpty).toList();
    if (parts.length == 3) {
      final patch = int.tryParse(parts[2]);
      if (patch == 0) {
        return '${parts[0]}.${parts[1]}$suffix';
      }
    }
    return '$main$suffix';
  }

  /// Formats any version string with a leading `v` prefix (e.g., `v3.1`, `v3.1.1`).
  static String formatDisplayTag(String version) =>
      'v${formatDisplayVersion(version)}';

  /// Resolves the target APK file name for a given release tag (`tinta-naplo-android-v3.1-arm64-v8a.apk`).
  static String apkFileNameForTag(String tagName) {
    final clean = formatDisplayVersion(tagName);
    if (clean.isEmpty) return defaultApkFileName;
    return 'tinta-naplo-android-v$clean-arm64-v8a.apk';
  }

  /// Queries GitHub Releases API for the latest tag name, falling back to `v3.1`.
  static Future<String> fetchLatestReleaseTag({http.Client? httpClient}) async {
    if (isIOSPlatform || Platform.isIOS) {
      return 'v$fallbackAppVersion';
    }
    final ownedClient = httpClient == null;
    final client = httpClient ?? http.Client();
    try {
      final response = await client
          .get(
            Uri.parse(latestReleaseApiUrl),
            headers: const {
              'Accept': 'application/vnd.github+json',
              'User-Agent': 'TintaNaplo-Android-Updater',
            },
          )
          .timeout(const Duration(seconds: 8));
      if (response.statusCode == 200) {
        final raw = jsonDecode(utf8.decode(response.bodyBytes));
        if (raw is Map) {
          final decoded = Map<String, dynamic>.from(raw);
          final release = GitHubReleaseInfo.fromJson(decoded);
          if (release.tagName.isNotEmpty) {
            return release.tagName.startsWith('v')
                ? release.tagName
                : 'v${release.tagName}';
          }
        }
      }
    } catch (_) {
      // Fallback below
    } finally {
      if (ownedClient) {
        client.close();
      }
    }
    return 'v$fallbackAppVersion';
  }

  /// Resolves `(version, buildNumber)` from [PackageInfo] with safe fallback.
  static Future<(String, String)> getAppVersionInfo() async {
    try {
      final info = await PackageInfo.fromPlatform();
      final rawVer = info.version.trim();
      final ver = rawVer.isNotEmpty
          ? formatDisplayVersion(rawVer)
          : fallbackAppVersion;
      final build = info.buildNumber.trim().isNotEmpty
          ? info.buildNumber.trim()
          : fallbackBuildNumber;
      return (ver, build);
    } catch (_) {
      return (fallbackAppVersion, fallbackBuildNumber);
    }
  }

  static bool _hasTintaBranding(GitHubReleaseInfo release) {
    final titleLower = release.title.toLowerCase();
    final notesLower = release.releaseNotes.toLowerCase();
    final apkLower = (release.apkDownloadUrl ?? '').toLowerCase();
    return titleLower.contains('tinta napl') ||
        notesLower.contains('tinta napl') ||
        apkLower.contains('tinta-naplo') ||
        apkLower.contains('tinta_naplo') ||
        apkLower.contains('tinta');
  }

  /// Returns `true` if [remoteTag] represents a strictly newer semantic version
  /// than [currentVersion].
  ///
  /// Releases without Tinta Napló branding and legacy `v1.1.x` / `v1.2.x`
  /// pre-rebrand tags are ignored so users are not prompted with unrelated APKs.
  static bool isRemoteVersionNewer(
    String currentVersion,
    String remoteTag, {
    GitHubReleaseInfo? release,
  }) {
    final cleanCurrent = _stripPrefix(currentVersion);
    final cleanRemote = _stripPrefix(remoteTag);
    if (cleanRemote.isEmpty || cleanRemote == cleanCurrent) {
      return false;
    }

    final curParts = _parseNumericParts(cleanCurrent);
    final remParts = _parseNumericParts(cleanRemote);
    final curMajor = curParts.isNotEmpty ? curParts[0] : 0;
    final curMinor = curParts.length > 1 ? curParts[1] : 0;
    final remMajor = remParts.isNotEmpty ? remParts[0] : 0;
    final remMinor = remParts.length > 1 ? remParts[1] : 0;

    if (release != null && !_hasTintaBranding(release)) {
      return false;
    }

    final hasExplicitTintaRelease =
        release != null && _hasTintaBranding(release);
    if (!hasExplicitTintaRelease &&
        curMajor == 1 &&
        curMinor == 0 &&
        remMajor == 1 &&
        (remMinor == 1 || remMinor == 2)) {
      return false;
    }

    final segmentCount = math.max(3, math.max(curParts.length, remParts.length));
    for (int i = 0; i < segmentCount; i++) {
      final c = i < curParts.length ? curParts[i] : 0;
      final r = i < remParts.length ? remParts[i] : 0;
      if (r > c) return true;
      if (r < c) return false;
    }

    // If numeric X.Y.Z are equal, stable release is newer than pre-release (-alpha/-beta)
    final curHasPre = cleanCurrent.contains('-');
    final remHasPre = cleanRemote.contains('-');
    if (curHasPre && !remHasPre) {
      return true;
    }
    if (!curHasPre && remHasPre) {
      return false;
    }

    // If both have build metadata (+N), compare build numbers strictly
    final curBuild = _extractBuildNumber(currentVersion);
    final remBuild = _extractBuildNumber(remoteTag);
    if (curBuild != null && remBuild != null && remBuild > curBuild) {
      return true;
    }
    return false;
  }

  static int? _extractBuildNumber(String v) {
    final idx = v.indexOf('+');
    if (idx == -1 || idx + 1 >= v.length) return null;
    return int.tryParse(v.substring(idx + 1).trim());
  }

  static String _stripPrefix(String v) {
    var s = v.trim();
    if (s.startsWith('v') || s.startsWith('V')) {
      s = s.substring(1);
    }
    final plusIdx = s.indexOf('+');
    if (plusIdx != -1) {
      s = s.substring(0, plusIdx);
    }
    return s;
  }

  static List<int> _parseNumericParts(String version) {
    final mainPart = version.split('-').first;
    return mainPart
        .split('.')
        .map((seg) => int.tryParse(seg.trim()) ?? 0)
        .toList();
  }

  /// Queries GitHub Releases API once on startup (or immediately when [manual]
  /// is true) and prompts the user with the bottom-anchored OTA update sheet
  /// if a newer version is available. Strictly skipped on iOS.
  static Future<void> checkForUpdates(
    BuildContext context, {
    bool manual = false,
    http.Client? httpClient,
  }) async {
    if (isIOSPlatform || Platform.isIOS) return;

    if (!manual) {
      if (_hasCheckedOnStartup) return;
      _hasCheckedOnStartup = true;
    }

    final ownedClient = httpClient == null;
    final client = httpClient ?? http.Client();
    final (currentVersion, _) = await getAppVersionInfo();

    try {
      final response = await client
          .get(
            Uri.parse(latestReleaseApiUrl),
            headers: const {
              'Accept': 'application/vnd.github+json',
              'User-Agent': 'TintaNaplo-Android-Updater',
            },
          )
          .timeout(const Duration(seconds: 12));

      if (!context.mounted) return;

      if (response.statusCode == 200) {
        final raw = jsonDecode(utf8.decode(response.bodyBytes));
        if (raw is! Map) return;
        final decoded = Map<String, dynamic>.from(raw);
        final release = GitHubReleaseInfo.fromJson(decoded);

        if (isRemoteVersionNewer(
          currentVersion,
          release.tagName,
          release: release,
        )) {
          await showFrostedUpdateDialog(
            context,
            release: release,
            currentVersion: currentVersion,
          );
          return;
        }

        if (manual) {
          final currentLabel = formatDisplayTag(currentVersion);
          TintaToast.success(
            context,
            uwu('A legfrissebb verziót használod ($currentLabel)!'),
          );
        }
      } else if (manual) {
        final currentLabel = formatDisplayTag(currentVersion);
        TintaToast.info(
          context,
          uwu(
            response.statusCode == 404
                ? 'Még nincs közzétett kiadás a GitHubon ($currentLabel a legújabb).'
                : 'Nem sikerült lekérdezni a frissítéseket (HTTP ${response.statusCode}).',
          ),
        );
      }
    } catch (_) {
      if (manual && context.mounted) {
        TintaToast.error(
          context,
          uwu('Hálózati hiba a GitHub frissítések ellenőrzésekor.'),
        );
      }
    } finally {
      if (ownedClient) {
        client.close();
      }
    }
  }

  /// Displays the bespoke bottom-anchored OTA update sheet with velocity-driven
  /// slide-down dismiss physics, Markdown release notes, and direct APK download.
  /// Strictly skipped on iOS.
  static Future<void> showFrostedUpdateDialog(
    BuildContext context, {
    required GitHubReleaseInfo release,
    required String currentVersion,
  }) {
    if (isIOSPlatform || Platform.isIOS) {
      return Future<void>.value();
    }
    HapticFeedback.lightImpact();

    return showFloatingGlassSheet<void>(
      context: context,
      barrierDismissible: true,
      barrierColor: resolveSoftBlurBarrierColor(
        context,
        solidDarkAlpha: 0.58,
        solidLightAlpha: 0.42,
      ),
      builder: (sheetContext) => _FrostedUpdateDialogContent(
        release: release,
        currentVersion: currentVersion,
      ),
    );
  }
}

class _FrostedUpdateDialogContent extends StatefulWidget {
  final GitHubReleaseInfo release;
  final String currentVersion;

  const _FrostedUpdateDialogContent({
    required this.release,
    required this.currentVersion,
  });

  @override
  State<_FrostedUpdateDialogContent> createState() =>
      _FrostedUpdateDialogContentState();
}

class _FrostedUpdateDialogContentState
    extends State<_FrostedUpdateDialogContent> {
  static const MethodChannel _updaterChannel =
      MethodChannel('hu.mlnlbrt.tintanaplo/updater');

  bool _isDownloading = false;
  bool _downloadFailed = false;
  double? _downloadProgress;
  String? _statusMessage;
  String? _verifiedCachedApkPath;

  String _resolveTargetApkFileName(String apkUrl) {
    final parsed = Uri.tryParse(apkUrl);
    final rawLast =
        parsed != null && parsed.pathSegments.isNotEmpty
            ? parsed.pathSegments.last.trim()
            : '';
    if (rawLast.toLowerCase().endsWith('.apk')) {
      final sanitized = rawLast.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
      if (sanitized.isNotEmpty) return sanitized;
    }
    return GitHubUpdaterService.apkFileNameForTag(widget.release.tagName);
  }

  Future<bool> _isValidApkFile(File file) async {
    try {
      if (!await file.exists()) return false;
      final length = await file.length();
      if (length < 1024) return false;
      final raf = await file.open();
      try {
        final header = await raf.read(4);
        return header.length == 4 &&
            header[0] == 0x50 &&
            header[1] == 0x4B &&
            header[2] == 0x03 &&
            header[3] == 0x04;
      } finally {
        await raf.close();
      }
    } catch (_) {
      return false;
    }
  }

  Future<void> _cleanupStaleApkFiles(
    Directory cacheDir, {
    required String keepFileName,
  }) async {
    try {
      await for (final entity in cacheDir.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = entity.path.split(Platform.pathSeparator).last;
        if (name == keepFileName) continue;
        if (name.endsWith('.apk') || name.endsWith('.apk.part')) {
          await entity.delete();
        }
      }
    } catch (_) {}
  }

  Future<void> _startOtaUpdate() async {
    if (isIOSPlatform || Platform.isIOS) {
      return;
    }
    final apkUrl = widget.release.apkDownloadUrl;
    if (apkUrl == null || apkUrl.isEmpty) {
      await _openFallbackUrl(widget.release.htmlUrl);
      return;
    }

    final cachedPath = _verifiedCachedApkPath;
    if (cachedPath != null && await _isValidApkFile(File(cachedPath))) {
      await _invokeAndroidInstaller(cachedPath, apkUrl);
      return;
    }

    final initialUri = Uri.tryParse(apkUrl);
    if (!GitHubUpdaterService.isAllowedDownloadUri(initialUri)) {
      await _showInstallError(
        'A frissítési letöltési cím nem megbízható (csak HTTPS GitHub forrás engedélyezett).',
        apkUrl,
      );
      return;
    }

    final targetApkFileName = _resolveTargetApkFileName(apkUrl);

    setState(() {
      _isDownloading = true;
      _downloadFailed = false;
      _downloadProgress = null;
      _statusMessage = uwu('$targetApkFileName letöltése...');
    });

    HttpClient? client;
    IOSink? sink;
    File? partFile;
    try {
      client = HttpClient();
      try {
        client.connectionTimeout = const Duration(seconds: 15);
      } catch (_) {}
      var currentUri = initialUri!;
      HttpClientResponse? response;
      const maxRedirects = 5;
      for (var hop = 0; hop <= maxRedirects; hop++) {
        final request = await client
            .getUrl(currentUri)
            .timeout(const Duration(seconds: 15));
        request.followRedirects = false;
        request.headers.set('User-Agent', 'TintaNaplo-Android-Updater');
        final candidate =
            await request.close().timeout(const Duration(seconds: 20));
        if (candidate.statusCode == 301 ||
            candidate.statusCode == 302 ||
            candidate.statusCode == 303 ||
            candidate.statusCode == 307 ||
            candidate.statusCode == 308) {
          final location = candidate.headers.value(HttpHeaders.locationHeader);
          await candidate.drain<void>().catchError((_) {});
          if (location == null || location.trim().isEmpty || hop == maxRedirects) {
            await _showInstallError(
              'A letöltési átirányítás érvénytelen vagy túl sok lépésből áll.',
              apkUrl,
            );
            return;
          }
          final nextUri = currentUri.resolve(location.trim());
          if (!GitHubUpdaterService.isAllowedDownloadUri(nextUri)) {
            await _showInstallError(
              'A letöltési átirányítás nem megbízható forrásra mutat.',
              apkUrl,
            );
            return;
          }
          currentUri = nextUri;
          continue;
        }
        response = candidate;
        break;
      }
      if (response == null) {
        await _showInstallError('A letöltés megszakadt.', apkUrl);
        return;
      }
      if (response.statusCode != 200) {
        await _showInstallError(
            'A letöltés sikertelen (HTTP ${response.statusCode}).', apkUrl);
        return;
      }
      final total = response.contentLength;
      Directory cacheDir;
      try {
        cacheDir = await getTemporaryDirectory();
      } catch (_) {
        cacheDir = Directory.systemTemp;
      }
      await _cleanupStaleApkFiles(cacheDir, keepFileName: targetApkFileName);
      final file = File('${cacheDir.path}/$targetApkFileName');
      partFile = File('${file.path}.part');
      if (await partFile.exists()) await partFile.delete();
      sink = partFile.openWrite();
      var received = 0;
      var lastPct = -1;
      var lastMbTick = -1;
      await for (final chunk
          in response.timeout(const Duration(seconds: 30))) {
        if (!mounted) {
          return;
        }
        sink.add(chunk);
        received += chunk.length;
        if (total > 0) {
          final pct = (received * 100 / total).floor();
          if (pct != lastPct) {
            lastPct = pct;
            setState(() {
              _downloadProgress = (pct / 100.0).clamp(0.0, 1.0);
              _statusMessage = uwu('Letöltés folyamatban: $pct%');
            });
          }
        } else {
          final mbTenths = (received * 10 / (1024 * 1024)).floor();
          if (mbTenths != lastMbTick) {
            lastMbTick = mbTenths;
            final mbText = (received / (1024 * 1024)).toStringAsFixed(1);
            setState(() {
              _downloadProgress = null;
              _statusMessage = uwu('Letöltés folyamatban: $mbText MB');
            });
          }
        }
      }
      await sink.flush();
      await sink.close();
      sink = null;
      client.close(force: true);
      client = null;

      if (received <= 0 || (total > 0 && received != total)) {
        if (await partFile.exists()) await partFile.delete();
        await _showInstallError(
          'A letöltött APK fájl hiányos ($received / ${total > 0 ? total : "?"} bájt).',
          apkUrl,
        );
        return;
      }
      if (!await _isValidApkFile(partFile)) {
        if (await partFile.exists()) await partFile.delete();
        await _showInstallError(
          'A letöltött fájl nem érvényes Android APK csomag.',
          apkUrl,
        );
        return;
      }
      if (await file.exists()) await file.delete();
      await partFile.rename(file.path);
      partFile = null;
      _verifiedCachedApkPath = file.path;
      if (!mounted) return;
      await _invokeAndroidInstaller(file.path, apkUrl);
    } catch (e) {
      await _showInstallError('Hiba a frissítés közben: $e', apkUrl);
    } finally {
      try {
        await sink?.close();
      } catch (_) {}
      try {
        if (partFile != null && await partFile.exists()) {
          await partFile.delete();
        }
      } catch (_) {}
      client?.close(force: true);
    }
  }

  Future<void> _invokeAndroidInstaller(String apkPath, String apkUrl) async {
    if (!isAndroidPlatform) {
      await _openFallbackUrl(widget.release.htmlUrl);
      return;
    }
    if (!mounted) return;
    setState(() {
      _isDownloading = true;
      _downloadFailed = false;
      _downloadProgress = 1.0;
      _statusMessage = uwu('Android csomagtelepítő indítása...');
    });
    try {
      final res = await _updaterChannel.invokeMethod<String>(
        'installApk',
        {'filePath': apkPath},
      );
      if (!mounted) return;
      setState(() {
        _isDownloading = false;
        _downloadFailed = res == 'permission_required';
        _downloadProgress = null;
        _statusMessage = res == 'permission_required'
            ? uwu('Engedélyezd az ismeretlen források telepítését, majd próbáld újra.')
            : null;
      });
    } on PlatformException catch (e) {
      _verifiedCachedApkPath = null;
      await _showInstallError(
        e.message?.isNotEmpty == true ? e.message! : 'Telepítési hiba (${e.code}).',
        apkUrl,
      );
    }
  }

  bool _errorShown = false;

  Future<void> _showInstallError(String message, String apkUrl) async {
    if (!mounted || _errorShown) return;
    _errorShown = true;
    setState(() {
      _isDownloading = false;
      _downloadFailed = true;
      _downloadProgress = null;
      _statusMessage = uwu('A letöltés sikertelen. Próbáld újra.');
    });
    final openBrowser = await showSoftBlurDialog<bool>(
      context: context,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        final scheme = theme.colorScheme;
        final closeMode = UserProfilePrefs.activeModalCloseMode;
        return Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: FrostedBottomSheetSurface(
                showDragHandle: false,
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: scheme.error.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(
                              Icons.error_outline_rounded,
                              size: 20,
                              color: scheme.error,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              uwu('Frissítés sikertelen'),
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                          if (closeMode.showTopX) ...[
                            const SizedBox(width: 8),
                            PopupTopCloseButton(
                              onTap: () => Navigator.of(ctx).pop(false),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(
                        '$message\n\nEngedélyezd az ismeretlen forrásból származó '
                        'alkalmazások telepítését, vagy töltsd le az APK-t böngészővel.',
                        style: theme.textTheme.bodyMedium?.copyWith(height: 1.42),
                      ),
                      const SizedBox(height: 18),
                      Wrap(
                        alignment: WrapAlignment.end,
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          TextButton(
                            onPressed: () => Navigator.of(ctx).pop(false),
                            child: const Text('Bezár'),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.of(ctx).pop(true),
                            child: const Text('Letöltés böngészőben'),
                          ),
                        ],
                      ),
                      if (closeMode.showBottomButton) ...[
                        const SizedBox(height: 12),
                        PopupBottomCloseButton(
                          onTap: () => Navigator.of(ctx).pop(false),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
    _errorShown = false;
    if (openBrowser == true) {
      await _openFallbackUrl(apkUrl);
    }
  }

  Future<void> _openFallbackUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri != null) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  Widget _buildMetaChip({
    required IconData icon,
    required String label,
    required ColorScheme scheme,
    required bool isDark,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: scheme.onSurface.withValues(alpha: isDark ? 0.06 : 0.045),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: scheme.onSurface.withValues(alpha: isDark ? 0.10 : 0.08),
          width: 0.8,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: scheme.primary),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: scheme.onSurface.withValues(alpha: 0.78),
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  String _formatDate(DateTime dt) =>
      '${dt.year}.${dt.month.toString().padLeft(2, '0')}.${dt.day.toString().padLeft(2, '0')}.';

  String _formatSize(int bytes) {
    final mb = bytes / (1024 * 1024);
    return '${mb.toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final isLiquidGlass = resolveLiquidGlassEnabled();
    final maxSheetHeight = MediaQuery.sizeOf(context).height * 0.84;
    final hairline =
        scheme.onSurface.withValues(alpha: isDark ? 0.08 : 0.07);
    final notesSurfaceBg = isLiquidGlass
        ? Colors.black.withValues(alpha: isDark ? 0.24 : 0.04)
        : (isDark
            ? Colors.white.withValues(alpha: 0.04)
            : scheme.surfaceContainerLow);
    final currentTag =
        GitHubUpdaterService.formatDisplayTag(widget.currentVersion);
    final nextTag = GitHubUpdaterService.formatDisplayTag(widget.release.tagName);

    return PopScope(
      canPop: !_isDownloading,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 560,
          maxHeight: maxSheetHeight,
        ),
        child: FrostedBottomSheetSurface(
          key: const ValueKey<String>('ota-update-bottom-sheet'),
          topRadius: 28,
          showDragHandle: true,
          includeSafeAreaBottom: true,
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Bespoke Tinta Napló hero card header
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      scheme.primary.withValues(alpha: isDark ? 0.18 : 0.12),
                      scheme.primary.withValues(alpha: isDark ? 0.05 : 0.03),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: scheme.primary.withValues(alpha: 0.28),
                    width: 1.0,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                scheme.primary,
                                Color.lerp(scheme.primary, Colors.white, 0.18)!,
                              ],
                            ),
                            borderRadius: BorderRadius.circular(14),
                            boxShadow: [
                              BoxShadow(
                                color: scheme.primary.withValues(alpha: 0.34),
                                blurRadius: 12,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: Icon(
                            Icons.auto_awesome_rounded,
                            color: scheme.onPrimary,
                            size: 22,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                uwu('Új verzió érhető el!'),
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontSize: 17.5,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: -0.3,
                                  color: OledTheme.cardTitleColor(
                                    scheme,
                                    theme.brightness,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 5),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 3.5,
                                ),
                                decoration: BoxDecoration(
                                  color: scheme.primary.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: scheme.primary.withValues(alpha: 0.35),
                                    width: 0.8,
                                  ),
                                ),
                                child: Text(
                                  '$currentTag  →  $nextTag',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: scheme.primary,
                                    fontWeight: FontWeight.w900,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (!_isDownloading &&
                            UserProfilePrefs.activeModalCloseMode.showTopX) ...[
                          const SizedBox(width: 8),
                          PopupTopCloseButton(
                            onTap: () => Navigator.of(context).pop(),
                          ),
                        ],
                      ],
                    ),
                    if (widget.release.publishedAt != null ||
                        widget.release.apkSizeBytes != null ||
                        widget.release.apkDownloadUrl != null) ...[
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          if (widget.release.publishedAt != null)
                            _buildMetaChip(
                              icon: Icons.calendar_today_rounded,
                              label: _formatDate(widget.release.publishedAt!),
                              scheme: scheme,
                              isDark: isDark,
                            ),
                          if (widget.release.apkSizeBytes != null)
                            _buildMetaChip(
                              icon: Icons.sd_storage_rounded,
                              label: _formatSize(widget.release.apkSizeBytes!),
                              scheme: scheme,
                              isDark: isDark,
                            ),
                          _buildMetaChip(
                            icon: Icons.android_rounded,
                            label: 'Android ARM64 OTA',
                            scheme: scheme,
                            isDark: isDark,
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Flexible(
                fit: FlexFit.loose,
                child: Container(
                  padding: const EdgeInsets.all(15),
                  decoration: BoxDecoration(
                    color: notesSurfaceBg,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: hairline, width: 0.9),
                  ),
                  child: SingleChildScrollView(
                    physics: const FloatingSheetScrollPhysics(
                      parent: AlwaysScrollableScrollPhysics(),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (widget.release.title.trim().isNotEmpty) ...[
                          Text(
                            widget.release.title.trim(),
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: scheme.primary,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 8),
                        ],
                        SimpleMarkdownBody(
                          key: const ValueKey<String>(
                            'ota-update-markdown-notes',
                          ),
                          data: widget.release.releaseNotes,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (_isDownloading) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: scheme.primary.withValues(alpha: 0.25),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(
                          value: _downloadProgress,
                          minHeight: 7,
                        ),
                      ),
                      if (_statusMessage != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          _statusMessage!,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: scheme.primary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ] else if (_statusMessage != null && _downloadFailed) ...[
                const SizedBox(height: 10),
                Text(
                  _statusMessage!,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: scheme.error,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
              if (!_isDownloading) ...[
                const SizedBox(height: 16),
                TactileBounce(
                  onTap: _startOtaUpdate,
                  child: Container(
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.primary,
                      borderRadius: BorderRadius.circular(18),
                      boxShadow: [
                        BoxShadow(
                          color: scheme.primary.withValues(alpha: 0.30),
                          blurRadius: 14,
                          offset: const Offset(0, 5),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          _downloadFailed
                              ? Icons.refresh_rounded
                              : Icons.download_rounded,
                          size: 18,
                          color: scheme.onPrimary,
                        ),
                        const SizedBox(width: 10),
                        Text(
                          uwu(
                            _downloadFailed
                                ? 'Újrapróbálás'
                                : 'Frissítés most',
                          ),
                          maxLines: 1,
                          style: TextStyle(
                            color: scheme.onPrimary,
                            fontWeight: FontWeight.w900,
                            fontSize: 14.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        onPressed: () => Navigator.of(context).pop(),
                        child: Text(uwu('Később')),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        onPressed: () =>
                            _openFallbackUrl(widget.release.htmlUrl),
                        icon: const Icon(Icons.open_in_new_rounded, size: 15),
                        label: Text(uwu('GitHub')),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
