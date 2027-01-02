import 'dart:isolate';

/// Runs [work] beside the app.
Future<T> beside<T>(T Function() work) => Isolate.run(work);
