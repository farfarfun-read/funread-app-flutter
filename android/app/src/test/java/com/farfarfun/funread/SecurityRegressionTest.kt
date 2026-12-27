package com.farfarfun.funread

import cn.hutool.crypto.symmetric.AES
import com.farfarfun.funread.help.storage.BackupAES
import com.farfarfun.funread.utils.MD5Utils
import com.farfarfun.funread.utils.checkWrite
import com.farfarfun.funread.api.unpackStyle
import com.farfarfun.funread.api.RowReference
import com.script.rhino.ClassNameMatcher
import com.script.rhino.RhinoClassShutter
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.file.Files
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream

class SecurityRegressionTest {

    @Test
    fun cacheCleanupPreservesTheRootAndTargetsOfSymbolicLinks() {
        val directory = Files.createTempDirectory("clear").toFile()
        try {
            val keep = directory.resolve("雪.txt").apply { writeText("keep") }
            val root = directory.resolve("临时").apply { mkdir() }
            Files.createSymbolicLink(root.resolve("link").toPath(), keep.toPath())
            val paths = com.farfarfun.funread.utils.FileUtils
            assertTrue(paths.delete(root))
            assertFalse(paths.delete(root))
            assertTrue(root.isDirectory)
            assertTrue(paths.delete(root, true))
            assertFalse(paths.delete(root, true))
            assertEquals("keep", keep.readText())
        } finally {
            directory.deleteRecursively()
        }
    }

    @Test
    fun writableDirectoryProbeRemovesOnlyItsOwnFile() {
        val directory = Files.createTempDirectory("picker").toFile()
        try {
            val existing = File(directory, System.currentTimeMillis().toString())
            existing.writeText("keep")
            assertTrue(directory.checkWrite())
            assertFalse(existing.checkWrite())
            assertEquals(existing, directory.listFiles()!!.single())
            assertEquals("keep", existing.readText())
        } finally {
            directory.deleteRecursively()
        }
    }

    @Test
    fun classNameMatcher_blocksSubpackagesAndInnerClassesEvenWhenSpecificClassAlsoListed() {
        val matcher = ClassNameMatcher(
            listOf(
                "org.mozilla",
                "org.mozilla.javascript.DefiningClassLoader",
                "sun",
                "sun.misc.Unsafe",
                "java.nio.file",
                "java.nio.file.FileSystems",
                "java.io.File"
            )
        )

        // Previously bypassed due to binary search checking only immediate predecessor
        assertTrue(matcher.match("org.mozilla.javascript.NativeJavaClass"))
        assertTrue(matcher.match("org.mozilla.javascript.ScriptRuntime"))
        assertTrue(matcher.match("sun.reflect.Reflection"))
        assertTrue(matcher.match("sun.nio.ch.FileChannelImpl"))
        assertTrue(matcher.match("java.nio.file.spi.FileSystemProvider"))
        // Inner classes separated by '$'
        assertTrue(matcher.match("java.io.File\$TempDirectory"))
        assertTrue(matcher.match("org.mozilla.javascript.DefiningClassLoader\$Companion"))
        // Safe unrelated classes remain allowed
        assertFalse(matcher.match("java.lang.String"))
        assertFalse(matcher.match("java.io.ByteArrayInputStream"))
        assertFalse(matcher.match("org.jsoup.Jsoup"))
    }

