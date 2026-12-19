import { Habits, newHabit } from './Habits';
// The list on screen in items mode, and the ways to add an item to it.
import type { JSX } from 'preact';
import { useEffect, useState } from 'preact/hooks';
import * as api from '../../api/client';
import type { ItemPage } from '../../api/types';
import { t } from '../../i18n';
import { mobileNav, resetListState, searchQuery, startDraft } from '../../state/items';
import { route } from '../../state/route';
import { reportError, today, version } from '../../state/store';
import { Icon } from '../Icons';
import { All, Done, Inbox, Matrix, Today, Upcoming } from './lists';
import { Blank, ListHead, LoadFailed, Rows, Skeleton } from './parts';
import { ProjectPage } from './ProjectPage';

/** A new item starts where the user is: in the open project, planned for today in Today, else in the inbox. */
function newItem(): void {
  const list = route.value.list;
  if (list === 'habits') {
    mobileNav.value = 'list';
    newHabit.value = true;
    return;
  }
  searchQuery.value = '';
  mobileNav.value = 'list';
  startDraft({
    project_id: list.startsWith('p:') ? list.slice(2) : null,
    heading_id: null,
    planned_date: list === 'today' ? today.value : null,
  });
}

function isTyping(target: EventTarget | null): boolean {
  return target instanceof HTMLElement && (target.isContentEditable || ['INPUT', 'TEXTAREA', 'SELECT'].includes(target.tagName));
}

function SearchResults({ query }: { query: string }): JSX.Element {
  const [settled, setSettled] = useState(query);
  const [page, setPage] = useState<ItemPage | null>(null);
  const [failed, setFailed] = useState(false);
  const [nonce, setNonce] = useState(0);
  const v = version.value;

  useEffect(() => {
    const timer = setTimeout(() => setSettled(query), 180);
    return () => clearTimeout(timer);
  }, [query]);

  useEffect(() => {
    let live = true;
    setFailed(false);
    api.listItems({ status: 'any', q: settled, limit: 50 }).then(
      res => { if (live) setPage(res); },
      err => { if (live) { setFailed(true); reportError(err); } },
    );
    return () => { live = false; };
  }, [settled, v, nonce]);

  const head = <ListHead icon={<Icon name="search" />} name={t('search.heading', { q: settled })} color="var(--blue)" />;
  if (failed) return <>{head}<LoadFailed retry={() => setNonce(n => n + 1)} /></>;
  if (!page) return <>{head}<Skeleton /></>;
  if (!page.items.length) return <>{head}<Blank title={t('search.empty')} tip={t('search.emptyTip')} /></>;
  return (
    <>
      {head}
      <p class="summary">{t('search.count', { n: page.total })}</p>
      <Rows items={page.items} opts={{ sub: true, doneDate: true }} />
    </>
  );
}

export function ItemsMain({ onOpenSettings }: { onOpenSettings?: () => void }): JSX.Element {
  const list = route.value.list;
  const q = searchQuery.value.trim();

  useEffect(() => resetListState, [list]);
  useEffect(() => {
    const key = (event: KeyboardEvent) => {
      if (event.key.toLowerCase() !== 'n' || event.metaKey || event.ctrlKey || event.altKey || isTyping(event.target)) return;
      if (document.querySelector('.scrim, .pop, .panel')) return;
      event.preventDefault();
      newItem();
    };
    document.addEventListener('keydown', key);
    return () => document.removeEventListener('keydown', key);
  }, []);

  return (
    <div class={!q && list === 'matrix' ? 'list wide' : 'list'} id="list">
      <button type="button" class="mback" onClick={() => { mobileNav.value = 'root'; }}>
        <Icon name="left" />{t('mode.items')}
      </button>
      {q ? <SearchResults query={q} />
        : list.startsWith('p:') ? <ProjectPage key={list} id={list.slice(2)} />
        : list === 'inbox' ? <Inbox />
        : list === 'upcoming' ? <Upcoming />
        : list === 'matrix' ? <Matrix />
        : list === 'all' ? <All />
        : list === 'habits' ? <Habits onOpenSettings={onOpenSettings} />
        : list === 'done' ? <Done />
        : <Today />}
    </div>
  );
}

export function NewItemButton(): JSX.Element {
  return <button class="fab" aria-label={t(route.value.list === 'habits' ? 'habit.new' : 'item.new')} onClick={newItem}><Icon name="plus" /></button>;
}
