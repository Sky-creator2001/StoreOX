import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/widgets/aventech_contact_card.dart';
import '../../../core/licensing/license_key.dart';
import '../../../core/licensing/license_providers.dart';
import '../../../core/licensing/license_service.dart';

/// The first screen of a new installation: StoreOX asks for its product key
/// before anything else, and shows how to reach Aventech to get one.
class ActivationScreen extends ConsumerStatefulWidget {
  const ActivationScreen({
    super.key,
    required this.status,
    required this.onActivated,
  });

  final LicenseStatus status;
  final VoidCallback onActivated;

  @override
  ConsumerState<ActivationScreen> createState() => _ActivationScreenState();
}

class _ActivationScreenState extends ConsumerState<ActivationScreen> {
  static const _groupCount = 4;

  final _controllers = List.generate(
    _groupCount,
    (_) => TextEditingController(),
  );
  final _focusNodes = List.generate(_groupCount, (_) => FocusNode());

  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final controller in _controllers) {
      controller.dispose();
    }
    for (final node in _focusNodes) {
      node.dispose();
    }
    super.dispose();
  }

  String get _enteredKey =>
      LicenseKey.prefix + _controllers.map((c) => c.text).join();

  bool get _isComplete => _controllers.every(
    (controller) => controller.text.length == LicenseKey.groupLength,
  );

  /// Spreads a whole key pasted into any one box across all of them, so a
  /// customer can paste `STOX-ABCDE-FGHJK-LMNPQ-RSTUV` in one go.
  void _spread(String pasted) {
    var cleaned = pasted.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    if (cleaned.startsWith(LicenseKey.prefix)) {
      cleaned = cleaned.substring(LicenseKey.prefix.length);
    }
    for (var index = 0; index < _groupCount; index++) {
      final start = index * LicenseKey.groupLength;
      final text = start >= cleaned.length
          ? ''
          : cleaned.substring(
              start,
              (start + LicenseKey.groupLength).clamp(0, cleaned.length),
            );
      _controllers[index].value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    }
    final lastFilled = _controllers.lastIndexWhere((c) => c.text.isNotEmpty);
    _focusNodes[(lastFilled + 1).clamp(0, _groupCount - 1)].requestFocus();
    setState(() => _error = null);
  }

  void _onGroupChanged(int index, String value) {
    if (value.length > LicenseKey.groupLength) {
      _spread(_controllers.take(index).map((c) => c.text).join() + value);
      return;
    }
    if (_error != null) setState(() => _error = null);
    if (value.length == LicenseKey.groupLength && index < _groupCount - 1) {
      _focusNodes[index + 1].requestFocus();
    }
    setState(() {});
  }

  /// Backspace in an empty box moves to the previous one, as product key
  /// boxes are expected to behave.
  KeyEventResult _onGroupKey(int index, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (event.logicalKey != LogicalKeyboardKey.backspace) {
      return KeyEventResult.ignored;
    }
    if (_controllers[index].text.isNotEmpty || index == 0) {
      return KeyEventResult.ignored;
    }
    final previous = _controllers[index - 1];
    previous.text = previous.text.isEmpty
        ? ''
        : previous.text.substring(0, previous.text.length - 1);
    previous.selection = TextSelection.collapsed(
      offset: previous.text.length,
    );
    _focusNodes[index - 1].requestFocus();
    setState(() {});
    return KeyEventResult.handled;
  }

  Future<void> _activate() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final result = await ref
        .read(licenseServiceProvider)
        .activate(_enteredKey);
    if (!mounted) return;
    switch (result) {
      case ActivationResult.activated:
        ref.invalidate(licenseStatusProvider);
        widget.onActivated();
      case ActivationResult.malformed:
        setState(() {
          _busy = false;
          _error =
              'That product key is not complete. Check it and type it again.';
        });
      case ActivationResult.notRecognised:
        setState(() {
          _busy = false;
          _error =
              'This product key is not valid for StoreOX. '
              'Contact Aventech on 8360717294 to get your key.';
        });
      case ActivationResult.couldNotSave:
        setState(() {
          _busy = false;
          _error =
              'StoreOX could not save the activation on this computer. '
              'Run StoreOX once as the computer\u2019s own user and try again.';
        });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 860;
        final form = _ActivationForm(
          controllers: _controllers,
          focusNodes: _focusNodes,
          movedDevice: widget.status.state == LicenseState.otherDevice,
          deviceCode: widget.status.deviceCode,
          error: _error,
          busy: _busy,
          canActivate: _isComplete && !_busy,
          onGroupChanged: _onGroupChanged,
          onGroupKey: _onGroupKey,
          onActivate: _activate,
        );
        return Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.all(compact ? 20 : 36),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1000),
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(color: const Color(0xFFE5E7EB)),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x120E1B32),
                      blurRadius: 38,
                      offset: Offset(0, 18),
                    ),
                  ],
                ),
                clipBehavior: Clip.antiAlias,
                child: compact
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const _ActivationBrandPanel(compact: true),
                          form,
                        ],
                      )
                    : IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Expanded(child: _ActivationBrandPanel()),
                            Expanded(child: form),
                          ],
                        ),
                      ),
              ),
            ),
          ),
        );
      },
    ),
  );
}

