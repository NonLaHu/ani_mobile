import 'dart:convert';
import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/anime.dart';
import '../models/download_task.dart';
import '../models/episode.dart';
import '../models/video_source.dart';
import '../services/download/background_download_service.dart';
import '../services/download/download_service.dart';
import '../services/notification/notification_service.dart';
import 'scraper_provider.dart';

final downloadServiceProvider = Provider<DownloadService>((ref) {
  return DownloadService();
});

final notificationServiceProvider = Provider<NotificationService>((ref) {
  return NotificationService();
});

final backgroundDownloadServiceProvider = Provider<BackgroundDownloadService>((ref) {
  return BackgroundDownloadService();
});

/// Combined state holding both live active download tasks and physical files detected on disk
class DownloadState {
  final Map<String, DownloadTask> tasks;
  final List<DiskVideoFile> diskFiles;
  final bool isScanning;

  const DownloadState({
    this.tasks = const {},
    this.diskFiles = const [],
    this.isScanning = false,
  });

  int get activeDownloadCount =>
      tasks.values.where((t) => t.isDownloading || t.isPaused).length;

  static String normalizeTitle(String t) {
    return t.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
  }

  DownloadTask? getTask(
    String episodeId, {
    String? animeTitle,
    int? episodeNumber,
    bool? isDub,
  }) {
    final task = tasks[episodeId];
    if (task != null) return task;

    if (animeTitle != null && episodeNumber != null) {
      final normSearch = normalizeTitle(animeTitle);
      for (final df in diskFiles) {
        if (df.episodeNumber == episodeNumber &&
            (isDub == null || df.isDub == isDub) &&
            normalizeTitle(df.animeTitle) == normSearch &&
            df.file.existsSync() &&
            df.file.lengthSync() > 0) {
          return DownloadTask(
            id: episodeId,
            anime: Anime(
              id: normSearch,
              title: df.animeTitle,
              coverImage: '',
              synopsis: 'Offline Download',
            ),
            episode: Episode(
              id: episodeId,
              animeId: normSearch,
              number: df.episodeNumber,
              title: 'Episode ${df.episodeNumber}',
              isDub: df.isDub,
            ),
            source: VideoSource(
              url: df.file.path,
              quality: 'Offline',
              isHls: false,
              serverName: 'Local Storage',
            ),
            status: DownloadStatus.completed,
            progress: 1.0,
            filePath: df.file.path,
            createdAt: df.modifiedAt,
          );
        }
      }
    }
    return null;
  }

  DownloadTask? operator [](String episodeId) => tasks[episodeId];

  bool isDownloaded(
    String episodeId, {
    String? animeTitle,
    int? episodeNumber,
    bool? isDub,
  }) {
    // 1. Check exact tracked task in state
    final task = tasks[episodeId];
    if (task != null && task.isCompleted && task.filePath != null) {
      final f = File(task.filePath!);
      if (f.existsSync() && f.lengthSync() > 0) {
        return true;
      }
    }

    // 2. Match verified files on disk strictly by anime title and episode number
    if (animeTitle != null && episodeNumber != null) {
      final normSearch = normalizeTitle(animeTitle);
      for (final df in diskFiles) {
        if (df.episodeNumber == episodeNumber &&
            (isDub == null || df.isDub == isDub) &&
            normalizeTitle(df.animeTitle) == normSearch &&
            df.file.existsSync() &&
            df.file.lengthSync() > 0) {
          return true;
        }
      }
    }

    return false;
  }

  bool isDownloading(String episodeId) {
    final task = tasks[episodeId];
    return task != null && task.isDownloading;
  }

  bool isPaused(String episodeId) {
    final task = tasks[episodeId];
    return task != null && task.isPaused;
  }

  DownloadState copyWith({
    Map<String, DownloadTask>? tasks,
    List<DiskVideoFile>? diskFiles,
    bool? isScanning,
  }) {
    return DownloadState(
      tasks: tasks ?? this.tasks,
      diskFiles: diskFiles ?? this.diskFiles,
      isScanning: isScanning ?? this.isScanning,
    );
  }
}

