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
