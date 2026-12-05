import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import 'package:saboor_browser/services/prefs_store.dart';

/// Where the weather is for. Only the rounded coordinates ever leave the
/// device; no account, cookie, address bar or history is attached.
class WeatherLocation {
  const WeatherLocation({
    required this.name,
    required this.latitude,
    required this.longitude,
    this.region = '',
  });

  final String name;

  /// Country, or "Region, Country": shown under the city in the picker.
  final String region;
  final double latitude;
  final double longitude;

  String get label => region.isEmpty ? name : '$name, $region';

  Map<String, Object?> toJson() => {
    'name': name,
    'region': region,
    'lat': latitude,
    'lon': longitude,
  };

  /// Null for anything that is not a usable place (settings come from storage
  /// and are not trusted).
  static WeatherLocation? fromJson(Object? json) {
    if (json is! Map) return null;
    final name = json['name'];
    final lat = json['lat'];
    final lon = json['lon'];
    if (name is! String || name.trim().isEmpty || name.length > 80) return null;
    if (lat is! num || lon is! num) return null;
    if (!lat.isFinite || !lon.isFinite) return null;
    if (lat < -90 || lat > 90 || lon < -180 || lon > 180) return null;
    final region = json['region'];
    return WeatherLocation(
      name: name.trim(),
      region: region is String && region.length <= 80 ? region.trim() : '',
      latitude: lat.toDouble(),
      longitude: lon.toDouble(),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is WeatherLocation &&
      other.name == name &&
      other.latitude == latitude &&
      other.longitude == longitude;

  @override
  int get hashCode => Object.hash(name, latitude, longitude);
}

/// Islamabad, Pakistan: the card's default city.
const WeatherLocation kDefaultWeatherLocation = WeatherLocation(
  name: 'Islamabad',
  region: 'Pakistan',
  latitude: 33.6844,
  longitude: 73.0479,
);

enum WeatherKind { clear, partlyCloudy, cloudy, fog, drizzle, rain, snow, thunder }

class WeatherCondition {
  const WeatherCondition(this.kind, this.label, {required this.isDay});
  final WeatherKind kind;
  final String label;
  final bool isDay;
}

/// Maps a WMO weather code (what Open-Meteo reports) to something showable.
WeatherCondition conditionFor(int code, {required bool isDay}) {
  WeatherCondition c(WeatherKind k, String label) =>
      WeatherCondition(k, label, isDay: isDay);
  switch (code) {
    case 0:
      return c(WeatherKind.clear, isDay ? 'Sunny' : 'Clear');
    case 1:
      return c(WeatherKind.clear, isDay ? 'Mostly sunny' : 'Mostly clear');
    case 2:
      return c(WeatherKind.partlyCloudy, 'Partly cloudy');
    case 3:
      return c(WeatherKind.cloudy, 'Cloudy');
    case 45:
    case 48:
      return c(WeatherKind.fog, 'Foggy');
    case 51:
    case 53:
    case 55:
    case 56:
    case 57:
      return c(WeatherKind.drizzle, 'Drizzle');
    case 61:
    case 63:
    case 65:
    case 66:
    case 67:
    case 80:
    case 81:
    case 82:
      return c(WeatherKind.rain, code == 65 || code == 82 ? 'Heavy rain' : 'Rain');
    case 71:
    case 73:
    case 75:
    case 77:
    case 85:
    case 86:
      return c(WeatherKind.snow, 'Snow');
    case 95:
    case 96:
    case 99:
      return c(WeatherKind.thunder, 'Thunderstorm');
    default:
      return c(WeatherKind.cloudy, 'Cloudy');
  }
}

/// One reading: temperatures are stored in °C and converted for display.
class WeatherSnapshot {
  const WeatherSnapshot({
    required this.temperatureC,
    required this.highC,
    required this.lowC,
    required this.code,
    required this.isDay,
    required this.fetchedAt,
  });

  final double temperatureC;
  final double highC;
  final double lowC;
  final int code;
  final bool isDay;
  final DateTime fetchedAt;

  WeatherCondition get condition => conditionFor(code, isDay: isDay);

  /// Reads an Open-Meteo `forecast` reply. Null if anything needed is missing
  /// or not a believable number.
  static WeatherSnapshot? parse(Object? json, {required DateTime now}) {
    if (json is! Map) return null;
    final current = json['current'];
    final daily = json['daily'];
    if (current is! Map || daily is! Map) return null;
    final temp = current['temperature_2m'];
    final code = current['weather_code'];
    final isDay = current['is_day'];
    final highs = daily['temperature_2m_max'];
    final lows = daily['temperature_2m_min'];
    if (temp is! num || code is! num) return null;
    if (highs is! List || highs.isEmpty || highs.first is! num) return null;
    if (lows is! List || lows.isEmpty || lows.first is! num) return null;
    final values = [temp, highs.first as num, lows.first as num];
    if (values.any((v) => !v.isFinite || v < -90 || v > 70)) return null;
    return WeatherSnapshot(
      temperatureC: temp.toDouble(),
      highC: (highs.first as num).toDouble(),
      lowC: (lows.first as num).toDouble(),
      code: code.toInt(),
      isDay: isDay is num ? isDay != 0 : true,
      fetchedAt: now,
    );
  }
}

/// A temperature as shown on the card: whole degrees, no unit letter.
String formatTemperature(double celsius, {required bool fahrenheit}) {
  final v = fahrenheit ? celsius * 9 / 5 + 32 : celsius;
  final rounded = v.round();
  return '${rounded == 0 ? 0 : rounded}°';
}

/// Fetches and decodes one JSON document, or returns null on any failure.
typedef WeatherFetch = Future<Object?> Function(Uri uri);

/// The settings storage the service needs (backed by [PrefsStore] in the app).
abstract class WeatherPrefs {
  Future<String?> getString(String key);
  Future<bool?> getBool(String key);
  Future<void> setString(String key, String value);
  Future<void> setBool(String key, bool value);
}

class _AppWeatherPrefs implements WeatherPrefs {
  const _AppWeatherPrefs();
  @override
  Future<String?> getString(String key) => PrefsStore.instance.getString(key);
  @override
  Future<bool?> getBool(String key) => PrefsStore.instance.getBool(key);
  @override
  Future<void> setString(String key, String value) =>
      PrefsStore.instance.setString(key, value);
  @override
  Future<void> setBool(String key, bool value) =>
      PrefsStore.instance.setBool(key, value);
}

enum WeatherStatus { idle, loading, ready, failed }

/// Weather for the start-page card.
///
/// Source: Open-Meteo (open-meteo.com), which needs no API key, sets no
/// cookies and keeps no profile. Only two fixed hosts are ever contacted and
/// only a city name (when searching) or rounded coordinates are sent. A key-based
/// service such as AccuWeather would need a secret shipped inside the app.
class WeatherService extends ChangeNotifier {
  WeatherService({
    WeatherFetch? fetch,
    WeatherPrefs? prefs,
    DateTime Function()? now,
  }) : _fetch = fetch ?? _fetchJson,
       _prefs = prefs ?? const _AppWeatherPrefs(),
       _now = now ?? DateTime.now;

  static final WeatherService instance = WeatherService();

  static const String forecastHost = 'api.open-meteo.com';
  static const String geocodeHost = 'geocoding-api.open-meteo.com';
  static const Duration freshFor = Duration(minutes: 15);

  static const String _kEnabled = 'weather.enabled';
  static const String _kLocation = 'weather.location';
  static const String _kFahrenheit = 'weather.fahrenheit';

  final WeatherFetch _fetch;
  final WeatherPrefs _prefs;
  final DateTime Function() _now;

  bool _loaded = false;
  Future<void>? _loading;
  bool _enabled = true;
  bool _fahrenheit = false;
  WeatherLocation _location = kDefaultWeatherLocation;
  WeatherStatus _status = WeatherStatus.idle;
  WeatherSnapshot? _snapshot;
  Future<void>? _refreshing;
  int _refreshingGeneration = 0;
  int _generation = 0;

  bool get enabled => _enabled;
  bool get fahrenheit => _fahrenheit;
  WeatherLocation get location => _location;
  WeatherStatus get status => _status;
  WeatherSnapshot? get snapshot => _snapshot;

  /// Forecast request for a place: coordinates rounded to ~1 km, which is
  /// plenty for a city and reveals nothing finer.
  static Uri forecastUri(WeatherLocation place) => Uri.https(
    forecastHost,
    '/v1/forecast',
    {
      'latitude': place.latitude.toStringAsFixed(2),
      'longitude': place.longitude.toStringAsFixed(2),
      'current': 'temperature_2m,weather_code,is_day',
      'daily': 'temperature_2m_max,temperature_2m_min',
      'timezone': 'auto',
      'forecast_days': '1',
    },
  );

  static Uri geocodeUri(String query) => Uri.https(geocodeHost, '/v1/search', {
    'name': query,
    'count': '6',
    'language': 'en',
    'format': 'json',
  });

  /// Reads the saved settings once. Safe to call repeatedly.
  Future<void> load() => _loading ??= _readSettings();

  Future<void> _readSettings() async {
    try {
      _enabled = await _prefs.getBool(_kEnabled) ?? true;
      _fahrenheit = await _prefs.getBool(_kFahrenheit) ?? false;
      final raw = await _prefs.getString(_kLocation);
      if (raw != null) {
        try {
          _location = WeatherLocation.fromJson(jsonDecode(raw)) ?? _location;
        } catch (_) {}
      }
    } catch (_) {}
    _loaded = true;
    notifyListeners();
  }

  /// Fetches the weather unless a reading from the last 15 minutes is already
  /// there ([force] skips that check). Never throws: a failure keeps the last
  /// reading if there is one.
  Future<void> refresh({bool force = false}) async {
    await load();
    if (!_enabled) return;
    final current = _snapshot;
    if (!force &&
        current != null &&
        _now().difference(current.fetchedAt) < freshFor) {
      return;
    }
    // Share a request that is already running, but only one for this city: an
    // answer for the previous city is thrown away, so it cannot stand in.
    final running = _refreshing;
    if (running != null && _refreshingGeneration == _generation) return running;
    _refreshingGeneration = _generation;
    late final Future<void> started;
    started = _doRefresh().whenComplete(() {
      if (identical(_refreshing, started)) _refreshing = null;
    });
    return _refreshing = started;
  }

  Future<void> _doRefresh() async {
    final generation = _generation;
    final place = _location;
    if (_snapshot == null) {
      _status = WeatherStatus.loading;
      notifyListeners();
    }
    WeatherSnapshot? fresh;
    try {
      fresh = WeatherSnapshot.parse(
        await _fetch(forecastUri(place)),
        now: _now(),
      );
    } catch (_) {}
    // The city was changed while this was in flight: the answer is stale.
    if (generation != _generation) return;
    if (fresh != null) {
      _snapshot = fresh;
      _status = WeatherStatus.ready;
    } else {
      _status = _snapshot == null ? WeatherStatus.failed : WeatherStatus.ready;
    }
    notifyListeners();
  }

  /// Cities matching [query] (empty for a short query or no answer).
  Future<List<WeatherLocation>> search(String query) async {
    final q = query.trim();
    if (q.length < 2 || q.length > 80) return const [];
    Object? json;
    try {
      json = await _fetch(geocodeUri(q));
    } catch (_) {
      return const [];
    }
    return parseGeocode(json);
  }

  static List<WeatherLocation> parseGeocode(Object? json) {
    if (json is! Map) return const [];
    final results = json['results'];
    if (results is! List) return const [];
    final out = <WeatherLocation>[];
    for (final r in results) {
      if (r is! Map) continue;
      final admin = r['admin1'];
      final country = r['country'];
      final parts = [
        if (admin is String && admin.isNotEmpty && admin != r['name']) admin,
        if (country is String && country.isNotEmpty) country,
      ];
      final place = WeatherLocation.fromJson({
        'name': r['name'],
        'region': parts.join(', '),
        'lat': r['latitude'],
        'lon': r['longitude'],
      });
      if (place != null && !out.contains(place)) out.add(place);
    }
    return out;
  }

  Future<void> setLocation(WeatherLocation place) async {
    if (place == _location) return;
    _location = place;
    _generation++;
    _snapshot = null;
    _status = WeatherStatus.idle;
    notifyListeners();
    try {
      await _prefs.setString(_kLocation, jsonEncode(place.toJson()));
    } catch (_) {}
    unawaited(refresh(force: true));
  }

  Future<void> setFahrenheit(bool value) async {
    if (value == _fahrenheit) return;
    _fahrenheit = value; // temperatures are kept in °C: no new request needed
    notifyListeners();
    try {
      await _prefs.setBool(_kFahrenheit, value);
    } catch (_) {}
  }

  Future<void> setEnabled(bool value) async {
    if (value == _enabled) return;
    _enabled = value;
    notifyListeners();
    try {
      await _prefs.setBool(_kEnabled, value);
    } catch (_) {}
    if (value) unawaited(refresh());
  }

  /// Forget everything in memory (sign-out): back to the defaults.
  void reset() {
    _loaded = false;
    _loading = null;
    _enabled = true;
    _fahrenheit = false;
    _location = kDefaultWeatherLocation;
    _snapshot = null;
    _status = WeatherStatus.idle;
    _generation++;
    notifyListeners();
  }

  @visibleForTesting
  bool get settingsLoaded => _loaded;

  static Future<Object?> _fetchJson(Uri uri) async {
    if (uri.scheme != 'https' ||
        (uri.host != forecastHost && uri.host != geocodeHost)) {
      return null;
    }
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 6)
      ..autoUncompress = true;
    try {
      final req = await client.getUrl(uri).timeout(const Duration(seconds: 6));
      req.followRedirects = false;
      req.headers.set('Accept', 'application/json');
      req.headers.set('User-Agent', 'CinderBrowser');
      final res = await req.close().timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) {
        await res.drain<void>();
        return null;
      }
      final out = BytesBuilder(copy: false);
      await for (final chunk in res) {
        out.add(chunk);
        if (out.length > 64 * 1024) return null;
      }
      return jsonDecode(utf8.decode(out.takeBytes()));
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }
}
