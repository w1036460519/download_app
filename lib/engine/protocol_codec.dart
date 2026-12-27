import 'package:fixnum/fixnum.dart';

import 'generated/engine.pb.dart' as pb;

pb.Record encodeRecord(Map values) =>
    pb.Record(fields: values.entries.map((e) => MapEntry(e.key as String, _field(e.value))));
pb.Field _field(Object? v) => switch (v) {
  null => pb.Field(nullValue: true),
  bool b => pb.Field(flag: b),
  int i => pb.Field(integer: Int64(i)),
  BigInt i when i.bitLength <= 63 => pb.Field(integer: Int64.parseInt(i.toString())),
  double d when d.isFinite => pb.Field(real: d),
  String s => pb.Field(text: s),
  List l => pb.Field(items: pb.Items(values: l.map(_field))),
  Map m => pb.Field(record: encodeRecord(m)),
  _ => throw const FormatException('无效的请求参数'),
};
Map<String, dynamic> _record(pb.Record r) => r.fields.map((k, v) => MapEntry(k, _value(v)));
Object? _value(pb.Field f) => switch (f.whichValue()) {
  pb.Field_Value.nullValue when f.nullValue => null,
  pb.Field_Value.flag => f.flag,
  pb.Field_Value.integer => _number(f.integer),
  pb.Field_Value.unsigned => BigInt.parse(f.unsigned.toStringUnsigned()),
  pb.Field_Value.real when f.real.isFinite => f.real,
  pb.Field_Value.text => f.text,
  pb.Field_Value.items => f.items.values.map(_value).toList(),
  pb.Field_Value.record => _record(f.record),
  _ => throw const FormatException('无效的响应字段'),
};
Object _number(Int64 i) {
  final n = i.toInt();
  return Int64(n) == i ? n : BigInt.parse(i.toString());
}

Map<String, dynamic> decodeReply(List<int> bytes) {
  final pb.Reply reply;
  try {
    reply = pb.Reply.fromBuffer(bytes);
  } on Exception {
    throw const FormatException('无效的响应');
  }
  return {
    ..._record(reply.diagnostics),
    'code': reply.code,
    'msg': reply.message,
    if (reply.hasData()) 'data': _value(reply.data),
  };
}
