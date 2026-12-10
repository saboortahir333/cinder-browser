import 'package:flutter/material.dart';

import '../../core/appearance/appearance_controller.dart';
import '../../core/appearance/browser_palette.dart';
import '../../core/appearance/wallpaper_catalog.dart';
import '../../core/theme/cinder_tokens.dart';
import '../../shared/widgets/cinder_page.dart';
import 'wallpaper_preview_page.dart';
import 'wallpaper_view.dart';

/// Themes and wallpapers in one place.
class AppearancePage extends StatelessWidget {
  const AppearancePage({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: CinderPage(
        title: 'Appearance',
        bottom: const _SegmentedTabs(),
        body: const TabBarView(children: [_ThemesTab(), _WallpapersTab()]),
      ),
    );
  }
}

/// The Themes / Wallpapers switch, drawn as a rounded segmented bar.
class _SegmentedTabs extends StatelessWidget implements PreferredSizeWidget {
  const _SegmentedTabs();

  @override
  Size get preferredSize => const Size.fromHeight(58);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(CinderRadii.chip),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: TabBar(
          dividerColor: Colors.transparent,
          indicatorSize: TabBarIndicatorSize.tab,
          indicatorPadding: const EdgeInsets.all(4),
          indicator: BoxDecoration(
            color: EmberColors.ember,
            borderRadius: BorderRadius.circular(CinderRadii.chip - 4),
          ),
          labelColor: EmberColors.ground,
          unselectedLabelColor: scheme.onSurfaceVariant,
          labelStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
          tabs: const [Tab(text: 'Themes'), Tab(text: 'Wallpapers')],
        ),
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
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: SectionCard(
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Match phone light / dark'),
              subtitle:
                  const Text('Uses Cinder Light or Cinder Dark automatically'),
              value: controller.followSystem,
              onChanged: (on) {
                if (on) {
                  controller.useSystemTheme();
                } else {
                  controller.setPalette(controller.chosenPalette);
                }
              },
            ),
          ),
        ),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
            // Two columns on a phone; more on wider screens.
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 190,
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
            borderRadius: BorderRadius.circular(CinderRadii.card),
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
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
          child: SectionCard(
            child: Row(
              children: [
                const Icon(Icons.blur_on_rounded, size: 20),
                const SizedBox(width: 8),
                const Text('Soften'),
                Expanded(
                  child: Slider(
                    activeColor: EmberColors.ember,
                    value: controller.soften,
                    max: AppearanceController.maxSoften,
                    onChanged: controller.setSoften,
                  ),
                ),
              ],
            ),
          ),
        ),
        SizedBox(
          height: 52,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              _chip('All', null),
              for (final c in WallpaperCatalog.categories) _chip(c, c),
            ],
          ),
        ),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
            // Two tall columns on a phone; more on wider screens.
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 170,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 0.62,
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
          showCheckmark: false,
          selectedColor: EmberColors.ember,
          labelStyle: TextStyle(
            fontWeight: FontWeight.w600,
            color: _category == value
                ? EmberColors.ground
                : Theme.of(context).colorScheme.onSurface,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(CinderRadii.chip),
            side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
          ),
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
    const primary = EmberColors.ember;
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
          borderRadius: BorderRadius.circular(CinderRadii.card),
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
                    borderRadius: BorderRadius.circular(CinderRadii.card),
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
