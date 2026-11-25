import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'add_task_header.dart';
import 'add_torrent_task.dart';

class AddTorrentTaskDialog extends StatelessWidget {
  const AddTorrentTaskDialog({super.key, required this.content});

  final AddTorrentTask content;

  static Future<bool?> show(BuildContext context, AddTorrentTask content) => showCupertinoDialog<bool>(
    context: context,
    barrierDismissible: true,
    builder: (_) => AddTorrentTaskDialog(content: content),
  );

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: SizedBox(
          width: 600,
          height: 680,
          child: GlassContainer(
            shape: const LiquidRoundedSuperellipse(borderRadius: 24),
            useOwnLayer: true,
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                const AddTaskHeader(),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) => constraints.maxHeight < 460
                        ? SingleChildScrollView(child: SizedBox(height: 460, child: content))
                        : content,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
