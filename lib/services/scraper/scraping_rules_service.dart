import 'dart:async';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../models/scraping_config.dart';

/// Thrown when remote scraping rules cannot be retrieved and no cached copy exists.
class ScrapingRulesUnavailableException implements Exception {
  final String message;
  const ScrapingRulesUnavailableException([
    this.message =
        'Unable to load remote scraping rules from GitHub. Please check your internet connection and tap "Refresh Scraping Rules" in Settings.',
  ]);

  @override
  String toString() => message;
}

/// Outcome of a remote scraping rules synchronization attempt.
class ScrapingRulesSyncResult {
  final ScrapingConfig? config;
  final bool updatedFromRemote;
  final bool usedCache;
  final DateTime? lastSyncedAt;
  final String? error;

  const ScrapingRulesSyncResult({
    required this.config,
    required this.updatedFromRemote,
    required this.usedCache,
    this.lastSyncedAt,
    this.error,
  });

  bool get hasConfig => config != null;
}

/// Manages fetching, validating, and caching `scraping_logic.json` from GitHub.
///
/// Rules are NOT bundled inside the app binary. Instead, this service gracefully
/// fetches `scraping_logic.json` once every 24 hours and caches it locally in
/// [SharedPreferences] so the app remains fast and functional even when GitHub
/// is temporarily unreachable.
class ScrapingRulesService {
  static const String githubRepo = 'NonLaHu/ani_mobile';
  static const List<String> remoteRuleUrls = [
    'https://raw.githubusercontent.com/$githubRepo/main/scraping_logic.json',
    'https://cdn.jsdelivr.net/gh/$githubRepo@main/scraping_logic.json',
  ];

  static const String _cacheJsonKey = 'ani_mobile_scraping_rules_json_v1';
  static const String _cacheTimestampKey = 'ani_mobile_scraping_rules_fetched_at_v1';
  static const Duration syncInterval = Duration(hours: 24);

  final Dio _dio;
  final List<String> _urls;
  final DateTime Function() _clock;

  ScrapingConfig? _memoryConfig;
  DateTime? _lastSyncedAt;
  Future<ScrapingRulesSyncResult>? _inFlightSync;

