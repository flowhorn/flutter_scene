/// Runs [work] in the app, because the web has no isolates.
Future<T> beside<T>(T Function() work) async => work();
