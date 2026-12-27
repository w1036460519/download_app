import 'dart:convert';

import 'package:download_app/engine/engine_http.dart';
import 'package:download_app/engine/generated/engine.pb.dart' as pb;
import 'package:download_app/engine/protocol_codec.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

EngineHttp fixtureEngine(Uri uri, http.Client client, {void Function(String)? onWarning}) =>
    EngineHttp(uri, client, clientId: 'test', onWarning: onWarning);

JsonObject readParams(List<int> bytes) {
  final req = pb.Request.fromBuffer(bytes);
  return decodeReply(pb.Reply(data: pb.Field(record: req.params)).writeToBuffer())['data'] as JsonObject;
}

JsonObject requestParams(http.Request request) => readParams(request.bodyBytes);

List<int> replyBytes(JsonObject row) {
  final fields = Map<String, dynamic>.of(row);
  final code = fields.remove('code') as int;
  final msg = fields.remove('msg') as String;
  final data = fields.containsKey('data') ? encodeRecord({'value': fields.remove('data')}).fields['value'] : null;
  return pb.Reply(code: code, message: msg, data: data, diagnostics: encodeRecord(fields)).writeToBuffer();
}

http.Client protobufClient(Future<http.Response> Function(http.Request) handle) => MockClient((req) async {
  if (req.method == 'POST' && req.headers['Content-Type'] != 'application/x-protobuf') {
    throw StateError('expected protobuf');
  }
  final reply = await handle(req);
  if (reply.statusCode != 200) return reply;
  return http.Response.bytes(replyBytes(jsonDecode(utf8.decode(reply.bodyBytes)) as JsonObject), 200);
});
