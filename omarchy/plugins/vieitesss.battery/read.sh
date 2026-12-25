#!/usr/bin/env bash
# Prints the readings Service.qml needs, one JSON value per line.
set -euo pipefail

upower=org.freedesktop.UPower
busctl --system --json=short get-property "$upower" /org/freedesktop/UPower/devices/battery_BAT0 "$upower.Device" \
    Percentage State EnergyRate Capacity ChargeCycles Energy EnergyFull TimeToEmpty
busctl --system --json=short get-property "$upower" /org/freedesktop/UPower "$upower" OnBattery
# on, off, or once while Omarchy charges to 100% a single time.
limit=$(omarchy-battery-limit status)
printf '{"data":"%s"}\n' "$limit"
