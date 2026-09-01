import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../download_task.dart';
import '../engine/magnet/magnet_task_handler.dart';

/// 文件选择对话框
///
/// 用于 Torrent 文件和磁力链接的文件选择。
/// 支持两种模式：
/// 1. 预加载模式：传入 [files] 直接展示文件列表
/// 2. 轮询模式：传入 [task]，对话框内部定时轮询文件列表（用于元数据未就绪的磁力链接）
///
/// 行为：
/// - loading 态显示加载指示器，每 2 秒轮询一次文件列表
/// - 文件就绪后切换到文件列表视图，启动 30 秒倒计时
/// - 30 秒超时自动按当前选中状态确认（默认全选 = 下载全部）
/// - 取消返回 null，任务保持暂停
///
/// 返回值：`List<int>` 选中的文件索引列表（空列表 = 下载全部）；null = 取消
class FileSelectionDialog extends StatefulWidget {
  /// 任务对象（轮询模式必需）
  final DownloadTask task;

  /// 预加载的文件列表（可选，非空时跳过 loading 直接进入文件列表）
  final List<Map<String, dynamic>>? files;

  /// 超时秒数，文件就绪后到达此时间自动下载全部
  final int timeoutSeconds;

  const FileSelectionDialog({
    super.key,
    required this.task,
    this.files,
    this.timeoutSeconds = 30,
  });

  @override
  State<FileSelectionDialog> createState() => _FileSelectionDialogState();
}

class _FileSelectionDialogState extends State<FileSelectionDialog> {
  /// 文件列表（null = 尚未加载）
  List<Map<String, dynamic>>? _files;

  /// 选中的文件索引集合
  final Set<int> _selectedIndexes = {};

  /// 剩余秒数（文件就绪后开始倒计时）
  int _remainingSeconds = 0;

  /// 倒计时定时器
  Timer? _timer;

  /// 轮询定时器
  Timer? _pollTimer;

  /// 是否正在加载
  bool get _isLoading => _files == null;

  @override
  void initState() {
    super.initState();
    // 预加载模式：直接使用传入的文件列表
    if (widget.files != null && widget.files!.isNotEmpty) {
      _files = widget.files;
      _selectAll();
      _startCountdown();
    } else {
      // 轮询模式：立即尝试获取一次，然后启动定时轮询
      _pollForFiles();
      _pollTimer = Timer.periodic(const Duration(seconds: 2), (_) {
        _pollForFiles();
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _pollTimer?.cancel();
    super.dispose();
  }

  /// 全选
  void _selectAll() {
    _selectedIndexes.clear();
    if (_files != null) {
      _selectedIndexes.addAll(List.generate(_files!.length, (i) => i));
    }
  }

  /// 轮询获取文件列表
  Future<void> _pollForFiles() async {
    if (!mounted) return;
    final files = await MagnetTaskHandler.instance.getTorrentInfo(widget.task);
    if (!mounted) return;
    if (files.isNotEmpty) {
      _pollTimer?.cancel();
      setState(() {
        _files = files;
        _selectAll();
      });
      _startCountdown();
    }
  }

  /// 启动倒计时
  void _startCountdown() {
    _remainingSeconds = widget.timeoutSeconds;
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() {
        _remainingSeconds--;
      });
      if (_remainingSeconds <= 0) {
        timer.cancel();
        // 超时自动下载全部（当前选中状态，默认全选）
        _confirm();
      }
    });
  }

  /// 重置倒计时（用户操作时调用）
  void _resetTimer() {
    _timer?.cancel();
    _startCountdown();
  }

  /// 切换文件选中状态
  void _toggleFile(int index) {
    setState(() {
      if (_selectedIndexes.contains(index)) {
        _selectedIndexes.remove(index);
      } else {
        _selectedIndexes.add(index);
      }
    });
    _resetTimer();
  }

  /// 全选 / 全不选
  void _toggleAll() {
    setState(() {
      if (_files == null) return;
      if (_selectedIndexes.length == _files!.length) {
        _selectedIndexes.clear();
      } else {
        _selectedIndexes.addAll(List.generate(_files!.length, (i) => i));
      }
    });
    _resetTimer();
  }

