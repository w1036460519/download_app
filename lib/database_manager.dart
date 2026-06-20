import 'dart:async';
import 'dart:typed_data';

import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import 'download_task.dart';
import 'task_part.dart';
import 'task_status.dart';

/// 任务状态流转：
/// - 新建任务：parsing(解析中) -> parsed(解析完成) -> downloading/paused
/// - 下载过程：downloading <-> queued(队列等待)
/// - 用户操作：downloading <-> paused
/// - 完成/失败：downloading -> completed/error
/// - 暂停/恢复：paused -> downloading

/// 任务类型枚举
/// 1 = Torrent 文件, 2 = HTTP, 3 = Magnet 磁力链接
class DownloadTaskType {
  static const int torrent = 1;
  static const int http = 2;
  static const int magnet = 3;

  /// 根据链接前缀判断任务类型
  ///
  /// 优先级：magnet > .torrent > http/https
  ///   - `magnet:?xt=...`            → [magnet]
  ///   - `/path/to/file.torrent`     → [torrent]
  ///   - `https://example.com/x.torrent` → [torrent]
  ///   - `http(s)://...`              → [http]
  ///   - 其他/空                    → [http]（fallback）
  static int fromLink(String link) {
    final lower = link.toLowerCase().trim();
    if (lower.startsWith('magnet:')) return magnet;
    if (lower.endsWith('.torrent') || lower.contains('.torrent?'))
      return torrent;
    if (lower.startsWith('http://') || lower.startsWith('https://'))
      return http;
    return http;
  }

  /// 是否为 Torrent 系任务（torrent 文件 或 magnet 链接）
  static bool isTorrentBased(int type) => type == torrent || type == magnet;
}

/// SQLite 数据库管理器
///
/// 存储 DownloadTask、resume data、分片状态
class DatabaseManager {
  static Database? _database;
  static const String _databaseName = 'leopard_tasks.db';
  static const int _databaseVersion = 4;

  // 表名
  static const String _tasksTable = 'tasks';
  static const String _resumeDataTable = 'resume_data';
  static const String _taskPartsTable = 'task_parts';

  static const String _suffixPath = 'leopard/conf';

  /// 获取数据库实例
  static Future<Database> get database async {
    _database ??= await _initDatabase();
    return _database!;
  }

