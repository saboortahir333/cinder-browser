import 'package:flutter/material.dart';

import 'cinder_wallpapers.dart';

enum WallpaperKind {
  /// Painted in code: private, instant, offline, sharp at any resolution.
  painted,

  /// A curated photo streamed in HD (never stored on the device).
  photo,

  /// A flat colour.
  solid,
}

/// One entry of the wallpaper library. Ids match the desktop app so a chosen
/// wallpaper can follow the user between devices once sync is wired up.
class Wallpaper {
  const Wallpaper._({
    required this.id,
    required this.name,
    required this.category,
    required this.kind,
    required this.subtitle,
    this.spec,
    this.photoPath,
    this.color,
  });

  factory Wallpaper.fromSpec(CinderWallpaperSpec spec) => Wallpaper._(
        id: 'cinder-${spec.id}',
        name: spec.name,
        category: spec.category,
        kind: WallpaperKind.painted,
        subtitle: spec.subtitle,
        spec: spec,
      );

  const Wallpaper.photo({
    required String id,
    required String name,
    required String category,
    required String subtitle,
    required String photoPath,
  }) : this._(
          id: id,
          name: name,
          category: category,
          kind: WallpaperKind.photo,
          subtitle: subtitle,
          photoPath: photoPath,
        );

  const Wallpaper.solid({
    required String id,
    required String name,
    required String subtitle,
    required Color color,
  }) : this._(
          id: id,
          name: name,
          category: 'Solid colors',
          kind: WallpaperKind.solid,
          subtitle: subtitle,
          color: color,
        );

  final String id;
  final String name;
  final String category;
  final WallpaperKind kind;
  final String subtitle;
  final CinderWallpaperSpec? spec;

  /// Path of the photo on the image host, e.g. `photo-1426604966848-d7adac402bff`.
  final String? photoPath;
  final Color? color;

  /// True when text drawn on top should be dark (light artwork, light colour).
  bool get prefersDarkText => switch (kind) {
        WallpaperKind.painted => spec!.isLight,
        WallpaperKind.solid => color!.computeLuminance() > 0.5,
        WallpaperKind.photo => false,
      };

  static const String _photoHost = 'images.unsplash.com';

  /// A portrait crop of the photo at the requested pixel size.
  Uri? photoUri({required int width, required int height, int quality = 80}) {
    final path = photoPath;
    if (path == null) return null;
    return Uri.https(_photoHost, '/$path', {
      'auto': 'format',
      'fit': 'crop',
      'w': '$width',
      'h': '$height',
      'q': '$quality',
    });
  }

  /// Small version for the library grid.
  Uri? get thumbnailUri => photoUri(width: 480, height: 960, quality: 65);
}

class WallpaperCatalog {
  WallpaperCatalog._();

  /// The order the categories are shown in.
  static const List<String> categories = [
    'Cinder originals',
    'Cityscapes',
    'Landscapes',
    'Coast & Water',
    'Space & Night',
    'Abstract',
    'Minimal & Calm',
    'Solid colors',
  ];

  static final List<Wallpaper> all = List.unmodifiable([
    for (final spec in CinderWallpapers.library) Wallpaper.fromSpec(spec),
    ..._photos,
    ..._solids,
  ]);

  static Wallpaper get defaultWallpaper => all.first;

  static Wallpaper byId(String? id) {
    for (final w in all) {
      if (w.id == id) return w;
    }
    return defaultWallpaper;
  }

  static List<Wallpaper> inCategory(String? category) => category == null
      ? all
      : [for (final w in all) if (w.category == category) w];

