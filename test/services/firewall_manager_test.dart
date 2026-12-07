import 'package:flutter_test/flutter_test.dart';
import 'package:port_pilot/services/firewall_manager.dart';

void main() {
  test('parses managed private-subnet rule and LAN address', () {
    const source = '''
{"port":4174,"rules":[{"name":"PortPilot LAN TCP 4174","remoteAddresses":"LocalSubnet","managed":true}],"lanAddresses":["192.168.0.25"]}
''';

    final status = const FirewallManager().parseStatus(source, port: 4174);

    expect(status.isAllowed, isTrue);
    expect(status.isManaged, isTrue);
    expect(status.hasBroadRule, isFalse);
    expect(status.lanUrl.toString(), 'http://192.168.0.25:4174');
  });

  test('recognizes a broad rule created outside PortPilot', () {
    const source = '''
{"port":3000,"rules":{"name":"Node.js","remoteAddresses":"*","managed":false},"lanAddresses":"10.0.0.8"}
''';

    final status = const FirewallManager().parseStatus(source, port: 3000);

    expect(status.rules, hasLength(1));
    expect(status.isAllowed, isTrue);
    expect(status.isManaged, isFalse);
    expect(status.hasBroadRule, isTrue);
    expect(status.preferredLanAddress, '10.0.0.8');
  });

  test('parses an empty rule list as not allowed', () {
    const source = '{"port":8080,"rules":[],"lanAddresses":[]}';

    final status = const FirewallManager().parseStatus(source, port: 8080);

    expect(status.isAllowed, isFalse);
    expect(status.isManaged, isFalse);
    expect(status.lanUrl, isNull);
  });
}
