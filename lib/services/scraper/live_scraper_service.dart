import '../../models/anime.dart';
import '../../models/episode.dart';
import '../../models/scraping_config.dart';
import '../../models/video_source.dart';
import 'anime_scraper_service.dart';
import 'base_scraper.dart';
import 'scraping_rules_service.dart';

/// Secondary live scraper driven dynamically by remote `scraping_logic.json`.
///
/// All domains, AJAX endpoints, CSS selectors, and regex patterns are fetched
/// via [ScrapingRulesService] so broken mirrors can be fixed in GitHub without
/// releasing a new app binary.
class LiveScraperService extends BaseScraper implements AnimeScraperService {
  final ScrapingRulesService _rulesService;

  @override
  String get name => _rulesService.currentConfig?.secondary?.name ?? 'Secondary Provider';

  LiveScraperService({
    required ScrapingRulesService rulesService,
    super.customDio,
  }) : _rulesService = rulesService;

  Future<({ScrapingConfig config, SecondaryProviderRules rules})> _loadRules() async {
    final config = await _rulesService.requireConfig();
    final rules = config.secondary;
    if (rules == null) {
      throw const ScrapingRulesUnavailableException(
        'Secondary provider configuration is missing from scraping_logic.json.',
      );
    }
    return (config: config, rules: rules);
  }

  @override
  Future<List<Anime>> searchAnime(String query) async {
    try {
      final loaded = await _loadRules();
      final rules = loaded.rules;
      final sRules = rules.search;
      final searchUrl = rules.resolveEndpoint('search');
      final queryParam = rules.endpoints['search_query_param'] ?? 'keyword';

      final doc = await fetchHtml(
        searchUrl,
        headers: {'User-Agent': loaded.config.userAgent},
        queryParameters: {queryParam: query},
      );

      final animeList = <Anime>[];
      final elements = doc.querySelectorAll(sRules.itemSelector);

      for (final el in elements) {
        final titleEl = el.querySelector(sRules.titleSelector);
        final imgEl = el.querySelector(sRules.posterSelector);
        final releasedEl = sRules.releasedSelector.isNotEmpty
            ? el.querySelector(sRules.releasedSelector)
            : null;

        final title = titleEl?.attributes[sRules.titleAttr] ?? titleEl?.text.trim() ?? '';
        final href = titleEl?.attributes[sRules.hrefAttr] ?? '';
        final id = sRules.categoryPrefix.isNotEmpty
            ? href.replaceAll(sRules.categoryPrefix, '').trim()
            : href.trim();
        final cover = imgEl?.attributes[sRules.posterAttr] ?? '';
        final released = sRules.releasedPrefix.isNotEmpty
            ? (releasedEl?.text.replaceAll(sRules.releasedPrefix, '').trim() ?? '')
            : (releasedEl?.text.trim() ?? '');

        if (id.isNotEmpty && title.isNotEmpty) {
          animeList.add(
            Anime(
              id: id,
              title: title,
              coverImage: cover,
              synopsis: 'Click to load full synopsis and episodes from ${rules.name}.',
              releaseYear: released,
              hasSub: !title.toLowerCase().contains('(dub)'),
              hasDub: title.toLowerCase().contains('(dub)'),
            ),
          );
        }
      }

      return animeList;
    } catch (e) {
      print('Live scraper search error: $e');
      if (e is ScrapingRulesUnavailableException) rethrow;
      return [];
    }
  }

  @override
  Future<List<Anime>> getTrendingAnime() async {
    try {
      final loaded = await _loadRules();
      final rules = loaded.rules;
      final sRules = rules.search;
      final doc = await fetchHtml(
        rules.resolveEndpoint('trending'),
        headers: {'User-Agent': loaded.config.userAgent},
      );
      final elements = doc.querySelectorAll(sRules.itemSelector);
      final list = <Anime>[];

      for (final el in elements.take(15)) {
        final titleEl = el.querySelector(sRules.titleSelector);
        final imgEl = el.querySelector(sRules.posterSelector);
        final title = titleEl?.attributes[sRules.titleAttr] ?? titleEl?.text.trim() ?? '';
        final href = titleEl?.attributes[sRules.hrefAttr] ?? '';
        final id = sRules.categoryPrefix.isNotEmpty
            ? href.replaceAll(sRules.categoryPrefix, '').trim()
            : href.trim();
        final cover = imgEl?.attributes[sRules.posterAttr] ?? '';

        if (id.isNotEmpty && title.isNotEmpty) {
          list.add(
            Anime(
              id: id,
              title: title,
              coverImage: cover,
              synopsis: 'Popular anime series currently trending on ${rules.name}.',
              status: 'Popular',
            ),
          );
        }
      }
      return list;
    } catch (e) {
      print('Trending error: $e');
      if (e is ScrapingRulesUnavailableException) rethrow;
      return [];
    }
  }

