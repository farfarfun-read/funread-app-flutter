package com.farfarfun.funread.lib.webdav

open class WebDavException(msg: String, val statusCode: Int? = null) : Exception(msg) {

    override fun fillInStackTrace(): Throwable {
        return this
    }

}

class ObjectNotFoundException(msg: String, statusCode: Int) : WebDavException(msg, statusCode)
