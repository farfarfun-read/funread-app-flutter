package com.farfarfun.funread.help.update

import com.farfarfun.funread.api.renderJson
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.utils.GSON

internal fun redirectTag(raw: String): String? =
    checkNotNull(NativeCore.redirectTag(raw.toCharArray())).concatToString().ifEmpty { null }

internal fun officialReleases(releases: List<AppReleaseInfo>): List<AppReleaseInfo> {
    val order = NativeCore.officialReleaseOrder(
        Array(releases.size) { releases[it].appVariant.name },
        LongArray(releases.size) { releases[it].createdAt }
    )
    return checkNotNull(order).map { releases[it] }
}

internal fun releaseVariants(assets: List<Asset>, beta: Boolean): List<AppVariant?> {
    val json = renderJson(NativeCore.RELEASE_ASSETS, listOf(beta, assets))
    val variants = GSON.fromJson(json, Array<AppVariant>::class.java)
    check(variants.size == assets.size)
    return variants.asList()
}
