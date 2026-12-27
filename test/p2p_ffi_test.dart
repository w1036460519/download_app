import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:download_app/engine/download_engine_binding.dart';
import 'package:download_app/task_status.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

typedef Binding = DownloadEngineBinding;
const _timeout = Duration(seconds: 8);
Uint8List _int(int n, [Endian order = Endian.big]) => (ByteData(4)..setUint32(0, n, order)).buffer.asUint8List();
Uint8List _little(int n) => _int(n, Endian.little);

List<int> _hash(String hex) => [for (var i = 0; i < hex.length; i += 2) int.parse(hex.substring(i, i + 2), radix: 16)];

List<int> _ranges(List<int> hash, int start, int end) => [
  ...hash,
  for (final n in [start, 0, 0, end, 0, 0]) ..._little(n),
];

/// 对端与 Tracker 使用真实的回环套接字。收包按长度读取，不假定 TCP 保留写入边界。
class _Peer {
  _Peer(this.socket) : _chunks = StreamIterator(socket) {
    socket.setOption(SocketOption.tcpNoDelay, true);
    addTearDown(() async {
      socket.destroy();
      await _chunks.cancel();
    });
  }

  final Socket socket;
  final StreamIterator<Uint8List> _chunks;
  Uint8List _buf = Uint8List(0);
  int _offset = 0;
  Future<Uint8List> read(int length) async {
    if (length < 0 || length > 1024 * 1024) fail('无效的消息长度 $length');
    final out = Uint8List(length);
    var used = 0;
    while (used < length) {
      if (_offset == _buf.length) {
        if (!await _chunks.moveNext().timeout(_timeout)) fail('连接提前关闭，读取 $used/$length');
        _buf = _chunks.current;
        _offset = 0;
      }
      final count = (length - used).clamp(0, _buf.length - _offset);
      out.setRange(used, used + count, _buf, _offset);
      _offset += count;
      used += count;
    }
    return out;
  }

  Future<void> send(List<int> data) async {
    socket.add(data);
    await socket.flush();
  }

  Future<void> bt(List<int> message) => send([..._int(message.length), ...message]);
  Future<Uint8List> readBt() async => read(ByteData.sublistView(await read(4)).getUint32(0));

  Future<void> handshake(List<int> hash, {bool metadata = false}) async {
    final header = ascii.encode('\x13BitTorrent protocol');
    final hello = await read(68);
    expect(hello.take(20), header);
    expect(hello.sublist(28, 48), hash);
    if (metadata) expect(hello[25] & 0x10, 0x10);
    await send([...header, 0, 0, 0, 0, 0, metadata ? 0x10 : 0, 0, 0, ...hash, ...List.filled(20, 2)]);
  }

  Future<void> ed(int op, List<int> data) => send([0xe3, ..._little(data.length + 1), op, ...data]);
  Future<Uint8List> readEd(int op, {int protocol = 0xe3}) async {
    final header = await read(6);
    expect(header[0], protocol);
    expect(header[5], op, reason: 'ED2K opcode');
    return read(ByteData.sublistView(header).getUint32(1, Endian.little) - 1);
  }
}

Future<TaskSnapshot> _until(bool Function(TaskSnapshot) check) async {
  final watch = Stopwatch()..start();
  while (true) {
    final task = (await Binding.listTasks()).single;
    if (check(task)) return task;
    if (watch.elapsed > _timeout || task.status == TaskStatus.error) {
      fail('未到达预期状态 ${task.status}，分享 ${task.share}，已下载 ${task.totalDone}，已上传 ${task.uploadedBytes}');
    }
    await Future<void>.delayed(const Duration(milliseconds: 35));
  }
}

