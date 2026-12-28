# omarchy-config

Personal Omarchy and Hyprland configuration, kept in this repo and linked into
`~/.config` so the machine runs from the repo.

The repo holds the customized Hyprland `autostart.lua` and `bindings.lua`,
Omarchy `shell.json` and `shell.toml`, the agent and dictation defaults, the
screensaver branding text, the `theme-set` hook, and the personal
`vieitesss.battery`, `vieitesss.lock`, `vieitesss.paths` and `vieitesss.recado`
plugins. Files identical to Omarchy's defaults, backups, and lock files stay
out of the repo; `.gitignore` ignores the backup patterns.

## Install

Run `./install.sh`. It reads `manifest`, whose entries have the form
`source|~/destination`, and creates a symlink for each entry pointing at the
absolute path of this repo.

- Destination missing: creates its parent directories and links it.
- Already linked to the repo: reports it and changes nothing.
- Existing file or directory tree with the same content as the source: moves
  the original into a backup and links the repo copy.
- Different content, or a link pointing elsewhere: leaves it untouched,
  reports it, continues with the rest, and exits 1.
- Source missing from the repo: reports it, continues with the rest, and
  exits 1.
- If linking fails after moving an original, the original is put back.

Running `./install.sh` again is safe and changes nothing when all links are in
place. If a program replaces a link with a plain file equal to the source, the
next run backs up the plain file and restores the link.

## Backups and undo

Backups from one run go into a single timestamped directory under
`${XDG_STATE_HOME:-~/.local/state}/omarchy-config/backups/<timestamp>/`,
keeping each path relative to `$HOME`. The installer never deletes anything.

To undo a link, remove the link and move the backed-up original back, for
example:

    rm ~/.config/omarchy/shell.toml
    mv ~/.local/state/omarchy-config/backups/<timestamp>/.config/omarchy/shell.toml ~/.config/omarchy/shell.toml

For a plugin directory link, remove the link itself with `unlink` and move the
backed-up directory back.

## Adding a file

Put the file in this repo at the path matching `~/.config/...`, add a
`source|~/destination` line to `manifest`, commit it, and run `./install.sh`.
For a new plugin, copy the whole plugin directory and add one manifest line for
the directory.

## Working on a plugin

Omarchy does not see edits behind a link. While you work on a plugin, run
`dev/relink-plugin.sh <plugin-id>` (default `vieitesss.battery`): it recreates
the plugin's link on every save, which makes Omarchy reload it. It refuses to
replace anything that is not a link into this repo.

## Battery history

