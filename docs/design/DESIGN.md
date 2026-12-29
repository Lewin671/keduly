# Design

The clickable mockup is [mockup.html](mockup.html): one file, open it in a browser. Its data is
static sample data, and its interface text is Chinese, like the product's.

## App icon

The app uses a white K on cobalt blue (`#2867D6`). The two diagonal strokes meet at
the vertical center; rounded stroke ends remain legible at favicon sizes. The mark is a
letter, not a checkmark. `web/public/icon.svg` is the source for browser icons. PNG
exports serve browsers and home-screen bookmarks; the touch icon has a full-bleed
background so the operating system can apply its own corner mask. Focus notifications
use the same mark.

## Goal

Help one person manage their time and the things they have to do. The test: open it once a day
and know within a minute what today holds and whether it fits.

## Model

| Object | Meaning | Key fields |
|---|---|---|
| Project | A group of related things. It is both a list of items and a calendar colour | name, colour |
| Event | Something with a fixed time (a meeting, the dentist) | start, end, project |
| Item | Something to do that has no fixed time yet | project (none = inbox), estimate, deadline, important, status |
| Habit | A recurring practice on chosen weekdays, with optional time, duration and project | weekdays, time, duration, project |
| Time block | The stretch of calendar an item was scheduled into | item, start, end |
| Focus session | A stretch of time actually spent working, usually on one item | item (none = free focus, which may have a title and a project of its own), start, end |
| Suggestion | A change an agent wants to make. It has no effect until accepted, one by one | change, reason, source |
| Activity | Every change that happened | who, when, what, why |

Items and events meet on the calendar: scheduling an item creates a time block, drawn on the same
timeline as events.

Projects are the backbone. Events and items belong to a project and take its colour on the
calendar, so the calendar shows at a glance where time goes. Items that are not scheduled still
live in their project's list. To a CalDAV client a project is a calendar of the same name, and a
time block is an ordinary event in it.

## Priority: important and urgent

Keduly uses the two axes of the Eisenhower matrix instead of a multi-level priority.

| Axis | Source | Rule |
|---|---|---|
| Important | Marked by the user | Two levels only: important or not. One switch |
| Urgent | Derived from the deadline, never stored | Overdue, or due today or tomorrow |

| Quadrant | Condition | Name in the interface |
|---|---|---|
| 1 | important, urgent | 马上做 (do now) |
| 2 | important, not urgent | 安排时间做 (schedule it); the heading says how many are not on the calendar yet |
| 3 | not important, urgent | 尽快处理掉 (get it out of the way) |
| 4 | neither | 有空再说 (when there is time) |

| Place | How it shows |
|---|---|
| Item row | An orange "!" before the title of important items |
| Item card | A switch to mark it important |
| Sidebar | The 四象限 list sorts every open item into the four boxes |
| Today | Important items come first |
| Agent scheduling | Important items get the uninterrupted slots first; unscheduled quadrant-2 items are proposed a time (not shown in the mockup) |
| CLI | `keduly item add ... --important` |

Orange means "important" and nothing else. Red is reserved for deadlines and the current time.

## Focus

Focus is a pomodoro timer and the third mode, next to items and calendar. Estimates and time
blocks say what was planned; tomatoes say what happened.

| Rule | Detail |
|---|---|
| Unit | A tomato (番茄): one work period run to its end, 25 minutes by default. Minutes are kept as well, for totals |
| Round | Four tomatoes make a round. A short rest (5 minutes) follows each tomato, a long rest (15 minutes) the fourth. The round is counted per day |
| Estimates | An item's estimate stays a duration; the interface also shows it as tomatoes, "2/4" = two earned of the four it comes to |
| One timer | One per account, kept on the server as a start time and a length, so the web app, the CLI and every device show the same countdown |
| No pause | A tomato is indivisible. Giving up (放弃) keeps the minutes spent but earns no tomato; under one minute counts as a slip and is dropped |
| Running out | The tomato is earned and the timer asks what next: 做完了 (tick the item), 再来一个, 休息. Unanswered, it stays there; nothing starts by itself |
| Switching | Starting on another item gives up the running tomato |
| Ticking the item | Ends its timer and keeps the minutes |
| Free focus | A tomato may belong to no item. It counts towards the day and the round, not towards any estimate |
| Filing | What a session was for can be said at any time: while it runs, when it is earned, or later in the records. It goes to a project and then to one of its items, or stays free focus with a title ("做了什么") and a project of its own. The time and the tomato never change, only where they count. 再来一个 after free focus keeps its title and project |
| CalDAV | Sessions are never exported: they would flood the phone's calendar with 25-minute entries |

### The timer page

