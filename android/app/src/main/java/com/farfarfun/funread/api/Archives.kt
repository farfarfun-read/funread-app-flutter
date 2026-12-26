package com.farfarfun.funread.api

import com.farfarfun.funread.model.NativeCore
import kotlinx.coroutines.ensureActive
import java.io.File
import java.io.IOException
import kotlin.coroutines.CoroutineContext

internal fun packFiles(output: File, inputs: Collection<File>) =
    NativeCore.packFiles(output.path, inputs.map { it.path }.toTypedArray())

internal fun packBytes(name: String, bytes: ByteArray) =
    NativeCore.packBytes(name, bytes) ?: throw IOException("生成压缩文件失败")

internal fun packBackup(output: File) = NativeCore.packFiles(output.path, null)

internal fun unpackStyle(input: File, root: File) =
    NativeCore.unpackFiles(input.path, root.path, false, null)

internal fun unpackBackup(input: File, root: File, context: CoroutineContext) =
    NativeCore.unpackFiles(input.path, root.path, true) { context.ensureActive() }
