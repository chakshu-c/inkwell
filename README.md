# Inkwell

A study timer that sits in the bottom corner of your Mac's screen, about as big as a fingertip.
It's a small well of ink that runs down while you focus and fills up again while you rest. You
tell it what you're working on, it asks afterwards whether you did it, and all of it ends up in
a diary you can flip through and on a graph.

![The small timer in the corner of a desktop with its controls open, a page turning in the diary, a month of study on the graph, and the full-screen timer](Support/preview.png)

- It stays above every app, full-screen ones included, and you can put it in any corner.
- It can fill the whole screen, or lie over your work as a see-through tint, when you want that.
- It counts what you study towards a daily goal and graphs your week, month or year by subject.
- More than 100 settings change how it looks, sounds and behaves.
- Everything stays on your Mac. There's no account, and the app never uses the internet.

## Install

You need macOS 14 or later and Apple's free Command Line Tools. If you don't have the tools,
`xcode-select --install` fetches them. You don't need Xcode.

Paste this into Terminal and press Return:

```bash
git clone https://github.com/chakshu-c/inkwell.git ~/inkwell && ~/inkwell/install.sh
```

That puts the code in a folder called `inkwell` in your home folder, builds the app (about a
minute the first time), copies it to Applications and opens it. From then on, open Inkwell like
any other app. It has no Dock icon; look for the small well in the menu bar.

To get a newer version later:

```bash
git -C ~/inkwell pull && ~/inkwell/install.sh
```

Your log, diary and settings are kept elsewhere, so updating never touches them.

There's no ready-made app to download, because macOS blocks downloaded apps whose maker isn't
registered with Apple. One you build yourself opens normally.

## Use it

1. **Click the timer in the corner.** It asks what you're working on. Type a short phrase, such
   as "Problem set 7, questions 3 to 6", and press Return. The block starts.
2. **Study.** The number is the minutes left. Nothing covers your work.
3. **Say how it went.** When the block ends you hear a sound and your break starts. Inkwell asks
   whether you finished. If you didn't, the phrase stays for the next block.

### The timer in the corner

| Do this | And it |
| --- | --- |
| Click it | Starts, pauses or resumes |
| Point at it | Opens its controls, with your phrase and the exact time |
| Drag it | Moves, and settles into line near an edge |
| Option-click it | Goes full screen |
| Right-click it | Offers sizes, corners, subjects and everything else |

It stays above every app, full-screen ones included. It only takes the keyboard while it's
asking you for a phrase, and gives it straight back.

### What you're working on

The phrase shows whenever you point at the timer. In Settings you can also keep it in view all
the time, be reminded of it every few minutes, be asked before every block, or not be able to
start without one. The clock beside the field lists things you worked on before.

### The Inkwell window

Open it from the menu bar icon, or from the timer's controls.

- **Today** has the timer, your phrase, what you've done so far, and anything still open from
  the last three weeks, ready to pick up again.
- **Diary** is a book with a page for every day you studied: what you worked on, when, for how
  long and how it went, with room to write underneath. Drag the edge of a page to turn it, click
  the edge, swipe with two fingers, or use the arrow keys. Right-click a line to change its words.
- **Graph** shows the last 7 days, 30 days, 12 weeks or 12 months, with your goal, your subjects
  and every session. Point at a bar for the details. You can add studying you did without the
  timer, correct a session, or export it all as a spreadsheet.
- **Friends** is an empty page for now. Nothing works there yet.

### Bigger, when you want it

**Full screen** hides everything else, which suits studying from paper. **See-through** lays a
light tint over your work that you click and type straight through. Switching lasts until that
block or break is over. To get one of them every time, go to Settings, then Full screen.

### Shortcuts

These work in every app. You can change them in Settings, and set four more.

| Keys | What they do |
| --- | --- |
| ⌃⌥⌘P | Start, pause or resume |
| ⌃⌥⌘W | Say what you're working on |
| ⌃⌥⌘D | Open the diary |
| ⌃⌥⌘I | Show or hide the timer |
| ⌃⌥⌘M | Full screen and back |
| ⌃⌥⌘S | See-through and back |

⌃ is Control, ⌥ is Option and ⌘ is Command. On the full-screen timer, Space starts and pauses,
and Esc shrinks it into the corner.

## Settings

There are more than 100 things to change, so there's a search field. Everything takes effect as
you change it. "Reset this page" at the bottom undoes the changes on that page.

