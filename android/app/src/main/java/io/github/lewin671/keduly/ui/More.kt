// The two pushed pages reached from the bell and the gear: activity and settings.
package io.github.lewin671.keduly.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.lewin671.keduly.R
import io.github.lewin671.keduly.api.Activity
import io.github.lewin671.keduly.api.Actor
import io.github.lewin671.keduly.api.MePatch
import io.github.lewin671.keduly.api.Opt
import io.github.lewin671.keduly.api.Suggestion
import io.github.lewin671.keduly.core.Times
import java.time.LocalTime
import kotlinx.coroutines.launch
import kotlinx.serialization.json.jsonPrimitive
import android.Manifest
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.text.format.Formatter
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.ui.platform.LocalContext
import io.github.lewin671.keduly.update.UpdateState
import io.github.lewin671.keduly.update.Updater
import io.github.lewin671.keduly.update.release

/* ---------- activity ---------- */

private class ActivityData(val pending: List<Suggestion>, val recent: List<Activity>, val more: Boolean)

private val ActorGrey = Color(0xFF8E8E93)

/** The user's own actor icon is grey; an agent's keeps its colour. */
@Composable
private fun ActorIcon(actor: Actor) {
    val (icon, bg) = when (actor.kind) {
        "user" -> KIcons.Person to ActorGrey
        "agent" -> KIcons.Term to K.indigo
        "caldav" -> KIcons.Phone to ActorGrey
        else -> KIcons.Gear to ActorGrey
    }
    Box(
        Modifier.size(28.dp).clip(RoundedCornerShape(7.dp)).background(bg),
        contentAlignment = Alignment.Center,
    ) { Icon(icon, null, tint = Color.White, modifier = Modifier.size(16.dp)) }
}

@Composable
private fun suggestionDescription(s: Suggestion): String {
    val f = LocalFmt.current
    val eventStart = s.event?.get("start")?.let { runCatching { f.slotLabel(it.jsonPrimitive.content) }.getOrNull() }
    val slot = s.start?.let(f::slotLabel) ?: eventStart
    return when (s.kind) {
        "schedule_item" -> stringResource(R.string.suggest_plan_schedule, slot.orEmpty())
        "create_item" -> if (slot != null) stringResource(R.string.suggest_plan_create_item_at, slot) else stringResource(R.string.suggest_plan_create_item)
        "create_event" -> stringResource(R.string.suggest_plan_create_event, slot.orEmpty())
        "move_event" -> if (eventStart != null && slot != null) stringResource(R.string.suggest_plan_move_from, eventStart, slot) else stringResource(R.string.suggest_plan_move, slot.orEmpty())
        else -> ""
    }
}

