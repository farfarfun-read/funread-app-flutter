package com.farfarfun.funread.help.update

import androidx.annotation.Keep
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.exception.NoStackTraceException
import com.google.gson.annotations.SerializedName
import java.time.Instant

data class AppReleaseInfo(
    val appVariant: AppVariant,
    val createdAt: Long,
    val note: String,
    val name: String,
    val downloadUrl: String,
    val assetUrl: String,
    val tagName: String = "",
    val htmlUrl: String = ""
) {
    val versionName: String = tagName
        .trim()
        .removePrefix("v")
        .removePrefix("V")
        .takeIf { it.isNotBlank() }
        ?: name
            .removeSuffix(".apk")
            .split("_")
            .getOrNull(2)
            ?.takeIf { it.isNotBlank() }
        ?: ""

    val abi: String? = KNOWN_ABIS.firstOrNull { name.contains(it, ignoreCase = true) }

    companion object {
        private val KNOWN_ABIS = listOf(
            "arm64-v8a",
            "armeabi-v7a",
            "x86_64",
            "x86",
            "universal"
        )
    }
}

fun selectBestReleaseForAbis(
    releases: List<AppReleaseInfo>,
    supportedAbis: List<String>
): AppReleaseInfo? {
    if (releases.isEmpty()) return null
    if (NativeCore.available) {
        val assets = Array(releases.size) { releases[it].abi.orEmpty() }
        val index = NativeCore.releaseIndex(assets, supportedAbis.toTypedArray())
        releases.getOrNull(index)?.let { return it }
    }
    return selectBestReleaseForAbisJvm(releases, supportedAbis)
}

internal fun selectBestReleaseForAbisJvm(
    releases: List<AppReleaseInfo>,
    supportedAbis: List<String>
): AppReleaseInfo? {
    for (abi in supportedAbis) {
        releases.firstOrNull { it.abi.equals(abi, ignoreCase = true) }?.let { return it }
    }
    return releases.firstOrNull { it.abi.equals("universal", ignoreCase = true) }
        ?: releases.firstOrNull { it.abi == null }
        ?: releases.firstOrNull()
}

fun selectPreferredAbi(supportedAbis: List<String>): String {
    val known = listOf("arm64-v8a", "armeabi-v7a")
    for (abi in supportedAbis) {
        known.firstOrNull { it.equals(abi, ignoreCase = true) }?.let { return it }
    }
    return "universal"
}

private val DEBUG_SUFFIX_REGEX = Regex("(?i)[._-]?debug$")

/**
 * Normalize a version string by removing leading `v`/`V` and trailing build/debug suffixes.
 */
internal fun normalizeVersionCore(raw: String): String {
    return raw.trim()
        .removePrefix("v")
        .removePrefix("V")
        .replace(DEBUG_SUFFIX_REGEX, "")
        .trim()
}

/**
 * Detect legacy local date-stamp builds produced by Gradle without `-PVERSION_NAME`
 * (format `1.yy.MMddHH`, e.g. `1.26.112912`).
 */
internal fun isDateStampVersion(version: String): Boolean {
    val parts = normalizeVersionCore(version).split(".")
    if (parts.size != 3) return false
    val major = parts[0].toLongOrNull() ?: return false
    val year = parts[1].toLongOrNull() ?: return false
    val mdh = parts[2]
    return major == 1L && year in 20L..99L && mdh.length == 6 && mdh.all { it.isDigit() }
}

fun compareVersionNames(a: String, b: String): Int {
    if (NativeCore.available) {
        val result = NativeCore.releaseVersion(a, b, false)
        if (result != Int.MIN_VALUE) return result
    }
    return compareVersionNamesJvm(a, b)
}

internal fun compareVersionNamesJvm(a: String, b: String): Int {
    val partsA = normalizeVersionCore(a).split(".", "-", "_")
    val partsB = normalizeVersionCore(b).split(".", "-", "_")
    val maxLen = maxOf(partsA.size, partsB.size)
    for (i in 0 until maxLen) {
        val segA = partsA.getOrElse(i) { "0" }
        val segB = partsB.getOrElse(i) { "0" }
        val numA = segA.toLongOrNull()
        val numB = segB.toLongOrNull()
        val cmp = if (numA != null && numB != null) {
            numA.compareTo(numB)
        } else {
            segA.compareTo(segB)
        }
        if (cmp != 0) return cmp
    }
    return 0
}

/**
 * Decide whether [remoteVersion] should be offered as an update over [localVersion].
 *
 * Handles:
 * - Standard SemVer (`1.2.14` > `1.1.0`, `1.10.0` > `1.2.0`)
 * - Debug builds (`1.2.14` > `1.2.14debug`)
 * - Local date-stamp builds (`1.26.112912`) upgrading to real SemVer releases (`1.2.14`)
 */
fun isNewerReleaseVersion(remoteVersion: String, localVersion: String): Boolean {
    if (NativeCore.available) {
        when (NativeCore.releaseVersion(remoteVersion, localVersion, true)) {
            0 -> return false
            1 -> return true
        }
    }
    return isNewerReleaseVersionJvm(remoteVersion, localVersion)
}

