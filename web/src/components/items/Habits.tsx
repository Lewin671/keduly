// Habits page (unified 7-day circle strip + inline rule editor) and unified habit occurrence rows.
import { signal } from '@preact/signals';
import type { JSX } from 'preact';
import { useEffect, useState } from 'preact/hooks';
import { getHabits, getOccurrences, recordHabit, saveHabit, type Habit, type Occurrence } from '../../api/habits';
import { t } from '../../i18n';
import { addDays, atLocal, hhmm, mondayIndex, toUtc, wall, ymd } from '../../lib/dates';
import { dayLabel, dur, monthDay } from '../../lib/format';
import { keepComposing } from '../../lib/keys';
import { habitReminderEnabled } from '../../state/habit-reminders';
import { mobileNav } from '../../state/items';
import { navigate } from '../../state/route';
import { colorOf, projectOf, reportError, today, user, version, write } from '../../state/store';
import { Icon } from '../Icons';
import { Popover } from '../Popover';
import { Blank, ListHead, LoadFailed, ProjectOptions, Skeleton } from './parts';

/** Opens a fresh new-habit editor card on the Habits page (triggered by the global `+` button). */
export const newHabit = signal(false);
/** Optional habit ID to open in the inline rule editor when arriving from Today/Calendar. */
export const editingHabitId = signal<string | null>(null);

const DURATION_PRESETS = [0, 15, 30, 45, 60];
const REMINDER_OPTIONS: ReadonlyArray<[string, string]> = [
  ['off', 'habit.noReminder'],
  ['0', 'habit.onTime'],
  ['5', '5'],
  ['15', '15'],
  ['30', '30'],
];

export function habitColor(projectId: string | null): string {
  return projectId ? colorOf(projectId) : 'var(--purple)';
}

export function occurrenceWallTime(o: Occurrence): string {
  if (!o.scheduled_at) return '';
  const local = wall(o.scheduled_at);
  const hm = hhmm(local);
  if (o.day_offset === 1 && ymd(local) > o.plan_date) return `次日 ${hm}`;
  return hm;
}

function weekdaySummary(weekdays: readonly number[]): string {
  const sorted = [...new Set(weekdays)].sort((a, b) => a - b);
  if (sorted.length === 7) return t('habit.everyDay');
  if (sorted.length === 5 && sorted[0] === 1 && sorted[4] === 5) return t('habit.weekdaysShort');
  if (sorted.length === 2 && sorted[0] === 6 && sorted[1] === 7) return t('habit.weekendsShort');
  const letters = t('habit.weekdays').split(',');
  return `周${sorted.map(d => letters[d - 1] ?? '').join('、')}`;
}

function scheduleSummary(h: Habit): string {
  const parts = [weekdaySummary(h.weekdays)];
  if (!h.time) {
    parts.push(t('habit.untimedShort'));
  } else {
    parts.push(h.day_offset === 1 ? `次日 ${h.time}` : h.time);
    if (h.duration_minutes > 0) parts.push(dur(h.duration_minutes));
  }
  return parts.join(' · ');
}

function statusClass(status: Occurrence['status']): string {
  if (status === 'skipped') return 'skip';
  if (status === 'missed') return 'miss';
  return status;
}

export function statusLabel(o: Occurrence): string {
  if (o.status === 'done') return o.completed_at ? `${t('habit.done')} ${hhmm(wall(o.completed_at))}` : t('habit.done');
  return t(`habit.${o.status}`);
}

