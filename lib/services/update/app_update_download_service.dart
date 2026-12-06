import 'dart:ffi';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

enum UpdateDownloadStatus {
  idle,
  downloading,
  completed,
  failed,
}

/// Result of inspecting a downloaded APK natively via Android PackageManager before installation.
class ApkInstallPrecheck {
  final bool apkParsed;
  final bool signatureMatches;
  final String apkVersionName;
  final String installedVersionName;

  const ApkInstallPrecheck({
    required this.apkParsed,
    required this.signatureMatches,
    this.apkVersionName = '',
    this.installedVersionName = '',
  });
}

/// State tracking an in-app APK update download and local installation.
class AppUpdateDownloadState {
  final UpdateDownloadStatus status;
  final double progress; // 0.0 to 1.0
  final int downloadedBytes;
  final int totalBytes;
  final String? apkPath;
  final String? version;
  final String? fileName;
  final String? errorMessage;
  final bool sha256Verified;

  const AppUpdateDownloadState({
    this.status = UpdateDownloadStatus.idle,
    this.progress = 0.0,
    this.downloadedBytes = 0,
    this.totalBytes = 0,
    this.apkPath,
    this.version,
    this.fileName,
    this.errorMessage,
    this.sha256Verified = false,
  });

  bool get isDownloading => status == UpdateDownloadStatus.downloading;
  bool get isCompleted => status == UpdateDownloadStatus.completed;
  bool get isFailed => status == UpdateDownloadStatus.failed;

  String get formattedProgress => '${(progress * 100).toInt()}%';

  String get formattedDownloadedSize {
    if (totalBytes > 0) {
      final dlMb = (downloadedBytes / (1024 * 1024)).toStringAsFixed(1);
      final totMb = (totalBytes / (1024 * 1024)).toStringAsFixed(1);
      return '$dlMb MB / $totMb MB';
    }
    if (downloadedBytes > 0) {
      return '${(downloadedBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '';
  }

  AppUpdateDownloadState copyWith({
    UpdateDownloadStatus? status,
    double? progress,
    int? downloadedBytes,
    int? totalBytes,
    String? apkPath,
    String? version,
    String? fileName,
    String? errorMessage,
    bool? sha256Verified,
  }) {
    return AppUpdateDownloadState(
      status: status ?? this.status,
      progress: progress ?? this.progress,
      downloadedBytes: downloadedBytes ?? this.downloadedBytes,
      totalBytes: totalBytes ?? this.totalBytes,
      apkPath: apkPath ?? this.apkPath,
      version: version ?? this.version,
      fileName: fileName ?? this.fileName,
      errorMessage: errorMessage ?? this.errorMessage,
      sha256Verified: sha256Verified ?? this.sha256Verified,
    );
  }
}

/// Service that resolves compatible versioned APK binaries for the current device ABI,
/// verifies integrity via SHA-256 / exact byte size, downloads atomically via `.tmp`,
/// cleans up stale update APKs, checks signing certificates before install, and
/// invokes the Android Package Installer.
class AppUpdateDownloadService {
  static const MethodChannel _updaterChannel =
      MethodChannel('com.animobile.ani_mobile/app_updater');

  final Dio _dio;
  CancelToken? _cancelToken;
  final Future<String?> Function(String filePath)? _customSha256Computer;

  AppUpdateDownloadService({
    Dio? customDio,
    Future<String?> Function(String filePath)? customSha256Computer,
  })  : _dio = customDio ?? Dio(),
        _customSha256Computer = customSha256Computer;

  /// Returns the current Android ABI suffix (e.g. `arm64-v8a`), or null for universal/non-Android.
  static String? getCurrentAndroidAbi() {
    if (!Platform.isAndroid) return null;
    try {
      final abi = Abi.current();
      switch (abi) {
        case Abi.androidArm64:
          return 'arm64-v8a';
        case Abi.androidArm:
          return 'armeabi-v7a';
        case Abi.androidX64:
          return 'x86_64';
        default:
          return null;
      }
    } catch (_) {
      return null;
    }
  }

