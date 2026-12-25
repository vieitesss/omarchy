import QtQuick
import QtTest
import "../../omarchy/plugins/vieitesss.battery/HoldRule.js" as HoldRule

TestCase {
  name: "HoldRule"

  function test_charger_in_data() {
    return [
      { tag: "89% on", level: 89, longLife: true, wanted: false },
      { tag: "89% off", level: 89, longLife: false, wanted: false },
      { tag: "90% on", level: 90, longLife: true, wanted: false },
      { tag: "90% off", level: 90, longLife: false, wanted: false },
      { tag: "91% on", level: 91, longLife: true, wanted: true },
      { tag: "91% off", level: 91, longLife: false, wanted: false },
      { tag: "94% on", level: 94, longLife: true, wanted: true },
      { tag: "94% off", level: 94, longLife: false, wanted: false },
      { tag: "95% on", level: 95, longLife: true, wanted: true },
      { tag: "95% off", level: 95, longLife: false, wanted: true },
      { tag: "96% on", level: 96, longLife: true, wanted: true },
      { tag: "96% off", level: 96, longLife: false, wanted: true }
    ]
  }

  function test_charger_in(row) {
    compare(HoldRule.wantedLongLife({ onBattery: false, level: row.level, longLife: row.longLife }), row.wanted)
  }

  function test_on_battery_leaves_long_life_alone_data() {
    return [89, 90, 91, 94, 95, 96].map(level => ({ tag: level + "%", level: level }))
  }

  function test_on_battery_leaves_long_life_alone(row) {
    compare(HoldRule.wantedLongLife({ onBattery: true, level: row.level, longLife: true }), true)
    compare(HoldRule.wantedLongLife({ onBattery: true, level: row.level, longLife: false }), false)
  }

  function test_full_charge_leaves_long_life_alone_until_done() {
    compare(HoldRule.wantedLongLife({ onBattery: false, level: 96, longLife: false, once: true, fullSettled: false }), false)
    compare(HoldRule.wantedLongLife({ onBattery: false, level: 100, longLife: false, once: true, fullSettled: false }), true)
    compare(HoldRule.wantedLongLife({ onBattery: false, level: 99, longLife: false, once: true, fullSettled: true }), true)
  }
}
