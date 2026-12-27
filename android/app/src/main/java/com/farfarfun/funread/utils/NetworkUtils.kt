package com.farfarfun.funread.utils

import com.farfarfun.funread.appCtx
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import cn.hutool.core.lang.Validator
import com.farfarfun.funread.constant.AppLog
import okhttp3.internal.publicsuffix.PublicSuffixDatabase
import java.net.InetAddress
import java.net.NetworkInterface
import java.net.SocketException
import java.net.URL
import java.util.Enumeration

@Suppress("unused", "MemberVisibilityCanBePrivate")
object NetworkUtils {

    /**
     * 判断是否联网
     */
    fun isAvailable(): Boolean {
        val manager = appCtx.requireSystemService<ConnectivityManager>()
        val network = manager.activeNetwork ?: return false
        val capabilities = manager.getNetworkCapabilities(network) ?: return false
        return capabilities.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) ||
            capabilities.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) ||
            capabilities.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) ||
            capabilities.hasTransport(NetworkCapabilities.TRANSPORT_VPN)
    }

    /**
     * 获取绝对地址
     */
    fun getAbsoluteURL(baseURL: String?, relativePath: String): String {
        if (baseURL.isNullOrEmpty()) return relativePath.trim()
        val base = try {
            URL(baseURL.substringBefore(","))
        } catch (e: Exception) {
            e.printOnDebug()
            null
        }
        return getAbsoluteURL(base, relativePath)
    }

    /**
     * 获取绝对地址
     */
    fun getAbsoluteURL(baseURL: URL?, relativePath: String): String {
        val relativePathTrim = relativePath.trim()
        if (baseURL == null) return relativePathTrim
        when (ruleLinkKind(relativePathTrim)) {
            1 -> return relativePathTrim
            2 -> return ""
        }
        return try {
            URL(baseURL, relativePath).toString()
        } catch (e: Exception) {
            AppLog.put("网址拼接出错\n${e.localizedMessage}", e)
            relativePathTrim
        }
    }

    fun getBaseUrl(url: String?): String? = url?.let(::sourceBaseUrl)

    private fun subDomain(base: String): String? = runCatching {
        val host = URL(base).host
        if (isIPAddress(host)) host else PublicSuffixDatabase.get().getEffectiveTldPlusOne(host) ?: host
    }.getOrNull()

    fun getSubDomain(url: String): String {
        val base = getBaseUrl(url) ?: return url
        return subDomain(base) ?: base
    }

    fun getSubDomainOrNull(url: String) = getBaseUrl(url)?.let(::subDomain)

    fun getDomain(url: String): String {
        val baseUrl = getBaseUrl(url) ?: return url
        return kotlin.runCatching {
            URL(baseUrl).host
        }.getOrDefault(baseUrl)
    }

    /**
     * Get local Ip address.
     */
    fun getLocalIPAddress(): List<InetAddress> {
        val enumeration: Enumeration<NetworkInterface>
        try {
            enumeration = NetworkInterface.getNetworkInterfaces()
        } catch (e: SocketException) {
            e.printOnDebug()
            return emptyList()
        }

        val addressList = mutableListOf<InetAddress>()

        while (enumeration.hasMoreElements()) {
            val nif = enumeration.nextElement()
            val addresses = nif.inetAddresses ?: continue
            while (addresses.hasMoreElements()) {
                val address = addresses.nextElement()
                if (!address.isLoopbackAddress && isIPv4Address(address.hostAddress)) {
                    addressList.add(address)
                }
            }
        }
        return addressList
    }

    /**
     * Check if valid IPV4 address.
     *
     * @param input the address string to check for validity.
     * @return True if the input parameter is a valid IPv4 address.
     */
    fun isIPv4Address(input: String?): Boolean {
        return input != null && input.isNotEmpty()
                && input[0] in '1'..'9'
                && input.count { it == '.' } == 3
                && Validator.isIpv4(input)
    }

    /**
     * Check if valid IPV6 address.
     */
    fun isIPv6Address(input: String?): Boolean {
        return input != null && input.contains(":") && Validator.isIpv6(input)
    }

    /**
     * Check if valid IP address.
     */
    fun isIPAddress(input: String?): Boolean {
        return isIPv4Address(input) || isIPv6Address(input)
    }

}
