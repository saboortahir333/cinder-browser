import 'package:flutter/material.dart';

import 'tabs_controller.dart';

/// Grid of open tabs. Tap to switch, X to close, + for a new tab.
class TabSwitcherPage extends StatelessWidget {
  const TabSwitcherPage({super.key, required this.controller});

  final TabsController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final tabs = controller.tabs;
        return Scaffold(
          appBar: AppBar(
            title: Text('${tabs.length} ${tabs.length == 1 ? 'tab' : 'tabs'}'),
            actions: [
              IconButton(
                tooltip: 'New tab',
                icon: const Icon(Icons.add),
                onPressed: () {
                  controller.newTab();
                  Navigator.of(context).pop();
                },
              ),
            ],
          ),
          body: GridView.builder(
            padding: const EdgeInsets.all(12),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 1.3,
            ),
            itemCount: tabs.length,
            itemBuilder: (context, i) {
              final tab = tabs[i];
              final selected = i == controller.activeIndex;
              final scheme = Theme.of(context).colorScheme;
              return Card(
                clipBehavior: Clip.antiAlias,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(
                    color: selected ? scheme.primary : Colors.transparent,
                    width: 2,
                  ),
                ),
                child: InkWell(
                  onTap: () {
                    controller.select(i);
                    Navigator.of(context).pop();
                  },
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 4, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Align(
                          alignment: Alignment.centerRight,
                          child: IconButton(
                            tooltip: 'Close tab',
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.close, size: 18),
                            onPressed: () => controller.close(i),
                          ),
                        ),
                        Text(
                          tab.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const Spacer(),
                        Text(
                          tab.hasPage ? Uri.tryParse(tab.url!)?.host ?? '' : 'New tab',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}
