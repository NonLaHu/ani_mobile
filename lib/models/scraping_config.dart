/// Data models parsed strictly from remote `scraping_logic.json`.
///
/// No scraping domains, CSS selectors, regexes, or deobfuscation keys are
/// hardcoded in the application binary; all rules are loaded dynamically.
class ScrapingConfig {
  final int schemaVersion;
  final String rulesVersion;
  final String updatedAt;
  final String userAgent;
  final PrimaryProviderRules? primary;
  final SecondaryProviderRules? secondary;

  const ScrapingConfig({
    required this.schemaVersion,
    required this.rulesVersion,
    required this.updatedAt,
    required this.userAgent,
    this.primary,
    this.secondary,
  });

  factory ScrapingConfig.fromJson(Map<String, dynamic> json) {
    final providers = (json['providers'] as Map?)?.cast<String, dynamic>() ?? const {};
    final primaryMap = (providers['primary'] as Map?)?.cast<String, dynamic>();
    final secondaryMap = (providers['secondary'] as Map?)?.cast<String, dynamic>();

    final userAgent = (json['user_agent'] as String? ?? '').trim();
    if (userAgent.isEmpty || (primaryMap == null && secondaryMap == null)) {
      throw const FormatException('Invalid scraping_logic.json payload: missing user_agent or providers');
    }

    return ScrapingConfig(
      schemaVersion: (json['schema_version'] as num?)?.toInt() ?? 1,
      rulesVersion: (json['rules_version'] as String? ?? 'unknown').trim(),
      updatedAt: (json['updated_at'] as String? ?? '').trim(),
      userAgent: userAgent,
      primary: primaryMap != null ? PrimaryProviderRules.fromJson(primaryMap) : null,
      secondary: secondaryMap != null ? SecondaryProviderRules.fromJson(secondaryMap) : null,
    );
  }

  /// Replaces `{key}` placeholders in an endpoint template.
  static String formatTemplate(String template, Map<String, String> vars) {
    var result = template;
    for (final entry in vars.entries) {
      result = result.replaceAll('{${entry.key}}', entry.value);
    }
    return result;
  }
}

class PrimaryProviderRules {
  final String name;
  final String baseUrl;
  final String trendingQuery;
  final Map<String, String> endpoints;
  final PrimarySearchRules search;
  final PrimaryDetailsRules details;
  final PrimaryEpisodesRules episodes;
  final PrimaryStreamRules stream;

  const PrimaryProviderRules({
    required this.name,
    required this.baseUrl,
    required this.trendingQuery,
    required this.endpoints,
    required this.search,
    required this.details,
    required this.episodes,
    required this.stream,
  });

  factory PrimaryProviderRules.fromJson(Map<String, dynamic> json) {
    final baseUrl = _requireString(json, 'base_url');
    return PrimaryProviderRules(
      name: (json['name'] as String? ?? 'Primary Provider').trim(),
      baseUrl: baseUrl,
      trendingQuery: (json['trending_query'] as String? ?? '').trim(),
      endpoints: _stringMap(json['endpoints']),
      search: PrimarySearchRules.fromJson(_requireMap(json, 'search')),
      details: PrimaryDetailsRules.fromJson(_requireMap(json, 'details')),
      episodes: PrimaryEpisodesRules.fromJson(_requireMap(json, 'episodes')),
      stream: PrimaryStreamRules.fromJson(_requireMap(json, 'stream')),
    );
  }

  String resolveEndpoint(String key, [Map<String, String> params = const {}]) {
    final template = endpoints[key] ?? '';
    if (template.isEmpty) {
      throw FormatException('Missing endpoint "$key" in primary provider rules');
    }
    return ScrapingConfig.formatTemplate(template, {
      'base_url': baseUrl,
      ...params,
    });
  }
}

class PrimarySearchRules {
  final List<String> removeSelectors;
  final String itemSelector;
  final String titleSelector;
  final String titleAttr;
  final String hrefAttr;
  final String posterSelector;
  final List<String> posterAttrs;
  final String subBadgeSelector;
  final String dubBadgeSelector;
  final String epsBadgeSelector;

