#include "watchdog.h"

#include "cpu.h"

void Watchdog::Reset() {
  enabled_ = false;
  clock_.Reset();
}

void Watchdog::RunCycles(int cycles) {
  if (!enabled_)
    return;

  if (clock_.Tick(cycles)) {
    cpu_.Reset();
  }
}

void Watchdog::SetEnabled(bool enable) {
  if (enable && !enabled_) {
    clock_.Reset();
  }
  enabled_ = enable;
}

void Watchdog::ClearTimer(Word value) {
  if (!enabled_ || value != 0x55aa)
    return;

  clock_.Reset();
}
void Watchdog::SaveState(StateBuffer& b) const { b.Write(enabled_); b.Write(clock_.GetCounterState()); }
void Watchdog::LoadState(StateBuffer& b) { b.Read(enabled_); int c=0; b.Read(c); clock_.SetCounterState(c); }
