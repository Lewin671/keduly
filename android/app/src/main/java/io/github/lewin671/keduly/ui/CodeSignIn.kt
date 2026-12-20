// Signing this phone in with the QR code a signed-in device shows (web app: Settings →
// 在其他设备登录…). Nothing happens on the scan alone: the account is shown and the person confirms.
package io.github.lewin671.keduly.ui

import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import io.github.lewin671.keduly.R
import io.github.lewin671.keduly.api.ApiException
import io.github.lewin671.keduly.api.CodeAccount
import io.github.lewin671.keduly.core.SignInLink
import kotlinx.coroutines.CancellationException
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.launch

@Composable
fun CodeSignIn(link: SignInLink.Code, close: () -> Unit) {
    val app = LocalApp.current
    val host = link.server.substringAfter("://")
    var account by remember { mutableStateOf<CodeAccount?>(null) }
    var gone by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    // The scanned server is only borrowed for the check: leaving without signing in puts back the
    // one the sign-in screen had, so a code from someone else cannot keep this phone pointed at theirs.
    val previous = remember { app.store.server }
    val dismiss = { if (!busy) { app.store.server = previous; close() } }

    LaunchedEffect(link) {
        try {
            app.store.server = link.server
            app.store.cookie = null
            account = app.api.checkLoginCode(link.code)
        } catch (e: CancellationException) {
            throw e
        } catch (e: ApiException) {
            if (e.status == 404) gone = true else error = app.describe(e)
        }
    }

    Dialog(onDismissRequest = dismiss) {
        Surface(shape = MaterialTheme.shapes.extraLarge, color = K.cell) {
            Column(Modifier.padding(24.dp).fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
                Logo(44.dp)
                Spacer(Modifier.height(14.dp))
                if (gone) {
                    Text(stringResource(R.string.signin_gone), fontSize = 22.sp, fontWeight = FontWeight.Bold, color = K.label)
                    Text(stringResource(R.string.signin_gone_lead), fontSize = 15.sp, lineHeight = 21.sp, color = K.label2, textAlign = TextAlign.Center, modifier = Modifier.padding(vertical = 12.dp))
                    PillButton(stringResource(R.string.ok), Modifier.fillMaxWidth(), primary = true, onClick = dismiss)
                    return@Column
                }
                Text(stringResource(R.string.signin_title), fontSize = 22.sp, fontWeight = FontWeight.Bold, color = K.label)
                val found = account
                // The server is named in every state: the code chose it, not the person.
                Text(
                    when {
                        found != null -> stringResource(R.string.signin_lead, host, found.name, found.email)
                        error != null -> host
                        else -> stringResource(R.string.signin_checking, host)
                    },
                    fontSize = 15.sp, lineHeight = 21.sp, color = K.label2, textAlign = TextAlign.Center, modifier = Modifier.padding(vertical = 12.dp).testTag("signin-lead"),
                )
                if (found == null && error == null) CircularProgressIndicator(Modifier.padding(bottom = 12.dp), color = K.tint)
                FormError(error)
                PillButton(stringResource(R.string.auth_login), Modifier.fillMaxWidth().padding(top = 8.dp).testTag("signin-confirm"), primary = true, enabled = found != null && !busy) {
                    busy = true
                    error = null
                    // The code works once: the redeem outlives this dialog (a rotation, say), so a
                    // session the server already handed out is never dropped on the way.
                    app.viewModelScope.launch {
                        try {
                            app.api.redeemLoginCode(link.code)
                            app.finishDeviceSignIn()
                            close()
                        } catch (e: ApiException) {
                            if (e.status == 404) gone = true else error = app.describe(e)
                        } finally {
                            busy = false
                        }
                    }
                }
                TextButton(enabled = !busy, onClick = dismiss, modifier = Modifier.padding(top = 4.dp)) {
                    Text(stringResource(R.string.auth_authorization_cancel), color = K.tint, fontSize = 15.sp)
                }
            }
        }
    }
}
