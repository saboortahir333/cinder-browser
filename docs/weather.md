# Start-page weather card

A small card beside **Top sites** on the new-tab page: city, temperature and
today's high and low, with a condition icon (sun, moon, cloud, rain, snow,
thunder, fog).

## Using it

The **⋯** menu on the card has:

* **Change city…**: search by name and pick; the choice is remembered.
* **Show in °F / °C**: switches units without a new request.
* **Refresh**.
* **Hide weather**: the card becomes a small **Show weather** chip; nothing is
  requested while it is hidden.

The default city is **Islamabad, Pakistan**. Private windows never show it.

## Where the data comes from

[Open-Meteo](https://open-meteo.com): free, needs no API key, sets no cookies and
keeps no profile. A key-based service such as AccuWeather would need a secret
key shipped inside the app, where anyone could extract it.

* Forecast: `api.open-meteo.com/v1/forecast` (current temperature, weather code,
  day/night, today's max and min).
* City search: `geocoding-api.open-meteo.com/v1/search`.

Only those two hosts are ever contacted, over HTTPS, and only coordinates
rounded to about 1 km (or the typed city name) are sent. A reading is reused for
15 minutes; if a refresh fails the last reading stays on the card, and if there
never was one the card says it cannot reach the service and offers **Try
again**. See the threat model for the privacy trade-off.

## Code

* `lib/services/weather_service.dart`: settings, requests, parsing, caching.
  Settings are `weather.enabled`, `weather.location` (JSON) and
  `weather.fahrenheit`, stored with the user's other synced preferences.
* `lib/ui/start/weather_card.dart`: the card and the city picker.
* Tests: `test/weather_service_test.dart`, `test/weather_card_test.dart`.