| Page | What you can change |
| --- | --- |
| Timer | Block and break lengths, counting up instead of down, going into overtime, warnings before the end, your daily goal, days off, and pausing when you step away |
| What I'm working on | When it asks, the question itself, whether you can start without an answer, reminders, and where the phrase shows |
| Mini timer | Size from 4 to 40 mm on a 16-inch MacBook Pro, width, corners, ink or a ring, rim, shadow, strength, what it says, where it sits, and what a click, an option-click and pointing do |
| Full screen | Which form you get while focusing, on breaks and before you start, and every detail of the full-screen and see-through timers |
| Look | Ready-made looks and your own, 11 inks or any colour, the paper, the numerals in any font you have, how much things move, and whether the ink runs out or fills up |
| Diary | Paper, cover, handwriting, how pages turn and how fast, and what goes on a page |
| Graph | The goal line, subjects in their own inks, and which day weeks start on |
| Subjects | Add, rename, remove, and give each an ink |
| Sounds | What plays when, how loud, and whether it repeats until you notice |
| Shortcuts | All ten |
| General | The menu bar, opening at login, and your files |

## Change the code

Edit a file, then run `~/inkwell/install.sh` again to swap in your version. If you keep the
folder somewhere else, drag `install.sh` from it into Terminal and press Return.

| To change | Look in |
| --- | --- |
| Starting values for every setting | [Preferences.swift](Sources/InkwellUI/App/Preferences.swift) |
| What's in Settings | [SettingsCatalogue.swift](Sources/InkwellUI/Settings/SettingsCatalogue.swift) |
| Inks and papers | [InkTheme.swift](Sources/InkwellUI/Look/InkTheme.swift) |
| Numerals | [Typeface.swift](Sources/InkwellUI/Look/Typeface.swift) |
| The small timer | [MiniWell.swift](Sources/InkwellUI/Overlay/MiniWell.swift) and its controls, [MiniPlate.swift](Sources/InkwellUI/Overlay/MiniPlate.swift) |
| The full-screen timer | [Face.swift](Sources/InkwellUI/Overlay/Face.swift) |
| A page of the diary | [DiaryPage.swift](Sources/InkwellUI/Diary/DiaryPage.swift) |
| How a page bends as it turns | [Leaf.swift](Sources/InkwellUI/Diary/Leaf.swift) |
| The graph | [StudyChart.swift](Sources/InkwellUI/Progress/StudyChart.swift) |
| The Friends page | `FriendsScreen` in [MainScreen.swift](Sources/InkwellUI/Main/MainScreen.swift) |
| The rules of the timer | [TimerEngine.swift](Sources/InkwellCore/TimerEngine.swift) |

To add a setting, give it a starting value in `Preferences.swift` and a line in
`SettingsCatalogue.swift`. The search finds it by itself.

Once you've used the app, your saved settings win over new starting values. The Reset button in
Settings, General, goes back to them.

The commands below only work from inside the folder, so go there first with `cd ~/inkwell`.

`./test.sh` checks the timer, the log, the diary, the colours and the settings. To try a build
without touching your real log:

```bash
./build.sh
```

```bash
INKWELL_DATA_DIR=/tmp/inkwell-test ./Inkwell.app/Contents/MacOS/Inkwell
```

## How it works

- **The timer on your screen** is a borderless window one level above the menu bar and Dock, set
  to join every Space, including other apps' full-screen ones. See
  [OverlayController.swift](Sources/InkwellUI/Overlay/OverlayController.swift).
- **Movement** is handed to macOS all at once, as a plan: where the ink goes and how long it
  takes. The system plays it, so it stays smooth when the app is busy, and Inkwell itself uses
  about 1% of one processor core while it counts. See
  [InkBody.swift](Sources/InkwellUI/Overlay/InkBody.swift).
- **The time** comes from the system clock, not from counting ticks, so it stays right when the
  Mac is busy. Locking the Mac or letting it sleep pauses your block, and time asleep never
  counts as study.
- **The block you're in** is saved every 15 seconds, so even a crash costs you no more than that.
- **Memory and battery** hardly notice it. It takes about 30 MB, or 50 to 100 MB once you've had
  its windows open, and while it counts it draws less than a thousandth of the power a MacBook
  Pro uses with its screen on. The screen itself is what uses battery, and Inkwell keeps it on
  during a block. To change that, go to Settings, then Timer.

## Your data

Everything is in `~/Library/Application Support/Inkwell/`, and nothing leaves your Mac.

| File | What's in it |
| --- | --- |
| `study-log.json` | Your sessions and subjects |
| `diary.json` | What you wrote on the diary's pages |
| `settings.json` | Your settings |

Settings, General, exports your sessions as a spreadsheet, the diary as text, and your settings
as a file you can use on another Mac.

To remove Inkwell, quit it from the menu bar icon, then delete it from Applications along with
that folder.

## Where the ideas came from

These helped shape the app. The code here was written from scratch.

- [TomatoBar](https://github.com/ivoronin/TomatoBar): lives in the menu bar, with a shortcut that works anywhere and a log you can read
- [Twenty](https://github.com/AMSTAGU/Twenty): breaks that fill the screen, on every display
- [TimeMate](https://github.com/homielab/timemate): a daily goal, exporting your statistics, and pausing when you lock the Mac or step away
