import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../engine/engine_config.dart';
import '../utils/app_colors.dart';
import 'multiline_input.dart';

class TrackerSettings extends StatefulWidget {
  const TrackerSettings({super.key, required this.engine, this.mobile = false});

  final EngineConfig engine;
  final bool mobile;

  @override
  State<TrackerSettings> createState() => _TrackerSettingsState();
}

class _TrackerSettingsState extends State<TrackerSettings> {
  late final TextEditingController _controller;
  late List<String> _trackers;
  int _invalid = 0;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _trackers = widget.engine.trackers;
    _controller = TextEditingController(text: _trackers.join('\n'));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _parse(String text) {
    final Set<String> trackers = <String>{};
    int invalid = 0;
    for (final String line in text.split(RegExp(r'\r\n?|\n'))) {
      final String value = line.trim();
      if (value.isEmpty) continue;
      if (!isValidTracker(value)) {
        invalid++;
        continue;
      }
      trackers.add(value);
    }
    // 地址本身总要保存，只有提示、数量或保存按钮状态改变时才更新界面。
    final changed = _trackers.length != trackers.length || _invalid != invalid || _error != null;
    _trackers = trackers.toList();
    if (changed) {
      setState(() {
        _invalid = invalid;
        _error = null;
      });
    }
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.engine.saveTrackers(_trackers);
      if (mounted && ModalRoute.of(context)?.isCurrent == true) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = '无法保存 Tracker 设置，请重试';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors(context);
    final excess = _trackers.length > maxTrackers;
    final status =
        _error ??
        (excess
            ? '最多可设置 $maxTrackers 个 Tracker'
            : _invalid > 0
            ? '有 $_invalid 行地址无效'
            : '已识别 ${_trackers.length} 个 Tracker');
    final invalid = excess || _invalid > 0 || _error != null;
    if (!widget.mobile) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 14,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('Tracker', style: colors.itemNameStyle.copyWith(fontSize: 17, fontWeight: FontWeight.w600)),
              ),
              GlassIconButton(
                style: GlassButtonStyle.clear,
                size: 28,
                iconSize: 15,
                semanticLabel: '关闭 Tracker 设置',
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(CupertinoIcons.xmark),
              ),
            ],
          ),
          Text('添加公开磁链时补充 Tracker，重复添加也会合并新站点。每行一个地址，支持 UDP（须指定端口）、HTTP 和 HTTPS，重复地址会自动合并。', style: colors.itemMetadataStyle),
          Expanded(
            child: CupertinoTextField(
              controller: _controller,
              enabled: !_saving,
              onChanged: _parse,
              expands: true,
              maxLines: null,
              autocorrect: false,
              enableSuggestions: false,
              keyboardType: TextInputType.multiline,
              textInputAction: TextInputAction.newline,
              textAlignVertical: TextAlignVertical.top,
              padding: const EdgeInsets.all(12),
              style: TextStyle(fontSize: 13, height: 1.5, color: colors.label),
              placeholder: '输入或粘贴 Tracker 地址',
              placeholderStyle: TextStyle(fontSize: 13, color: colors.secondary),
              decoration: BoxDecoration(
                color: colors.elevatedSurface,
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: colors.separator, width: .5),
              ),
            ),
          ),
          Row(
            spacing: 10,
            children: [
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    status,
                    style: colors.itemMetadataStyle.copyWith(color: invalid ? colors.error : colors.secondary),
                  ),
                ),
              ),
              GlassButton.custom(
                height: 32,
                width: 80,
                shape: const LiquidRoundedRectangle(borderRadius: 8),
                style: GlassButtonStyle.prominent,
                enabled: !_saving && !excess && _invalid == 0,
                onTap: _save,
                child: _saving
                    ? const CupertinoActivityIndicator()
                    : Text('保存', style: TextStyle(fontSize: 13, color: colors.onFilledAction)),
              ),
            ],
          ),
        ],
      );
    }
    // Scaffold 避让键盘后会消耗子树中的底部 viewInsets。
    final bool keyboardVisible = MediaQuery.viewInsetsOf(context).bottom > 0;
    return GlassScaffold(
      backgroundColor: AppColors(context).page,
      extendBody: false,
      resizeToAvoidBottomInset: true,
      appBar: GlassAppBar(
        title: const Text('Tracker'),
        leading: GlassIconButton(
          icon: const Icon(CupertinoIcons.back),
          semanticLabel: '返回',
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        actions: [
          GlassIconButton(
            icon: _saving ? const CupertinoActivityIndicator() : const Icon(CupertinoIcons.check_mark),
            semanticLabel: '保存',
            onPressed: _saving || excess || _invalid > 0 ? null : _save,
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: MultilineInput(
                      glass: true,
                      controller: _controller,
                      placeholder: '添加公开磁链时补充 Tracker，重复添加也会合并新站点。每行一个地址，支持 UDP（须指定端口）、HTTP 和 HTTPS',
                      onChanged: _parse,
                      enabled: !_saving,
                      keyboardVisible: keyboardVisible,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                    child: Text(status, style: colors.editorCaption(error: invalid)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
