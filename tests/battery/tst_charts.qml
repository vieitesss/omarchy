import QtQuick
import QtTest
import "../../omarchy/plugins/vieitesss.battery/Charts.js" as Charts

TestCase {
  name: "Charts"

  readonly property string row: "3,1767225600,1767225840,2,80.50,80.00,81.00,,,9.10,12.00,,,95.70,95.60,95.80,274"

  function test_parse() {
    const history = Charts.parse("1767225600,1767312000,360\n" + row + "\nend\n")
    compare([history.from, history.to, history.slots, history.rows.length], [1767225600, 1767312000, 360, 1])
    const parsed = history.rows[0]
    compare([parsed.slot, parsed.first, parsed.last, parsed.doing], [3, 1767225600, 1767225840, 2])
    compare(parsed.level, { mean: 80.5, low: 80, high: 81 })
    compare(parsed.power, [null, { mean: 9.1, high: 12 }, null])
    compare(parsed.health, { mean: 95.7, low: 95.6, high: 95.8 })
    compare(parsed.cycles.high, 274)
  }

  function test_output_cut_short_is_refused() {
    compare(Charts.parse(""), null)
    compare(Charts.parse("1767225600,1767312000,360\n" + row), null)
  }

  function test_joined() {
    compare(Charts.joined(undefined, { first: 60 }), false)
    // Samples a minute apart can land 90 seconds from each other.
    compare(Charts.joined({ last: 1000 }, { first: 1090 }), true)
    compare(Charts.joined({ last: 1000 }, { first: 1120 }), true)
    compare(Charts.joined({ last: 1000 }, { first: 1121 }), false)
  }

  function test_axis_data() {
    return [
      { tag: "watts both ways", low: -12.4, high: 63, steps: 4, smallest: 5, ticks: [-25, 0, 25, 50, 75] },
      { tag: "watts on battery only", low: -12.4, high: 0, steps: 4, smallest: 5, ticks: [-15, -10, -5, 0] },
      { tag: "no power at all", low: 0, high: 0, steps: 4, smallest: 5, ticks: [0, 5] },
      { tag: "steady health", low: 95.7, high: 95.7, steps: 3, smallest: 1, ticks: [95, 96] },
      { tag: "cycles, one number", low: 274, high: 274, steps: 3, smallest: 1, ticks: [274, 275] },
      { tag: "a year of cycles", low: 274, high: 391, steps: 3, smallest: 1, ticks: [250, 300, 350, 400] }
    ]
  }
  function test_axis(row) { compare(Charts.axisTicks(Charts.axis(row.low, row.high, row.steps, row.smallest)), row.ticks) }

  function test_time_ticks_data() {
    const at = (...parts) => new Date(...parts).getTime() / 1000
    return [
      { tag: "a day", from: at(2026, 0, 30, 14, 20), to: at(2026, 0, 31, 14, 20), format: "HH:mm",
        times: [at(2026, 0, 30, 18), at(2026, 0, 31, 0), at(2026, 0, 31, 6), at(2026, 0, 31, 12)] },
      { tag: "a week", from: at(2026, 0, 24, 14, 20), to: at(2026, 0, 31, 14, 20), format: "ddd",
        times: [25, 26, 27, 28, 29, 30, 31].map(day => at(2026, 0, day)) },
      { tag: "a week in a narrow chart", from: at(2026, 0, 24, 14, 20), to: at(2026, 0, 31, 14, 20), most: 3, format: "ddd",
        times: [at(2026, 0, 27), at(2026, 0, 30)] },
      { tag: "ten minutes", from: at(2026, 0, 31, 14, 21), to: at(2026, 0, 31, 14, 31), format: "HH:mm",
        times: [at(2026, 0, 31, 14, 22), at(2026, 0, 31, 14, 24), at(2026, 0, 31, 14, 26), at(2026, 0, 31, 14, 28), at(2026, 0, 31, 14, 30)] },
      { tag: "a year", from: at(2026, 0, 10), to: at(2027, 0, 10), format: "MMM yyyy",
        times: [3, 6, 9, 12].map(month => at(2026, month, 1)) }
    ]
  }
  function test_time_ticks(row) {
    const ticks = Charts.timeTicks(row.from, row.to, row.most || 7)
    compare(ticks.format, row.format)
    compare(ticks.times, row.times)
  }

  function test_colours_that_can_be_told_apart() {
    const blue = Qt.color("#7aa2f7"), yellow = Qt.color("#e0af68"), pale = Qt.color("#a9b1d6")
    verify(Qt.colorEqual(Charts.furthest(blue, yellow, pale), yellow))
    verify(Qt.colorEqual(Charts.furthest(yellow, yellow, pale), pale))
  }
}
