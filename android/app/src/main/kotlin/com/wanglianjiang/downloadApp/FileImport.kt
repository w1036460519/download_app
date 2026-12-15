package com.wanglianjiang.downloadApp

import android.app.Activity
import android.content.ContentResolver
import android.content.Intent
import android.net.Uri
import android.os.CancellationSignal
import android.os.SystemClock
import android.provider.DocumentsContract
import android.provider.DocumentsContract.Document
import android.provider.OpenableColumns
import android.system.ErrnoException
import android.system.OsConstants
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.nio.file.Files
import java.nio.file.LinkOption
import kotlin.concurrent.thread

/** 只使用系统选择器本次授予的读取权限，不保存 URI。 */
class FileImport(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "leopard/file_import")
    private var pending: MethodChannel.Result? = null
    private var job: ImportJob? = null
    private val requestCode = 0x4d21

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "cancel" -> {
                    job?.cancel()
                    result.success(null)
                }
                "start" -> {
                    val path = call.argument<String>("destination")
                    if (pending != null || path.isNullOrBlank()) {
                        result.error("busy", "暂时无法开始导入", null)
                        return@setMethodCallHandler
                    }
                    val folder = call.argument<Boolean>("folder") == true
                    val intent = if (folder) Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
                    else Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "*/*"
                        putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
                    }
                    pending = result
                    job = ImportJob(activity.contentResolver, File(path), folder)
                    try {
                        activity.startActivityForResult(intent, requestCode)
                    } catch (e: Exception) {
                        Log.e("FileImport", "无法打开文件选择器", e)
                        finish("无法打开文件选择器")
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    fun close() {
        channel.setMethodCallHandler(null)
        job?.cancel()
        pending = null
        job = null
    }

    private fun finish(error: String? = null, count: Int? = null) {
        val reply = pending
        pending = null
        job = null
        if (error == null) reply?.success(count) else reply?.error("import", error, null)
    }

    fun handle(code: Int, result: Int, data: Intent?): Boolean {
        if (code != requestCode) return false
        val current = job ?: return true
        val clip = data?.clipData
        val uris = if (clip != null) (0 until clip.itemCount).mapNotNull { clip.getItemAt(it).uri }
            else listOfNotNull(data?.data)
        if (result != Activity.RESULT_OK || uris.isEmpty()) {
            finish()
            return true
        }
        thread(name = "file-import") {
            var message: String? = null
            try {
                current.run(uris.distinct()) { progress ->
                    activity.runOnUiThread {
                        if (job === current) channel.invokeMethod("progress", progress)
                    }
                }
            } catch (e: Exception) {
                if (!current.cancelled) {
                    Log.e("FileImport", "导入失败", e)
                    message = when {
                        e is SecurityException -> "没有文件读取权限，请重新选择"
                        e.cause is ErrnoException && (e.cause as ErrnoException).errno == OsConstants.ENOSPC ->
                            "存储空间不足"
                        else -> "无法导入，请检查源文件和可用空间"
                    }
                }
            }
            activity.runOnUiThread {
                if (job === current) finish(message, if (current.cancelled) null else current.completed)
            }
        }
        return true
    }
}