  const PrimarySearchRules({
    required this.removeSelectors,
    required this.itemSelector,
    required this.titleSelector,
    required this.titleAttr,
    required this.hrefAttr,
    required this.posterSelector,
    required this.posterAttrs,
    required this.subBadgeSelector,
    required this.dubBadgeSelector,
    required this.epsBadgeSelector,
  });

  factory PrimarySearchRules.fromJson(Map<String, dynamic> json) {
    return PrimarySearchRules(
      removeSelectors: _stringList(json['remove_selectors']),
      itemSelector: _requireString(json, 'item_selector'),
      titleSelector: _requireString(json, 'title_selector'),
      titleAttr: _requireString(json, 'title_attr'),
      hrefAttr: _requireString(json, 'href_attr'),
      posterSelector: _requireString(json, 'poster_selector'),
      posterAttrs: _stringList(json['poster_attrs']),
      subBadgeSelector: (json['sub_badge_selector'] as String? ?? '').trim(),
      dubBadgeSelector: (json['dub_badge_selector'] as String? ?? '').trim(),
      epsBadgeSelector: (json['eps_badge_selector'] as String? ?? '').trim(),
    );
  }
}

class PrimaryDetailsRules {
  final List<String> titleSelectors;
  final String posterSelector;
  final List<String> posterAttrs;
  final String synopsisSelector;
  final String genresSelector;
  final String japaneseTitleSelector;

  const PrimaryDetailsRules({
    required this.titleSelectors,
    required this.posterSelector,
    required this.posterAttrs,
    required this.synopsisSelector,
    required this.genresSelector,
    required this.japaneseTitleSelector,
  });

  factory PrimaryDetailsRules.fromJson(Map<String, dynamic> json) {
    return PrimaryDetailsRules(
      titleSelectors: _stringList(json['title_selectors']),
      posterSelector: _requireString(json, 'poster_selector'),
      posterAttrs: _stringList(json['poster_attrs']),
      synopsisSelector: (json['synopsis_selector'] as String? ?? '').trim(),
      genresSelector: (json['genres_selector'] as String? ?? '').trim(),
      japaneseTitleSelector: (json['japanese_title_selector'] as String? ?? '').trim(),
    );
  }
}

class PrimaryEpisodesRules {
  final String responseHtmlKey;
  final String itemSelector;
  final String numberAttr;
  final String idAttr;
  final String titleAttr;

  const PrimaryEpisodesRules({
    required this.responseHtmlKey,
    required this.itemSelector,
    required this.numberAttr,
    required this.idAttr,
    required this.titleAttr,
  });

  factory PrimaryEpisodesRules.fromJson(Map<String, dynamic> json) {
    return PrimaryEpisodesRules(
      responseHtmlKey: _requireString(json, 'response_html_key'),
      itemSelector: _requireString(json, 'item_selector'),
      numberAttr: _requireString(json, 'number_attr'),
      idAttr: _requireString(json, 'id_attr'),
      titleAttr: _requireString(json, 'title_attr'),
    );
  }
}

class PrimaryStreamRules {
  final String responseHtmlKey;
  final String serverItemSelector;
  final String serverTypeAttr;
  final String serverNameAttr;
  final String preferredServerName;
  final String hashAttr;
  final String blobRegex;
  final String xorKey;
  final String directM3u8Regex;
  final List<String> srcJsonKeys;
  final String subtitlesJsonKey;
  final List<String> subtitleUrlKeys;
  final List<String> subtitleLabelKeys;
  final String skipJsonKey;
  final String introStartKey;
  final String introEndKey;
  final List<String> notFoundMarkers;

  const PrimaryStreamRules({
    required this.responseHtmlKey,
    required this.serverItemSelector,
    required this.serverTypeAttr,
    required this.serverNameAttr,
    required this.preferredServerName,
    required this.hashAttr,
    required this.blobRegex,
    required this.xorKey,
    required this.directM3u8Regex,
    required this.srcJsonKeys,
    required this.subtitlesJsonKey,
    required this.subtitleUrlKeys,
    required this.subtitleLabelKeys,
    required this.skipJsonKey,
    required this.introStartKey,
    required this.introEndKey,
    required this.notFoundMarkers,
  });