/** Unified habit occurrence rows shared by Today, Upcoming, and Project pages. */
export function HabitRows({ occurrences, hideProject = false }: { occurrences: readonly Occurrence[]; hideProject?: boolean }): JSX.Element {
  const [selected, setSelected] = useState<string | null>(null);
  const [subPop, setSubPop] = useState<'move' | 'actual' | null>(null);
  const [busy, setBusy] = useState(false);

  const act = async (o: Occurrence, body: Record<string, unknown>, closeCard = false) => {
    if (busy) return;
    setBusy(true);
    try {
      const ok = await write(recordHabit(o.habit_id, o.date, body));
      if (ok && closeCard) {
        setSelected(null);
        setSubPop(null);
      }
    } finally {
      setBusy(false);
    }
  };

  return (
    <>
      {occurrences.map(o => {
        const key = `${o.habit_id}:${o.date}`;
        const isOpen = selected === key;
        const isDone = o.status === 'done';
        const isSkip = o.status === 'skipped';
        const isFuture = o.status === 'future';
        const col = habitColor(o.project_id);
        const project = projectOf(o.project_id);
        const rightTime = occurrenceWallTime(o);
        const facts: JSX.Element[] = [<span class="rep">↻</span>];
        if (!hideProject && project) {
          facts.push(<span><i class="pdot" style={{ '--c': colorOf(project.id) }} />{project.name}</span>);
        }
        if (o.duration_minutes > 0) facts.push(<span>{dur(o.duration_minutes)}</span>);
        if (isDone) facts.push(<span>{statusLabel(o)}</span>);
        else if (isSkip) facts.push(<span>{t('habit.skipped')}</span>);
        else if (o.status === 'missed') facts.push(<span>{t('habit.missed')}</span>);

        const schedWall = o.scheduled_at ? wall(o.scheduled_at) : null;
        const moveDateDefault = schedWall ? ymd(schedWall) : o.plan_date;
        const moveTimeDefault = schedWall ? hhmm(schedWall) : (o.time || '18:30');
        const actualWall = o.completed_at ? wall(o.completed_at) : null;
        const actualDateDefault = actualWall ? ymd(actualWall) : today.value;
        const actualTimeDefault = actualWall ? hhmm(actualWall) : hhmm(wall(new Date().toISOString()));

        return (
          <div key={key} class={`todo ${isDone ? 'done' : ''} ${isSkip ? 'skipped' : ''} ${isOpen ? 'open' : ''}`}>
            <div class="tr" onClick={e => { if (!(e.target as Element).closest('button')) { setSelected(isOpen ? null : key); setSubPop(null); } }}>
              <button
                class={`chk ${isDone ? 'on' : isSkip ? 'skip' : ''}`}
                style={{ '--c': col }}
                role="checkbox"
                aria-checked={isDone}
                disabled={busy || isFuture}
                aria-label={t(isDone ? 'habit.undoDone' : 'habit.markDone')}
                onClick={() => { void act(o, { status: isDone ? 'open' : 'done' }); }}
              />
              <div
                class="tm"
                role="button"
                tabIndex={0}
                onKeyDown={e => { if (e.key === 'Enter') { e.preventDefault(); setSelected(isOpen ? null : key); setSubPop(null); } }}
              >
                <div class="tt">{o.title}</div>
                {!isOpen && <div class="ts">{facts.map((part, k) => <>{k > 0 && <span class="ts-sep"> · </span>}{part}</>)}</div>}
              </div>
              {rightTime && <div class="rt"><span>{rightTime}</span></div>}
            </div>
            {isOpen && (
              <div class="card">
                {o.notes && <div class="cn">{o.notes}</div>}
                <div class="cm">
                  {!isFuture && (
                    <button
                      type="button"
                      class={`ck ${isDone ? '' : 'go'}`}
                      disabled={busy}
                      onClick={() => { void act(o, { status: isDone ? 'open' : 'done' }, true); }}
                    >
                      {t(isDone ? 'habit.undoDone' : 'habit.markDone')}
                    </button>
                  )}
                  {!isFuture && !isSkip && (
                    <button type="button" class="ck" disabled={busy} onClick={() => { void act(o, { status: 'skipped' }, true); }}>
                      {t('habit.skip')}
                    </button>
                  )}
                  {isSkip && (
                    <button type="button" class="ck" disabled={busy} onClick={() => { void act(o, { status: 'open', skip_reason: '' }, true); }}>
                      {t('habit.undoSkip')}
                    </button>
                  )}
                  <span class="anch">
                    <button type="button" class="ck" aria-expanded={subPop === 'move'} onClick={() => setSubPop(subPop === 'move' ? null : 'move')}>
                      <Icon name="cal" />{t('habit.move')}
                    </button>
                    {subPop === 'move' && (
                      <MovePop
                        date={moveDateDefault}
                        time={moveTimeDefault}
                        busy={busy}
                        onClose={() => setSubPop(null)}
                        onSave={(d, tm) => { void act(o, { scheduled_at: toUtc(atLocal(d, tm)) }, true); }}
                      />
                    )}
                  </span>
                  {!isFuture && (
                    <span class="anch">
                      <button type="button" class="ck" aria-expanded={subPop === 'actual'} onClick={() => setSubPop(subPop === 'actual' ? null : 'actual')}>
                        <Icon name="clock" />{o.completed_at ? `${t('habit.done')} ${hhmm(wall(o.completed_at))}` : t('habit.actual')}
                      </button>
                      {subPop === 'actual' && (
                        <ActualPop
                          date={actualDateDefault}
                          time={actualTimeDefault}
                          busy={busy}
                          onClose={() => setSubPop(null)}
                          onSave={(d, tm) => { void act(o, { status: 'done', completed_at: toUtc(atLocal(d, tm)) }, true); }}
                        />
                      )}
                    </span>
                  )}
                  <button
                    type="button"
                    class="ck"
                    style="margin-left:auto"
                    onClick={() => {
                      editingHabitId.value = o.habit_id;
                      mobileNav.value = 'list';
                      navigate({ mode: 'items', list: 'habits' });
                    }}
                  >
                    {t('habit.editRule')}
                  </button>
                </div>
              </div>
            )}
          </div>
        );
      })}
    </>
  );
}

