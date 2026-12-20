package io.github.lewin671.keduly.core

import io.github.lewin671.keduly.api.normalizeServer
import java.net.URI

/** What a scanned QR code holds, as far as signing this phone in goes. */
sealed interface SignInLink {
    /** A sign-in code from a signed-in device: [server] is the origin it came from. */
    data class Code(val server: String, val code: String) : SignInLink
    /** An approval link: meant for a device that is already signed in, not this one. */
    data object Approval : SignInLink
    data object NotALink : SignInLink
}

private val CODE = Regex("""^(https?://[^\s/#?]+)/?#signin=([A-Za-z0-9_-]{1,200})$""")
private val APPROVAL = Regex("""^https?://\S*#approve=[a-z0-9]{16}$""")

/**
 * Reads the QR code that Settings → 在其他设备登录… shows in the web app, `{origin}/#signin={code}`.
 * The code is a temporary password: it is only sent to the origin the link names, and only after the
 * person confirms the account it signs in to.
 */
fun parseSignInLink(text: String): SignInLink {
    val trimmed = text.trim()
    if (APPROVAL.matches(trimmed)) return SignInLink.Approval
    val match = CODE.matchEntire(trimmed) ?: return SignInLink.NotALink
    val origin = runCatching { URI(match.groupValues[1]) }.getOrNull() ?: return SignInLink.NotALink
    if (origin.host.isNullOrEmpty() || origin.userInfo != null) return SignInLink.NotALink
    val server = normalizeServer(match.groupValues[1]) ?: return SignInLink.NotALink
    return SignInLink.Code(server, match.groupValues[2])
}
