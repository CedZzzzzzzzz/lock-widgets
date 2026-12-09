LOCK WIDGETS
============

Lock Widgets puts your photo, AI usage meters, tasks, GitHub, weather, system status and a small
pixel cat on your Windows 11 lock screen. It refreshes every 10 minutes, when you sign in, and
when you lock the PC. It uses only what Windows already has (PowerShell and Microsoft Edge).


SET UP (once)
-------------
1. Turn off Windows' own lock screen extras, or they cover the widgets:
   Settings > Personalization > Lock screen
     - "Personalize your lock screen": choose Picture (not Windows spotlight or Slideshow)
     - Untick "Get fun facts, tips, tricks, and more on your lock screen"
     - "Lock screen status": choose None
     - Turn off "Widgets" on the lock screen, if you see that option
2. Double-click install.bat.
   It copies Lock Widgets to your user folder, sets up the automatic refresh, draws the first
   lock screen and opens the Lock Widgets window. A "Lock Widgets" icon appears on your desktop.
3. Press Windows + L to see it.


LIVE DESKTOP WIDGETS
--------------------
Windows only lets apps put a still picture on the lock screen, so the lock screen updates when
you lock the PC and every few minutes. On the desktop the same widgets are live: the clock ticks,
the music bar moves, CPU and music update every 5 seconds, GitHub, Claude, weather and tasks every
2 minutes. The cat walks along the taskbar on top of your windows and steps aside during
full-screen videos and games. They start when you sign in. Right-click the Lock Widgets icon in the tray
(near the clock) for Settings, Hide widgets, Hide pet or Quit. Turn either off in the Desktop
section of the Lock Widgets window. While the PC is locked or the screen is off, the desktop
widgets and the cat rest, to save power.


LIVE LOCK SCREEN
----------------
In the Lock Widgets window, Look > "Live lock screen", pick Every 3, 5 or 7 seconds. While the
PC is locked and the screen is on, the lock screen picture is then redrawn that often, so the
music bar and CPU move there too. It needs the desktop widgets running (they start when you
sign in). It stops while the screen is off.


CHANGE THINGS
-------------
Double-click the Lock Widgets icon on your desktop (or settings.bat in the folder). In that window
you pick the theme, which widgets show and where, connect Claude Code and GitHub, find your city
for the weather, choose a wallpaper and edit your tasks. Click "Save and update lock screen".

Everything the window changes lives in plain files, so you can also edit them in Notepad:

  settings.txt   theme, AI usage numbers, GitHub token, weather place, pet and more.
                 Each line is "name = value". Leave a value blank to hide that widget.
  tasks.txt      your task list, one per line. Put [x] in front of a finished task;
                 the cat is happy when you finish one.
  wallpaper.jpg  your photo. Replace it with any picture named wallpaper.jpg.

Choose widgets and where they go (in settings.txt):
  show = claude, github          only these widgets (add pet for the cat; "all" shows everything)
  claude_place = middle-right    spots: top-left, top-middle, top-right, below-clock,
  github_place = bottom-right           middle-left, middle-right, bottom-left, bottom-middle, bottom-right

After saving, double-click update-now.bat to refresh right away and see the new picture.

Notes
  - Claude usage: if you use Claude Code on this PC (Pro, Max or Ultra plan), install.bat
    connects it and your real 5-hour and weekly usage updates after each Claude Code reply.
    Usage on claude.ai counts too, but shows after your next Claude Code reply. Without Claude
    Code, type the % from claude.ai's usage page into claude_session and claude_weekly.
    install.bat changes Claude Code's status line setting for this (a backup is kept as
    settings.json.lockwidgets-backup); uninstall.bat puts it back.
  - Grok usage: type the % into grok_day and grok_month.
  - Codex usage: "auto" reads the Codex CLI's logs on this PC. If you don't use the CLI here,
    type the % instead.
  - GitHub: double-click connect-github.bat. If the GitHub CLI is signed in on this PC it
    connects at once (install.bat already does this). Otherwise your browser opens GitHub's
    token page: click "Generate token", copy it and paste it into the window. It is saved
    encrypted, readable only by your Windows account. This shows review requests,
    notifications, your contribution streak and, with github_repo = owner/name, CI on main.
  - Music: shows what Spotify (or another player) is playing. music_style picks the look:
    pill or card on the Pills theme, line or block on the Terminal theme.
  - Spotify progress bar and cover: in the Lock Widgets window, Connections > Spotify > Connect.
    Spotify's developer page opens: click Create app, name it Lock Widgets, add the Redirect URI
    http://127.0.0.1:8974/callback, Save, then copy the Client ID into the window and click
    "Sign in to Spotify". You don't need the Client secret. This keeps Windows' own media
    player off the lock screen (leave Spotify's "desktop overlay" setting off).
  - Widget size: Look > "Widget size". Auto follows Windows' display scaling (Settings >
    System > Display > Scale), so a laptop at 125% or 150% gets bigger widgets.
  - Notification summary (optional): if Ollama (ollama.com) is installed, the desktop shows a
    one-line summary of your unread notifications, written on this PC. Pick the model, or
    Off, in the Desktop section. The lock screen never shows message text.
  - Another PC: copy the folder there and run install.bat. Connect Spotify, Todoist, Calendar
    and GitHub again on that PC; their saved sign-ins only work on the PC that made them.
  - The clock and date come from Windows itself. If the widgets touch them, adjust clock_box
    (left, top, right, bottom in % of the screen).


IF THE LOCK SCREEN DOES NOT CHANGE
----------------------------------
1. Double-click update-now.bat and read the messages in the window.
2. Look in logs\update.log in the Lock Widgets folder.
3. If it says setting the lock screen failed: in settings.txt change
   set_method = winrt   to   set_method = csp
   then double-click install.bat again and allow the administrator prompt.


REMOVE
------
Double-click uninstall.bat. It stops the automatic refresh. The folder stays, so your
settings are kept; delete the folder if you don't need it.