  /// Resolves the versioned APK file name for the current device architecture.
  /// Always includes the version number so cached APKs from prior releases never collide.
  static String getCompatibleApkFileName(String version, {String? abiOverride}) {
    final cleanVer = version.replaceAll('v', '').trim();
    final abi = abiOverride ?? getCurrentAndroidAbi();
    if (abi != null && abi.isNotEmpty) {
      return 'ani_mobile-v$cleanVer-$abi.apk';
    }
    return 'ani_mobile-v$cleanVer.apk';
  }

  /// Builds the primary direct download URL for the target versioned binary on GitHub Releases.
  static String getDownloadUrl({
    required String repo,
    required String version,
    String? fileName,
  }) {
    final cleanVer = version.replaceAll('v', '').trim();
    final name = fileName ?? getCompatibleApkFileName(cleanVer);
    return 'https://github.com/$repo/releases/download/v$cleanVer/$name';
  }

  /// Builds ordered candidate download URLs:
  /// 1. Versioned ABI APK (`ani_mobile-vX.Y.Z-<abi>.apk`)
  /// 2. Legacy ABI APK (`app-<abi>-release.apk`, backward compatibility for older releases)
  /// 3. Universal APK (`ani_mobile-vX.Y.Z.apk`)
  static List<({String url, String remoteAssetName})> getCandidateDownloadUrls({
    required String repo,
    required String version,
    String? explicitUrl,
    String? abiOverride,
  }) {
    final cleanVer = version.replaceAll('v', '').trim();
    final base = 'https://github.com/$repo/releases/download/v$cleanVer';
    final abi = abiOverride ?? getCurrentAndroidAbi();
    final candidates = <({String url, String remoteAssetName})>[];

    if (explicitUrl != null && explicitUrl.isNotEmpty && explicitUrl.endsWith('.apk')) {
      final name = Uri.tryParse(explicitUrl)?.pathSegments.last ?? getCompatibleApkFileName(cleanVer, abiOverride: abi);
      candidates.add((url: explicitUrl, remoteAssetName: name));
    }

    if (abi != null && abi.isNotEmpty) {
      final versionedAbiName = 'ani_mobile-v$cleanVer-$abi.apk';
      candidates.add((url: '$base/$versionedAbiName', remoteAssetName: versionedAbiName));

      final legacyAbiName = 'app-$abi-release.apk';
      candidates.add((url: '$base/$legacyAbiName', remoteAssetName: legacyAbiName));
    }

    final universalName = 'ani_mobile-v$cleanVer.apk';
    candidates.add((url: '$base/$universalName', remoteAssetName: universalName));

    // Deduplicate while preserving priority order
    final seen = <String>{};
    return candidates.where((c) => seen.add(c.url)).toList();
  }

  /// Parses standard `sha256sum` output (`<64-hex>  <filename>`).
  static Map<String, String> parseSha256Sums(String content) {
    final map = <String, String>{};
    for (final rawLine in content.split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      final match = RegExp(r'^([a-fA-F0-9]{64})\s+\*?(.+)$').firstMatch(line);
      if (match != null) {
        final hash = match.group(1)!.toLowerCase();
        final file = match.group(2)!.trim();
        map[file] = hash;
      }
    }
    return map;
  }

  /// Reads the real installed versionName from Android PackageManager (falls back cleanly off-Android).
  static Future<String> getInstalledAppVersion({required String fallback}) async {
    if (!Platform.isAndroid) return fallback;
    try {
      final res = await _updaterChannel.invokeMapMethod<String, dynamic>('getAppVersion');
      final ver = (res?['versionName'] as String? ?? '').replaceAll('v', '').trim();
      if (ver.isNotEmpty) {
        return ver;
      }
    } catch (e) {
      print('getInstalledAppVersion note: $e');
    }
    return fallback;
  }

  /// Computes the lowercase SHA-256 hex digest of a local file.
  Future<String?> computeFileSha256(String filePath) async {
    if (_customSha256Computer != null) {
      return _customSha256Computer(filePath);
    }
    if (Platform.isAndroid) {
      try {
        final hash = await _updaterChannel.invokeMethod<String>(
          'computeSha256',
          {'filePath': filePath},
        );
        return hash?.toLowerCase();
      } catch (e) {
        print('Native computeSha256 note: $e');
      }
    } else if (Platform.isLinux || Platform.isMacOS) {
      try {
        final res = await Process.run('sha256sum', [filePath]);
        if (res.exitCode == 0) {
          final out = (res.stdout as String).trim();
          if (out.length >= 64) {
            return out.substring(0, 64).toLowerCase();
          }
        }
      } catch (_) {}
    }
    return null;
  }

