import 'dart:convert';

/// 当前会话的实际状态，独立于待重启生效的开关。
enum InboundState {
  disabled,
  listening,
  unavailable,
  waiting,
  unknown;

  static InboundState parse(Object? value) => switch (value) {
    'disabled' => disabled,
    'listening' => listening,
    'unavailable' => unavailable,
    'waiting' => waiting,
    _ => unknown,
  };
}

typedef InboundStatus = ({InboundState bt, InboundState utp, InboundState ed2k});

InboundStatus readInboundStatus(Object? response) {
  final states = response is Map ? response['inbound'] : null;
  InboundState read(String key) => InboundState.parse(states is Map ? states[key] : null);
  return (bt: read('bt'), utp: read('bt_utp'), ed2k: read('ed2k'));
}

/// 每类地址对应 Rust 启动配置中的一个独立列表，按输入顺序去重。
enum DiscoveryKind {
  servers('ED2K 服务器', 'ed2k_servers', String.fromEnvironment('ED2K_SERVERS')),
  kad('Kad 引导节点', 'kad_bootstrap', String.fromEnvironment('KAD_BOOTSTRAP')),
  dht('BT DHT 引导节点', 'bt_bootstrap', String.fromEnvironment('BT_BOOTSTRAP')),
  peers('ED2K 直连来源', 'ed2k_peers', String.fromEnvironment('ED2K_PEERS'));

  const DiscoveryKind(this.label, this.field, this.initial);
  final String label;
  final String field;
  final String initial;
}

final class DiscoveryNodes {
  DiscoveryNodes._(this._addresses, this.btInbound, this.ed2kInbound);
  static const btPort = int.fromEnvironment('BT_PORT', defaultValue: 6881);
  static const ed2kPort = int.fromEnvironment('ED2K_PORT', defaultValue: 4662);
  final bool btInbound;
  final bool ed2kInbound;
  bool get hasInbound => btInbound || ed2kInbound;
  DiscoveryNodes withInbound({required bool bt, required bool ed2k}) {
    if ((bt && (btPort < 1024 || btPort > 65535)) ||
        (ed2k && (ed2kPort < 1024 || ed2kPort > 65535)) ||
        (bt && ed2k && btPort == ed2kPort)) {
      throw const FormatException('入站端口需要在 1024 到 65535 之间，两个协议不能占用同一端口');
    }
    return DiscoveryNodes._(_addresses, bt, ed2k);
  }

  final Map<DiscoveryKind, List<String>> _addresses;
  List<String> operator [](DiscoveryKind kind) => _addresses[kind]!;
  int get count => _addresses.values.fold(0, (n, list) => n + list.length);
  bool get hasEd2k =>
      this[DiscoveryKind.servers].isNotEmpty ||
      this[DiscoveryKind.kad].isNotEmpty ||
      this[DiscoveryKind.peers].isNotEmpty;
  bool get hasDht => this[DiscoveryKind.dht].isNotEmpty;

  factory DiscoveryNodes.parse(Map<DiscoveryKind, String> input, {bool loopbackOnly = false}) {
    final addresses = <DiscoveryKind, List<String>>{};
    for (final kind in DiscoveryKind.values) {
      final values = <String>{};
      var index = 0;
      for (final line in (input[kind] ?? '').split(RegExp(r'[\r\n,]'))) {
        final address = line.trim();
        if (address.isEmpty) continue;
        index++;
        if (!_valid(address, loopbackOnly)) {
          throw FormatException('${kind.label}的第 $index 个地址无效，请填写公网 IPv4 地址和端口');
        }
        values.add(address);
        if (values.length > 64) throw FormatException('${kind.label}最多可填写 64 个地址');
      }
      addresses[kind] = List.unmodifiable(values);
    }
    return DiscoveryNodes._(addresses, false, false);
  }

  factory DiscoveryNodes.defaults() =>
      DiscoveryNodes.parse({for (final kind in DiscoveryKind.values) kind: kind.initial});

  factory DiscoveryNodes.decode(String saved) {
    final raw = jsonDecode(saved);
    if (raw is! Map<String, dynamic>) throw const FormatException('节点配置格式无效');
    final fields = <DiscoveryKind, String>{};
    for (final kind in DiscoveryKind.values) {
      final list = raw[kind.field];
      if (list is! List || list.any((e) => e is! String)) throw const FormatException('节点列表格式无效');
      fields[kind] = list.join('\n');
    }
    bool enabled(String key) {
      if (!raw.containsKey(key)) return false;
      final value = raw[key];
      if (value is! bool) throw const FormatException('入站配置无效');
      return value;
    }

    return DiscoveryNodes.parse(fields).withInbound(bt: enabled('bt_inbound'), ed2k: enabled('ed2k_inbound'));
  }

  Map<String, Object> toJson() => {
    for (final kind in DiscoveryKind.values) kind.field: this[kind],
    if (btInbound) 'bt_inbound': true,
    if (ed2kInbound) 'ed2k_inbound': true,
  };

  /// 与 native/src/config.rs 的 IPv4 接入规则一致。回环只给本机传输测试使用。
  static bool _valid(String address, bool local) {
    final parts = address.split(':');
    if (parts.length != 2) return false;
    final port = int.tryParse(parts.last);
    if (port == null || port.toString() != parts.last || port < 1 || port > 65535) return false;
    final ip = parts.first.split('.');
    if (ip.length != 4) return false;
    final bytes = <int>[];
    for (final value in ip) {
      final n = int.tryParse(value);
      if (n == null || n < 0 || n > 255 || n.toString() != value) return false;
      bytes.add(n);
    }
    final [a, b, c, _] = bytes;
    if (local) return a == 127 && port >= 1024;
    return !(a == 0 ||
        a == 10 ||
        a == 127 ||
        a >= 224 ||
        (a == 100 && b >= 64 && b <= 127) ||
        (a == 169 && b == 254) ||
        (a == 172 && b >= 16 && b <= 31) ||
        (a == 192 && (b == 168 || b == 0 && (c == 0 || c == 2) || b == 88 && c == 99)) ||
        (a == 198 && (b == 18 || b == 19 || b == 51 && c == 100)) ||
        (a == 203 && b == 0 && c == 113));
  }
}
