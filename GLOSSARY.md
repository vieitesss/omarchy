# Omarchy config

Personal Omarchy setup, including a plugin that records and charts the laptop's battery.

## Language

**Charge limit**:
Omarchy's setting that stops charging at about 80%.
_Avoid_: Hold, threshold

**Held**:
The state of a battery that is plugged in below 100% and not charging because the **Charge limit** is on.
_Avoid_: Paused, idle

**Charge once**:
A single charge to 100%, after which the **Charge limit** applies again.
_Avoid_: Top-up, full charge

**Sample**:
One set of battery readings saved with its time.
_Avoid_: Reading, record

**History**:
Every **Sample** ever saved on this laptop.
_Avoid_: Log

**Gap**:
A stretch of more than two minutes without a **Sample**, such as while the laptop sleeps.

**Agent**:
A coding session recado tracks, shown as a row in the panel under its **Machine**.
_Avoid_: Session, task

**Machine**:
The computer an **Agent** runs on; "This machine" is the local one, and an unreachable **Machine** is dimmed.
_Avoid_: Host, node

**Waiting**:
An **Agent** waiting on you; the number in the bar icon.
_Avoid_: Pending, blocked

**Asking**:
An **Agent** asking you a question; the icon turns urgent while one does.
_Avoid_: Questioning, urgent

**Jump**:
Showing an **Agent**'s terminal in the Rex app from the panel.
_Avoid_: Focus, open

**Upstream address**:
The address other computers use to reach an **Agent** on this **Machine**.
_Avoid_: Remote address