    @Test
    fun rhinoClassShutter_blocksSensitiveAppAndSystemClasses() {
        assertFalse(RhinoClassShutter.visibleToScripts("org.mozilla.javascript.NativeJavaClass"))
        assertFalse(RhinoClassShutter.visibleToScripts("sun.reflect.Reflection"))
        assertFalse(RhinoClassShutter.visibleToScripts("java.nio.file.spi.FileSystemProvider"))
        assertFalse(RhinoClassShutter.visibleToScripts("com.farfarfun.funread.AppKt"))
        assertFalse(RhinoClassShutter.visibleToScripts("com.farfarfun.funread.utils.EventBusExtensionsKt"))
        assertFalse(RhinoClassShutter.visibleToScripts("com.farfarfun.funread.utils.FileUtils"))
        assertFalse(RhinoClassShutter.visibleToScripts("com.farfarfun.funread.help.AppWebDav"))
        assertFalse(RhinoClassShutter.visibleToScripts("com.farfarfun.funread.help.config.LocalConfig"))
        assertFalse(RhinoClassShutter.visibleToScripts("com.farfarfun.funread.help.http.CookieStore"))
        assertFalse(RhinoClassShutter.visibleToScripts("kotlin.io.FilesKt"))
        // Class<*> overload must enforce name matcher too
        assertFalse(RhinoClassShutter.visibleToScripts(File::class.java))
        // Legitimate script helpers remain visible
        assertTrue(RhinoClassShutter.visibleToScripts("java.lang.String"))
        assertTrue(RhinoClassShutter.visibleToScripts("java.util.ArrayList"))
        assertTrue(RhinoClassShutter.visibleToScripts("org.jsoup.Jsoup"))
    }

    @Test
    fun backupAes_encryptsWithRandomizedGcmAndSupportsLegacyDecrypt() {
        val backupAes = BackupAES("test-secret-password")
        val plain = """[{"url":"https://dav.example.com","password":"top-secret"}]"""

        val cipher1 = backupAes.encryptBase64(plain)
        val cipher2 = backupAes.encryptBase64(plain)
        assertTrue(cipher1.startsWith("v2:"))
        assertNotEquals(cipher1, cipher2)
        assertEquals(plain, backupAes.decryptStr(cipher1))
        assertEquals(plain, backupAes.decryptStr(cipher2))

        // Legacy ECB backup compatibility
        val legacyAes = AES(MD5Utils.md5Encode("test-secret-password").encodeToByteArray(0, 16))
        val legacyCipher = legacyAes.encryptBase64(plain)
        assertEquals(plain, backupAes.decryptStr(legacyCipher))
    }

    @Test
    fun httpServer_isAllowedOrigin_blocksPublicOriginsAndAllowsLocalAndLan() {
        assertTrue(RowReference.lanOrigin(null, "127.0.0.1:1122"))
        assertTrue(RowReference.lanOrigin("http://127.0.0.1:1122", "127.0.0.1:1122"))
        assertTrue(RowReference.lanOrigin("http://localhost:8080", "127.0.0.1:1122"))
        assertTrue(RowReference.lanOrigin("http://192.168.1.25:1122", "192.168.1.25:1122"))
        assertTrue(RowReference.lanOrigin("http://10.0.0.5:1122", "10.0.0.5:1122"))
        assertTrue(RowReference.lanOrigin("http://172.16.0.10:1122", "172.16.0.10:1122"))

        assertFalse(RowReference.lanOrigin("https://evil.example.com", "192.168.1.25:1122"))
        assertFalse(RowReference.lanOrigin("http://8.8.8.8", "192.168.1.25:1122"))
        assertFalse(RowReference.lanOrigin("null", "127.0.0.1:1122"))
        assertFalse(RowReference.lanOrigin("javascript:alert(1)", "127.0.0.1:1122"))
    }

    @Test
    fun zipUtils_rejectsSiblingDirectoryZipSlip() {
        val parentDir = Files.createTempDirectory("funread-zipslip-test").toFile()
        val targetDir = File(parentDir, "extract").apply { mkdirs() }
        val siblingName = "extract-evil/pwned.txt"

        val baos = ByteArrayOutputStream()
        ZipOutputStream(baos).use { zos ->
            zos.putNextEntry(ZipEntry("../$siblingName"))
            zos.write("malicious".toByteArray())
            zos.closeEntry()
        }
        val zipFile = File(parentDir, "malicious.zip").apply {
            writeBytes(baos.toByteArray())
        }

        try {
            unpackStyle(zipFile, targetDir)
            fail("Expected SecurityException for sibling directory Zip Slip")
        } catch (_: SecurityException) {
            // Expected
        } finally {
            parentDir.deleteRecursively()
        }
    }
}