  ScrapingRulesService({
    Dio? customDio,
    List<String>? customUrls,
    DateTime Function()? clock,
  })  : _dio = customDio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 10),
                receiveTimeout: const Duration(seconds: 12),
                headers: const {
                  'Accept': 'application/json',
                  'Cache-Control': 'no-cache',
                },
              ),
            ),
        _urls = customUrls ?? remoteRuleUrls,
        _clock = clock ?? DateTime.now;

  ScrapingConfig? get currentConfig => _memoryConfig;
  DateTime? get lastSyncedAt => _lastSyncedAt;

  /// Loads any previously cached `scraping_logic.json` from SharedPreferences.
  Future<ScrapingConfig?> loadCachedConfig() async {
    if (_memoryConfig != null) return _memoryConfig;
    try {
      final prefs = await SharedPreferences.getInstance();
      final rawJson = prefs.getString(_cacheJsonKey);
      final tsMs = prefs.getInt(_cacheTimestampKey);
      if (tsMs != null && tsMs > 0) {
        _lastSyncedAt = DateTime.fromMillisecondsSinceEpoch(tsMs);
      }
      if (rawJson != null && rawJson.isNotEmpty) {
        final decoded = jsonDecode(rawJson);
        if (decoded is Map<String, dynamic>) {
          _memoryConfig = ScrapingConfig.fromJson(decoded);
          return _memoryConfig;
        }
      }
    } catch (e) {
      print('Cached scraping_logic.json load note: $e');
    }
    return null;
  }

  /// Returns true if no rules are cached yet or the daily 24-hour refresh window has elapsed.
  Future<bool> isSyncDue() async {
    await loadCachedConfig();
    if (_memoryConfig == null || _lastSyncedAt == null) {
      return true;
    }
    return _clock().difference(_lastSyncedAt!) >= syncInterval;
  }

  /// Gracefully synchronizes `scraping_logic.json` from GitHub.
  ///
  /// - If [force] is false and a valid cached copy was fetched within the last 24h,
  ///   returns the cached copy immediately without making a network request.
  /// - If fetching fails (offline, timeout, malformed JSON), keeps the cached copy
  ///   intact and never throws.
  Future<ScrapingRulesSyncResult> syncRules({bool force = false}) {
    if (_inFlightSync != null && !force) {
      return _inFlightSync!;
    }
    final future = _performSync(force: force);
    _inFlightSync = future;
    future.whenComplete(() {
      if (identical(_inFlightSync, future)) {
        _inFlightSync = null;
      }
    });
    return future;
  }

  Future<ScrapingRulesSyncResult> _performSync({required bool force}) async {
    final cached = await loadCachedConfig();
    final now = _clock();

    if (!force &&
        cached != null &&
        _lastSyncedAt != null &&
        now.difference(_lastSyncedAt!) < syncInterval) {
      return ScrapingRulesSyncResult(
        config: cached,
        updatedFromRemote: false,
        usedCache: true,
        lastSyncedAt: _lastSyncedAt,
      );
    }

    String? lastError;
    for (final baseUrl in _urls) {
      try {
        final cacheBuster = now.millisecondsSinceEpoch;
        final url = baseUrl.contains('?') ? '$baseUrl&t=$cacheBuster' : '$baseUrl?t=$cacheBuster';

        final response = await _dio.get<dynamic>(
          url,
          options: Options(
            responseType: ResponseType.plain,
            validateStatus: (status) => status != null && status < 500,
          ),
        );

        if (response.statusCode != 200 || response.data == null) {
          lastError = 'HTTP ${response.statusCode} from $baseUrl';
          continue;
        }

        final rawText = response.data is String
            ? response.data as String
            : jsonEncode(response.data);
        final decoded = jsonDecode(rawText);
        if (decoded is! Map<String, dynamic>) {
          lastError = 'Unexpected JSON root from $baseUrl';
          continue;
        }

        final parsed = ScrapingConfig.fromJson(decoded);
        _memoryConfig = parsed;
        _lastSyncedAt = now;

        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(_cacheJsonKey, rawText);
          await prefs.setInt(_cacheTimestampKey, now.millisecondsSinceEpoch);
        } catch (e) {
          print('Scraping rules cache write note: $e');
        }

        return ScrapingRulesSyncResult(
          config: parsed,
          updatedFromRemote: true,
          usedCache: false,
          lastSyncedAt: _lastSyncedAt,
        );
      } catch (e) {
        lastError = e.toString();
        print('Scraping rules sync attempt failed for $baseUrl: $e');
      }
    }

    // Graceful degradation: preserve existing cached config if remote fetch failed
    return ScrapingRulesSyncResult(
      config: cached,
      updatedFromRemote: false,
      usedCache: cached != null,
      lastSyncedAt: _lastSyncedAt,
      error: lastError ?? 'Failed to fetch scraping_logic.json',
    );
  }

  /// Ensures a valid [ScrapingConfig] is available before executing a scrape call.
  ///
  /// Uses cached rules immediately when valid, triggers a non-blocking daily
  /// background refresh when stale, and awaits a remote fetch only if no cache exists.
  Future<ScrapingConfig> requireConfig() async {
    final cached = await loadCachedConfig();
    if (cached != null) {
      if (_lastSyncedAt == null || _clock().difference(_lastSyncedAt!) >= syncInterval) {
        // Trigger graceful daily background refresh without delaying the user's request
        unawaited(syncRules());
      }
      return cached;
    }

    final result = await syncRules(force: true);
    if (result.config != null) {
      return result.config!;
    }
    throw const ScrapingRulesUnavailableException();
  }
}
