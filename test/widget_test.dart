// app 层纯逻辑单元测试：状态枚举与 wrapper ABI 对齐性验证。
// 不依赖原生库与网络，可作为 CI 快速回归。

import 'package:flutter_test/flutter_test.dart';

import 'package:download_app/task_status.dart';

void main() {
  group('TaskStatus 与 dw_task_status_t 对齐', () {
    test('枚举值与 wrapper C 枚举一一对应', () {
      expect(TaskStatus.downloading.value, 0);
      expect(TaskStatus.paused.value, 1);
      expect(TaskStatus.completed.value, 2);
      expect(TaskStatus.error.value, 3);
      expect(TaskStatus.queued.value, 4);
      expect(TaskStatus.resolving.value, 5);
      expect(TaskStatus.parsed.value, 6);
      expect(TaskStatus.invalidated.value, 7);
      expect(TaskStatus.deleting.value, 8);
      expect(TaskStatus.fail.value, 9);
    });

    test('fromValue 往返一致', () {
      for (final status in TaskStatus.values) {
        expect(TaskStatus.fromValue(status.value), status);
      }
    });

    test('fromValue 未知值回落 error', () {
      expect(TaskStatus.fromValue(-1), TaskStatus.error);
      expect(TaskStatus.fromValue(99), TaskStatus.error);
    });

    test('终态集合正确', () {
      // 终态判定是删除/重入等上层逻辑的依据
      const finals = {
        TaskStatus.completed,
        TaskStatus.error,
        TaskStatus.invalidated,
      };
      expect(finals.contains(TaskStatus.fromValue(2)), true);
      expect(finals.contains(TaskStatus.fromValue(4)), false);
    });
  });

  group('DwReason 与 dw_reason_t 对齐', () {
    test('枚举值一一对应', () {
      expect(DwReason.none.value, 0);
      expect(DwReason.network.value, 2);
      expect(DwReason.auth.value, 4);
      expect(DwReason.error.value, 5);
    });

    test('fromValue 未知值回落 error', () {
      expect(DwReason.fromValue(-1), DwReason.error);
    });
  });

  group('DownloadTaskType 链接判别', () {
    test('磁力链接 → magnet', () {
      expect(
        DownloadTaskType.fromLink(
          'magnet:?xt=urn:btih:2570f69ca65adde82b39293a33a4b47ae7fcb0c0',
        ),
        DownloadTaskType.magnet,
      );
    });

    test('.torrent 文件路径/URL → torrent', () {
      expect(
        DownloadTaskType.fromLink('/tmp/PBJDQL9.30.torrent'),
        DownloadTaskType.torrent,
      );
      expect(
        DownloadTaskType.fromLink('https://example.com/a.torrent'),
        DownloadTaskType.torrent,
      );
    });

    test('http(s) 链接 → http', () {
      expect(
        DownloadTaskType.fromLink('http://example.com/file.zip'),
        DownloadTaskType.http,
      );
      expect(
        DownloadTaskType.fromLink('https://example.com/file.zip'),
        DownloadTaskType.http,
      );
    });

    test('空/未知输入回落 http', () {
      expect(DownloadTaskType.fromLink(''), DownloadTaskType.http);
      expect(
        DownloadTaskType.fromLink('ftp://example.com/x'),
        DownloadTaskType.http,
      );
    });

    test('isTorrentBased 覆盖 torrent 与 magnet', () {
      expect(DownloadTaskType.isTorrentBased(DownloadTaskType.torrent), true);
      expect(DownloadTaskType.isTorrentBased(DownloadTaskType.magnet), true);
      expect(DownloadTaskType.isTorrentBased(DownloadTaskType.http), false);
    });
  });
}