  /// Fetches `SHA256SUMS.txt` attached to a GitHub release, returning an empty map if unavailable.
  Future<Map<String, String>> fetchReleaseChecksums({
    required String repo,
    required String version,
  }) async {
    final cleanVer = version.replaceAll('v', '').trim();
    final url = 'https://github.com/$repo/releases/download/v$cleanVer/SHA256SUMS.txt';
    try {
      final resp = await _dio.get<String>(
        url,
        options: Options(
          responseType: ResponseType.plain,
          receiveTimeout: const Duration(seconds: 6),
          sendTimeout: const Duration(seconds: 6),
          validateStatus: (status) => status != null && status < 500,
        ),
      );
      if (resp.statusCode == 200 && resp.data != null) {
        return parseSha256Sums(resp.data!);
      }
    } catch (_) {}
    return const {};
  }

  /// Fetches exact expected byte length of a remote APK URL via HTTP HEAD.
  Future<int?> fetchRemoteContentLength(String url) async {
    try {
      final resp = await _dio.head<dynamic>(
        url,
        options: Options(
          receiveTimeout: const Duration(seconds: 6),
          sendTimeout: const Duration(seconds: 6),
          followRedirects: true,
          validateStatus: (status) => status != null && status < 400,
        ),
      );
      final headerVal = resp.headers.value(Headers.contentLengthHeader);
      final parsed = int.tryParse(headerVal ?? '');
      if (parsed != null && parsed > 0) return parsed;
    } catch (_) {}
    return null;
  }

  /// Returns the persistent directory where update APKs are stored.
  Future<Directory> getUpdateStorageDirectory() async {
    Directory? baseDir;
    if (Platform.isAndroid) {
      final publicDownload = Directory('/storage/emulated/0/Download/ani_mobile/updates');
      try {
        if (!publicDownload.existsSync()) {
          publicDownload.createSync(recursive: true);
        }
        return publicDownload;
      } catch (_) {}
    }

    baseDir ??= await getApplicationDocumentsDirectory();
    final updateDir = Directory('${baseDir.path}/ani_mobile/updates');
    if (!updateDir.existsSync()) {
      updateDir.createSync(recursive: true);
    }
    return updateDir;
  }

  /// Removes stale cached `.apk` and `.tmp` files from `updates/` (including legacy unversioned APKs).
  Future<void> cleanupOldUpdateApks({String? keepFileName, Directory? overrideDir}) async {
    try {
      final dir = overrideDir ?? await getUpdateStorageDirectory();
      if (!dir.existsSync()) return;
      for (final entity in dir.listSync()) {
        if (entity is File) {
          final name = entity.uri.pathSegments.last;
          if ((name.endsWith('.apk') || name.endsWith('.apk.tmp')) && name != keepFileName) {
            try {
              entity.deleteSync();
            } catch (_) {}
          }
        }
      }
    } catch (e) {
      print('cleanupOldUpdateApks note: $e');
    }
  }

