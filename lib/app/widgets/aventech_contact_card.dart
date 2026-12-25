import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// Who StoreOX comes from and how to reach them for a product key. Shown on
/// the activation screen and in Settings, so the details read the same in
/// both places.
class AventechContactCard extends StatelessWidget {
  const AventechContactCard({super.key, this.onDarkPanel = false});

  /// Set on the blue brand panel, where the text is white.
  final bool onDarkPanel;

  static const brandName = 'Aventech';
  static const ceoName = 'Gagandeep Singh';
  static const contactNumber = '8360717294';
  static const callToAction = 'Contact us to activate the application.';

  @override
  Widget build(BuildContext context) {
    final strong = onDarkPanel ? Colors.white : Colors.black87;
    final soft = onDarkPanel
        ? Colors.white.withValues(alpha: .86)
        : Colors.black54;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Powered by $brandName',
          style: TextStyle(fontWeight: FontWeight.w700, color: strong),
        ),
        const SizedBox(height: 10),
        _ContactLine(
          icon: Icons.badge_outlined,
          label: 'CEO',
          value: ceoName,
          color: soft,
          accent: onDarkPanel ? Colors.white : StoreOxTheme.accent,
        ),
        const SizedBox(height: 7),
        _ContactLine(
          icon: Icons.call_outlined,
          label: 'Contact',
          value: contactNumber,
          color: soft,
          accent: onDarkPanel ? Colors.white : StoreOxTheme.accent,
        ),
        const SizedBox(height: 12),
        Text(
          callToAction,
          style: TextStyle(
            color: soft,
            fontStyle: FontStyle.italic,
            fontSize: 12.5,
          ),
        ),
      ],
    );
  }
}

class _ContactLine extends StatelessWidget {
  const _ContactLine({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
    required this.accent,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color color;
  final Color accent;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, size: 16, color: accent),
      const SizedBox(width: 9),
      Text('$label \u2014 ', style: TextStyle(fontSize: 13, color: color)),
      SelectableText(
        value,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    ],
  );
}
