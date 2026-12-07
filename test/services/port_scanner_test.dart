import 'package:flutter_test/flutter_test.dart';
import 'package:port_pilot/services/port_scanner.dart';

void main() {
  const source = '''
[{"localAddress":"127.0.0.1","localPort":3000,"pid":1234,"processName":"node.exe","commandLine":"node server.js"},{"localAddress":"0.0.0.0","localPort":3000,"pid":1234,"processName":"node.exe","commandLine":"node server.js"},{"localAddress":"::1","localPort":9229,"pid":4444,"processName":"chrome.exe","commandLine":"chrome --inspect"}]
''';

  test('groups listeners by port and pid', () {
    final services = PortScanner().parse(
      source,
      checkedAt: DateTime(2026, 8, 21),
    );
    expect(services, hasLength(1));
    expect(services.first.port, 3000);
    expect(
      services.first.addresses,
      containsAll(<String>['0.0.0.0', '127.0.0.1']),
    );
    expect(services.first.displayHost, 'localhost');
    expect(services.first.url.toString(), 'http://localhost:3000');
    expect(services.first.acceptsLanConnections, isTrue);
  });

  test('accepts a single PowerShell JSON object', () {
    final services = PortScanner().parse(
      '{"localAddress":"10.0.0.5","localPort":8080,"pid":8,"processName":"python.exe","commandLine":"python app.py"}',
    );
    expect(services.single.displayHost, '10.0.0.5');
    expect(services.single.processName, 'python.exe');
  });

  test('excludes listeners that are not Node or Python', () {
    final services = PortScanner().parse(
      '[{"localAddress":"0.0.0.0","localPort":80,"pid":4,"processName":"nginx.exe","commandLine":"nginx"}]',
    );
    expect(services, isEmpty);
  });

  test('includes pythonw listeners', () {
    final services = PortScanner().parse(
      '[{"localAddress":"127.0.0.1","localPort":5000,"pid":42,"processName":"pythonw.exe","commandLine":"pythonw app.py"}]',
    );
    expect(services.single.processName, 'pythonw.exe');
    expect(services.single.acceptsLanConnections, isFalse);
  });
}
