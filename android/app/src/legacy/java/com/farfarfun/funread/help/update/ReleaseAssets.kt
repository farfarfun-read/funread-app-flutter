package com.farfarfun.funread.help.update

internal fun redirectTag(raw: String) = parseRedirectTagJvm(raw)

internal fun releaseVariants(assets: List<Asset>, beta: Boolean) = originalVariants(assets, beta)
