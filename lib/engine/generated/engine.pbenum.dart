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

import 'package:protobuf/protobuf.dart' as $pb;

class Event_Kind extends $pb.ProtobufEnum {
  static const Event_Kind UNKNOWN =
      Event_Kind._(0, _omitEnumNames ? '' : 'UNKNOWN');
  static const Event_Kind READY =
      Event_Kind._(1, _omitEnumNames ? '' : 'READY');
  static const Event_Kind CHANGED =
      Event_Kind._(2, _omitEnumNames ? '' : 'CHANGED');
  static const Event_Kind OFFLINE =
      Event_Kind._(3, _omitEnumNames ? '' : 'OFFLINE');
  static const Event_Kind PERMISSIONS =
      Event_Kind._(4, _omitEnumNames ? '' : 'PERMISSIONS');

  static const $core.List<Event_Kind> values = <Event_Kind>[
    UNKNOWN,
    READY,
    CHANGED,
    OFFLINE,
    PERMISSIONS,
  ];

  static final $core.List<Event_Kind?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 4);
  static Event_Kind? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const Event_Kind._(super.value, super.name);
}

const $core.bool _omitEnumNames =
    $core.bool.fromEnvironment('protobuf.omit_enum_names');
