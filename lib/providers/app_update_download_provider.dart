import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:open_filex/open_filex.dart';
import '../services/download/background_download_service.dart';
import '../services/update/app_update_download_service.dart';
import '../services/update/update_service.dart';

final appUpdateDownloadServiceProvider = Provider<AppUpdateDownloadService>((ref) {
  return AppUpdateDownloadService();
});

class AppUpdateDownloadNotifier extends StateNotifier<AppUpdateDownloadState> {
  final AppUpdateDownloadService _service;
  final BackgroundDownloadService _bgService;
  static const String _bgTaskId = 'app_update_apk';

  AppUpdateDownloadNotifier(this._service, this._bgService)
      : super(const AppUpdateDownloadState());

  /// Starts verified in-app downloading of the compatible versioned release APK.
  Future<void> startDownload({
    required String version,
    String? explicitUrl,
  }) async {
    final cleanVer = version.replaceAll('v', '').trim();
    final initialFileName = AppUpdateDownloadService.getCompatibleApkFileName(cleanVer);

    state = state.copyWith(
      status: UpdateDownloadStatus.downloading,
      progress: 0.0,
      downloadedBytes: 0,
      totalBytes: 0,
      version: cleanVer,
      fileName: initialFileName,
      errorMessage: null,
      sha256Verified: false,
    );

    await _bgService.registerTask(
      id: _bgTaskId,
      title: 'Downloading ani-mobile v$cleanVer',
      body: 'Starting APK update download...',
      progress: 0,
    );

    try {
      final result = await _service.downloadVerifiedApk(
        repo: UpdateService.githubRepo,
        version: cleanVer,
        explicitUrl: explicitUrl,
        onProgress: (received, total) {
          if (total > 0) {
            final ratio = (received / total).clamp(0.0, 1.0);
            final pct = (ratio * 100).toInt();
            state = state.copyWith(
              progress: ratio,
              downloadedBytes: received,
              totalBytes: total,
            );
            _bgService.updateTask(
              id: _bgTaskId,
              title: 'Downloading ani-mobile v$cleanVer',
              body: '$initialFileName • $pct%',
              progress: pct,
            );
          }
        },
      );

      state = state.copyWith(
        status: UpdateDownloadStatus.completed,
        progress: 1.0,
        apkPath: result.path,
        fileName: result.fileName,
        sha256Verified: result.sha256Verified,
      );
    } catch (e) {
      if (e.toString().contains('Cancelled')) {
        state = const AppUpdateDownloadState(status: UpdateDownloadStatus.idle);
      } else {
        state = state.copyWith(
          status: UpdateDownloadStatus.failed,
          errorMessage: e.toString().replaceFirst('Exception: ', ''),
        );
      }
    } finally {
      await _bgService.unregisterTask(_bgTaskId);
    }
  }

  /// Cancels any active download
  void cancelDownload() {
    _service.cancelDownload();
    _bgService.unregisterTask(_bgTaskId);
    state = const AppUpdateDownloadState(status: UpdateDownloadStatus.idle);
  }

  /// Inspects signing certificates before invoking the package installer
  Future<ApkInstallPrecheck> inspectBeforeInstall() async {
    if (state.apkPath == null) {
      return const ApkInstallPrecheck(apkParsed: false, signatureMatches: false);
    }
    return _service.inspectApkBeforeInstall(state.apkPath!);
  }

  /// Copies the downloaded APK to root `Downloads/` for easy 1-tap access after uninstalling
  Future<String?> copyToPublicDownloads() async {
    if (state.apkPath == null || state.fileName == null) return null;
    return _service.copyApkToPublicDownloads(state.apkPath!, state.fileName!);
  }

  /// Triggers Android's native uninstall confirmation prompt for this app
  Future<bool> requestUninstall() async {
    return _service.requestAppUninstall();
  }

  /// Launches the system package installer for the downloaded APK
  Future<OpenResult> installApk() async {
    if (state.apkPath == null) {
      return OpenResult(
        type: ResultType.fileNotFound,
        message: 'No downloaded APK available to install.',
      );
    }

    return await _service.installApk(state.apkPath!);
  }

  /// Resets state and dismisses current update banner
  void clear() {
    state = const AppUpdateDownloadState(status: UpdateDownloadStatus.idle);
  }
}

final appUpdateDownloadProvider =
    StateNotifierProvider<AppUpdateDownloadNotifier, AppUpdateDownloadState>((ref) {
  final service = ref.watch(appUpdateDownloadServiceProvider);
  return AppUpdateDownloadNotifier(service, BackgroundDownloadService());
});
