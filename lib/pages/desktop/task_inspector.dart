import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../components/chart/download_speed_chart.dart';
import '../../download_task.dart';
import '../../engine/models/task_snapshot.dart';
import '../../task_status.dart';
import '../../utils/app_colors.dart';
import '../../utils/format_util.dart';
import 'name_tooltip.dart';

/// 桌面抽屉使用详情页的快照，切换页签不重新创建任务监听。
class DesktopTaskInspector extends StatelessWidget {
  const DesktopTaskInspector({
    super.key,
    required this.task,
    required this.readDetail,
    required this.status,
    required this.fileCount,
    required this.files,
    required this.tab,
    required this.onTab,
    required this.onCopy,
    required this.onClose,
  });

  final DownloadTask task;
  final TaskSnapshot? Function() readDetail;
  final TaskStatus status;
  final int fileCount;
  final Widget? files;
  final int tab;
  final ValueChanged<int> onTab;
  final ValueChanged<String> onCopy;
  final VoidCallback onClose;

  bool get isBt => task.key?.keyType == kKeyTypeBt;
  bool get completed => status == TaskStatus.completed;

  @override
  Widget build(BuildContext context) {
    final c = AppColors(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        Row(
          children: [
            Expanded(
              child: Text('任务详情', style: c.itemNameStyle.copyWith(fontSize: 17, fontWeight: FontWeight.w600)),
            ),
            GlassIconButton(
              style: GlassButtonStyle.clear,
              size: 28,
              iconSize: 15,
              icon: const Icon(CupertinoIcons.xmark),
              semanticLabel: '关闭任务详情',
              onPressed: onClose,
            ),
          ],
        ),
        GlassSegmentedControl(
          height: 32,
          borderRadius: 8,
          indicatorBorderRadius: 6,
          selectedTextStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          unselectedTextStyle: const TextStyle(fontSize: 13),
          selectedIndex: tab,
          onSegmentSelected: onTab,
          segments: const [
            GlassSegment(label: '详情'),
            GlassSegment(label: '文件'),
          ],
        ),
        Expanded(
          child: tab == 1
              ? files!
              : ListenableBuilder(listenable: task, builder: (context, _) => _details(c, readDetail())),
        ),
      ],
    );
  }

  Widget _details(AppColors c, TaskSnapshot? detail) {
    final parts = detail?.httpParts ?? const <HttpPart>[];
    return SingleChildScrollView(
      key: const PageStorageKey('desktop-task-properties'),
      primary: false,
      padding: const EdgeInsetsDirectional.only(end: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          _properties(c, detail, parts.length),
          GlassDivider(height: .5, color: c.separator),
          _chart(c, detail),
          if (task.key?.keyType == kKeyTypeHttp && parts.length > 1) ...[
            GlassDivider(height: .5, color: c.separator),
            Text('多线程下载', style: c.itemNameStyle.copyWith(fontSize: 13)),
            _threads(c, parts),
          ],
        ],
      ),
    );
  }

  // 只展示可识别的错误类别，避免将带签名的 URL、请求头或用户路径复制到剪贴板。
  String _failureReason(TaskSnapshot? detail) {
    final message = (detail?.lastError ?? '').trim();
    final error = (message.isEmpty ? task.latestSnapshot?.lastError ?? '' : message).toLowerCase();
    if (error.contains('dns error') ||
        error.contains('os error 11001') ||
        error.contains('failed to lookup address') ||
        error.contains('could not resolve host')) {
      return error.contains('os error 11001') ? '域名解析失败（DNS 11001）' : '域名解析失败（DNS）';
    }
    final code = RegExp(r'\bhttp(?:/\d(?:\.\d)?| status(?: code)?| error)?[ :=]+([45]\d\d)\b')
        .firstMatch(error)
        ?.group(1);
    if (code != null) {
      return switch (code) {
        '401' => 'HTTP 401，下载需要身份验证',
        '403' => 'HTTP 403，服务器拒绝访问',
        '404' => 'HTTP 404，找不到资源',
        '429' => 'HTTP 429，请求过于频繁',
        _ => '服务器返回 HTTP $code',
      };
    }
    if (error.contains('no space left') || error.contains('disk full') || error.contains('os error 112)')) {
      return '磁盘空间不足';
    }
    if (error.contains('permission denied') || error.contains('access is denied') || error.contains('os error 5)')) {
      return '访问被拒绝，请检查保存目录权限';
    }
    if (error.contains('certificate') || error.contains('证书')) return '安全证书验证失败';
    if (error.contains('timed out') || error.contains('timeout')) return '请求超时';
    if (error.contains('connection refused')) return '连接被拒绝';
    return '请查看文档中 application/logs 的下载失败记录';
  }

  Widget _properties(AppColors c, TaskSnapshot? detail, int parts) {
    final link = task.downloadLink(detail);
    final path = detail?.savePath ?? task.savePath;
    final size = detail?.totalSize ?? task.totalSize;
    final done = detail?.totalDone ?? task.totalDone;
    final finished = detail?.completedAtMs ?? 0;
    final protocol = switch (task.key?.keyType) {
      kKeyTypeBt => 'BitTorrent',
      kKeyTypeHttp => task.key!.naturalKey.toLowerCase().startsWith('https:') ? 'HTTPS' : 'HTTP',
      _ => '本地',
    };
    final style = c.itemMetadataStyle.copyWith(fontSize: 13);
    final progress = FormatUtil.taskFraction(task.progress);
    Widget field(String label, String value, {String? copyLabel, double? fraction}) => SizedBox(
      height: 26,
      child: Row(
        children: [
          SizedBox(width: 76, child: Text(label, style: style)),
          if (fraction != null) ...[
            Expanded(
              child: CupertinoLinearActivityIndicator(height: 4, progress: fraction, color: c.progressColor(status)),
            ),
            SizedBox(
              width: 64,
              child: Text(
                value,
                textAlign: TextAlign.right,
                style: style.copyWith(color: c.label),
              ),
            ),
          ] else
            Expanded(
              child: DesktopNameTooltip(
                message: value,
                child: Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style.copyWith(color: c.label),
                ),
              ),
            ),
          if (copyLabel != null)
            DesktopNameTooltip.action(
              message: copyLabel,
              child: CupertinoButton(
                padding: EdgeInsets.zero,
                minimumSize: const Size.square(26),
                onPressed: () => onCopy(value),
                child: Icon(CupertinoIcons.doc_on_doc, size: 15, color: c.action),
              ),
            ),
        ],
      ),
    );
    String time(DateTime date) => date.toLocal().toString().split('.').first;
    return Column(
      children: [
        field('任务名称', detail?.name ?? task.name),
        field('任务状态', status.description),
        if (status == TaskStatus.error || status == TaskStatus.fail)
          field('失败原因', _failureReason(detail), copyLabel: '复制失败原因'),
        if (!completed) field('下载进度', progress == null ? '—' : FormatUtil.taskProgress(progress), fraction: progress),
        field('下载大小', completed ? FormatUtil.size(size) : '${FormatUtil.size(done)} / ${FormatUtil.size(size)}'),
        field('保存位置', path.isEmpty ? '—' : path, copyLabel: path.isNotEmpty ? '复制路径' : null),
        if (link != null) field('下载链接', link, copyLabel: '复制下载链接'),
        field('传输协议', protocol),
        if (isBt) field('已选文件', '$fileCount 项') else if (parts > 0) field('下载线程', '$parts 个'),
        field('最高速度', FormatUtil.speed(detail?.maxDownloadRate ?? -1)),
        field('添加时间', time(task.createTime)),
        if (completed && finished > 0)
          field('完成时间', time(DateTime.fromMillisecondsSinceEpoch(finished)))
        else if (status == TaskStatus.downloading)
          field('剩余时间', done >= 0 ? FormatUtil.eta(remainingBytes: size - done, bytesPerSec: task.downloadRate) : '—'),
      ],
    );
  }

  Widget _chart(AppColors c, TaskSnapshot? detail) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 10,
      children: [
        Text('实时速度', style: c.itemNameStyle.copyWith(fontSize: 13)),
        DownloadSpeedChart(
          height: 152,
          compactTooltip: true,
          samples: detail?.downloadRateHistory ?? const [],
          uploadSamples: isBt ? detail?.uploadRateHistory ?? const [] : const [],
          completed: completed,
        ),
      ],
    );
  }

  Widget _threads(AppColors c, List<HttpPart> parts) {
    return Column(
      spacing: 12,
      children: [
        for (final (i, part) in parts.indexed)
          Row(
            spacing: 8,
            children: [
              SizedBox(width: 52, child: Text('线程 ${i + 1}', style: c.itemMetadataStyle)),
              Expanded(
                child: CupertinoLinearActivityIndicator(
                  height: 4,
                  progress: part.fraction,
                  color: part.downloaded == part.end - part.start ? c.success : c.action,
                ),
              ),
              SizedBox(
                width: 56,
                child: Text(
                  FormatUtil.fileProgress(part.downloaded, part.end - part.start),
                  textAlign: TextAlign.right,
                  style: c.itemMetadataStyle,
                ),
              ),
            ],
          ),
      ],
    );
  }
}
