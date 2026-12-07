import 'package:flutter_test/flutter_test.dart';
import 'package:port_pilot/models/port_service.dart';

void main() {
  test('builds a localhost preview URL for a project', () {
    const project = LaunchProject(
      id: 'demo',
      name: 'Demo',
      workingDirectory: '.',
      command: 'npm run dev',
      port: 4173,
    );
    expect(project.url.toString(), 'http://localhost:4173');
  });
}
