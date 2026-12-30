import 'dart:async';

/// [source] as a stream of its own that closes with it or with its listener.
Stream<T> followStream<T>(Stream<T> source) {
  final controller = StreamController<T>();
  StreamSubscription<T>? subscription;
  controller
    ..onListen = () {
      subscription = source.listen(
        controller.add,
        onError: controller.addError,
        onDone: () {
          if (!controller.isClosed) controller.close();
        },
      );
    }
    ..onCancel = () async {
      await subscription?.cancel();
      if (!controller.isClosed) await controller.close();
    };
  return controller.stream;
}