| State | What it shows |
|---|---|
| Idle | The sidebar lists today's open items (important first) with their tomatoes, then free focus; clicking one picks it. The page: a grey dial reading 25:00, the picked item, the round of four tomato marks, 开始专注, and today's total once there is one |
| Working | The page takes the whole window: sidebar and toolbar disappear, the background is tinted with the project's colour, the dial drains. 放弃 and 做完了. 收起 at the top left returns to the app. Under free focus a blue 归到… (修改 once it has a title or a project) opens the filing popover |
| Tomato earned | The dial closes in tomato red around a large tomato; one more mark in the round fills. 做完了, 再来一个, and the rest (short or long) as the main action. Free focus keeps its 归到… here: the moment it is over is when one knows what it was |
| Resting | The same page in green, counting the rest down. 跳过休息 |

The dial follows Apple's Clock timer: one ring, large light figures, nothing else inside it.

### Elsewhere in the app

| Place | How it shows |
|---|---|
| Toolbar | While a timer runs and the timer page is not showing: a capsule with a small draining ring, the time left and the item. Clicking it returns to the timer page. Nothing when idle |
| Item row | The item being worked on shows the countdown. A tomato is started from the item's card or the focus page |
| Item row, second line | The estimate, then the tomatoes: "1.5 小时 · 2/4"; once done, "用了 2 小时 5 分钟 · 5" |
| Item card | The estimate chip adds "已用 …"; a blue 开始专注 / 回到计时 on the trailing edge |
| Today | The work still to schedule is the estimate minus the time already spent |
| Project page | The summary adds "本周已专注 …" |
| Calendar, day and week | Clicking an open time block offers 开始专注. A session during its item's time block is a thin line in the project's colour at the left edge of the day: the plan in blocks, what happened beside it. A session nothing was planned for (free focus, or an item without a time block then) would be invisible that way, so it is a block of its own: outlined and paler than the plan, a tomato mark (an empty one when it was given up), the title and the time. It shares the column with events it overlaps, cannot be dragged, and clicking it opens the filing popover. Sessions under ten minutes stay a line. The month view shows no sessions |
| When time is up elsewhere | A HUD "完成第 N 个番茄" with 开始休息, a browser notification and a sound |
| Settings | 专注: the length of a tomato, of the rest, of the long rest and how often, the reminder |
| CLI | `keduly focus start <item>`, `status`, `stop`, `edit <session>` to file one, and a log and statistics an agent can read to correct estimates |

### Statistics

Modelled on Screen Time in System Settings: figures in plain large type, one chart, then lists.

| Part | Contents |
|---|---|
| Figures | Today, the last 7 days, the daily average, and the streak of days with at least one tomato |
| Chart | One bar per day for the last 7 days, stacked by project colour, the count above each bar, a dashed line for the average. Today's label is red |
| 时间花在哪 | One row per project, most time first: tomatoes, time, and a thin bar relative to the top project |
| Records | Day by day, newest first: each session with its time, item (or the title of free focus), and a tomato or "未完成 · N 分钟". Two days up front, then "更早的记录". Clicking a record opens the filing popover |
| Filing popover | Three fields that apply at once, as in the item card's popovers: 项目 (未归项目 first), 事项 (不记到事项上 first, then the project's open items; without a project, today's items), and 做了什么, shown only while the session is on no item. Choosing another project takes the session off its item |

Tomato red is used only for tomato marks. Going over an estimate ("7/1") is not coloured.

## Principles

| Principle | In the interface |
|---|---|
| One timeline | Events and time blocks share the time axis and take their project's colour |
| Time is a budget | Items carry an estimate; Today states in one sentence how much free time is left before the working day ends, counted from now, how much unscheduled work there is, and "排不下" when it does not fit |
| Agents stay quiet | A suggestion only appears as a tentative entry on the calendar. There is no separate prompt area. Click it to read the reason, then accept or reject |
| Changes are traceable and reversible | The activity panel records the source and reason of every change, and each can be undone |
| Dangerous operations need consent | An agent's delete does not run; it waits in the activity panel for the user to allow or refuse |
| The interface does not explain itself | Headings do not carry explanatory subtitles. The screen must read on its own |

## Quiet by default

What makes the interface look designed is what it leaves out. These rules hold in every app:

| Rule | In practice |
|---|---|
| Colour carries information | A project's colour, red for now, today and overdue, orange for important, cobalt for what can be clicked. Icons of lists, headings of quadrants and of sections, and the idle timer are ink or grey |
| Nothing is said twice | An item's checkbox shows its project's colour, so its project name has no dot. The quadrant says what is important, so its items carry no "!". A planned day equal to the deadline is left out. An open card does not repeat its facts in the title line |
| One list per question | There is no list of everything: the matrix holds every open item, and the projects and the inbox divide the same items by where they belong |
| Habits stay where they are acted on | In Today, on their page, in their project, and on the day and week axis. Not in Upcoming and not in the month: what comes round every day would bury what does not |
| What is over is gone | Today lists the events still ahead or running. An item planned for a day that has passed, with or without a time, counts as today's and no longer shows that time |
| Actions are not decoration | No play button on rows, no "new heading" link under every project (it is in the project's menu) |
| Creating is in one place | The filled cobalt "+" of the toolbar, in items and calendar alike; on the phones, the button beside the tab bar |
| A date names its year only when it must | 1月5日, not 2027年1月5日, unless it is more than 180 days away and in another year |

## Structure

Items, calendar and focus are three modes, switched at the top of the sidebar. Items and calendar are in effect a task manager and
Apple's Calendar in one window. Items come first and are what the app opens on (Matrix, every open item
by importance and urgency, so what is left to do shows at a glance): managing
things to do is the centre of the product, and the calendar is the second view onto the same data. They are linked through projects and time. An item with a time
shows on the calendar in its project's colour, and a time block can be checked off right there.