  /// 初始化数据库
  static Future<Database> _initDatabase() async {
    final documentsDir = await getApplicationSupportDirectory();
    final dbPath = join(documentsDir.path, _suffixPath, _databaseName);

    return await openDatabase(
      dbPath,
      version: _databaseVersion,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
  }

  /// 创建表
  static Future<void> _onCreate(Database db, int version) async {
    // 任务表
    await db.execute('''
      CREATE TABLE $_tasksTable (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        torrentPath TEXT,
        magnetUri TEXT,
        savePath TEXT NOT NULL,
        isMagnet INTEGER NOT NULL DEFAULT 0,
        infoHash TEXT,
        addedTime TEXT NOT NULL,
        taskType INTEGER NOT NULL DEFAULT 1,
        taskStatus INTEGER NOT NULL DEFAULT 1,
        lastProgress REAL,
        lastTotalSize INTEGER,
        lastTotalDone INTEGER,
        lastUpdateTime TEXT,
        url TEXT,
        outputPath TEXT,
        filename TEXT,
        supportRange INTEGER NOT NULL DEFAULT 0,
        etag TEXT,
        lastModified TEXT,
        probing INTEGER NOT NULL DEFAULT 0
      )
    ''');

    // resume data 表
    await db.execute('''
      CREATE TABLE $_resumeDataTable (
        infoHash TEXT PRIMARY KEY,
        data BLOB NOT NULL,
        savedTime TEXT NOT NULL
      )
    ''');

    // 分片进度表（UI 子进度条展示，断点续传由 C 库内部管理）
    await db.execute('''
      CREATE TABLE $_taskPartsTable (
        taskId INTEGER NOT NULL,
        partIndex INTEGER NOT NULL,
        progress REAL NOT NULL DEFAULT -1.0,
        PRIMARY KEY (taskId, partIndex),
        FOREIGN KEY (taskId) REFERENCES $_tasksTable(id) ON DELETE CASCADE
      )
    ''');

    // 创建索引
    await db.execute('CREATE INDEX idx_infoHash ON $_tasksTable(infoHash)');
    await db.execute(
      'CREATE INDEX idx_taskParts_taskId ON $_taskPartsTable(taskId)',
    );
  }

  /// 数据库升级
  static Future<void> _onUpgrade(
    Database db,
    int oldVersion,
    int newVersion,
  ) async {
    if (oldVersion < 2) {
      await db.execute('ALTER TABLE $_tasksTable DROP COLUMN lastState');
      await db.execute('ALTER TABLE $_tasksTable DROP COLUMN isLoaded');
      await db.execute('DROP INDEX IF EXISTS idx_isLoaded');
    }
    if (oldVersion < 3) {
      // v3: 新增 HTTP 扩展字段 + 分片表
      await db.execute(
        "ALTER TABLE $_tasksTable ADD COLUMN url TEXT DEFAULT ''",
      );
      await db.execute(
        "ALTER TABLE $_tasksTable ADD COLUMN outputPath TEXT DEFAULT ''",
      );
      await db.execute(
        "ALTER TABLE $_tasksTable ADD COLUMN filename TEXT DEFAULT ''",
      );
      await db.execute(
        'ALTER TABLE $_tasksTable ADD COLUMN supportRange INTEGER NOT NULL DEFAULT 0',
      );
      await db.execute(
        "ALTER TABLE $_tasksTable ADD COLUMN etag TEXT DEFAULT ''",
      );
      await db.execute(
        "ALTER TABLE $_tasksTable ADD COLUMN lastModified TEXT DEFAULT ''",
      );
      await db.execute(
        'ALTER TABLE $_tasksTable ADD COLUMN probing INTEGER NOT NULL DEFAULT 0',
      );
      await db.execute('''
        CREATE TABLE $_taskPartsTable (
          taskId INTEGER NOT NULL,
          partIndex INTEGER NOT NULL,
          progress REAL NOT NULL DEFAULT -1.0,
          PRIMARY KEY (taskId, partIndex),
          FOREIGN KEY (taskId) REFERENCES $_tasksTable(id) ON DELETE CASCADE
        )
      ''');
      await db.execute(
        'CREATE INDEX idx_taskParts_taskId ON $_taskPartsTable(taskId)',
      );
    }
  }

  // ========== 任务相关操作 ==========

  /// 插入或更新任务（全量字段）
  static Future<void> insertOrUpdateTask(DownloadTask task) async {
    final db = await database;
    await db.insert(
      _tasksTable,
      task.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// 获取所有任务（按类型分发到子类实例）
  ///
  /// 用于任务列表加载，自动按 taskType 创建 HttpDownloadTask / MagnetDownloadTask
  static Future<List<DownloadTask>> getAllTasksLightweight() async {
    final db = await database;
    final maps = await db.query(_tasksTable, orderBy: 'addedTime DESC');
    return maps.map((m) => DownloadTask.fromMap(m)).toList();
  }

  /// 获取所有任务（完整字段）
  static Future<List<Map<String, dynamic>>> getAllTasks() async {
    final db = await database;
    return await db.query(_tasksTable, orderBy: 'addedTime DESC');
  }

  /// 根据 ID 获取任务（完整字段）
  static Future<Map<String, dynamic>?> getTaskById(int id) async {
    final db = await database;
    final maps = await db.query(_tasksTable, where: 'id = ?', whereArgs: [id]);
    if (maps.isEmpty) return null;
    return maps.first;
  }

  /// 根据 infoHash 获取任务
  static Future<Map<String, dynamic>?> getTaskByInfoHash(
    String infoHash,
  ) async {
    final db = await database;
    final maps = await db.query(
      _tasksTable,
      where: 'infoHash = ?',
      whereArgs: [infoHash],
    );
    if (maps.isEmpty) return null;
    return maps.first;
  }

  // ========== 统一持久化方法 ==========

  /// 更新任务控制状态（轻量，仅 taskStatus）
  ///
  /// 用于 pause / resume / enqueue 等控制操作后的持久化。
  /// HTTP 和 Torrent 通用。
  static Future<void> updateTaskControlStatus(
    int id, {
    required TaskStatus taskStatus,
  }) async {
    final db = await database;
    await db.update(
      _tasksTable,
      {'taskStatus': taskStatus.value},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// 更新任务状态和进度（taskStatus + progress）
  ///
  /// HTTP 和 Torrent 通用，DownloadTask.save() 底层调用此方法。
  static Future<void> updateTaskStatusAndProgress(
    int id, {
    required TaskStatus taskStatus,
    required double progress,
    required int totalSize,
    required int totalDone,
  }) async {
    final db = await database;
    await db.update(
      _tasksTable,
      {
        'taskStatus': taskStatus.value,
        'lastProgress': progress,
        'lastTotalSize': totalSize,
        'lastTotalDone': totalDone,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// 一次性更新 HTTP 任务进度 + 扩展字段（避免同一帧内两次写同一张表）
  ///
  /// 合并了 [updateTaskStatusAndProgress] 和 [updateHttpExtensionFields] 的内容。
  static Future<void> updateHttpTaskProgress(
    int id, {
    required TaskStatus taskStatus,
    required double progress,
    required int totalSize,
    required int totalDone,
    int? supportRange,
    String? etag,
    String? lastModified,
    int? probing,
    String? filename,
  }) async {
    final db = await database;
    final values = <String, dynamic>{
      'taskStatus': taskStatus.value,
      'lastProgress': progress,
      'lastTotalSize': totalSize,
      'lastTotalDone': totalDone,
    };
    if (supportRange != null) values['supportRange'] = supportRange;
    if (etag?.isNotEmpty ?? false) values['etag'] = etag;
    if (lastModified?.isNotEmpty ?? false)
      values['lastModified'] = lastModified;
    if (probing != null) values['probing'] = probing;
    if (filename?.isNotEmpty ?? false) values['filename'] = filename;
    await db.update(_tasksTable, values, where: 'id = ?', whereArgs: [id]);
  }

  /// 更新任务的 filename
  static Future<void> updateTaskFilename(int id, String filename) async {
    final db = await database;
    await db.update(
      _tasksTable,
      {'filename': filename},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// 更新 HTTP 扩展字段
  ///
  /// 用于探测完成后保存 etag / lastModified / supportRange 等。
  static Future<void> updateHttpExtensionFields(
    int id, {
    int? supportRange,
    String? etag,
    String? lastModified,
    int? probing,
    String? filename,
  }) async {
    final db = await database;
    final values = <String, dynamic>{};
    if (supportRange != null) values['supportRange'] = supportRange;
    if (etag != null) values['etag'] = etag;
    if (lastModified != null) values['lastModified'] = lastModified;
    if (probing != null) values['probing'] = probing;
    if (filename != null) values['filename'] = filename;

    await db.update(_tasksTable, values, where: 'id = ?', whereArgs: [id]);
  }

  /// 通过 infoHash 更新任务的 magnetUri
  static Future<void> updateMagnetUriByInfoHash(
    String infoHash,
    String magnetUri,
  ) async {
    final db = await database;
    await db.update(
      _tasksTable,
      {'magnetUri': magnetUri, 'isMagnet': 1},
      where: 'infoHash = ?',
      whereArgs: [infoHash],
    );
  }

  /// 更新任务的 addedTime（用于已存在任务重新排序）
  static Future<void> updateAddedTime(
    String infoHash,
    DateTime addedTime,
  ) async {
    final db = await database;
    await db.update(
      _tasksTable,
      {'addedTime': addedTime.toIso8601String()},
      where: 'infoHash = ?',
      whereArgs: [infoHash],
    );
  }

  /// 删除任务（同时删除关联的分片数据）
  static Future<void> deleteTask(int id) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete(_taskPartsTable, where: 'taskId = ?', whereArgs: [id]);
      await txn.delete(_tasksTable, where: 'id = ?', whereArgs: [id]);
    });
  }

  // ========== 分片相关操作 ==========

  /// 批量保存/更新分片状态
  ///
  /// 使用事务保证原子性。先删除旧分片再插入新分片。
  static Future<void> saveTaskParts(
    int taskId,
    List<DownloadPartTask> parts,
  ) async {
    if (parts.isEmpty) return;
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete(
        _taskPartsTable,
        where: 'taskId = ?',
        whereArgs: [taskId],
      );
      for (final part in parts) {
        await txn.insert(_taskPartsTable, part.toMap());
      }
    });
  }

  /// 获取任务的所有分片
  static Future<List<HttpDownloadPartTask>> getTaskParts(int taskId) async {
    final db = await database;
    final maps = await db.query(
      _taskPartsTable,
      where: 'taskId = ?',
      whereArgs: [taskId],
      orderBy: 'partIndex ASC',
    );
    return maps.map((m) => HttpDownloadPartTask.fromMap(m)).toList();
  }

  /// 删除任务的分片数据
  static Future<void> deleteTaskParts(int taskId) async {
    final db = await database;
    await db.delete(_taskPartsTable, where: 'taskId = ?', whereArgs: [taskId]);
  }

  // ========== Resume Data 相关操作 ==========

  /// 保存 resume data
  static Future<void> saveResumeData(String infoHash, Uint8List data) async {
    final db = await database;
    await db.insert(_resumeDataTable, {
      'infoHash': infoHash,
      'data': data,
      'savedTime': DateTime.now().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// 读取 resume data
  static Future<Uint8List?> getResumeData(String infoHash) async {
    final db = await database;
    final maps = await db.query(
      _resumeDataTable,
      where: 'infoHash = ?',
      whereArgs: [infoHash],
    );
    if (maps.isEmpty) return null;
    return maps.first['data'] as Uint8List;
  }

  /// 删除 resume data
  static Future<void> deleteResumeData(String infoHash) async {
    final db = await database;
    await db.delete(
      _resumeDataTable,
      where: 'infoHash = ?',
      whereArgs: [infoHash],
    );
  }
}
