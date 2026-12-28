# Coding standards

## All plugins

- Give every command started from QML a time limit that ends in KILL.
- Stop a process from the parent that started it, never by passing its id to another command.
- Add every text the user sees to both `i18n/en.json` and `i18n/es.json`.
- Pass outside text to a command as its own argument, never in a shell string.
- Show a result only in the panel that asked for it; closing another panel neither clears it nor stops the work.

## Battery plugin

- Change charging only from the user's press of the panel's button.
- Delete a history file only after checking that its compressed copy holds the same samples.
