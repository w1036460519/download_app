import 'package:cupertino_ui/cupertino_ui.dart';

import '../utils/app_colors.dart';

/// 底部路径过长时从末尾省略。
class BrowsePath extends StatelessWidget {
  const BrowsePath(this.parts, {super.key});

  final List<String> parts;

  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Text(
        '路径：${parts.join(' / ')}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 12, color: AppColors(context).secondary),
      ),
    ),
  );
}
