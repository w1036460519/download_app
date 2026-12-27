// This is a generated file - do not edit.
//
// Generated from engine.proto.

// @dart = 3.3

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: curly_braces_in_flow_control_structures
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_relative_imports

import 'dart:core' as $core;

import 'package:fixnum/fixnum.dart' as $fixnum;
import 'package:protobuf/protobuf.dart' as $pb;

import 'engine.pbenum.dart';

export 'package:protobuf/protobuf.dart' show GeneratedMessageGenericExtensions;

export 'engine.pbenum.dart';

/// Preserve the kernel's nested records, including null vs absent and exact
/// 64-bit counters. google.protobuf.Struct would convert integers to doubles.
class Record extends $pb.GeneratedMessage {
  factory Record({
    $core.Iterable<$core.MapEntry<$core.String, Field>>? fields,
  }) {
    final result = Record._();
    if (fields != null) result.fields.addEntries(fields);
    return result;
  }

  Record._();

  factory Record.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      Record()..mergeFromBuffer(data, registry);
  factory Record.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      Record()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'Record',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'download'),
      createEmptyInstance: Record.$_createMessage)
    ..m<$core.String, Field>(1, _omitFieldNames ? '' : 'fields',
        entryClassName: 'Record.FieldsEntry',
        keyFieldType: $pb.PbFieldType.OS,
        valueFieldType: $pb.PbFieldType.OM,
        valueCreator: Field.$_createMessage,
        valueDefaultOrMaker: Field.getDefault,
        packageName: const $pb.PackageName('download'))
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Record clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Record copyWith(void Function(Record) updates) =>
      super.copyWith((message) => updates(message as Record)) as Record;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use Record() / Record.new instead')
  static Record create() => Record._();
  static $pb.GeneratedMessage $_createMessage() => Record._();
  @$core.override
  Record createEmptyInstance() => Record._();
  @$core.pragma('dart2js:noInline')
  static Record getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<Record>(Record.$_createMessage);
  static Record? _defaultInstance;

  @$pb.TagNumber(1)
  $pb.PbMap<$core.String, Field> get fields => $_getMap(0);
}

class Items extends $pb.GeneratedMessage {
  factory Items({
    $core.Iterable<Field>? values,
  }) {
    final result = Items._();
    if (values != null) result.values.addAll(values);
    return result;
  }

  Items._();

  factory Items.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      Items()..mergeFromBuffer(data, registry);
  factory Items.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      Items()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'Items',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'download'),
      createEmptyInstance: Items.$_createMessage)
    ..pPM<Field>(1, _omitFieldNames ? '' : 'values',
        subBuilder: Field.$_createMessage)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Items clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Items copyWith(void Function(Items) updates) =>
      super.copyWith((message) => updates(message as Items)) as Items;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use Items() / Items.new instead')
  static Items create() => Items._();
  static $pb.GeneratedMessage $_createMessage() => Items._();
  @$core.override
  Items createEmptyInstance() => Items._();
  @$core.pragma('dart2js:noInline')
  static Items getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<Items>(Items.$_createMessage);
  static Items? _defaultInstance;

  @$pb.TagNumber(1)
  $pb.PbList<Field> get values => $_getList(0);
}

enum Field_Value {
  nullValue,
  flag,
  integer,
  unsigned,
  real,
  text,
  items,
  record,
  notSet
}

class Field extends $pb.GeneratedMessage {
  factory Field({
    $core.bool? nullValue,
    $core.bool? flag,
    $fixnum.Int64? integer,
    $fixnum.Int64? unsigned,
    $core.double? real,
    $core.String? text,
    Items? items,
    Record? record,
  }) {
    final result = Field._();
    if (nullValue != null) result.nullValue = nullValue;
    if (flag != null) result.flag = flag;
    if (integer != null) result.integer = integer;
    if (unsigned != null) result.unsigned = unsigned;
    if (real != null) result.real = real;
    if (text != null) result.text = text;
    if (items != null) result.items = items;
    if (record != null) result.record = record;
    return result;
  }

  Field._();

  factory Field.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      Field()..mergeFromBuffer(data, registry);
  factory Field.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      Field()..mergeFromJson(json, registry);