  /// 确认下载
  void _confirm() {
    _timer?.cancel();
    _pollTimer?.cancel();
    Navigator.of(context).pop(_selectedIndexes.toList());
  }

  /// 取消选择（任务保持暂停）
  void _cancel() {
    _timer?.cancel();
    _pollTimer?.cancel();
    Navigator.of(context).pop(null);
  }

  /// 格式化文件大小
  String _formatSize(int bytes) {
    const kb = 1024;
    const mb = 1024 * 1024;
    const gb = 1024 * 1024 * 1024;
    if (bytes < 0) return '--';
    if (bytes < kb) return '$bytes B';
    if (bytes < mb) return '${(bytes / kb).toStringAsFixed(1)} KB';
    if (bytes < gb) return '${(bytes / mb).toStringAsFixed(1)} MB';
    return '${(bytes / gb).toStringAsFixed(1)} GB';
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return PopScope(
      canPop: false,
      child: AlertDialog(
        title: Column(
          children: [
            Text(
              widget.task.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 16),
            ),
            const SizedBox(height: 4),
            if (!_isLoading)
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.timer,
                    size: 13,
                    color: colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '${_remainingSeconds}s 后自动下载全部',
                    style: TextStyle(
                      fontSize: 12,
                      color: _remainingSeconds <= 5
                          ? Colors.orange
                          : colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
          ],
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: _isLoading
              ? _buildLoading(colorScheme)
              : _buildFileList(colorScheme),
        ),
        actions: [
          TextButton(onPressed: _cancel, child: const Text('取消')),
          FilledButton(
            onPressed: _isLoading ? null : _confirm,
            child: Text(
              _isLoading ? '加载中...' : '下载 (${_selectedIndexes.length})',
            ),
          ),
        ],
      ),
    );
  }

  /// 加载态视图
  Widget _buildLoading(ColorScheme colorScheme) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 24),
        CircularProgressIndicator(color: colorScheme.primary),
        const SizedBox(height: 16),
        Text(
          '正在获取文件列表...',
          style: TextStyle(fontSize: 14, color: colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 8),
        Text(
          '超时后将自动下载全部文件',
          style: TextStyle(fontSize: 12, color: colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 24),
      ],
    );
  }

  /// 文件列表视图
  Widget _buildFileList(ColorScheme colorScheme) {
    final files = _files!;
    final allSelected = _selectedIndexes.length == files.length;
    final totalSelectedSize = _selectedIndexes.fold<int>(
      0,
      (sum, idx) => sum + (files[idx]['size'] as int? ?? 0),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 8),
        // 全选 / 全不选
        InkWell(
          onTap: _toggleAll,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(8),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                Icon(
                  allSelected
                      ? Icons.check_circle
                      : Icons.radio_button_unchecked,
                  size: 20,
                  color: allSelected
                      ? colorScheme.primary
                      : colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    allSelected ? '取消全选' : '全选',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: colorScheme.onSurface,
                    ),
                  ),
                ),
                Text(
                  '${_selectedIndexes.length}/${files.length}',
                  style: TextStyle(
                    fontSize: 13,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        // 文件列表
        ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.4,
          ),
          child: ListView.builder(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            itemCount: files.length,
            itemBuilder: (context, index) {
              final file = files[index];
              final isSelected = _selectedIndexes.contains(index);
              final size = file['size'] as int? ?? 0;

              return InkWell(
                onTap: () => _toggleFile(index),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        isSelected
                            ? Icons.check_circle
                            : Icons.radio_button_unchecked,
                        size: 20,
                        color: isSelected
                            ? colorScheme.primary
                            : colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              file['path'] as String? ??
                                  file['name'] as String? ??
                                  '文件 $index',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                color: colorScheme.onSurface,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _formatSize(size),
                              style: TextStyle(
                                fontSize: 11,
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 4),
        // 选中大小统计
        Text(
          '已选: ${_formatSize(totalSelectedSize)}',
          style: TextStyle(fontSize: 12, color: colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }
}
