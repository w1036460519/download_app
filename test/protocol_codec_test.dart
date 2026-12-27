import 'package:download_app/engine/generated/engine.pb.dart' as pb;
import 'package:download_app/engine/protocol_codec.dart';
import 'package:download_app/engine/kernel_files.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('large task identifiers survive decode, inspect and command encoding', () {
    final namespace = Int64.parseInt('8442882540406210477');
    final reply = pb.Reply(
      data: pb.Field(
        items: pb.Items(
          values: [
            pb.Field(integer: namespace),
            pb.Field(integer: Int64.ONE),
          ],
        ),
      ),
    );
    final row = decodeReply([...reply.writeToBuffer(), 0x78, 1]);
    final id = kernelId(row['data']);
    expect(id.$1.toString(), namespace.toString());
    final request = pb.Request(params: encodeRecord(taskRef(id)));
    expect(
      pb.Request.fromBuffer(request.writeToBuffer()).params.fields['task_id']!.items.values.first.integer,
      namespace,
    );
  });
}
