import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:html/dom.dart';
import '../../models/anime.dart';
import '../../models/episode.dart';
import '../../models/scraping_config.dart';
import '../../models/video_source.dart';
import 'anime_scraper_service.dart';
import 'base_scraper.dart';
import 'scraping_rules_service.dart';

/// Primary online scraper service driven entirely by remote `scraping_logic.json`.
///
/// No domains, API paths, CSS selectors, regexes, or deobfuscation keys are
/// hardcoded here — all parsing rules are resolved dynamically via [ScrapingRulesService].
class HiAnimeScraperService extends BaseScraper implements AnimeScraperService {
  final ScrapingRulesService _rulesService;

  @override
  String get name => _rulesService.currentConfig?.primary?.name ?? 'Primary Provider';

  HiAnimeScraperService({
    required ScrapingRulesService rulesService,
    super.customDio,
  }) : _rulesService = rulesService;

  Future<({ScrapingConfig config, PrimaryProviderRules rules})> _loadRules() async {
    final config = await _rulesService.requireConfig();
    final rules = config.primary;
    if (rules == null) {
      throw const ScrapingRulesUnavailableException(
        'Primary provider configuration is missing from scraping_logic.json.',
      );
    }
    return (config: config, rules: rules);
  }

  /// Deobfuscates a base64 payload using XOR with the key provided by `scraping_logic.json`.
  static String deobfuscateBlob(String base64Blob, {required String xorKey}) {
    if (xorKey.isEmpty) return '';
    try {
      final rawBytes = base64Decode(base64Blob.trim());
      final keyBytes = utf8.encode(xorKey);

      final resultBytes = List<int>.generate(
        rawBytes.length,
        (i) => rawBytes[i] ^ keyBytes[i % keyBytes.length],
      );

      return utf8.decode(resultBytes);
    } catch (e) {
      print('Deobfuscation error: $e');
      return '';
    }
  }

  String _firstAttr(Element? el, List<String> attrs) {
    if (el == null) return '';
    for (final attr in attrs) {
      final val = el.attributes[attr];
      if (val != null && val.isNotEmpty) return val;
    }
    return '';
  }

  String _firstJsonString(Map<String, dynamic> map, List<String> keys) {
    for (final k in keys) {
      final v = map[k];
      if (v is String && v.isNotEmpty) return v;
    }
    return '';
  }

  @override
  Future<List<Anime>> searchAnime(String query) async {
    if (query.trim().isEmpty) return [];
    try {
      final loaded = await _loadRules();
      final rules = loaded.rules;
      final sRules = rules.search;
      final ua = loaded.config.userAgent;

      final url = rules.resolveEndpoint('search', {
        'query': Uri.encodeQueryComponent(query),
      });
      final doc = await fetchHtml(
        url,
        headers: {'User-Agent': ua},
      );

      for (final sel in sRules.removeSelectors) {
        if (sel.isNotEmpty) {
          doc.querySelector(sel)?.remove();
        }
      }

      final list = <Anime>[];
      final elements = doc.querySelectorAll(sRules.itemSelector);

      for (final el in elements) {
        final titleEl = el.querySelector(sRules.titleSelector);
        if (titleEl == null) continue;

        final title = titleEl.attributes[sRules.titleAttr] ?? titleEl.text.trim();
        final href = titleEl.attributes[sRules.hrefAttr] ?? '';
        if (href.isEmpty) continue;

        final slug = href.split('/').last.split('?').first;

        final parent = el.parent;
        final imgEl = parent?.querySelector(sRules.posterSelector);
        final cover = _firstAttr(imgEl, sRules.posterAttrs);

        final subCount = sRules.subBadgeSelector.isNotEmpty
            ? parent?.querySelector(sRules.subBadgeSelector)?.text.trim()
            : null;
        final dubCount = sRules.dubBadgeSelector.isNotEmpty
            ? parent?.querySelector(sRules.dubBadgeSelector)?.text.trim()
            : null;
        final epCount = sRules.epsBadgeSelector.isNotEmpty
            ? parent?.querySelector(sRules.epsBadgeSelector)?.text.trim()
            : null;

        list.add(
          Anime(
            id: slug,
            title: title,
            coverImage: cover,
            synopsis: 'Available on ${rules.name}.',
            totalEpisodes: int.tryParse(epCount ?? '') ?? 0,
            hasSub: subCount != null && subCount.isNotEmpty,
            hasDub: dubCount != null && dubCount.isNotEmpty,
          ),
        );
      }

      return list;
    } catch (e) {
      print('Primary Provider search error: $e');
      if (e is ScrapingRulesUnavailableException) rethrow;
      return [];
    }
  }

