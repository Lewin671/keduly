package io.github.lewin671.keduly.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringArrayResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.lewin671.keduly.R
import io.github.lewin671.keduly.api.Habit
import io.github.lewin671.keduly.api.HabitOccurrence
import io.github.lewin671.keduly.api.Project
import io.github.lewin671.keduly.core.Times
import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

private class HabitsPageData(val habits: List<Habit>, val records: List<HabitOccurrence>)

@Composable
private fun habitColor(project: Project?): Color = if (project != null) K.project(project.color) else K.purple

@Composable
fun HabitsScreen() {
    val app = LocalApp.current
    val f = LocalFmt.current
    val nav = LocalNav.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val busy by app.busy.collectAsStateWithLifecycle()
    var weekOffset by rememberSaveable { mutableIntStateOf(0) }
    var showPaused by rememberSaveable { mutableStateOf(false) }

    val endDay = f.today.plusDays(weekOffset * 7L)
    val startDay = endDay.minusDays(6)
    val days = remember(startDay) { (0..6).map { startDay.plusDays(it.toLong()) } }

    val page = usePage("habits", startDay, endDay) { api ->
        coroutineScope {
            val h = async { api.habits() }
            val r = async { api.habitOccurrences(startDay.toString(), endDay.toString(), plan = true) }
            HabitsPageData(h.await(), r.await())
        }
    }

    val remindersEnabled = remember(page.data, weekOffset) { HabitNotifications.reconcile(context) }
    val habits = page.data?.habits.orEmpty()

    Screen(
        stringResource(R.string.habit_heading),
        grouped = true,
        actions = {
            if (habits.isNotEmpty()) {
                WeekCapsule(
                    label = if (weekOffset == 0) stringResource(R.string.habit_last_7d) else shortRange(startDay, endDay),
                    canNext = weekOffset < 0,
                    onPrev = { weekOffset -= 1 },
                    onReset = { weekOffset = 0 },
                    onNext = { if (weekOffset < 0) weekOffset += 1 },
                )
            }
        },
    ) {
        PageBody(page) { data ->
            if (data.habits.isEmpty()) {
                Blank(stringResource(R.string.habit_empty_title), stringResource(R.string.habit_empty_tip))
                return@PageBody
            }

            val active = data.habits.filter { !it.paused }
            val paused = data.habits.filter { it.paused }
            val activeIds = active.mapTo(HashSet()) { it.id }
            val lookup = remember(data.records) { data.records.associateBy { "${it.habitId}|${it.planDate}" } }
            val relevant = data.records.filter { it.habitId in activeIds && it.status != "future" }
            val doneCount = relevant.count { it.status == "done" }
            val skipCount = relevant.count { it.status == "skipped" }
            val needsReminderNotice = !remindersEnabled && active.any { it.reminderMinutes != null }

            Scroll {
                if (active.isNotEmpty()) {
                    Text(
                        stringResource(R.string.habit_summary_7d, doneCount, relevant.size) +
                            if (skipCount > 0) stringResource(R.string.habit_summary_skip, skipCount) else "",
                        fontSize = 15.sp,
                        color = K.label2,
                        modifier = Modifier.padding(top = 2.dp, bottom = 14.dp),
                    )
                }

                if (needsReminderNotice) {
                    Group(Modifier.padding(bottom = 14.dp)) {
                        Row(
                            Modifier.fillMaxWidth().clickable { nav.go("settings") }.padding(horizontal = 14.dp, vertical = 11.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Icon(KIcons.Bell, null, tint = K.label2, modifier = Modifier.size(18.dp))
                            Spacer(Modifier.width(10.dp))
                            Text(
                                stringResource(R.string.habit_remind_banner),
                                fontSize = 14.sp,
                                lineHeight = 19.sp,
                                color = K.label,
                                maxLines = 2,
                                overflow = TextOverflow.Ellipsis,
                                modifier = Modifier.weight(1f),
                            )
                            Spacer(Modifier.width(8.dp))
                            Text(stringResource(R.string.habit_to_settings), fontSize = 14.sp, fontWeight = FontWeight.Medium, color = K.tint)
                        }
                    }
                }

                if (active.isNotEmpty()) {
                    Group {
                        active.forEachIndexed { index, habit ->
                            HabitCardRow(
                                habit = habit,
                                days = days,
                                lookup = lookup,
                                last = index == active.lastIndex,
                                onEdit = { app.sheet.value = Sheet.HabitRule(habit) },
                                onSelect = { occ ->
                                    if (occ.status == "open" && occ.planDate == f.today.toString()) {
                                        if (!busy) app.act { api -> api.recordHabit(occ.habitId, occ.date, buildJsonObject { put("status", "done") }) }
                                    } else {
                                        app.sheet.value = Sheet.HabitOcc(occ.habitId, occ.date, occ)
                                    }
                                },
                            )
                        }
                    }
                }

                if (paused.isNotEmpty()) {
                    Group(Modifier.padding(top = 16.dp)) {
                        Row(
                            Modifier.fillMaxWidth().heightIn(min = 48.dp).clickable { showPaused = !showPaused }.padding(horizontal = 16.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Text(
                                stringResource(R.string.habit_paused_count, paused.size),
                                fontSize = 15.sp,
                                fontWeight = FontWeight.Medium,
                                color = K.label2,
                                modifier = Modifier.weight(1f),
                            )
                            Icon(
                                KIcons.Right,
                                null,
                                tint = K.label3,
                                modifier = Modifier.size(14.dp).rotate(if (showPaused) 90f else 0f),
                            )
                        }
                        if (showPaused) {
                            paused.forEach { habit ->
                                PausedHabitRow(
                                    habit = habit,
                                    enabled = !busy,
                                    onEdit = { app.sheet.value = Sheet.HabitRule(habit) },
                                    onResume = {
                                        scope.launch {
                                            app.act { api ->
                                                api.saveHabit(
                                                    habit.id,
                                                    buildJsonObject {
                                                        put("version", habit.version)
                                                        put("paused", false)
                                                    },
                                                )
                                            }
                                        }
                                    },
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun WeekCapsule(label: String, canNext: Boolean, onPrev: () -> Unit, onReset: () -> Unit, onNext: () -> Unit) {
    Box(Modifier.padding(end = 8.dp).height(48.dp), contentAlignment = Alignment.Center) {
        Box(Modifier.matchParentSize().padding(vertical = 8.dp).clip(CircleShape).background(K.fill))
        Row(verticalAlignment = Alignment.CenterVertically) {
            Box(
                Modifier.size(48.dp).clip(CircleShape).clickable(role = Role.Button, onClick = onPrev),
                contentAlignment = Alignment.Center,
            ) {
                Icon(KIcons.Left, stringResource(R.string.habit_prev_week), tint = K.label, modifier = Modifier.size(14.dp))
            }
            Box(
                Modifier.height(48.dp).clip(CircleShape).clickable(role = Role.Button, onClick = onReset).padding(horizontal = 4.dp),
                contentAlignment = Alignment.Center,
            ) {
                Text(label, fontSize = 13.sp, fontWeight = FontWeight.Medium, color = K.label)
            }
            Box(
                Modifier.size(48.dp).clip(CircleShape).clickable(enabled = canNext, role = Role.Button, onClick = onNext),
                contentAlignment = Alignment.Center,
            ) {
                Icon(KIcons.Right, stringResource(R.string.habit_next_week), tint = if (canNext) K.label else K.label3, modifier = Modifier.size(14.dp))
            }
        }
    }
}

@Composable
private fun HabitCardRow(
    habit: Habit,
    days: List<LocalDate>,
    lookup: Map<String, HabitOccurrence>,
    last: Boolean,
    onEdit: () -> Unit,
    onSelect: (HabitOccurrence) -> Unit,
) {
    val f = LocalFmt.current
    val project = projectOf(habit.projectId)
    val accent = habitColor(project)

    Column(
        Modifier.fillMaxWidth().then(if (last) Modifier else Modifier.hairline(K.sep, start = 16.dp)).padding(horizontal = 16.dp, vertical = 14.dp),
    ) {
        Row(
            Modifier.fillMaxWidth().heightIn(min = 48.dp).clickable(onClick = onEdit),
            verticalAlignment = Alignment.Top,
        ) {
            Dot(accent, 9.dp, Modifier.padding(top = 6.dp))
            Spacer(Modifier.width(10.dp))
            Column(Modifier.weight(1f)) {
                Text(
                    habit.title,
                    fontSize = 16.sp,
                    lineHeight = 21.sp,
                    fontWeight = FontWeight.Medium,
                    color = K.label,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
                Row(Modifier.padding(top = 2.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text(
                        habitSummary(habit),
                        fontSize = 13.sp,
                        lineHeight = 18.sp,
                        color = K.label2,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f, fill = false),
                    )
                    if (habit.reminderMinutes != null) {
                        Spacer(Modifier.width(5.dp))
                        Icon(KIcons.Bell, stringResource(R.string.habit_reminder), tint = K.label2, modifier = Modifier.size(12.dp))
                    }
                }
            }
            Spacer(Modifier.width(8.dp))
            Icon(KIcons.Right, null, tint = K.label3, modifier = Modifier.padding(top = 5.dp).size(13.dp))
        }

        Spacer(Modifier.height(10.dp))
        Row(Modifier.fillMaxWidth()) {
            for (day in days) {
                val isToday = day == f.today
                val occ = lookup["${habit.id}|$day"]
                val cellMod = if (occ != null) {
                    val desc = "${habit.title} ${f.dayLabel(day)} ${statusLabel(occ.status)}"
                    Modifier.weight(1f).heightIn(min = 48.dp).clip(RoundedCornerShape(10.dp))
                        .clickable(role = Role.Button) { onSelect(occ) }
                        .semantics { contentDescription = desc }
                } else {
                    Modifier.weight(1f).heightIn(min = 48.dp)
                }
                Column(cellMod, horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
                    Text(
                        f.weekdayLetter(day),
                        fontSize = 11.sp,
                        fontWeight = if (isToday) FontWeight.SemiBold else FontWeight.Normal,
                        color = if (isToday) K.red else K.label3,
                    )
                    Spacer(Modifier.height(5.dp))
                    if (occ != null) {
                        HabitCircle(occ.status, accent, isToday)
                    } else {
                        Box(Modifier.size(26.dp), contentAlignment = Alignment.Center) {
                            Dot(K.label3.copy(alpha = 0.45f), 4.dp)
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun HabitCircle(status: String, color: Color, isToday: Boolean) {
    val label2 = K.label2
    val label3 = K.label3
    val fill = K.fill
    Canvas(Modifier.size(26.dp)) {
        val r = size.minDimension / 2f
        when (status) {
            "done" -> {
                drawCircle(color, r)
                val u = size.width / 26f
                drawLine(Color.White, Offset(7.8f * u, 13.2f * u), Offset(11.3f * u, 16.7f * u), 2.1f * u, StrokeCap.Round)
                drawLine(Color.White, Offset(11.3f * u, 16.7f * u), Offset(18.2f * u, 9.6f * u), 2.1f * u, StrokeCap.Round)
            }
            "skipped" -> {
                val w = 1.4.dp.toPx()
                drawCircle(label3, r - w / 2f, style = Stroke(w, pathEffect = PathEffect.dashPathEffect(floatArrayOf(3.dp.toPx(), 2.5.dp.toPx()))))
                val u = size.width / 26f
                drawLine(label2, Offset(8.5f * u, 13f * u), Offset(17.5f * u, 13f * u), 1.7f * u, StrokeCap.Round)
            }
            "missed" -> {
                val w = 1.2.dp.toPx()
                drawCircle(fill, r)
                drawCircle(label3.copy(alpha = 0.6f), r - w / 2f, style = Stroke(w))
            }
            "future" -> {
                val w = 1.2.dp.toPx()
                drawCircle(label3.copy(alpha = 0.45f), r - w / 2f, style = Stroke(w))
            }
            else -> { // open
                val w = 1.6.dp.toPx()
                if (isToday) drawCircle(color.copy(alpha = 0.12f), r)
                drawCircle(color.copy(alpha = if (isToday) 0.9f else 0.65f), r - w / 2f, style = Stroke(w))
            }
        }
    }
}

@Composable
private fun PausedHabitRow(habit: Habit, enabled: Boolean, onEdit: () -> Unit, onResume: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().drawBehindTopLine(K.sep, 16.dp).padding(horizontal = 16.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f).clickable(onClick = onEdit)) {
            Text(habit.title, fontSize = 15.sp, fontWeight = FontWeight.Medium, color = K.label2, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(habitSummary(habit), fontSize = 12.sp, color = K.label3, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        Spacer(Modifier.width(10.dp))
        Box(
            Modifier.clip(CircleShape).background(K.fill).clickable(enabled = enabled, role = Role.Button, onClick = onResume)
                .padding(horizontal = 12.dp, vertical = 6.dp),
        ) {
            Text(stringResource(R.string.habit_resume), fontSize = 13.sp, fontWeight = FontWeight.Medium, color = K.tint)
        }
    }
}

@Composable
fun HabitOccurrenceRows(rows: List<HabitOccurrence>, showProject: Boolean = true) {
    if (rows.isEmpty()) return
    val app = LocalApp.current
    val f = LocalFmt.current
    val busy by app.busy.collectAsStateWithLifecycle()

    Column(Modifier.layoutBleed(PagePad)) {
        rows.forEachIndexed { index, o ->
            val project = projectOf(o.projectId)
            val color = habitColor(project)
            val isDone = o.status == "done"
            val isSkipped = o.status == "skipped"
            val isFuture = o.status == "future"
            val last = index == rows.lastIndex
            val checkLabel = stringResource(R.string.item_complete, o.title)

            Row(
                Modifier.fillMaxWidth().clickable { app.sheet.value = Sheet.HabitOcc(o.habitId, o.date, o) }
                    .padding(start = 7.dp, end = PagePad),
            ) {
                Box(
                    Modifier.size(48.dp).clip(CircleShape)
                        .clickable(enabled = !busy && !isFuture, role = Role.Checkbox) {
                            app.act { api ->
                                api.recordHabit(o.habitId, o.date, buildJsonObject { put("status", if (isDone) "open" else "done") })
                            }
                        }
                        .alpha(if (isFuture) 0.38f else 1f)
                        .semantics { contentDescription = checkLabel },
                    contentAlignment = Alignment.Center,
                ) {
                    CheckMark(done = isDone, color = color, skipped = isSkipped)
                }

                Column(Modifier.weight(1f).then(if (last) Modifier else Modifier.hairline(K.sep)).padding(vertical = 10.dp)) {
                    Row {
                        Text(
                            o.title,
                            fontSize = 17.sp,
                            lineHeight = 22.sp,
                            maxLines = 2,
                            overflow = TextOverflow.Ellipsis,
                            color = if (isDone || isSkipped) K.label2 else K.label,
                            textDecoration = if (isDone) TextDecoration.LineThrough else null,
                            modifier = Modifier.weight(1f),
                        )
                        val clock = occurrenceClock(o, f)
                        if (clock != null) {
                            Text(clock, fontSize = 13.sp, color = K.label2, maxLines = 1, modifier = Modifier.padding(start = 10.dp, top = 2.dp))
                        }
                    }

                    Row(Modifier.padding(top = 2.dp), verticalAlignment = Alignment.CenterVertically) {
                        Icon(KIcons.Repeat, null, tint = K.label2, modifier = Modifier.size(12.dp))
                        if (showProject && project != null) {
                            Text(" · ", fontSize = 13.sp, color = K.label3)
                            Text(
                                project.name, fontSize = 13.sp, color = K.label2, maxLines = 1,
                                overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f, fill = false),
                            )
                        }
                        if (o.durationMinutes > 0) {
                            Text(" · ", fontSize = 13.sp, color = K.label3)
                            Text(f.dur(o.durationMinutes), fontSize = 13.sp, color = K.label2, maxLines = 1)
                        }
                        if (o.status == "skipped" || o.status == "missed" || o.status == "future") {
                            Text(" · ", fontSize = 13.sp, color = K.label3)
                            Text(statusLabel(o.status), fontSize = 13.sp, color = K.label2, maxLines = 1)
                        }
                    }
                }
            }
        }
    }
}

@Composable
fun HabitRuleSheet(habit: Habit?, close: () -> Unit) {
    val app = LocalApp.current
    val f = LocalFmt.current
    val scope = rememberCoroutineScope()
    val busy by app.busy.collectAsStateWithLifecycle()

    var title by rememberSaveable(habit?.id) { mutableStateOf(habit?.title.orEmpty()) }
    var notes by rememberSaveable(habit?.id) { mutableStateOf(habit?.notes.orEmpty()) }
    var days by remember(habit?.id) { mutableStateOf(habit?.weekdays?.sorted() ?: listOf(1, 2, 3, 4, 5, 6, 7)) }
    var hasTime by rememberSaveable(habit?.id) { mutableStateOf(!habit?.time.isNullOrBlank()) }
    var clock by remember(habit?.id) {
        mutableStateOf(habit?.time?.takeIf { it.isNotBlank() }?.let { runCatching { Times.time(it) }.getOrNull() } ?: LocalTime.of(8, 0))
    }
    var duration by rememberSaveable(habit?.id) { mutableIntStateOf(habit?.durationMinutes ?: 0) }
    var nextDay by rememberSaveable(habit?.id) { mutableStateOf(habit?.dayOffset == 1) }
    var reminder by rememberSaveable(habit?.id) { mutableStateOf(habit?.reminderMinutes) }
    var projectId by rememberSaveable(habit?.id) { mutableStateOf(habit?.projectId) }
    var error by remember { mutableStateOf<String?>(null) }
    var dialog by remember { mutableStateOf("") }

    val project = projectOf(projectId)
    val canSave = title.isNotBlank() && days.isNotEmpty() && !busy
    val durationChoices = remember(duration) {
        (listOf(0, 15, 30, 45, 60) + duration).distinct().sorted()
    }

    val submit = {
        if (canSave) {
            scope.launch {
                val payload = buildHabitBody(
                    habit = habit,
                    title = title.trim(),
                    notes = notes.trim(),
                    projectId = projectId,
                    days = days.sorted(),
                    time = if (hasTime) Times.hhmm(clock) else "",
                    duration = if (hasTime) duration else 0,
                    nextDay = hasTime && nextDay,
                    reminder = if (hasTime) reminder else null,
                )
                when (val outcome = app.attempt { it.saveHabit(habit?.id, payload) }) {
                    is Outcome.Done -> close()
                    is Outcome.Refused -> error = outcome.message
                    Outcome.Failed -> Unit
                }
            }
        }
        Unit
    }

    SheetBar(
        stringResource(if (habit == null) R.string.habit_new else R.string.habit_rules),
        stringResource(R.string.save),
        enabled = canSave,
        onCancel = close,
        onAction = submit,
    )

    Group(Modifier.padding(top = 8.dp), cell = K.sheetCell) {
        Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp)) {
            PlainField(
                title,
                { title = it; error = null },
                stringResource(R.string.habit_placeholder),
                TextStyle(fontSize = 20.sp, lineHeight = 26.sp, fontWeight = FontWeight.SemiBold),
                Modifier.fillMaxWidth(),
            )
            Box(Modifier.padding(vertical = 8.dp).fillMaxWidth().height(0.5.dp).background(K.sep))
            PlainField(
                notes,
                { notes = it },
                stringResource(R.string.habit_notes_placeholder),
                TextStyle(fontSize = 15.sp, lineHeight = 21.sp, color = K.label2),
                Modifier.fillMaxWidth(),
            )
        }
    }

    Text(
        stringResource(R.string.habit_repeat),
        fontSize = 13.sp,
        color = K.label2,
        modifier = Modifier.padding(start = 4.dp, top = 16.dp, bottom = 8.dp),
    )
    val letters = stringArrayResource(R.array.weekday_letter)
    Row(Modifier.fillMaxWidth()) {
        for (d in 1..7) {
            val selected = d in days
            Box(Modifier.weight(1f), contentAlignment = Alignment.Center) {
                Box(
                    Modifier.size(36.dp).clip(CircleShape)
                        .background(if (selected) K.tintFill else K.sheetCell)
                        .then(if (selected) Modifier else Modifier.border(0.75.dp, K.sep, CircleShape))
                        .clickable(role = Role.Checkbox) {
                            days = if (selected) {
                                if (days.size > 1) days.filter { it != d } else days
                            } else {
                                (days + d).sorted()
                            }
                        },
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        letters[d - 1],
                        fontSize = 15.sp,
                        fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
                        color = if (selected) Color.White else K.label,
                    )
                }
            }
        }
    }

    Group(Modifier.padding(top = 16.dp), cell = K.sheetCell) {
        GroupRow(
            stringResource(R.string.habit_set_time),
            last = !hasTime,
            trailing = {
                Switch(
                    hasTime,
                    { hasTime = it },
                    colors = SwitchDefaults.colors(checkedTrackColor = K.green, checkedThumbColor = Color.White),
                )
            },
        )
        if (hasTime) {
            GroupRow(stringResource(R.string.habit_time), Times.hhmm(clock)) { dialog = "time" }
            GroupRow(
                stringResource(R.string.habit_duration),
                if (duration == 0) stringResource(R.string.habit_point_in_time) else f.dur(duration),
            ) { dialog = "duration" }
            GroupRow(
                stringResource(R.string.habit_nextDay),
                trailing = {
                    Switch(
                        nextDay,
                        { nextDay = it },
                        colors = SwitchDefaults.colors(checkedTrackColor = K.green, checkedThumbColor = Color.White),
                    )
                },
            )
            GroupRow(
                stringResource(R.string.habit_reminder),
                reminderLabel(reminder),
                last = true,
            ) { dialog = "reminder" }
        }
    }

    Group(Modifier.padding(top = 14.dp), cell = K.sheetCell) {
        GroupRow(
            stringResource(R.string.field_project),
            project?.name ?: stringResource(R.string.project_none),
            last = true,
            valueDot = project?.let { K.project(it.color) },
            leading = { RowIcon(KIcons.Folder, K.label2, 21.dp) },
        ) { dialog = "project" }
    }

    Text(
        stringResource(if (habit == null) R.string.habit_startsToday else R.string.habit_tomorrow),
        fontSize = 13.sp,
        lineHeight = 18.sp,
        color = K.label2,
        modifier = Modifier.padding(start = 4.dp, top = 10.dp, end = 4.dp),
    )
    FormError(error)

    if (habit != null) {
        Group(Modifier.padding(top = 16.dp), cell = K.sheetCell) {
            Box(
                Modifier.fillMaxWidth().heightIn(min = 48.dp)
                    .clickable(enabled = !busy, role = Role.Button) {
                        scope.launch {
                            val outcome = app.attempt { api ->
                                api.saveHabit(
                                    habit.id,
                                    buildJsonObject {
                                        put("version", habit.version)
                                        put("paused", !habit.paused)
                                    },
                                )
                            }
                            when (outcome) {
                                is Outcome.Done -> close()
                                is Outcome.Refused -> error = outcome.message
                                Outcome.Failed -> Unit
                            }
                        }
                    },
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    stringResource(if (habit.paused) R.string.habit_resume_habit else R.string.habit_pause_habit),
                    fontSize = 17.sp,
                    fontWeight = FontWeight.Medium,
                    color = if (habit.paused) K.tint else K.orange,
                )
            }
        }
    }

    when (dialog) {
        "time" -> TimeDialog(clock, { dialog = "" }) { clock = it; dialog = "" }
        "duration" -> ChoiceDialog(stringResource(R.string.habit_duration), { dialog = "" }) {
            for (mins in durationChoices) {
                val label = if (mins == 0) stringResource(R.string.habit_point_in_time) else f.dur(mins)
                ChoiceRow(label, duration == mins) { duration = mins; dialog = "" }
            }
        }
        "reminder" -> ChoiceDialog(stringResource(R.string.habit_reminder), { dialog = "" }) {
            for (mins in listOf<Int?>(null, 0, 5, 15, 30)) {
                ChoiceRow(reminderLabel(mins), reminder == mins) { reminder = mins; dialog = "" }
            }
        }
        "project" -> ProjectDialog(projectId, stringResource(R.string.project_none), { dialog = "" }) { projectId = it; dialog = "" }
    }
}

@Composable
fun HabitOccSheet(sheet: Sheet.HabitOcc, close: () -> Unit) {
    val app = LocalApp.current
    val f = LocalFmt.current
    val scope = rememberCoroutineScope()
    val busy by app.busy.collectAsStateWithLifecycle()

    val page = usePage("habit-occ/${sheet.habitId}/${sheet.date}", sheet.habitId, sheet.date) { api ->
        api.habitOccurrences(sheet.date, sheet.date).firstOrNull { it.habitId == sheet.habitId }
    }
    val occ = page.data ?: sheet.initial
    if (occ == null) {
        Box(Modifier.fillMaxWidth().height(160.dp), contentAlignment = Alignment.Center) {
            if (page.loading) CircularProgressIndicator(Modifier.size(28.dp), color = K.label3, strokeWidth = 2.5.dp)
            else Text(stringResource(R.string.habit_loadFailed), fontSize = 15.sp, color = K.label2)
        }
        return
    }

    val project = projectOf(occ.projectId)
    val accent = habitColor(project)
    val isDone = occ.status == "done"
    val isSkipped = occ.status == "skipped"
    val isFuture = occ.status == "future"

    val initialScheduled = remember(occ.scheduledAt, occ.planDate, occ.time) {
        occ.scheduledAt?.let { f.wall(it).toLocalDateTime() } ?: run {
            val d = runCatching { Times.date(occ.planDate) }.getOrDefault(f.today)
            val t = occ.time.takeIf { it.isNotBlank() }?.let { runCatching { Times.time(it) }.getOrNull() } ?: LocalTime.of(9, 0)
            d.atTime(t)
        }
    }
    val initialActual = remember(occ.completedAt) {
        occ.completedAt?.let { f.wall(it).toLocalDateTime() } ?: Instant.ofEpochMilli(app.serverNow()).atZone(f.zone).toLocalDateTime()
    }

    var moveDay by remember(occ.idKey()) { mutableStateOf(initialScheduled.toLocalDate()) }
    var moveTime by remember(occ.idKey()) { mutableStateOf(initialScheduled.toLocalTime()) }
    var actualDay by remember(occ.idKey()) { mutableStateOf(initialActual.toLocalDate()) }
    var actualTime by remember(occ.idKey()) { mutableStateOf(initialActual.toLocalTime()) }
    var picker by remember { mutableStateOf("") }
    var error by remember { mutableStateOf<String?>(null) }

    fun submit(body: JsonObject) {
        if (busy) return
        scope.launch {
            when (val outcome = app.attempt { it.recordHabit(occ.habitId, occ.date, body) }) {
                is Outcome.Done -> close()
                is Outcome.Refused -> error = outcome.message
                Outcome.Failed -> Unit
            }
        }
    }

    Box(Modifier.fillMaxWidth().height(48.dp)) {
        TextButton(onClick = close, modifier = Modifier.align(Alignment.CenterEnd)) {
            Text(stringResource(R.string.done), fontSize = 17.sp, fontWeight = FontWeight.SemiBold, color = K.tint)
        }
    }

    Row(verticalAlignment = Alignment.Top) {
        Box(
            Modifier.size(48.dp).clip(CircleShape)
                .clickable(enabled = !busy && !isFuture, role = Role.Checkbox) {
                    submit(buildJsonObject { put("status", if (isDone) "open" else "done") })
                }
                .alpha(if (isFuture) 0.38f else 1f),
            contentAlignment = Alignment.Center,
        ) {
            CheckMark(done = isDone, color = accent, skipped = isSkipped)
        }
        Column(Modifier.weight(1f).padding(top = 8.dp, end = 4.dp)) {
            Text(occ.title, fontSize = 22.sp, lineHeight = 28.sp, fontWeight = FontWeight.Bold, color = K.label)
            val meta = buildList {
                if (project != null) add(project.name)
                runCatching { Times.date(occ.planDate) }.getOrNull()?.let { add(f.dayLabel(it)) }
                occurrenceClock(occ, f)?.let { add(it) }
                if (occ.durationMinutes > 0) add(f.dur(occ.durationMinutes))
                add(statusLabel(occ.status))
            }.joinToString(" · ")
            Text(meta, fontSize = 14.sp, lineHeight = 20.sp, color = K.label2, modifier = Modifier.padding(top = 3.dp))
        }
    }

    Row(Modifier.padding(top = 16.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        if (isDone) {
            PillButton(stringResource(R.string.habit_undo_done), Modifier.weight(1f), enabled = !busy, height = 44.dp) {
                submit(buildJsonObject { put("status", "open") })
            }
        } else if (isSkipped) {
            PillButton(stringResource(R.string.habit_undo_skip), Modifier.weight(1f), enabled = !busy, height = 44.dp) {
                submit(buildJsonObject { put("status", "open") })
            }
            PillButton(stringResource(R.string.habit_mark_done), Modifier.weight(1f), primary = true, enabled = !busy && !isFuture, height = 44.dp) {
                submit(buildJsonObject { put("status", "done") })
            }
        } else {
            PillButton(stringResource(R.string.habit_skip), Modifier.weight(1f), enabled = !busy && !isFuture, height = 44.dp) {
                submit(buildJsonObject { put("status", "skipped") })
            }
            PillButton(stringResource(R.string.habit_mark_done), Modifier.weight(1f), primary = true, enabled = !busy && !isFuture, height = 44.dp) {
                submit(buildJsonObject { put("status", "done") })
            }
        }
    }

    Group(Modifier.padding(top = 16.dp), cell = K.sheetCell) {
        GroupRow(
            stringResource(R.string.habit_move),
            "${f.dayLabel(moveDay)} ${Times.hhmm(moveTime)}",
            last = isFuture,
            leading = { RowIcon(KIcons.Calendar, K.label2, 21.dp) },
        ) { picker = "moveDay" }
        if (!isFuture) {
            GroupRow(
                stringResource(R.string.habit_actual),
                "${f.dayLabel(actualDay)} ${Times.hhmm(actualTime)}",
                last = true,
                leading = { RowIcon(KIcons.Clock, K.label2, 21.dp) },
            ) { picker = "actualDay" }
        }
    }

    Group(Modifier.padding(top = 14.dp), cell = K.sheetCell) {
        GroupRow(
            stringResource(R.string.habit_edit_rules),
            last = true,
            leading = { RowIcon(KIcons.Repeat, K.purple, 21.dp) },
        ) {
            scope.launch {
                val match = runCatching { app.api.habits().firstOrNull { it.id == occ.habitId } }.getOrNull()
                if (match != null) app.sheet.value = Sheet.HabitRule(match)
            }
        }
    }

    FormError(error)

    when (picker) {
        "moveDay" -> DayPickerDialog(moveDay, { picker = "" }) { moveDay = it; picker = "moveTime" }
        "moveTime" -> TimeDialog(moveTime, { picker = "" }) {
            moveTime = it
            picker = ""
            submit(buildJsonObject { put("scheduled_at", Times.utc(moveDay, it, f.zone)) })
        }
        "actualDay" -> DayPickerDialog(actualDay, { picker = "" }) { actualDay = it; picker = "actualTime" }
        "actualTime" -> TimeDialog(actualTime, { picker = "" }) {
            actualTime = it
            picker = ""
            submit(buildJsonObject {
                put("status", "done")
                put("completed_at", Times.utc(actualDay, it, f.zone))
            })
        }
    }
}

private fun HabitOccurrence.idKey(): String = "$habitId|$date"

private fun buildHabitBody(
    habit: Habit?,
    title: String,
    notes: String,
    projectId: String?,
    days: List<Int>,
    time: String,
    duration: Int,
    nextDay: Boolean,
    reminder: Int?,
): JsonObject = buildJsonObject {
    put("title", title)
    put("notes", notes)
    put("project_id", if (projectId.isNullOrEmpty()) JsonNull else JsonPrimitive(projectId))
    put("weekdays", JsonArray(days.map { JsonPrimitive(it) }))
    put("time", time)
    put("duration_minutes", duration)
    put("day_offset", if (nextDay) 1 else 0)
    put("reminder_minutes", reminder?.let { JsonPrimitive(it) } ?: JsonNull)
    habit?.let { put("version", it.version) }
}

private fun shortRange(start: LocalDate, end: LocalDate): String =
    if (start.monthValue == end.monthValue) "${start.monthValue}/${start.dayOfMonth}–${end.dayOfMonth}"
    else "${start.monthValue}/${start.dayOfMonth}–${end.monthValue}/${end.dayOfMonth}"

private fun occurrenceClock(o: HabitOccurrence, f: Fmt): String? {
    if (o.scheduledAt != null) {
        val hhmm = f.hhmm(o.scheduledAt)
        return if (o.dayOffset == 1) "次日 $hhmm" else hhmm
    }
    if (o.time.isBlank()) return null
    return if (o.dayOffset == 1) "次日 ${o.time}" else o.time
}

@Composable
private fun habitSummary(habit: Habit): String {
    val f = LocalFmt.current
    val parts = buildList {
        add(weekdaysLabel(habit.weekdays))
        if (habit.time.isNotBlank()) add(if (habit.dayOffset == 1) "次日 ${habit.time}" else habit.time)
        else add(stringResource(R.string.habit_untimed_short))
        if (habit.durationMinutes > 0) add(f.dur(habit.durationMinutes))
    }
    return parts.joinToString(" · ")
}

@Composable
private fun weekdaysLabel(days: List<Int>): String {
    val sorted = days.distinct().sorted()
    if (sorted == listOf(1, 2, 3, 4, 5, 6, 7)) return stringResource(R.string.habit_every_day)
    if (sorted == listOf(1, 2, 3, 4, 5)) return stringResource(R.string.habit_weekdays_short)
    if (sorted == listOf(6, 7)) return stringResource(R.string.habit_weekends_short)
    val letters = stringArrayResource(R.array.weekday_letter)
    return "周" + sorted.filter { it in 1..7 }.joinToString("·") { letters[it - 1] }
}

@Composable
private fun statusLabel(status: String): String = stringResource(
    when (status) {
        "done" -> R.string.habit_done
        "skipped" -> R.string.habit_skipped
        "missed" -> R.string.habit_missed
        "future" -> R.string.habit_future
        else -> R.string.habit_open
    },
)

@Composable
private fun reminderLabel(minutes: Int?): String = when (minutes) {
    null -> stringResource(R.string.habit_noReminder)
    0 -> stringResource(R.string.habit_on_time)
    else -> stringResource(R.string.habit_minutes_before_fmt, minutes)
}

private fun Modifier.drawBehindTopLine(color: Color, start: androidx.compose.ui.unit.Dp): Modifier =
    drawBehind {
        drawLine(color, Offset(start.toPx(), 0.25.dp.toPx()), Offset(size.width, 0.25.dp.toPx()), 0.5.dp.toPx())
    }
