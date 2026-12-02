import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_modular/flutter_modular.dart';

import 'package:quimisol_movil/features/auth/pages/login_screen.dart';
import 'package:quimisol_movil/features/auth/pages/login_screen_web.dart';
import 'package:quimisol_movil/features/auth/pages/completar_perfil.dart';

class AuthModule extends Module {
  @override
  void routes(RouteManager r) {
    // 🌐 Web: login exclusivo de admin · 📱 App: login normal
    r.child(
      '/login',
      child: (_) => kIsWeb ? const LoginScreenWeb() : const LoginScreen(),
    );
    r.child('/perfil-completar', child: (_) => const PerfilCompletarPage());
  }
}
