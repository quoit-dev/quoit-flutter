package dev.quoit.sdk

import kotlin.test.Test
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class UrlPolicyTest {
    @Test
    fun opensHttpsLinksWithAHost() {
        assertTrue(UrlPolicy.isOpenable("https://appdistribution.firebase.dev/i/abc"))
        assertTrue(UrlPolicy.isOpenable("https://testflight.apple.com/join/AbC123"))
    }

    @Test
    fun refusesEverythingElse() {
        assertFalse(UrlPolicy.isOpenable(null))
        assertFalse(UrlPolicy.isOpenable("http://example.com/build"))
        assertFalse(UrlPolicy.isOpenable("intent://scan/#Intent;scheme=zxing;end"))
        assertFalse(UrlPolicy.isOpenable("file:///sdcard/app.apk"))
        assertFalse(UrlPolicy.isOpenable("javascript:alert(1)"))
        assertFalse(UrlPolicy.isOpenable("https:///no-host"))
        assertFalse(UrlPolicy.isOpenable("https://user:pass@example.com/"))
        assertFalse(UrlPolicy.isOpenable("https://example.com/a b"))
        assertFalse(UrlPolicy.isOpenable("https://example.com/" + "a".repeat(500)))
    }
}
