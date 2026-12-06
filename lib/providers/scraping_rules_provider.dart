import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/scraping_config.dart';
import '../services/scraper/scraping_rules_service.dart';

/// Singleton service managing daily fetching & caching of `scraping_logic.json`.
final scrapingRulesServiceProvider = Provider<ScrapingRulesService>((ref) {
  return ScrapingRulesService();
});

class ScrapingRulesState {
  final ScrapingConfig? config;
  final DateTime? lastSyncedAt;
  final bool isSyncing;
  final String? lastError;

  const ScrapingRulesState({
    this.config,
    this.lastSyncedAt,
    this.isSyncing = false,
    this.lastError,
  });

  ScrapingRulesState copyWith({
    ScrapingConfig? config,
    DateTime? lastSyncedAt,
    bool? isSyncing,
    String? lastError,
    bool clearError = false,
  }) {
    return ScrapingRulesState(
      config: config ?? this.config,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      isSyncing: isSyncing ?? this.isSyncing,
      lastError: clearError ? null : (lastError ?? this.lastError),
    );
  }
}

class ScrapingRulesNotifier extends StateNotifier<ScrapingRulesState> {
  final ScrapingRulesService _service;

  ScrapingRulesNotifier(this._service) : super(const ScrapingRulesState()) {
    _hydrate();
  }

  Future<void> _hydrate() async {
    final cached = await _service.loadCachedConfig();
    if (!mounted) return;
    if (cached != null) {
      state = state.copyWith(
        config: cached,
        lastSyncedAt: _service.lastSyncedAt,
        clearError: true,
      );
    }
  }

  /// Gracefully fetches remote `scraping_logic.json` if 24 hours have passed (or no cache exists).
  Future<ScrapingRulesSyncResult> syncIfDue() async {
    return _runSync(force: false);
  }

  /// Forces an immediate refresh of `scraping_logic.json` from GitHub.
  Future<ScrapingRulesSyncResult> forceRefresh() async {
    return _runSync(force: true);
  }

  Future<ScrapingRulesSyncResult> _runSync({required bool force}) async {
    if (mounted) {
      state = state.copyWith(isSyncing: true, clearError: true);
    }
    final result = await _service.syncRules(force: force);
    if (mounted) {
      state = ScrapingRulesState(
        config: result.config,
        lastSyncedAt: result.lastSyncedAt,
        isSyncing: false,
        lastError: result.updatedFromRemote ? null : result.error,
      );
    }
    return result;
  }
}

final scrapingRulesProvider =
    StateNotifierProvider<ScrapingRulesNotifier, ScrapingRulesState>((ref) {
  final service = ref.watch(scrapingRulesServiceProvider);
  return ScrapingRulesNotifier(service);
});
