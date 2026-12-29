import 'package:download_app/engine/transfer_diagnostics.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('BT 下载阶段按连接关联，只保留允许的字段', () {
    final lines = <String>[];
    logTransferEvents(
      {
        'bt_events': [
          {
            'op': 'peer_step',
            'task': 7,
            'detail': 'conn=19 state=Written piece=3 offset=0 bytes=16384 response_ms=80 peer=secret',
          },
          {'op': 'peer_step', 'task': 7, 'detail': 'conn=19 state=Wire reason=Decode kind=5', 'warn': true},
          {
            'op': 'peer_step',
            'task': 7,
            'detail': 'conn=19 state=PexSent added=3 dropped=1 address=127.0.0.1',
          },
          {'op': 'peer_step', 'task': 7, 'detail': 'conn=19 state=ChokeEvicted idle_ms=45000'},
          {'op': 'peer_step', 'task': 7, 'detail': 'conn=19 state=ExtensionSkipped extension=1 bytes=8'},
          {
            'op': 'peer_closed',
            'task': 7,
            'detail':
                'conn=19 reason=Idle interested=true choked=true inflight=0 depth=2 download=true address=127.0.0.1',
          },
        ],
      },
      lines.add,
      lines.add,
    );
    expect(lines, hasLength(6));
    expect(lines.first, endsWith('task=7 conn=19 state=Written piece=3 offset=0 bytes=16384 response_ms=80'));
    expect(lines[1], endsWith('state=Wire reason=Decode kind=5'));
    expect(
      lines[2],
      endsWith('conn=19 state=PexSent added=3 dropped=1'),
    );
    expect(lines[3], endsWith('state=ChokeEvicted idle_ms=45000'));
    expect(lines[4], endsWith('state=ExtensionSkipped extension=1 bytes=8'));
    expect(
      lines.last,
      endsWith('task=7 conn=19 reason=Idle interested=true choked=true inflight=0 depth=2 download=true'),
    );
  });
}