  static const $core.Map<$core.int, Field_Value> _Field_ValueByTag = {
    1: Field_Value.nullValue,
    2: Field_Value.flag,
    3: Field_Value.integer,
    4: Field_Value.unsigned,
    5: Field_Value.real,
    6: Field_Value.text,
    7: Field_Value.items,
    8: Field_Value.record,
    0: Field_Value.notSet
  };
  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'Field',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'download'),
      createEmptyInstance: Field.$_createMessage)
    ..oo(0, [1, 2, 3, 4, 5, 6, 7, 8])
    ..aOB(1, _omitFieldNames ? '' : 'nullValue')
    ..aOB(2, _omitFieldNames ? '' : 'flag')
    ..a<$fixnum.Int64>(
        3, _omitFieldNames ? '' : 'integer', $pb.PbFieldType.OSF6,
        defaultOrMaker: $fixnum.Int64.ZERO)
    ..a<$fixnum.Int64>(
        4, _omitFieldNames ? '' : 'unsigned', $pb.PbFieldType.OU6,
        defaultOrMaker: $fixnum.Int64.ZERO)
    ..aD(5, _omitFieldNames ? '' : 'real')
    ..aOS(6, _omitFieldNames ? '' : 'text')
    ..aOM<Items>(7, _omitFieldNames ? '' : 'items',
        subBuilder: Items.$_createMessage)
    ..aOM<Record>(8, _omitFieldNames ? '' : 'record',
        subBuilder: Record.$_createMessage)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Field clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Field copyWith(void Function(Field) updates) =>
      super.copyWith((message) => updates(message as Field)) as Field;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use Field() / Field.new instead')
  static Field create() => Field._();
  static $pb.GeneratedMessage $_createMessage() => Field._();
  @$core.override
  Field createEmptyInstance() => Field._();
  @$core.pragma('dart2js:noInline')
  static Field getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<Field>(Field.$_createMessage);
  static Field? _defaultInstance;

  @$pb.TagNumber(1)
  @$pb.TagNumber(2)
  @$pb.TagNumber(3)
  @$pb.TagNumber(4)
  @$pb.TagNumber(5)
  @$pb.TagNumber(6)
  @$pb.TagNumber(7)
  @$pb.TagNumber(8)
  Field_Value whichValue() => _Field_ValueByTag[$_whichOneof(0)]!;
  @$pb.TagNumber(1)
  @$pb.TagNumber(2)
  @$pb.TagNumber(3)
  @$pb.TagNumber(4)
  @$pb.TagNumber(5)
  @$pb.TagNumber(6)
  @$pb.TagNumber(7)
  @$pb.TagNumber(8)
  void clearValue() => $_clearField($_whichOneof(0));

  @$pb.TagNumber(1)
  $core.bool get nullValue => $_getBF(0);
  @$pb.TagNumber(1)
  set nullValue($core.bool value) => $_setBool(0, value);
  @$pb.TagNumber(1)
  $core.bool hasNullValue() => $_has(0);
  @$pb.TagNumber(1)
  void clearNullValue() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.bool get flag => $_getBF(1);
  @$pb.TagNumber(2)
  set flag($core.bool value) => $_setBool(1, value);
  @$pb.TagNumber(2)
  $core.bool hasFlag() => $_has(1);
  @$pb.TagNumber(2)
  void clearFlag() => $_clearField(2);

  @$pb.TagNumber(3)
  $fixnum.Int64 get integer => $_getI64(2);
  @$pb.TagNumber(3)
  set integer($fixnum.Int64 value) => $_setInt64(2, value);
  @$pb.TagNumber(3)
  $core.bool hasInteger() => $_has(2);
  @$pb.TagNumber(3)
  void clearInteger() => $_clearField(3);

  @$pb.TagNumber(4)
  $fixnum.Int64 get unsigned => $_getI64(3);
  @$pb.TagNumber(4)
  set unsigned($fixnum.Int64 value) => $_setInt64(3, value);
  @$pb.TagNumber(4)
  $core.bool hasUnsigned() => $_has(3);
  @$pb.TagNumber(4)
  void clearUnsigned() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.double get real => $_getN(4);
  @$pb.TagNumber(5)
  set real($core.double value) => $_setDouble(4, value);
  @$pb.TagNumber(5)
  $core.bool hasReal() => $_has(4);
  @$pb.TagNumber(5)
  void clearReal() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.String get text => $_getSZ(5);
  @$pb.TagNumber(6)
  set text($core.String value) => $_setString(5, value);
  @$pb.TagNumber(6)
  $core.bool hasText() => $_has(5);
  @$pb.TagNumber(6)
  void clearText() => $_clearField(6);

  @$pb.TagNumber(7)
  Items get items => $_getN(6);
  @$pb.TagNumber(7)
  set items(Items value) => $_setField(7, value);
  @$pb.TagNumber(7)
  $core.bool hasItems() => $_has(6);
  @$pb.TagNumber(7)
  void clearItems() => $_clearField(7);
  @$pb.TagNumber(7)
  Items ensureItems() => $_ensure(6);

  @$pb.TagNumber(8)
  Record get record => $_getN(7);
  @$pb.TagNumber(8)
  set record(Record value) => $_setField(8, value);
  @$pb.TagNumber(8)
  $core.bool hasRecord() => $_has(7);
  @$pb.TagNumber(8)
  void clearRecord() => $_clearField(8);
  @$pb.TagNumber(8)
  Record ensureRecord() => $_ensure(7);
}