void main() {
  group('Flutter 与原生库的 P2P 传输', () {
    late Directory dir;
    late ServerSocket site;
    late StreamIterator<Socket> pending;
    late DiscoveryNodes nodes;

    Future<_Peer> accept() async {
      expect(await pending.moveNext().timeout(_timeout), isTrue);
      return _Peer(pending.current);
    }

    Future<int> freePort() async {
      final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = socket.port;
      await socket.close();
      return port;
    }

    Future<void> start({
      int ratio = 0,
      int btPort = DiscoveryNodes.btPort,
      int ed2kPort = DiscoveryNodes.ed2kPort,
    }) async {
      expect(
        await Binding.setConfig(
          clientId: 'local-transfer',
          documentPath: dir.path,
          loopbackOnly: true,
          nodes: nodes,
          btPort: btPort,
          ed2kPort: ed2kPort,
          seedRatioLimit: ratio,
        ),
        0,
      );
    }

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('p2p-ffi-');
      site = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      pending = StreamIterator(site);
      nodes = DiscoveryNodes.parse({});
    });

    tearDown(() async {
      Binding.destroy();
      await site.close();
      await pending.cancel();
      await dir.delete(recursive: true);
    });

    test('同时开启入站时，端口占用只影响对应协议，停止后释放另一端口', () async {
      final port = await freePort();
      nodes = nodes.withInbound(bt: true, ed2k: true);
      await start(btPort: site.port, ed2kPort: port);
      expect(Binding.inbound.value?.bt, InboundState.unavailable);
      expect(Binding.inbound.value?.ed2k, InboundState.listening);
      Binding.destroy();
      await start(btPort: port, ed2kPort: site.port);
      expect(Binding.inbound.value?.bt, InboundState.listening);
      expect(Binding.inbound.value?.ed2k, InboundState.unavailable);
    });

    test('主动禁网优先于网络切换并释放 TCP 与 UDP 端口', () async {
      final port = await freePort();
      nodes = nodes.withInbound(bt: true, ed2k: false);
      addTearDown(() async {
        await Binding.setNetworkPolicy(networkType: 1, allowMobileData: false, networkDisabled: false);
      });
      await Binding.setNetworkPolicy(networkType: 1, allowMobileData: false, networkDisabled: true);
      expect(Binding.networkState.value, NetworkPolicyState.pending);
      await start(btPort: port);
      expect(Binding.networkState.value, NetworkPolicyState.confirmed);
      for (final type in [2, 1]) {
        expect(await Binding.setNetworkPolicy(networkType: type, allowMobileData: true), 0);
        expect(Binding.inbound.value?.bt, InboundState.waiting);
        expect(Binding.inbound.value?.utp, InboundState.waiting);
        await (await ServerSocket.bind(InternetAddress.loopbackIPv4, port)).close();
        (await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, port, reuseAddress: false)).close();
      }
      expect(await Binding.setNetworkPolicy(networkType: 1, allowMobileData: false, networkDisabled: false), 0);
      expect(Binding.networkState.value, NetworkPolicyState.confirmed);
      expect(Binding.inbound.value?.bt, InboundState.listening);
      expect(Binding.inbound.value?.utp, InboundState.listening);
    });

    test('UDP 占用不影响 BT TCP，网络恢复后重新绑定同一端口', () async {
      final busy = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0, reuseAddress: false);
      addTearDown(busy.close);
      final port = busy.port;
      nodes = nodes.withInbound(bt: true, ed2k: false);
      await start(btPort: port);
      expect(Binding.inbound.value, (
        bt: InboundState.listening,
        utp: InboundState.unavailable,
        ed2k: InboundState.disabled,
      ));
      expect(await Binding.setNetworkPolicy(networkType: 0, allowMobileData: false), 0);
      expect(Binding.inbound.value?.utp, InboundState.waiting);
      busy.close();
      expect(await Binding.setNetworkPolicy(networkType: 1, allowMobileData: false), 0);
      expect(Binding.inbound.value?.utp, InboundState.listening);
      Binding.destroy();
      expect(Binding.inbound.value, isNull);
      final released = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, port, reuseAddress: false);
      released.close();
    });

    List<int> hello() => [
      ...List.filled(16, 2),
      0,
      0,
      0,
      0,
      0x36,
      0x12,
      ..._little(3),
      for (final (tag, n) in [(0xfa, 0), (0xfb, 1 << 10), (0xfe, 16)]) ...[3, 1, 0, tag, ..._little(n)],
      ...List.filled(6, 0),
    ];

    Future<void> identify(_Peer peer, List<int> hash) async {
      expect((await peer.readEd(1)).first, 16);
      await peer.ed(0x4c, hello());
      expect(await peer.readEd(0x58), hash);
      await peer.ed(0x59, [...hash, 1, 0, 120]);
    }

    test('ED2K 两个文件共用一次登录，暂停首个任务后仍能查源', () async {
      nodes = DiscoveryNodes.parse({DiscoveryKind.servers: '127.0.0.1:${site.port}'}, loopbackOnly: true);
      await start();
      const a = 'BDE52CB31DE33E46245E05FBDBD6FB24';
      const b = 'D79E1C308AA5BBCDEEA8ED63DF412DA9';
      final added = await Binding.addTask(url: 'ed2k://|file|first.bin|1|$a|/', savePath: dir.path);
      expect(added.code, 0, reason: added.message);
      final server = await accept();
      await server.readEd(0x01);
      await server.ed(0x40, [127, 0, 0, 1]);
      expect(await server.readEd(0x19), [..._hash(a), ..._little(1)]);
      await server.ed(0x42, [..._hash(a), 0]);
      final first = (await Binding.listTasks()).single;
      expect((await Binding.pauseTask(first.key)).code, DwReason.none);
      final next = await Binding.addTask(url: 'ed2k://|file|second.bin|26|$b|/', savePath: dir.path);
      expect(next.code, 0, reason: next.message);
      expect(await server.readEd(0x19), [..._hash(b), ..._little(26)]);
      await server.ed(0x42, [..._hash(b), 0]);
      expect(await Binding.listTasks(), hasLength(2));
    });

    test('ED2K 直连，暂停释放连接，重启后恢复下载并响应入站分享', () async {
      nodes = DiscoveryNodes.parse({DiscoveryKind.peers: '127.0.0.1:${site.port}'}, loopbackOnly: true);
      await start();
      // 运行期不能替换来源，拒绝后原连接配置仍可用。
      expect(await Binding.setConfig(clientId: 'local-transfer', documentPath: dir.path, loopbackOnly: true), 3);
      const digest = 'D79E1C308AA5BBCDEEA8ED63DF412DA9';
      final hash = _hash(digest);
      final data = ascii.encode('abcdefghijklmnopqrstuvwxyz');
      final r = await Binding.addTask(url: 'ed2k://|file|sample.bin|26|$digest|/', savePath: dir.path);
      expect(r.code, 0, reason: r.message);
      final first = await accept();
      expect((await first.readEd(1)).first, 16);
      final key = (await Binding.listTasks()).single.key;
      expect((await Binding.pauseTask(key)).code, DwReason.none);
      expect(await first._chunks.moveNext().timeout(_timeout), isFalse);
      Binding.destroy();
      final listen = await freePort();
      nodes = nodes.withInbound(bt: false, ed2k: true);
      await start(ed2kPort: listen);
      expect(Binding.inbound.value?.ed2k, InboundState.listening);
      expect(Binding.inbound.value?.bt, InboundState.disabled);
      final paused = (await Binding.listTasks()).single;
      expect(paused.status, TaskStatus.paused);
      expect(paused.key, key);
      expect((await Binding.resumeTask(key)).code, DwReason.none);
      final peer = await accept();
      await identify(peer, hash);
      expect(await peer.readEd(0x54), hash);
      await peer.ed(0x55, []);
      expect(await peer.readEd(0x47), _ranges(hash, 0, 26));
      await peer.ed(0x46, [...hash, ..._little(0), ..._little(data.length), ...data]);
      final completed = await _until((t) => t.status == TaskStatus.completed);
      expect(completed.totalDone, data.length);
      expect(await File(p.join(dir.path, completed.name)).readAsBytes(), data);
      final requester = _Peer(await Socket.connect(InternetAddress.loopbackIPv4, listen, timeout: _timeout));
      await requester.ed(1, [16, ...hello()]);
      await requester.readEd(0x4c);
      await requester.ed(0x54, hash);
      await requester.readEd(0x60, protocol: 0xc5);
      expect(await requester.readEd(0x55), isEmpty);
      await requester.ed(0x47, _ranges(hash, 0, 26));
      expect(await requester.readEd(0x46), [...hash, ..._little(0), ..._little(26), ...data]);
      await _until((t) => t.uploadedBytes == 26);
      expect((await Binding.deleteTask(key, deleteFiles: true)).code, DwReason.none);
    });

    test('ED2K 下载中只通告已校验分片，在同一连接反向分享并统计流量', () async {
      nodes = DiscoveryNodes.parse({DiscoveryKind.peers: '127.0.0.1:${site.port}'}, loopbackOnly: true);
      await start();
      // 由独立工具生成的 ED2K 向量，第一片是 9,728,000 个 E，尾片是 abc。
      const part = 9728000;
      const digest = '5E1B42464C18D40F81C6783E12740FF0';
      final root = _hash(digest);
      final first = _hash('ae99004d86d3ed7f3da0b57203dfab58');
      final last = _hash('a448017aaf21d8525fc10ae87aa6729d');
      final r = await Binding.addTask(url: 'ed2k://|file|parts.bin|9728003|$digest|/', savePath: dir.path);
      expect(r.code, 0, reason: r.message);
      final peer = await accept();
      await identify(peer, root);
      expect(await peer.readEd(0x4f), root);
      await peer.ed(0x50, [...root, 0, 0]);
      expect(await peer.readEd(0x51), root);
      await peer.ed(0x52, [...root, 2, 0, ...first, ...last]);
      expect(await peer.readEd(0x54), root);
      await peer.ed(0x55, []);
      for (var start = 0; start < part;) {
        final request = await peer.readEd(0x47);
        final end = ByteData.sublistView(request).getUint32(28, Endian.little);
        expect(end, inInclusiveRange(start + 1, part));
        expect(request, _ranges(root, start, end));
        final size = end - start;
        final packet = Uint8List(30 + size)
          ..setAll(0, [0xe3, ..._little(25 + size), 0x46, ...root, ..._little(start), ..._little(end)])
          ..fillRange(30, 30 + size, 69);
        await peer.send(packet);
        start = end;
      }
      expect(await peer.readEd(0x47), _ranges(root, part, part + 3));
      await peer.ed(0x4f, root);
      expect(await peer.readEd(0x50), [...root, 2, 0, 1]);
      await peer.ed(0x54, root);
      await peer.readEd(0x60, protocol: 0xc5);
      expect(await peer.readEd(0x55), isEmpty);
      const size = 4096;
      await peer.ed(0x47, _ranges(root, 0, size));
      final sent = await peer.readEd(0x46);
      expect(sent, [...root, ..._little(0), ..._little(size), ...List.filled(size, 69)]);
      await peer.ed(0x46, [...root, ..._little(part), ..._little(part + 3), ...ascii.encode('abc')]);
      final done = await _until((t) => t.status == TaskStatus.completed && t.uploadedBytes == size);
      expect(done.totalDone, part + 3);
      expect((await Binding.deleteTask(done.key, deleteFiles: true)).code, DwReason.none);
    });

    test('选择 B 时整片保存在 parts，输出只含 B，重启恢复选择和进度', () async {
      final tracker = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => tracker.close(force: true));
      tracker.listen((req) async {
        final reply = [...ascii.encode('d8:intervali60e5:peers6:'), 127, 0, 0, 1, site.port >> 8, site.port & 255, 101];
        req.response.contentLength = reply.length;
        req.response.add(reply);
        await req.response.close();
      });
      final announce = 'http://127.0.0.1:${tracker.port}/announce';
      final info = [
        ...ascii.encode(
          'd5:filesld6:lengthi2e4:pathl1:aeed6:lengthi2e4:pathl1:beee4:name1:x12:piece lengthi4e6:pieces20:',
        ),
        ...sha1.convert(ascii.encode('XYab')).bytes,
        101,
      ];
      final input = File(p.join(dir.path, 'cross.torrent'));
      await input.writeAsBytes([...ascii.encode('d8:announce${announce.length}:${announce}4:info'), ...info, 101]);
      await start();
      final result = await Binding.addTorrentTask(torrentFile: input.path, savePath: dir.path, fileIndexes: [1]);
      expect(result.code, 0, reason: result.message);
      final remote = await accept();
      await remote.handshake(sha1.convert(info).bytes);
      expect(await remote.readBt(), [5, 0]);
      await remote.bt([5, 0x80]);
      expect(await remote.readBt(), [2]);
      await remote.bt([1]);
      for (final (offset, data) in [(0, 'XY'), (2, 'ab')]) {
        expect(await remote.readBt(), [6, ..._int(0), ..._int(offset), ..._int(2)]);
        await remote.bt([7, ..._int(0), ..._int(offset), ...ascii.encode(data)]);
      }
      final done = await _until((t) => t.status == TaskStatus.completed);
      expect((done.totalDone, done.totalSize), (2, 2));
      final folder = Directory(p.join(dir.path, 'x'));
      final parts = Directory(p.join(dir.path, 'application', '.parts', sha1.convert(info).toString()));
      expect(await File(p.join(parts.path, '0')).readAsBytes(), ascii.encode('XYab'));
      expect(await folder.list().map((entry) => p.basename(entry.path)).toList(), ['b']);
      expect(await File(p.join(folder.path, 'a')).exists(), false);
      expect(await File(p.join(folder.path, 'b')).readAsString(), 'ab');
      expect((await Binding.getFiles(folder.path)).data!.single.name, 'b');
      expect(await Binding.setNetworkPolicy(networkType: 0, allowMobileData: false), 0);
      Binding.destroy();
      await start();
      final detail = (await Binding.getTask(done.key)).data!;
      expect(detail.files.single.fileIndex, 1);
      expect(detail.files.single.totalDone, 2);
      expect(detail.snapshot.totalDone, 2);
      expect(detail.snapshot.totalDownload, 4);
      expect((await Binding.deleteTask(done.key, deleteFiles: false)).code, DwReason.none);
      expect(await parts.exists(), false);
      expect(await File(p.join(folder.path, 'b')).readAsString(), 'ab');
    });

    for (final inbound in [false, true]) {
      test('BT 磁链取得元数据后绑定并下载，重启后通过${inbound ? "入站" : "出站"}连接做种，到 3 倍自动停止', () async {
        final tracker = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => tracker.close(force: true));
        final events = <String>[];
        tracker.listen((req) async {
          // info_hash 和 peer_id 是二进制，不能把整个查询串解成 UTF-8。
          final event = RegExp(r'(?:^|&)event=([^&]+)').firstMatch(req.uri.query)?.group(1);
          if (event != null) events.add(event);
          final peers = event == 'started' && !nodes.btInbound
              ? [127, 0, 0, 1, site.port >> 8, site.port & 255]
              : <int>[];
          final payload = [...ascii.encode('d8:intervali10e5:peers${peers.length}:'), ...peers, 101];
          req.response.contentLength = payload.length;
          req.response.add(payload);
          await req.response.close();
        });
        await start();
        final data = ascii.encode('data');
        final info = [
          ...ascii.encode('d6:lengthi4e4:name1:x12:piece lengthi16384e6:pieces20:'),
          ...sha1.convert(data).bytes,
          101,
        ];
        final hash = sha1.convert(info);
        final announce = Uri.encodeQueryComponent('http://127.0.0.1:${tracker.port}/announce');
        // 公开磁链可能带有粘贴转义、缺端口的 UDP 提示和很长的 Tracker 列表。
        // 仅回环 Tracker 能通过本测试的地址策略。
        final link = inbound
            ? 'magnet:?xt=urn:btih:$hash&tr=$announce'
            : [
                'magnet:?xt=urn:btih:$hash&dn=33',
                r'tr=udp\://missing.invalid/announce',
                for (var i = 1; i < 512; i++) 'tr=udp\\://t$i.invalid:6969/announce',
                'tr=http\\://127.0.0.1:${tracker.port}/announce',
              ].join('&');
        final r = await Binding.addTask(url: link, savePath: dir.path);
        expect(r.code, 0, reason: r.message);
        final pendingTask = (await Binding.listTasks()).single;
        if (!inbound) expect(pendingTask.name, '33');
        final normalized = inbound ? Uri.decodeComponent(link) : link.replaceAll(r'\:', ':');
        expect(pendingTask.magnetLink, normalized);
        final meta = await accept();
        await meta.handshake(hash.bytes, metadata: true);
        expect(await meta.readBt(), ascii.encode('\x14\x00d1:md11:ut_metadatai1eee'));
        await meta.bt(ascii.encode('\x14\x00d1:md11:ut_metadatai7ee13:metadata_sizei${info.length}ee'));
        expect(await meta.readBt(), ascii.encode('\x14\x07d8:msg_typei0e5:piecei0ee'));
        await meta.bt([...ascii.encode('\x14\x01d8:msg_typei1e5:piecei0e10:total_sizei${info.length}ee'), ...info]);
        final bound = await _until((t) => t.name == 'x');
        final remote = await accept();
        await remote.handshake(hash.bytes);
        expect(await remote.readBt(), [5, 0]);
        await remote.bt([5, 0x80]);
        expect(await remote.readBt(), [2]);
        await remote.bt([1]);
        final request = [6, ..._int(0), ..._int(0), ..._int(data.length)];
        final piece = [7, ..._int(0), ..._int(0), ...data];
        expect(await remote.readBt(), request);
        await remote.bt(piece);
        expect(await remote.readBt(), [4, ..._int(0)]);
        expect(await remote.readBt(), [3]);
        final done = await _until((t) => t.status == TaskStatus.completed && events.contains('completed'));
        expect(done.key, bound.key);
        expect(done.magnetLink, normalized);
        final path = (await Binding.getTask(done.key)).data!.files.single.fullPath;
        expect(p.basename(path), done.name);
        expect(await File(path).readAsBytes(), data);
        expect(await dir.list(recursive: true).any((item) => item.path.endsWith('.torrent')), isFalse);
        // 先离线，让同一 isolate 的 Tracker 有机会响应 stopped 通告。
        expect(await Binding.setNetworkPolicy(networkType: 0, allowMobileData: false), 0);
        Binding.destroy();
        final listen = await freePort();
        nodes = nodes.withInbound(bt: inbound, ed2k: false);
        await start(ratio: 3, btPort: listen);
        expect((await Binding.listTasks()).single.key, done.key);
        expect(await File(p.join(dir.path, 'x（1）')).exists(), isFalse);
        expect(Binding.inbound.value?.bt, inbound ? InboundState.listening : InboundState.disabled);
        final _Peer seed;
        if (inbound) {
          await _until((t) => events.where((e) => e == 'started').length >= 2);
          seed = _Peer(await Socket.connect(InternetAddress.loopbackIPv4, listen, timeout: _timeout));
          final greeting = [...ascii.encode('\x13BitTorrent protocol'), ...List.filled(8, 0), ...hash.bytes];
          await seed.send([...greeting, ...List.filled(20, 3)]);
          expect((await seed.read(68)).take(48), greeting);
        } else {
          seed = await accept();
          await seed.handshake(hash.bytes);
        }
        expect(await seed.readBt(), [5, 0x80]);
        await seed.bt([2]);
        expect(await seed.readBt(), [1]);
        for (var i = 0; i < 3; i++) {
          await seed.bt(request);
          expect(await seed.readBt(), piece);
        }
        final reached = await _until((t) => t.share == 'TargetReached' && events.contains('stopped'));
        expect(reached.key, done.key);
        expect(reached.uploadedBytes, data.length * 3);
        expect(events.where((e) => e == 'completed'), hasLength(1));
        expect((await Binding.deleteTask(done.key, deleteFiles: true)).code, DwReason.none);
        expect(await File(path).exists(), isFalse);
      });
    }
  }, skip: Platform.environment['DW_LIB_PATH'] == null);
}