  @override
  Future<List<Anime>> getTrendingAnime() async {
    final loaded = await _loadRules();
    final query = loaded.rules.trendingQuery;
    if (query.isEmpty) return [];
    return searchAnime(query);
  }

  @override
  Future<Anime> getAnimeDetails(String animeId) async {
    final loaded = await _loadRules();
    final rules = loaded.rules;
    final dRules = rules.details;
    final ua = loaded.config.userAgent;

    try {
      final url = rules.resolveEndpoint('details', {'anime_id': animeId});
      final doc = await fetchHtml(
        url,
        headers: {'User-Agent': ua},
      );

      String? title;
      for (final sel in dRules.titleSelectors) {
        final candidate = doc.querySelector(sel)?.text.trim();
        if (candidate != null && candidate.isNotEmpty) {
          title = candidate;
          break;
        }
      }

      if (title != null && title.isNotEmpty) {
        final imgEl = doc.querySelector(dRules.posterSelector);
        final cover = _firstAttr(imgEl, dRules.posterAttrs);
        final synopsis = dRules.synopsisSelector.isNotEmpty
            ? (doc.querySelector(dRules.synopsisSelector)?.text.trim() ?? '')
            : '';
        final genres = dRules.genresSelector.isNotEmpty
            ? doc.querySelectorAll(dRules.genresSelector).map((a) => a.text.trim()).toList()
            : <String>[];
        final japTitle = dRules.japaneseTitleSelector.isNotEmpty
            ? doc.querySelector(dRules.japaneseTitleSelector)?.text.trim()
            : null;

        return Anime(
          id: animeId,
          title: title,
          japaneseTitle: japTitle,
          coverImage: cover,
          synopsis: synopsis.isNotEmpty ? synopsis : 'Available on ${rules.name}.',
          genres: genres,
        );
      }
    } catch (_) {}

    final searchResults = await searchAnime(
      animeId.replaceAll(RegExp(r'-\d+$'), '').replaceAll('-', ' '),
    );
    if (searchResults.isNotEmpty) {
      return searchResults.firstWhere(
        (a) => a.id == animeId,
        orElse: () => searchResults.first,
      );
    }

    return Anime(
      id: animeId,
      title: animeId,
      coverImage: '',
      synopsis: 'Available on ${rules.name}.',
    );
  }

  @override
  Future<List<Episode>> getEpisodes(String animeId, {bool dub = false}) async {
    if (animeId.trim().isEmpty) return [];
    try {
      final loaded = await _loadRules();
      final rules = loaded.rules;
      final epRules = rules.episodes;
      final ua = loaded.config.userAgent;

      final idParts = animeId.split('-');
      final numericId = idParts.last;

      final url = rules.resolveEndpoint('episodes', {'numeric_id': numericId});
      final response = await dio.get<Map<String, dynamic>>(
        url,
        options: Options(headers: {'User-Agent': ua}),
      );

      final data = response.data;
      if (data == null || data[epRules.responseHtmlKey] == null) {
        return [];
      }

      final htmlContent = data[epRules.responseHtmlKey] as String;
      final doc = Document.html(htmlContent);
      final links = doc.querySelectorAll(epRules.itemSelector);

      final episodes = <Episode>[];
      for (final a in links) {
        final epNumberStr = a.attributes[epRules.numberAttr] ?? '1';
        final epNumber = int.tryParse(epNumberStr) ?? episodes.length + 1;
        final epId = a.attributes[epRules.idAttr] ?? '';
        final title = a.attributes[epRules.titleAttr] ?? 'Episode $epNumber';

        if (epId.isNotEmpty) {
          episodes.add(
            Episode(
              id: epId,
              animeId: animeId,
              number: epNumber,
              title: title.isNotEmpty ? title : 'Episode $epNumber',
              isDub: dub,
              isSub: !dub,
            ),
          );
        }
      }

      return episodes;
    } catch (e) {
      print('Primary Provider getEpisodes error: $e');
      if (e is ScrapingRulesUnavailableException) rethrow;
      return [];
    }
  }

