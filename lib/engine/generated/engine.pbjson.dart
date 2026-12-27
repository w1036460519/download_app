// This is a generated file - do not edit.
//
// Generated from engine.proto.

// @dart = 3.3

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: curly_braces_in_flow_control_structures
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_relative_imports
// ignore_for_file: unused_import

import 'dart:convert' as $convert;
import 'dart:core' as $core;
import 'dart:typed_data' as $typed_data;

@$core.Deprecated('Use recordDescriptor instead')
const Record$json = {
  '1': 'Record',
  '2': [
    {
      '1': 'fields',
      '3': 1,
      '4': 3,
      '5': 11,
      '6': '.download.Record.FieldsEntry',
      '10': 'fields'
    },
  ],
  '3': [Record_FieldsEntry$json],
};

@$core.Deprecated('Use recordDescriptor instead')
const Record_FieldsEntry$json = {
  '1': 'FieldsEntry',
  '2': [
    {'1': 'key', '3': 1, '4': 1, '5': 9, '10': 'key'},
    {
      '1': 'value',
      '3': 2,
      '4': 1,
      '5': 11,
      '6': '.download.Field',
      '10': 'value'
    },
  ],
  '7': {'7': true},
};

/// Descriptor for `Record`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List recordDescriptor = $convert.base64Decode(
    'CgZSZWNvcmQSNAoGZmllbGRzGAEgAygLMhwuZG93bmxvYWQuUmVjb3JkLkZpZWxkc0VudHJ5Ug'
    'ZmaWVsZHMaSgoLRmllbGRzRW50cnkSEAoDa2V5GAEgASgJUgNrZXkSJQoFdmFsdWUYAiABKAsy'
    'Dy5kb3dubG9hZC5GaWVsZFIFdmFsdWU6AjgB');

@$core.Deprecated('Use itemsDescriptor instead')
const Items$json = {
  '1': 'Items',
  '2': [
    {
      '1': 'values',
      '3': 1,
      '4': 3,
      '5': 11,
      '6': '.download.Field',
      '10': 'values'
    },
  ],
};

/// Descriptor for `Items`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List itemsDescriptor = $convert.base64Decode(
    'CgVJdGVtcxInCgZ2YWx1ZXMYASADKAsyDy5kb3dubG9hZC5GaWVsZFIGdmFsdWVz');

@$core.Deprecated('Use fieldDescriptor instead')
const Field$json = {
  '1': 'Field',
  '2': [
    {'1': 'null_value', '3': 1, '4': 1, '5': 8, '9': 0, '10': 'nullValue'},
    {'1': 'flag', '3': 2, '4': 1, '5': 8, '9': 0, '10': 'flag'},
    {'1': 'integer', '3': 3, '4': 1, '5': 16, '9': 0, '10': 'integer'},
    {'1': 'unsigned', '3': 4, '4': 1, '5': 4, '9': 0, '10': 'unsigned'},
    {'1': 'real', '3': 5, '4': 1, '5': 1, '9': 0, '10': 'real'},
    {'1': 'text', '3': 6, '4': 1, '5': 9, '9': 0, '10': 'text'},
    {
      '1': 'items',
      '3': 7,
      '4': 1,
      '5': 11,
      '6': '.download.Items',
      '9': 0,
      '10': 'items'
    },
    {
      '1': 'record',
      '3': 8,
      '4': 1,
      '5': 11,
      '6': '.download.Record',
      '9': 0,
      '10': 'record'
    },
  ],
  '8': [
    {'1': 'value'},
  ],
};

