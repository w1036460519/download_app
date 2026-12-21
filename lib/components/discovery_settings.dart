import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../engine/discovery_nodes.dart';
import '../engine/engine_config.dart';
import '../utils/app_colors.dart';

class DiscoverySettings extends StatefulWidget {
  const DiscoverySettings({super.key, required this.engine, this.mobile = false});

  final EngineConfig engine;
  final bool mobile;

  @override
  State<DiscoverySettings> createState() => _DiscoverySettingsState();
}

class _DiscoverySettingsState extends State<DiscoverySettings> {
  late final _fields = {
    for (final kind in DiscoveryKind.values) kind: TextEditingController(text: widget.engine.nodes[kind].join('\n')),
  };
  late DiscoveryNodes _nodes = widget.engine.nodes;
  late bool _btInbound = _nodes.btInbound;
  late bool _ed2kInbound = _nodes.ed2kInbound;
  bool _saving = false;
  String? _invalid;
  String? _error;

  @override
  void dispose() {
    for (final controller in _fields.values) {
      controller.dispose();
    }
    super.dispose();
  }

  void _parse(String _) {
    setState(() {
      _error = null;
      try {
        _nodes = DiscoveryNodes.parse({for (final entry in _fields.entries) entry.key: entry.value.text})
            .withInbound(bt: _btInbound, ed2k: _ed2kInbound);
        _invalid = null;
      } on FormatException catch (e) {
        _invalid = e.message;
      }
    });
  }

  Widget _listener(AppColors colors, {required bool bt}) {
    final label = bt ? 'BT 入站连接' : 'ED2K 入站连接';
    final port = bt ? DiscoveryNodes.btPort : DiscoveryNodes.ed2kPort;
    Widget transport(String name, InboundState? state) {
      final detail = switch (state) {
        InboundState.listening => '正在监听',
        InboundState.unavailable => '监听失败，请检查端口是否被占用',
        InboundState.disabled => '当前已关闭',
        InboundState.waiting => '网络离线或已暂停',
        InboundState.unknown => '状态未知',
        null => '',
      };
      return Text(
        '$name $port${detail.isEmpty ? "" : " · $detail"}',
        style: colors.itemMetadataStyle.copyWith(
          color: state == InboundState.unavailable ? colors.error : colors.secondary,
        ),
      );
    }

    return Row(
      spacing: 12,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: colors.itemNameStyle),
              ValueListenableBuilder(
                valueListenable: widget.engine.inbound,
                builder: (context, status, _) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    transport('TCP', bt ? status?.bt : status?.ed2k),
                    if (bt) transport('µTP / UDP', status?.utp),
                  ],
                ),
              ),
            ],
          ),
        ),
        GlassSwitch(
          key: ValueKey(bt ? 'bt_inbound' : 'ed2k_inbound'),
          value: bt ? _btInbound : _ed2kInbound,
          activeColor: colors.action,
          semanticLabel: label,
          onChanged: (value) {
            if (_saving) return;
            if (bt) {
              _btInbound = value;
            } else {
              _ed2kInbound = value;
            }
            _parse('');
          },
        ),
      ],
    );
  }

  Future<void> _save() async {
    if (_saving || _invalid != null) return;
    setState(() => _saving = true);
    try {
      await widget.engine.saveNodes(_nodes);
      if (mounted && ModalRoute.of(context)?.isCurrent == true) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = '无法保存节点设置，请重试';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors(context);
    final error = _invalid ?? _error;
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        if (!widget.mobile)
          Row(
            children: [
              Expanded(
                child: Text('P2P 节点', style: colors.itemNameStyle.copyWith(fontSize: 17, fontWeight: FontWeight.w600)),
              ),
              GlassIconButton(
                style: GlassButtonStyle.clear,
                size: 28,
                iconSize: 15,
                semanticLabel: '关闭节点设置',
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(CupertinoIcons.xmark),
              ),
            ],
          ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(vertical: 8),
            children: [
              if (widget.engine.invalidNodes)
                Text('上次的节点配置无效，已停用。请重新填写后保存。', style: colors.itemMetadataStyle.copyWith(color: colors.error)),
              Text('开启后允许其他设备主动连接本机。默认关闭，开启和关闭均需保存并重启应用。', style: colors.itemMetadataStyle),
              const SizedBox(height: 10),
              _listener(colors, bt: true),
              const SizedBox(height: 12),
              _listener(colors, bt: false),
              const SizedBox(height: 20),
              Text('仅填写可信的公网 IPv4 地址和端口，每行一个，每类最多 64 个。留空可停用该类节点。保存后重启应用生效。', style: colors.itemMetadataStyle),
              for (final kind in DiscoveryKind.values) ...[
                const SizedBox(height: 16),
                Text(kind.label, style: colors.itemNameStyle),
                if (kind == DiscoveryKind.peers) Text('所有 ED2K 任务都会向这些来源查询文件。', style: colors.itemMetadataStyle),
                const SizedBox(height: 6),
                CupertinoTextField(
                  key: ValueKey(kind),
                  controller: _fields[kind],
                  enabled: !_saving,
                  onChanged: _parse,
                  minLines: 2,
                  maxLines: 4,
                  autocorrect: false,
                  enableSuggestions: false,
                  keyboardType: TextInputType.multiline,
                  textInputAction: TextInputAction.newline,
                  padding: const EdgeInsets.all(10),
                  placeholder: 'IPv4:端口',
                  style: TextStyle(fontSize: 14, color: colors.label, height: 1.4),
                  decoration: BoxDecoration(
                    color: colors.elevatedSurface,
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: colors.separator, width: .5),
                  ),
                ),
              ],
            ],
          ),
        ),
        Row(
          spacing: 10,
          children: [
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Text(
                  error ?? '已识别 ${_nodes.count} 个节点',
                  style: colors.itemMetadataStyle.copyWith(color: error == null ? colors.secondary : colors.error),
                ),
              ),
            ),
            GlassButton.custom(
              width: 80,
              height: widget.mobile ? 44 : 32,
              shape: const LiquidRoundedRectangle(borderRadius: 8),
              style: GlassButtonStyle.prominent,
              enabled: !_saving && _invalid == null,
              onTap: _save,
              child: _saving
                  ? const CupertinoActivityIndicator()
                  : Text('保存', style: TextStyle(fontSize: 14, color: colors.onFilledAction)),
            ),
          ],
        ),
      ],
    );
    if (!widget.mobile) return body;
    return GlassScaffold(
      backgroundColor: colors.page,
      extendBody: false,
      resizeToAvoidBottomInset: true,
      appBar: GlassAppBar(
        title: const Text('P2P 节点'),
        leading: GlassIconButton(
          icon: const Icon(CupertinoIcons.back),
          semanticLabel: '返回',
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ),
      body: SafeArea(
        top: false,
        child: Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 10), child: body),
      ),
    );
  }
}
