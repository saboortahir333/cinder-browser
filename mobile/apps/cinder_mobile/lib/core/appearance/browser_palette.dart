import 'package:flutter/material.dart';

class BrowserPalette {
  const BrowserPalette({
    required this.id,
    required this.name,
    required this.subtitle,
    required this.tag,
    required this.accent,
    required this.chrome,
    required this.raised,
    required this.soft,
    required this.ink,
    required this.muted,
    this.gradient,
  });

  final String id;
  final String name;
  final String subtitle;
  final String tag;
  final Color accent;

  /// Solid surface for toolbars-as-dialogs, panels and the window background.
  /// On a gradient theme it is a calm tint of the gradient.
  final Color chrome;
  final Color raised;
  final Color soft;
  final Color ink;
  final Color muted;

  /// Colours the tab strip, toolbar and bookmarks bar are painted with, left to
  /// right. Every stop is checked to keep [ink] readable (see the contrast test).
  final List<Color>? gradient;

  bool get hasGradient => gradient != null && gradient!.length >= 2;

  /// The paint for the top of the window, null on a solid theme.
  LinearGradient? get chromeGradient => hasGradient
      ? LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: gradient!)
      : null;

  /// True for dark themes (decided by the toolbar colour's luminance).
  bool get isDark => chrome.computeLuminance() < 0.35;
}


