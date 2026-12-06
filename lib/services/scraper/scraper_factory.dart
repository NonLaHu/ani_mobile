import 'anime_scraper_service.dart';
import 'demo_scraper_service.dart';
import 'hianime_scraper_service.dart';
import 'live_scraper_service.dart';
import 'scraping_rules_service.dart';

enum ScraperType {
  hianime,
  demo,
  live,
}

/// Factory utility to instantiate and switch scraper providers backed by remote scraping rules
class ScraperFactory {
  static AnimeScraperService getScraper(
    ScraperType type, {
    required ScrapingRulesService rulesService,
  }) {
    switch (type) {
      case ScraperType.hianime:
        return HiAnimeScraperService(rulesService: rulesService);
      case ScraperType.demo:
        return DemoScraperService();
      case ScraperType.live:
        return LiveScraperService(rulesService: rulesService);
    }
  }
}