  factory PrimaryStreamRules.fromJson(Map<String, dynamic> json) {
    return PrimaryStreamRules(
      responseHtmlKey: _requireString(json, 'response_html_key'),
      serverItemSelector: _requireString(json, 'server_item_selector'),
      serverTypeAttr: _requireString(json, 'server_type_attr'),
      serverNameAttr: _requireString(json, 'server_name_attr'),
      preferredServerName: (json['preferred_server_name'] as String? ?? '').trim(),
      hashAttr: _requireString(json, 'hash_attr'),
      blobRegex: _requireString(json, 'blob_regex'),
      xorKey: (json['xor_key'] as String? ?? '').trim(),
      directM3u8Regex: _requireString(json, 'direct_m3u8_regex'),
      srcJsonKeys: _stringList(json['src_json_keys']),
      subtitlesJsonKey: (json['subtitles_json_key'] as String? ?? '').trim(),
      subtitleUrlKeys: _stringList(json['subtitle_url_keys']),
      subtitleLabelKeys: _stringList(json['subtitle_label_keys']),
      skipJsonKey: (json['skip_json_key'] as String? ?? '').trim(),
      introStartKey: (json['intro_start_key'] as String? ?? '').trim(),
      introEndKey: (json['intro_end_key'] as String? ?? '').trim(),
      notFoundMarkers: _stringList(json['not_found_markers']),
    );
  }
}

class SecondaryProviderRules {
  final String name;
  final String baseUrl;
  final String ajaxUrl;
  final Map<String, String> endpoints;
  final SecondarySearchRules search;
  final SecondaryDetailsRules details;
  final SecondaryEpisodesRules episodes;
  final SecondaryStreamRules stream;

  const SecondaryProviderRules({
    required this.name,
    required this.baseUrl,
    required this.ajaxUrl,
    required this.endpoints,
    required this.search,
    required this.details,
    required this.episodes,
    required this.stream,
  });

  factory SecondaryProviderRules.fromJson(Map<String, dynamic> json) {
    return SecondaryProviderRules(
      name: (json['name'] as String? ?? 'Secondary Provider').trim(),
      baseUrl: _requireString(json, 'base_url'),
      ajaxUrl: (json['ajax_url'] as String? ?? '').trim(),
      endpoints: _stringMap(json['endpoints']),
      search: SecondarySearchRules.fromJson(_requireMap(json, 'search')),
      details: SecondaryDetailsRules.fromJson(_requireMap(json, 'details')),
      episodes: SecondaryEpisodesRules.fromJson(_requireMap(json, 'episodes')),
      stream: SecondaryStreamRules.fromJson(_requireMap(json, 'stream')),
    );
  }

  String resolveEndpoint(String key, [Map<String, String> params = const {}]) {
    final template = endpoints[key] ?? '';
    if (template.isEmpty) {
      throw FormatException('Missing endpoint "$key" in secondary provider rules');
    }
    return ScrapingConfig.formatTemplate(template, {
      'base_url': baseUrl,
      'ajax_url': ajaxUrl,
      ...params,
    });
  }
}

class SecondarySearchRules {
  final String itemSelector;
  final String titleSelector;
  final String titleAttr;
  final String hrefAttr;
  final String categoryPrefix;
  final String posterSelector;
  final String posterAttr;
  final String releasedSelector;
  final String releasedPrefix;

  const SecondarySearchRules({
    required this.itemSelector,
    required this.titleSelector,
    required this.titleAttr,
    required this.hrefAttr,
    required this.categoryPrefix,
    required this.posterSelector,
    required this.posterAttr,
    required this.releasedSelector,
    required this.releasedPrefix,
  });

