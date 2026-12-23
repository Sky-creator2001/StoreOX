import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.onSignedIn});
  final VoidCallback onSignedIn;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _passwordFocus = FocusNode();
  bool _obscurePassword = true;
  bool _showError = false;

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  void _submit() {
    if (_username.text.trim() == 'admin' && _password.text == 'admin123') {
      widget.onSignedIn();
      return;
    }
    setState(() => _showError = true);
    _password.clear();
    _passwordFocus.requestFocus();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 760;
        return Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.all(compact ? 20 : 36),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 960),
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
                          _BrandPanel(compact: true),
                          _FormPanel(
                            username: _username,
                            password: _password,
                            passwordFocus: _passwordFocus,
                            obscurePassword: _obscurePassword,
                            showError: _showError,
                            onTogglePassword: () => setState(
                              () => _obscurePassword = !_obscurePassword,
                            ),
                            onSubmit: _submit,
                          ),
                        ],
                      )
                    : IntrinsicHeight(
                        child: Row(
                          children: [
                            const Expanded(child: _BrandPanel()),
                            Expanded(
                              child: _FormPanel(
                                username: _username,
                                password: _password,
                                passwordFocus: _passwordFocus,
                                obscurePassword: _obscurePassword,
                                showError: _showError,
                                onTogglePassword: () => setState(
                                  () => _obscurePassword = !_obscurePassword,
                                ),
                                onSubmit: _submit,
                              ),
                            ),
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

class _BrandPanel extends StatelessWidget {
  const _BrandPanel({this.compact = false});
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
          'Your store, ready for the day.',
          style: Theme.of(context).textTheme.titleMedium
              ?.copyWith(color: Colors.white.withValues(alpha: .88)),
        ),
        if (!compact) ...[
          const SizedBox(height: 38),
          const _FeatureLine(
            icon: Icons.wifi_off_rounded,
            text: 'Works offline',
          ),
          const SizedBox(height: 14),
          const _FeatureLine(
            icon: Icons.receipt_long_outlined,
            text: 'Fast checkout and billing',
          ),
          const SizedBox(height: 14),
          const _FeatureLine(
            icon: Icons.insights_outlined,
            text: 'Your sales at a glance',
          ),
        ],
      ],
    ),
  );
}

class _FeatureLine extends StatelessWidget {
  const _FeatureLine({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, color: Colors.white.withValues(alpha: .9), size: 19),
      const SizedBox(width: 10),
      Text(text, style: TextStyle(color: Colors.white.withValues(alpha: .9))),
    ],
  );
}

class _FormPanel extends StatelessWidget {
  const _FormPanel({
    required this.username,
    required this.password,
    required this.passwordFocus,
    required this.obscurePassword,
    required this.showError,
    required this.onTogglePassword,
    required this.onSubmit,
  });
  final TextEditingController username;
  final TextEditingController password;
  final FocusNode passwordFocus;
  final bool obscurePassword;
  final bool showError;
  final VoidCallback onTogglePassword;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 38, vertical: 42),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Welcome back',
          style: Theme.of(context).textTheme.headlineSmall
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 7),
        const Text(
          'Sign in to open your store workspace.',
          style: TextStyle(color: Colors.black54),
        ),
        const SizedBox(height: 28),
        TextField(
          controller: username,
          autofocus: true,
          textInputAction: TextInputAction.next,
          onSubmitted: (_) => passwordFocus.requestFocus(),
          decoration: const InputDecoration(
            labelText: 'Username',
            hintText: 'Enter your username',
            prefixIcon: Icon(Icons.person_outline),
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: password,
          focusNode: passwordFocus,
          obscureText: obscurePassword,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => onSubmit(),
          decoration: InputDecoration(
            labelText: 'Password',
            hintText: 'Enter your password',
            prefixIcon: const Icon(Icons.lock_outline),
            border: const OutlineInputBorder(),
            errorText: showError ? 'Username or password is incorrect.' : null,
            suffixIcon: IconButton(
              tooltip: obscurePassword ? 'Show password' : 'Hide password',
              onPressed: onTogglePassword,
              icon: Icon(
                obscurePassword
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
              ),
            ),
          ),
        ),
        const SizedBox(height: 22),
        SizedBox(
          height: 48,
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: onSubmit,
            icon: const Icon(Icons.login_rounded),
            label: const Text('Sign in'),
          ),
        ),
        const SizedBox(height: 18),
        const Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.lock_clock_outlined,
              size: 15,
              color: StoreOxTheme.accent,
            ),
            SizedBox(width: 7),
            Text(
              'Your store data stays on this device',
              style: TextStyle(fontSize: 12, color: Colors.black54),
            ),
          ],
        ),
      ],
    ),
  );
}