  /// Verifies whether a cached local APK matches the expected version, SHA-256 hash, or exact remote size.
  Future<({bool valid, bool sha256Verified})> _verifyCachedApk({
    required File localFile,
    required String expectedVersion,
    required String candidateUrl,
    required String? expectedSha256,
  }) async {
    if (!localFile.existsSync()) return (valid: false, sha256Verified: false);
    final localLen = localFile.lengthSync();
    if (localLen < 1024 * 1024) return (valid: false, sha256Verified: false);

    // 1. On Android, verify the APK archive actually parses and embeds the expected versionName
    if (Platform.isAndroid) {
      final precheck = await inspectApkBeforeInstall(localFile.path);
      if (!precheck.apkParsed) {
        return (valid: false, sha256Verified: false);
      }
      final embeddedVer = precheck.apkVersionName.replaceAll('v', '').trim();
      final cleanExpected = expectedVersion.replaceAll('v', '').trim();
      if (embeddedVer.isNotEmpty && embeddedVer != cleanExpected) {
        return (valid: false, sha256Verified: false);
      }
    }

    // 2. Strongest check: SHA-256 verification against release SHA256SUMS.txt
    if (expectedSha256 != null && expectedSha256.isNotEmpty) {
      final actualHash = await computeFileSha256(localFile.path);
      if (actualHash != null) {
        return (valid: actualHash == expectedSha256.toLowerCase(), sha256Verified: actualHash == expectedSha256.toLowerCase());
      }
    }

    // 3. Fallback verification: exact remote Content-Length check via HTTP HEAD
    final remoteLength = await fetchRemoteContentLength(candidateUrl);
    if (remoteLength != null) {
      return (valid: localLen == remoteLength, sha256Verified: false);
    }

    // If neither SHA-256 nor remote length could be confirmed, do not blindly trust a stale file
    return (valid: false, sha256Verified: false);
  }

  /// Downloads the compatible versioned APK atomically via `.tmp`, verifying exact byte count
  /// and SHA-256 checksum (when available) before replacing the target file.
  Future<({String path, String fileName, bool sha256Verified})> downloadVerifiedApk({
    required String repo,
    required String version,
    String? explicitUrl,
    Directory? overrideStorageDir,
    String? abiOverride,
    required void Function(int received, int total) onProgress,
  }) async {
    final cleanVer = version.replaceAll('v', '').trim();
    final targetDir = overrideStorageDir ?? await getUpdateStorageDirectory();
    final localFileName = getCompatibleApkFileName(cleanVer, abiOverride: abiOverride);
    final targetPath = '${targetDir.path}/$localFileName';
    final targetFile = File(targetPath);
    final tempFile = File('$targetPath.tmp');

    // Fetch SHA256SUMS.txt once (fast & optional)
    final checksums = await fetchReleaseChecksums(repo: repo, version: cleanVer);
    final candidates = getCandidateDownloadUrls(
      repo: repo,
      version: cleanVer,
      explicitUrl: explicitUrl,
      abiOverride: abiOverride,
    );

    // Check if an already-cached versioned APK passes strict integrity verification
    if (targetFile.existsSync()) {
      final primaryCandidate = candidates.first;
      final expectedHash = checksums[primaryCandidate.remoteAssetName] ?? checksums[localFileName];
      final check = await _verifyCachedApk(
        localFile: targetFile,
        expectedVersion: cleanVer,
        candidateUrl: primaryCandidate.url,
        expectedSha256: expectedHash,
      );
      if (check.valid) {
        final len = targetFile.lengthSync();
        onProgress(len, len);
        await cleanupOldUpdateApks(keepFileName: localFileName, overrideDir: targetDir);
        return (path: targetPath, fileName: localFileName, sha256Verified: check.sha256Verified);
      } else {
        // Delete stale or mismatched file so we always download fresh
        try {
          targetFile.deleteSync();
        } catch (_) {}
      }
    }

    // Clean any old leftover APKs & partial temp files before downloading the new version
    await cleanupOldUpdateApks(overrideDir: targetDir);
    _cancelToken = CancelToken();

    Object? lastError;
    for (final candidate in candidates) {
      if (_cancelToken!.isCancelled) break;
      if (tempFile.existsSync()) {
        try {
          tempFile.deleteSync();
        } catch (_) {}
      }

      int reportedTotal = 0;
      try {
        await _dio.download(
          candidate.url,
          tempFile.path,
          cancelToken: _cancelToken,
          deleteOnError: true,
          onReceiveProgress: (received, total) {
            if (total > 0) reportedTotal = total;
            onProgress(received, total);
          },
        );

        if (!tempFile.existsSync() || tempFile.lengthSync() == 0) {
          throw Exception('Downloaded APK file is empty.');
        }

        // Exact byte-size verification if server reported Content-Length
        final actualLen = tempFile.lengthSync();
        if (reportedTotal > 0 && actualLen != reportedTotal) {
          tempFile.deleteSync();
          throw Exception(
            'Incomplete download ($actualLen of $reportedTotal bytes). Please retry.',
          );
        }

        // SHA-256 verification when SHA256SUMS.txt provides a hash for this asset
        var verifiedHash = false;
        final expectedHash = checksums[candidate.remoteAssetName];
        if (expectedHash != null && expectedHash.isNotEmpty) {
          final actualHash = await computeFileSha256(tempFile.path);
          if (actualHash != null) {
            if (actualHash != expectedHash.toLowerCase()) {
              tempFile.deleteSync();
              throw Exception('APK checksum verification failed (SHA-256 mismatch).');
            }
            verifiedHash = true;
          }
        }

        // Atomic move: .tmp -> final versioned .apk
        if (targetFile.existsSync()) {
          targetFile.deleteSync();
        }
        tempFile.renameSync(targetFile.path);

        return (
          path: targetFile.path,
          fileName: localFileName,
          sha256Verified: verifiedHash,
        );
      } catch (e) {
        if (e is DioException && CancelToken.isCancel(e)) {
          if (tempFile.existsSync()) {
            try {
              tempFile.deleteSync();
            } catch (_) {}
          }
          rethrow;
        }
        lastError = e;
        // On HTTP 404, try next candidate (e.g., legacy ABI filename or universal APK)
        if (e is DioException && e.response?.statusCode == 404) {
          continue;
        }
        rethrow;
      }
    }

    throw lastError ?? Exception('Could not download APK for v$cleanVer.');
  }

