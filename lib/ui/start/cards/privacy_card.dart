import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import 'package:saboor_browser/ui/start/cards/home_card.dart';

/// "12,345" for 12345.
String groupThousands(int n) {
  final digits = n.abs().toString();
  final out = StringBuffer(n < 0 ? '-' : '');
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) out.write(',');
    out.write(digits[i]);
  }
  return out.toString();
}

/// How many trackers and ads Cinder blocked in this window since it started
/// (a session count; nothing is stored). Tapping opens Privacy and security.
class PrivacyCard extends StatelessWidget {
  const PrivacyCard({
    super.key,
    required this.blocked,
    required this.protectionOn,
    required this.onOpen,
    this.onHide,
  });

  final ValueListenable<int> blocked;
  final bool protectionOn;
  final VoidCallback onOpen;
  final VoidCallback? onHide;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: blocked,
      builder: (context, count, _) {
        final label = protectionOn
            ? '$count trackers and ads blocked this session'
            : 'Protection is off';
        return HomeCard(
          title: 'Privacy',
          onTap: onOpen,
          onHide: onHide,
          semanticLabel: label,
          // The card's own label already says all of this once.
          child: ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.only(top: 2, bottom: 2),
              child: Row(
                children: [
                  Icon(
                    protectionOn ? Icons.shield_rounded : Icons.shield_outlined,
                    size: 34,
                    color: protectionOn
                        ? const Color(0xFF7DE3A0)
                        : const Color(0xB3FFFFFF),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: protectionOn
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                groupThousands(count),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 30,
                                  fontWeight: FontWeight.w300,
                                  height: 1.05,
                                ),
                              ),
                              const Text(
                                'trackers and ads blocked this session',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: Color(0xCCFFFFFF),
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          )
                        : const Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Protection is off',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                'Turn it on in Privacy and security',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: Color(0xCCFFFFFF),
                                  fontSize: 12,
                                ),
                              ),
                            ],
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