private class ImportJob(
    private val resolver: ContentResolver,
    private val destination: File,
    private val folder: Boolean
) {
    private val signal = CancellationSignal()
    val cancelled get() = signal.isCanceled
    fun cancel() = signal.cancel()
    private data class Entry(val uri: Uri, val name: String, val parent: Int, val directory: Boolean, val size: Long?)
    private val items = mutableListOf<Entry>()
    private var total = 0L
    private var copied = 0L
    private var count = 0
    var completed = 0
        private set
    private var lastUpdate = 0L
    private lateinit var send: (Map<String, Any>) -> Unit

    private fun report(name: String, scanning: Boolean, force: Boolean = false) {
        val now = SystemClock.elapsedRealtime()
        if (!force && now - lastUpdate < 200) return
        lastUpdate = now
        send(mapOf("name" to name, "scanning" to scanning, "count" to count,
            "completed" to completed, "total" to total, "copied" to copied))
    }

    private fun add(uri: Uri, name: String?, parent: Int, directory: Boolean, size: Long?) {
        signal.throwIfCanceled()
        // Provider 返回的文件名只允许单个路径分量。
        require(!name.isNullOrEmpty() && name != "." && name != ".." && '/' !in name && '\\' !in name)
        if (!directory) {
            count++
            total = if (total < 0 || size == null || size < 0) -1 else Math.addExact(total, size)
        }
        items.add(Entry(uri, name, parent, directory, size?.takeIf { it >= 0 }))
        report(name, true)
    }

    private fun scan(uri: Uri) {
        require(uri.scheme == "content")
        val root = if (folder) DocumentsContract.buildDocumentUriUsingTree(uri, DocumentsContract.getTreeDocumentId(uri)) else uri
        val columns = arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE)
        resolver.query(root, columns, null, null, null, signal)?.use { cursor ->
            if (!cursor.moveToFirst()) throw IOException("无法读取文件信息")
            add(root, cursor.getString(0), -1, folder, if (cursor.isNull(1)) null else cursor.getLong(1))
        } ?: throw IOException("读取文件信息失败")
        if (!folder) return
        // 先扫描整棵目录树，避免把本次创建的副本再次加入复制队列。
        val visited = mutableSetOf<String>()
        var index = 0
        while (index < items.size) {
            val parent = index++
            val item = items[parent]
            if (!item.directory) continue
            val id = DocumentsContract.getDocumentId(item.uri)
            if (!visited.add(id)) throw IOException("重复目录")
            val children = DocumentsContract.buildChildDocumentsUriUsingTree(uri, id)
            val projection = arrayOf(Document.COLUMN_DOCUMENT_ID, Document.COLUMN_DISPLAY_NAME,
                Document.COLUMN_MIME_TYPE, Document.COLUMN_SIZE)
            resolver.query(children, projection, null, null, null, signal)?.use { cursor ->
                if (cursor.extras.getBoolean(DocumentsContract.EXTRA_LOADING)) throw IOException("目录尚未加载完成")
                while (cursor.moveToNext()) {
                    val child = DocumentsContract.buildDocumentUriUsingTree(uri, cursor.getString(0))
                    add(child, cursor.getString(1), parent, cursor.getString(2) == Document.MIME_TYPE_DIR,
                        if (cursor.isNull(3)) null else cursor.getLong(3))
                }
            } ?: throw IOException("无法读取目录")
        }
    }

    private fun available(parent: File, item: Entry): File {
        val dot = item.name.lastIndexOf('.')
        val split = if (item.directory || dot <= 0) item.name.length else dot
        var file = File(parent, item.name)
        var n = 1
        while (Files.exists(file.toPath(), LinkOption.NOFOLLOW_LINKS)) {
            signal.throwIfCanceled()
            file = File(parent, item.name.take(split) + " (${n++})" + item.name.drop(split))
        }
        return file
    }

    fun run(uris: List<Uri>, progress: (Map<String, Any>) -> Unit) {
        send = progress
        uris.forEach { scan(it) }
        signal.throwIfCanceled()
        Files.createDirectories(destination.toPath())
        val directories = mutableMapOf(-1 to destination)
        val buffer = ByteArray(256 * 1024)
        report("", false, true)
        for ((index, item) in items.withIndex()) {
            signal.throwIfCanceled()
            val parent = directories.getValue(item.parent)
            if (item.directory) {
                val path = available(parent, item)
                Files.createDirectory(path.toPath())
                directories[index] = path
                continue
            }
            val tmp = File.createTempFile(".leopard-import-", ".partial", parent)
            try {
                var bytes = 0L
                val descriptor = resolver.openAssetFileDescriptor(item.uri, "r", signal)
                    ?: throw IOException("源文件不可用")
                descriptor.use {
                    it.createInputStream().use { input ->
                        tmp.outputStream().use { output ->
                            while (true) {
                                signal.throwIfCanceled()
                                val length = input.read(buffer)
                                if (length < 0) break
                                output.write(buffer, 0, length)
                                bytes += length
                                copied += length
                                report(item.name, false)
                            }
                        }
                    }
                }
                signal.throwIfCanceled()
                if (item.size != null && bytes != item.size) throw IOException("文件大小发生变化")
                Files.move(tmp.toPath(), available(parent, item).toPath())
                completed++
            } finally {
                tmp.delete()
            }
        }
    }
}
