import 'package:cupertino_ui/cupertino_ui.dart';

import '../engine/download_engine_binding.dart';
import '../engine/models/bt_traffic.dart';
import '../utils/app_colors.dart';
import '../utils/format_util.dart';

/// 每个会话只显示一组累计值，多个任务共享的连接不会被分摊或重复计数。
class BtTrafficPanel extends StatelessWidget {
  const BtTrafficPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = AppColors(context);
    final style = colors.itemMetadataStyle.copyWith(fontSize: 13);
    return ValueListenableBuilder<BtTraffic?>(
      valueListenable: DownloadEngineBinding.btTraffic,
      builder: (context, traffic, _) {
        if (traffic == null) return const SizedBox.shrink();
        final rows = [
          ('合计', traffic.total),
          ('Tracker HTTP(S)', traffic.trackerHttp),
          ('Tracker UDP', traffic.trackerUdp),
          ('Peer TCP', traffic.peerTcp),
          ('Peer µTP', traffic.peerUtp),
          ('DHT', traffic.dht),
          ('正文（单列）', traffic.body),
        ];
        Widget cell(String text, {bool left = false, bool bold = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Text(
            text,
            textAlign: left ? TextAlign.start : TextAlign.end,
            style: bold ? style.copyWith(fontWeight: FontWeight.w600, color: colors.label) : style,
          ),
        );
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Table(
                columnWidths: const {0: FlexColumnWidth(1.55)},
                children: [
                  TableRow(children: [cell('通道', left: true), cell('接收 ↓'), cell('发送 ↑')]),
                  for (final (name, counts) in rows)
                    TableRow(
                      children: [
                        cell(name, left: true, bold: name == '合计'),
                        cell(FormatUtil.size(counts.received), bold: name == '合计'),
                        cell(FormatUtil.size(counts.sent), bold: name == '合计'),
                      ],
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text('合计包含握手、加密和 µTP 重传等开销。正文单独列出，重启内核后清零。', style: style),
            ],
          ),
        );
      },
    );
  }
}
