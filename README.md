# omarchy-config

Personal Omarchy and Hyprland configuration, kept in this repo and linked into
`~/.config` so the machine runs from the repo.

The repo holds the customized Hyprland `autostart.lua` and `bindings.lua`,
Omarchy `shell.json` and `shell.toml`, the agent and dictation defaults, the
screensaver branding text, the `theme-set` hook, and the personal
`vieitesss.battery`, `vieitesss.lock` and `vieitesss.paths` plugins. Files identical to Omarchy's
defaults, backups, and lock files stay out of the repo; `.gitignore` ignores
the backup patterns.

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
| `long_life` | 1 with Long Life on, 0 with it off |

Battery health is `full_wh` divided by the design capacity, 70 Wh for this
battery.

If the clock was wrong, a month can have both files, each with different
samples.

## Third-party plugins

`shell.json` also enables two plugins that this repo does not hold:

- Aerial (`reidenxerx.aerial`): install with
  `omarchy plugin add https://github.com/ReidenXerx/omarchy-aerial`.
- CodexBar (`steipete.codexbar`): comes with the CodexBar Linux app.