function MovePop({ date: initDate, time: initTime, busy, onClose, onSave }: { date: string; time: string; busy: boolean; onClose: () => void; onSave: (d: string, tm: string) => void }): JSX.Element {
  const [date, setDate] = useState(initDate);
  const [time, setTime] = useState(initTime);
  return (
    <Popover onClose={onClose} label={t('habit.move')}>
      <form class="form" onSubmit={e => { e.preventDefault(); if (date && time) onSave(date, time); }}>
        <div class="pt">{t('habit.move')}</div>
        <div class="frow">
          <input class="fld grow" type="date" required value={date} aria-label={t('field.date')} onInput={e => setDate(e.currentTarget.value)} />
          <input class="fld" type="time" required value={time} aria-label={t('field.start')} onInput={e => setTime(e.currentTarget.value)} />
        </div>
        <div class="pa">
          <button type="button" class="pbtn" onClick={onClose}>{t('common.cancel')}</button>
          <button type="submit" class="pbtn go" disabled={busy || !date || !time}>{t('common.save')}</button>
        </div>
      </form>
    </Popover>
  );
}

function ActualPop({ date: initDate, time: initTime, busy, onClose, onSave }: { date: string; time: string; busy: boolean; onClose: () => void; onSave: (d: string, tm: string) => void }): JSX.Element {
  const [date, setDate] = useState(initDate);
  const [time, setTime] = useState(initTime);
  return (
    <Popover onClose={onClose} label={t('habit.actual')}>
      <form class="form" onSubmit={e => { e.preventDefault(); if (date && time) onSave(date, time); }}>
        <div class="pt">{t('habit.actual')}</div>
        <div class="frow">
          <input class="fld grow" type="date" required value={date} max={today.value} aria-label={t('field.date')} onInput={e => setDate(e.currentTarget.value)} />
          <input class="fld" type="time" required value={time} aria-label={t('habit.actual')} onInput={e => setTime(e.currentTarget.value)} />
        </div>
        <div class="pa">
          <button type="button" class="pbtn" onClick={onClose}>{t('common.cancel')}</button>
          <button type="submit" class="pbtn go" disabled={busy || !date || !time}>{t('common.save')}</button>
        </div>
      </form>
    </Popover>
  );
}

