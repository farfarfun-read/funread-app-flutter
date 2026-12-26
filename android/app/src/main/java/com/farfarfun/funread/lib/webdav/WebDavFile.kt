package com.farfarfun.funread.lib.webdav

/**
 * webDavFile
 */
@Suppress("unused")
class WebDavFile(
    urlStr: String,
    authorization: Authorization,
    val displayName: String,
    val urlName: String,
    val size: Long,
    val isDir: Boolean,
    val lastModify: Long
) : WebDav(urlStr, authorization)
