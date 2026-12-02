import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';

// UI
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../../../../../core/theme/palette.dart';
import '../../../../../shared/widgets/gradient_background.dart';
import '../../../../../shared/widgets/rounded_card.dart';
import '../../../../../shared/buttons/app_button.dart';

import 'package:quimisol_movil/shared/services/auth_service.dart';
import 'package:quimisol_movil/core/firebase/firebase_auth_service.dart';
import 'package:quimisol_movil/core/services/notifications/fcm_token_service.dart';

// Header con logo + “BIENVENIDOS”
import '../widgets/login_header.dart';

/// Login del panel web (traído de dev_web): solo admins, sin registro ni
/// modo invitado. En la app móvil se usa [LoginScreen].

class LoginScreenWeb extends StatefulWidget {
  const LoginScreenWeb({super.key});

  @override
  State<LoginScreenWeb> createState() => _LoginScreenWebState();
}

class _LoginScreenWebState extends State<LoginScreenWeb> {
  final _formKey = GlobalKey<FormState>();

  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();

  bool _isLoading = false;
  bool _obscurePassword = true;

  late final AuthService _authService;

  @override
  void initState() {
    super.initState();
    _authService = Modular.get<AuthService>();
  }

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<bool> _checkAdminRole() async {
    final role = await _authService.getUserRole();
    if (role == 'admin' || role == 'superadmin') return true;

    // TODO(diagnóstico): quitar el detalle cuando el login web quede estable.
    final detalle = switch (_authService) {
      FirebaseAuthService s => s.lastRoleDiagnostic,
      _ => null,
    };

    await _authService.logout();
    _showErrorSnack(
      'Acceso denegado. Solo administradores pueden ingresar.'
      '${detalle != null ? '\n($detalle)' : ''}',
    );
    return false;
  }

