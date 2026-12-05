import 'dart:async';

import 'package:flutter/material.dart';

import 'package:saboor_browser/models/browser_palette.dart';
import 'package:saboor_browser/services/weather_service.dart';
import 'package:saboor_browser/ui/start/start_widgets.dart';

const double kWeatherCardWidth = 236;

/// Icon and accent colour for a kind of weather.
({IconData icon, Color color}) weatherLook(WeatherCondition c) {
  switch (c.kind) {
    case WeatherKind.clear:
      return c.isDay
          ? (icon: Icons.wb_sunny_rounded, color: const Color(0xFFFFB020))
          : (icon: Icons.nightlight_round, color: const Color(0xFFA9B8FF));
    case WeatherKind.partlyCloudy:
      return (
        icon: c.isDay ? Icons.cloud_queue_rounded : Icons.nights_stay_rounded,
        color: c.isDay ? const Color(0xFFFFB84D) : const Color(0xFFA9B8FF),
      );
    case WeatherKind.cloudy:
      return (icon: Icons.cloud_rounded, color: const Color(0xFFB4BDCB));
    case WeatherKind.fog:
      return (icon: Icons.foggy, color: const Color(0xFFB4BDCB));
    case WeatherKind.drizzle:
      return (icon: Icons.grain_rounded, color: const Color(0xFF6CB6FF));
    case WeatherKind.rain:
      return (icon: Icons.water_drop_rounded, color: const Color(0xFF4DA3FF));
    case WeatherKind.snow:
      return (icon: Icons.ac_unit_rounded, color: const Color(0xFFBFE6FF));
    case WeatherKind.thunder:
      return (icon: Icons.thunderstorm_rounded, color: const Color(0xFFFFD84D));
  }
}

enum _WeatherMenu { city, units, refresh, hide }

/// The start-page weather card: city, temperature and today's high and low,
/// with a menu to change the city, switch °C/°F or hide it.
class WeatherCard extends StatefulWidget {
  const WeatherCard({super.key, this.service, this.palette});

  /// Defaults to the app-wide [WeatherService.instance].
  final WeatherService? service;
  final BrowserPalette? palette;

  @override
  State<WeatherCard> createState() => _WeatherCardState();
}

