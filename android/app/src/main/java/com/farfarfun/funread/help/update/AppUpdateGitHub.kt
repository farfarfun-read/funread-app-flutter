package com.farfarfun.funread.help.update

import android.os.Build
import androidx.annotation.Keep
import com.farfarfun.funread.constant.AppConst
import com.farfarfun.funread.exception.NoStackTraceException
import com.farfarfun.funread.help.coroutine.Coroutine
import com.farfarfun.funread.help.http.newCallResponse
import com.farfarfun.funread.help.http.strictOkHttpClient
import com.farfarfun.funread.help.http.text
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.fromJsonObject
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import java.util.concurrent.TimeUnit

@Keep
@Suppress("unused")
object AppUpdateGitHub : AppUpdate.AppUpdateInterface {

    const val GITHUB_REPO = "farfarfun-read/funread-app"
    const val RELEASES_PAGE_URL = "https://github.com/$GITHUB_REPO/releases/latest"
    private const val LATEST_RELEASE_API_URL =
        "https://api.github.com/repos/$GITHUB_REPO/releases/latest"

    private val checkVariant: AppVariant
        get() = AppVariant.OFFICIAL

    /**
     * Client without automatic redirect following, used for the GitHub web
     * `/releases/latest` -> `/releases/tag/vX.Y.Z` fallback (mirrors funclash).
     */
    private val noRedirectClient by lazy {
        strictOkHttpClient.newBuilder()
            .followRedirects(false)
            .followSslRedirects(false)
            .connectTimeout(12, TimeUnit.SECONDS)
            .readTimeout(12, TimeUnit.SECONDS)
            .callTimeout(15, TimeUnit.SECONDS)
            .build()
    }

    private suspend fun fetchLatestReleaseFromApi(): GithubRelease {
        val res = strictOkHttpClient.newCallResponse {
            url(LATEST_RELEASE_API_URL)
            header("Accept", "application/vnd.github+json")
            header("X-GitHub-Api-Version", "2022-11-28")
        }
        val body = res.use {
            if (!it.isSuccessful) {
                throw NoStackTraceException("GitHub API 返回 ${it.code}")
            }
            it.body.text()
        }
        if (body.isBlank()) {
            throw NoStackTraceException("GitHub API 返回内容为空")
        }
        return GSON.fromJsonObject<GithubRelease>(body)
            .getOrElse {
                throw NoStackTraceException("解析版本信息失败: ${it.localizedMessage}")
            }
    }

    /**
     * Fallback when `api.github.com` is rate-limited (HTTP 403, 60 req/hr per IP) or
     * unreachable: follow-disabled GET on `https://github.com/.../releases/latest`
     * returns a 302 `Location` header containing `/releases/tag/vX.Y.Z`.
     */
    private suspend fun fetchLatestTagFromRedirect(): String {
        val res = noRedirectClient.newCallResponse {
            url(RELEASES_PAGE_URL)
        }
        val location = res.use {
            if (it.code >= 400) {
                throw NoStackTraceException("发布页返回 ${it.code}")
            }
            it.header("Location")
        }
        return parseReleaseTagFromRedirectLocation(location)
            ?: throw NoStackTraceException("发布页重定向未包含版本标签")
    }

    override fun check(
        scope: CoroutineScope,
    ): Coroutine<AppUpdate.UpdateInfo> {
        return Coroutine.async(scope) {
            val localVersion = AppConst.appInfo.versionName
            val supportedAbis = Build.SUPPORTED_ABIS.toList()

            val apiError = runCatching {
                val release = fetchLatestReleaseFromApi()
                val remoteTag = release.tagName.orEmpty().trim()
                val assets = runCatching { release.gitReleaseToAppReleaseInfo() }
                    .getOrDefault(emptyList())
                    .filter { it.appVariant == checkVariant }
                    .sortedByDescending { it.createdAt }

                val latestVersion = remoteTag.ifBlank { assets.firstOrNull()?.versionName.orEmpty() }
                if (latestVersion.isBlank()) {
                    throw NoStackTraceException("未检测到有效版本号")
                }

                if (!isNewerReleaseVersion(latestVersion, localVersion)) {
                    val displayLatest = if (latestVersion.startsWith("v", ignoreCase = true)) {
                        latestVersion
                    } else {
                        "v$latestVersion"
                    }
                    throw UpToDateException("已是最新版本（当前 $localVersion，最新 $displayLatest）")
                }

                val best = selectBestReleaseForAbis(assets, supportedAbis)
                if (best != null) {
                    val displayTag = remoteTag.ifBlank { "v${best.versionName}" }
                    return@async AppUpdate.UpdateInfo(
                        tagName = displayTag,
                        updateLog = best.note.ifBlank { "发现新版本 $displayTag" },
                        downloadUrl = best.downloadUrl,
                        fileName = best.name,
                        releasePageUrl = best.htmlUrl.ifBlank { RELEASES_PAGE_URL }
                    )
                }

                // Release exists and is newer, but APK assets were missing or still uploading
                return@async buildFallbackUpdateInfo(
                    tagName = remoteTag.ifBlank { latestVersion },
                    supportedAbis = supportedAbis
                )
            }.exceptionOrNull()

            if (apiError is CancellationException || apiError is UpToDateException) {
                throw apiError
            }

            // Channel 2: GitHub web redirect fallback (no 60/hr API rate limit)
            val redirectResult = runCatching {
                val tag = fetchLatestTagFromRedirect()
                if (!isNewerReleaseVersion(tag, localVersion)) {
                    throw UpToDateException("已是最新版本（当前 $localVersion，最新 $tag）")
                }
                buildFallbackUpdateInfo(tagName = tag, supportedAbis = supportedAbis)
            }

            redirectResult.onSuccess { return@async it }
            val redirectError = redirectResult.exceptionOrNull()
            if (redirectError is CancellationException || redirectError is UpToDateException) {
                throw redirectError
            }

            val reason = apiError?.localizedMessage
                ?: redirectError?.localizedMessage
                ?: "网络连接失败"
            throw NoStackTraceException("检查更新失败，请检查网络或代理（$reason）")
        }.timeout(20000)
    }

    private class UpToDateException(message: String) : NoStackTraceException(message)
}
