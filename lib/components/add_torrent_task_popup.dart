import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'add_task_header.dart';
import 'add_torrent_task.dart';

class AddTorrentTaskPopup extends StatelessWidget {
  const AddTorrentTaskPopup({super.key, required this.content});

  final AddTorrentTask content;

  static Future<bool?> show(BuildContext context, AddTorrentTask content) => showCupertinoModalPopup<bool>(
    context: context,
    builder: (_) => AddTorrentTaskPopup(content: content),
  );

  @override
  Widget build(BuildContext context) => SafeArea(
    bottom: false,
    child: Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox.expand(
        child: GlassContainer(
          shape: const LiquidRoundedSuperellipse(borderRadius: 24),
          useOwnLayer: true,
          clipBehavior: Clip.antiAlias,
          child: SafeArea(
            top: false,
            child: Column(
              children: [
                const AddTaskHeader(),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) => SingleChildScrollView(
                      physics: constraints.maxHeight < 460 ? null : const NeverScrollableScrollPhysics(),
                      child: SizedBox(
                        height: constraints.maxHeight < 460 ? 460 : constraints.maxHeight,
                        child: content,
                      ),
                    ),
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