  @override
  Future<StreamBundle> getStreamSources(String episodeId, {bool dub = false}) async {
    try {
      final loaded = await _loadRules();
      final rules = loaded.rules;
      final stRules = rules.stream;
      final ua = loaded.config.userAgent;

      // Step 1: Fetch servers list HTML
      final url = rules.resolveEndpoint('servers', {'episode_id': episodeId});
      final resp = await dio.get<Map<String, dynamic>>(
        url,
        options: Options(headers: {'User-Agent': ua}),
      );

      final htmlContent = resp.data?[stRules.responseHtmlKey] as String? ?? '';
      final doc = Document.html(htmlContent);

      final targetType = dub ? 'dub' : 'sub';
      final itemSel = stRules.serverItemSelector;
      final typeAttr = stRules.serverTypeAttr;
      final nameAttr = stRules.serverNameAttr;
      final prefName = stRules.preferredServerName;

      Element? serverEl;
      if (prefName.isNotEmpty) {
        serverEl = doc.querySelector('$itemSel[$typeAttr="$targetType"][$nameAttr="$prefName"]');
      }
      serverEl ??= doc.querySelector('$itemSel[$typeAttr="$targetType"]');
      if (prefName.isNotEmpty) {
        serverEl ??= doc.querySelector('$itemSel[$nameAttr="$prefName"]');
      }
      serverEl ??= doc.querySelector(itemSel);

      if (serverEl == null) {
        throw EpisodeNotAvailableException(
          'No streaming servers found for episode $episodeId. It may not have been released or uploaded yet. Try turning on a VPN if you think it has already aired.',
        );
      }

      final hash = serverEl.attributes[stRules.hashAttr] ?? '';
      if (hash.isEmpty) {
        throw EpisodeNotAvailableException(
          'Streaming server has no playable video hash for episode $episodeId. Try turning on a VPN if it has already aired.',
        );
      }

      // Step 2: Base64 decode embed URL
      final embedUrl = utf8.decode(base64Decode(hash));
      final embedUri = Uri.parse(embedUrl);
      final embedReferer = '${embedUri.scheme}://${embedUri.host}/';

      // Step 3: Fetch embed page and extract obfuscated payload
      final embedPageResp = await dio.get<String>(
        embedUrl,
        options: Options(
          headers: {
            'User-Agent': ua,
            'Referer': embedReferer,
          },
          responseType: ResponseType.plain,
          validateStatus: (status) => status != null && status < 500,
        ),
      );

      final embedHtml = embedPageResp.data ?? '';

      // Check for explicit 404 / unreleased episode notices configured in rules
      final isNotFound = embedPageResp.statusCode == 404 ||
          stRules.notFoundMarkers.any((marker) => marker.isNotEmpty && embedHtml.contains(marker));
      if (isNotFound) {
        throw const EpisodeNotAvailableException(
          'This episode has not been uploaded yet or is not currently available from the streaming host. Try turning on a VPN if you think it has already aired.',
        );
      }

      final pMatch = RegExp(stRules.blobRegex).firstMatch(embedHtml);

      String masterM3u8Url = '';
      final subtitles = <SubtitleTrack>[];
      int? introStart;
      int? introEnd;

      if (pMatch != null && pMatch.groupCount >= 1) {
        final blob = pMatch.group(1)!;
        // Step 4: Deobfuscate JSON payload with XOR key from remote config
        final deobfuscatedJson = deobfuscateBlob(blob, xorKey: stRules.xorKey);
        if (deobfuscatedJson.isNotEmpty) {
          try {
            final data = jsonDecode(deobfuscatedJson) as Map<String, dynamic>;
            masterM3u8Url = _firstJsonString(data, stRules.srcJsonKeys);

            if (stRules.subtitlesJsonKey.isNotEmpty && data[stRules.subtitlesJsonKey] is List) {
              for (final sub in data[stRules.subtitlesJsonKey] as List) {
                if (sub is Map<String, dynamic>) {
                  final src = _firstJsonString(sub, stRules.subtitleUrlKeys);
                  final lang = _firstJsonString(sub, stRules.subtitleLabelKeys);
                  if (src.isNotEmpty) {
                    final label = lang.isNotEmpty ? lang : 'English';
                    subtitles.add(SubtitleTrack(url: src, language: label, label: label));
                  }
                }
              }
            }

            if (stRules.skipJsonKey.isNotEmpty && data[stRules.skipJsonKey] is Map<String, dynamic>) {
              final skip = data[stRules.skipJsonKey] as Map<String, dynamic>;
              if (stRules.introStartKey.isNotEmpty) {
                introStart = (skip[stRules.introStartKey] as num?)?.toInt();
              }
              if (stRules.introEndKey.isNotEmpty) {
                introEnd = (skip[stRules.introEndKey] as num?)?.toInt();
              }
            }
          } catch (e) {
            print('Deobfuscated JSON parse note: $e');
          }
        }
      }

      // Fallback: search for direct .m3u8 URL in embed HTML
      if (masterM3u8Url.isEmpty && stRules.directM3u8Regex.isNotEmpty) {
        final m3u8Match = RegExp(stRules.directM3u8Regex).firstMatch(embedHtml);
        if (m3u8Match != null && m3u8Match.groupCount >= 1) {
          masterM3u8Url = m3u8Match.group(1)!;
        }
      }

      if (masterM3u8Url.isEmpty) {
        throw const EpisodeNotAvailableException(
          'Could not locate playable stream source in embed player. Episode may be upcoming or not yet uploaded. Try turning on a VPN if you think it has already aired.',
        );
      }

      // Step 5: Fetch master playlist to parse qualities (1080p, 720p, etc.)
      final playlistHeaders = {
        'User-Agent': ua,
        'Referer': embedReferer,
      };

      final playlistResp = await dio.get<String>(
        masterM3u8Url,
        options: Options(
          headers: playlistHeaders,
          responseType: ResponseType.plain,
        ),
      );

      final playlistText = playlistResp.data ?? '';
      final sources = <VideoSource>[];

      sources.add(
        VideoSource(
          url: masterM3u8Url,
          quality: 'Auto',
          isHls: true,
          serverName: 'Stream Server 1 (Adaptive)',
          headers: playlistHeaders,
        ),
      );

      final streamLines = playlistText.split('\n');
      final baseM3u8Dir = masterM3u8Url.substring(0, masterM3u8Url.lastIndexOf('/'));

      for (var i = 0; i < streamLines.length; i++) {
        final line = streamLines[i].trim();
        if (line.startsWith('#EXT-X-STREAM-INF:')) {
          final resMatch = RegExp(r'RESOLUTION=\d+x(\d+)').firstMatch(line);
          final quality = resMatch != null ? '${resMatch.group(1)}p' : 'Unknown';

          if (i + 1 < streamLines.length) {
            var streamUrl = streamLines[i + 1].trim();
            if (!streamUrl.startsWith('http')) {
              streamUrl = '$baseM3u8Dir/$streamUrl';
            }

            sources.add(
              VideoSource(
                url: streamUrl,
                quality: quality,
                isHls: true,
                serverName: 'Stream Server 1 ($quality)',
                headers: playlistHeaders,
              ),
            );
          }
        }
      }

      return StreamBundle(
        episodeId: episodeId,
        animeId: episodeId,
        episodeNumber: 1,
        sources: sources,
        subtitles: subtitles,
        introStart: introStart ?? 0,
        introEnd: introEnd ?? 85,
      );
    } catch (e) {
      print('Primary Provider getStreamSources error: $e');
      rethrow;
    }
  }
}
