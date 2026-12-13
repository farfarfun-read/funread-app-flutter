package com.script.rhino

import androidx.collection.LruCache

class ClassNameMatcher(classNames: List<String>) {

    private val protectedNames = classNames.toHashSet()
    private val matchCache = LruCache<String, Boolean>(256)

    fun match(className: String): Boolean {
        matchCache[className]?.let {
            return it
        }
        val match = matchInternal(className)
        matchCache.put(className, match)
        return match
    }

    private fun matchInternal(className: String): Boolean {
        if (protectedNames.contains(className)) {
            return true
        }
        for (i in className.indices) {
            val ch = className[i]
            if (ch == '.' || ch == '$') {
                if (protectedNames.contains(className.substring(0, i))) {
                    return true
                }
            }
        }
        return false
    }

}
