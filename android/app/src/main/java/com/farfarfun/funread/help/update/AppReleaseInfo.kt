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
    val versionName = checkNotNull(NativeCore.releaseName(tagName.toCharArray(), name.toCharArray())).concatToString()
    val abi = NativeCore.releaseAbi(name.toCharArray())
}

fun selectBestReleaseForAbis(
    releases: List<AppReleaseInfo>,
    supportedAbis: List<String>
): AppReleaseInfo? {
    if (releases.isEmpty()) return null
    val assets = Array(releases.size) { releases[it].abi.orEmpty() }
    return releases[NativeCore.releaseIndex(assets, supportedAbis.toTypedArray())]
}

fun selectPreferredAbi(supportedAbis: List<String>): String =
    checkNotNull(NativeCore.preferredAbi(supportedAbis.toTypedArray()))

fun compareVersionNames(a: String, b: String): Int =
    NativeCore.releaseVersion(a.toCharArray(), b.toCharArray(), false).also { check(it != Int.MIN_VALUE) }

fun isNewerReleaseVersion(remoteVersion: String, localVersion: String): Boolean =
    when (NativeCore.releaseVersion(remoteVersion.toCharArray(), localVersion.toCharArray(), true)) {
        0 -> false
        1 -> true
        else -> error("版本比较失败")
    }

/**
 * Extract the release tag from a GitHub `/releases/latest` 302 `Location` header
 * (e.g. `https://github.com/farfarfun-read/funread-app/releases/tag/v1.2.14` -> `v1.2.14`).
 */
fun parseReleaseTagFromRedirectLocation(location: String?): String? {
    val raw = location?.trim()?.takeIf { it.isNotBlank() } ?: return null
    return redirectTag(raw)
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

@Keep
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
        val variants = releaseVariants(list, isPreRelease)
        return list.mapIndexedNotNull { index, asset ->
            val variant = variants[index] ?: return@mapIndexedNotNull null
            asset.assetToAppReleaseInfo(variant, body.orEmpty(), tagName.orEmpty(), htmlUrl.orEmpty())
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
    fun assetToAppReleaseInfo(
        appVariant: AppVariant,
        note: String,
        tagName: String = "",
        htmlUrl: String = ""
    ): AppReleaseInfo {
        val timestamp: Long = createdAt
            ?.let { runCatching { Instant.parse(it).toEpochMilli() }.getOrNull() }
            ?: 0L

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