  /// Cancels an in-progress download
  void cancelDownload() {
    _cancelToken?.cancel('Cancelled by user');
  }

  /// Inspects the downloaded APK's signing certificate against the currently installed app.
  Future<ApkInstallPrecheck> inspectApkBeforeInstall(String apkPath) async {
    if (!Platform.isAndroid) {
      return const ApkInstallPrecheck(apkParsed: true, signatureMatches: true);
    }
    try {
      final res = await _updaterChannel.invokeMapMethod<String, dynamic>(
        'checkApkSignatureMatch',
        {'apkPath': apkPath},
      );
      if (res != null) {
        return ApkInstallPrecheck(
          apkParsed: res['apkParsed'] as bool? ?? false,
          signatureMatches: res['matches'] as bool? ?? false,
          apkVersionName: res['apkVersionName'] as String? ?? '',
          installedVersionName: res['installedVersionName'] as String? ?? '',
        );
      }
    } catch (e) {
      print('inspectApkBeforeInstall note: $e');
    }
    return const ApkInstallPrecheck(apkParsed: true, signatureMatches: true);
  }

  /// Copies the downloaded APK to the top-level public `Downloads/` folder so
  /// non-technical users can tap it immediately in their Files app after uninstalling.
  Future<String?> copyApkToPublicDownloads(String sourcePath, String fileName) async {
    try {
      final src = File(sourcePath);
      if (!src.existsSync()) return null;

      if (Platform.isAndroid) {
        final rootDownloads = Directory('/storage/emulated/0/Download');
        if (rootDownloads.existsSync()) {
          final destPath = '${rootDownloads.path}/$fileName';
          if (src.path != destPath) {
            await src.copy(destPath);
          }
          return destPath;
        }
      }
      return sourcePath;
    } catch (e) {
      print('copyApkToPublicDownloads note: $e');
      return sourcePath;
    }
  }

  /// Triggers Android's native uninstall confirmation prompt for the current app.
  Future<bool> requestAppUninstall() async {
    if (!Platform.isAndroid) return false;
    try {
      final res = await _updaterChannel.invokeMethod<bool>('requestUninstall');
      return res ?? false;
    } catch (e) {
      print('requestAppUninstall note: $e');
      return false;
    }
  }

  /// Launches the Android Package Installer using open_filex.
  Future<OpenResult> installApk(String apkPath) async {
    final file = File(apkPath);
    if (!file.existsSync()) {
      return OpenResult(
        type: ResultType.fileNotFound,
        message: 'APK file not found on disk at $apkPath',
      );
    }

    return await OpenFilex.open(
      apkPath,
      type: 'application/vnd.android.package-archive',
    );
  }
}
