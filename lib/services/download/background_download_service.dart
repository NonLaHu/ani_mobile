import 'dart:io';
import 'package:flutter/services.dart';

class BackgroundTaskInfo {
  final String id;
  final String title;
  final String body;
  final int progress; // -1 for indeterminate, 0..100 for determinate

  const BackgroundTaskInfo({
    required this.id,
    required this.title,
    required this.body,
    this.progress = -1,
  });
}

/// Manages the native Android Foreground Service (`DownloadForegroundService`)
/// so active episode & APK downloads continue reliably when the user leaves the app
/// or locks the screen.
///
/// Safe no-op on desktop/iOS/test environments.
class BackgroundDownloadService {
  static final BackgroundDownloadService _instance = BackgroundDownloadService._internal();
  factory BackgroundDownloadService() => _instance;
  BackgroundDownloadService._internal();

  static const MethodChannel _channel = MethodChannel('com.animobile.ani_mobile/background_download');

  final Map<String, BackgroundTaskInfo> _activeTasks = {};
  DateTime _lastPlatformUpdate = DateTime.fromMillisecondsSinceEpoch(0);
  bool _isServiceRunning = false;

  int get activeTaskCount => _activeTasks.length;
  bool get isServiceRunning => _isServiceRunning;
  bool get isAndroidSupported => Platform.isAndroid;

  /// Registers a newly started download and promotes Android process to a Foreground Service.
  Future<void> registerTask({
    required String id,
    required String title,
    required String body,
    int progress = 0,
  }) async {
    _activeTasks[id] = BackgroundTaskInfo(
      id: id,
      title: title,
      body: body,
      progress: progress,
    );
    await _syncToPlatform(force: true);
  }

  /// Updates progress for an active download task (throttled to avoid notification spam).
  Future<void> updateTask({
    required String id,
    required String title,
    required String body,
    required int progress,
  }) async {
    if (!_activeTasks.containsKey(id)) return;
    _activeTasks[id] = BackgroundTaskInfo(
      id: id,
      title: title,
      body: body,
      progress: progress.clamp(0, 100),
    );
    await _syncToPlatform(force: false);
  }

  /// Removes a completed, paused, cancelled, or failed task.
  /// Stops the foreground service and releases WakeLocks once no active tasks remain.
  Future<void> unregisterTask(String id) async {
    final removed = _activeTasks.remove(id);
    if (removed == null && !_isServiceRunning) return;
    await _syncToPlatform(force: true);
  }

  Future<void> _syncToPlatform({required bool force}) async {
    if (_activeTasks.isEmpty) {
      _isServiceRunning = false;
      if (!Platform.isAndroid) return;
      try {
        await _channel.invokeMethod<bool>('stop');
      } catch (e) {
        print('BackgroundDownloadService stop note: $e');
      }
      return;
    }

    final now = DateTime.now();
    if (!force && _isServiceRunning && now.difference(_lastPlatformUpdate).inMilliseconds < 1500) {
      return;
    }
    _lastPlatformUpdate = now;

    final summary = _buildSummary();
    _isServiceRunning = true;

    if (!Platform.isAndroid) return;

    try {
      await _channel.invokeMethod<bool>('startOrUpdate', {
        'title': summary.title,
        'body': summary.body,
        'progress': summary.progress,
      });
    } catch (e) {
      print('BackgroundDownloadService startOrUpdate note: $e');
    }
  }

  BackgroundTaskInfo _buildSummary() {
    if (_activeTasks.length == 1) {
      return _activeTasks.values.first;
    }
    final tasks = _activeTasks.values.toList();
    final validProgresses = tasks.where((t) => t.progress >= 0).map((t) => t.progress).toList();
    final avgProgress = validProgresses.isNotEmpty
        ? (validProgresses.reduce((a, b) => a + b) ~/ validProgresses.length)
        : -1;
    final latest = tasks.last;
    return BackgroundTaskInfo(
      id: 'aggregate',
      title: 'Downloading ${tasks.length} items',
      body: '${latest.title} • ${avgProgress >= 0 ? "$avgProgress%" : "In progress..."}',
      progress: avgProgress,
    );
  }
}
