import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter;

import '../engine/engine_config.dart';
import '../utils/app_colors.dart';

class ProxySettings extends StatefulWidget {
  const ProxySettings({super.key, required this.engine});

  final EngineConfig engine;

  @override
  State<ProxySettings> createState() => _ProxySettingsState();
}

class _ProxySettingsState extends State<ProxySettings> {
  late BtProxyType _type;
  late final TextEditingController _host;
  late final TextEditingController _port;
  late final TextEditingController _username;
  late final TextEditingController _password;
  String? _error;

  @override
  void initState() {
    super.initState();
    final EngineConfig engine = widget.engine;
    _type = engine.btProxyType;
    _host = TextEditingController(text: engine.proxyHost);
    _port = TextEditingController(text: engine.proxyPort > 0 ? '${engine.proxyPort}' : '');
    _username = TextEditingController(text: engine.proxyAuthEnabled ? engine.proxyUsername : '');
    _password = TextEditingController(text: engine.proxyAuthEnabled ? engine.proxyPassword : '');
  }

  @override
  void dispose() {
    _host.dispose();
    _port.dispose();
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  void _save() {
    final String host = _host.text.trim();
    final int port = int.tryParse(_port.text) ?? 0;
    if (_type != BtProxyType.none && (host.isEmpty || port <= 0 || port > 65535)) {
      setState(() => _error = '请输入服务器地址和 1–65535 之间的端口');
      return;
    }
    widget.engine.saveBtProxy(_type, host, port, _username.text, _password.text);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors(context);
    return CupertinoPageScaffold(
      backgroundColor: colors.panel,
      navigationBar: CupertinoNavigationBar(
        middle: const Text('代理'),
        trailing: CupertinoButton(padding: EdgeInsets.zero, onPressed: _save, child: const Text('保存')),
      ),
      child: SafeArea(
        child: ListView(
          children: [
            CupertinoListSection.insetGrouped(
              header: const Text('代理类型'),
              children: [
                for (final BtProxyType type in BtProxyType.values)
                  CupertinoListTile(
                    title: Text(type.label),
                    trailing: type == _type ? Icon(CupertinoIcons.check_mark, color: colors.action) : null,
                    onTap: () => setState(() {
                      _type = type;
                      _error = null;
                    }),
                  ),
              ],
            ),
            if (_type != BtProxyType.none)
              CupertinoListSection.insetGrouped(
                header: const Text('服务器'),
                footer: _error == null ? null : Text(_error!, style: TextStyle(color: colors.error)),
                children: [
                  _field('服务器', _host),
                  _field('端口', _port, number: true),
                  if (_type.supportsCredentials) ...[_field('用户名', _username), _field('密码', _password, secret: true)],
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _field(String name, TextEditingController controller, {bool number = false, bool secret = false}) =>
      CupertinoTextFormFieldRow(
        prefix: Text(name),
        controller: controller,
        textAlign: TextAlign.end,
        autocorrect: false,
        enableSuggestions: false,
        obscureText: secret,
        keyboardType: number ? TextInputType.number : TextInputType.text,
        inputFormatters: number ? [FilteringTextInputFormatter.digitsOnly] : null,
      );
}
