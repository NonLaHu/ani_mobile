# Contributing to ani-mobile

Thank you for helping keep `ani-mobile` fast, free, and working smoothly!

---

## 🔄 Updating Scraping Rules (`scraping_logic.json`) — No App Rebuild Needed!

`ani-mobile` does **not** hardcode scraping domains, API endpoints, CSS selectors, regex patterns, or deobfuscation keys inside the Flutter binary. Instead, the app fetches [`scraping_logic.json`](scraping_logic.json) directly from GitHub once every 24 hours (with local offline caching and a manual **Refresh** button in **Settings → Remote Scraping Rules**).

This means **if a provider changes its domain, HTML layout, or stream extractor, you can fix it for all users with a simple JSON Pull Request — no Flutter build or APK update required!**

### How to Submit a Scraping Rule Fix

1. Fork this repository and edit [`scraping_logic.json`](scraping_logic.json).
2. Update the relevant fields:
   - `rules_version`: Bump the date/version string (e.g., `"2026.12.07"` or `"2026.12.07-2"`).
   - `updated_at`: Set the ISO-8601 UTC timestamp.
   - `user_agent`: Update if upstream CDNs require a newer browser User-Agent.
   - `providers.primary` / `providers.secondary`:
     - `base_url` / `ajax_url`: Rotate to the active working domain.
     - `endpoints`: Update URL templates (placeholders such as `{base_url}`, `{query}`, `{anime_id}`, `{numeric_id}`, `{episode_id}` are interpolated dynamically).
     - `search`, `details`, `episodes`: Update CSS selectors and HTML attribute names.
     - `stream`: Update `server_item_selector`, `preferred_server_name`, `blob_regex`, `xor_key`, `direct_m3u8_regex`, JSON key lists, or `not_found_markers`.
3. Validate JSON syntax:
   ```bash
   python3 -m json.tool scraping_logic.json > /dev/null
   ```
4. If you have Flutter installed, run the test suite to verify `ScrapingConfig.fromJson` accepts your changes:
   ```bash
   flutter test
   ```
5. Open a Pull Request explaining:
   - Which provider/endpoint changed
   - What symptoms occurred before the fix
   - Confirmation that search, episode listing, and stream extraction work with the new rules

> [!IMPORTANT]
> Do **not** hardcode provider domains, selectors, or extraction keys back into Dart source files under `lib/`. All provider-specific scraping rules must live in [`scraping_logic.json`](scraping_logic.json).

---

## 🛠️ Contributing App Code (Flutter / Dart / Android)

1. Ensure you have Flutter SDK `>=3.19.0` (Dart `>=3.3.0`).
2. Install dependencies and run tests:
   ```bash
   flutter pub get
   flutter test
   flutter analyze
   ```
3. Keep changes focused and add unit/widget tests in `test/unit_test.dart` or `test/widget_test.dart` for new logic.
4. Open a clear Pull Request with screenshots or logs if changing UI or playback/download behavior.
