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

private val DEBUG_SUFFIX_REGEX = Regex("(?i)[._-]?debug$")

private fun normalizeVersionCore(raw: String): String {
    return raw.trim()
        .removePrefix("v")
        .removePrefix("V")
        .replace(DEBUG_SUFFIX_REGEX, "")
        .trim()
}

private fun isDateStampVersion(version: String): Boolean {
    val parts = normalizeVersionCore(version).split(".")
    if (parts.size != 3) return false
    val major = parts[0].toLongOrNull() ?: return false
    val year = parts[1].toLongOrNull() ?: return false
    val mdh = parts[2]
    return major == 1L && year in 20L..99L && mdh.length == 6 && mdh.all { it.isDigit() }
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
