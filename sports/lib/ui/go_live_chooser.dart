import 'package:flutter/material.dart';

import 'obs_dashboard_screen.dart';
import 'phone_go_live_screen.dart';
import 'theme.dart';
import 'video_link_screen.dart';

/// Every "Go live" button opens the chooser: phone camera, OBS or YouTube.
Future<void> showGoLive(BuildContext context) {
  return Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => const GoLiveChooserScreen()));
}

/// Pick a match, then add its YouTube link.
void openVideoLinkPicker(BuildContext context) {
  Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => PhoneMatchPickerScreen(
        title: 'Link YouTube live',
        hint: 'Select the match that is on YouTube',
        pageFor: (match) => VideoLinkScreen(
          matchId: match.matchId,
          title: '${match.teamAName} vs ${match.teamBName}',
        ),
      ),
    ),
  );
}

class GoLiveChooserScreen extends StatelessWidget {
  const GoLiveChooserScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Go live')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          Text(
            'Go live, or record a video?',
            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 14),
          _Option(
            title: 'Link YouTube live',
            subtitle:
                'Already streaming on YouTube? Paste the link and everyone '
                'can watch it on the match page.',
            icon: Icons.smart_display_rounded,
            color: AppColors.amber,
            onTap: () => openVideoLinkPicker(context),
          ),
          const SizedBox(height: 12),
          _Option(
            title: 'Record with overlay',
            subtitle:
                'Pick a match, open the camera in landscape and record a '
                'video with the live score overlay. Saved on your phone.',
            icon: Icons.smartphone_rounded,
            color: AppColors.red,
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const PhoneMatchPickerScreen(),
                ),
              );
            },
          ),
          const SizedBox(height: 12),
          _Option(
            title: 'Go live with OBS',
            subtitle:
                'Open the OBS operator screen with every match, overlay link '
                'and on-air controls.',
            icon: Icons.desktop_windows_rounded,
            color: AppColors.teal,
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const ObsDashboardScreen(embedded: true),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _Option extends StatelessWidget {
  const _Option({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainer,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 12, 16),
          child: Row(
            children: [
              Container(
                width: 54,
                height: 54,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      color.withValues(alpha: 0.85),
                      color.withValues(alpha: 0.45),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Icon(icon, color: Colors.white, size: 28),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 10.5,
                        height: 1.4,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}
