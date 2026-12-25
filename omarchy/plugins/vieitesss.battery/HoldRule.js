.pragma library

// The hold keeps the charge between these two levels while the charger is in.
var STOP_AT = 95
var RESUME_AT = 90

// Omarchy's "charge to 100% once" has the battery until it is full. Past that
// it is over even if Omarchy never ended it, so it cannot stop the hold for good.
function pausedForFullCharge(reading) {
  return reading.once && !reading.onBattery && !reading.fullSettled && reading.level < 100
}

// Whether Long Life should be on, given a reading taken while holding.
// Long Life on stops the charge, so between the two levels it stays as it is.
function wantedLongLife(reading) {
  if (reading.onBattery || pausedForFullCharge(reading)) return reading.longLife
  if (reading.level >= STOP_AT) return true
  if (reading.level <= RESUME_AT) return false
  return reading.longLife
}
