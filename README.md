<p align="center">
  <img src="lockwidgets/docs/logo.png" width="96" alt="Lock Widgets logo: three stacked capsule widgets">
</p>

<h1 align="center">Lock Widgets</h1>

<p align="center">
  A glanceable dashboard for the Windows 11 lock screen and desktop.<br>
  AI usage meters, music, tasks, GitHub, weather, world clocks and a pixel pet.<br>
  Built only on what Windows already ships: PowerShell 5.1 and Microsoft Edge.
</p>

<p align="center">
  <img src="lockwidgets/docs/screenshot-terminal.png" width="49%" alt="Terminal theme: status line, music, calendar, world clock board, AI usage meters, GitHub status and Todoist list">
  <img src="lockwidgets/docs/screenshot-pills.png" width="49%" alt="Pills theme: capsule widgets for music, weather, world clocks, notifications, AI usage, tasks and GitHub">
</p>
<p align="center"><sub>Terminal and Pills themes, with sample data. The large clock is drawn here for the picture; on the lock screen Windows draws its own.</sub></p>

---

## Features

- **Lock screen dashboard.** Widgets are drawn into a picture and set as the lock screen every 10 minutes, at sign-in and when you lock the PC.
- **Live lock screen (optional).** While the PC is locked and the screen is on, the picture is redrawn every 3, 5 or 7 seconds, so music and CPU move on the lock screen too.
- **Live desktop widgets.** The same widgets run live on the desktop, behind your windows, with their own layout. The clock ticks, music updates every second, and data refreshes every few minutes.
- **AI usage meters.** Claude (5-hour and weekly, read from Claude Code's status line), Codex (read from the Codex CLI's local logs) and Grok (typed in).
- **Music.** Spotify and other media players via Windows' media sessions, with a fallback that reads Spotify and YouTube window titles. Connect Spotify to get the progress bar and cover without Windows' own media player on the lock screen. Play, pause, next and previous on the desktop.
- **GitHub.** Review requests, notifications, contribution streak and CI status for one repo.
- **Weather, system and battery.** Weather from Open-Meteo (no API key), plus CPU, memory and battery.
- **Tasks.** From [Todoist](https://todoist.com) (today and overdue, synced with your phone), or a plain `tasks.txt` list.
- **Next meeting.** From Google Calendar, or any calendar with an iCal address.
- **World clocks.** Pick cities from a list. They show as a departures board on Terminal, or a compact pill on Pills.
- **Pixel pet.** A small animated companion that reacts to your data, walks along the taskbar and sleeps at night.
- **Notification summary (optional).** On the desktop, a local [Ollama](https://ollama.com) model sums up your unread notifications in one line. Nothing leaves the PC.
- **Fits any screen.** Widget size follows Windows' display scaling, so a laptop at 150% gets bigger widgets. Or pick a size.
- **Two themes.** *Pills*: dark capsules placed in nine spots around the screen. *Terminal*: a monospace console look that dims the wallpaper.
- **Settings window.** Pick the theme, widgets and spots for the lock screen and the home screen separately, with a live preview.
- **Fail-safe pipeline.** A widget whose source fails is hidden, never faked, and a bad run keeps the last good lock screen.

## Requirements

- Windows 11 (Windows 10 may work but is untested)
- Windows PowerShell 5.1 and Microsoft Edge, both built in
- Optional: [Claude Code](https://claude.com/claude-code), the [Codex CLI](https://github.com/openai/codex), or the [GitHub CLI](https://cli.github.com) for automatic connections; a Todoist, Google Calendar or Spotify account; [Ollama](https://ollama.com) for the notification summary

Nothing else is installed. There is no Python, Node or .NET SDK at runtime.

## Install

1. Turn off Windows' own lock screen extras, or they cover the widgets. Go to **Settings › Personalization › Lock screen**:
   - Set *Personalize your lock screen* to **Picture**.
   - Untick *Get fun facts, tips, tricks, and more*.
   - Set *Lock screen status* to **None**.
2. Put a photo named `wallpaper.jpg` in the `lockwidgets` folder.
3. Double-click **`lockwidgets\install.bat`**.

The installer:

- copies the app to `%LOCALAPPDATA%\LockWidgets`;
- registers a scheduled task named `LockWidgets`;
- starts the desktop widgets;
- draws the first lock screen;
- opens the settings window.

Press <kbd>Win</kbd> + <kbd>L</kbd> to see the result.

To remove it, double-click **`uninstall.bat`**. It removes the task and the shortcuts and restores your wallpaper and your Claude Code status line. Your settings are kept.

## Usage

These are in the `lockwidgets` folder.

| File | What it does |
| --- | --- |
| `install.bat` | Installs or updates, and keeps your settings |
| `update-now.bat` | Redraws the lock screen right away |
| `settings.bat` | Opens the settings window (also on the desktop shortcut and the tray icon) |
| `connect-github.bat` | Connects GitHub through the GitHub CLI, or with a pasted token |
| `uninstall.bat` | Removes the scheduled task and the desktop widgets |

Right-click the tray icon to open Settings, hide the widgets or the pet, refresh, or quit.

## Configuration

Everything lives in `lockwidgets/settings.txt`. Each line is `name = value`, and a blank value hides that widget. The settings window edits the same file.

| Setting | Values | Purpose |
| --- | --- | --- |
| `theme`, `home_theme` | `pills`, `terminal` | Lock screen theme, and the home screen theme (blank means the same) |
| `show`, `home_show` | `all` or a list, e.g. `claude, music, github` | Which widgets appear |
| `<widget>_place`, `<widget>_home_place` | `top-left`, `top-middle`, `top-right`, `below-clock`, `middle-left`, `middle-right`, `bottom-left`, `bottom-middle`, `bottom-right` | Where each widget goes (Pills theme) |
| `music_style` | `pill`, `card` / `line`, `block` | Music look for Pills / Terminal |
| `claude_session`, `claude_weekly` | `auto` or a % | Claude usage |
| `codex_session`, `codex_weekly` | `auto` or a % | Codex usage |
| `grok_day`, `grok_month` | a % | Grok usage |
| `github_repo` | `owner/name` | Repo for CI status |
| `weather_lat`, `weather_lon` | numbers | Weather location |
| `home_clock`, `world_clocks` | `Name\|Windows time zone\|CODE`, comma-separated | World clocks (the settings window picks them for you) |
| `pet`, `pet_scale` | a folder name in `pets/`, e.g. `nyx`; `1`–`6` | Which pet, and its size |
| `quiet_start`, `quiet_end` | `HH:mm` | Hours when the pet sleeps |
| `desktop`, `desktop_pet` | `yes`, `no` | Live desktop widgets and pet |
| `lock_live` | `off`, `3`, `5`, `7` | Redraw the lock screen every few seconds while locked (needs the desktop widgets running) |
| `widget_size` | `auto`, `100`, `115`, `130` | Lock screen widget size; `auto` follows Windows display scaling |
| `ollama_model` | an installed Ollama model, or blank | Desktop notification summary; blank turns it off |
| `refresh_minutes` | number | How often the lock screen redraws |
| `clock_box` | `left,top,right,bottom` in % | Area kept clear for the Windows clock |
| `set_method` | `winrt`, `csp` | How the lock screen is set (`csp` needs admin) |

Without Todoist, tasks go in `tasks.txt`, one per line. Prefix a finished task with `[x]`.

Connect Spotify, Todoist and Google Calendar under **Connections** in the settings window. For Spotify, create a free app on the [Spotify developer dashboard](https://developer.spotify.com/dashboard) with the redirect URI `http://127.0.0.1:8974/callback`, paste its Client ID and click *Sign in to Spotify* (no client secret is needed). For Todoist, paste your API token (Todoist › Settings › Integrations › Developer). For Google Calendar, paste the *Secret address in iCal format* (Google Calendar › Settings › your calendar › Integrate calendar).

## How it works

```
Scheduled task (every N min, at logon, on lock)
  └─ app/update.ps1
       1. settings.ps1   read settings.txt
       2. collect.ps1    gather data              → output/state.json
       3. pet.ps1        choose the pet's pose    → "pet" block in state.json
       4. render.ps1     Edge headless renders app/template/render.html → output/lock_<time>.png
       5. setlock.ps1    set the PNG as the lock screen (WinRT LockScreen API)

Desktop: app/desktop.ps1 (WPF), a transparent window behind all others, plus a tray icon
Live lock screen: desktop.ps1 draws the same layout with WPF while locked and sets it (no Edge);
  the scheduled task then only refreshes the data
```

Each step reads the previous step's output, so you can run and check each one on its own.

**Windows limits.** Third-party apps can only set a still image on the lock screen. That is why the lock screen is a picture, redrawn on a schedule or every few seconds in live mode, and the clickable widgets are on the desktop. Windows always draws its own clock on the lock screen, so the layout keeps that area clear.

## Project layout

Everything is in `lockwidgets/`:

```
app/            PowerShell scripts, the HTML template, the app icon
  template/     render.html plus sample states for testing
pets/           pet sprite sheets and their JSON definitions (frame size, anchor, counts)
design/         reference mockups for both themes
tools/          dev-only checks and sprite tools (never needed at runtime)
docs/           README assets
*.bat           double-click entry points
settings.txt    default settings
tasks.txt       sample task list
```

## Development

The checks are PowerShell scripts in `lockwidgets/tools/`. Run them with Windows PowerShell from the `lockwidgets` folder:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools\check-template.ps1    # renders both themes from sample data
powershell -NoProfile -ExecutionPolicy Bypass -File tools\check-collect.ps1     # state.json for good, blank and bad settings
powershell -NoProfile -ExecutionPolicy Bypass -File tools\check-render.ps1      # PNG sizes, sharp pixel art, pruning
powershell -NoProfile -ExecutionPolicy Bypass -File tools\check-pet.ps1         # pet states and zones
powershell -NoProfile -ExecutionPolicy Bypass -File tools\check-desktop.ps1     # desktop widgets, drawn off screen
powershell -NoProfile -ExecutionPolicy Bypass -File tools\check-settings-ui.ps1 # settings window, scripted save
powershell -NoProfile -ExecutionPolicy Bypass -File tools\check-github.ps1      # token storage and GitHub collection
powershell -NoProfile -ExecutionPolicy Bypass -File tools\check-claude.ps1      # Claude Code status line hook
powershell -NoProfile -ExecutionPolicy Bypass -File tools\check-calendar.ps1    # calendar repeats, time zones, next event
powershell -NoProfile -ExecutionPolicy Bypass -File tools\check-spotify.ps1     # Spotify answers faked: song, time, cover, errors
```

Screenshots are written to `output/`, which is git-ignored. GitHub Actions runs every check on each push (`.github/workflows/checks.yml`).

Contribution rules:

- Scripts must run on **PowerShell 5.1**: no `??`, no ternary, no `-Parallel`.
- Write files as UTF-8 without a BOM, and keep scripts ASCII.
- A failing data source must return `$null` and log one line. Never show placeholder data.
- Never draw over the Windows clock area (`clock_box`).
- Pet art is data-driven. Read sizes from `pets/<id>/<id>.json` and never hard-code them.

## Privacy and security

- Everything runs locally. Network calls go only to the services you turn on: GitHub, Todoist, Spotify, your calendar's address, Open-Meteo, BigDataCloud (only when you click *find my location*) and Google Fonts.
- **The GitHub token** comes from the GitHub CLI at each refresh, or is saved encrypted with Windows DPAPI in `github.dat`, readable only by your Windows account. It is never logged or written to `state.json` or a picture.
- **The Todoist token, the Spotify sign-in and the calendar's secret address** are saved the same way, encrypted in `todoist.dat`, `spotify.dat` and `calendar.dat`. Only the next three events are kept on disk, never the whole calendar. These files only work for the Windows account and PC that made them: connect again on another PC.
- **The notification summary** is written by Ollama on this PC and shown only on the desktop. The lock screen shows notification counts and app names, never message text.
- AI usage is read from local files (the Claude Code status line, the Codex CLI logs). No credentials are read.
- `connect-claude.ps1` backs up Claude Code's `settings.json` before changing its status line, and `uninstall.bat` restores it.

If you put a token in `settings.txt` yourself, don't commit that file.

## Credits

- Claude and OpenAI logos from [Simple Icons](https://simpleicons.org) (CC0); Grok logo from [LobeHub Icons](https://github.com/lobehub/lobe-icons) (MIT). Claude, Codex, OpenAI, Grok, GitHub, Spotify and YouTube are trademarks of their respective owners. This project is not affiliated with them.
- Weather data by [Open-Meteo](https://open-meteo.com).
- Fonts: Inter, Geist Mono and Doto via Google Fonts.

## License

[MIT](LICENSE). The pet sprites and the logo are covered by the same license.