| Mode | Sidebar | Main area |
|---|---|---|
| Items | Search bar (`⌘K` / `/`); Matrix, Today, Upcoming, Inbox, Habits, Done (six distinct icons, all grey); then projects grouped by area, each with a progress ring | The selected list, in one centred column |
| Focus | Timer, Statistics; then today's open items to pick from | The timer page or statistics. See "Focus" |
| Calendar | A mini month; the project list, where a tick decides which projects the calendar shows | Day, week, month and year views |

The bell and the gear at the top right are shared by all modes.

| Button | Purpose |
|---|---|
| Bell | Activity panel: what is waiting (deletes that need consent and tentative plans, each with its reason and 拒绝 / 接受) and recent changes. The red badge counts what is waiting |
| Gear | Settings: account (with signing in on another device), agent tokens, system calendar (CalDAV), command line, appearance |

Creating: the filled cobalt "+" in the toolbar, an event in the calendar and an item elsewhere.

Scheduling an item proposes the first free slot of the day until another time is picked, and never a
day in the past.

### Calendar views

| View | Contents |
|---|---|
| Day, week | A time axis. Events are tinted blocks with a bar on the left; time blocks carry a checkbox |
| Month | One cell per day listing that day's entries: a filled dot for an event, a hollow dot for a time block, a dashed dot for a tentative entry. At most 4 rows, then "还有 N 项"; all-day events and tentative entries are kept first |
| Year | Twelve small months. The depth of orange shows how busy each day is; today is a red dot. Clicking a month opens it |

On a phone there is no sidebar: a floating three-tab bar switches between items, calendar and focus, and
month cells show one dot per entry.

### Items mode

Calendar mode follows Apple's Calendar. Items mode deliberately does not follow Apple's Reminders;
its structure follows Things 3, with single ideas borrowed from Todoist and Sunsama.

| List | Contents |
|---|---|
| Search | Server search across open and done items (`⌘K` or `/` on desktop; top search bar on phone) |
| Inbox | Items not filed under a project yet (no explanatory subtitle) |
| Today | Date and weekday beside the heading; one sentence on free time and unscheduled work; the events still ahead in small grey type with a project-coloured bar; then, in priority order and only when non-empty: 逾期, 事项, 今晚, 习惯. Every open overdue item is in 逾期, also when it is planned for today |
| Upcoming | Day by day from tomorrow: a large date, that day's events and the items planned or due that day. An event that began the day before shows when it ends (到 00:30) |
| Matrix | Every open item in the four quadrants (the quadrant headers carry the axes; no explanatory subtitle under the heading). See "Priority" |
| Habits | One unified card per active habit combining its rule summary with an interactive 7-day week strip, week navigation (`‹ 近 7 天 ›`), and a collapsed 已暂停 section. See "Habits" |
| Done | Concise total count (`共 N 件`) and finished items grouped by month |
| Project page | Progress ring and name; the project's notes; how many items are open; due habits and next events; then the items, optionally under headings. The `···` menu offers editing, a new heading (web and Mac), archiving and deleting on every platform |

An item row:

| Element | Notes |
|---|---|
| Checkbox | A rounded square tinted with its project's colour (blue/tint for inbox) that fills and ticks when done. The checkbox on a calendar time block or habit block uses the same shape and project colour |
| Facts | Under the title, on one line: the project's name (omitted on the project page; it gives way first), estimate, tomatoes or time spent, and last the deadline in words (今天截止, 1月5日截止, 逾期 2 天), red when overdue or due today |
| Right side | Only when it will be done: the scheduled time or day in grey, an agent's proposed time in a dashed box, "待定 14:00", or the countdown. It never holds the deadline, so the two are not mistaken for each other |
| Opening it | The row expands in place into a card: notes, the agent's suggestion with its reason (accept or reject), time, estimate, deadline, important, project (grouped by area); on the trailing edge what can be done: 开始专注 and delete |

## Signing in on another device

Typing a password on every new device is tedious, so a device that is signed in can vouch for one
that is not. There are two directions, because only one of the two devices needs a camera, and
both use the system camera: the QR code is a link to the server.