  Future<void> _handleEmailSubmit() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isLoading = true);

    try {
      final email = _emailCtrl.text.trim();
      final password = _passwordCtrl.text.trim();

      await _authService.signInWithEmail(email, password);

      if (!mounted) return;
      if (!await _checkAdminRole()) return;

      // En web el permiso de notificaciones espera al usuario: no bloquea el login.
      unawaited(FcmTokenService.ensureTokenIfMissingForCurrentUser());
      await _redirectByRole();
    } catch (e) {
      _showErrorSnack(_getFriendlyAuthMessage(e.toString()));
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _handleGoogleLogin() async {
    setState(() => _isLoading = true);

    try {
      final res = await _authService.signInWithGoogle();

      if (res == null) return;

      if (!mounted) return;
      if (!await _checkAdminRole()) return;

      // En web el permiso de notificaciones espera al usuario: no bloquea el login.
      unawaited(FcmTokenService.ensureTokenIfMissingForCurrentUser());
      await _redirectByRole();
    } catch (e) {
      _showErrorSnack(_getFriendlyAuthMessage(e.toString()));
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // El rol ya fue validado en _checkAdminRole: solo admins llegan aquí.
  Future<void> _redirectByRole() async {
    if (!mounted) return;
    Modular.to.navigate('/admin/');
  }

  String _getFriendlyAuthMessage(String error) {
    final message = error.toLowerCase();

    if (message.contains('wrong-password') ||
        message.contains('invalid-credential') ||
        message.contains('credential is incorrect') ||
        message.contains('malformed or has expired')) {
      return 'Correo o contraseña incorrectos. Verifica tus datos e inténtalo nuevamente.';
    }

    if (message.contains('no está registrada')) {
      return 'Tu cuenta de Google no está registrada en el sistema.';
    }

    if (message.contains('user-not-found')) {
      return 'No encontramos una cuenta con ese correo.';
    }

    if (message.contains('invalid-email')) {
      return 'El correo ingresado no es válido.';
    }

    if (message.contains('too-many-requests')) {
      return 'Se realizaron demasiados intentos. Espera un momento e inténtalo otra vez.';
    }

    if (message.contains('network-request-failed')) {
      return 'No se pudo conectar a internet. Revisa tu conexión.';
    }

    if (message.contains('email-already-in-use')) {
      return 'Ese correo ya está registrado. Intenta iniciar sesión.';
    }

    if (message.contains('weak-password')) {
      return 'La contraseña es muy débil. Usa al menos 6 caracteres.';
    }

    if (message.contains('popup_closed') ||
        message.contains('popup-closed') ||
        message.contains('cancel') ||
        message.contains('cancelled')) {
      return 'Se canceló el inicio de sesión con Google.';
    }

    return 'No se pudo completar la operación. Inténtalo nuevamente.';
  }

  void _showErrorSnack(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Colors.redAccent,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  InputDecoration _pillDecoration({
    required String hint,
    required IconData icon,
    Widget? suffixIcon,
  }) {
    return InputDecoration(
      hintText: hint,
      filled: true,
      fillColor: Palette.fieldBg,
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      prefixIcon: Icon(icon, color: Palette.primary),
      suffixIcon: suffixIcon,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(30),
        borderSide: const BorderSide(color: Colors.black26),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(30),
        borderSide: const BorderSide(color: Colors.black26),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(30),
        borderSide: const BorderSide(color: Palette.primary),
      ),
    );
  }

  Widget _googleFullButton() {
    return SizedBox(
      width: double.infinity,
      height: 54,
      child: OutlinedButton(
        onPressed: _isLoading ? null : _handleGoogleLogin,
        style: OutlinedButton.styleFrom(
          backgroundColor: Colors.white,
          foregroundColor: Colors.black87,
          side: BorderSide(color: Colors.black.withValues(alpha: 0.12)),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(30),
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: const [
            FaIcon(FontAwesomeIcons.google, size: 18, color: Palette.primary),
            SizedBox(width: 12),
            Text(
              'Continuar con Google',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);

    return Scaffold(
      resizeToAvoidBottomInset: true,
      body: GradientBackground(
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight:
                    media.size.height -
                    media.padding.top -
                    media.padding.bottom,
              ),
              child: Center(
                child: RoundedCard(
                  color: Colors.white.withValues(alpha: 0.55),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const LoginHeader(),
                        const SizedBox(height: 16),

                        TextFormField(
                          controller: _emailCtrl,
                          keyboardType: TextInputType.emailAddress,
                          decoration: _pillDecoration(
                            hint: 'Ingrese su correo',
                            icon: Icons.email,
                          ),
                          validator: (value) {
                            if (value == null || value.trim().isEmpty) {
                              return 'Ingresa tu correo';
                            }
                            if (!value.contains('@')) {
                              return 'Correo inválido';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 16),

                        TextFormField(
                          controller: _passwordCtrl,
                          obscureText: _obscurePassword,
                          decoration: _pillDecoration(
                            hint: 'Ingrese su contraseña',
                            icon: Icons.lock,
                            suffixIcon: IconButton(
                              onPressed: () => setState(
                                () => _obscurePassword = !_obscurePassword,
                              ),
                              icon: Icon(
                                _obscurePassword
                                    ? Icons.visibility_rounded
                                    : Icons.visibility_off_rounded,
                              ),
                            ),
                          ),
                          validator: (value) {
                            if (value == null || value.trim().isEmpty) {
                              return 'Ingresa tu contraseña';
                            }
                            if (value.length < 6) {
                              return 'Mínimo 6 caracteres';
                            }
                            return null;
                          },
                        ),

                        const SizedBox(height: 16),

                        AppButton(
                          label: 'INICIAR SESIÓN',
                          isLoading: _isLoading,
                          onPressed: () async {
                            if (_isLoading) return;
                            await _handleEmailSubmit();
                          },
                        ),

                        const SizedBox(height: 18),

                        _googleFullButton(),
                      ],
                    ),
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