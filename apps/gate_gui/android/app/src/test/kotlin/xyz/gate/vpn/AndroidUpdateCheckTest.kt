package xyz.gate.vpn

import java.io.IOException
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Test

class AndroidUpdateCheckTest {
    private val name = "gate-1.0.60-android-arm64-v8a.apk"
    private val sha = "2252a4c591da2b50f9df03c187cfa1d8a04d2adee2efb363108cdba944e48ba0"

    private fun manifest(downloadUrl: String): String =
        """
        {
          "available": true,
          "version": "1.0.60",
          "release_url": "https://dl.903333.xyz/notes/1.0.60",
          "package": {
            "name": "$name",
            "download_url": "$downloadUrl",
            "size": 20888116,
            "sha256": "$sha",
            "platform": "android",
            "variant": "arm64-v8a"
          }
        }
        """.trimIndent()

    @Test
    fun mirrorReleaseAssetIsAccepted() {
        val mirror = "https://github.com/skykov/gate-dist/releases/download/v1.0.60/$name"
        val result = AndroidMaintenance.parseUpdateResult(manifest(mirror))
        assertEquals(true, result["available"])
        val updatePackage = result["package"] as Map<*, *>?
        assertNotNull(updatePackage)
        assertEquals(mirror, updatePackage!!["download_url"])
    }

    @Test
    fun selfHostedAssetIsStillAccepted() {
        val result =
            AndroidMaintenance.parseUpdateResult(
                manifest("https://dl.903333.xyz/files/$name"),
            )
        assertNotNull(result["package"])
    }

    @Test
    fun currentVersionNeedsNoPackage() {
        val result =
            AndroidMaintenance.parseUpdateResult(
                """{"available":false,"version":"","release_url":"","package":null}""",
            )
        assertEquals(false, result["available"])
        assertNull(result["package"])
    }

    @Test(expected = IOException::class)
    fun foreignDownloadHostIsRejected() {
        AndroidMaintenance.parseUpdateResult(
            manifest("https://attacker.invalid/files/$name"),
        )
    }

    @Test(expected = IOException::class)
    fun mirrorUrlForAnotherVersionIsRejected() {
        AndroidMaintenance.parseUpdateResult(
            manifest("https://github.com/skykov/gate-dist/releases/download/v1.0.59/$name"),
        )
    }
}