const List<BrowserPalette> kPalettes = <BrowserPalette>[
  // Firefox-inspired neutrals first: these are the defaults.
  BrowserPalette(
    id: 'cinder',
    name: 'Cinder Light',
    subtitle: 'Clean neutral light theme with a crisp blue accent.',
    tag: '☀️ Default',
    accent: Color(0xFF0060DF),
    chrome: Color(0xFFF9F9FB),
    raised: Color(0xFFE9E9EE),
    soft: Color(0xFFCFCFD8),
    ink: Color(0xFF15141A),
    muted: Color(0xFF5B5B66),
  ),
  BrowserPalette(
    id: 'cinder-dark',
    name: 'Cinder Dark',
    subtitle: 'Easy on the eyes: deep graphite with a bright cyan accent.',
    tag: '🌙 Dark',
    accent: Color(0xFF00B3F4),
    chrome: Color(0xFF2B2A33),
    raised: Color(0xFF1C1B22),
    soft: Color(0xFF52525E),
    ink: Color(0xFFFBFBFE),
    muted: Color(0xFFA8A8B3),
  ),
  BrowserPalette(
    id: 'ember',
    name: 'Ember',
    subtitle: 'Cinder’s signature: warm charcoal lit by an ember glow.',
    tag: '🔥 Signature',
    accent: Color(0xFFFF7A3D),
    chrome: Color(0xFF241B17),
    raised: Color(0xFF17120F),
    soft: Color(0xFF45342B),
    ink: Color(0xFFFFF4EC),
    muted: Color(0xFFB8A194),
  ),
  BrowserPalette(
    id: 'midnight',
    name: 'Midnight',
    subtitle: 'Deep navy for long night sessions.',
    tag: '🌌 Dark',
    accent: Color(0xFF7C9BFF),
    chrome: Color(0xFF151C30),
    raised: Color(0xFF0D1220),
    soft: Color(0xFF2E3855),
    ink: Color(0xFFEAF0FF),
    muted: Color(0xFF93A0C4),
  ),
  BrowserPalette(
    id: 'sky',
    name: 'Clear Sky',
    subtitle: 'Fresh azure tones for clean, high-clarity browsing.',
    tag: '⚡ 60 Hz Clear',
    accent: Color(0xFF2878D0),
    chrome: Color(0xFFF0F6FC),
    raised: Color(0xFFDDEAF6),
    soft: Color(0xFFC4D8EA),
    ink: Color(0xFF172B3C),
    muted: Color(0xFF4A5F70),
  ),
  BrowserPalette(
    id: 'coral',
    name: 'Coral Coast',
    subtitle: 'Warm terracotta & peach hues for evening focus.',
    tag: '🌅 Alpha 12 Hz',
    accent: Color(0xFFD94F45),
    chrome: Color(0xFFFFF4EF),
    raised: Color(0xFFF8DFD6),
    soft: Color(0xFFEBC8BE),
    ink: Color(0xFF39231F),
    muted: Color(0xFF795851),
  ),
  BrowserPalette(
    id: 'citrus',
    name: 'Citrus Grove',
    subtitle: 'Vibrant botanical greens inspired by fresh nature.',
    tag: '🍃 Beta 14 Hz',
    accent: Color(0xFF658D23),
    chrome: Color(0xFFF5F8EB),
    raised: Color(0xFFE4EDCF),
    soft: Color(0xFFCFDDB1),
    ink: Color(0xFF26331A),
    muted: Color(0xFF55613F),
  ),
  BrowserPalette(
    id: 'orchid',
    name: 'Orchid Hour',
    subtitle: 'Deep lavender palette for immersive night reading.',
    tag: '🌙 Theta 6 Hz',
    accent: Color(0xFF8053B5),
    chrome: Color(0xFFF8F3FC),
    raised: Color(0xFFEADDF4),
    soft: Color(0xFFD9C5E9),
    ink: Color(0xFF30243D),
    muted: Color(0xFF6F5B7D),
  ),
  BrowserPalette(
    id: 'sunrise',
    name: 'Apricot Sunrise',
    subtitle: 'Soft amber gradients for warm visual comfort.',
    tag: '☀️ Gamma 32 Hz',
    accent: Color(0xFFCE762D),
    chrome: Color(0xFFFFF7E9),
    raised: Color(0xFFF6E5C8),
    soft: Color(0xFFE8D0A8),
    ink: Color(0xFF392A19),
    muted: Color(0xFF77654C),
  ),
  BrowserPalette(
    id: 'lagoon',
    name: 'Blue Lagoon',
    subtitle: 'Deep oceanic cyan palette for tranquil research.',
    tag: '🌊 Deep Focus',
    accent: Color(0xFF168D91),
    chrome: Color(0xFFECF8F7),
    raised: Color(0xFFD1ECE9),
    soft: Color(0xFFB7DDDA),
    ink: Color(0xFF163333),
    muted: Color(0xFF3C5E5D),
  ),
  // Gradient themes: the tab strip, toolbar and bookmarks bar are painted with
  // a blend, with the selected tab and address field as a soft veil on top.
  // Light ones first, then dark. Every stop is contrast-tested.
  BrowserPalette(
    id: 'sunbeam',
    name: 'Sunbeam',
    subtitle: 'Butter yellow melting into warm amber.',
    tag: '🎨 Gradient',
    accent: Color(0xFFB34700),
    chrome: Color(0xFFFFF8E7),
    raised: Color(0xFFFFE6A8),
    soft: Color(0xFFEBC97A),
    ink: Color(0xFF2B1A00),
    muted: Color(0xFF5E4A25),
    gradient: [Color(0xFFFFE45E), Color(0xFFFFC05A), Color(0xFFFF9F5A)],
  ),
  BrowserPalette(
    id: 'rose-spark',
    name: 'Rosé Spark',
    subtitle: 'Blush pink drifting into soft violet.',
    tag: '🎨 Gradient',
    accent: Color(0xFFB3126B),
    chrome: Color(0xFFFFF4FA),
    raised: Color(0xFFFFD9EA),
    soft: Color(0xFFEDB6D2),
    ink: Color(0xFF2E1024),
    muted: Color(0xFF6B4659),
    gradient: [Color(0xFFFFD3E6), Color(0xFFFFA8CE), Color(0xFFC9A4FF)],
  ),
  BrowserPalette(
    id: 'coral-flare',
    name: 'Coral Flare',
    subtitle: 'Peach into coral, like a signal fire.',
    tag: '🎨 Gradient',
    accent: Color(0xFFB1201F),
    chrome: Color(0xFFFFF3EF),
    raised: Color(0xFFFFD3C6),
    soft: Color(0xFFEBA899),
    ink: Color(0xFF33100E),
    muted: Color(0xFF744139),
    gradient: [Color(0xFFFFC9B3), Color(0xFFFF8E7A), Color(0xFFFF6A7A)],
  ),
  BrowserPalette(
    id: 'lavender-haze',
    name: 'Lavender Haze',
    subtitle: 'Lilac fading into periwinkle blue.',
    tag: '🎨 Gradient',
    accent: Color(0xFF5B33C7),
    chrome: Color(0xFFF7F3FF),
    raised: Color(0xFFE4D9FB),
    soft: Color(0xFFC6B6EC),
    ink: Color(0xFF201A3A),
    muted: Color(0xFF5A5278),
    gradient: [Color(0xFFE8DEFF), Color(0xFFC7B6FA), Color(0xFF9FB9FF)],
  ),
  BrowserPalette(
    id: 'tidepool',
    name: 'Tidepool',
    subtitle: 'Sea-glass aqua deepening to open water.',
    tag: '🎨 Gradient',
    accent: Color(0xFF0B6F86),
    chrome: Color(0xFFF0FBFA),
    raised: Color(0xFFCFEFF0),
    soft: Color(0xFF9FD3D7),
    ink: Color(0xFF0F2A33),
    muted: Color(0xFF3D5C66),
    gradient: [Color(0xFFCDF3EF), Color(0xFF8BDCEB), Color(0xFF78AEFF)],
  ),
  BrowserPalette(
    id: 'meadow-mist',
    name: 'Meadow Mist',
    subtitle: 'Fresh lime greens melting into mint.',
    tag: '🎨 Gradient',
    accent: Color(0xFF2E7D32),
    chrome: Color(0xFFF4FBEA),
    raised: Color(0xFFDCF0BE),
    soft: Color(0xFFB4D68C),
    ink: Color(0xFF16260F),
    muted: Color(0xFF4A5E3B),
    gradient: [Color(0xFFE8F7C4), Color(0xFFB3E8A4), Color(0xFF69D2A6)],
  ),
  BrowserPalette(
    id: 'forge-flame',
    name: 'Forge Flame',
    subtitle: 'Coal black rising into a forge-orange glow.',
    tag: '🎨 Gradient',
    accent: Color(0xFFFF9A5C),
    chrome: Color(0xFF2A1612),
    raised: Color(0xFF1D0E0B),
    soft: Color(0xFF5A3326),
    ink: Color(0xFFFFF3EA),
    muted: Color(0xFFD9B8A6),
    gradient: [Color(0xFF2A0F0A), Color(0xFF85250F), Color(0xFFB23A14)],
  ),
  BrowserPalette(
    id: 'dusk-bloom',
    name: 'Dusk Bloom',
    subtitle: 'Indigo night blooming into magenta.',
    tag: '🎨 Gradient',
    accent: Color(0xFFFF8FC0),
    chrome: Color(0xFF221A45),
    raised: Color(0xFF150F33),
    soft: Color(0xFF4A3C7A),
    ink: Color(0xFFF8F3FF),
    muted: Color(0xFFC9BCE6),
    gradient: [Color(0xFF1B1340), Color(0xFF4B2A7B), Color(0xFFA83C7A)],
  ),
  BrowserPalette(
    id: 'deep-lagoon',
    name: 'Deep Lagoon',
    subtitle: 'Midnight teal opening into green-blue water.',
    tag: '🎨 Gradient',
    accent: Color(0xFF5CE0D8),
    chrome: Color(0xFF0C3340),
    raised: Color(0xFF06222E),
    soft: Color(0xFF215A68),
    ink: Color(0xFFEAFBFB),
    muted: Color(0xFFA8D2D6),
    gradient: [Color(0xFF062E3F), Color(0xFF0A5163), Color(0xFF0D6F72)],
  ),
  BrowserPalette(
    id: 'pine-hollow',
    name: 'Pine Hollow',
    subtitle: 'Forest shadow lit by evergreen.',
    tag: '🎨 Gradient',
    accent: Color(0xFF7BE0A0),
    chrome: Color(0xFF12301F),
    raised: Color(0xFF0A1E15),
    soft: Color(0xFF2C5C41),
    ink: Color(0xFFEDFBF2),
    muted: Color(0xFFA9CDB8),
    gradient: [Color(0xFF0E2A1F), Color(0xFF1B5E3F), Color(0xFF2F7A4A)],
  ),
  BrowserPalette(
    id: 'smoke-ash',
    name: 'Smoke & Ash',
    subtitle: 'Charcoal smoke, named for our salamander.',
    tag: '🎨 Gradient',
    accent: Color(0xFF8CB4FF),
    chrome: Color(0xFF25272D),
    raised: Color(0xFF131418),
    soft: Color(0xFF454953),
    ink: Color(0xFFF4F5F8),
    muted: Color(0xFFB6BAC6),
    gradient: [Color(0xFF17181C), Color(0xFF3A3D45), Color(0xFF575C68)],
  ),
  kHighContrastDarkPalette,
  kHighContrastLightPalette,
];