class Request extends $pb.GeneratedMessage {
  factory Request({
    Record? params,
    $core.List<$core.int>? torrent,
  }) {
    final result = Request._();
    if (params != null) result.params = params;
    if (torrent != null) result.torrent = torrent;
    return result;
  }

  Request._();

  factory Request.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      Request()..mergeFromBuffer(data, registry);
  factory Request.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      Request()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'Request',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'download'),
      createEmptyInstance: Request.$_createMessage)
    ..aOM<Record>(1, _omitFieldNames ? '' : 'params',
        subBuilder: Record.$_createMessage)
    ..a<$core.List<$core.int>>(
        2, _omitFieldNames ? '' : 'torrent', $pb.PbFieldType.OY)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Request clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Request copyWith(void Function(Request) updates) =>
      super.copyWith((message) => updates(message as Request)) as Request;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use Request() / Request.new instead')
  static Request create() => Request._();
  static $pb.GeneratedMessage $_createMessage() => Request._();
  @$core.override
  Request createEmptyInstance() => Request._();
  @$core.pragma('dart2js:noInline')
  static Request getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<Request>(Request.$_createMessage);
  static Request? _defaultInstance;

  @$pb.TagNumber(1)
  Record get params => $_getN(0);
  @$pb.TagNumber(1)
  set params(Record value) => $_setField(1, value);
  @$pb.TagNumber(1)
  $core.bool hasParams() => $_has(0);
  @$pb.TagNumber(1)
  void clearParams() => $_clearField(1);
  @$pb.TagNumber(1)
  Record ensureParams() => $_ensure(0);

  @$pb.TagNumber(2)
  $core.List<$core.int> get torrent => $_getN(1);
  @$pb.TagNumber(2)
  set torrent($core.List<$core.int> value) => $_setBytes(1, value);
  @$pb.TagNumber(2)
  $core.bool hasTorrent() => $_has(1);
  @$pb.TagNumber(2)
  void clearTorrent() => $_clearField(2);
}

class Reply extends $pb.GeneratedMessage {
  factory Reply({
    $core.int? code,
    $core.String? message,
    Field? data,
    Record? diagnostics,
  }) {
    final result = Reply._();
    if (code != null) result.code = code;
    if (message != null) result.message = message;
    if (data != null) result.data = data;
    if (diagnostics != null) result.diagnostics = diagnostics;
    return result;
  }

  Reply._();

  factory Reply.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      Reply()..mergeFromBuffer(data, registry);
  factory Reply.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      Reply()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'Reply',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'download'),
      createEmptyInstance: Reply.$_createMessage)
    ..aI(1, _omitFieldNames ? '' : 'code')
    ..aOS(2, _omitFieldNames ? '' : 'message')
    ..aOM<Field>(3, _omitFieldNames ? '' : 'data',
        subBuilder: Field.$_createMessage)
    ..aOM<Record>(4, _omitFieldNames ? '' : 'diagnostics',
        subBuilder: Record.$_createMessage)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Reply clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Reply copyWith(void Function(Reply) updates) =>
      super.copyWith((message) => updates(message as Reply)) as Reply;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use Reply() / Reply.new instead')
  static Reply create() => Reply._();
  static $pb.GeneratedMessage $_createMessage() => Reply._();
  @$core.override
  Reply createEmptyInstance() => Reply._();
  @$core.pragma('dart2js:noInline')
  static Reply getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<Reply>(Reply.$_createMessage);
  static Reply? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get code => $_getIZ(0);
  @$pb.TagNumber(1)
  set code($core.int value) => $_setSignedInt32(0, value);
  @$pb.TagNumber(1)
  $core.bool hasCode() => $_has(0);
  @$pb.TagNumber(1)
  void clearCode() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get message => $_getSZ(1);
  @$pb.TagNumber(2)
  set message($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasMessage() => $_has(1);
  @$pb.TagNumber(2)
  void clearMessage() => $_clearField(2);

  @$pb.TagNumber(3)
  Field get data => $_getN(2);
  @$pb.TagNumber(3)
  set data(Field value) => $_setField(3, value);
  @$pb.TagNumber(3)
  $core.bool hasData() => $_has(2);
  @$pb.TagNumber(3)
  void clearData() => $_clearField(3);
  @$pb.TagNumber(3)
  Field ensureData() => $_ensure(2);

  @$pb.TagNumber(4)
  Record get diagnostics => $_getN(3);
  @$pb.TagNumber(4)
  set diagnostics(Record value) => $_setField(4, value);
  @$pb.TagNumber(4)
  $core.bool hasDiagnostics() => $_has(3);
  @$pb.TagNumber(4)
  void clearDiagnostics() => $_clearField(4);
  @$pb.TagNumber(4)
  Record ensureDiagnostics() => $_ensure(3);
}

