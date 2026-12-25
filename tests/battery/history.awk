# Makes up a battery history up to `now`, `days` long, one sample a minute, as
# monthly .csv files in `folder`. The laptop sleeps at night and at midday
# unless `awake` is set. Run with TZ=UTC.
BEGIN {
    header = "time,level,energy_wh,watts,state,charger,full_wh,cycles,long_life"
    start = now - days * 86400
    level = 70; charger = 0; cycles = 274
    for (time = start + 60; time <= now; time += 60) {
        minute = int(time % 86400 / 60)
        full = 67.9 - 0.9 * (time - start) / 31536000
        if (!awake && (minute < 480 || minute >= 1410 || (minute >= 840 && minute < 930))) {
            if (level > 5) level -= 0.002
            continue
        }
        if (level < 25 + (time / 86400) % 7 * 4) charger = 1
        if (minute == 1000 || minute == 600) charger = 0
        if (!charger) { state = 2; watts = 9 + 5 * sin(time / 4000) + (minute % 97 < 6 ? 22 : minute % 5) }
        else if (level < 95) { state = 1; watts = level < 80 ? 45 + minute % 4 : 45 - (level - 80) * 2 }
        else { state = 5; watts = 0 }
        change = state == 5 ? 0 : (state == 1 ? watts : -watts) / 60 / full * 100
        level += change
        if (change < 0) cycles -= change / 100
        file = folder "/" strftime("%Y-%m", time) ".csv"
        if (file != last) { if (last) close(last); print header > file; last = file }
        printf "%d,%.2f,%.2f,%.2f,%d,%d,%.2f,%d,%d\n", time, level, level * full / 100, watts, state, charger, full, cycles, state == 5 > file
    }
}