@Composable
fun ActivityScreen() {
    val app = LocalApp.current
    val f = LocalFmt.current
    val busy by app.busy.collectAsStateWithLifecycle()
    var limit by rememberSaveable { mutableIntStateOf(20) }
    val page = usePage("activity", limit) { api ->
        val pending = api.suggestions()
        val recent = api.activityUpTo(limit)
        ActivityData(pending, recent.activities, recent.nextCursor != null)
    }
    Screen(stringResource(R.string.activity_title)) {
        PageBody(page) { data ->
            if (data.pending.isEmpty() && data.recent.isEmpty()) {
                Blank(stringResource(R.string.activity_empty), stringResource(R.string.activity_empty_tip))
                return@PageBody
            }
            val deletions = data.pending.filter { it.kind.startsWith("delete") }
            val plans = data.pending.filter { !it.kind.startsWith("delete") }
            val waiting = deletions + plans
            Scroll {
                if (waiting.isNotEmpty()) {
                    Sec(
                        stringResource(R.string.activity_todo),
                        if (plans.size <= 1) waiting.size.toString() else "",
                        first = true,
                        action = if (plans.size > 1) ({
                            TextButton(enabled = !busy, onClick = {
                                app.act { api ->
                                    if (deletions.isEmpty()) api.acceptAllSuggestions()
                                    else for (plan in plans) api.acceptSuggestion(plan.id)
                                }
                            }) { Text(stringResource(R.string.activity_accept_all), fontSize = 15.sp, color = K.tint) }
                        }) else null,
                    )
                    waiting.forEachIndexed { k, suggestion ->
                        val delete = suggestion.kind.startsWith("delete")
                        val subtitle = listOfNotNull(
                            if (delete) null else suggestionDescription(suggestion).takeIf { it.isNotBlank() },
                            if (delete) suggestion.actor.name else null,
                            suggestion.reason.takeIf { it.isNotBlank() },
                        ).joinToString(" · ")
                        Row(
                            Modifier.fillMaxWidth().then(if (k == waiting.lastIndex) Modifier else Modifier.hairline(K.sep)).padding(vertical = 10.dp),
                            verticalAlignment = Alignment.Top,
                        ) {
                            Box(Modifier.padding(top = 2.dp)) { ActorIcon(suggestion.actor) }
                            Spacer(Modifier.width(12.dp))
                            Column(Modifier.weight(1f)) {
                                Text(
                                    if (delete) stringResource(R.string.activity_wants_delete, suggestion.title) else suggestion.title,
                                    fontSize = 17.sp, lineHeight = 22.sp,
                                )
                                if (subtitle.isNotBlank()) Text(subtitle, fontSize = 13.sp, lineHeight = 18.sp, color = K.label2, modifier = Modifier.padding(top = 2.dp))
                                Row(Modifier.padding(top = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                    PillButton(stringResource(R.string.suggest_reject), Modifier.weight(1f), enabled = !busy, height = 40.dp) { app.act { it.rejectSuggestion(suggestion.id) } }
                                    PillButton(stringResource(if (delete) R.string.activity_allow else R.string.suggest_accept), Modifier.weight(1f), primary = true, enabled = !busy, height = 40.dp) {
                                        app.act { it.acceptSuggestion(suggestion.id) }
                                    }
                                }
                            }
                        }
                    }
                }
                if (data.recent.isNotEmpty()) Sec(stringResource(R.string.activity_recent), first = waiting.isEmpty())
                data.recent.forEachIndexed { k, entry ->
                    Row(Modifier.fillMaxWidth().then(if (k == data.recent.lastIndex) Modifier else Modifier.hairline(K.sep)).padding(vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                        ActorIcon(entry.actor)
                        Spacer(Modifier.width(12.dp))
                        Column(Modifier.weight(1f)) {
                            Text(entry.summary, fontSize = 17.sp, lineHeight = 22.sp, color = if (entry.undone) K.label2 else K.label, textDecoration = if (entry.undone) TextDecoration.LineThrough else null)
                            val sub = listOfNotNull(
                                "${if (entry.actor.kind == "user") stringResource(R.string.activity_you) else entry.actor.name} · ${f.stamp(entry.createdAt)}",
                                entry.reason?.takeIf { it.isNotBlank() },
                            ).joinToString(" · ")
                            Text(sub, fontSize = 13.sp, lineHeight = 18.sp, color = K.label2, modifier = Modifier.padding(top = 2.dp))
                        }
                        // Each change can be undone, and an undone one applied again.
                        if (entry.undone) {
                            Column(horizontalAlignment = Alignment.CenterHorizontally) {
                                Text(stringResource(R.string.activity_undone), fontSize = 13.sp, color = K.label2)
                                TextButton(enabled = !busy, onClick = { app.act { it.redoActivity(entry.id) } }) { Text(stringResource(R.string.activity_redo), fontSize = 15.sp, color = K.tint) }
                            }
                        }
                        else if (entry.undoable) TextButton(enabled = !busy, onClick = { app.act { it.undoActivity(entry.id) } }) { Text(stringResource(R.string.activity_undo), fontSize = 15.sp, color = K.tint) }
                    }
                }
                if (data.more) MoreLink(stringResource(R.string.activity_older), inset = false) { limit += 40 }
            }
        }
    }
}

/* ---------- settings ---------- */

/** Edits one value of the account. The server's refusal shows under the field. */
@Composable
private fun ValueDialog(title: String, initial: String, number: Boolean, suffix: String = "", onDismiss: () -> Unit, patch: (String) -> MePatch?) {
    val app = LocalApp.current
    val scope = rememberCoroutineScope()
    val busy by app.busy.collectAsStateWithLifecycle()
    // The value starts selected, so typing replaces it.
    var field by remember { mutableStateOf(TextFieldValue(initial, TextRange(0, initial.length))) }
    var error by remember { mutableStateOf<String?>(null) }
    val body = patch(field.text.trim())
    val focus = remember { FocusRequester() }
    LaunchedEffect(Unit) { focus.requestFocus() }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(title) },
        text = {
            Column {
                OutlinedTextField(
                    field, { value -> field = if (number) value.copy(text = value.text.filter(Char::isDigit).take(3)) else value; error = null },
                    Modifier.fillMaxWidth().focusRequester(focus), singleLine = true, colors = fieldColors(),
                    suffix = if (suffix.isEmpty()) null else ({ Text(suffix) }),
                    keyboardOptions = KeyboardOptions(keyboardType = if (number) KeyboardType.Number else KeyboardType.Text),
                )
                FormError(error)
            }
        },
        confirmButton = {
            TextButton(enabled = body != null && !busy, onClick = {
                scope.launch {
                    when (val outcome = app.attempt { it.updateMe(body!!) }) {
                        is Outcome.Done -> onDismiss()
                        is Outcome.Refused -> error = outcome.message
                        Outcome.Failed -> Unit
                    }
                }
            }) { Text(stringResource(R.string.save)) }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(R.string.cancel)) } },
    )
}