class _WeatherCardState extends State<WeatherCard> {
  late final WeatherService _service = widget.service ?? WeatherService.instance;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    unawaited(_service.refresh());
    _timer = Timer.periodic(
      WeatherService.freshFor,
      (_) => unawaited(_service.refresh()),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _onMenu(_WeatherMenu item) async {
    switch (item) {
      case _WeatherMenu.city:
        await showWeatherCityDialog(context, _service, palette: widget.palette);
      case _WeatherMenu.units:
        await _service.setFahrenheit(!_service.fahrenheit);
      case _WeatherMenu.refresh:
        await _service.refresh(force: true);
      case _WeatherMenu.hide:
        await _service.setEnabled(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _service,
      builder: (context, _) {
        if (!_service.enabled) return _ShowWeatherChip(service: _service);
        final snap = _service.snapshot;
        final f = _service.fahrenheit;
        final Widget body;
        if (snap != null) {
          body = _Reading(snapshot: snap, fahrenheit: f);
        } else if (_service.status == WeatherStatus.failed) {
          body = _Unavailable(onRetry: () => _service.refresh(force: true));
        } else {
          body = const _Skeleton();
        }
        final summary = snap == null
            ? 'Weather in ${_service.location.name}'
            : 'Weather in ${_service.location.name}: '
                  '${formatTemperature(snap.temperatureC, fahrenheit: f)} '
                  '${f ? 'Fahrenheit' : 'Celsius'}, ${snap.condition.label}, '
                  'high ${formatTemperature(snap.highC, fahrenheit: f)}, '
                  'low ${formatTemperature(snap.lowC, fahrenheit: f)}';
        return Semantics(
          container: true,
          label: summary,
          child: SizedBox(
            width: kWeatherCardWidth,
            child: FrostedSurface(
              radius: 22,
              tint: const Color(0xCC15151B),
              borderColor: const Color(0x2EFFFFFF),
              padding: const EdgeInsets.fromLTRB(18, 12, 8, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _service.location.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xCCFFFFFF),
                            fontSize: 13.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      PopupMenuButton<_WeatherMenu>(
                        tooltip: 'Weather options',
                        icon: const Icon(
                          Icons.more_horiz_rounded,
                          color: Color(0xCCFFFFFF),
                          size: 20,
                        ),
                        splashRadius: 18,
                        padding: EdgeInsets.zero,
                        position: PopupMenuPosition.under,
                        onSelected: (item) => unawaited(_onMenu(item)),
                        itemBuilder: (context) => [
                          const PopupMenuItem(
                            value: _WeatherMenu.city,
                            child: _MenuRow(Icons.place_outlined, 'Change city…'),
                          ),
                          PopupMenuItem(
                            value: _WeatherMenu.units,
                            child: _MenuRow(
                              Icons.thermostat_rounded,
                              f ? 'Show in °C' : 'Show in °F',
                            ),
                          ),
                          const PopupMenuItem(
                            value: _WeatherMenu.refresh,
                            child: _MenuRow(Icons.refresh_rounded, 'Refresh'),
                          ),
                          const PopupMenuItem(
                            value: _WeatherMenu.hide,
                            child: _MenuRow(
                              Icons.visibility_off_outlined,
                              'Hide weather',
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 240),
                      switchInCurve: Curves.easeOutCubic,
                      child: KeyedSubtree(
                        key: ValueKey(
                          '${_service.location.name}|${snap != null}|${_service.status.name}',
                        ),
                        child: body,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow(this.icon, this.label);
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, size: 18),
      const SizedBox(width: 12),
      Text(label),
    ],
  );
}

class _Reading extends StatelessWidget {
  const _Reading({required this.snapshot, required this.fahrenheit});

  final WeatherSnapshot snapshot;
  final bool fahrenheit;

  @override
  Widget build(BuildContext context) {
    final look = weatherLook(snapshot.condition);
    final unit = fahrenheit ? 'F' : 'C';
    String t(double c) => formatTemperature(c, fahrenheit: fahrenheit);
    const small = TextStyle(
      color: Color(0xCCFFFFFF),
      fontSize: 13,
      fontWeight: FontWeight.w500,
    );
    return Row(
      children: [
        Tooltip(
          message: snapshot.condition.label,
          child: Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  look.color.withValues(alpha: 0.30),
                  look.color.withValues(alpha: 0.10),
                ],
              ),
              border: Border.all(color: look.color.withValues(alpha: 0.28)),
            ),
            child: Icon(look.icon, color: look.color, size: 32),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${t(snapshot.temperatureC)}$unit',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 26,
                  height: 1.1,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.5,
                ),
              ),
              const SizedBox(height: 3),
              Row(
                children: [
                  const Icon(
                    Icons.arrow_upward_rounded,
                    size: 13,
                    color: Color(0xCCFFFFFF),
                  ),
                  Text(t(snapshot.highC), style: small),
                  const SizedBox(width: 10),
                  const Icon(
                    Icons.arrow_downward_rounded,
                    size: 13,
                    color: Color(0xCCFFFFFF),
                  ),
                  Text(t(snapshot.lowC), style: small),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Skeleton extends StatelessWidget {
  const _Skeleton();

  @override
  Widget build(BuildContext context) {
    Widget bar(double w, double h) => Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        color: const Color(0x1FFFFFFF),
        borderRadius: BorderRadius.circular(6),
      ),
    );
    return Row(
      children: [
        Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            color: const Color(0x1AFFFFFF),
            borderRadius: BorderRadius.circular(16),
          ),
        ),
        const SizedBox(width: 14),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [bar(80, 22), const SizedBox(height: 8), bar(56, 12)],
        ),
      ],
    );
  }
}

class _Unavailable extends StatelessWidget {
  const _Unavailable({required this.onRetry});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const Icon(Icons.cloud_off_rounded, color: Color(0x99FFFFFF), size: 34),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                "Can't reach the weather service",
                style: TextStyle(color: Color(0xCCFFFFFF), fontSize: 12.5),
              ),
              const SizedBox(height: 2),
              GestureDetector(
                onTap: onRetry,
                child: const MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: Text(
                    'Try again',
                    style: TextStyle(
                      color: Color(0xFFFFB07A),
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// What stays on the page after "Hide weather", so it can be turned back on.
class _ShowWeatherChip extends StatelessWidget {
  const _ShowWeatherChip({required this.service});
  final WeatherService service;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Show the weather card again',
      child: GestureDetector(
        onTap: () => unawaited(service.setEnabled(true)),
        child: const MouseRegion(
          cursor: SystemMouseCursors.click,
          child: FrostedSurface(
            radius: 16,
            tint: Color(0x99121216),
            padding: EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.wb_sunny_outlined, size: 15, color: Colors.white),
                SizedBox(width: 7),
                Text(
                  'Show weather',
                  style: TextStyle(color: Colors.white, fontSize: 12),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Search for a city and make it the card's location.
Future<void> showWeatherCityDialog(
  BuildContext context,
  WeatherService service, {
  BrowserPalette? palette,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _CityDialog(service: service, palette: palette),
  );
}

class _CityDialog extends StatefulWidget {
  const _CityDialog({required this.service, this.palette});
  final WeatherService service;
  final BrowserPalette? palette;

  @override
  State<_CityDialog> createState() => _CityDialogState();
}

class _CityDialogState extends State<_CityDialog> {
  final _controller = TextEditingController();
  Timer? _debounce;
  List<WeatherLocation> _results = const [];
  bool _searching = false;
  bool _searched = false;
  int _token = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String text) {
    _debounce?.cancel();
    if (text.trim().length < 2) {
      setState(() {
        _results = const [];
        _searching = false;
        _searched = false;
      });
      return;
    }
    setState(() => _searching = true);
    _debounce = Timer(const Duration(milliseconds: 350), () async {
      final token = ++_token;
      final found = await widget.service.search(text);
      if (!mounted || token != _token) return;
      setState(() {
        _results = found;
        _searching = false;
        _searched = true;
      });
    });
  }

  Future<void> _pick(WeatherLocation place) async {
    Navigator.of(context).pop();
    await widget.service.setLocation(place);
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final ink = p?.ink ?? Theme.of(context).colorScheme.onSurface;
    final muted = p?.muted ?? Theme.of(context).hintColor;
    return AlertDialog(
      backgroundColor: p?.chrome,
      surfaceTintColor: Colors.transparent,
      title: Text('Weather location', style: TextStyle(color: ink)),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _controller,
              autofocus: true,
              onChanged: _onChanged,
              style: TextStyle(color: ink),
              decoration: InputDecoration(
                hintText: 'Search for a city',
                hintStyle: TextStyle(color: muted),
                prefixIcon: Icon(Icons.search_rounded, color: muted),
              ),
            ),
            const SizedBox(height: 8),
            if (_searching)
              const Padding(
                padding: EdgeInsets.all(14),
                child: Center(
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              )
            else if (_searched && _results.isEmpty)
              Padding(
                padding: const EdgeInsets.all(14),
                child: Text('No matching city found.', style: TextStyle(color: muted)),
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 260),
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final r in _results)
                      ListTile(
                        dense: true,
                        leading: Icon(Icons.place_outlined, color: muted),
                        title: Text(r.name, style: TextStyle(color: ink)),
                        subtitle: r.region.isEmpty
                            ? null
                            : Text(r.region, style: TextStyle(color: muted)),
                        onTap: () => unawaited(_pick(r)),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 6),
            Text(
              'Weather by Open-Meteo. Only the city’s coordinates are sent.',
              style: TextStyle(color: muted, fontSize: 11.5),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}
