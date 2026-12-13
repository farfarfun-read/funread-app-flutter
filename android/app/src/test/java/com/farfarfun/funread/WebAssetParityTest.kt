package com.farfarfun.funread

import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.web.utils.WebAsset
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test
import java.io.File

class WebAssetParityTest {
    @Test
    fun staticFilesAndPathSegments() {
        if (System.getenv("REQUIRE_RUST_RULES") == "1") assertTrue(NativeCore.available)
        assumeTrue(NativeCore.available)
        val root = File("src/main/assets/web")
        assertTrue(root.resolve("index.html").isFile)
        root.walkTopDown().filter { it.isFile }.forEach { file ->
            val path = file.relativeTo(root).invariantSeparatorsPath
            assertEquals(path, WebAsset.path("/$path"))
            assertEquals(WebAsset.originalMime(path), WebAsset.mime(path))
        }
        val names = listOf("", ".", "..", "...", "abc", "雪😀", "A.MJS", ".json", "x.html", "a.b.c")
        for (first in names) for (last in names) for (sep in listOf("/", "//", "\\", "/./")) {
            val path = "$first$sep$last"
            val old = runCatching { WebAsset.originalPath(path) }
            val new = runCatching { WebAsset.path(path) }
            assertEquals(path, old.getOrNull(), new.getOrNull())
            assertEquals(path, old.exceptionOrNull()?.javaClass, new.exceptionOrNull()?.javaClass)
        }
        for (ext in "html htm js mjs css json md txt xml svg ico png jpg jpeg gif webp woff woff2 ttf eot bin".split(" ")) {
            val path = "foo.bar/name.${ext.uppercase()}"
            assertEquals(path, WebAsset.originalMime(path), WebAsset.mime(path))
        }
    }
}