| Direction | Where it starts | What the other device does |
|---|---|---|
| The new device shows the code | "扫码登录" on the sign-in screen: a QR code with a 4-digit number under it | The signed-in phone scans it, sees which browser and system is asking, types the number and taps "允许登录" |
| The signed-in device shows the code | "在其他设备登录…" in Settings, under the account | The new device scans it, sees whose account it is, and taps "登录" |

Rules that the design must keep:

- Nothing happens on a scan alone. Both screens ask first, and say which account is involved.
- The number is typed, not compared: it proves the person approving can see the other screen. A
  code or link forwarded by someone else arrives without it. The approval screen says so in plain
  words and offers "拒绝" as prominently as it can without being the default.
- A code lives 2 minutes and works once. An expired one is replaced by a button, never refreshed
  silently, so a screen left open does not keep a live code on show.
- The code in Settings is a temporary password and is described as one. Closing the row withdraws it.
- The QR code is always dark on white, in both themes.

| Case | Handling |
|---|---|
| The scanning phone is not signed in | It asks for the password first, then continues to the approval screen |
| A wrong number | "数字不对"; the field clears. The third wrong number ends the request |
| Expired, used, refused or withdrawn | "二维码已失效" and what to do on the other device |
| The scanning device already has that account | It says so and leaves the code unused |
| The scanning device has another account | It warns that the account will be replaced |
| The browser and system are not recognised | "一台设备想登录…", with no name: the asking device cannot put its own words there |

The mockup's demo switch has a "换设备登录" row that shows each of these screens.

The phone apps approve too, so a signed-in phone is enough to let another device in. Settings
has "允许其他设备登录" under the account. The person scans the asking device's QR code ("扫码")
or pastes the approval link it shared ("粘贴"); the app reads which device is asking, then shows the same approval screen
as the web app: the device and the account, the 4 digits typed from the other screen, the
warning, "允许登录" and "拒绝". The link must belong to the server the phone is signed in to;
the request id is all that is taken from it.

A phone that is not signed in can be let in both ways too. "授权登录" on the sign-in screen shows
the request's QR code above its 4 digits, besides the link to open or share. "扫码登录" opens the
camera on the code of 设置 → "在其他设备登录…" in the web app: the server comes from the code, so
the address need not be typed. The phone names that server with the account and signs in only on
"登录"; cancelling leaves the address the sign-in screen had, so a code from someone else cannot
keep the phone pointed at their server.
On Android both scans use the in-app camera scanner; iOS does not have them yet.

| Case on the phone | Handling |
|---|---|
| An approval code scanned on the sign-in screen | It says the code belongs on a signed-in device and where to find the sign-in code |
| Anything else scanned on the sign-in screen | "这不是 Keduly 的登录二维码" |
| Camera access refused | The app asks for the camera itself before scanning; a refusal says where to allow it in the system settings |
| The sign-in code is expired or used | "二维码已失效" and "请在已登录的设备上重新生成后再扫" |
| The pasted text holds no approval link | "这不是授权链接" under the field |
| The link is for another server | "这个链接来自另一台服务器（host）", nothing is sent |
| Expired, used, refused or three wrong numbers | "授权链接已失效" and "请在那台设备上重新点「授权登录」" |
| Approved | "已允许": the other device signs in within seconds. Signing it out means changing the password in the web app |

## Phone apps

The iOS and Android apps are native and share one design: [mobile.html](mobile.html) shows its key
screens (including Habits and its rule/occurrence sheets) with the same three data sets as the
desktop mockup, in light and dark. The apps talk to the same server and account as the web app. The
web app at phone width drills down from the list picker into the active list (`‹ 事项`) rather than
stacking navigation above every page.

### Navigation

| Part | Rule |
|---|---|
| Tabs | Three: items, calendar, focus. Tapping the current tab returns to its first page |
| Items tab | A navigation stack whose root is the list of lists (Matrix, Today, Upcoming, Inbox, Habits, Done, then projects by area). The app opens with Matrix already pushed, so the back button reads "事项" |
| Bell | On the first page of each tab, with the number of things waiting. Not inside activity or settings |
| Gear | Only on the items root |
| Add | One round button beside the tab bar, on every page of the items and calendar tabs that has the tab bar; the focus tab, activity and settings have nothing to add. It never floats over the list. In the calendar it creates an event, elsewhere an item |
| Running timer | Away from the timer page, a strip above the tab bar shows the ring, the time left and the item; tapping it returns to the timer |
| Sheets | Item detail, new item, new event, scheduling and filing rise from the bottom. Activity and settings are pushed pages |

### Item row

| Element | Rule |
|---|---|
| Title | 17 pt, two lines at most, an orange "!" first when important |
| Facts | One line of 13 pt grey: project (left out on the project page), estimate, tomatoes or time spent, deadline. The deadline is red when overdue or due today. The project name gives way first when the line is too long |
| Right side | Only when it will be done: the scheduled time, the planned day, or "待定 14:00" in a dashed box. The countdown while it is the item being worked on |
| No play button | A tomato is started from the item sheet or the focus tab, not from the row |
| Checkbox | A rounded square, 44 pt of touch area |

