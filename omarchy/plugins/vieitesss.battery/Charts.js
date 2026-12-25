.pragma library

// Samples are a minute apart, or up to 90 seconds when a reading lands late.
// Further apart than this, the laptop was asleep or off, or nothing was saved.
// thin.sh makes no slot shorter than this.
var GAP_SECONDS = 120

// Fewer slots with samples than this would look like an empty chart.
var FEWEST_SLOTS = 5

// Reads what thin.sh prints. Null when it was cut short.
function parse(text) {
  const lines = text.trim().split("\n")
  if (lines.pop() !== "end") return null
  const head = lines.shift().split(",").map(Number)
  return { from: head[0], to: head[1], slots: head[2], rows: lines.map(parseRow) }
}

function parseRow(line) {
  const v = line.split(",").map(value => value === "" ? null : Number(value))
  const power = [[v[7], v[8]], [v[9], v[10]], [v[11], v[12]]].map(p => p[0] === null ? null : { mean: p[0], high: p[1] })
  return {
    slot: v[0], first: v[1], last: v[2],
    // 1 charging, 2 running down, 3 neither; power has them in this order.
    doing: v[3], power: power,
    level: { mean: v[4], low: v[5], high: v[6] },
    health: { mean: v[13], low: v[14], high: v[15] },
    cycles: { mean: v[16], low: v[16], high: v[16] }
  }
}

// Whether a line may go from one row to the next, or there is a gap between.
function joined(before, after) { return before !== undefined && after.first - before.last <= GAP_SECONDS }

// An axis around the values with round steps, at most `steps` of them.
function axis(low, high, steps, smallestStep) {
  let size = smallestStep
  for (let factor = 0; ; factor++) {
    const start = Math.floor(low / size) * size
    let end = Math.ceil(high / size) * size
    if (end === start) end += size
    if (Math.round((end - start) / size) <= steps) return { low: start, high: end, step: size }
    // From 1: 2, 5, 10, 20, 50… From 5: 10, 25, 50, 100…
    size *= factor % 3 === 1 ? 2.5 : 2
  }
}

function axisTicks(axis) {
  const ticks = []
  for (let value = axis.low; value <= axis.high + axis.step / 2; value += axis.step) ticks.push(value)
  return ticks
}

// Round local times within the range, at most `most` of them, and how to write them.
function timeTicks(from, to, most) {
  const minute = 60, hour = 3600, day = 86400
  const span = to - from
  const time = date => Math.floor(date.getTime() / 1000)
  const start = new Date(from * 1000)
  const midnight = [start.getFullYear(), start.getMonth(), start.getDate()]
  const list = (at, format) => {
    const ticks = []
    for (let i = 0; ; i++) {
      const tick = time(at(i))
      if (tick > to) return { times: ticks, format: format }
      if (tick >= from) ticks.push(tick)
    }
  }
  for (const step of [minute, 2 * minute, 5 * minute, 10 * minute, 30 * minute, hour, 2 * hour, 3 * hour, 6 * hour, 12 * hour])
    if (span / step <= most) return list(i => new Date(midnight[0], midnight[1], midnight[2], 0, 0, i * step), "HH:mm")
  for (const days of [1, 2, 3, 7, 14])
    if (span / day / days <= most) return list(i => new Date(midnight[0], midnight[1], midnight[2] + i * days), span <= 8 * day ? "ddd" : "d MMM")
  for (let months = 1; ; months = months < 3 ? months + 1 : months * 2)
    // Fewer of these fit, as they are longer. "Mar 26" would read as a day.
    if (span / day / 30 / months <= most * 0.7) return list(i => new Date(midnight[0], i * months, 1), "MMM yyyy")
}

// Of two colours, the one that is easier to tell from another. Themes differ
// too much for any one of their colours to be safe beside the accent.
function furthest(from, a, b) {
  const distance = c => Math.hypot(c.r - from.r, c.g - from.g, c.b - from.b)
  return distance(a) >= distance(b) ? a : b
}
