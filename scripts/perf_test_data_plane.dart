import 'dart:io';

Future<void> main(List<String> args) async {
  final targets = <String>[];
  int count = 5;

  for (int i = 0; i < args.length; i++) {
    if (args[i] == '--count' && i + 1 < args.length) {
      count = int.tryParse(args[++i]) ?? 5;
    } else if (args[i] == '--targets') {
      while (i + 1 < args.length && !args[i + 1].startsWith('--')) {
        targets.add(args[++i]);
      }
    }
  }
  if (targets.isEmpty) targets.add('10.13.13.1');

  stdout.writeln('Vynex Data Plane WireGuard Latency Check (Dart CLI) | count=$count');
  for (final ip in targets) {
    final pingArgs = Platform.isWindows ? ['-n', '$count', ip] : ['-c', '$count', ip];
    final res = await Process.run('ping', pingArgs);
    stdout.writeln('=== Target: $ip ===');
    stdout.writeln(res.stdout);
  }
}
