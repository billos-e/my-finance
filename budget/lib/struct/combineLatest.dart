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