/// Descriptor for `Field`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List fieldDescriptor = $convert.base64Decode(
    'CgVGaWVsZBIfCgpudWxsX3ZhbHVlGAEgASgISABSCW51bGxWYWx1ZRIUCgRmbGFnGAIgASgISA'
    'BSBGZsYWcSGgoHaW50ZWdlchgDIAEoEEgAUgdpbnRlZ2VyEhwKCHVuc2lnbmVkGAQgASgESABS'
    'CHVuc2lnbmVkEhQKBHJlYWwYBSABKAFIAFIEcmVhbBIUCgR0ZXh0GAYgASgJSABSBHRleHQSJw'
    'oFaXRlbXMYByABKAsyDy5kb3dubG9hZC5JdGVtc0gAUgVpdGVtcxIqCgZyZWNvcmQYCCABKAsy'
    'EC5kb3dubG9hZC5SZWNvcmRIAFIGcmVjb3JkQgcKBXZhbHVl');

@$core.Deprecated('Use requestDescriptor instead')
const Request$json = {
  '1': 'Request',
  '2': [
    {
      '1': 'params',
      '3': 1,
      '4': 1,
      '5': 11,
      '6': '.download.Record',
      '10': 'params'
    },
    {'1': 'torrent', '3': 2, '4': 1, '5': 12, '10': 'torrent'},
  ],
};

/// Descriptor for `Request`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List requestDescriptor = $convert.base64Decode(
    'CgdSZXF1ZXN0EigKBnBhcmFtcxgBIAEoCzIQLmRvd25sb2FkLlJlY29yZFIGcGFyYW1zEhgKB3'
    'RvcnJlbnQYAiABKAxSB3RvcnJlbnQ=');

@$core.Deprecated('Use replyDescriptor instead')
const Reply$json = {
  '1': 'Reply',
  '2': [
    {'1': 'code', '3': 1, '4': 1, '5': 5, '10': 'code'},
    {'1': 'message', '3': 2, '4': 1, '5': 9, '10': 'message'},
    {
      '1': 'data',
      '3': 3,
      '4': 1,
      '5': 11,
      '6': '.download.Field',
      '10': 'data'
    },
    {
      '1': 'diagnostics',
      '3': 4,
      '4': 1,
      '5': 11,
      '6': '.download.Record',
      '10': 'diagnostics'
    },
  ],
};

/// Descriptor for `Reply`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List replyDescriptor = $convert.base64Decode(
    'CgVSZXBseRISCgRjb2RlGAEgASgFUgRjb2RlEhgKB21lc3NhZ2UYAiABKAlSB21lc3NhZ2USIw'
    'oEZGF0YRgDIAEoCzIPLmRvd25sb2FkLkZpZWxkUgRkYXRhEjIKC2RpYWdub3N0aWNzGAQgASgL'
    'MhAuZG93bmxvYWQuUmVjb3JkUgtkaWFnbm9zdGljcw==');

@$core.Deprecated('Use eventDescriptor instead')
const Event$json = {
  '1': 'Event',
  '2': [
    {'1': 'client_id', '3': 1, '4': 1, '5': 9, '10': 'clientId'},
    {
      '1': 'kind',
      '3': 2,
      '4': 1,
      '5': 14,
      '6': '.download.Event.Kind',
      '10': 'kind'
    },
  ],
  '4': [Event_Kind$json],
};

@$core.Deprecated('Use eventDescriptor instead')
const Event_Kind$json = {
  '1': 'Kind',
  '2': [
    {'1': 'UNKNOWN', '2': 0},
    {'1': 'READY', '2': 1},
    {'1': 'CHANGED', '2': 2},
    {'1': 'OFFLINE', '2': 3},
    {'1': 'PERMISSIONS', '2': 4},
  ],
};

/// Descriptor for `Event`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List eventDescriptor = $convert.base64Decode(
    'CgVFdmVudBIbCgljbGllbnRfaWQYASABKAlSCGNsaWVudElkEigKBGtpbmQYAiABKA4yFC5kb3'
    'dubG9hZC5FdmVudC5LaW5kUgRraW5kIkkKBEtpbmQSCwoHVU5LTk9XThAAEgkKBVJFQURZEAES'
    'CwoHQ0hBTkdFRBACEgsKB09GRkxJTkUQAxIPCgtQRVJNSVNTSU9OUxAE');

