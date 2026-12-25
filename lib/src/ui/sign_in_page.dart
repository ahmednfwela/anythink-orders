import 'package:material_ui/material_ui.dart';

import '../anythink/client.dart';
import '../anythink/errors.dart';

class SignInPage extends StatefulWidget {
  const SignInPage({required this.client, super.key});

  final AnythinkClient client;

  @override
  State<SignInPage> createState() => _SignInPageState();
}

class _SignInPageState extends State<SignInPage> {
  final _form = GlobalKey<FormState>();
  final _firstName = TextEditingController();
  final _lastName = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();

  bool _registering = false;
  bool _busy = false;
  String? _error;
  String? _notice;

  @override
  void dispose() {
    _firstName.dispose();
    _lastName.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = _notice = null;
    });
    try {
      final email = _email.text.trim();
      if (_registering) {
        await widget.client.register(
          firstName: _firstName.text.trim(),
          lastName: _lastName.text.trim(),
          email: email,
          password: _password.text,
        );
        if (!mounted) return;
        setState(() {
          _registering = false;
          _notice = 'Check $email for a confirmation link, then sign in.';
        });
      } else {
        await widget.client.signIn(email: email, password: _password.text);
      }
    } on AnythinkException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String? _required(String? value) =>
      (value ?? '').trim().isEmpty ? 'Required' : null;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Form(
                key: _form,
                child: AutofillGroup(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 16,
                    children: [
                      Text(
                        _registering ? 'Create account' : 'Sign in',
                        style: theme.textTheme.headlineMedium,
                      ),
                      if (_notice case final notice?) Text(notice),
                      if (_registering) ...[
                        TextFormField(
                          controller: _firstName,
                          decoration: const InputDecoration(
                            labelText: 'First name',
                          ),
                          autofillHints: const [AutofillHints.givenName],
                          textInputAction: TextInputAction.next,
                          validator: _required,
                        ),
                        TextFormField(
                          controller: _lastName,
                          decoration: const InputDecoration(
                            labelText: 'Last name',
                          ),
                          autofillHints: const [AutofillHints.familyName],
                          textInputAction: TextInputAction.next,
                          validator: _required,
                        ),
                      ],
                      TextFormField(
                        controller: _email,
                        decoration: const InputDecoration(labelText: 'Email'),
                        keyboardType: TextInputType.emailAddress,
                        autofillHints: const [AutofillHints.email],
                        autocorrect: false,
                        textInputAction: TextInputAction.next,
                        validator: _required,
                      ),
                      TextFormField(
                        controller: _password,
                        decoration: const InputDecoration(
                          labelText: 'Password',
                        ),
                        obscureText: true,
                        autofillHints: [
                          _registering
                              ? AutofillHints.newPassword
                              : AutofillHints.password,
                        ],
                        onFieldSubmitted: (_) => _submit(),
                        validator: _required,
                      ),
                      if (_error case final error?)
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            error,
                            style: TextStyle(color: theme.colorScheme.error),
                          ),
                        ),
                      FilledButton(
                        onPressed: _busy ? null : _submit,
                        child: Text(
                          _busy
                              ? 'Please wait…'
                              : _registering
                              ? 'Create account'
                              : 'Sign in',
                        ),
                      ),
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () => setState(() {
                                _registering = !_registering;
                                _error = _notice = null;
                              }),
                        child: Text(
                          _registering
                              ? 'I already have an account'
                              : 'Create an account',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
