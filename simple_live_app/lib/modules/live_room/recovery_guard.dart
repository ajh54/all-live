/// A bounded retry budget per playback session. Invalidates stale async work.
class RecoveryGuard {
  int generation = 0;
  int attempts = 0;
  bool busy = false;
  bool closed = false;
  bool get exhausted => attempts >= 3;
  int reset() {
    generation++;
    attempts = 0;
    busy = false;
    return generation;
  }
  bool valid(int ticket) => !closed && ticket == generation;
  int? begin() {
    if (closed || busy || exhausted) return null;
    busy = true;
    attempts++;
    return generation;
  }
  void finish(int ticket) { if (valid(ticket)) busy = false; }
  void healthy() { if (!busy) attempts = 0; }
  void close() { closed = true; reset(); }
}