/** Popover anchored to one day circle on the Habits 7-day strip. */
function HabitCirclePop({ occurrence: o, right, onClose }: { occurrence: Occurrence; right: boolean; onClose: () => void }): JSX.Element {
  const [busy, setBusy] = useState(false);
  const schedWall = o.scheduled_at ? wall(o.scheduled_at) : null;
  const [moveDate, setMoveDate] = useState(schedWall ? ymd(schedWall) : o.plan_date);
  const [moveTime, setMoveTime] = useState(schedWall ? hhmm(schedWall) : (o.time || '18:30'));
  const col = habitColor(o.project_id);
  const isDone = o.status === 'done';
  const isSkip = o.status === 'skipped';
  const isFuture = o.status === 'future';
  const dayText = dayLabel(o.plan_date, today.value);
  const planned = occurrenceWallTime(o);

  const act = async (body: Record<string, unknown>) => {
    if (busy) return;
    setBusy(true);
    try {
      const ok = await write(recordHabit(o.habit_id, o.date, body));
      if (ok) onClose();
    } finally {
      setBusy(false);
    }
  };

  return (
    <Popover onClose={onClose} class={right ? 'right' : ''} style={`--c:${col}`} label={`${o.title} ${dayText}`}>
      <div class="pt"><i />{dayText}</div>
      <div class="pw">{statusLabel(o)}{planned ? ` · ${t('habit.planned')} ${planned}` : ''}</div>
      <div class="pa">
        {isDone ? (
          <>
            <button type="button" class="pbtn" disabled={busy} onClick={() => { void act({ status: 'skipped' }); }}>{t('habit.skip')}</button>
            <button type="button" class="pbtn" disabled={busy} onClick={() => { void act({ status: 'open', skip_reason: '' }); }}>{t('habit.undoDone')}</button>
          </>
        ) : isSkip ? (
          <>
            <button type="button" class="pbtn" disabled={busy} onClick={() => { void act({ status: 'open', skip_reason: '' }); }}>{t('habit.undoSkip')}</button>
            <button type="button" class="pbtn go" disabled={busy} onClick={() => { void act({ status: 'done' }); }}>{t('habit.markDone')}</button>
          </>
        ) : (
          <>
            <button type="button" class="pbtn" disabled={busy || isFuture} onClick={() => { void act({ status: 'skipped' }); }}>{t('habit.skip')}</button>
            <button type="button" class="pbtn go" disabled={busy || isFuture} onClick={() => { void act({ status: 'done' }); }}>{t('habit.markDone')}</button>
          </>
        )}
      </div>
      {(o.scheduled_at || o.time) && (
        <form
          class="pr form"
          onSubmit={e => {
            e.preventDefault();
            if (moveDate && moveTime) void act({ scheduled_at: toUtc(atLocal(moveDate, moveTime)) });
          }}
        >
          <label class="lbl">
            {t('habit.move')}
            <div class="frow">
              <input class="fld grow" type="date" value={moveDate} aria-label={t('field.date')} onInput={e => setMoveDate(e.currentTarget.value)} />
              <input class="fld" type="time" value={moveTime} aria-label={t('field.start')} onInput={e => setMoveTime(e.currentTarget.value)} />
            </div>
          </label>
          <div class="frow end">
            <button type="submit" class="sb go" disabled={busy || !moveDate || !moveTime}>{t('common.save')}</button>
          </div>
        </form>
      )}
    </Popover>
  );
}

