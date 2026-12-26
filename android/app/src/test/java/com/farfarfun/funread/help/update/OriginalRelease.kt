package com.farfarfun.funread.help.update

internal fun parseRedirectTagJvm(raw: String): String? {
    val path = raw.substringBefore("?").substringBefore("#")
    val segments = path.split("/").filter { it.isNotBlank() }
    val tagIdx = segments.indexOf("tag")
    if (tagIdx < 0 || tagIdx + 1 >= segments.size) return null
    return segments[tagIdx + 1].takeIf { it.isNotBlank() }
}

internal fun originalVariants(assets: List<Asset>, beta: Boolean) = assets.map { asset ->
    with(asset) {
        val uploaded = state.isNullOrBlank() || state.equals("uploaded", ignoreCase = true)
        val apk = contentType.equals("application/vnd.android.package-archive", ignoreCase = true) ||
            name.endsWith(".apk", ignoreCase = true)
        when {
            !uploaded || !apk || apkUrl.isBlank() -> null
            beta && name.contains("releaseA") -> AppVariant.BETA_RELEASEA
            beta && name.contains("release") -> AppVariant.BETA_RELEASE
            else -> AppVariant.OFFICIAL
        }
    }
}