`vieitesss.battery` reads the battery, and changes charging only when you press
[its button](#charge-to-100-once). The 80% charge limit is Omarchy's.

While the shell runs, `vieitesss.battery` saves one sample a minute under
`${XDG_STATE_HOME:-~/.local/state}/vieitesss.battery/history/`. The current
month is `YYYY-MM.csv`; finished months are compressed to `YYYY-MM.csv.gz`.
A month that cannot be compressed stays as it is and is tried again at the next
sample.
Months follow UTC. Nothing deletes samples, and time asleep or switched off
leaves a gap. A sample dated before 2026 comes from a wrong clock and is not
saved.

Each file starts with a header line. Values have at most two decimals.

| Column | Meaning |
| --- | --- |
| `time` | Unix time in seconds |
| `level` | Charge level, % |
| `energy_wh` | Energy left, Wh |
| `watts` | Power in or out, W; empty when the reading is above 200 |
| `state` | UPower's State: 0 unknown, 1 charging, 2 discharging, 3 empty, 4 full, 5 waiting to charge, 6 waiting to discharge |
| `charger` | 1 with the charger in, 0 on battery |
| `full_wh` | Energy when full, Wh |
| `cycles` | Charge cycles |
| `long_life` | 1 with Omarchy's charge limit (Long Life) on, 0 with it off |

Battery health is `full_wh` divided by the design capacity, 70 Wh for this
battery.

If the clock was wrong, a month can have both files, each with different
samples.

### Bar icon

The bar shows a battery filled to the level, in ten steps, with the percentage
beside it, and a small bolt while it charges. Before the first reading the
battery has a `?` inside. The tooltip and the panel name the state: on battery,
charging, held at the limit, full or not charging.

The icons come from the bar's font, which has to be a Nerd Font, version 3 or
later. `tests/battery.test.sh <folder>` also saves a picture of all of them; it
needs ImageMagick.

### Charge to 100% once

With the charger in and Omarchy's charge limit on, the battery panel has a
button, "Charge to 100% once". It runs `omarchy-battery-limit once`. While that
lasts, the button reads "Stop at the limit" and runs `omarchy-battery-limit on`,
also when the charge to 100% was started elsewhere. Omarchy puts the limit back
by itself at 100% or when you unplug.

The panel says so if the command fails or takes more than 10 seconds. If that
leaves the limit off, the panel says that too, and the button stays and reads
"Stop at the limit", to put it back. After a restart of the shell it is gone;
run `omarchy-battery-limit on`. If you restart the shell while the button says
"Changing…", check the limit with `omarchy-battery-limit status`.

There is no button with a limit you turned off yourself, nor while the battery
cannot be read, unless a failed press may have left the limit off.

### Time left

On battery, the panel shows UPower's estimate of the time left. UPower has none
just after unplugging, and then nothing is shown. Nor is it shown while charging,
because UPower counts to 100% and not to the limit, nor while the battery cannot
be read.

### Charts

The battery panel charts the history: level, power, health and cycles, over the
last day, week (7 days), month (30 days) or everything.

- Time asleep or switched off stays empty: a line stops wherever two samples are
  more than two minutes apart. A gap too short for the width does not show.
- Power goes up from zero while charging and down while running on battery.
  Level has the same colours, and is shaded down to the axis while charging.
- Each point stands for a slot of time. The strong colour is its mean, and the
  light one reaches its lowest and highest values, so short peaks still show.
- Point at a chart to read all four at that time. Where a slot has both charging
  and running on battery, Power gives the mean of each.
- With too few samples for a range, the panel says so and draws nothing.

By keyboard, the arrows or `h` `j` `k` `l` move between the charge button, the
ranges and the charts, and along the charts; `Enter` presses the button or picks
a range, `Tab` goes to the next panel and `Esc` closes.
A press takes the cursor off the button, so that a held key presses once; the
arrows bring it back.

`thin.sh` reads the files, only while the panel is open and for at most 5
seconds. It leaves out damaged lines, and reads a sample that is in both files
of a month once.

`tests/battery-charts.test.sh <folder>` also saves pictures of the panel, drawn
from made-up history in a light and a dark theme.

## Recado

`vieitesss.recado` shows in the bar's right section, beside CodexBar, how many
coding agents are waiting on you: the number sits by the icon, and the icon
turns urgent only while an agent is asking. `SUPER + CTRL + A` toggles its
panel; Omarchy's Audio panel moved to `SUPER + ALT + A`.

The panel shows every Machine's agents in a nested tree, with state, directory,
harness, model and time in state; unreachable Machines are dimmed. The arrows
or `j` `k` move the selection, `Home` and `End` go to the first and last agent,
`Enter` or a click on a row jumps to it, `Tab` goes to the next panel and `Esc`
closes. A jump runs `recado focus ADDRESS`, raises the Rex (`brex`) window
through Hyprland and closes the panel; if it fails, the panel stays open with
recado's reason. When the window list already holds exactly one Rex window, the
jump raises it without waiting for a refreshed list.

`y` copies the selected agent's address and `Shift + y` copies its upstream
address; right-clicking a row selects it and copies its address. The panel
stays open and shows one plain line, `Copied ADDRESS`, or why it copied
nothing. `Shift + y` copies the agent's upstream whenever recado gives it one;
otherwise it copies nothing and says why: another Machine's agent has none to
copy from here, while an agent of this machine has none. Copying runs `wl-copy`
with the address as its own argument, never in a shell string. The copied or
failed line stays in the panel that made it until the next key, click or close,
and closing another panel leaves it alone.

Before the first snapshot the icon shows alone, with `Connecting` in its
tooltip. The `?` is only for a stream that fails: when recado is missing, too
old for the stream, or the stream stops, the icon shows `?` with the reason in
its tooltip and retries back off up to a minute. It needs a recado with
`recado agents --watch --json`; while its panel is open the stream reads remote
Machines every 10 s, and every 60 s while closed.

## Third-party plugins

`shell.json` also enables two plugins that this repo does not hold:

- Aerial (`reidenxerx.aerial`): install with
  `omarchy plugin add https://github.com/ReidenXerx/omarchy-aerial`.
- CodexBar (`steipete.codexbar`): comes with the CodexBar Linux app.
