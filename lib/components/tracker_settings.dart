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
      final Uri? uri = Uri.tryParse(value);
      if (uri == null ||
          !const {'udp', 'http', 'https'}.contains(uri.scheme) ||
          uri.host.isEmpty ||
          RegExp(r'\s').hasMatch(value) ||
          (uri.hasPort && (uri.port < 1 || uri.port > 65535))) {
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
    // Scaffold 避让键盘后会消耗子树中的底部 viewInsets。
    final bool keyboardVisible = MediaQuery.viewInsetsOf(context).bottom > 0;
    return GlassScaffold(
      backgroundColor: CupertinoColors.systemBackground.resolveFrom(context),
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
            onPressed: _saving || _invalid > 0 ? null : _save,
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Padding(
              padding: EdgeInsets.all(widget.mobile ? 16 : 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: MultilineInput(
                      glass: widget.mobile,
                      controller: _controller,
                      placeholder: '每行输入一个 Tracker 地址，支持 UDP、HTTP 和 HTTPS',
                      onChanged: _parse,
                      enabled: !_saving,
                      keyboardVisible: keyboardVisible,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                    child: Text(
                      _error ?? (_invalid > 0 ? '有 $_invalid 行地址无效' : '已识别 ${_trackers.length} 个 Tracker'),
                      style: colors.editorCaption(error: _invalid > 0 || _error != null),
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
}