  static const List<Wallpaper> _photos = [
    // Cityscapes (each one was opened and checked before it was added).
    Wallpaper.photo(
      id: 'photo-city-rooftop-dusk',
      name: 'Rooftop Dusk',
      category: 'Cityscapes',
      subtitle: 'Warm lights switching on across the rooftops.',
      photoPath: 'photo-1763241287143-047ab2696b1e',
    ),
    Wallpaper.photo(
      id: 'photo-city-harbour-lights',
      name: 'Harbour Lights',
      category: 'Cityscapes',
      subtitle: 'A waterfront skyline and its reflections.',
      photoPath: 'photo-1762838896693-c7fd24c003bc',
    ),
    Wallpaper.photo(
      id: 'photo-city-blue-hour',
      name: 'Blue Hour Towers',
      category: 'Cityscapes',
      subtitle: 'Glass towers by the water as the day ends.',
      photoPath: 'photo-1514565131-fce0801e5785',
    ),
    Wallpaper.photo(
      id: 'photo-city-evening-haze',
      name: 'Evening Haze',
      category: 'Cityscapes',
      subtitle: 'Towers glowing through the evening haze.',
      photoPath: 'photo-1496568816309-51d7c20e3b21',
    ),
    Wallpaper.photo(
      id: 'photo-city-sunset-skyline',
      name: 'Sunset Skyline',
      category: 'Cityscapes',
      subtitle: 'A skyline cut out against a copper sky.',
      photoPath: 'photo-1517511620798-cec17d428bc0',
    ),
    Wallpaper.photo(
      id: 'photo-city-red-dusk',
      name: 'Red Dusk',
      category: 'Cityscapes',
      subtitle: 'A dark river and a city waking up.',
      photoPath: 'photo-1507752533523-5186b0bc4c43',
    ),
    Wallpaper.photo(
      id: 'photo-city-golden-canyon',
      name: 'Golden Canyon',
      category: 'Cityscapes',
      subtitle: 'Low sun along a street of towers.',
      photoPath: 'photo-1480714378408-67cf0d13bc1b',
    ),
    Wallpaper.photo(
      id: 'photo-city-lakefront',
      name: 'Lakefront Aerial',
      category: 'Cityscapes',
      subtitle: 'Towers meeting the water at sunset.',
      photoPath: 'photo-1477959858617-67f85cf4f1df',
    ),
    Wallpaper.photo(
      id: 'photo-city-light-trails',
      name: 'Light Trails',
      category: 'Cityscapes',
      subtitle: 'A highway streaming toward the skyline.',
      photoPath: 'photo-1506606401543-2e73709cebb4',
    ),
    Wallpaper.photo(
      id: 'photo-city-wet-neon',
      name: 'Wet Neon Street',
      category: 'Cityscapes',
      subtitle: 'Neon reflected on a rain-wet street.',
      photoPath: 'photo-1601042879364-f3947d3f9c16',
    ),
    Wallpaper.photo(
      id: 'photo-granite-meadow',
      name: 'Granite Meadow',
      category: 'Landscapes',
      subtitle: 'Sunlit meadow beneath a granite wall.',
      photoPath: 'photo-1426604966848-d7adac402bff',
    ),
    Wallpaper.photo(
      id: 'photo-redwood-trail',
      name: 'Forest Trail',
      category: 'Landscapes',
      subtitle: 'Light falling through tall forest trees.',
      photoPath: 'photo-1441974231531-c6227db76b6e',
    ),
    Wallpaper.photo(
      id: 'photo-glacier-valley',
      name: 'Glacier Valley',
      category: 'Landscapes',
      subtitle: 'Snow peaks above a wide valley.',
      photoPath: 'photo-1464822759023-fed622ff2c3b',
    ),
    Wallpaper.photo(
      id: 'photo-misty-ridge',
      name: 'Misty Ridge',
      category: 'Landscapes',
      subtitle: 'Layers of mist over green ridges.',
      photoPath: 'photo-1469474968028-56623f02e42e',
    ),
    Wallpaper.photo(
      id: 'photo-highland-clouds',
      name: 'Highland Clouds',
      category: 'Landscapes',
      subtitle: 'Sunset breaking over rolling highlands.',
      photoPath: 'photo-1470071459604-3b5ec3a7fe05',
    ),
    Wallpaper.photo(
      id: 'photo-emerald-glen',
      name: 'Emerald Glen',
      category: 'Landscapes',
      subtitle: 'A bright green glen at golden hour.',
      photoPath: 'photo-1472214103451-9374bd1c798e',
    ),
    Wallpaper.photo(
      id: 'photo-teal-summit',
      name: 'Teal Summit',
      category: 'Landscapes',
      subtitle: 'A snowy peak in cool teal haze.',
      photoPath: 'photo-1483728642387-6c3bdd6c93e5',
    ),
    Wallpaper.photo(
      id: 'photo-red-rock-road',
      name: 'Red Rock Road',
      category: 'Landscapes',
      subtitle: 'An open road through red desert cliffs.',
      photoPath: 'photo-1500530855697-b586d89ba3ee',
    ),
    Wallpaper.photo(
      id: 'photo-blue-valley',
      name: 'Blue Valley Dawn',
      category: 'Landscapes',
      subtitle: 'Blue pines and a peach sunrise.',
      photoPath: 'photo-1506744038136-46273834b3fb',
    ),
    Wallpaper.photo(
      id: 'photo-violet-shore',
      name: 'Violet Shoreline',
      category: 'Coast & Water',
      subtitle: 'Dusk colours over a quiet coast.',
      photoPath: 'photo-1475924156734-496f6cac6ec1',
    ),
    Wallpaper.photo(
      id: 'photo-alpine-lake',
      name: 'Alpine Lake',
      category: 'Coast & Water',
      subtitle: 'Turquoise water in the Dolomites.',
      photoPath: 'photo-1501785888041-af3ef285b470',
    ),
    Wallpaper.photo(
      id: 'photo-shoreline-surf',
      name: 'Shoreline Surf',
      category: 'Coast & Water',
      subtitle: 'Waves curling onto pale sand, from above.',
      photoPath: 'photo-1505144808419-1957a94ca61e',
    ),
    Wallpaper.photo(
      id: 'photo-golden-beach',
      name: 'Golden Beach',
      category: 'Coast & Water',
      subtitle: 'Sunset glow on a tropical beach.',
      photoPath: 'photo-1507525428034-b723cf961d3e',
    ),
    Wallpaper.photo(
      id: 'photo-open-water',
      name: 'Open Water',
      category: 'Coast & Water',
      subtitle: 'Calm sea, soft light.',
      photoPath: 'photo-1518837695005-2083093ee35b',
    ),
    Wallpaper.photo(
      id: 'photo-seaside-cliff',
      name: 'Seaside Cliff',
      category: 'Coast & Water',
      subtitle: 'A quiet seat above a deep blue sea.',
      photoPath: 'photo-1519125323398-675f0ddb6308',
    ),
    Wallpaper.photo(
      id: 'photo-milky-way-peaks',
      name: 'Milky Way Peaks',
      category: 'Space & Night',
      subtitle: 'The galaxy rising over a mountain range.',
      photoPath: 'photo-1519681393784-d120267933ba',
    ),
  ];