class Event extends $pb.GeneratedMessage {
  factory Event({
    $core.String? clientId,
    Event_Kind? kind,
  }) {
    final result = Event._();
    if (clientId != null) result.clientId = clientId;
    if (kind != null) result.kind = kind;
    return result;
  }

  Event._();

  factory Event.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      Event()..mergeFromBuffer(data, registry);
  factory Event.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      Event()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'Event',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'download'),
      createEmptyInstance: Event.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'clientId')
    ..aE<Event_Kind>(2, _omitFieldNames ? '' : 'kind',
        enumValues: Event_Kind.values)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Event clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Event copyWith(void Function(Event) updates) =>
      super.copyWith((message) => updates(message as Event)) as Event;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use Event() / Event.new instead')
  static Event create() => Event._();
  static $pb.GeneratedMessage $_createMessage() => Event._();
  @$core.override
  Event createEmptyInstance() => Event._();
  @$core.pragma('dart2js:noInline')
  static Event getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<Event>(Event.$_createMessage);
  static Event? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get clientId => $_getSZ(0);
  @$pb.TagNumber(1)
  set clientId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasClientId() => $_has(0);
  @$pb.TagNumber(1)
  void clearClientId() => $_clearField(1);

  @$pb.TagNumber(2)
  Event_Kind get kind => $_getN(1);
  @$pb.TagNumber(2)
  set kind(Event_Kind value) => $_setField(2, value);
  @$pb.TagNumber(2)
  $core.bool hasKind() => $_has(1);
  @$pb.TagNumber(2)
  void clearKind() => $_clearField(2);
}

class Call extends $pb.GeneratedMessage {
  factory Call({
    $core.String? method,
    $core.String? route,
    Request? request,
  }) {
    final result = Call._();
    if (method != null) result.method = method;
    if (route != null) result.route = route;
    if (request != null) result.request = request;
    return result;
  }

  Call._();

