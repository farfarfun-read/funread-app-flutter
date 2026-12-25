package com.farfarfun.funread.ui.book.import.local

import android.app.Application
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.api.deleteLocalFiles
import com.farfarfun.funread.api.importLocalFiles
import com.farfarfun.funread.constant.AppPattern.FileKind
import com.farfarfun.funread.constant.AppPattern.fileKind
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.utils.fileOrder
import com.farfarfun.funread.utils.FileDoc
import com.farfarfun.funread.utils.getPrefInt
import com.farfarfun.funread.utils.list
import com.farfarfun.funread.utils.mapParallel
import com.farfarfun.funread.utils.toastOnUi
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.Dispatchers.Main
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.channels.Channel.Factory.UNLIMITED
import kotlinx.coroutines.channels.awaitClose
import kotlinx.coroutines.flow.callbackFlow
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.flow.consumeAsFlow
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.onEach
import kotlinx.coroutines.flow.takeWhile
import kotlinx.coroutines.withContext
import java.util.Collections

class ImportBookViewModel(application: Application) : BaseViewModel(application) {
    var rootDoc: FileDoc? = null
    val subDocs = arrayListOf<FileDoc>()
    var sort = context.getPrefInt(PreferKey.localBookImportSort)
    var dataCallback: DataCallback? = null
    var dataFlowStart: (() -> Unit)? = null
    var filterKey: String? = null
    val dataFlow = callbackFlow<List<ImportBook>> {

        val list = Collections.synchronizedList(ArrayList<ImportBook>())

        dataCallback = object : DataCallback {

            override fun setItems(fileDocs: List<FileDoc>) {
                list.clear()
                fileDocs.mapTo(list) {
                    ImportBook(it)
                }
                trySend(list)
            }

            override fun addItems(fileDocs: List<FileDoc>) {
                fileDocs.mapTo(list) {
                    ImportBook(it)
                }
                trySend(list)
            }

            override fun clear() {
                list.clear()
                trySend(emptyList())
            }

            override fun remove(files: Set<ImportBook>) {
                list.removeAll(files)
                trySend(list)
            }

            override fun upAdapter() {
                trySend(list)
            }
        }

        withContext(Main) {
            dataFlowStart?.invoke()
        }

        awaitClose {
            dataCallback = null
        }

    }.map { docList ->
        val docList = docList.toList()
        val mode = sort
        docList.fileOrder(
            query = filterKey,
            directory = { it.isDir },
            key = { when (mode) {
                2 -> -it.lastModified
                1 -> -it.size
                else -> 0L
            } },
            name = { it.name }
        )
    }.flowOn(IO)

    fun addToBookshelf(batch: Set<ImportBook>, done: (Set<ImportBook>) -> Unit) {
        executeLazy {
            importLocalFiles(batch.map { it.file })
        }.onSuccess { completed ->
            done(batch.filterTo(hashSetOf()) { it.file.uri in completed })
            context.toastOnUi(when (completed.size) {
                0 -> "添加书架失败，请尝试重新选择文件夹"
                batch.size -> "添加书架成功"
                else -> "添加成功 ${completed.size} 本，失败 ${batch.size - completed.size} 本"
            })
        }.start()
    }

    fun deleteDoc(batch: Set<ImportBook>, done: (Set<ImportBook>) -> Unit) {
        executeLazy {
            deleteLocalFiles(batch.map { it.file })
        }.onSuccess { completed ->
            val removed = batch.filterTo(hashSetOf()) { it.file.uri in completed }
            dataCallback?.remove(removed)
            done(removed)
            if (completed.size < batch.size) context.toastOnUi("删除失败 ${batch.size - completed.size} 个文件")
        }.start()
    }

    fun loadDoc(fileDoc: FileDoc) {
        execute {
            val docList = fileDoc.list { item ->
                when {
                    item.name.startsWith(".") -> false
                    item.isDir -> true
                    else -> fileKind(item.name) != FileKind.UNKNOWN
                }
            }
            dataCallback?.setItems(docList!!)
        }.onError {
            context.toastOnUi("获取文件列表出错\n${it.localizedMessage}")
        }
    }

    suspend fun scanDoc(fileDoc: FileDoc) {
        dataCallback?.clear()
        val channel = Channel<FileDoc>(UNLIMITED)
        var n = 1
        channel.trySend(fileDoc)
        val list = arrayListOf<FileDoc>()
        channel.consumeAsFlow()
            .mapParallel(16) { fileDoc ->
                fileDoc.list()!!
            }.onEach { fileDocs ->
                n--
                list.clear()
                fileDocs.forEach {
                    if (it.isDir) {
                        n++
                        channel.trySend(it)
                    } else if (fileKind(it.name) != FileKind.UNKNOWN) {
                        list.add(it)
                    }
                }
                dataCallback?.addItems(list)
            }.takeWhile {
                n > 0
            }.catch {
                context.toastOnUi("扫描文件夹出错\n${it.localizedMessage}")
            }.collect()
    }

    fun updateCallBackFlow(filterKey: String?) {
        this.filterKey = filterKey
        dataCallback?.upAdapter()
    }

    interface DataCallback {

        fun setItems(fileDocs: List<FileDoc>)

        fun addItems(fileDocs: List<FileDoc>)

        fun clear()

        fun remove(files: Set<ImportBook>)

        fun upAdapter()

    }

}