  static const List<Wallpaper> _solids = [
    Wallpaper.solid(id: 'solid-cobalt', name: 'Cobalt', subtitle: 'Deep cobalt blue.', color: Color(0xFF244C9A)),
    Wallpaper.solid(id: 'solid-sage', name: 'Soft sage', subtitle: 'Soothing organic green.', color: Color(0xFF73957B)),
    Wallpaper.solid(id: 'solid-coral', name: 'Coral', subtitle: 'Warm sunset coral.', color: Color(0xFFE48673)),
    Wallpaper.solid(id: 'solid-lilac', name: 'Lilac', subtitle: 'Soft lavender for calm reading.', color: Color(0xFF9B85C4)),
    Wallpaper.solid(id: 'solid-amber', name: 'Amber', subtitle: 'Warm amber glow.', color: Color(0xFFD99A37)),
    Wallpaper.solid(id: 'solid-teal', name: 'Deep teal', subtitle: 'Tranquil ocean teal.', color: Color(0xFF167B78)),
    Wallpaper.solid(id: 'solid-rose', name: 'Rose', subtitle: 'Gentle rose quartz.', color: Color(0xFFC56883)),
    Wallpaper.solid(id: 'solid-slate', name: 'Blue slate', subtitle: 'Cool slate blue-grey.', color: Color(0xFF526C83)),
    Wallpaper.solid(id: 'solid-charcoal', name: 'Charcoal', subtitle: 'Deep matte grey.', color: Color(0xFF222428)),
  ];
}