/** Inline habit rule editor card (used for both creating and editing a habit). */
function HabitForm({ habit, onClose }: { habit?: Habit; onClose: () => void }): JSX.Element {
  const [h, setH] = useState<Partial<Habit>>(
    habit ?? {
      title: '', notes: '', project_id: null, weekdays: [1, 2, 3, 4, 5, 6, 7],
      time: '', duration_minutes: 0, day_offset: 0, reminder_minutes: null, paused: false,
    },
  );
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const set = (v: Partial<Habit>) => setH(prev => ({ ...prev, ...v }));
  const letters = t('habit.weekdays').split(',');
  const col = habitColor(h.project_id ?? null);
  const curDur = h.duration_minutes ?? 0;
  const presets = DURATION_PRESETS.includes(curDur) ? DURATION_PRESETS : [...DURATION_PRESETS, curDur].sort((a, b) => a - b);
  const remVal = h.reminder_minutes === null || h.reminder_minutes === undefined ? 'off' : String(h.reminder_minutes);

  const toggleDay = (d: number) => {
    const cur = h.weekdays ?? [];
    if (cur.includes(d)) {
      if (cur.length > 1) set({ weekdays: cur.filter(x => x !== d) });
    } else {
      set({ weekdays: [...cur, d].sort((a, b) => a - b) });
    }
  };

  const submit = async (e: Event) => {
    e.preventDefault();
    if (busy || !(h.title ?? '').trim()) return;
    setBusy(true);
    setError('');
    try {
      const payload: Partial<Habit> = {
        ...h,
        title: (h.title ?? '').trim(),
        ...(h.time ? {} : { time: '', duration_minutes: 0, day_offset: 0, reminder_minutes: null }),
      };
      const result = await write(saveHabit(payload));
      if (result) onClose();
      else setError(t('habit.saveFailed'));
    } finally {
      setBusy(false);
    }
  };

  const togglePause = async () => {
    if (!habit || busy) return;
    setBusy(true);
    try {
      const ok = await write(saveHabit({ ...habit, paused: !habit.paused }));
      if (ok) onClose();
    } finally {
      setBusy(false);
    }
  };

  return (
    <form class="hcard" style={{ '--c': col }} onKeyDown={keepComposing} onSubmit={e => { void submit(e); }}>
      <input
        class="htitle"
        required
        autoFocus
        maxLength={500}
        value={h.title ?? ''}
        placeholder={t('habit.placeholder')}
        aria-label={t('habit.title')}
        onInput={e => set({ title: e.currentTarget.value })}
      />
      <textarea
        class="hnotes"
        rows={1}
        maxLength={20000}
        value={h.notes ?? ''}
        placeholder={t('habit.notes')}
        aria-label={t('habit.notes')}
        onInput={e => set({ notes: e.currentTarget.value })}
      />
      <div>
        <div class="lbl" style="margin-bottom:6px">{t('habit.repeat')}</div>
        <div class="wd-pills" role="group" aria-label={t('habit.repeat')}>
          {letters.map((label, i) => {
            const on = h.weekdays?.includes(i + 1) ?? false;
            return (
              <button
                key={i}
                type="button"
                class={`wd-pill ${on ? 'on' : ''}`}
                aria-pressed={on}
                onClick={() => toggleDay(i + 1)}
              >
                {label}
              </button>
            );
          })}
        </div>
      </div>
      <div class="hgrid">
        <label class="lbl">
          {t('habit.time')}
          <input
            class="fld"
            type="time"
            value={h.time ?? ''}
            onInput={e => set(e.currentTarget.value ? { time: e.currentTarget.value } : { time: '', duration_minutes: 0, day_offset: 0, reminder_minutes: null })}
          />
        </label>
        <label class="lbl">
          {t('field.project')}
          <select class="fld" value={h.project_id ?? ''} onChange={e => set({ project_id: e.currentTarget.value || null })}>
            <option value="">{t('project.none')}</option>
            <ProjectOptions also={projectOf(h.project_id ?? null)} />
          </select>
        </label>
      </div>
      {h.time && (
        <>
          <div class="hgrid">
            <div class="lbl">
              {t('habit.duration')}
              <div class="seg small" role="group" aria-label={t('habit.duration')}>
                {presets.map(m => (
                  <button
                    key={m}
                    type="button"
                    class={curDur === m ? 'on' : ''}
                    aria-pressed={curDur === m}
                    onClick={() => set({ duration_minutes: m })}
                  >
                    {m === 0 ? t('habit.pointInTime') : dur(m)}
                  </button>
                ))}
              </div>
            </div>
            <label class="lbl">
              {t('habit.reminder')}
              <select
                class="fld"
                value={remVal}
                onChange={e => set({ reminder_minutes: e.currentTarget.value === 'off' ? null : Number(e.currentTarget.value) })}
              >
                {REMINDER_OPTIONS.map(([val, label]) => (
                  <option key={val} value={val}>
                    {val === 'off' || val === '0' ? t(label as 'habit.noReminder' | 'habit.onTime') : t('habit.minutesBefore', { n: Number(label) })}
                  </option>
                ))}
              </select>
            </label>
          </div>
          <label class="switch">
            <span>{t('habit.nextDay')}</span>
            <input type="checkbox" checked={h.day_offset === 1} onChange={e => set({ day_offset: e.currentTarget.checked ? 1 : 0 })} />
          </label>
        </>
      )}
      {error && <p class="err" role="alert">{error}</p>}
      <div class="hfoot">
        <span class="hrule-note">{t(habit ? 'habit.tomorrow' : 'habit.startsToday')}</span>
        {habit && (
          <button type="button" class="tb" disabled={busy} onClick={() => { void togglePause(); }}>
            {t(habit.paused ? 'habit.resumeHabit' : 'habit.pauseHabit')}
          </button>
        )}
        <button type="button" class="sb" onClick={onClose}>{t('common.cancel')}</button>
        <button type="submit" class="sb go" disabled={busy || !(h.title ?? '').trim()}>
          {t(habit ? 'common.save' : 'common.create')}
        </button>
      </div>
    </form>
  );
}

