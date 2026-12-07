import 'package:fluent_ui/fluent_ui.dart';

class SettingRow extends StatelessWidget {
  const SettingRow({super.key, required this.label, required this.control});

  final String label;
  final Widget control;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 36),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(child: Text(label)),
          const SizedBox(width: 12),
          control,
        ],
      ),
    ),
  );
}
