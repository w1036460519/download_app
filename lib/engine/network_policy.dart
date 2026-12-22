import 'dart:async';

import 'package:flutter/foundation.dart';

import 'discovery_nodes.dart';
import 'engine_http.dart';

/// 设置开关表达用户意图，只有内核的会话快照才能确认是否已经生效。
enum NetworkPolicyState { idle, pending, confirmed, mismatch, unknown }

typedef _Intent = ({int type, bool allowMobile, bool disabled});

extension on _Intent {
  bool get mobileRestricted => type == 2 && !allowMobile;
  bool get online => !disabled && (type == 1 || (type == 2 && allowMobile));

  NetworkPolicyState verify(JsonObject session) {
    if (session case {
      'online': final bool active,
      'network_disabled': final bool blocked,
      'offline_reason': final reason,
      'network': {'occupied': final int occupied},
    }) {
      // Rust 会先登记禁网意图再关闭连接，Draining 期间仍不能显示禁网成功。
      if (blocked != disabled || active != online || (!online && occupied != 0)) {
        return NetworkPolicyState.mismatch;
      }
      final expected = switch ((online, disabled, mobileRestricted)) {
        (true, _, _) => null,
        (_, true, _) => 'user_disabled',
        (_, _, true) => 'mobile_data_restricted',
        _ => 'no_network',
      };
      return reason == expected ? NetworkPolicyState.confirmed : NetworkPolicyState.mismatch;
    }
    return NetworkPolicyState.unknown;
  }
}

/// 独立于任务命令队列。桌面端没有网络变更监听，失败后也必须主动核实最新意图。
final class NetworkPolicySync {
  final _state = ValueNotifier(NetworkPolicyState.idle);
  ValueListenable<NetworkPolicyState> get state => _state;
  final _inbound = ValueNotifier<InboundStatus?>(null);
  ValueListenable<InboundStatus?> get inbound => _inbound;

  _Intent _intent = (type: 1, allowMobile: false, disabled: false);
  EngineHttp? _client;
  Future<void> _pending = Future.value();
  int _version = 0;
  bool _changed = false;
  int? _epoch;
  Timer? _timer;
  int _delay = 1;

  Future<int> set({required int networkType, required bool allowMobileData, bool? networkDisabled}) {
    if (_client != null && networkType != _intent.type) _changed = true;
    _intent = (type: networkType, allowMobile: allowMobileData, disabled: networkDisabled ?? _intent.disabled);
    return _submit();
  }

  /// 首次配置前只缓存最新意图，等任务恢复完成后再下发。
  Future<int> attach(EngineHttp client) {
    _client = client;
    return _submit();
  }

  void detach() {
    _timer?.cancel();
    _version++;
    _client = null;
    _pending = Future.value();
    _intent = (type: 1, allowMobile: false, disabled: _intent.disabled);
    _changed = false;
    _epoch = null;
    _inbound.value = null;
    _state.value = NetworkPolicyState.idle;
  }

  Future<int> _submit() {
    _timer?.cancel();
    _delay = 1;
    final version = ++_version;
    _state.value = NetworkPolicyState.pending;
    final client = _client;
    if (client == null) return Future.value(0);
    final result = _pending.then((_) => _apply(client, version));
    _pending = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<int> _apply(EngineHttp client, int version, {bool readOnly = false}) async {
    if (version != _version) return 0;
    final intent = _intent;
    var accepted = false;
    if (!readOnly) {
      try {
        if (_changed && intent.online) {
          await client.read<void>('v1/network-changed', {}, (_) {});
          if (version != _version) return 0;
        }
        _changed = false;
        await client.read<void>('v1/online', {
          'online': intent.online,
          'network_disabled': intent.disabled,
          'mobile_restricted': intent.mobileRestricted,
        }, (_) {});
        accepted = true;
      } catch (_) {
        // 请求可能已执行而回执丢失。先读取实际状态，避免重复切换网络。
      }
    }
    if (version != _version) return 0;
    JsonObject? session;
    try {
      session = await client.read('v1/session', null, (data) => data as JsonObject);
    } catch (_) {
      // 短时断线不等于策略被拒，也不能当作已禁网。
    }
    if (version != _version) return 0;
    if (session case {'network': {'epoch': final int epoch}}) {
      // 网络切换会撤销旧连接。若回执丢失但网络代次已更新，不重复执行切换。
      if (_epoch != null && epoch != _epoch) _changed = false;
      _epoch = epoch;
    }
    _inbound.value = session == null ? null : readInboundStatus(session);
    if (version != _version) return 0;
    final status = session == null || _changed ? NetworkPolicyState.unknown : intent.verify(session);
    if (status == NetworkPolicyState.confirmed) {
      _state.value = status;
      return 0;
    }
    if (_state.value != status) {
      client.onWarning?.call('[网络] 策略等待确认 state=${status.name} disabled=${intent.disabled}');
    }
    // 写入有回执而查询失败时只补查询。换网回执丢失时也要先核实网络代次。
    final verifyOnly = _changed ? session == null : (accepted || readOnly) && status == NetworkPolicyState.unknown;
    _timer = Timer(Duration(seconds: _delay), () {
      if (version != _version) return;
      _pending = _apply(client, version, readOnly: verifyOnly).then<void>((_) {});
    });
    _delay = (_delay * 2).clamp(1, 30);
    _state.value = status;
    return accepted && status == NetworkPolicyState.unknown ? 0 : 1;
  }
}