  @override
  Future<Anime> getAnimeDetails(String animeId) async {
    try {
      final loaded = await _loadRules();
      final rules = loaded.rules;
      final dRules = rules.details;

      final doc = await fetchHtml(
        rules.resolveEndpoint('category', {'anime_id': animeId}),
        headers: {'User-Agent': loaded.config.userAgent},
      );
      final bodyEl = doc.querySelector(dRules.bodySelector);

      final title = bodyEl?.querySelector(dRules.titleSelector)?.text.trim() ?? animeId;
      final cover = bodyEl?.querySelector(dRules.posterSelector)?.attributes[dRules.posterAttr] ?? '';

      String synopsis = 'No synopsis available.';
      if (dRules.typeSelector.isNotEmpty) {
        final pDesc = bodyEl?.querySelectorAll(dRules.typeSelector);
        if (pDesc != null) {
          for (final p in pDesc) {
            if (dRules.plotSummaryPrefix.isEmpty || p.text.contains(dRules.plotSummaryPrefix)) {
              synopsis = p.text.replaceAll(dRules.plotSummaryPrefix, '').trim();
              break;
            }
          }
        }
      }

      final genres = <String>[];
      if (dRules.genreSelector.isNotEmpty) {
        final genreLinks = bodyEl?.querySelectorAll(dRules.genreSelector);
        if (genreLinks != null) {
          for (final g in genreLinks) {
            final t = g.text.replaceAll(',', '').trim();
            if (t.isNotEmpty) genres.add(t);
          }
        }
      }

      return Anime(
        id: animeId,
        title: title,
        coverImage: cover,
        synopsis: cleanHtmlText(synopsis),
        genres: genres,
        hasSub: true,
        hasDub: true,
      );
    } catch (e) {
      print('Anime details error: $e');
      return Anime(
        id: animeId,
        title: animeId,
        coverImage: '',
        synopsis: 'Failed to load details from provider.',
      );
    }
  }

  @override
  Future<List<Episode>> getEpisodes(String animeId, {bool dub = false}) async {
    try {
      final loaded = await _loadRules();
      final rules = loaded.rules;
      final epRules = rules.episodes;

      final pageDoc = await fetchHtml(
        rules.resolveEndpoint('category', {'anime_id': animeId}),
        headers: {'User-Agent': loaded.config.userAgent},
      );
      final movieId = pageDoc.querySelector(epRules.movieIdSelector)?.attributes['value'] ?? '';
      final defaultEp = pageDoc.querySelector(epRules.defaultEpSelector)?.attributes['value'] ?? '0';
      final alias = pageDoc.querySelector(epRules.aliasSelector)?.attributes['value'] ?? animeId;

      if (movieId.isEmpty) {
        return [];
      }

      final epAjaxUrl = rules.resolveEndpoint('episode_list', {
        'movie_id': movieId,
        'default_ep': defaultEp,
        'alias': alias,
      });

      final epDoc = await fetchHtml(
        epAjaxUrl,
        headers: {'User-Agent': loaded.config.userAgent},
      );
      final epElements = epDoc.querySelectorAll(epRules.itemSelector);

      final episodes = <Episode>[];
      for (final el in epElements.reversed) {
        final href = el.attributes['href']?.trim() ?? '';
        final epId = href.startsWith('/') ? href.substring(1) : href;
        final nameEl = el.querySelector(epRules.nameSelector);
        final rawNum = epRules.nameStripPrefix.isNotEmpty
            ? (nameEl?.text.replaceAll(epRules.nameStripPrefix, '').trim() ?? '1')
            : (nameEl?.text.trim() ?? '1');
        final epNum = int.tryParse(rawNum) ?? episodes.length + 1;

        episodes.add(
          Episode(
            id: epId,
            animeId: animeId,
            number: epNum,
            title: 'Episode $epNum',
            isDub: dub,
            isSub: !dub,
          ),
        );
      }

      return episodes;
    } catch (e) {
      print('Episodes error: $e');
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

      final episodeUrl = rules.resolveEndpoint('episode_page', {'episode_id': episodeId});
      final doc = await fetchHtml(
        episodeUrl,
        headers: {'User-Agent': ua},
      );
      final iframe = doc.querySelector(stRules.iframeSelector);
      var iframeUrl = iframe?.attributes[stRules.iframeAttr] ?? '';

      if (iframeUrl.startsWith('//')) {
        iframeUrl = 'https:$iframeUrl';
      }

      if (iframeUrl.isEmpty) {
        throw EpisodeNotAvailableException(
          'No video iframe player found for episode $episodeId. Try turning on a VPN if you think it has already aired.',
        );
      }

      final embedDoc = await fetchHtml(
        iframeUrl,
        headers: buildHeaders(referer: '${rules.baseUrl}/', userAgent: ua),
      );

      final embedUri = Uri.parse(iframeUrl);
      final embedReferer = '${embedUri.scheme}://${embedUri.host}/';

      final sources = <VideoSource>[];
      final htmlContent = embedDoc.outerHtml;
      final m3u8Match = RegExp(stRules.m3u8Regex).firstMatch(htmlContent);

      if (m3u8Match != null && m3u8Match.groupCount >= 1) {
        final m3u8Url = m3u8Match.group(1)!;
        sources.add(
          VideoSource(
            url: m3u8Url,
            quality: 'Auto (HLS)',
            isHls: true,
            serverName: embedUri.host,
            headers: buildHeaders(referer: embedReferer, userAgent: ua),
          ),
        );
      }

      if (sources.isEmpty) {
        throw const EpisodeNotAvailableException(
          'No playable stream source could be extracted from the secondary provider. Try turning on a VPN if you think it has already aired.',
        );
      }

      final epNum = int.tryParse(episodeId.split('-episode-').last) ?? 1;

      return StreamBundle(
        episodeId: episodeId,
        animeId: episodeId.split('-episode-').first,
        episodeNumber: epNum,
        sources: sources,
        introStart: 0,
        introEnd: 85,
      );
    } catch (e) {
      print('Stream extraction error: $e');
      rethrow;
    }
  }
}