### Pages

| Page | Rule |
|---|---|
| Matrix | The four quadrants stacked, each a heading with its axis in small grey type and a count; six items, then "显示其余 N 件" |
| Today | The date beside the title; the budget sentence; the first five events still ahead as single grey lines; then 逾期, 事项, 今晚, 习惯 |
| Habits | Week switcher (`‹ 近 7 天 ›`), completion summary, one card per active habit with its rule summary and an interactive 7-day circle strip, and a collapsed 已暂停 fold. Tapping a habit opens the rule sheet; tapping today's open circle marks it done; any other day opens the occurrence sheet |
| Project | Ring and name (three lines at most), notes, the summary line, due habits, the next two events, items under headings, "显示 N 件已完成". `···` offers 编辑项目, 归档项目 and 删除项目 |
| Item sheet | Checkbox and title, notes, the suggestion with its reason and 拒绝 / 接受, then one grouped list: 时间, 截止, 预计, 项目, 重要. 开始专注 is the main button; delete is under "···" |
| New item | Only the title is required. 今天, 截止, 预计, the project and 重要 are optional chips. Without a project it goes to the inbox; created inside a project or Today it starts there |
| Calendar, month | Month grid over the selected day's agenda. Today is red; the selected day is a filled circle. Up to three dots per day in project colours, hollow when tentative |
| Calendar, day and week | A strip of the week's seven days over one day's time axis; the week view is the same page. All-day events sit in their own row above the axis |
| Overlaps | Up to three lanes side by side; from the fourth event on, the third lane becomes one "+N 项" block that opens the list. A short event keeps a readable minimum height, and that height counts for collisions |
| Focus | Idle: the dial, the picked item (tap to pick another), the round, and 开始专注 fixed above the tab bar. Working: full screen, tinted with the project's colour, no tab bar, 收起 at the top left. Statistics are a pushed page from the top right |
| Empty pages | A heading and one or two lines of text. No illustration and no second button: the add button is already there |

### Platform differences

| Part | iOS | Android |
|---|---|---|
| Chrome | Large titles, a floating capsule tab bar, the add button beside it | Top app bar, Material navigation bar, the add button as a FAB above it |
| Sheets | Sheets with detents | Modal bottom sheets; the system back gesture closes the sheet first |
| Touch targets | At least 44 pt | At least 48 dp |
| Type | SF, Dynamic Type | The system font, font scale |

### Signing in

The first screen asks for the server address, the email and the password; registering is offered
when the server allows it. The app is a session like the web app's (see `docs/api.md`,
"Authentication") and keeps it in the system's secure storage. A `401` on any request clears it
and returns to this screen.

### First version

In: the ten screens with every action on them; Upcoming, Inbox, Done and search; creating,
editing, completing, scheduling and deleting items; creating, editing and deleting events;
creating and editing projects; accepting and rejecting suggestions; the activity page with undo;
the focus timer in all its states, its statistics and filing a session; settings for the name,
working hours, the focus lengths and signing out.

Not in the first version: offline writes, a saved copy of the data for starting without a
connection, push notifications, the lock-screen timer, home-screen widgets, signing in with a QR
code (since added, see "Signing in on another device"), the year view, focus sessions drawn on the calendar, dragging to reschedule, reordering,
areas and headings management, tokens and CalDAV set-up (done in the web app), and editing
recurring events (they are read-only, as in the web app). Without a connection the apps keep what
is on screen, say that the server cannot be reached and offer to retry; they do not queue changes.
The timer is the server's: a phone that is asleep does not ring when a tomato ends.

Settings end with the installed version. The Android release build also updates itself from the
GitHub releases: it reads `latest.properties` when it comes to the foreground (at most every six
hours) and when 检查更新 is tapped, mentions a newer release once, and downloads only when asked.
The APK must match the manifest's size and SHA-256, this app's package name and the promised
version code before it goes to the system installer, which also checks the signature. Debug builds
do not update themselves. iOS has no installs outside the App Store or Xcode, so it shows the
version only.

## Mac app

The Mac app is native (SwiftUI, macOS 26 and later). Its content follows [mockup.html](mockup.html),
which is already modelled on macOS Calendar and Things 3; this section only says what the Mac does
differently from the web app. It talks to the server like the phone apps and keeps nothing but the
session.

### Window

| Part | Rule |
|---|---|
| Structure | A sidebar and one main area. No third column: an item opens in place, an event in a popover on its block |
| Sidebar | The system's sidebar, with the mode switch on top; its contents per mode are those of the web app |
| Toolbar | The system's. Search in every mode, "+", the running timer's capsule and the bell; in the calendar also the view switch and ‹ 今天 › |
| Settings | The system's settings window (`⌘,`), so there is no gear |
| Running timer | The timer page takes the whole window, as on the web. 收起 returns to where one was |
| More windows | Every window has its own mode, list and calendar position. Two windows side by side are how an item is dragged from a list onto the calendar: items and calendar stay separate modes |
| Restoring | A window reopens where it was, mode, list and calendar view included |