  factory Call.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      Call()..mergeFromBuffer(data, registry);
  factory Call.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      Call()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'Call',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'download'),
      createEmptyInstance: Call.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'method')
    ..aOS(2, _omitFieldNames ? '' : 'route')
    ..aOM<Request>(3, _omitFieldNames ? '' : 'request',
        subBuilder: Request.$_createMessage)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Call clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Call copyWith(void Function(Call) updates) =>
      super.copyWith((message) => updates(message as Call)) as Call;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use Call() / Call.new instead')
  static Call create() => Call._();
  static $pb.GeneratedMessage $_createMessage() => Call._();
  @$core.override
  Call createEmptyInstance() => Call._();
  @$core.pragma('dart2js:noInline')
  static Call getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<Call>(Call.$_createMessage);
  static Call? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get method => $_getSZ(0);
  @$pb.TagNumber(1)
  set method($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasMethod() => $_has(0);
  @$pb.TagNumber(1)
  void clearMethod() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get route => $_getSZ(1);
  @$pb.TagNumber(2)
  set route($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasRoute() => $_has(1);
  @$pb.TagNumber(2)
  void clearRoute() => $_clearField(2);

  @$pb.TagNumber(3)
  Request get request => $_getN(2);
  @$pb.TagNumber(3)
  set request(Request value) => $_setField(3, value);
  @$pb.TagNumber(3)
  $core.bool hasRequest() => $_has(2);
  @$pb.TagNumber(3)
  void clearRequest() => $_clearField(3);
  @$pb.TagNumber(3)
  Request ensureRequest() => $_ensure(2);
}

class OpenRead extends $pb.GeneratedMessage {
  factory OpenRead({
    $core.String? fileId,
    $core.String? range,
    $core.bool? head,
  }) {
    final result = OpenRead._();
    if (fileId != null) result.fileId = fileId;
    if (range != null) result.range = range;
    if (head != null) result.head = head;
    return result;
  }

  OpenRead._();

  factory OpenRead.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      OpenRead()..mergeFromBuffer(data, registry);
  factory OpenRead.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      OpenRead()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'OpenRead',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'download'),
      createEmptyInstance: OpenRead.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'fileId')
    ..aOS(2, _omitFieldNames ? '' : 'range')
    ..aOB(3, _omitFieldNames ? '' : 'head')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  OpenRead clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  OpenRead copyWith(void Function(OpenRead) updates) =>
      super.copyWith((message) => updates(message as OpenRead)) as OpenRead;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use OpenRead() / OpenRead.new instead')
  static OpenRead create() => OpenRead._();
  static $pb.GeneratedMessage $_createMessage() => OpenRead._();
  @$core.override
  OpenRead createEmptyInstance() => OpenRead._();
  @$core.pragma('dart2js:noInline')
  static OpenRead getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<OpenRead>(OpenRead.$_createMessage);
  static OpenRead? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get fileId => $_getSZ(0);
  @$pb.TagNumber(1)
  set fileId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasFileId() => $_has(0);
  @$pb.TagNumber(1)
  void clearFileId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get range => $_getSZ(1);
  @$pb.TagNumber(2)
  set range($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasRange() => $_has(1);
  @$pb.TagNumber(2)
  void clearRange() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.bool get head => $_getBF(2);
  @$pb.TagNumber(3)
  set head($core.bool value) => $_setBool(2, value);
  @$pb.TagNumber(3)
  $core.bool hasHead() => $_has(2);
  @$pb.TagNumber(3)
  void clearHead() => $_clearField(3);
}

class ReadHeader extends $pb.GeneratedMessage {
  factory ReadHeader({
    $core.int? status,
    $fixnum.Int64? size,
    $fixnum.Int64? offset,
    $fixnum.Int64? length,
    $core.String? mediaType,
  }) {
    final result = ReadHeader._();
    if (status != null) result.status = status;
    if (size != null) result.size = size;
    if (offset != null) result.offset = offset;
    if (length != null) result.length = length;
    if (mediaType != null) result.mediaType = mediaType;
    return result;
  }

  ReadHeader._();

  factory ReadHeader.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ReadHeader()..mergeFromBuffer(data, registry);
  factory ReadHeader.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ReadHeader()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ReadHeader',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'download'),
      createEmptyInstance: ReadHeader.$_createMessage)
    ..aI(1, _omitFieldNames ? '' : 'status', fieldType: $pb.PbFieldType.OU3)
    ..a<$fixnum.Int64>(2, _omitFieldNames ? '' : 'size', $pb.PbFieldType.OU6,
        defaultOrMaker: $fixnum.Int64.ZERO)
    ..a<$fixnum.Int64>(3, _omitFieldNames ? '' : 'offset', $pb.PbFieldType.OU6,
        defaultOrMaker: $fixnum.Int64.ZERO)
    ..a<$fixnum.Int64>(4, _omitFieldNames ? '' : 'length', $pb.PbFieldType.OU6,
        defaultOrMaker: $fixnum.Int64.ZERO)
    ..aOS(5, _omitFieldNames ? '' : 'mediaType')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ReadHeader clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ReadHeader copyWith(void Function(ReadHeader) updates) =>
      super.copyWith((message) => updates(message as ReadHeader)) as ReadHeader;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use ReadHeader() / ReadHeader.new instead')
  static ReadHeader create() => ReadHeader._();
  static $pb.GeneratedMessage $_createMessage() => ReadHeader._();
  @$core.override
  ReadHeader createEmptyInstance() => ReadHeader._();
  @$core.pragma('dart2js:noInline')
  static ReadHeader getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ReadHeader>(ReadHeader.$_createMessage);
  static ReadHeader? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get status => $_getIZ(0);
  @$pb.TagNumber(1)
  set status($core.int value) => $_setUnsignedInt32(0, value);
  @$pb.TagNumber(1)
  $core.bool hasStatus() => $_has(0);
  @$pb.TagNumber(1)
  void clearStatus() => $_clearField(1);

  @$pb.TagNumber(2)
  $fixnum.Int64 get size => $_getI64(1);
  @$pb.TagNumber(2)
  set size($fixnum.Int64 value) => $_setInt64(1, value);
  @$pb.TagNumber(2)
  $core.bool hasSize() => $_has(1);
  @$pb.TagNumber(2)
  void clearSize() => $_clearField(2);

  @$pb.TagNumber(3)
  $fixnum.Int64 get offset => $_getI64(2);
  @$pb.TagNumber(3)
  set offset($fixnum.Int64 value) => $_setInt64(2, value);
  @$pb.TagNumber(3)
  $core.bool hasOffset() => $_has(2);
  @$pb.TagNumber(3)
  void clearOffset() => $_clearField(3);

  @$pb.TagNumber(4)
  $fixnum.Int64 get length => $_getI64(3);
  @$pb.TagNumber(4)
  set length($fixnum.Int64 value) => $_setInt64(3, value);
  @$pb.TagNumber(4)
  $core.bool hasLength() => $_has(3);
  @$pb.TagNumber(4)
  void clearLength() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.String get mediaType => $_getSZ(4);
  @$pb.TagNumber(5)
  set mediaType($core.String value) => $_setString(4, value);
  @$pb.TagNumber(5)
  $core.bool hasMediaType() => $_has(4);
  @$pb.TagNumber(5)
  void clearMediaType() => $_clearField(5);
}

