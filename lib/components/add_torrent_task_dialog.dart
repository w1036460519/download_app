import 'package:cupertino_ui/cupertino_ui.dart';

import '../utils/app_colors.dart';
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
          child: CupertinoPopupSurface(
            child: ColoredBox(
              color: AppColors(context).elevatedSurface,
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
    ),
  );
}