### Signing in

Signing in through a device that is signed in is the first choice, since on a Mac the browser
usually is; the password is one click away.

| Step | Rule |
|---|---|
| First page | The server address and "授权登录", which Return presses. "用密码登录" and, where the server allows it, registering are links below. The address is remembered once a server has answered |
| Waiting | In the window itself, not a sheet: the 4 digits, large, and "在浏览器中授权", which Return presses. The QR code is there for a signed-in phone. The digits come before the browser because it covers them |
| Approved | The window comes to the front, signed in |
| The network drops while waiting | It keeps asking until the request expires |
| Expired or refused | The reason and "重新请求授权"; "返回" keeps the address |

### Pointer and keyboard

| Action | Rule |
|---|---|
| Click an item | Selects it. `⌘` and `⇧` extend the selection; the context menu and the 事项 menu act on all of it |
| Double-click, or Return | Opens the card in place. Esc, `⌘Return` or a click elsewhere closes it; text is saved as it is typed |
| Arrows, Space, `⌘⌫` | Move the selection, tick, delete (after asking) |
| Drag items | Onto a project, 收件箱 or 今天 in the sidebar; onto a time on the calendar, which schedules them; onto a day of the month view, which plans them for it |
| Drag on the time axis | Empty space makes an event of that length; a block moves, its lower edge resizes it. Steps of 15 minutes. The axis scrolls when the pointer nears its edge |
| Two-finger swipe sideways | The previous or next day, week, month or year |
| `⌘Z` | Undoes the last change made since the app was opened, through the activity log, and says which. In a text field it is the field's own undo |
| Menu bar | Every command is in the menus with its shortcut. A shortcut never fires while text is being typed, input method included |

### Beyond the window

| Part | Rule |
|---|---|
| Menu bar item | The mark; while a timer runs, the time left. Its panel has the timer, what is left today and the next event. It can be turned off |
| Quick entry | A global shortcut (`⌃⌥N`, can be changed) opens a small panel over any app: a title and optional chips. Return adds the item, Esc drops it. The default avoids `⌃Space` and `⌃⌥Space`, which switch input sources |
| Notifications | The end of a tomato and of a rest, with 休息, 再来一个 and 做完了 as actions, and the habit reminders. They arrive with every window closed |
| Closing the window | The app stays in the menu bar and keeps asking the server, once a minute instead of every 20 seconds. Waking the Mac asks at once |
| Time zone | The web app's question, asked once per zone |

### Not in the first version

Widgets, Shortcuts and Spotlight (the CLI already serves automation), an offline copy, reordering by
hand, tokens and CalDAV set-up (Settings links to the web app), and updating itself.

## Edge cases

The mockup has a "设计稿演示数据" switch at the bottom of the sidebar (for the mockup only, not a
product feature) that swaps the sample data between ordinary, crowded and empty.

### Long text

| Case | Handling |
|---|---|
| Long item title | Two lines in a list, then an ellipsis; shown in full in the card |
| Long item notes | Only in the card, wrapped in full |
| Long project name | One line with an ellipsis in both sidebars, full name on hover; the project page title may wrap |
| Long event title | Up to three lines when the block is an hour or taller, otherwise one line; one line in month view; full title on hover |

### Large numbers

| Case | Handling |
|---|---|
| A project with dozens of items | Headings fold, and show their open count; items finished earlier collapse into "显示 N 件已完成" at the bottom |
| An item just checked off | Stays in place, shown as done, so the tick can be undone; it is folded away on the next visit |
| Many projects | The sidebar groups them by area and scrolls |
| A large inbox or Today count | Counts above 99 show as "99+" |
| Many events today | Today lists the first 5, then "还有 N 个日程，在日历里查看" |
| A crowded day in month view | 4 rows per cell, then "还有 N 项" |
| Many suggestions | The bell panel lists them one by one; its heading offers "全部接受", which can be undone in one step |

### Nothing at all

| Case | Handling |
|---|---|
| An empty Today, Upcoming, Done, Inbox or project | Each says what it is for and what to do next. Never a blank screen |
| No projects yet | The sidebar shows the lists and "新建项目"; the calendar sidebar says "还没有项目" |
| No activity | The panel says so, and the bell has no badge |

### Unusual times

| Case | Handling |
|---|---|
| Overlapping events | A cluster of overlaps shares the column side by side, in as many lanes as it needs. In week view, three lanes or more show the title only |
| Very short events (15 minutes) | A minimum readable height, with title and time on one line |
| All-day and multi-day events | Day view has an all-day strip on top; week view has a row under the dates in which an event spans the days it covers; month view shows a coloured bar on each day |
| Early-morning and late-night events | The time axis covers all 24 hours and scrolls, opening at about 07:30 |
| Not enough time today | Today's summary ends in "排不下"; when working hours are full it says so. Important items lead the list, so what to protect is at the top. Overlapping events are not counted twice |