/// Soft layer used for the selected tab and the address field on a gradient
/// theme, so the gradient shows through while text stays readable. The same
/// value is used in the contrast test.
Color gradientVeil(BrowserPalette p) =>
    p.isDark ? const Color(0x57000000) : const Color(0xC7FFFFFF); // 34% black / 78% white

/// Used for every private window, regardless of the saved theme (like the
/// purple private theme in other major browsers).
const BrowserPalette kPrivatePalette = BrowserPalette(
  id: 'private',
  name: 'Private',
  subtitle: 'Private browsing theme.',
  tag: '🕶 Private',
  accent: Color(0xFFB67BFF),
  chrome: Color(0xFF2B1B4D),
  raised: Color(0xFF1B0E36),
  soft: Color(0xFF4A3478),
  ink: Color(0xFFF6F0FF),
  muted: Color(0xFFB9A8DA),
);

/// Windows "High contrast black"-style theme: pure black surfaces, white text
/// and a bright accent, with strong borders. Chosen automatically when the OS
/// high-contrast mode is on.
const BrowserPalette kHighContrastDarkPalette = BrowserPalette(
  id: 'high-contrast',
  name: 'High contrast (dark)',
  subtitle: 'Maximum contrast: black surfaces, white text, bright accents.',
  tag: '◐ Accessibility',
  accent: Color(0xFF1AEBFF),
  chrome: Color(0xFF000000),
  raised: Color(0xFF101010),
  soft: Color(0xFFFFFFFF),
  ink: Color(0xFFFFFFFF),
  muted: Color(0xFFE6E6E6),
);

/// Windows "High contrast white"-style theme.
const BrowserPalette kHighContrastLightPalette = BrowserPalette(
  id: 'high-contrast-light',
  name: 'High contrast (light)',
  subtitle: 'Maximum contrast: white surfaces, black text, deep accents.',
  tag: '◑ Accessibility',
  accent: Color(0xFF37006E),
  chrome: Color(0xFFFFFFFF),
  raised: Color(0xFFEFEFEF),
  soft: Color(0xFF000000),
  ink: Color(0xFF000000),
  muted: Color(0xFF1A1A1A),
);

/// Picks the theme for the current accessibility state.
BrowserPalette effectivePalette(
  BrowserPalette chosen, {
  required bool isPrivate,
  required bool highContrast,
  required Brightness platformBrightness,
}) {
  if (highContrast) {
    return platformBrightness == Brightness.light
        ? kHighContrastLightPalette
        : kHighContrastDarkPalette;
  }
  return isPrivate ? kPrivatePalette : chosen;
}

/// WCAG 2.x contrast ratio between two opaque colours.
double contrastRatio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}
