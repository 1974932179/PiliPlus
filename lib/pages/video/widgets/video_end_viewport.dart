import 'package:material_ui/material_ui.dart';

/// Only the video surface gives up input while its end card is visible.
/// Keep the player element and texture mounted through replay and dismissal.
class VideoEndViewport extends StatelessWidget {
  const VideoEndViewport({super.key, required this.player, this.panel});

  final Widget player;
  final Widget? panel;

  @override
  Widget build(BuildContext context) {
    final showing = panel != null;
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeFocus(
          excluding: showing,
          child: ExcludeSemantics(
            excluding: showing,
            child: IgnorePointer(ignoring: showing, child: player),
          ),
        ),
        if (showing) Positioned.fill(child: ClipRect(child: panel!)),
      ],
    );
  }
}
