import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ani_mobile/models/anime.dart';
import 'package:ani_mobile/models/app_update_info.dart';
import 'package:ani_mobile/models/download_task.dart';
import 'package:ani_mobile/models/episode.dart';
import 'package:ani_mobile/models/favorite_item.dart';
import 'package:ani_mobile/models/scraping_config.dart';
import 'package:ani_mobile/models/video_source.dart';
import 'package:ani_mobile/models/watch_history.dart';
import 'package:ani_mobile/providers/download_provider.dart';
import 'package:ani_mobile/providers/playback_settings_provider.dart';
import 'package:ani_mobile/providers/player_provider.dart';
import 'package:ani_mobile/services/download/background_download_service.dart';
import 'package:ani_mobile/services/download/download_service.dart';
import 'package:ani_mobile/services/scraper/anime_scraper_service.dart';
import 'package:ani_mobile/services/scraper/demo_scraper_service.dart';
import 'package:ani_mobile/services/scraper/hianime_scraper_service.dart';
import 'package:ani_mobile/services/scraper/scraping_rules_service.dart';
import 'package:ani_mobile/services/update/app_update_download_service.dart';
import 'package:ani_mobile/services/update/update_service.dart';

void main() {
  group('Data Models', () {
    test('Anime model serialization & deserialization', () {
      const anime = Anime(
        id: 'test-anime',
        title: 'Test Anime Title',
        japaneseTitle: 'テストアニメ',
        coverImage: 'https://example.com/cover.jpg',
        synopsis: 'A test anime synopsis.',
        genres: ['Action', 'Fantasy'],
        rating: 8.5,
        totalEpisodes: 24,
      );

      final json = anime.toJson();
      final fromJson = Anime.fromJson(json);

      expect(fromJson.id, 'test-anime');
      expect(fromJson.title, 'Test Anime Title');
      expect(fromJson.japaneseTitle, 'テストアニメ');
      expect(fromJson.genres, ['Action', 'Fantasy']);
      expect(fromJson.rating, 8.5);
    });

    test('Episode model serialization & deserialization', () {
      const episode = Episode(
        id: 'test-ep-1',
        animeId: 'test-anime',
        number: 1,
        title: 'Episode 1: The Awakening',
        isDub: false,
        isSub: true,
      );

      final json = episode.toJson();
      final fromJson = Episode.fromJson(json);

      expect(fromJson.id, 'test-ep-1');
      expect(fromJson.number, 1);
      expect(fromJson.title, 'Episode 1: The Awakening');
      expect(fromJson.isSub, isTrue);
      expect(fromJson.isDub, isFalse);
    });

    test('WatchHistoryItem progress calculations', () {
      const anime = Anime(
        id: 'test-anime',
        title: 'Test Anime',
        coverImage: 'https://example.com/cover.jpg',
        synopsis: 'Test',
      );
      const episode = Episode(
        id: 'test-ep-1',
        animeId: 'test-anime',
        number: 1,
        title: 'Ep 1',
      );

      final item = WatchHistoryItem(
        anime: anime,
        episode: episode,
        positionSeconds: 600, // 10 minutes
        durationSeconds: 1200, // 20 minutes
        lastWatchedAt: DateTime.now(),
      );

      expect(item.progressPercent, 0.5);
      expect(item.isCompleted, isFalse);
      expect(item.formattedProgress, '10:00 / 20:00');

      final completedItem = item.copyWith(positionSeconds: 1150);
      expect(completedItem.isCompleted, isTrue);
    });
  });

  group('VideoSource & StreamBundle Fallback Logic', () {
    const s1080 = VideoSource(
      url: 'https://stream.example/1080p.mp4',
      quality: '1080p',
      serverName: 'Server1',
      headers: {'Referer': 'https://server1.com/'},
    );
    const s720 = VideoSource(
      url: 'https://stream.example/720p.mp4',
      quality: '720p',
      serverName: 'Server1',
      headers: {'Referer': 'https://server1.com/'},
    );
    const sBackup = VideoSource(
      url: 'https://backup.example/stream.m3u8',
      quality: 'Auto',
      isHls: true,
      serverName: 'BackupServer',
      isBackup: true,
      headers: {'Referer': 'https://backupserver.com/'},
    );

    const bundle = StreamBundle(
      episodeId: 'test-ep-1',
      animeId: 'test-anime',
      episodeNumber: 1,
      sources: [s1080, s720, sBackup],
      introStart: 0,
      introEnd: 85,
    );

    test('Selects exact requested quality when available', () {
      final preferred = bundle.getPreferredSource('720p');
      expect(preferred, equals(s720));
      expect(preferred?.quality, '720p');
    });

    test('Fallback to next available source when primary fails', () {
      final fallback1 = bundle.getNextFallbackSource(s1080);
      expect(fallback1, equals(s720));

      final fallback2 = bundle.getNextFallbackSource(s720);
      expect(fallback2, equals(sBackup));
      expect(fallback2?.isHls, isTrue);
    });
  });

  group('Scraper Service Execution', () {
    final scraper = DemoScraperService();

    test('Searches anime catalog by title', () async {
      final results = await scraper.searchAnime('Jujutsu');
      expect(results.isNotEmpty, isTrue);
      expect(results.first.title.contains('Jujutsu'), isTrue);
    });

    test('Fetches episode catalog with sub and dub separation', () async {
      final subEpisodes = await scraper.getEpisodes('jujutsu-kaisen', dub: false);
      expect(subEpisodes.isNotEmpty, isTrue);
      expect(subEpisodes.first.isSub, isTrue);
      expect(subEpisodes.first.isDub, isFalse);

      final dubEpisodes = await scraper.getEpisodes('jujutsu-kaisen', dub: true);
      expect(dubEpisodes.isNotEmpty, isTrue);
      expect(dubEpisodes.first.isDub, isTrue);
      expect(dubEpisodes.first.isSub, isFalse);
    });

    test('Extracts stream sources with custom HTTP headers', () async {
      final bundle = await scraper.getStreamSources('jujutsu-kaisen-episode-1');
      expect(bundle.sources.isNotEmpty, isTrue);

      final primarySource = bundle.sources.first;
      expect(primarySource.headers.containsKey('Referer'), isTrue);
      expect(primarySource.headers.containsKey('User-Agent'), isTrue);
      expect(primarySource.headers['Referer']!.isNotEmpty, isTrue);
      expect(bundle.introEnd, equals(85));
    });
  });

  group('Download Task Model & Status', () {
    const anime = Anime(
      id: 'solo-leveling',
      title: 'Solo Leveling',
      coverImage: 'https://example.com/cover.jpg',
      synopsis: 'A test synopsis',
    );
    const episode = Episode(
      id: 'ep-1',
      animeId: 'solo-leveling',
      number: 1,
      title: 'Episode 1',
    );
    const source = VideoSource(
      url: 'https://example.com/stream.mp4',
      quality: '1080p',
    );

    test('DownloadTask serialization and deserialization', () {
      final task = DownloadTask(
        id: 'solo-leveling_ep-1',
        anime: anime,
        episode: episode,
        source: source,
        status: DownloadStatus.completed,
        progress: 1.0,
        filePath: '/tmp/test.mp4',
        downloadedBytes: 1048576,
        totalBytes: 1048576,
        createdAt: DateTime.now(),
      );

      final json = task.toJson();
      final fromJson = DownloadTask.fromJson(json);

      expect(fromJson.id, equals('solo-leveling_ep-1'));
      expect(fromJson.isCompleted, isTrue);
      expect(fromJson.isDownloading, isFalse);
      expect(fromJson.formattedProgress, equals('100%'));
      expect(fromJson.filePath, equals('/tmp/test.mp4'));
    });

    test('DownloadTask paused state support', () {
      final task = DownloadTask(
        id: 'solo-leveling_ep-1',
        anime: anime,
        episode: episode,
        source: source,
        status: DownloadStatus.paused,
        progress: 0.45,
        downloadedBytes: 45000000,
        totalBytes: 100000000,
        createdAt: DateTime.now(),
      );

      expect(task.isPaused, isTrue);
      expect(task.isDownloading, isFalse);
      expect(task.isCompleted, isFalse);
      expect(task.formattedProgress, '45%');

      final json = task.toJson();
      final fromJson = DownloadTask.fromJson(json);
      expect(fromJson.status, DownloadStatus.paused);
      expect(fromJson.isPaused, isTrue);
    });
    test('EpisodeNotAvailableException carries informative message', () {
      const ex = EpisodeNotAvailableException('Episode not yet released');
      expect(ex.message, 'Episode not yet released');
      expect(ex.toString(), 'Episode not yet released');
    });
  });

  group('Favorites Models', () {
    const anime = Anime(
      id: 'frieren',
      title: 'Frieren: Beyond Journey\'s End',
      coverImage: 'https://example.com/frieren.jpg',
      synopsis: 'An elf mage journey',
    );
    const episode = Episode(
      id: 'frieren-ep-1',
      animeId: 'frieren',
      number: 1,
      title: 'The Journey\'s End',
    );

    test('FavoriteAnime model serialization & deserialization', () {
      final now = DateTime.now();
      final favAnime = FavoriteAnime(anime: anime, addedAt: now);
      final json = favAnime.toJson();
      final fromJson = FavoriteAnime.fromJson(json);

      expect(fromJson.anime.id, equals('frieren'));
      expect(fromJson.anime.title, equals('Frieren: Beyond Journey\'s End'));
    });

    test('FavoriteEpisode model serialization & deserialization', () {
      final now = DateTime.now();
      final favEp = FavoriteEpisode(
        animeId: anime.id,
        animeTitle: anime.title,
        episode: episode,
        addedAt: now,
      );
      final json = favEp.toJson();
      final fromJson = FavoriteEpisode.fromJson(json);

      expect(fromJson.animeId, equals('frieren'));
      expect(fromJson.animeTitle, equals('Frieren: Beyond Journey\'s End'));
      expect(fromJson.episode.number, equals(1));
    });
  });

  group('PlaybackSettings & Subtitles', () {
    test('PlaybackSettings defaults and copyWith', () {
      const defaultSettings = PlaybackSettings();
      expect(defaultSettings.enableHardwareAcceleration, isFalse);
      expect(defaultSettings.subtitlesEnabled, isTrue);
      expect(defaultSettings.subtitleFontSize, equals(22.0));

      final custom = defaultSettings.copyWith(
        enableHardwareAcceleration: true,
        subtitlesEnabled: false,
        subtitleFontSize: 28.0,
      );
      expect(custom.enableHardwareAcceleration, isTrue);
      expect(custom.subtitlesEnabled, isFalse);
      expect(custom.subtitleFontSize, equals(28.0));
    });

    test('Local Episode Pagination Slicing for shows > 30 episodes', () {
      // Simulate 75 episodes (like Fullmetal Alchemist or Bleach arc)
      final dummyEpisodes = List.generate(
        75,
        (i) => Episode(
          id: 'ep-$i',
          animeId: 'one-piece',
          number: i + 1,
          title: 'Episode ${i + 1}',
        ),
      );

      const pageSize = 30;
      final totalPages = (dummyEpisodes.length / pageSize).ceil();
      expect(totalPages, equals(3));

      // Page 1: 0..30 (Ep 1 to 30)
      final page1 = dummyEpisodes.sublist(0, 30);
      expect(page1.length, equals(30));
      expect(page1.first.number, equals(1));
      expect(page1.last.number, equals(30));

      // Page 2: 30..60 (Ep 31 to 60)
      final page2 = dummyEpisodes.sublist(30, 60);
      expect(page2.length, equals(30));
      expect(page2.first.number, equals(31));
      expect(page2.last.number, equals(60));

      // Page 3: 60..75 (Ep 61 to 75)
      final page3 = dummyEpisodes.sublist(60, 75);
      expect(page3.length, equals(15));
      expect(page3.first.number, equals(61));
      expect(page3.last.number, equals(75));
    });

    test('DownloadState isDownloaded avoids false positives for One Piece', () {
      final diskFiles = <DiskVideoFile>[
        DiskVideoFile(
          file: File('/storage/ani_mobile/Jujutsu Kaisen/EP1_SUB.mp4'),
          animeTitle: 'Jujutsu Kaisen',
          episodeNumber: 1,
          isDub: false,
          sizeBytes: 1024 * 1024 * 50,
          modifiedAt: DateTime.now(),
        ),
      ];

      final state = DownloadState(diskFiles: diskFiles);

      // Episode 1 from completely different anime should NOT match even if episode number is 1
      final isOnePieceDownloaded = state.isDownloaded(
        'one-piece-ep-1',
        animeTitle: 'One Piece',
        episodeNumber: 1,
        isDub: false,
      );
      expect(isOnePieceDownloaded, isFalse);

      // Episode 4 of Jujutsu Kaisen should NOT match episode 1
      final isJJK4Downloaded = state.isDownloaded(
        'jjk-4',
        animeTitle: 'Jujutsu Kaisen',
        episodeNumber: 4,
        isDub: false,
      );
      expect(isJJK4Downloaded, isFalse);
    });

    test('AppUpdateInfo serialization & dynamic installed version check', () async {
      const info = AppUpdateInfo(
        currentVersion: '1.0.0',
        latestVersion: '1.1.0',
        hasUpdate: true,
        releaseTitle: 'v1.1.0 Release',
        releaseNotes: '• New features',
        downloadUrl: 'https://example.com',
      );

      final json = info.toJson();
      final fromJson = AppUpdateInfo.fromJson(json);

      expect(fromJson.currentVersion, equals('1.0.0'));
      expect(fromJson.latestVersion, equals('1.1.0'));
      expect(fromJson.hasUpdate, isTrue);
      expect(fromJson.releaseTitle, equals('v1.1.0 Release'));

      final dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            return handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {'latest_version': '1.0.3', 'release_title': 'v1.0.3'},
              ),
            );
          },
        ),
      );

      // When installed version is dynamically 1.0.3, latest 1.0.3 is up to date
      final upToDateService = UpdateService(
        customDio: dio,
        installedVersionResolver: () async => '1.0.3',
      );
      final res1 = await upToDateService.checkForUpdates();
      expect(res1.currentVersion, equals('1.0.3'));
      expect(res1.hasUpdate, isFalse);

      // When installed version is dynamically 1.0.2, latest 1.0.3 triggers update
      final olderService = UpdateService(
        customDio: dio,
        installedVersionResolver: () async => '1.0.2',
      );
      final res2 = await olderService.checkForUpdates();
      expect(res2.currentVersion, equals('1.0.2'));
      expect(res2.hasUpdate, isTrue);
    });

    test('UpdateService parses version.json payload successfully', () async {
      final dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            if (options.uri.toString() == UpdateService.versionJsonUrl) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'latest_version': '1.2.0',
                    'release_title': 'v1.2.0 - Major Update',
                    'release_notes': '• Added new features',
                    'apk_url': 'https://github.com/NonLaHu/ani_mobile/releases/download/v1.2.0/ani_mobile-v1.2.0.apk',
                  },
                ),
              );
            }
            return handler.next(options);
          },
        ),
      );

      final service = UpdateService(customDio: dio);
      final updateInfo = await service.checkForUpdates();
      expect(updateInfo.hasUpdate, isTrue);
      expect(updateInfo.latestVersion, equals('1.2.0'));
      expect(updateInfo.releaseTitle, equals('v1.2.0 - Major Update'));
      expect(updateInfo.downloadUrl, contains('v1.2.0'));
    });

    test('AppUpdateDownloadService uses versioned filenames, parses SHA256SUMS, and cleans stale APKs', () async {
      final arm64Name = AppUpdateDownloadService.getCompatibleApkFileName('1.0.4', abiOverride: 'arm64-v8a');
      expect(arm64Name, equals('ani_mobile-v1.0.4-arm64-v8a.apk'));

      final candidates = AppUpdateDownloadService.getCandidateDownloadUrls(
        repo: 'NonLaHu/ani_mobile',
        version: '1.0.4',
        abiOverride: 'arm64-v8a',
      );
      expect(candidates[0].remoteAssetName, equals('ani_mobile-v1.0.4-arm64-v8a.apk'));
      expect(candidates[1].remoteAssetName, equals('app-arm64-v8a-release.apk'));
      expect(candidates[2].remoteAssetName, equals('ani_mobile-v1.0.4.apk'));

      const sampleSums =
          '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef  ani_mobile-v1.0.4-arm64-v8a.apk\n'
          'fedcba9876543210fedcba9876543210fedcba9876543210fedcba9876543210  ani_mobile-v1.0.4.apk\n';
      final parsedSums = AppUpdateDownloadService.parseSha256Sums(sampleSums);
      expect(
        parsedSums['ani_mobile-v1.0.4-arm64-v8a.apk'],
        equals('0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef'),
      );

      // Verify cleanupOldUpdateApks deletes stale unversioned & older APKs while preserving current
      final tempDir = Directory.systemTemp.createTempSync('ani_mobile_update_test_');
      try {
        final legacyFile = File('${tempDir.path}/app-arm64-v8a-release.apk')..writeAsStringSync('old');
        final oldVersionFile = File('${tempDir.path}/ani_mobile-v1.0.3-arm64-v8a.apk')..writeAsStringSync('old');
        final partialFile = File('${tempDir.path}/ani_mobile-v1.0.4-arm64-v8a.apk.tmp')..writeAsStringSync('partial');
        final currentFile = File('${tempDir.path}/ani_mobile-v1.0.4-arm64-v8a.apk')..writeAsStringSync('valid');

        final service = AppUpdateDownloadService();
        await service.cleanupOldUpdateApks(
          keepFileName: 'ani_mobile-v1.0.4-arm64-v8a.apk',
          overrideDir: tempDir,
        );

        expect(legacyFile.existsSync(), isFalse);
        expect(oldVersionFile.existsSync(), isFalse);
        expect(partialFile.existsSync(), isFalse);
        expect(currentFile.existsSync(), isTrue);
      } finally {
        tempDir.deleteSync(recursive: true);
      }

      const state = AppUpdateDownloadState(
        status: UpdateDownloadStatus.downloading,
        progress: 0.5,
        downloadedBytes: 15 * 1024 * 1024,
        totalBytes: 30 * 1024 * 1024,
        version: '1.0.4',
        fileName: 'ani_mobile-v1.0.4-arm64-v8a.apk',
        sha256Verified: true,
      );
      expect(state.isDownloading, isTrue);
      expect(state.sha256Verified, isTrue);
      expect(state.formattedProgress, equals('50%'));
      expect(state.formattedDownloadedSize, contains('15.0 MB / 30.0 MB'));
    });

    test('PlayerState offline mode, episode index & hasNextEpisode resolution', () {
      const anime = Anime(id: 'test-anime', title: 'Test Anime', coverImage: '', synopsis: '');
      const ep1 = Episode(id: 'ep1', animeId: 'test-anime', number: 1, title: 'Episode 1');
      const ep2 = Episode(id: 'ep2', animeId: 'test-anime', number: 2, title: 'Episode 2');

      const onlineSource = VideoSource(url: 'https://example.com/stream.m3u8', quality: '1080p', isHls: true);
      const offlineSource = VideoSource(url: '/local/storage/ep1.mp4', quality: 'Offline', isHls: false, serverName: 'Downloaded File');

      // Online state with playlist
      final onlineState = const PlayerState().copyWith(
        anime: anime,
        currentEpisode: ep1,
        playlist: [ep1, ep2],
        currentSource: onlineSource,
        position: const Duration(minutes: 23, seconds: 50),
      );

      expect(onlineState.isOfflineMode, isFalse);
      expect(onlineState.currentEpisodeIndex, equals(0));
      expect(onlineState.hasNextEpisode, isTrue);
      expect(onlineState.nextEpisode?.number, equals(2));

      // Offline single episode state allows next episode search
      final offlineState = const PlayerState().copyWith(
        anime: anime,
        currentEpisode: ep1,
        playlist: [ep1],
        currentSource: offlineSource,
      );

      expect(offlineState.isOfflineMode, isTrue);
      expect(offlineState.hasNextEpisode, isTrue);
    });

    test('PlayerNotifier quarantines metrics while loading and resets position to zero', () {
      final container = ProviderContainer();
      final notifier = container.read(playerProvider.notifier);

      const anime = Anime(id: 'test-anime', title: 'Test Anime', coverImage: '', synopsis: '');
      const ep1 = Episode(id: 'ep1', animeId: 'test-anime', number: 1, title: 'Episode 1');
      const ep2 = Episode(id: 'ep2', animeId: 'test-anime', number: 2, title: 'Episode 2');
      const source = VideoSource(url: '/storage/test.mp4', quality: 'Offline', isHls: false, serverName: 'Downloaded File');

      notifier.setupOfflineEpisode(
        anime: anime,
        episode: ep1,
        playlist: [ep1, ep2],
        source: source,
        resumePositionSeconds: 120,
      );

      expect(container.read(playerProvider).position.inSeconds, equals(120));

      // Setting loading stream quarantines old metrics
      container.read(playerProvider.notifier).seekTo(const Duration(minutes: 24));
      expect(container.read(playerProvider).position.inSeconds, equals(1440));

      // Simulate playing next episode: position resets to 0:00 and isLoadingStream is true
      final currentState = container.read(playerProvider);
      container.read(playerProvider.notifier).state = currentState.copyWith(
        isLoadingStream: true,
        position: Duration.zero,
      );

      // Even if old player position event arrives during load, it is rejected
      notifier.updatePlaybackMetrics(position: const Duration(minutes: 24));
      expect(container.read(playerProvider).position, equals(Duration.zero));
    });
  });

  group('Remote Scraping Rules & Background Downloads', () {
    test('Repository scraping_logic.json parses cleanly into ScrapingConfig', () {
      final rawFile = File('scraping_logic.json');
      expect(rawFile.existsSync(), isTrue);

      final decoded = jsonDecode(rawFile.readAsStringSync()) as Map<String, dynamic>;
      final config = ScrapingConfig.fromJson(decoded);

      expect(config.schemaVersion, equals(1));
      expect(config.userAgent, isNotEmpty);
      expect(config.primary, isNotNull);
      expect(config.secondary, isNotNull);

      final searchUrl = config.primary!.resolveEndpoint('search', {'query': 'naruto'});
      expect(searchUrl, contains('/search?keyword=naruto'));
      expect(config.primary!.stream.xorKey, isNotEmpty);

      // Verify XOR deobfuscator round-trips using the key from scraping_logic.json
      final key = config.primary!.stream.xorKey;
      const sampleJson = '{"src":"https://cdn.example/master.m3u8"}';
      final keyBytes = utf8.encode(key);
      final plainBytes = utf8.encode(sampleJson);
      final encodedBlob = base64Encode(
        List<int>.generate(plainBytes.length, (i) => plainBytes[i] ^ keyBytes[i % keyBytes.length]),
      );
      expect(HiAnimeScraperService.deobfuscateBlob(encodedBlob, xorKey: key), equals(sampleJson));
    });

    test('ScrapingRulesService syncs daily, caches locally, and degrades gracefully offline', () async {
      SharedPreferences.setMockInitialValues({});

      final validPayload = File('scraping_logic.json').readAsStringSync();
      var fetchCount = 0;
      var failRemote = false;
      var fakeNow = DateTime(2026, 12, 6, 10, 0);

      final mockDio = Dio();
      mockDio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            fetchCount++;
            if (failRemote) {
              return handler.reject(
                DioException(requestOptions: options, message: 'Simulated offline'),
              );
            }
            return handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: validPayload,
              ),
            );
          },
        ),
      );

      final service = ScrapingRulesService(
        customDio: mockDio,
        customUrls: const ['https://example.invalid/scraping_logic.json'],
        clock: () => fakeNow,
      );

      // 1. Initial sync fetches from remote and caches
      final first = await service.syncRules();
      expect(first.hasConfig, isTrue);
      expect(first.updatedFromRemote, isTrue);
      expect(fetchCount, equals(1));

      // 2. Syncing again within 24 hours uses local cache without hitting network
      fakeNow = fakeNow.add(const Duration(hours: 6));
      final withinDay = await service.syncRules();
      expect(withinDay.hasConfig, isTrue);
      expect(withinDay.updatedFromRemote, isFalse);
      expect(withinDay.usedCache, isTrue);
      expect(fetchCount, equals(1));

      // 3. After 24 hours, syncs from remote again; if offline, gracefully preserves cache
      fakeNow = fakeNow.add(const Duration(hours: 20));
      failRemote = true;
      final offlineNextDay = await service.syncRules();
      expect(offlineNextDay.hasConfig, isTrue);
      expect(offlineNextDay.updatedFromRemote, isFalse);
      expect(offlineNextDay.usedCache, isTrue);
      expect(fetchCount, equals(2));

      // 4. When back online, refreshes cleanly
      failRemote = false;
      final onlineNextDay = await service.syncRules();
      expect(onlineNextDay.hasConfig, isTrue);
      expect(onlineNextDay.updatedFromRemote, isTrue);
      expect(fetchCount, equals(3));
    });

    test('BackgroundDownloadService tracks active tasks cleanly without throwing on host', () async {
      final bg = BackgroundDownloadService();
      await bg.registerTask(
        id: 'test_ep_1',
        title: 'Downloading Test Anime',
        body: 'Episode 1 - 0%',
        progress: 0,
      );
      expect(bg.activeTaskCount, equals(1));
      expect(bg.isServiceRunning, isTrue);

      await bg.updateTask(
        id: 'test_ep_1',
        title: 'Downloading Test Anime',
        body: 'Episode 1 - 50%',
        progress: 50,
      );
      expect(bg.activeTaskCount, equals(1));

      await bg.unregisterTask('test_ep_1');
      expect(bg.activeTaskCount, equals(0));
      expect(bg.isServiceRunning, isFalse);
    });
  });
}
