import 'package:flutter/material.dart';

/// One shortcut tile on the start page.
class QuickLink {
  const QuickLink(this.name, this.uri, this.color);

  final String name;
  final Uri uri;
  final Color color;
}

/// A fixed row of six well-known sites. The browser keeps no history, so these
/// are the same for everyone rather than personalised. (Not `const`: [Uri]
/// has no constant constructor for a parsed address.)
final List<QuickLink> kQuickLinks = [
  QuickLink('Wikipedia', Uri.parse('https://www.wikipedia.org/'), const Color(0xFF4B5563)),
  QuickLink('YouTube', Uri.parse('https://www.youtube.com/'), const Color(0xFFE53935)),
  QuickLink('OpenStreetMap', Uri.parse('https://www.openstreetmap.org/'), const Color(0xFF2E9E5B)),
  QuickLink('GitHub', Uri.parse('https://github.com/'), const Color(0xFF6E5494)),
  QuickLink('Reddit', Uri.parse('https://www.reddit.com/'), const Color(0xFFFF5A1F)),
  QuickLink('BBC News', Uri.parse('https://www.bbc.com/news'), const Color(0xFFB80000)),
];
