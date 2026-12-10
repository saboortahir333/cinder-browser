import 'package:flutter/material.dart';

import '../../shared/widgets/cinder_page.dart';
import 'tab_card.dart';
import 'tabs_controller.dart';

/// The grid of open tabs. Tap a card to switch, X to close, "New tab" to open
/// another.
class TabSwitcherPage extends StatelessWidget {
  const TabSwitcherPage({super.key, required this.controller});

  final TabsController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final tabs = controller.tabs;

        Widget cardFor(int i) {
          final tab = tabs[i];
          final host = tab.hasPage ? (Uri.tryParse(tab.url!)?.host ?? '') : '';
          return TabCard(
            title: tab.title,
            subtitle: tab.hasPage ? host : 'Start page',
            selected: i == controller.activeIndex,
            onTap: () {
              controller.select(i);
              Navigator.of(context).pop();
            },
            onClose: () => controller.close(i),
          );
        }

        return CinderPage(
          title: '${tabs.length} ${tabs.length == 1 ? 'tab' : 'tabs'}',
          body: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                  children: [
                    // Two cards per row; each row is as tall as its taller card
                    // so large text can never overflow.
                    for (var i = 0; i < tabs.length; i += 2)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(child: cardFor(i)),
                              const SizedBox(width: 12),
                              Expanded(
                                child: i + 1 < tabs.length
                                    ? cardFor(i + 1)
                                    : const SizedBox.shrink(),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('New tab'),
                    onPressed: () {
                      controller.newTab();
                      Navigator.of(context).pop();
                    },
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