class DownloadNotifier extends StateNotifier<DownloadState> {
  final Ref ref;
  static const String _storageKey = 'ani_mobile_downloads_v1';
  DateTime _lastNotifTime = DateTime.fromMillisecondsSinceEpoch(0);

  DownloadNotifier(this.ref) : super(const DownloadState()) {
    _init();
  }

  Future<void> _init() async {
    await _loadFromStorage();
    await rescanDiskFiles();
  }

  Future<void> _loadFromStorage() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_storageKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        final map = <String, DownloadTask>{};
        for (final entry in decoded.entries) {
          final task = DownloadTask.fromJson(entry.value as Map<String, dynamic>);
          if (task.isCompleted && task.filePath != null && File(task.filePath!).existsSync()) {
            map[entry.key] = task;
          } else if (task.isPaused || task.isDownloading) {
            // Restore interrupted or paused downloads as resumable paused tasks
            map[entry.key] = task.copyWith(status: DownloadStatus.paused);
          }
        }
        state = state.copyWith(tasks: map);
      }
    } catch (e) {
      print('Error loading downloads from storage: $e');
    }
  }

  Future<void> _persistToStorage() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedMap = <String, dynamic>{};
      for (final entry in state.tasks.entries) {
        final task = entry.value;
        if (task.isCompleted || task.isPaused || task.isDownloading) {
          savedMap[entry.key] = task.toJson();
        }
      }
      await prefs.setString(_storageKey, jsonEncode(savedMap));
    } catch (e) {
      print('Error saving downloads to storage: $e');
    }
  }

  /// Scans the physical download folder on disk for all video files
  Future<void> rescanDiskFiles() async {
    state = state.copyWith(isScanning: true);
    try {
      final service = ref.read(downloadServiceProvider);
      final files = await service.scanDownloadedFiles();
      state = state.copyWith(diskFiles: files, isScanning: false);
    } catch (e) {
      print('Rescan disk files error: $e');
      state = state.copyWith(isScanning: false);
    }
  }

  DownloadTask? getTask(
    String episodeId, {
    String? animeTitle,
    int? episodeNumber,
    bool? isDub,
  }) =>
      state.getTask(
        episodeId,
        animeTitle: animeTitle,
        episodeNumber: episodeNumber,
        isDub: isDub,
      );

  bool isDownloaded(
    String episodeId, {
    String? animeTitle,
    int? episodeNumber,
    bool? isDub,
  }) =>
      state.isDownloaded(
        episodeId,
        animeTitle: animeTitle,
        episodeNumber: episodeNumber,
        isDub: isDub,
      );

  bool isDownloading(String episodeId) => state.isDownloading(episodeId);

  bool isPaused(String episodeId) => state.isPaused(episodeId);

  /// Starts downloading an episode stream with optional preselected resolution and subtitle
  Future<void> startDownload({
    required Anime anime,
    required Episode episode,
    VideoSource? preselectedSource,
    String? preselectedSubtitleUrl,
  }) async {
    final episodeId = episode.id;
    if (isDownloading(episodeId)) return;

    final downloadService = ref.read(downloadServiceProvider);
    final notifService = ref.read(notificationServiceProvider);
    final bgService = ref.read(backgroundDownloadServiceProvider);
    final bgTaskId = 'ep_${anime.id}_$episodeId';

    // Request permissions only when user initiates a download
    final hasPermission = await downloadService.requestDownloadPermission();
    if (!hasPermission) {
      print('Download storage permission was denied.');
      return;
    }

    // Notification tracking ID based on hash
    final notifId = episode.id.hashCode.abs() % 100000;

    try {
      // Promote Android process to Foreground Service immediately so stream resolution + transfer stays alive
      await bgService.registerTask(
        id: bgTaskId,
        title: 'Downloading ${anime.title}',
        body: 'Episode ${episode.number} (${episode.isDub ? "Dub" : "Sub"}) - Starting...',
        progress: 0,
      );

      // Step 1: Resolve stream source and subtitle track
      VideoSource source = preselectedSource ??
          const VideoSource(
            url: '',
            quality: 'Auto',
          );
      String? subtitleUrl = preselectedSubtitleUrl;

      // If source or subtitle URL is missing, query scraper
      if (source.url.isEmpty || (subtitleUrl == null && !episode.isDub)) {
        try {
          final scraper = ref.read(scraperServiceProvider);
          final bundle = await scraper.getStreamSources(episode.id, dub: episode.isDub);
          if (source.url.isEmpty && bundle.sources.isNotEmpty) {
            source = bundle.getPreferredSource('1080p') ?? bundle.sources.first;
          }
          if (subtitleUrl == null && bundle.subtitles.isNotEmpty) {
            final engSub = bundle.subtitles.firstWhere(
              (s) => s.label.toLowerCase().contains('eng'),
              orElse: () => bundle.subtitles.first,
            );
            subtitleUrl = engSub.url;
          }
        } catch (e) {
          print('Download stream/subtitle resolution note: $e');
        }
      }

      if (source.url.isEmpty) {
        throw Exception('No stream sources found for download');
      }

      final task = DownloadTask(
        id: '${anime.id}_${episode.id}',
        anime: anime,
        episode: episode,
        source: source,
        status: DownloadStatus.downloading,
        progress: 0.0,
        createdAt: DateTime.now(),
      );

      state = state.copyWith(tasks: {...state.tasks, episodeId: task});
      await _persistToStorage();

      // Show initial notification (Android foreground service already owns ongoing progress notification)
      if (!bgService.isAndroidSupported) {
        notifService.showDownloadProgress(
          id: notifId,
          title: 'Downloading ${anime.title}',
          body: 'Episode ${episode.number} (${episode.isDub ? "Dub" : "Sub"}) - 0%',
          progressPercent: 0,
        );
      }

      final downloadedFile = await downloadService.downloadEpisode(
        anime: anime,
        episode: episode,
        source: source,
        subtitleUrl: subtitleUrl,
        onProgress: (progress, downloadedBytes, totalBytes) {
          final current = state.tasks[episodeId];
          if (current != null && current.status == DownloadStatus.downloading) {
            state = state.copyWith(
              tasks: {
                ...state.tasks,
                episodeId: current.copyWith(
                  progress: progress,
                  downloadedBytes: downloadedBytes,
                  totalBytes: totalBytes,
                ),
              },
            );

            final pct = (progress * 100).toInt();
            bgService.updateTask(
              id: bgTaskId,
              title: 'Downloading ${anime.title}',
              body: 'Episode ${episode.number} (${episode.isDub ? "Dub" : "Sub"}) - $pct%',
              progress: pct,
            );

            // On non-Android platforms, update local notification throttled every 2 seconds
            if (!bgService.isAndroidSupported) {
              final now = DateTime.now();
              if (now.difference(_lastNotifTime).inSeconds >= 2) {
                _lastNotifTime = now;
                notifService.showDownloadProgress(
                  id: notifId,
                  title: 'Downloading ${anime.title}',
                  body: 'Episode ${episode.number}: $pct%',
                  progressPercent: pct,
                );
              }
            }
          }
        },
      );

      final completedTask = task.copyWith(
        status: DownloadStatus.completed,
        progress: 1.0,
        filePath: downloadedFile.path,
        downloadedBytes: downloadedFile.lengthSync(),
        totalBytes: downloadedFile.lengthSync(),
      );

      state = state.copyWith(
        tasks: {...state.tasks, episodeId: completedTask},
      );
      await _persistToStorage();
      await rescanDiskFiles();

      // Show completion notification
      notifService.showDownloadCompleted(
        id: notifId,
        title: 'Download Complete!',
        body: '${anime.title} Episode ${episode.number} is ready for offline playback.',
      );
    } on DownloadPausedException {
      final current = state.tasks[episodeId];
      if (current != null) {
        state = state.copyWith(
          tasks: {
            ...state.tasks,
            episodeId: current.copyWith(
              status: DownloadStatus.paused,
            ),
          },
        );
        await _persistToStorage();
      }
      notifService.cancel(notifId);
    } catch (e) {
      print('Download error for episode $episodeId: $e');
      final current = state.tasks[episodeId];
      if (current != null) {
        state = state.copyWith(
          tasks: {
            ...state.tasks,
            episodeId: current.copyWith(
              status: DownloadStatus.failed,
              errorMessage: e.toString(),
            ),
          },
        );
      }
    } finally {
      await bgService.unregisterTask(bgTaskId);
    }
  }

  /// Pauses an active download midway
  void pauseDownload(String episodeId) {
    final current = state.tasks[episodeId];
    if (current == null) return;

    ref.read(downloadServiceProvider).pauseDownload(current.id);
    ref.read(notificationServiceProvider).cancel(episodeId.hashCode.abs() % 100000);
    ref.read(backgroundDownloadServiceProvider).unregisterTask('ep_${current.anime.id}_$episodeId');

    state = state.copyWith(
      tasks: {
        ...state.tasks,
        episodeId: current.copyWith(status: DownloadStatus.paused),
      },
    );
    _persistToStorage();
  }

  /// Resumes a paused or stopped download task
  Future<void> resumeDownload(String episodeId) async {
    final current = state.tasks[episodeId];
    if (current == null) return;
    await startDownload(
      anime: current.anime,
      episode: current.episode,
      preselectedSource: current.source,
    );
  }

  /// Cancels an in-flight download
  void cancelDownload(String episodeId) {
    final current = state.tasks[episodeId];
    if (current == null) return;

    ref.read(downloadServiceProvider).cancelDownload(current.id);
    ref.read(notificationServiceProvider).cancel(episodeId.hashCode.abs() % 100000);
    ref.read(backgroundDownloadServiceProvider).unregisterTask('ep_${current.anime.id}_$episodeId');

    final newTasks = Map<String, DownloadTask>.from(state.tasks)..remove(episodeId);
    state = state.copyWith(tasks: newTasks);
    _persistToStorage();
  }

  /// Deletes a downloaded video file from disk
  Future<void> deleteDownload(String episodeId) async {
    final current = state.tasks[episodeId];
    if (current != null && current.filePath != null) {
      try {
        final f = File(current.filePath!);
        if (f.existsSync()) f.deleteSync();
        final vtt = File('${current.filePath!.replaceAll('.mp4', '')}.vtt');
        if (vtt.existsSync()) vtt.deleteSync();
        final tmp = File('${current.filePath!}.tmp');
        if (tmp.existsSync()) tmp.deleteSync();
        final st = File('${current.filePath!}.state');
        if (st.existsSync()) st.deleteSync();
      } catch (e) {
        print('Error deleting file: $e');
      }
    }

    final newTasks = Map<String, DownloadTask>.from(state.tasks)..remove(episodeId);
    state = state.copyWith(tasks: newTasks);
    await _persistToStorage();
    await rescanDiskFiles();
  }

  /// Deletes a file directly identified from disk scan
  Future<void> deleteDiskFile(DiskVideoFile diskFile) async {
    try {
      if (diskFile.file.existsSync()) {
        diskFile.file.deleteSync();
      }
      final vtt = File('${diskFile.file.path.replaceAll('.mp4', '')}.vtt');
      if (vtt.existsSync()) vtt.deleteSync();
    } catch (e) {
      print('Error deleting disk file: $e');
    }
    await rescanDiskFiles();
  }
}

final downloadProvider =
    StateNotifierProvider<DownloadNotifier, DownloadState>((ref) {
  return DownloadNotifier(ref);
});