### Unusual states

| Case | Handling |
|---|---|
| Overdue item | A red "逾期 N 天" on the right; Today lists overdue items first, under their own heading |
| Item without an estimate or a project | Both allowed. Without a project it is in the inbox |

### Focus

| Case | Handling |
|---|---|
| Long item title | Two lines under the dial; one line with an ellipsis in the sidebar and the toolbar capsule; on a phone the capsule shows the ring and the time only |
| Many items today | The sidebar list scrolls |
| Far over the estimate, or no estimate | "7/1", or just the count. No colour |
| A day without tomatoes | An empty column in the chart; the streak ends there |
| No sessions at all | Statistics say so and what to do; the timer page still works |
| No items at all | Free focus is the only choice and is picked |
| Several tomatoes in a row without a time block | One block each, with the rests as gaps between them |
| A session only partly inside its item's time block | A line: the block beside it already says what it was |
| Free focus never filed | It stays "自由专注" under 未归项目; nothing asks for it |
| The project of filed free focus is deleted | The session keeps its title and goes back to 未归项目 |
| A session's item is done, or not one of the project's open items | The popover still shows it as the choice |
| No projects, or nothing planned today | The popover's lists hold only 未归项目 and 不记到事项上; the title still works |
| Only given-up sessions on an item | The row says "已用 12 分钟" instead of a tomato count |
| The page was closed when time ran out | The tomato was still earned on the server at its planned end; the page shows the "what next" state on the next visit |

### Not designed yet

| Case | Intended handling |
|---|---|
| Sync failure or offline (web app) | A status and a retry entry at the bottom of the sidebar; local changes are kept. The phone apps follow "Phone apps" |
| A stale suggestion (its time has passed or the slot was taken) | Marked invalid and no longer directly acceptable |
| Multi-day events in month view | Drawn as one segment per day today; ideally one continuous bar |
| Time up on a phone | A web page cannot ring once it is closed; a reliable reminder needs push notifications |
| Correcting a session | Deleting or shortening a wrong record (forgot to stop before leaving) |
| Statistics beyond 7 days | Weeks, months, and a comparison with the previous period |

## Loading on demand

Data grows for as long as the product is used, so the interface must not fetch everything at
once. On opening, fetch only what is on screen; fetch the rest when the user gets there.

Fetched on opening:

| What | Why |
|---|---|
| Today's and this week's items and events | The first screen needs them |
| The project list and the counts in the sidebar | The server computes the counts; they are not derived by fetching every item |
| Each project's progress | Only a ratio is needed |

Fetched on arrival:

| Place | How | Batch |
|---|---|---|
| Done | Grouped by month; scrolling to the bottom fetches the next month back, with placeholder rows meanwhile; the end says "已经到最早的一件了". The heading shows the total | one month |
| Matrix | The first 6 items per quadrant | 18 |
| Finished items in a project | Collapsed; fetched when "显示 N 件已完成" is clicked | 10, then 30 |
| Inbox | The first 20 | 60 |
| Upcoming | The current month, then a button for the next | one month |
| Activity | The most recent few, then "更早的动态" | one batch |
| Calendar | Only the visible range, with the neighbouring ranges prefetched so paging feels instant; the year view fetches a count per day, not the events | one range |
| Search | Runs on the server over everything, never over what happens to be loaded | one page |

Lists that only grow and that people scroll through (Done) load on scroll. Everything else uses an
explicit button, so the page never gets longer when the user does not expect it.

## Visual language

Modelled on macOS Calendar and System Settings, so that it does not look out of place next to
Apple's own apps.

| Part | Reference | Approach |
|---|---|---|
| Sidebar | Calendar, Things 3 | A floating translucent panel with an 18 px radius; the mode switch on top |
| Titles | Calendar | A bold date with the weekday in light grey, tight letter spacing |
| Toolbar | Calendar | Capsule controls: previous and next around a red "今天" |
| Time axis | Calendar | Events are tinted with a rounded bar on the left and text in a darker shade of the same colour. The current time is a red line with a red capsule; today's date is a red circle; weekend columns are slightly grey |
| Items | Things 3 | See "Items mode". The sidebar is a quiet text list, not coloured tiles |
| Activity, Settings | Calendar's inbox, System Settings | Activity is a translucent popover under its toolbar button. Settings are rounded grouped lists with a coloured square icon on each row and a line of small print under each group |
| Popovers | System popovers | Translucent, 14 px radius, a springy scale-in, capsule buttons |
| Web app at phone width | iOS | A floating translucent capsule tab bar with three entries |

