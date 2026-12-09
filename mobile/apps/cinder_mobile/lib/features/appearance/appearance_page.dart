import 'package:flutter/material.dart';

import '../../core/appearance/appearance_controller.dart';
import '../../core/appearance/browser_palette.dart';
import '../../core/appearance/wallpaper_catalog.dart';
import 'wallpaper_preview_page.dart';
import 'wallpaper_view.dart';

/// Themes and wallpapers in one place.
class AppearancePage extends StatelessWidget {
  const AppearancePage({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Appearance'),
          bottom: const TabBar(
            tabs: [Tab(text: 'Themes'), Tab(text: 'Wallpapers')],
          ),
        ),
        body: const TabBarView(children: [_ThemesTab(), _WallpapersTab()]),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Themes
// ---------------------------------------------------------------------------

class _ThemesTab extends StatelessWidget {
  const _ThemesTab();

  @override
  Widget build(BuildContext context) {
    final controller = AppearanceScope.of(context);
    // The private theme is reserved for private tabs, so it is not offered.
    final palettes = [for (final p in kPalettes) if (p.id != 'private') p];
    return Column(
      children: [
        SwitchListTile(
          title: const Text('Match phone light / dark'),
          subtitle: const Text('Uses Cinder Light or Cinder Dark automatically'),
          value: controller.followSystem,
          onChanged: (on) {
            if (on) {
              controller.useSystemTheme();
            } else {
              controller.setPalette(controller.chosenPalette);
            }
          },
        ),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 1.45,
            ),
            itemCount: palettes.length,
            itemBuilder: (context, i) {
              final p = palettes[i];
              return _PaletteCard(
                palette: p,
                selected: !controller.followSystem &&
                    controller.chosenPalette.id == p.id,
                onTap: () => controller.setPalette(p),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _PaletteCard extends StatelessWidget {
  const _PaletteCard({
    required this.palette,
    required this.selected,
    required this.onTap,
  });

  final BrowserPalette palette;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return Semantics(
      button: true,
      selected: selected,
      label: '${p.name} theme',
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            color: p.hasGradient ? null : p.chrome,
            gradient: p.chromeGradient,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected ? p.accent : p.soft,
              width: selected ? 3 : 1,
            ),
          ),
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 18,
                    height: 18,
                    decoration: BoxDecoration(
                      color: p.accent,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    width: 18,
                    height: 18,
                    decoration: BoxDecoration(
                      color: p.raised,
                      shape: BoxShape.circle,
                      border: Border.all(color: p.soft),
                    ),
                  ),
                  const Spacer(),
                  if (selected) Icon(Icons.check_circle, color: p.accent, size: 20),
                ],
              ),
              const Spacer(),
              Text(
                'Aa',
                style: TextStyle(
                  color: p.ink,
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                p.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: p.muted, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Wallpapers
// ---------------------------------------------------------------------------

class _WallpapersTab extends StatefulWidget {
  const _WallpapersTab();

  @override
  State<_WallpapersTab> createState() => _WallpapersTabState();
}

class _WallpapersTabState extends State<_WallpapersTab> {
  String? _category; // null = all

  @override
  Widget build(BuildContext context) {
    final controller = AppearanceScope.of(context);
    final items = WallpaperCatalog.inCategory(_category);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Row(
            children: [
              const Icon(Icons.blur_on, size: 20),
              const SizedBox(width: 8),
              const Text('Soften'),
              Expanded(
                child: Slider(
                  value: controller.soften,
                  max: AppearanceController.maxSoften,
                  onChanged: controller.setSoften,
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 48,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            children: [
              _chip('All', null),
              for (final c in WallpaperCatalog.categories) _chip(c, c),
            ],
          ),
        ),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.all(12),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 0.56,
            ),
            itemCount: items.length,
            itemBuilder: (context, i) => _WallpaperTile(
              wallpaper: items[i],
              selected: controller.wallpaper.id == items[i].id,
            ),
          ),
        ),
      ],
    );
  }

  Widget _chip(String label, String? value) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(
          label: Text(label),
          selected: _category == value,
          onSelected: (_) => setState(() => _category = value),
        ),
      );
}

class _WallpaperTile extends StatelessWidget {
  const _WallpaperTile({required this.wallpaper, required this.selected});

  final Wallpaper wallpaper;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return Semantics(
      button: true,
      selected: selected,
      label: '${wallpaper.name} wallpaper',
      child: GestureDetector(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => WallpaperPreviewPage(wallpaper: wallpaper),
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: Stack(
            fit: StackFit.expand,
            children: [
              RepaintBoundary(
                child: WallpaperView(wallpaper, thumbnail: true),
              ),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.center,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x00000000), Color(0xB3000000)],
                  ),
                ),
              ),
              Positioned(
                left: 8,
                right: 8,
                bottom: 8,
                child: Text(
                  wallpaper.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (selected)
                DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: primary, width: 3),
                  ),
                  child: Align(
                    alignment: Alignment.topRight,
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: Icon(Icons.check_circle, color: primary, size: 22),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
