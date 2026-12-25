package com.farfarfun.funread

import com.farfarfun.funread.help.update.AppReleaseInfo
import com.farfarfun.funread.help.update.AppVariant
import com.farfarfun.funread.help.update.originalVariants
import com.farfarfun.funread.help.update.releaseVariants
import com.farfarfun.funread.help.update.Asset
import com.farfarfun.funread.help.update.GithubRelease
import com.farfarfun.funread.help.update.buildFallbackUpdateInfo
import com.farfarfun.funread.help.update.compareVersionNames
import com.farfarfun.funread.help.update.isNewerReleaseVersion
import com.farfarfun.funread.help.update.parseReleaseTagFromRedirectLocation
import com.farfarfun.funread.help.update.selectBestReleaseForAbis
import com.farfarfun.funread.help.update.compareVersionNamesJvm
import com.farfarfun.funread.help.update.isNewerReleaseVersionJvm
import com.farfarfun.funread.help.update.parseRedirectTagJvm
import com.farfarfun.funread.help.update.selectBestReleaseForAbisJvm
import com.farfarfun.funread.model.NativeCore
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class VersionCompareTest {

    @Test
    fun releaseRedirectsPreserveEncodedAndUtf16Tags() {
        org.junit.Assume.assumeTrue(NativeCore.available)
        for (prefix in listOf("/tag/", "/tag// /", "/TAG/", "//a/b/tag/\u3000/", "/?tag/", "/tag#tag/"))
            for (tag in listOf("v1.2.3", "雪😀%20", "\uD800", " v1 ", "", "tag"))
                for (suffix in listOf("", "/other", "?v=2", "#tag/v2")) {
                    val raw = (prefix + tag + suffix).trim()
                    val expected = parseRedirectTagJvm(raw)
                    val native = checkNotNull(NativeCore.redirectTag(raw.toCharArray()))
                    assertEquals(raw, expected.orEmpty(), String(native))
                    assertEquals(raw, expected, parseReleaseTagFromRedirectLocation("  $raw  "))
                }
    }

    @Test
    fun rustKeepsFirstMatchingAssetWithPlatformFallbacks() {
        org.junit.Assume.assumeTrue(NativeCore.available)
        val names = listOf("arm64-v8a", "armeabi-v7a", "x86_64", "x86", "universal", "unspecified")
        for (a in names) for (b in names) for (c in names) {
            val items = listOf(a, b, c).mapIndexed { index, name ->
                AppReleaseInfo(AppVariant.OFFICIAL, index.toLong(), "", "book_$name.apk", "", "")
            }
            for (device in listOf(emptyList(), listOf("x86", "x86_64"), listOf("ARM64-V8A", "armeabi-v7a"),
                listOf("riscv64"), listOf("", "universal"), listOf("x86_64", "arm64-v8a"))) {
                val best = checkNotNull(selectBestReleaseForAbisJvm(items, device))
                val native = NativeCore.releaseIndex(Array(3) { items[it].abi.orEmpty() }, device.toTypedArray())
                assertEquals(items.indexOf(best), native)
                assertEquals(best, selectBestReleaseForAbis(items, device))
            }
        }
    }

    @Test
    fun rustMatchesVersionOrderingAndUpdatePrompts() {
        org.junit.Assume.assumeTrue(NativeCore.available)
        val tags = listOf(
            "", " ", "\u001c", "DEBUG", "V.0", "vV1", "vv1", "1", "v1.0", "1..0",
            "1_10", "1_2", "1-2", "1.+2", "1.3.1-debug", "  V1.3.1_DeBuG ", "1.3.1debug",
            "1.3.1", "1.3.1.beta", "1.3.1.rc", "1.19.123456", "1.20.123456", "1.99.000000",
            "1.26.112912debug", "1.26.112912", "1.26.11291", "1.26.1129123", "1.100.123456",
            "9223372036854775807.1", "9223372036854775808.1", "1.3.1.debug", "v 1.3.1 "
        )
        for (a in tags) for (b in tags) {
            val label = "remote=[$a] local=[$b]"
            val cmp = compareVersionNamesJvm(a, b)
            val offer = isNewerReleaseVersionJvm(a, b)
            assertEquals(label, cmp, NativeCore.releaseVersion(a, b, false))
            assertEquals(label, if (offer) 1 else 0, NativeCore.releaseVersion(a, b, true))
            assertEquals(label, cmp, compareVersionNames(a, b))
            assertEquals(label, offer, isNewerReleaseVersion(a, b))
        }
        for (tag in listOf("１.３.１", "1.٢٦.112912", "雪😀", "\uD800", "\u3000V2")) {
            assertEquals(Int.MIN_VALUE, NativeCore.releaseVersion(tag, "1", false))
            assertEquals(compareVersionNamesJvm(tag, "1"), compareVersionNames(tag, "1"))
            assertEquals(isNewerReleaseVersionJvm("1", tag), isNewerReleaseVersion("1", tag))
        }
    }

    @Test
    fun semverComparison_handlesMultiDigitSegments() {
        assertTrue(compareVersionNames("1.10.0", "1.2.0") > 0)
        assertTrue(compareVersionNames("1.2.0", "1.10.0") < 0)
        assertTrue(compareVersionNames("2.0.0", "1.99.99") > 0)
        assertEquals(0, compareVersionNames("v1.1.0", "1.1.0"))
        assertEquals(0, compareVersionNames("1.1", "1.1.0"))
    }

    @Test
    fun dateVersionComparison_handlesTimestampVersions() {
        assertTrue(compareVersionNames("1.26.112912", "1.26.112910") > 0)
        assertEquals(0, compareVersionNames("1.26.112910", "1.26.112910"))
    }

    @Test
    fun isNewerReleaseVersion_handlesSemverDebugAndDateStampLocalBuilds() {
        assertTrue(isNewerReleaseVersion("v1.2.14", "1.1.0"))
        assertFalse(isNewerReleaseVersion("v1.2.14", "1.2.14"))
        assertFalse(isNewerReleaseVersion("v1.1.0", "1.2.14"))
        assertTrue(isNewerReleaseVersion("v1.2.14", "1.2.14debug"))
        assertTrue(isNewerReleaseVersion("v1.2.14", "1.1.0debug"))
        // Local date-stamp builds (1.yy.MMddHH) must still recognize real SemVer releases!
        assertTrue(isNewerReleaseVersion("v1.2.14", "1.26.112912"))
        assertTrue(isNewerReleaseVersion("v1.2.14", "1.26.112912debug"))
    }

    @Test
    fun parseReleaseTagFromRedirectLocation_extractsTagCleanly() {
        assertEquals(
            "v1.2.14",
            parseReleaseTagFromRedirectLocation(
                "https://github.com/farfarfun-read/funread-app/releases/tag/v1.2.14"
            )
        )
        assertEquals(
            "v1.3.0",
            parseReleaseTagFromRedirectLocation(
                "/farfarfun-read/funread-app/releases/tag/v1.3.0?ref=app"
            )
        )
        assertNull(parseReleaseTagFromRedirectLocation("https://github.com/farfarfun-read/funread-app/releases"))
        assertNull(parseReleaseTagFromRedirectLocation(null))
    }

    @Test
    fun buildFallbackUpdateInfo_matchesDeviceAbiAndReleasePage() {
        val v8 = buildFallbackUpdateInfo("v1.2.14", listOf("arm64-v8a", "armeabi-v7a"))
        assertEquals("v1.2.14", v8.tagName)
        assertEquals("funread_app_1.2.14_arm64-v8a.apk", v8.fileName)
        assertEquals(
            "https://github.com/farfarfun-read/funread-app/releases/download/v1.2.14/funread_app_1.2.14_arm64-v8a.apk",
            v8.downloadUrl
        )
        assertEquals(
            "https://github.com/farfarfun-read/funread-app/releases/tag/v1.2.14",
            v8.releasePageUrl
        )

        val universal = buildFallbackUpdateInfo("1.2.14", listOf("x86_64"))
        assertEquals("funread_app_1.2.14_universal.apk", universal.fileName)
    }

    @Test
    fun releaseInfo_extractsVersionFromApkName() {
        val info = AppReleaseInfo(
            appVariant = AppVariant.OFFICIAL,
            createdAt = 0L,
            note = "Release notes",
            name = "funread_app_1.1.0.apk",
            downloadUrl = "https://example.com/funread_app_1.1.0.apk",
            assetUrl = "https://api.example.com/asset/1",
            tagName = "v1.1.0"
        )
        assertEquals("1.1.0", info.versionName)
    }

    @Test
    fun releaseInfo_fallsBackToTagNameWhenApkNameHasNoVersionSegment() {
        val info = AppReleaseInfo(
            appVariant = AppVariant.OFFICIAL,
            createdAt = 0L,
            note = "",
            name = "funread.apk",
            downloadUrl = "https://example.com/funread.apk",
            assetUrl = "https://api.example.com/asset/2",
            tagName = "v1.2.3"
        )
        assertEquals("1.2.3", info.versionName)
    }

    @Test
    fun apkSelectionMatchesOriginalForMissingMetadataAndBetaVariants() {
        val assets = buildList {
            for (name in listOf("x.apk", "releaseA.APK", "雪_release.apk", "Release", "x.zip")) {
                for (state in listOf(null, "", "　", "UPLOADED", "draft")) {
                    for (mime in listOf(null, "APPLICATION/vnd.android.package-archive", "text/plain")) {
                        for (url in listOf("", "　", "https://example.org/雪")) {
                            add(Asset(apkUrl = url, state = state, name = name, contentType = mime))
                        }
                    }
                }
            }
        }
        for (beta in listOf(true, false)) {
            assertEquals(originalVariants(assets, beta), releaseVariants(assets, beta))
        }
    }

    @Test
    fun githubRelease_allowsNullBodyAndOctetStreamApkAndLongAssetId() {
        val release = GithubRelease(
            assets = listOf(
                Asset(
                    apkUrl = "https://example.com/funread_app_1.1.0.apk",
                    contentType = "application/octet-stream",
                    createdAt = "2026-11-29T00:00:00Z",
                    downloadCount = 0,
                    id = 3_000_000_000L,
                    name = "funread_app_1.1.0.apk",
                    state = "uploaded",
                    url = "https://api.example.com/asset/1"
                )
            ),
            body = null,
            tagName = "v1.1.0",
            isPreRelease = false
        )
        val parsed = release.gitReleaseToAppReleaseInfo()
        assertEquals(1, parsed.size)
        assertEquals("1.1.0", parsed[0].versionName)
        assertEquals("", parsed[0].note)
        assertEquals(AppVariant.OFFICIAL, parsed[0].appVariant)
    }

    @Test
    fun selectBestReleaseForAbis_prefersDeviceAbiThenUniversal() {
        val v8 = AppReleaseInfo(
            AppVariant.OFFICIAL, 1L, "", "funread_app_1.2.0_arm64-v8a.apk",
            "https://example.com/v8.apk", "u1", "v1.2.0"
        )
        val v7 = AppReleaseInfo(
            AppVariant.OFFICIAL, 1L, "", "funread_app_1.2.0_armeabi-v7a.apk",
            "https://example.com/v7.apk", "u2", "v1.2.0"
        )
        val universal = AppReleaseInfo(
            AppVariant.OFFICIAL, 1L, "", "funread_app_1.2.0_universal.apk",
            "https://example.com/u.apk", "u3", "v1.2.0"
        )
        val all = listOf(universal, v7, v8)

        assertEquals("1.2.0", v8.versionName)
        assertEquals("arm64-v8a", v8.abi)
        assertEquals("armeabi-v7a", v7.abi)
        assertEquals("universal", universal.abi)

        assertEquals(v8, selectBestReleaseForAbis(all, listOf("arm64-v8a", "armeabi-v7a")))
        assertEquals(v7, selectBestReleaseForAbis(all, listOf("armeabi-v7a")))
        assertEquals(universal, selectBestReleaseForAbis(all, listOf("x86_64", "x86")))
    }
}
