import 'dart:async';

/// Emits [combine] of the latest values of [a] and [b] once both have one.
/// Each listener gets its own subscriptions to [a] and [b].
Stream<R> combineLatest<A, B, R>(
        Stream<A> a, Stream<B> b, R Function(A, B) combine) =>
    Stream.multi((controller) {
      late A lastA;
      late B lastB;
      var hasA = false, hasB = false;
      void emit() {
        if (hasA && hasB) controller.add(combine(lastA, lastB));
      }

      final subA = a.listen((value) {
        lastA = value;
        hasA = true;
        emit();
      }, onError: controller.addError);
      final subB = b.listen((value) {
        lastB = value;
        hasB = true;
        emit();
      }, onError: controller.addError);
      controller
        ..onPause = () {
          subA.pause();
          subB.pause();
        }
        ..onResume = () {
          subA.resume();
          subB.resume();
        }
        ..onCancel = () => Future.wait([subA.cancel(), subB.cancel()]);
    });

/// [source] shared by every listener: one subscription while any listener
/// is attached, and the latest value replayed to each new listener. The
/// subscription outlives its last listener by a moment, so a widget
/// rebuilding with a new listener doesn't restart [source].
Stream<T> shareLatest<T>(Stream<T> source) {
  final listeners = <MultiStreamController<T>>{};
  StreamSubscription<T>? subscription;
  late T latest;
  var hasLatest = false;
  return Stream.multi((controller) {
    listeners.add(controller);
    if (hasLatest) controller.add(latest);
    subscription ??= source.listen((value) {
      latest = value;
      hasLatest = true;
      for (final listener in [...listeners]) {
        listener.add(value);
      }
    }, onError: (Object e, StackTrace s) {
      for (final listener in [...listeners]) {
        listener.addError(e, s);
      }
    });
    controller.onCancel = () {
      listeners.remove(controller);
      Timer(const Duration(seconds: 1), () {
        if (listeners.isNotEmpty || subscription == null) return;
        subscription!.cancel();
        subscription = null;
        hasLatest = false;
      });
    };
  });
}