@$core.Deprecated('Use callDescriptor instead')
const Call$json = {
  '1': 'Call',
  '2': [
    {'1': 'method', '3': 1, '4': 1, '5': 9, '10': 'method'},
    {'1': 'route', '3': 2, '4': 1, '5': 9, '10': 'route'},
    {
      '1': 'request',
      '3': 3,
      '4': 1,
      '5': 11,
      '6': '.download.Request',
      '10': 'request'
    },
  ],
};

/// Descriptor for `Call`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List callDescriptor = $convert.base64Decode(
    'CgRDYWxsEhYKBm1ldGhvZBgBIAEoCVIGbWV0aG9kEhQKBXJvdXRlGAIgASgJUgVyb3V0ZRIrCg'
    'dyZXF1ZXN0GAMgASgLMhEuZG93bmxvYWQuUmVxdWVzdFIHcmVxdWVzdA==');

@$core.Deprecated('Use openReadDescriptor instead')
const OpenRead$json = {
  '1': 'OpenRead',
  '2': [
    {'1': 'file_id', '3': 1, '4': 1, '5': 9, '10': 'fileId'},
    {'1': 'range', '3': 2, '4': 1, '5': 9, '10': 'range'},
    {'1': 'head', '3': 3, '4': 1, '5': 8, '10': 'head'},
  ],
};

/// Descriptor for `OpenRead`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List openReadDescriptor = $convert.base64Decode(
    'CghPcGVuUmVhZBIXCgdmaWxlX2lkGAEgASgJUgZmaWxlSWQSFAoFcmFuZ2UYAiABKAlSBXJhbm'
    'dlEhIKBGhlYWQYAyABKAhSBGhlYWQ=');

@$core.Deprecated('Use readHeaderDescriptor instead')
const ReadHeader$json = {
  '1': 'ReadHeader',
  '2': [
    {'1': 'status', '3': 1, '4': 1, '5': 13, '10': 'status'},
    {'1': 'size', '3': 2, '4': 1, '5': 4, '10': 'size'},
    {'1': 'offset', '3': 3, '4': 1, '5': 4, '10': 'offset'},
    {'1': 'length', '3': 4, '4': 1, '5': 4, '10': 'length'},
    {'1': 'media_type', '3': 5, '4': 1, '5': 9, '10': 'mediaType'},
  ],
};

/// Descriptor for `ReadHeader`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List readHeaderDescriptor = $convert.base64Decode(
    'CgpSZWFkSGVhZGVyEhYKBnN0YXR1cxgBIAEoDVIGc3RhdHVzEhIKBHNpemUYAiABKARSBHNpem'
    'USFgoGb2Zmc2V0GAMgASgEUgZvZmZzZXQSFgoGbGVuZ3RoGAQgASgEUgZsZW5ndGgSHQoKbWVk'
    'aWFfdHlwZRgFIAEoCVIJbWVkaWFUeXBl');

@$core.Deprecated('Use peerRequestDescriptor instead')
const PeerRequest$json = {
  '1': 'PeerRequest',
  '2': [
    {
      '1': 'call',
      '3': 1,
      '4': 1,
      '5': 11,
      '6': '.download.Call',
      '9': 0,
      '10': 'call'
    },
    {
      '1': 'media',
      '3': 2,
      '4': 1,
      '5': 11,
      '6': '.download.OpenRead',
      '9': 0,
      '10': 'media'
    },
  ],
  '8': [
    {'1': 'operation'},
  ],
};

/// Descriptor for `PeerRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List peerRequestDescriptor = $convert.base64Decode(
    'CgtQZWVyUmVxdWVzdBIkCgRjYWxsGAEgASgLMg4uZG93bmxvYWQuQ2FsbEgAUgRjYWxsEioKBW'
    '1lZGlhGAIgASgLMhIuZG93bmxvYWQuT3BlblJlYWRIAFIFbWVkaWFCCwoJb3BlcmF0aW9u');