internal fun isNewerReleaseVersionJvm(remoteVersion: String, localVersion: String): Boolean {
    val remote = remoteVersion.trim()
    val local = localVersion.trim()
    if (remote.isBlank()) return false
    if (local.isBlank()) return true

    // Legacy local timestamp build (`1.yy.MMddHH`) should always recognize real SemVer releases
    if (isDateStampVersion(local) && !isDateStampVersion(remote)) {
        return true
    }

    val cmp = compareVersionNamesJvm(remote, local)
    if (cmp > 0) return true
    if (cmp == 0 && local.endsWith("debug", ignoreCase = true) && !remote.endsWith("debug", ignoreCase = true)) {
        return true
    }
    return false
}

/**
 * Extract the release tag from a GitHub `/releases/latest` 302 `Location` header
 * (e.g. `https://github.com/farfarfun-read/funread-app/releases/tag/v1.2.14` -> `v1.2.14`).
 */
fun parseReleaseTagFromRedirectLocation(location: String?): String? {
    val raw = location?.trim()?.takeIf { it.isNotBlank() } ?: return null
    if (NativeCore.available) {
        NativeCore.redirectTag(raw.toCharArray())?.let { return if (it.isEmpty()) null else String(it) }
    }
    return parseRedirectTagJvm(raw)
}

internal fun parseRedirectTagJvm(raw: String): String? {
    val path = raw.substringBefore("?").substringBefore("#")
    val segments = path.split("/").filter { it.isNotBlank() }
    val tagIdx = segments.indexOf("tag")
    if (tagIdx < 0 || tagIdx + 1 >= segments.size) return null
    return segments[tagIdx + 1].takeIf { it.isNotBlank() }
}

fun buildFallbackUpdateInfo(
    tagName: String,
    supportedAbis: List<String>,
    repo: String = AppUpdateGitHub.GITHUB_REPO
): AppUpdate.UpdateInfo {
    val cleanVersion = tagName.trim().removePrefix("v").removePrefix("V")
    val normalizedTag = if (tagName.startsWith("v", ignoreCase = true)) tagName else "v$cleanVersion"
    val abi = selectPreferredAbi(supportedAbis)
    val fileName = "funread_app_${cleanVersion}_${abi}.apk"
    val downloadUrl = "https://github.com/$repo/releases/download/$normalizedTag/$fileName"
    val releasePageUrl = "https://github.com/$repo/releases/tag/$normalizedTag"
    val note = buildString {
        append("## FunRead $normalizedTag\n\n")
        append("检测到新版本 **$normalizedTag**（当前架构：`$abi`）。\n\n")
        append("GitHub API 暂时不可用或触发限流，已通过发布页重定向检测到最新版本。可直接点击下方按钮下载安装包，或前往 GitHub 发布页查看完整更新说明。")
    }
    return AppUpdate.UpdateInfo(
        tagName = normalizedTag,
        updateLog = note,
        downloadUrl = downloadUrl,
        fileName = fileName,
        releasePageUrl = releasePageUrl
    )
}

enum class AppVariant {
    OFFICIAL,
    BETA_RELEASEA,
    BETA_RELEASE,
    UNKNOWN;

    fun isBeta(): Boolean {
        return this == BETA_RELEASE || this == BETA_RELEASEA
    }
}

@Keep
data class GithubRelease(
    val assets: List<Asset>? = null,
    val body: String? = null,
    @SerializedName("tag_name")
    val tagName: String? = null,
    @SerializedName("html_url")
    val htmlUrl: String? = null,
    @SerializedName("prerelease")
    val isPreRelease: Boolean = false,
) {
    fun gitReleaseToAppReleaseInfo(): List<AppReleaseInfo> {
        val list = assets ?: throw NoStackTraceException("获取新版本出错：发布资产为空")
        return list
            .filter { it.isValid }
            .map {
                it.assetToAppReleaseInfo(
                    preRelease = isPreRelease,
                    note = body.orEmpty(),
                    tagName = tagName.orEmpty(),
                    htmlUrl = htmlUrl.orEmpty()
                )
            }
    }
}

@Keep
data class Asset(
    @SerializedName("browser_download_url")
    val apkUrl: String = "",
    @SerializedName("content_type")
    val contentType: String? = null,
    @SerializedName("created_at")
    val createdAt: String? = null,
    @SerializedName("download_count")
    val downloadCount: Int = 0,
    val id: Long = 0L,
    val name: String = "",
    val state: String? = null,
    val url: String = ""
) {
    val isValid: Boolean
        get() {
            val uploaded = state.isNullOrBlank() || state.equals("uploaded", ignoreCase = true)
            val isApk = contentType.equals("application/vnd.android.package-archive", ignoreCase = true) ||
                name.endsWith(".apk", ignoreCase = true)
            return uploaded && isApk && apkUrl.isNotBlank()
        }

    fun assetToAppReleaseInfo(
        preRelease: Boolean,
        note: String,
        tagName: String = "",
        htmlUrl: String = ""
    ): AppReleaseInfo {
        val timestamp: Long = createdAt
            ?.let { runCatching { Instant.parse(it).toEpochMilli() }.getOrNull() }
            ?: 0L

        val appVariant = when {
            preRelease && name.contains("releaseA") -> AppVariant.BETA_RELEASEA
            preRelease && name.contains("release") -> AppVariant.BETA_RELEASE
            else -> AppVariant.OFFICIAL
        }

        return AppReleaseInfo(
            appVariant = appVariant,
            createdAt = timestamp,
            note = note,
            name = name,
            downloadUrl = apkUrl,
            assetUrl = url,
            tagName = tagName,
            htmlUrl = htmlUrl
        )
    }
}
