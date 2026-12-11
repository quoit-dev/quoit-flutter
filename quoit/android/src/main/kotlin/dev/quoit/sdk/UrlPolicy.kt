package dev.quoit.sdk

import java.net.URI

/** Which links the SDK opens (ADR-0014 build links): https with a host, nothing else. */
object UrlPolicy {
    private const val MAX_LENGTH = 500

    fun isOpenable(url: String?): Boolean {
        if (url == null || url.length > MAX_LENGTH || url.any { it.isWhitespace() }) return false
        return try {
            val uri = URI(url)
            uri.scheme == "https" && !uri.host.isNullOrEmpty() && uri.userInfo == null
        } catch (_: Exception) {
            false
        }
    }
}