enum PeerRequest_Operation { call, media, notSet }

class PeerRequest extends $pb.GeneratedMessage {
  factory PeerRequest({
    Call? call,
    OpenRead? media,
  }) {
    final result = PeerRequest._();
    if (call != null) result.call = call;
    if (media != null) result.media = media;
    return result;
  }

  PeerRequest._();

  factory PeerRequest.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      PeerRequest()..mergeFromBuffer(data, registry);
  factory PeerRequest.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      PeerRequest()..mergeFromJson(json, registry);

  static const $core.Map<$core.int, PeerRequest_Operation>
      _PeerRequest_OperationByTag = {
    1: PeerRequest_Operation.call,
    2: PeerRequest_Operation.media,
    0: PeerRequest_Operation.notSet
  };
  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'PeerRequest',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'download'),
      createEmptyInstance: PeerRequest.$_createMessage)
    ..oo(0, [1, 2])
    ..aOM<Call>(1, _omitFieldNames ? '' : 'call',
        subBuilder: Call.$_createMessage)
    ..aOM<OpenRead>(2, _omitFieldNames ? '' : 'media',
        subBuilder: OpenRead.$_createMessage)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  PeerRequest clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  PeerRequest copyWith(void Function(PeerRequest) updates) =>
      super.copyWith((message) => updates(message as PeerRequest))
          as PeerRequest;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use PeerRequest() / PeerRequest.new instead')
  static PeerRequest create() => PeerRequest._();
  static $pb.GeneratedMessage $_createMessage() => PeerRequest._();
  @$core.override
  PeerRequest createEmptyInstance() => PeerRequest._();
  @$core.pragma('dart2js:noInline')
  static PeerRequest getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<PeerRequest>(
          PeerRequest.$_createMessage);
  static PeerRequest? _defaultInstance;

  @$pb.TagNumber(1)
  @$pb.TagNumber(2)
  PeerRequest_Operation whichOperation() =>
      _PeerRequest_OperationByTag[$_whichOneof(0)]!;
  @$pb.TagNumber(1)
  @$pb.TagNumber(2)
  void clearOperation() => $_clearField($_whichOneof(0));

  @$pb.TagNumber(1)
  Call get call => $_getN(0);
  @$pb.TagNumber(1)
  set call(Call value) => $_setField(1, value);
  @$pb.TagNumber(1)
  $core.bool hasCall() => $_has(0);
  @$pb.TagNumber(1)
  void clearCall() => $_clearField(1);
  @$pb.TagNumber(1)
  Call ensureCall() => $_ensure(0);

  @$pb.TagNumber(2)
  OpenRead get media => $_getN(1);
  @$pb.TagNumber(2)
  set media(OpenRead value) => $_setField(2, value);
  @$pb.TagNumber(2)
  $core.bool hasMedia() => $_has(1);
  @$pb.TagNumber(2)
  void clearMedia() => $_clearField(2);
  @$pb.TagNumber(2)
  OpenRead ensureMedia() => $_ensure(1);
}

const $core.bool _omitFieldNames =
    $core.bool.fromEnvironment('protobuf.omit_field_names');
const $core.bool _omitMessageNames =
    $core.bool.fromEnvironment('protobuf.omit_message_names');
