import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:open_filex/open_filex.dart';
import '../models/anime.dart';
import '../models/download_task.dart';
import '../models/episode.dart';
import '../models/video_source.dart';
import '../providers/app_update_download_provider.dart';
import '../providers/download_provider.dart';
import '../providers/player_provider.dart';
import '../services/download/download_service.dart';
import '../services/update/app_update_download_service.dart';
import '../theme/app_theme.dart';
import 'player_screen.dart';

/// Screen listing all downloaded anime videos tracked directly via the ani_mobile storage folder
class DownloadsScreen extends ConsumerWidget {
  const DownloadsScreen({super.key});

  void _playOfflineFile(
    BuildContext context,
    WidgetRef ref,
    DiskVideoFile diskFile,
  ) async {
    final offlineSource = VideoSource(
      url: diskFile.file.path,
      quality: 'Offline (${diskFile.formattedSize})',
      isHls: false,
      serverName: 'Downloaded File',
    );

    final anime = Anime(
      id: diskFile.animeTitle.toLowerCase().replaceAll(' ', '-'),
      title: diskFile.animeTitle,
      coverImage: '',
      synopsis: 'Offline downloaded episode from device storage.',
    );

    final episode = Episode(
      id: diskFile.file.path,
      animeId: anime.id,
      number: diskFile.episodeNumber,
      title: 'Episode ${diskFile.episodeNumber}',
      isDub: diskFile.isDub,
      isSub: !diskFile.isDub,
    );

    // Build the offline playlist from all downloaded files for this anime, sorted by episode number
    final downloadState = ref.read(downloadProvider);
    final normTitle = DownloadState.normalizeTitle(diskFile.animeTitle);
    final animeFiles = downloadState.diskFiles
        .where((df) => DownloadState.normalizeTitle(df.animeTitle) == normTitle)
        .toList()
      ..sort((a, b) => a.episodeNumber.compareTo(b.episodeNumber));

    final playlist = animeFiles.isNotEmpty
        ? animeFiles
            .map((df) => Episode(
                  id: df.file.path,
                  animeId: anime.id,
                  number: df.episodeNumber,
                  title: 'Episode ${df.episodeNumber}',
                  isDub: df.isDub,
                  isSub: !df.isDub,
                ))
            .toList()
        : [episode];

    ref.read(playerProvider.notifier).setupOfflineEpisode(
          anime: anime,
          episode: episode,
          playlist: playlist,
          source: offlineSource,
        );

    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const PlayerScreen(),
      ),
    );
  }

  void _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    DiskVideoFile diskFile,
  ) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Download'),
        content: Text(
          'Are you sure you want to delete ${diskFile.animeTitle} Episode ${diskFile.episodeNumber} (${diskFile.formattedSize}) from device storage?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(
              'Cancel',
              style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () {
              Navigator.of(ctx).pop();
              ref.read(downloadProvider.notifier).deleteDiskFile(diskFile);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Video file deleted.')),
              );
            },
            child: const Text('Delete', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final downloadState = ref.watch(downloadProvider);
    final updateState = ref.watch(appUpdateDownloadProvider);
    final inProgressTasks = downloadState.tasks.values
        .where((t) =>
            t.isDownloading ||
            t.isPaused ||
            t.isFailed ||
            t.status == DownloadStatus.queued)
        .toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Downloaded Anime'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Rescan Download Folder',
            onPressed: () {
              ref.read(downloadProvider.notifier).rescanDiskFiles();
            },
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          await ref.read(downloadProvider.notifier).rescanDiskFiles();
        },
        color: isDark ? AppTheme.accentCyan : AppTheme.primaryPurple,
        backgroundColor: isDark ? AppTheme.darkSurface : AppTheme.lightSurface,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            // App Update In-Progress or Ready to Install Banner
            if (updateState.isDownloading || updateState.isCompleted || updateState.isFailed) ...[
              SliverToBoxAdapter(
                child: _buildAppUpdateBanner(context, ref, updateState, isDark),
              ),
            ],

            // Active & Paused In-Progress Downloads Section
            if (inProgressTasks.isNotEmpty) ...[
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: Row(
                    children: [
                      Icon(
                        Icons.downloading_rounded,
                        color: isDark ? AppTheme.accentCyan : AppTheme.primaryPurple,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Downloading & In-Progress (${inProgressTasks.length})',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: isDark ? AppTheme.accentCyan : AppTheme.primaryPurple,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    final task = inProgressTasks[index];
                    final isPaused = task.isPaused;
                    final isDling = task.isDownloading;
                    final isFailed = task.isFailed;

                    return Container(
                      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: isDark ? AppTheme.darkSurfaceVariant : AppTheme.lightSurface,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isFailed
                              ? Colors.redAccent.withOpacity(0.5)
                              : isPaused
                                  ? (isDark ? Colors.amberAccent.withOpacity(0.4) : Colors.amber.shade700)
                                  : (isDark ? AppTheme.accentCyan.withOpacity(0.3) : AppTheme.primaryPurple.withOpacity(0.3)),
                          width: 1.0,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: isDark ? Colors.black26 : Colors.black.withOpacity(0.04),
                            blurRadius: 6,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Title & Status Badge
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  '${task.anime.title} - Episode ${task.episode.number}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14.5,
                                    color: isDark ? AppTheme.textPrimary : AppTheme.lightTextPrimary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: isFailed
                                      ? Colors.redAccent.withOpacity(0.15)
                                      : isPaused
                                          ? Colors.amber.withOpacity(0.15)
                                          : (isDark ? AppTheme.accentCyan.withOpacity(0.15) : AppTheme.primaryPurple.withOpacity(0.1)),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: isFailed
                                        ? Colors.redAccent
                                        : isPaused
                                            ? Colors.amberAccent
                                            : (isDark ? AppTheme.accentCyan : AppTheme.primaryPurple),
                                    width: 1,
                                  ),
                                ),
                                child: Text(
                                  isFailed
                                      ? 'FAILED'
                                      : isPaused
                                          ? 'PAUSED'
                                          : (isDling ? 'DOWNLOADING' : 'QUEUED'),
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    color: isFailed
                                        ? Colors.redAccent
                                        : isPaused
                                            ? Colors.amberAccent
                                            : (isDark ? AppTheme.accentCyan : AppTheme.primaryPurple),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),

                          // Progress Bar
                          LinearProgressIndicator(
                            value: task.progress > 0 ? task.progress : null,
                            color: isPaused ? Colors.amberAccent : (isDark ? AppTheme.accentCyan : AppTheme.primaryPurple),
                            backgroundColor: isDark ? Colors.white12 : Colors.black12,
                          ),
                          const SizedBox(height: 8),

                          // Subtitle & Size
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                '${task.episode.isDub ? "English Dub" : "Japanese Sub"} • ${task.source.quality}'
                                '${task.downloadedBytes > 0 ? " • ${(task.downloadedBytes / (1024 * 1024)).toStringAsFixed(1)} MB" : ""}',
                                style: TextStyle(
                                  color: isDark ? AppTheme.textMuted : AppTheme.lightTextMuted,
                                  fontSize: 12,
                                ),
                              ),
                              if (task.progress > 0)
                                Text(
                                  '${(task.progress * 100).toInt()}%',
                                  style: TextStyle(
                                    color: isPaused
                                        ? (isDark ? Colors.amberAccent : Colors.amber.shade800)
                                        : (isDark ? AppTheme.accentCyan : AppTheme.primaryPurple),
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12,
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 10),

                          // Action Buttons in Next Line with Outline
                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              if (isDling)
                                OutlinedButton.icon(
                                  icon: const Icon(Icons.pause_rounded, size: 16),
                                  label: const Text('Pause', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: Colors.amber,
                                    side: const BorderSide(color: Colors.amber, width: 1.2),
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                    minimumSize: const Size(0, 32),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                  ),
                                  onPressed: () {
                                    ref.read(downloadProvider.notifier).pauseDownload(task.episode.id);
                                  },
                                )
                              else if (isPaused || isFailed)
                                OutlinedButton.icon(
                                  icon: Icon(isFailed ? Icons.refresh_rounded : Icons.play_arrow_rounded, size: 16),
                                  label: Text(
                                    isFailed ? 'Retry' : 'Resume',
                                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                                  ),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: isDark ? Colors.greenAccent : Colors.green.shade700,
                                    side: BorderSide(
                                      color: isDark ? Colors.greenAccent : Colors.green.shade700,
                                      width: 1.2,
                                    ),
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                    minimumSize: const Size(0, 32),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                  ),
                                  onPressed: () {
                                    ref.read(downloadProvider.notifier).resumeDownload(task.episode.id);
                                  },
                                ),
                              const SizedBox(width: 8),
                              OutlinedButton.icon(
                                icon: const Icon(Icons.close_rounded, size: 16),
                                label: const Text('Cancel', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: Colors.redAccent,
                                  side: const BorderSide(color: Colors.redAccent, width: 1.2),
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                  minimumSize: const Size(0, 32),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                ),
                                onPressed: () {
                                  ref.read(downloadProvider.notifier).cancelDownload(task.episode.id);
                                },
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                  childCount: inProgressTasks.length,
                ),
              ),
              const SliverToBoxAdapter(child: Divider(height: 28)),
            ],

            // Disk Downloaded Videos List
            if (downloadState.diskFiles.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.download_done_rounded,
                        size: 72,
                        color: (isDark ? AppTheme.textMuted : AppTheme.lightTextMuted).withOpacity(0.4),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'No Downloaded Videos Found',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: isDark ? AppTheme.textPrimary : AppTheme.lightTextPrimary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 32),
                        child: Text(
                          'Episodes you download will be saved to your device in the ani_mobile folder and will appear here for offline streaming.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: isDark ? AppTheme.textMuted : AppTheme.lightTextMuted,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else ...[
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Downloaded Files (${downloadState.diskFiles.length})',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: isDark ? AppTheme.textPrimary : AppTheme.lightTextPrimary,
                        ),
                      ),
                      FutureBuilder<Directory>(
                        future: ref.read(downloadServiceProvider).getAniDownloadDirectory(),
                        builder: (context, snapshot) {
                          if (!snapshot.hasData) return const SizedBox.shrink();
                          return Tooltip(
                            message: snapshot.data!.path,
                            child: Row(
                              children: [
                                Icon(
                                  Icons.folder_outlined,
                                  size: 14,
                                  color: isDark ? AppTheme.textMuted : AppTheme.lightTextMuted,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  'ani_mobile',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: isDark ? AppTheme.textMuted : AppTheme.lightTextMuted,
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
              SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    final diskFile = downloadState.diskFiles[index];
                    return Container(
                      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
                      child: Material(
                        color: isDark ? AppTheme.darkSurface : AppTheme.lightSurface,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: BorderSide(
                            color: isDark ? const Color(0xFF222638) : const Color(0xFFE2E5EE),
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: ListTile(
                          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                          leading: Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: isDark ? AppTheme.darkSurfaceVariant : AppTheme.lightSurfaceVariant,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Center(
                              child: Icon(
                                Icons.video_file_rounded,
                                color: isDark ? AppTheme.accentCyan : AppTheme.primaryPurple,
                                size: 26,
                              ),
                            ),
                          ),
                          title: Text(
                            diskFile.animeTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14.5,
                              color: isDark ? AppTheme.textPrimary : AppTheme.lightTextPrimary,
                            ),
                          ),
                          subtitle: Row(
                            children: [
                              Text(
                                'Episode ${diskFile.episodeNumber}',
                                style: const TextStyle(
                                  color: AppTheme.primaryPurpleLight,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 12,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '• ${diskFile.isDub ? "DUB" : "SUB"}',
                                style: TextStyle(
                                  color: isDark ? AppTheme.textMuted : AppTheme.lightTextMuted,
                                  fontSize: 11.5,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '• ${diskFile.formattedSize}',
                                style: TextStyle(
                                  color: isDark ? AppTheme.textMuted : AppTheme.lightTextMuted,
                                  fontSize: 11.5,
                                ),
                              ),
                            ],
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: Icon(
                                  Icons.play_circle_fill_rounded,
                                  color: isDark ? AppTheme.accentCyan : AppTheme.primaryPurple,
                                  size: 32,
                                ),
                                tooltip: 'Play Offline',
                                onPressed: () {
                                  _playOfflineFile(context, ref, diskFile);
                                },
                              ),
                              IconButton(
                                icon: const Icon(
                                  Icons.delete_outline_rounded,
                                  color: Colors.redAccent,
                                  size: 22,
                                ),
                                tooltip: 'Delete File',
                                onPressed: () {
                                  _confirmDelete(context, ref, diskFile);
                                },
                              ),
                            ],
                          ),
                          onTap: () {
                            _playOfflineFile(context, ref, diskFile);
                          },
                        ),
                      ),
                    );
                  },
                  childCount: downloadState.diskFiles.length,
                ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 32)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildAppUpdateBanner(
    BuildContext context,
    WidgetRef ref,
    AppUpdateDownloadState updateState,
    bool isDark,
  ) {
    if (updateState.isDownloading) {
      return Container(
        margin: const EdgeInsets.fromLTRB(16, 16, 16, 6),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: isDark ? AppTheme.darkSurfaceVariant : AppTheme.lightSurface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isDark ? AppTheme.accentCyan.withOpacity(0.5) : AppTheme.primaryPurple,
            width: 1.2,
          ),
          boxShadow: [
            BoxShadow(
              color: isDark ? AppTheme.accentCyan.withOpacity(0.08) : Colors.black.withOpacity(0.04),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: AppTheme.accentCyan.withOpacity(0.15),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.system_update_alt_rounded,
                    color: AppTheme.accentCyan,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Updating to v${updateState.version}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.bold,
                          color: isDark ? AppTheme.textPrimary : AppTheme.lightTextPrimary,
                        ),
                      ),
                      Text(
                        '${updateState.fileName} • ${updateState.formattedDownloadedSize}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark ? AppTheme.textMuted : AppTheme.lightTextMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppTheme.accentCyan.withOpacity(0.15),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: AppTheme.accentCyan, width: 1),
                  ),
                  child: Text(
                    updateState.formattedProgress,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.accentCyan,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            LinearProgressIndicator(
              value: updateState.progress > 0 ? updateState.progress : null,
              color: AppTheme.accentCyan,
              backgroundColor: isDark ? Colors.white12 : Colors.black12,
              borderRadius: BorderRadius.circular(4),
              minHeight: 6,
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                OutlinedButton.icon(
                  icon: const Icon(Icons.close_rounded, size: 15),
                  label: const Text('Cancel Download', style: TextStyle(fontSize: 12)),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.redAccent,
                    side: const BorderSide(color: Colors.redAccent, width: 1),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    minimumSize: const Size(0, 30),
                  ),
                  onPressed: () {
                    ref.read(appUpdateDownloadProvider.notifier).cancelDownload();
                  },
                ),
              ],
            ),
          ],
        ),
      );
    }

    if (updateState.isCompleted) {
      return Container(
        margin: const EdgeInsets.fromLTRB(16, 16, 16, 6),
        child: Material(
          color: isDark ? const Color(0xFF10281E) : const Color(0xFFE8F5E9),
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => _handleInstallUpdate(context, ref, updateState, isDark),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: isDark ? Colors.greenAccent.shade400 : Colors.green.shade600,
                  width: 1.4,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: (isDark ? Colors.greenAccent : Colors.green).withOpacity(0.18),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.verified_rounded,
                          color: isDark ? Colors.greenAccent : Colors.green.shade800,
                          size: 24,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'App Update v${updateState.version} Ready to Install!',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.bold,
                                color: isDark ? Colors.white : Colors.green.shade900,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${updateState.fileName}${updateState.sha256Verified ? " • SHA-256 Verified" : ""}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: isDark ? Colors.white70 : Colors.green.shade800,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      TextButton.icon(
                        icon: const Icon(Icons.close_rounded, size: 16),
                        label: const Text('Dismiss', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12)),
                        style: TextButton.styleFrom(
                          foregroundColor: isDark ? AppTheme.textMuted : AppTheme.lightTextMuted,
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                        ),
                        onPressed: () {
                          ref.read(appUpdateDownloadProvider.notifier).clear();
                        },
                      ),
                      ElevatedButton.icon(
                        icon: const Icon(Icons.install_mobile_rounded, size: 17),
                        label: const Text('Install Update Now', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: isDark ? Colors.greenAccent.shade700 : Colors.green.shade700,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        onPressed: () => _handleInstallUpdate(context, ref, updateState, isDark),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    if (updateState.isFailed) {
      return Container(
        margin: const EdgeInsets.fromLTRB(16, 16, 16, 6),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.red.withOpacity(0.12),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.redAccent.withOpacity(0.4)),
        ),
        child: Row(
          children: [
            const Icon(Icons.error_outline_rounded, color: Colors.redAccent, size: 22),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Update download failed: ${updateState.errorMessage ?? "Unknown network error"}',
                style: const TextStyle(color: Colors.redAccent, fontSize: 12),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.close_rounded, size: 16, color: Colors.redAccent),
              onPressed: () => ref.read(appUpdateDownloadProvider.notifier).clear(),
            ),
          ],
        ),
      );
    }

    return const SizedBox.shrink();
  }

  /// Checks APK integrity & signing certificate natively before invoking Android's Package Installer.
  /// If signatures match, installs directly in-place; if mismatched, copies APK to root `Downloads/`
  /// and guides the user through a simple 2-step Uninstall & Reinstall flow.
  Future<void> _handleInstallUpdate(
    BuildContext context,
    WidgetRef ref,
    AppUpdateDownloadState updateState,
    bool isDark,
  ) async {
    final notifier = ref.read(appUpdateDownloadProvider.notifier);
    final precheck = await notifier.inspectBeforeInstall();

    if (!context.mounted) return;

    if (!precheck.apkParsed) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Downloaded APK appears corrupted. Please dismiss and re-download.'),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    if (!precheck.signatureMatches) {
      final copiedPath = await notifier.copyToPublicDownloads();
      if (!context.mounted) return;
      await _showSignatureMismatchDialog(
        context,
        ref,
        fileName: updateState.fileName ?? 'ani_mobile-update.apk',
        version: updateState.version ?? '',
        copiedPath: copiedPath,
        isDark: isDark,
      );
      return;
    }

    final result = await notifier.installApk();
    if (result.type != ResultType.done && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.message.isNotEmpty
                ? 'Notice: ${result.message}. Enable "Install unknown apps" if prompted.'
                : 'Please confirm the Android installation prompt.',
          ),
          duration: const Duration(seconds: 4),
        ),
      );
    }
  }

  Future<void> _showSignatureMismatchDialog(
    BuildContext context,
    WidgetRef ref, {
    required String fileName,
    required String version,
    required String? copiedPath,
    required bool isDark,
  }) async {
    final displayLocation = copiedPath != null && copiedPath.contains('/Download/$fileName')
        ? 'Files → Downloads → $fileName'
        : (copiedPath ?? 'Downloads/$fileName');

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: isDark ? AppTheme.darkSurface : AppTheme.lightSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: Colors.amberAccent.withOpacity(0.45), width: 1.2),
        ),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.amber.withOpacity(0.16),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.verified_user_outlined, color: Colors.amber, size: 22),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Clean Reinstall Needed',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 16.5,
                  fontWeight: FontWeight.bold,
                  color: isDark ? AppTheme.textPrimary : AppTheme.lightTextPrimary,
                ),
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Update v$version uses a different signing key than your currently installed build, so Android requires uninstalling the old build once. Future updates signed with this key will install directly in 1 tap.',
                style: TextStyle(
                  fontSize: 13,
                  height: 1.4,
                  color: isDark ? AppTheme.textSecondary : AppTheme.lightTextSecondary,
                ),
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: isDark ? AppTheme.darkBackground : AppTheme.lightBackground,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppTheme.accentCyan.withOpacity(0.35)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Saved ready for easy install:',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                        color: isDark ? AppTheme.accentCyan : AppTheme.primaryPurple,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      displayLocation,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: isDark ? AppTheme.textPrimary : AppTheme.lightTextPrimary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'How to finish updating:\n'
                '1. Tap "Uninstall Old Version" below.\n'
                '2. Open your phone\'s Files → Downloads app and tap "$fileName".',
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.45,
                  color: isDark ? AppTheme.textPrimary : AppTheme.lightTextPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Note: Your downloaded anime videos in Downloads/ani_mobile are safe and will not be deleted.',
                style: TextStyle(
                  fontSize: 11.5,
                  color: isDark ? AppTheme.textMuted : AppTheme.lightTextMuted,
                ),
              ),
            ],
          ),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
        actions: [
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextButton(
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                        minimumSize: const Size(0, 36),
                      ),
                      onPressed: () => Navigator.of(ctx).pop(),
                      child: Text(
                        'Cancel',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: isDark ? AppTheme.textMuted : AppTheme.lightTextMuted,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: isDark ? AppTheme.accentCyan : AppTheme.primaryPurple,
                        side: BorderSide(
                          color: (isDark ? AppTheme.accentCyan : AppTheme.primaryPurple).withOpacity(0.6),
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                        minimumSize: const Size(0, 36),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      onPressed: () async {
                        Navigator.of(ctx).pop();
                        await ref.read(appUpdateDownloadProvider.notifier).installApk();
                      },
                      child: const Text(
                        'Try Direct',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  icon: const Icon(Icons.delete_sweep_rounded, size: 18),
                  label: const Text(
                    'Step 1: Uninstall Old Version',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.amber.shade700,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                    minimumSize: const Size(0, 42),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: () async {
                    Navigator.of(ctx).pop();
                    await ref.read(appUpdateDownloadProvider.notifier).requestUninstall();
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
