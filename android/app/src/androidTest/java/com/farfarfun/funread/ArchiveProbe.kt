package com.farfarfun.funread

import android.os.ParcelFileDescriptor
import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.model.NativeCore
import org.json.JSONArray
import org.json.JSONObject
import java.io.Closeable
import java.io.File
import java.lang.reflect.InvocationTargetException
import java.nio.ByteBuffer

// The reference APK alone contains the original MOBI classes.
private fun Any.invokeReader(method: String, vararg args: Any): Any? = try {
    javaClass.methods.single { it.name == method && it.parameterTypes.size == args.size }.invoke(this, *args)
} catch (error: InvocationTargetException) {
    throw error.targetException
}

internal class ArchiveProbe(file: File, format: String) : Closeable {
    private val legacy: Any?
    private val id: Long

    init {
        val fd = ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
        if (InstrumentationRegistry.getArguments().getString("phase") in listOf("original", "repeat", "warm")) {
            val prefix = "com.farfarfun.funread.lib.mobi."
            legacy = if (format == "PDB") {
                Class.forName(prefix + "PDBFile").getConstructor(ParcelFileDescriptor::class.java).newInstance(fd)
            } else {
                Class.forName(prefix + "MobiReader").getConstructor().newInstance().invokeReader("readMobi", fd)
            }
            checkNotNull(legacy)
            id = 0L
        } else {
            legacy = null
            id = fd.use { NativeCore.openDocument(it.fd, format, true) }
            check(id != 0L)
        }
    }

    override fun close() {
        if (legacy != null) legacy.invokeReader("close") else check(NativeCore.closeDocument(id, null))
    }

    private fun bytes(key: String) = NativeCore.documentBytes(id, key)
    private fun text(key: String) = checkNotNull(bytes(key)).decodeToString()
    private val info by lazy { JSONObject(text("")) }
    val type get() = legacy?.invokeReader("getType") ?: info.getString("type")
    val creator get() = legacy?.invokeReader("getCreator") ?: info.getString("creator")
    val recordCount get() = legacy?.invokeReader("getRecordCount") as? Int ?: info.getInt("count")
    fun record(index: Int) = if (legacy == null) checkNotNull(bytes(index.toString()))
        else (legacy.invokeReader("getRecordData", index) as ByteBuffer).array()

    private val header by lazy { info.getJSONObject("metadata") }
    private val metadata by lazy { legacy?.invokeReader("getMetadata") }
    val kf8 get() = if (legacy == null) header.getBoolean("kf8") else when (legacy.javaClass.simpleName) {
        "KF8Book" -> true
        "KF6Book" -> false
        else -> error("Unexpected MOBI type")
    }
    val title get() = metadata?.invokeReader("getTitle") ?: header.getString("title")
    val identifier get() = metadata?.invokeReader("getIdentifier") ?: header.getString("identifier")
    val authors get() = metadata?.invokeReader("getAuthor") ?: header.getJSONArray("author").let { a ->
        List(a.length()) { a.getString(it) }
    }

    private val originalSections by lazy { legacy?.invokeReader("getSections") as List<*> }
    private val sections by lazy { JSONArray(text("sections")) }
    val indices get() = if (legacy == null) 0 until sections.length() else originalSections.indices
    fun start(index: Int) = if (legacy == null) sections.getJSONObject(index).getInt("start")
        else originalSections[index]!!.invokeReader("getStart")
    fun end(index: Int) = if (legacy == null) sections.getJSONObject(index).getInt("end")
        else originalSections[index]!!.invokeReader("getEnd")
    fun section(index: Int) = if (legacy == null) text("section/$index")
        else legacy.invokeReader("getSectionText", originalSections[index]!!) as String
    fun lookup(href: String) = if (legacy == null) text("lookup/$href").toInt()
        else originalSections.indexOf(legacy.invokeReader("getSectionByHref", href))
    fun chapter(href: String, next: String) = if (legacy == null) text("chapter/$href\n$next")
        else legacy.invokeReader("getTextByHref", href, next) as String
    fun image(href: String) = if (legacy == null) bytes("image/$href")
        else legacy.invokeReader("getResourceByHref", href) as ByteArray?

    fun onlyChapter(href: String): String {
        check(indices.single() == 0 && lookup(href) == 0)
        if (legacy == null) {
            val toc = info.getJSONArray("toc")
            check(toc.length() == 1)
            val chapter = toc.getJSONObject(0)
            check(chapter.getString("href") == href && chapter.getInt("section") == 0)
            val section = sections.getJSONObject(0)
            check(section.getString("href") == href)
            val parts = section.getJSONArray("fragments")
            check(parts.length() == 1 && parts.getJSONObject(0).getString("selector") == "p")
            return chapter.getString("label")
        }
        val chapter = (legacy.invokeReader("getToc") as List<*>).single()!!
        val section = originalSections.single()!!
        check(chapter.invokeReader("getHref") == href && section.invokeReader("getHref") == href)
        val map = legacy.invokeReader("getSectionIdMap") as Map<*, *>
        check((map[0] as List<*>).single() == chapter)
        val fragment = (section.invokeReader("getFrags") as List<*>).single()!!
        check(fragment.invokeReader("getSelector") == "p")
        return chapter.invokeReader("getLabel") as String
    }
}