@Composable
fun SettingsScreen() {
    val app = LocalApp.current
    val nav = LocalNav.current
    val boot by app.boot.collectAsStateWithLifecycle()
    val busy by app.busy.collectAsStateWithLifecycle()
    val user = boot?.user ?: return
    val context = LocalContext.current
    var dialog by remember { mutableStateOf("") }
    var remindersEnabled by remember { mutableStateOf(HabitNotifications.reconcile(context)) }
    var permissionDenied by remember { mutableStateOf(HabitNotifications.denied(context)) }
    val requestNotify = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        HabitNotifications.setEnabled(context, granted)
        remindersEnabled = granted
        permissionDenied = !granted
        if (granted) app.syncHabitNotifications()
    }
    val minutes = stringResource(R.string.focus_settings_minutes)
    Screen(stringResource(R.string.settings_title), grouped = true) {
        Scroll {
            GroupHeader(stringResource(R.string.account_title))
            Group {
                GroupRow(stringResource(R.string.account_name), user.name, leading = { RowIcon(KIcons.Person, K.blue) }) { dialog = "name" }
                GroupRow(stringResource(R.string.account_email), user.email, leading = { RowIcon(KIcons.Tray, K.blue) })
                GroupRow(stringResource(R.string.account_timezone), user.timezone, leading = { RowIcon(KIcons.Clock, K.blue) })
                GroupRow(stringResource(R.string.approve_title), last = true, leading = { RowIcon(KIcons.Check, K.blue) }) { nav.go("approve") }
            }
            GroupNote(stringResource(R.string.account_timezone_note))
            GroupHeader(stringResource(R.string.account_hours))
            Group {
                GroupRow(stringResource(R.string.account_work_start), user.workStart, leading = { RowIcon(KIcons.Calendar, K.orange) }) { dialog = "workStart" }
                GroupRow(stringResource(R.string.account_work_end), user.workEnd, last = true, leading = { RowIcon(KIcons.Calendar, K.orange) }) { dialog = "workEnd" }
            }
            GroupHeader(stringResource(R.string.mode_focus))
            Group {
                GroupRow(stringResource(R.string.focus_settings_tomato), stringResource(R.string.dur_minutes, user.focusMinutes), leading = { Tomato(size = 21.dp) }) { dialog = "focus" }
                GroupRow(stringResource(R.string.focus_settings_rest), stringResource(R.string.dur_minutes, user.restMinutes), leading = { RowIcon(KIcons.Timer, K.green) }) { dialog = "rest" }
                GroupRow(stringResource(R.string.focus_settings_long_rest), stringResource(R.string.dur_minutes, user.longRestMinutes), leading = { RowIcon(KIcons.Timer, K.green) }) { dialog = "longRest" }
                GroupRow(stringResource(R.string.focus_settings_round), stringResource(R.string.stats_count, user.roundSize), last = true, leading = { RowIcon(KIcons.Grid, K.green) }) { dialog = "round" }
            }
            GroupNote(stringResource(R.string.focus_settings_footer))
            GroupHeader(stringResource(R.string.habit_heading))
            Group {
                val hasExactSetting = Build.VERSION.SDK_INT >= 31
                GroupRow(
                    stringResource(R.string.habit_reminders), last = !hasExactSetting,
                    leading = { RowIcon(KIcons.Repeat, K.purple) },
                    trailing = {
                        Switch(
                            remindersEnabled,
                            { on ->
                                if (!on) {
                                    HabitNotifications.setEnabled(context, false)
                                    remindersEnabled = false
                                } else if (Build.VERSION.SDK_INT >= 33 && !HabitNotifications.permitted(context)) {
                                    HabitNotifications.markRequested(context)
                                    requestNotify.launch(Manifest.permission.POST_NOTIFICATIONS)
                                } else {
                                    HabitNotifications.setEnabled(context, true)
                                    remindersEnabled = HabitNotifications.reconcile(context)
                                    permissionDenied = HabitNotifications.denied(context)
                                    if (remindersEnabled) app.syncHabitNotifications()
                                }
                            },
                            colors = SwitchDefaults.colors(checkedTrackColor = K.green, checkedThumbColor = androidx.compose.ui.graphics.Color.White),
                        )
                    },
                )
                if (hasExactSetting) {
                    GroupRow(
                        stringResource(R.string.habit_exactSettings), last = true,
                        leading = { RowIcon(KIcons.Bell, K.label2) },
                    ) {
                        context.startActivity(Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, Uri.parse("package:${context.packageName}")))
                    }
                }
            }
            GroupNote(stringResource(if (permissionDenied) R.string.habit_permissionDenied else R.string.habit_androidLimit))
            UpdateGroup()
            GroupHeader(stringResource(R.string.auth_server))
            Group {
                GroupRow(app.store.server.orEmpty().substringAfter("://"), last = true, leading = { RowIcon(KIcons.Layers, K.teal) })
            }
            Group(Modifier.padding(top = 22.dp)) {
                GroupRow(stringResource(R.string.account_sign_out), last = true, labelColor = K.red, chevron = false, enabled = !busy) { dialog = "signOut" }
            }
        }
    }
    val close = { dialog = "" }
    fun range(text: String, range: IntRange): Int? = text.toIntOrNull()?.takeIf { it in range }
    when (dialog) {
        "name" -> ValueDialog(stringResource(R.string.account_name), user.name, number = false, onDismiss = close) { if (it.isEmpty()) null else MePatch(name = Opt.Put(it)) }
        "focus" -> ValueDialog(stringResource(R.string.focus_settings_tomato), user.focusMinutes.toString(), true, minutes, close) { text -> range(text, 1..180)?.let { MePatch(focusMinutes = Opt.Put(it)) } }
        "rest" -> ValueDialog(stringResource(R.string.focus_settings_rest), user.restMinutes.toString(), true, minutes, close) { text -> range(text, 1..60)?.let { MePatch(restMinutes = Opt.Put(it)) } }
        "longRest" -> ValueDialog(stringResource(R.string.focus_settings_long_rest), user.longRestMinutes.toString(), true, minutes, close) { text -> range(text, 1..120)?.let { MePatch(longRestMinutes = Opt.Put(it)) } }
        "round" -> ValueDialog(stringResource(R.string.focus_settings_round), user.roundSize.toString(), true, onDismiss = close) { text -> range(text, 2..12)?.let { MePatch(roundSize = Opt.Put(it)) } }
        "workStart" -> TimeDialog(runCatching { Times.time(user.workStart) }.getOrDefault(LocalTime.of(9, 0)), close) { close(); app.act { api -> api.updateMe(MePatch(workStart = Opt.Put(Times.hhmm(it)))) } }
        "workEnd" -> TimeDialog(runCatching { Times.time(user.workEnd) }.getOrDefault(LocalTime.of(18, 0)), close) { close(); app.act { api -> api.updateMe(MePatch(workEnd = Opt.Put(Times.hhmm(it)))) } }
        "signOut" -> AlertDialog(
            onDismissRequest = close,
            title = { Text(stringResource(R.string.account_sign_out_ask)) },
            text = { Text(user.email) },
            confirmButton = { TextButton(onClick = { close(); app.signOut() }) { Text(stringResource(R.string.account_sign_out), color = K.red, fontWeight = FontWeight.SemiBold) } },
            dismissButton = { TextButton(onClick = close) { Text(stringResource(R.string.cancel)) } },
        )
    }
}

