import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/services/weather_service.dart';
import 'package:saboor_browser/ui/chrome/panels.dart';
import 'package:saboor_browser/ui/start/cards/home_card.dart';
import 'package:saboor_browser/ui/start/weather_card.dart';

import 'weather_service_test.dart' show MemoryPrefs, forecast;

WeatherService _service(Object? Function(Uri) reply) =>
    WeatherService(prefs: MemoryPrefs(), fetch: (uri) async => reply(uri));

Future<void> _show(WidgetTester tester, WeatherService service) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(child: WeatherCard(service: service)),
      ),
    ),
  );
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(milliseconds: 300));
}

Future<void> _openCityDialog(WidgetTester tester) async {
  await tester.tap(find.byIcon(Icons.more_horiz_rounded));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Change city…'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'the weather menu opens in the glass style and closes on Escape',
    (tester) async {
      await _show(tester, _service((_) => forecast()));
      await tester.tap(find.byIcon(Icons.more_horiz_rounded));
      await tester.pumpAndSettle();
      expect(find.byType(PanelSurface), findsOneWidget);
      expect(
        tester.widget<PanelSurface>(find.byType(PanelSurface)).glass,
        isTrue,
      );
      expect(find.text('Hide weather'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(PanelSurface), findsNothing);
      await _unmount(tester);
    },
  );

  testWidgets('shows the city, temperature, high and low', (tester) async {
    await _show(tester, _service((_) => forecast()));
    expect(find.text('Islamabad'), findsOneWidget);
    expect(find.text('19°C'), findsOneWidget);
    expect(find.text('21°'), findsOneWidget);
    expect(find.text('10°'), findsOneWidget);
    expect(find.byIcon(Icons.wb_sunny_rounded), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('Weather in Islamabad: 19° Celsius, Sunny')),
      findsOneWidget,
    );
    await _unmount(tester);
  });

  testWidgets(
    'a failed weather fetch still shows the card frame with its menu',
    (tester) async {
      await _show(tester, _service((_) => null));
      expect(find.text("Can't reach the weather service"), findsOneWidget);
      expect(
        find.text('Islamabad'),
        findsOneWidget,
        reason: 'the city is still the card title',
      );
      expect(find.byIcon(Icons.more_horiz_rounded), findsOneWidget);
      expect(find.byType(HomeCard), findsOneWidget);
      await tester.tap(find.byIcon(Icons.more_horiz_rounded));
      await tester.pumpAndSettle();
      expect(find.text('Change city…'), findsOneWidget);
      expect(find.text('Hide weather'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await _unmount(tester);
    },
  );

  testWidgets('a night reading uses the night icon', (tester) async {
    await _show(tester, _service((_) => forecast(isDay: 0)));
    expect(find.byIcon(Icons.nightlight_round), findsOneWidget);
    await _unmount(tester);
  });

  testWidgets('the menu switches to °F and back', (tester) async {
    final service = _service((_) => forecast());
    await _show(tester, service);

    await tester.tap(find.byIcon(Icons.more_horiz_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show in °F'));
    await tester.pumpAndSettle();
    expect(find.text('67°F'), findsOneWidget); // 19.3 °C
    expect(service.fahrenheit, isTrue);

    await tester.tap(find.byIcon(Icons.more_horiz_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show in °C'));
    await tester.pumpAndSettle();
    expect(find.text('19°C'), findsOneWidget);
    await _unmount(tester);
  });

  testWidgets('hiding the card leaves a way to bring it back', (tester) async {
    final service = _service((_) => forecast());
    await _show(tester, service);

    await tester.tap(find.byIcon(Icons.more_horiz_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hide weather'));
    await tester.pumpAndSettle();
    expect(find.text('19°C'), findsNothing);
    expect(find.text('Show weather'), findsOneWidget);

    await tester.tap(find.text('Show weather'));
    await tester.pumpAndSettle();
    expect(find.text('19°C'), findsOneWidget);
    await _unmount(tester);
  });

  testWidgets('says so, and can retry, when the service is unreachable', (
    tester,
  ) async {
    Object? answer;
    final service = _service((_) => answer);
    await _show(tester, service);
    expect(find.text("Can't reach the weather service"), findsOneWidget);

    answer = forecast(temp: 3);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('3°C'), findsOneWidget);
    await _unmount(tester);
  });

  testWidgets('changing the city searches, picks and reloads', (tester) async {
    final service = _service((uri) {
      if (uri.host == WeatherService.geocodeHost) {
        return {
          'results': [
            {
              'name': 'Lahore',
              'admin1': 'Punjab',
              'country': 'Pakistan',
              'latitude': 31.5497,
              'longitude': 74.3436,
            },
          ],
        };
      }
      return uri.queryParameters['latitude'] == '31.55'
          ? forecast(temp: 27)
          : forecast();
    });
    await _show(tester, service);
    await _openCityDialog(tester);

    await tester.enterText(find.byType(TextField), 'Lah');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('Punjab, Pakistan'), findsOneWidget);

    await tester.tap(find.text('Lahore'));
    await tester.pumpAndSettle();
    expect(find.text('Lahore'), findsOneWidget);
    expect(find.text('27°C'), findsOneWidget);
    await _unmount(tester);
  });

  testWidgets('a search with no match says so', (tester) async {
    final service = _service(
      (uri) => uri.host == WeatherService.geocodeHost
          ? <String, Object>{}
          : forecast(),
    );
    await _show(tester, service);
    await _openCityDialog(tester);
    await tester.enterText(find.byType(TextField), 'zzzzzz');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('No matching city found.'), findsOneWidget);
    await _unmount(tester);
  });
}
