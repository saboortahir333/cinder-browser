import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/services/weather_service.dart';

/// A reply shaped like Open-Meteo's `forecast` answer.
Map<String, Object?> forecast({
  num temp = 19.3,
  int code = 0,
  int isDay = 1,
  num high = 21.4,
  num low = 10.2,
}) => {
  'current': {'temperature_2m': temp, 'weather_code': code, 'is_day': isDay},
  'daily': {
    'temperature_2m_max': [high],
    'temperature_2m_min': [low],
  },
};

class MemoryPrefs implements WeatherPrefs {
  final values = <String, Object>{};
  @override
  Future<String?> getString(String key) async => values[key] as String?;
  @override
  Future<bool?> getBool(String key) async => values[key] as bool?;
  @override
  Future<void> setString(String key, String value) async => values[key] = value;
  @override
  Future<void> setBool(String key, bool value) async => values[key] = value;
}

void main() {
  final t0 = DateTime(2026, 12, 3, 12);

  group('WeatherSnapshot.parse', () {
    test('reads the current reading and today\'s high and low', () {
      final s = WeatherSnapshot.parse(forecast(), now: t0)!;
      expect(s.temperatureC, 19.3);
      expect(s.highC, 21.4);
      expect(s.lowC, 10.2);
      expect(s.code, 0);
      expect(s.isDay, isTrue);
      expect(s.fetchedAt, t0);
    });

    test('night is read from is_day', () {
      expect(WeatherSnapshot.parse(forecast(isDay: 0), now: t0)!.isDay, isFalse);
    });

    test('rejects replies that are incomplete or not believable', () {
      expect(WeatherSnapshot.parse(null, now: t0), isNull);
      expect(WeatherSnapshot.parse('text', now: t0), isNull);
      expect(WeatherSnapshot.parse({'current': {}}, now: t0), isNull);
      expect(WeatherSnapshot.parse(forecast(temp: 500), now: t0), isNull);
      expect(WeatherSnapshot.parse(forecast(low: -300), now: t0), isNull);
      expect(WeatherSnapshot.parse(forecast(temp: double.nan), now: t0), isNull);
      final noDaily = forecast()..['daily'] = {'temperature_2m_max': []};
      expect(WeatherSnapshot.parse(noDaily, now: t0), isNull);
    });
  });

  group('display', () {
    test('whole degrees, in °C or °F, never "-0"', () {
      expect(formatTemperature(19.4, fahrenheit: false), '19°');
      expect(formatTemperature(19.6, fahrenheit: false), '20°');
      expect(formatTemperature(19, fahrenheit: true), '66°');
      expect(formatTemperature(-0.4, fahrenheit: false), '0°');
      expect(formatTemperature(-5.2, fahrenheit: false), '-5°');
      expect(formatTemperature(100, fahrenheit: true), '212°');
    });

    test('weather codes map to a condition, day and night', () {
      expect(conditionFor(0, isDay: true).label, 'Sunny');
      expect(conditionFor(0, isDay: false).label, 'Clear');
      expect(conditionFor(2, isDay: true).kind, WeatherKind.partlyCloudy);
      expect(conditionFor(3, isDay: true).kind, WeatherKind.cloudy);
      expect(conditionFor(45, isDay: true).kind, WeatherKind.fog);
      expect(conditionFor(53, isDay: true).kind, WeatherKind.drizzle);
      expect(conditionFor(63, isDay: true).kind, WeatherKind.rain);
      expect(conditionFor(65, isDay: true).label, 'Heavy rain');
      expect(conditionFor(73, isDay: true).kind, WeatherKind.snow);
      expect(conditionFor(95, isDay: true).kind, WeatherKind.thunder);
      // An unknown code still shows something sensible.
      expect(conditionFor(1234, isDay: true).kind, WeatherKind.cloudy);
    });
  });

  group('requests', () {
    test('the forecast request sends only rounded coordinates', () {
      final uri = WeatherService.forecastUri(kDefaultWeatherLocation);
      expect(uri.scheme, 'https');
      expect(uri.host, 'api.open-meteo.com');
      expect(uri.queryParameters['latitude'], '33.68');
      expect(uri.queryParameters['longitude'], '73.05');
      expect(uri.queryParameters.keys, isNot(contains('name')));
      expect(uri.toString(), isNot(contains('Islamabad')));
    });

    test('a place with extra precision is rounded before it leaves', () {
      const home = WeatherLocation(
        name: 'Somewhere',
        latitude: 33.684412345,
        longitude: 73.047912345,
      );
      final uri = WeatherService.forecastUri(home);
      expect(uri.queryParameters['latitude'], '33.68');
      expect(uri.queryParameters['longitude'], '73.05');
    });

    test('the default city is Islamabad', () {
      expect(kDefaultWeatherLocation.name, 'Islamabad');
      expect(kDefaultWeatherLocation.label, 'Islamabad, Pakistan');
    });
  });

  group('WeatherService', () {
    late MemoryPrefs prefs;
    late List<Uri> requests;
    late DateTime now;
    Object? reply;

    WeatherService make() => WeatherService(
      prefs: prefs,
      now: () => now,
      fetch: (uri) async {
        requests.add(uri);
        return reply;
      },
    );

    setUp(() {
      prefs = MemoryPrefs();
      requests = [];
      now = t0;
      reply = forecast();
    });

    test('fetches Islamabad by default and exposes the reading', () async {
      final s = make();
      await s.refresh();
      expect(s.status, WeatherStatus.ready);
      expect(s.snapshot!.temperatureC, 19.3);
      expect(requests, hasLength(1));
      expect(requests.single.queryParameters['latitude'], '33.68');
    });

    test('a fresh reading is reused; an old one or force refetches', () async {
      final s = make();
      await s.refresh();
      now = t0.add(const Duration(minutes: 10));
      await s.refresh();
      expect(requests, hasLength(1));

      await s.refresh(force: true);
      expect(requests, hasLength(2));

      now = t0.add(const Duration(minutes: 30));
      await s.refresh();
      expect(requests, hasLength(3));
    });

    test('overlapping refreshes share one request', () async {
      final gate = Completer<Object?>();
      var calls = 0;
      final s = WeatherService(
        prefs: prefs,
        now: () => now,
        fetch: (_) {
          calls++;
          return gate.future;
        },
      );
      final a = s.refresh();
      final b = s.refresh(force: true);
      await Future<void>.delayed(Duration.zero);
      gate.complete(forecast());
      await Future.wait([a, b]);
      expect(calls, 1);
    });

    test('with no answer and nothing to show, it reports failure', () async {
      reply = null;
      final s = make();
      await s.refresh();
      expect(s.status, WeatherStatus.failed);
      expect(s.snapshot, isNull);
    });

    test('a failed refresh keeps the last good reading', () async {
      final s = make();
      await s.refresh();
      reply = null;
      await s.refresh(force: true);
      expect(s.status, WeatherStatus.ready);
      expect(s.snapshot!.temperatureC, 19.3);
    });

    test('a throwing fetch does not escape', () async {
      final s = WeatherService(
        prefs: prefs,
        fetch: (_) async => throw StateError('offline'),
      );
      await s.refresh();
      expect(s.status, WeatherStatus.failed);
    });

    test('changing the city saves it and loads that city', () async {
      final s = make();
      await s.refresh();
      const lahore = WeatherLocation(
        name: 'Lahore',
        region: 'Punjab, Pakistan',
        latitude: 31.5497,
        longitude: 74.3436,
      );
      await s.setLocation(lahore);
      await Future<void>.delayed(Duration.zero);
      expect(s.location, lahore);
      expect(requests.last.queryParameters['latitude'], '31.55');
      expect(prefs.values['weather.location'], contains('Lahore'));

      // A new service reads the saved city back.
      final again = make();
      await again.load();
      expect(again.location, lahore);
    });

    test('an answer for the old city is ignored after a change', () async {
      final gate = Completer<Object?>();
      var first = true;
      final s = WeatherService(
        prefs: prefs,
        now: () => now,
        fetch: (_) {
          if (first) {
            first = false;
            return gate.future; // the Islamabad request, still in flight
          }
          return Future.value(forecast(temp: 30));
        },
      );
      final inflight = s.refresh();
      await Future<void>.delayed(Duration.zero);
      await s.setLocation(
        const WeatherLocation(name: 'Karachi', latitude: 24.86, longitude: 67.0),
      );
      await Future<void>.delayed(Duration.zero);
      gate.complete(forecast(temp: 5)); // arrives late
      await inflight;
      await Future<void>.delayed(Duration.zero);
      expect(s.snapshot!.temperatureC, 30);
    });

    test('switching to °F needs no new request and is remembered', () async {
      final s = make();
      await s.refresh();
      await s.setFahrenheit(true);
      expect(s.fahrenheit, isTrue);
      expect(requests, hasLength(1));
      expect(prefs.values['weather.fahrenheit'], true);
      final again = make();
      await again.load();
      expect(again.fahrenheit, isTrue);
    });

    test('hidden means no requests; showing it again fetches', () async {
      final s = make();
      await s.setEnabled(false);
      await s.refresh();
      expect(requests, isEmpty);
      await s.setEnabled(true);
      await Future<void>.delayed(Duration.zero);
      expect(requests, hasLength(1));
    });

    test('damaged saved settings fall back to the defaults', () async {
      prefs.values['weather.location'] = '{"name": "", "lat": 999, "lon": 0}';
      final s = make();
      await s.load();
      expect(s.location, kDefaultWeatherLocation);
      prefs.values['weather.location'] = 'not json';
      final t = make();
      await t.load();
      expect(t.location, kDefaultWeatherLocation);
    });

    test('signing out resets to the defaults', () async {
      final s = make();
      await s.setFahrenheit(true);
      await s.refresh();
      s.reset();
      expect(s.fahrenheit, isFalse);
      expect(s.snapshot, isNull);
      expect(s.location, kDefaultWeatherLocation);
    });
  });

  group('city search', () {
    final geo = {
      'results': [
        {
          'name': 'Islamabad',
          'admin1': 'Islamabad',
          'country': 'Pakistan',
          'latitude': 33.72148,
          'longitude': 73.04329,
        },
        {
          'name': 'Islamabad',
          'admin1': 'Punjab',
          'country': 'Pakistan',
          'latitude': 30.1,
          'longitude': 71.4,
        },
        {'name': 'Broken', 'latitude': 'x', 'longitude': 1},
        'garbage',
      ],
    };

    test('parses places and drops unusable ones', () {
      final places = WeatherService.parseGeocode(geo);
      expect(places, hasLength(2));
      expect(places.first.label, 'Islamabad, Pakistan');
      expect(places.last.label, 'Islamabad, Punjab, Pakistan');
      expect(WeatherService.parseGeocode(null), isEmpty);
      expect(WeatherService.parseGeocode({'results': 5}), isEmpty);
    });

    test('searches the geocoder and skips tiny queries', () async {
      final requests = <Uri>[];
      final s = WeatherService(
        prefs: MemoryPrefs(),
        fetch: (uri) async {
          requests.add(uri);
          return geo;
        },
      );
      expect(await s.search('i'), isEmpty);
      expect(requests, isEmpty);
      final found = await s.search('  Islamabad ');
      expect(found, isNotEmpty);
      expect(requests.single.host, 'geocoding-api.open-meteo.com');
      expect(requests.single.queryParameters['name'], 'Islamabad');
    });

    test('a failing search is an empty list, not an error', () async {
      final s = WeatherService(
        prefs: MemoryPrefs(),
        fetch: (_) async => throw StateError('offline'),
      );
      expect(await s.search('Lahore'), isEmpty);
    });
  });
}