class _ActivationBrandPanel extends StatelessWidget {
  const _ActivationBrandPanel({this.compact = false});
  final bool compact;

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.all(compact ? 25 : 42),
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF173568), Color(0xFF2563C7), Color(0xFF3B82F6)],
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 72,
          height: 72,
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(17),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.asset(
              'assets/brand/aventech-logo.png',
              fit: BoxFit.contain,
              semanticLabel: 'Aventech logo',
            ),
          ),
        ),
        const SizedBox(height: 22),
        Text(
          'StoreOX',
          style: Theme.of(context).textTheme.headlineMedium?.copyWith(
            color: Colors.white,
            fontWeight: FontWeight.w800,
            letterSpacing: -.7,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          'Powered by Aventech',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: Colors.white.withValues(alpha: .82),
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'One key opens your till.',
          style: Theme.of(context).textTheme.titleMedium
              ?.copyWith(color: Colors.white.withValues(alpha: .88)),
        ),
        if (!compact) ...[
          const SizedBox(height: 38),
          const AventechContactCard(onDarkPanel: true),
        ],
      ],
    ),
  );
}

class _ActivationForm extends StatelessWidget {
  const _ActivationForm({
    required this.controllers,
    required this.focusNodes,
    required this.movedDevice,
    required this.deviceCode,
    required this.error,
    required this.busy,
    required this.canActivate,
    required this.onGroupChanged,
    required this.onGroupKey,
    required this.onActivate,
  });

  final List<TextEditingController> controllers;
  final List<FocusNode> focusNodes;
  final bool movedDevice;
  final String deviceCode;
  final String? error;
  final bool busy;
  final bool canActivate;
  final void Function(int index, String value) onGroupChanged;
  final KeyEventResult Function(int index, KeyEvent event) onGroupKey;
  final VoidCallback onActivate;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 38, vertical: 42),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Activate StoreOX',
          style: Theme.of(context).textTheme.headlineSmall
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 7),
        Text(
          movedDevice
              ? 'This copy of StoreOX was activated on a different computer. '
                    'Enter a product key to activate it on this one.'
              : 'Enter the product key that came with your StoreOX licence.',
          style: const TextStyle(color: Colors.black54),
        ),
        const SizedBox(height: 26),
        _KeyBoxes(
          controllers: controllers,
          focusNodes: focusNodes,
          enabled: !busy,
          onGroupChanged: onGroupChanged,
          onGroupKey: onGroupKey,
          onSubmitted: canActivate ? onActivate : null,
        ),
        if (error != null) ...[
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.error_outline,
                size: 18,
                color: Color(0xFFB3261E),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  error!,
                  style: const TextStyle(color: Color(0xFFB3261E)),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 22),
        SizedBox(
          height: 48,
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: canActivate ? onActivate : null,
            icon: busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.verified_user_outlined),
            label: Text(busy ? 'Activating\u2026' : 'Activate'),
          ),
        ),
        const SizedBox(height: 18),
        _DeviceCodeRow(deviceCode: deviceCode),
        const SizedBox(height: 18),
        const Divider(height: 1),
        const SizedBox(height: 18),
        const AventechContactCard(),
      ],
    ),
  );
}

class _KeyBoxes extends StatelessWidget {
  const _KeyBoxes({
    required this.controllers,
    required this.focusNodes,
    required this.enabled,
    required this.onGroupChanged,
    required this.onGroupKey,
    required this.onSubmitted,
  });

  final List<TextEditingController> controllers;
  final List<FocusNode> focusNodes;
  final bool enabled;
  final void Function(int index, String value) onGroupChanged;
  final KeyEventResult Function(int index, KeyEvent event) onGroupKey;
  final VoidCallback? onSubmitted;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(
        height: 52,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: const Text(
          LicenseKey.prefix,
          style: TextStyle(
            fontWeight: FontWeight.w700,
            letterSpacing: 1.5,
            color: Colors.black54,
          ),
        ),
      ),
      for (var index = 0; index < controllers.length; index++) ...[
        const _Dash(),
        Expanded(
          child: Focus(
            onKeyEvent: (_, event) => onGroupKey(index, event),
            child: TextField(
              controller: controllers[index],
              focusNode: focusNodes[index],
              enabled: enabled,
              autofocus: index == 0,
              textAlign: TextAlign.center,
              textCapitalization: TextCapitalization.characters,
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                letterSpacing: 2,
                fontSize: 16,
              ),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9-]')),
                _UpperCaseFormatter(),
              ],
              decoration: const InputDecoration(
                counterText: '',
                isDense: true,
                contentPadding: EdgeInsets.symmetric(vertical: 16),
                border: OutlineInputBorder(),
              ),
              onChanged: (value) => onGroupChanged(index, value),
              onSubmitted: (_) => onSubmitted?.call(),
            ),
          ),
        ),
      ],
    ],
  );
}

class _Dash extends StatelessWidget {
  const _Dash();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.symmetric(horizontal: 6),
    child: Text('\u2013', style: TextStyle(color: Colors.black38)),
  );
}

class _UpperCaseFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) => newValue.copyWith(text: newValue.text.toUpperCase());
}

class _DeviceCodeRow extends StatelessWidget {
  const _DeviceCodeRow({required this.deviceCode});
  final String deviceCode;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
    decoration: BoxDecoration(
      color: const Color(0xFFF8FAFC),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: const Color(0xFFE2E8F0)),
    ),
    child: Row(
      children: [
        const Icon(Icons.desktop_windows_outlined, size: 17),
        const SizedBox(width: 10),
        const Text(
          'This computer',
          style: TextStyle(fontSize: 12, color: Colors.black54),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            deviceCode,
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              letterSpacing: 1.2,
            ),
          ),
        ),
        IconButton(
          tooltip: 'Copy this computer\u2019s code',
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.copy_all_outlined, size: 18),
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: deviceCode));
            if (!context.mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Computer code copied.')),
            );
          },
        ),
      ],
    ),
  );
}
