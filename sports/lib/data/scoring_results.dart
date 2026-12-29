/// Whether this phone may score a match right now.
enum ScoringLockState { granted, held, denied, finished, offline, signIn }

class LockResult {
  const LockResult(
    this.state, {
    this.message = '',
    this.canTakeOver = false,
    this.epoch = 0,
    this.resumed = false,
  });

  final ScoringLockState state;

  /// Ready to show, for example "Raj is scoring this match."
  final String message;

  /// The organiser (or the same person on a second phone) may move the match.
  final bool canTakeOver;

  /// Changes each time the match moves; a save with an old number is refused.
  final int epoch;

  /// Nobody else has scored since this phone last did.
  final bool resumed;

  bool get granted => state == ScoringLockState.granted;
}

enum SaveState {
  saved,

  /// Kept on this phone and sent again later.
  waiting,

  /// This phone may not score the match any more.
  stopped,
}

class SaveResult {
  const SaveResult(this.state, [this.message = '']);

  static const saved = SaveResult(SaveState.saved);
  static const offline = SaveResult(
    SaveState.waiting,
    'No connection. Your score is kept on this phone and will be saved '
    'automatically. Please keep the app open.',
  );

  final SaveState state;
  final String message;

  bool get isSaved => state == SaveState.saved;
  bool get isStopped => state == SaveState.stopped;
}