/** The Habits page: one unified card/row per active habit with an interactive 7-day circle strip. */
export function Habits({ onOpenSettings }: { onOpenSettings?: () => void }): JSX.Element {
  const [list, setList] = useState<Habit[]>([]);
  const [records, setRecords] = useState<Occurrence[]>([]);
  const [editId, setEditId] = useState<string | null>(null);
  const [openCell, setOpenCell] = useState<string | null>(null);
  const [showPaused, setShowPaused] = useState(false);
  const [weekOffset, setWeekOffset] = useState(0);
  const [failed, setFailed] = useState(false);
  const [loading, setLoading] = useState(true);
  const [nonce, setNonce] = useState(0);

  const v = version.value;
  const day = today.value;
  const uid = user.value?.id;
  const creating = newHabit.value;
  const requestedEdit = editingHabitId.value;

  const endDay = addDays(day, weekOffset * 7);
  const fromDay = addDays(endDay, -6);
  const days = Array.from({ length: 7 }, (_, i) => addDays(fromDay, i));

  useEffect(() => {
    if (creating) {
      setEditId(null);
      setOpenCell(null);
    }
  }, [creating]);

  useEffect(() => {
    if (requestedEdit) {
      setEditId(requestedEdit);
      newHabit.value = false;
      editingHabitId.value = null;
    }
  }, [requestedEdit]);

  useEffect(() => {
    let live = true;
    setLoading(true);
    Promise.all([getHabits(), getOccurrences(fromDay, endDay, true)])
      .then(([habits, occs]) => {
        if (live) {
          setList(habits);
          setRecords(occs);
          setFailed(false);
        }
      })
      .catch(err => {
        if (live) {
          setFailed(true);
          reportError(err);
        }
      })
      .finally(() => {
        if (live) setLoading(false);
      });
    return () => { live = false; };
  }, [v, fromDay, endDay, day, uid, nonce]);

  const active = list.filter(h => !h.paused);
  const paused = list.filter(h => h.paused);
  const byHabitAndDay = new Map<string, Occurrence>();
  for (const o of records) {
    byHabitAndDay.set(`${o.habit_id}:${o.plan_date}`, o);
  }

  let doneCount = 0;
  let totalCount = 0;
  let skipCount = 0;
  const activeIds = new Set(active.map(h => h.id));
  for (const o of records) {
    if (!activeIds.has(o.habit_id) || o.status === 'future') continue;
    totalCount++;
    if (o.status === 'done') doneCount++;
    else if (o.status === 'skipped') skipCount++;
  }

  const rangeText = weekOffset === 0 ? t('habit.thisWeek') : `${monthDay(fromDay, day)}–${monthDay(endDay, day)}`;
  const weekCtrl = list.length > 0 ? (
    <div class="lh-end">
      <div class="cap week-cap">
        <button type="button" aria-label={t('habit.prevWeek')} onClick={() => { setWeekOffset(w => w - 1); setOpenCell(null); }}>
          <Icon name="left" />
        </button>
        <button type="button" class={weekOffset === 0 ? '' : 'red'} onClick={() => { setWeekOffset(0); setOpenCell(null); }}>
          {rangeText}
        </button>
        <button type="button" disabled={weekOffset >= 0} aria-label={t('habit.nextWeek')} onClick={() => { setWeekOffset(w => Math.min(0, w + 1)); setOpenCell(null); }}>
          <Icon name="right" />
        </button>
      </div>
    </div>
  ) : null;

  const head = (
    <ListHead icon={<Icon name="repeat" />} name={t('habit.heading')} color="var(--purple)">
      {weekCtrl}
    </ListHead>
  );

  if (failed && !list.length) return <>{head}<LoadFailed retry={() => setNonce(n => n + 1)} /></>;
  if (loading && !list.length && !creating) return <>{head}<Skeleton /></>;

  const letters = t('habit.weekdays').split(',');
  const hasReminder = active.some(h => h.reminder_minutes !== null && h.reminder_minutes !== undefined);

  return (
    <>
      {head}
      {active.length > 0 && (
        <p class="summary">
          {t('habit.summary7d')}<b>{doneCount}/{totalCount}</b>
          {skipCount > 0 ? t('habit.summarySkip', { n: skipCount }) : ''}
        </p>
      )}
      {hasReminder && !habitReminderEnabled.value && (
        <div class="hnotice">
          <span>{t('habit.remindBanner')}</span>
          {onOpenSettings && <button type="button" class="tb" onClick={onOpenSettings}>{t('habit.toSettings')}</button>}
        </div>
      )}
      {creating && (
        <HabitForm key="new" onClose={() => { newHabit.value = false; }} />
      )}
      {!list.length && !creating && (
        <Blank title={t('habit.empty')} tip={t('habit.emptyTip')} />
      )}
      {active.length > 0 && (
        <>
          <div class="hhead">
            <div />
            {days.map(d => (
              <div key={d} class={`hcol ${d === day ? 'tdy' : ''}`}>
                {letters[mondayIndex(d)]}
                <b>{Number(d.slice(8))}</b>
              </div>
            ))}
          </div>
          {active.map(h => {
            const col = habitColor(h.project_id);
            const project = projectOf(h.project_id);
            const meta = [project?.name ?? '', scheduleSummary(h)].filter(Boolean).join(' · ');
            let hd = 0;
            let ht = 0;
            const cells = days.map((d, idx) => {
              const o = byHabitAndDay.get(`${h.id}:${d}`);
              if (o && o.status !== 'future') {
                ht++;
                if (o.status === 'done') hd++;
              }
              const wd = letters[mondayIndex(d)] ?? '';
              const key = `${h.id}:${d}`;
              const sel = openCell === key;
              if (!o) {
                return (
                  <div key={d} class={`hcell ${d === day ? 'tdy' : ''}`} data-wd={wd}>
                    <span class="hoff" aria-label={t('habit.offDay')} />
                  </div>
                );
              }
              const cls = statusClass(o.status);
              return (
                <div key={d} class={`hcell ${d === day ? 'tdy' : ''}`} data-wd={wd}>
                  <button
                    type="button"
                    class={`hdot ${cls} ${sel ? 'sel' : ''}`}
                    style={{ '--c': col }}
                    disabled={o.status === 'future'}
                    aria-label={`${h.title} ${monthDay(d, day)} ${statusLabel(o)}`}
                    aria-expanded={sel}
                    onClick={() => setOpenCell(sel ? null : key)}
                  />
                  {sel && <HabitCirclePop occurrence={o} right={idx >= 3} onClose={() => setOpenCell(null)} />}
                </div>
              );
            });
            return (
              <div key={h.id} class="hrow-wrap">
                <div class="hrow">
                  <button
                    type="button"
                    class="hinfo"
                    aria-expanded={editId === h.id}
                    onClick={() => {
                      newHabit.value = false;
                      setOpenCell(null);
                      setEditId(editId === h.id ? null : h.id);
                    }}
                  >
                    <div class="ht"><i class="pdot" style={{ '--c': col }} /><span>{h.title}</span></div>
                    <div class="hs">
                      <span class="hstxt">{meta}</span>
                      {h.reminder_minutes !== null && h.reminder_minutes !== undefined && <Icon name="bell" />}
                      <span class="hscore">{hd}/{ht}</span>
                    </div>
                  </button>
                  {cells}
                </div>
                {editId === h.id && <HabitForm key={h.id} habit={h} onClose={() => setEditId(null)} />}
              </div>
            );
          })}
        </>
      )}
      {paused.length > 0 && (
        <>
          <button type="button" class="logged" aria-expanded={showPaused} onClick={() => setShowPaused(!showPaused)}>
            {t('habit.pausedCount', { n: paused.length })}
          </button>
          {showPaused && paused.map(h => (
            <div key={h.id}>
              <div class="hpaused-row">
                <button
                  type="button"
                  class="hinfo"
                  onClick={() => {
                    newHabit.value = false;
                    setEditId(editId === h.id ? null : h.id);
                  }}
                >
                  <div class="ht"><i class="pdot" style={{ '--c': habitColor(h.project_id) }} /><span>{h.title}</span></div>
                  <div class="hs"><span class="hstxt">{scheduleSummary(h)}</span></div>
                </button>
                <button type="button" class="tb" onClick={() => { void write(saveHabit({ ...h, paused: false })); }}>
                  {t('habit.resume')}
                </button>
              </div>
              {editId === h.id && <HabitForm key={h.id} habit={h} onClose={() => setEditId(null)} />}
            </div>
          ))}
        </>
      )}
    </>
  );
}
