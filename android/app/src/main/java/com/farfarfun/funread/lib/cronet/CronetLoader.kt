package com.farfarfun.funread.lib.cronet

import android.annotation.SuppressLint
import android.content.Context
import com.farfarfun.funread.BuildConfig
import com.farfarfun.funread.appCtx
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.help.coroutine.Coroutine
import com.farfarfun.funread.help.http.strictOkHttpClient
import com.farfarfun.funread.model.NativeCore
import okhttp3.Request
import okio.HashingSource
import okio.blackholeSink
import okio.buffer
import okio.source
import org.chromium.net.CronetEngine
import java.io.File

internal fun matchesCronetDigest(file: File, expected: String): Boolean {
    if (!file.isFile || expected.length != 64) return false
    val source = HashingSource.sha256(file.source())
    source.buffer().use { it.readAll(blackholeSink()) }
    return source.hash.hex().equals(expected, ignoreCase = true)
}

internal object CronetLoader : CronetEngine.Builder.LibraryLoader() {
    private const val version = BuildConfig.Cronet_Version
    private const val name = "libcronet.$version.so"

    @Volatile
    private var library: File? = null
    val ready get() = library != null

    fun prepare() {
        Coroutine.async { install() }.onError { AppLog.put("Cronet 加载失败", it) }
    }

    @Synchronized
    private fun install() {
        if (ready) return
        val (abi, url, digest) = checkNotNull(NativeCore.cronetLibrary(version))
        val dir = File(appCtx.getDir("cronet", Context.MODE_PRIVATE), abi)
        check(dir.isDirectory || dir.mkdirs())
        val target = File(dir, name)
        if (!matchesCronetDigest(target, digest)) {
            val temp = File.createTempFile(name, ".part", dir)
            try {
                strictOkHttpClient.newCall(Request.Builder().url(url).build()).execute().use { response ->
                    check(response.isSuccessful) { "HTTP ${response.code}" }
                    temp.outputStream().use { response.body.byteStream().copyTo(it) }
                }
                check(matchesCronetDigest(temp, digest)) { "Cronet SHA-256 校验失败" }
                check(temp.setReadOnly() && temp.renameTo(target))
            } finally {
                temp.delete()
            }
        }
        check(target.setReadOnly())
        library = target
        dir.listFiles()?.filter { it != target && it.name.startsWith("libcronet.") }?.forEach { it.delete() }
    }

    @SuppressLint("UnsafeDynamicallyLoadedCode")
    override fun loadLibrary(libName: String) {
        if (!libName.contains("cronet")) return System.loadLibrary(libName)
        val file = checkNotNull(library)
        val digest = checkNotNull(NativeCore.cronetLibrary(version)).last()
        check(matchesCronetDigest(file, digest)) { "Cronet SHA-256 校验失败" }
        System.load(file.absolutePath)
    }
}