  factory SecondarySearchRules.fromJson(Map<String, dynamic> json) {
    return SecondarySearchRules(
      itemSelector: _requireString(json, 'item_selector'),
      titleSelector: _requireString(json, 'title_selector'),
      titleAttr: _requireString(json, 'title_attr'),
      hrefAttr: _requireString(json, 'href_attr'),
      categoryPrefix: (json['category_prefix'] as String? ?? '').trim(),
      posterSelector: _requireString(json, 'poster_selector'),
      posterAttr: _requireString(json, 'poster_attr'),
      releasedSelector: (json['released_selector'] as String? ?? '').trim(),
      releasedPrefix: (json['released_prefix'] as String? ?? '').trim(),
    );
  }
}

class SecondaryDetailsRules {
  final String bodySelector;
  final String titleSelector;
  final String posterSelector;
  final String posterAttr;
  final String typeSelector;
  final String plotSummaryPrefix;
  final String genreSelector;

  const SecondaryDetailsRules({
    required this.bodySelector,
    required this.titleSelector,
    required this.posterSelector,
    required this.posterAttr,
    required this.typeSelector,
    required this.plotSummaryPrefix,
    required this.genreSelector,
  });

  factory SecondaryDetailsRules.fromJson(Map<String, dynamic> json) {
    return SecondaryDetailsRules(
      bodySelector: _requireString(json, 'body_selector'),
      titleSelector: _requireString(json, 'title_selector'),
      posterSelector: _requireString(json, 'poster_selector'),
      posterAttr: _requireString(json, 'poster_attr'),
      typeSelector: (json['type_selector'] as String? ?? '').trim(),
      plotSummaryPrefix: (json['plot_summary_prefix'] as String? ?? '').trim(),
      genreSelector: (json['genre_selector'] as String? ?? '').trim(),
    );
  }
}

class SecondaryEpisodesRules {
  final String movieIdSelector;
  final String defaultEpSelector;
  final String aliasSelector;
  final String itemSelector;
  final String nameSelector;
  final String nameStripPrefix;

  const SecondaryEpisodesRules({
    required this.movieIdSelector,
    required this.defaultEpSelector,
    required this.aliasSelector,
    required this.itemSelector,
    required this.nameSelector,
    required this.nameStripPrefix,
  });

  factory SecondaryEpisodesRules.fromJson(Map<String, dynamic> json) {
    return SecondaryEpisodesRules(
      movieIdSelector: _requireString(json, 'movie_id_selector'),
      defaultEpSelector: _requireString(json, 'default_ep_selector'),
      aliasSelector: _requireString(json, 'alias_selector'),
      itemSelector: _requireString(json, 'item_selector'),
      nameSelector: _requireString(json, 'name_selector'),
      nameStripPrefix: (json['name_strip_prefix'] as String? ?? '').trim(),
    );
  }
}

class SecondaryStreamRules {
  final String iframeSelector;
  final String iframeAttr;
  final String m3u8Regex;

  const SecondaryStreamRules({
    required this.iframeSelector,
    required this.iframeAttr,
    required this.m3u8Regex,
  });

  factory SecondaryStreamRules.fromJson(Map<String, dynamic> json) {
    return SecondaryStreamRules(
      iframeSelector: _requireString(json, 'iframe_selector'),
      iframeAttr: _requireString(json, 'iframe_attr'),
      m3u8Regex: _requireString(json, 'm3u8_regex'),
    );
  }
}

String _requireString(Map<String, dynamic> json, String key) {
  final val = (json[key] as String? ?? '').trim();
  if (val.isEmpty) {
    throw FormatException('Missing required string field "$key" in scraping_logic.json');
  }
  return val;
}

Map<String, dynamic> _requireMap(Map<String, dynamic> json, String key) {
  final val = json[key];
  if (val is! Map) {
    throw FormatException('Missing required object "$key" in scraping_logic.json');
  }
  return val.cast<String, dynamic>();
}

Map<String, String> _stringMap(dynamic value) {
  if (value is! Map) return const {};
  final result = <String, String>{};
  for (final entry in value.entries) {
    if (entry.key is String && entry.value is String) {
      result[entry.key as String] = entry.value as String;
    }
  }
  return result;
}

List<String> _stringList(dynamic value) {
  if (value is! List) return const [];
  return value.whereType<String>().toList();
}