/* ---------- update ---------- */

/**
 * The installed version and, in a release build, the update from GitHub: what a look found,
 * the download, and the hand-off to the system's installer.
 */
@Composable
private fun UpdateGroup() {
    val context = LocalContext.current
    val state by Updater.state.collectAsStateWithLifecycle()
    val failed by Updater.checkFailed.collectAsStateWithLifecycle()
    val installed = remember { context.packageManager.getPackageInfo(context.packageName, 0).versionName.orEmpty() }
    val enabled = remember { Updater.enabled(context) }
    var ask by remember { mutableStateOf(false) }
    var permission by remember { mutableStateOf(false) }
    val installer = rememberLauncherForActivityResult(ActivityResultContracts.StartActivityForResult()) {}
    // Back from the system's settings with the permission given, the install goes on.
    val settings = rememberLauncherForActivityResult(ActivityResultContracts.StartActivityForResult()) {
        val ready = Updater.state.value
        if (ready is UpdateState.Ready && Updater.canInstall(context)) installer.launch(Updater.installIntent(context, ready.file))
    }
    fun install(ready: UpdateState.Ready) {
        if (Updater.canInstall(context)) installer.launch(Updater.installIntent(context, ready.file)) else permission = true
    }
    // A download the user started goes to the installer as soon as it is verified.
    var waiting by remember { mutableStateOf(false) }
    LaunchedEffect(state) {
        val ready = state
        if (waiting && ready is UpdateState.Ready) {
            waiting = false
            install(ready)
        }
    }

    GroupHeader(stringResource(R.string.update_app))
    Group {
        GroupRow(stringResource(R.string.update_version), installed, last = !enabled, chevron = false, leading = { RowIcon(KIcons.Layers, K.indigo) })
        if (enabled) {
            val value = when (val s = state) {
                UpdateState.Checking -> stringResource(R.string.update_checking)
                UpdateState.Latest -> stringResource(R.string.update_latest)
                is UpdateState.Available -> stringResource(R.string.update_available, s.release.version)
                is UpdateState.Downloading -> stringResource(R.string.update_downloading, (s.done * 100 / s.release.size).toInt())
                is UpdateState.Ready -> stringResource(R.string.update_ready)
                is UpdateState.Failed -> stringResource(R.string.update_failed)
                UpdateState.Unknown -> if (failed) stringResource(R.string.update_check_failed) else ""
            }
            val offered = state.release != null && state !is UpdateState.Downloading
            GroupRow(
                stringResource(R.string.update_check), value, last = true,
                valueColor = if (offered) K.tint else K.label2,
                valueDot = if (state is UpdateState.Available) K.red else null,
                enabled = state !is UpdateState.Checking && state !is UpdateState.Downloading,
                leading = { RowIcon(KIcons.Down, K.blue) },
            ) {
                when (val s = state) {
                    is UpdateState.Available -> ask = true
                    is UpdateState.Failed -> { waiting = true; Updater.download(context) }
                    is UpdateState.Ready -> install(s)
                    else -> Updater.check(context, manual = true)
                }
            }
        }
    }
    if (enabled) GroupNote(stringResource(R.string.update_note))

    val offer = state.release
    if (ask && offer != null) AlertDialog(
        onDismissRequest = { ask = false },
        title = { Text(stringResource(R.string.update_dialog_title, offer.version)) },
        text = {
            Column {
                Text(stringResource(R.string.update_dialog_body, Formatter.formatShortFileSize(context, offer.size)))
                if (offer.notes.isNotEmpty()) Text(offer.notes, fontSize = 13.sp, lineHeight = 18.sp, color = K.label2, modifier = Modifier.padding(top = 10.dp))
            }
        },
        confirmButton = { TextButton(onClick = { ask = false; waiting = true; Updater.download(context) }) { Text(stringResource(R.string.update_download), fontWeight = FontWeight.SemiBold) } },
        dismissButton = { TextButton(onClick = { ask = false }) { Text(stringResource(R.string.update_later)) } },
    )
    if (permission) AlertDialog(
        onDismissRequest = { permission = false },
        title = { Text(stringResource(R.string.update_permission_title)) },
        text = { Text(stringResource(R.string.update_permission_body)) },
        confirmButton = { TextButton(onClick = { permission = false; settings.launch(Updater.permissionIntent(context)) }) { Text(stringResource(R.string.update_open_settings), fontWeight = FontWeight.SemiBold) } },
        dismissButton = { TextButton(onClick = { permission = false }) { Text(stringResource(R.string.cancel)) } },
    )
}