| Topic | Rule |
|---|---|
| Type | System fonts (SF Pro, PingFang). Titles 28 px bold, body 15 px |
| Colour | Apple's system colours with their dark-mode counterparts |
| Project colours | Blue, indigo, orange, teal, green, pink, purple, brown. One per project; used for calendar blocks and checkboxes |
| Accent | The icon's cobalt, `#2867D6` (`#6C9DFF` for text on dark): every clickable action, and nothing else. System blue is only a project's colour |
| Red | Only the current time, today, and deadlines |
| Orange | Only "important" |
| Tentative (agent suggestion) | Same position and size as a normal entry, with a dashed outline, a very light fill and the label "待定" |
| An event proposed to move away | Faded and struck through at its old place; tentative at the new one |
| Translucency | Only the sidebar, popovers, the HUD and the phone tab bar. Never the content area |

Light and dark are both supported, following the system by default.

## Directions that were tried and rejected

| Version | Approach | Feedback |
|---|---|---|
| 1 | Rounded cards, a purple agent-suggestion card, coloured tags, a subtitle under every heading | Looks AI-generated |
| 2 | A paper planner: serif headings, a ruler, a strip of cells, hatching, red stamps | Harder to use, and fussy |
| 3 | White background, hairlines, a plain sidebar | Nowhere near Apple's design; none of its character |
| 4 | Apple style, but five pages (today, week, tasks, activity, access) and sidebar tiles that each led to a different kind of page | Has the Apple character, but the pages combine oddly |
| 5–6 | One screen: tasks (later with projects) on the left, calendar on the right | The two halves still sit oddly together; items and calendar should be separate |
| 7, items mode | Copied Apple's Reminders: coloured tiles, round checkboxes, flat project lists | Reminders itself is not good; no need to copy it |

## Habits

Keep the three modes. Habits sits in the Items navigation and native list root with its own
`repeat` icon. Both [mockup.html](mockup.html) and [mobile.html](mobile.html) are the single design
contract for habits (the earlier concept sketch `habits.html` is retired).

### The Habits page

One row per active habit replaces separate rule and flat-history lists:

| Part | Rule |
|---|---|
| Header | "习惯" (no explanatory subtitle), and a week capsule (`‹ 近 7 天 ›`, or a date range when paged back) stepping 7 days at a time (`basis=plan`). Forward stops at the last 7 days |
| Summary | `完成 X/Y` (plus ` · 跳过 Z` only when non-zero). Future days are excluded; never hard-code a denominator of seven |
| Habit row | Project colour dot, title (up to two lines), compact schedule line (`每天 · 18:40 · 20 分钟`, bell icon when reminded), and an interactive **7-day circle strip** (`一..日`): filled circle with `✓` (done), dashed circle with `−` (skipped), soft outline (missed), crisp interactive ring (open today), faint disabled circle (future), minimal `·` dot (off day) |
| Paused habits | Folded under a quiet `已暂停 (N)` disclosure at the bottom, preserving history instead of destructive deletion |
| Rule editor | Expands in place as a card on web or rises as a bottom sheet on phones (never raw alert dialogs or raw `HH:MM` text inputs): title, notes, **7 horizontal weekday pills** (`一..日`), time toggle with native time picker, duration presets (`时间点`, `15 分钟`, `30 分钟`, `45 分钟`, `1 小时`, custom), `次日凌晨，算作当天` switch, reminder picker (`不提醒`, `准时`, `提前 5/15/30 分钟`), area-grouped project picker, and pause/resume. Rule edits apply from tomorrow |

### Habits across Today, Project and Calendar

- **Row grammar**: Due habits in Today and Project pages use the exact same row layout
  and rounded-square checkbox as items (tinted by project colour, falling back to purple; dashed
  `−` when skipped; disabled when future). The subtitle shows `↻`, project name (omitted on
  Project), duration and completion/skip state — never raw `YYYY-MM-DD` ISO dates. The right side
  shows only the clean wall-clock time (`18:40`, `次日 00:00` or `今天 00:00`, blank when untimed).
- **Occurrence controls**: Clicking today's open circle marks it done. Clicking a habit row or any other day circle opens the occurrence card (web) or
  occurrence bottom sheet (phones): mark done, skip, undo, reschedule this occurrence only
  (`仅这次改期`, explicit date and time pickers within 7 days), adjust actual completion time
  (`实际完成时间`, never in the future), or jump to rule editing (`修改规则`).
- **Calendar projections**: Timed habits appear on the day and week axis with `item_done` reflecting
  completion, a checkbox for direct tick/untick and a subtle `↻` mark. Clicking opens a dedicated
  habit popover (web) or occurrence sheet (phones).
- **Isolation**: Missed habits never become overdue items, and ordinary task counts and project
  progress exclude habit records.
- **Reminders**: Local reminder opt-in lives cleanly in Settings alongside Focus reminders, with
  platform-accurate limits (web requires an open tab; native schedules up to 60 reminders over 14
  days after sync; offline devices may still alert; scheduling is not delivery, and neither
  notifications nor focus timers complete a habit). The Habits page only shows a quiet one-line
  prompt when an active habit has a reminder configured while local reminders are off.
