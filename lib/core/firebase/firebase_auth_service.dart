import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:google_sign_in/google_sign_in.dart';

import 'package:quimisol_movil/shared/services/auth_service.dart';
import 'package:quimisol_movil/core/services/session/web_session_service.dart';

class FirebaseAuthService implements AuthService {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  // 🌐 Solo web (flujo dev_web). En móvil la sesión la maneja UserStore.
  final WebSessionService _webSession = WebSessionService();

  final GoogleSignIn _googleSignIn = GoogleSignIn(
    scopes: ['email'],
  );

  final FirebaseFunctions _functions = FirebaseFunctions.instanceFor(region: 'us-central1');

  @override
  Future<bool> isLoggedIn() async => _auth.currentUser != null;

  @override
  Future<String?> getUserId() async => _auth.currentUser?.uid;

  /// Detalle de la última lectura de rol en web (diagnóstico del login web).
  String? lastRoleDiagnostic;

  @override
  Future<String?> getUserRole() async {
    if (kIsWeb) return _getUserRoleWeb();

    final uid = _auth.currentUser?.uid;
    if (uid == null) return null;

    try {
      final doc = await _db.collection('usuarios').doc(uid).get();
      if (!doc.exists) return null;
      return doc.data()?['role'] as String?;
    } catch (_) {
      return null;
    }
  }

  // 🌐 Web: justo después del login Firestore puede no tener aún el token
  // del usuario y rechazar la lectura: se fuerza el token y se reintenta.
  Future<String?> _getUserRoleWeb() async {
    final user = _auth.currentUser;
    if (user == null) {
      lastRoleDiagnostic = 'sin sesión activa al leer el rol';
      debugPrint('[getUserRole] $lastRoleDiagnostic');
      return null;
    }
    final uid = user.uid;

    for (var intento = 1; intento <= 3; intento++) {
      try {
        await user.getIdToken();
        final doc = await _db
            .collection('usuarios')
            .doc(uid)
            .get(const GetOptions(source: Source.server));
        if (!doc.exists) {
          lastRoleDiagnostic = 'usuarios/$uid no existe';
          debugPrint('[getUserRole] $lastRoleDiagnostic');
          return null;
        }
        final raw = doc.data()?['role'];
        lastRoleDiagnostic = 'usuarios/$uid role="$raw"';
        debugPrint('[getUserRole] $lastRoleDiagnostic');
        final role = (raw ?? '').toString().trim().toLowerCase();
        return role.isEmpty ? null : role;
      } catch (e) {
        lastRoleDiagnostic = 'error leyendo usuarios/$uid: $e';
        debugPrint('[getUserRole] intento $intento: $lastRoleDiagnostic');
        if (intento < 3) {
          await Future.delayed(Duration(milliseconds: 400 * intento));
        }
      }
    }
    return null;
  }

  @override
  Future<bool> needsProfileCompletion() async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return false;

    final ref = _db.collection('usuarios').doc(uid);

    DocumentSnapshot<Map<String, dynamic>> doc;
    try {
      doc = await ref.get();
    } catch (_) {
      // Sin conexión: se usa lo último guardado en el teléfono.
      try {
        doc = await ref.get(const GetOptions(source: Source.cache));
      } catch (_) {
        return false;
      }
    }

    final data = doc.data() ?? <String, dynamic>{};

    // Admin y repartidores los crea el admin: no pasan por este paso.
    // Sin rol (documento recién creado o incompleto) cuenta como cliente.
    final role = (data['role'] ?? '').toString().trim().toLowerCase();
    if (role.isNotEmpty && role != 'cliente' && role != 'cliente_mayorista') {
      return false;
    }

    if (data['profile_completed'] == true) return false;

    // No está marcado como completo: se revisan los datos reales.
    // La ubicación es opcional (se puede agregar al hacer un pedido).
    final name = (data['name'] ?? data['nombre'] ?? '').toString().trim();
    final phone = (data['phone'] ?? data['telefono'] ?? '').toString().trim();
    if (name.isEmpty || phone.length < 7) return true;

    // Tiene todo pero le faltaba la marca (cuentas anteriores): se marca.
    try {
      await ref.set({'profile_completed': true}, SetOptions(merge: true));
    } catch (_) {}
    return false;
  }

  @override
  Future<void> signInWithEmail(String email, String password) async {
    try {
      final cred = await _auth.signInWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );

      // 🌐 Web (flujo dev_web): registrar la sesión antes de seguir.
      final uid = cred.user?.uid;
      if (kIsWeb && uid != null) await _webSession.registerNewSession(uid);
    } on FirebaseAuthException catch (e) {
      throw Exception(_firebaseError(e));
    }
  }

  /// Mensaje que muestra la app cuando la cuenta o el correo están baneados.
  static const String mensajeCuentaSuspendida =
      'Tu cuenta fue suspendida por Quimisol. Si crees que es un error, comunícate con nosotros.';

  static const String mensajeCorreoSuspendido =
      'Este correo fue suspendido y no puede registrarse en Quimisol.';

  /// Consulta si el correo está baneado. Si la función no responde (sin
  /// conexión, no desplegada) deja seguir: el backend igual bloquea la
  /// cuenta al crearse.
  Future<bool> _correoBaneado(String email) async {
    try {
      final res = await _functions
          .httpsCallable('correoBaneado')
          .call({'email': email.trim().toLowerCase()});
      final data = res.data;
      return data is Map && data['baneado'] == true;
    } catch (e) {
      debugPrint('[correoBaneado] $e');
      return false;
    }
  }

  @override
  Future<void> registerWithEmail(String email, String password) async {
    if (await _correoBaneado(email)) {
      throw Exception(mensajeCorreoSuspendido);
    }

    try {
      final cred = await _auth.createUserWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );

      await _db.collection('usuarios').doc(cred.user!.uid).set({
        'email': email.trim(),
        'role': 'cliente',
        'profile_completed': false,
        'created_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } on FirebaseAuthException catch (e) {
      throw Exception(_firebaseError(e));
    }
  }

  @override
  Future<GoogleLoginResult?> signInWithGoogle() async {
    if (kIsWeb) return _signInWithGoogleWeb();

    try {
      try {
        await _googleSignIn.signOut();
      } catch (_) {}

      final GoogleSignInAccount? googleUser = await _googleSignIn.signIn();

      // ✅ Canceló selección de cuenta: no navegar, no continuar
      if (googleUser == null) {
        return null;
      }

      final googleAuth = await googleUser.authentication;

      final credential = GoogleAuthProvider.credential(
        accessToken: googleAuth.accessToken,
        idToken: googleAuth.idToken,
      );

      final userCred = await _auth.signInWithCredential(credential);
      final user = userCred.user;

      if (user == null) {
        throw Exception('No se pudo obtener el usuario autenticado.');
      }

      // Cuenta nueva de Google con un correo baneado: no se le crea perfil.
      if (await _correoBaneado(user.email ?? '')) {
        await logout();
        throw Exception(mensajeCorreoSuspendido);
      }

      final uid = user.uid;
      final ref = _db.collection('usuarios').doc(uid);
      final doc = await ref.get();
      final data = doc.data() ?? <String, dynamic>{};

      final bool isProfileCompleted =
          doc.exists && data['profile_completed'] == true;

      final String existingRole = (data['role'] ?? '').toString().trim();
      final bool hasRole = existingRole.isNotEmpty;

      final String existingName = (data['name'] ?? '').toString().trim();
      final String existingPhoto = (data['photo'] ?? '').toString().trim();

      final String googleName = (user.displayName ?? '').trim();
      final String googlePhoto = (user.photoURL ?? '').trim();
      final String googleEmail = (user.email ?? '').trim();

      final Map<String, dynamic> payload = {
        'email': googleEmail,
        if (!hasRole) 'role': 'cliente',
        'profile_completed': isProfileCompleted,
        if (existingName.isEmpty && googleName.isNotEmpty) 'name': googleName,
        if (existingPhoto.isEmpty && googlePhoto.isNotEmpty)
          'photo': googlePhoto,
        if (!doc.exists) 'created_at': FieldValue.serverTimestamp(),
        'updated_at': FieldValue.serverTimestamp(),
      };

      await ref.set(payload, SetOptions(merge: true));

      return GoogleLoginResult(
        isNewUser: !isProfileCompleted,
        name: existingName.isNotEmpty
            ? existingName
            : (googleName.isNotEmpty ? googleName : null),
        photoUrl: existingPhoto.isNotEmpty
            ? existingPhoto
            : (googlePhoto.isNotEmpty ? googlePhoto : null),
      );
    } on FirebaseAuthException catch (e) {
      throw Exception(_firebaseError(e));
    } catch (e) {
      throw Exception('Error al iniciar con Google: $e');
    }
  }

  // 🌐 Web (flujo dev_web): popup de Firebase, solo cuentas ya registradas.
  Future<GoogleLoginResult?> _signInWithGoogleWeb() async {
    try {
      final provider = GoogleAuthProvider()
        ..addScope('email')
        ..setCustomParameters({'prompt': 'select_account'});

      final UserCredential userCred;
      try {
        userCred = await _auth.signInWithPopup(provider);
      } on FirebaseAuthException catch (e) {
        if (e.code == 'popup-closed-by-user' ||
            e.code == 'cancelled-popup-request' ||
            e.code == 'popup-blocked') {
          return null;
        }
        rethrow;
      }

      final user = userCred.user!;
      final ref = _db.collection('usuarios').doc(user.uid);
      final doc = await ref.get();

      if (!doc.exists) {
        await _auth.signOut();
        throw Exception('Tu cuenta de Google no está registrada en el sistema.');
      }

      final data = doc.data();
      final bool isProfileCompleted = data?['profile_completed'] == true;

      final String? existingRole = data?['role'] as String?;
      final bool hasRole = existingRole != null && existingRole.isNotEmpty;

      await ref.set({
        'email': user.email,
        if (!hasRole) 'role': 'cliente',
        'profile_completed': isProfileCompleted,
        if (user.displayName != null) 'name': user.displayName,
        if (user.photoURL != null) 'photo': user.photoURL,
        'updated_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      // Registrar sesión única
      await _webSession.registerNewSession(user.uid);

      return GoogleLoginResult(
        isNewUser: !isProfileCompleted,
        name: user.displayName,
        photoUrl: user.photoURL,
      );
    } on FirebaseAuthException catch (e) {
      throw Exception(_firebaseError(e));
    } catch (e) {
      throw Exception('No se pudo iniciar sesión con Google: $e');
    }
  }

  @override
  Future<void> logout() async {
    if (kIsWeb) {
      // 🌐 Web (flujo dev_web): sin GoogleSignIn, el popup es de Firebase.
      await _webSession.stopSession();
      await _auth.signOut();
      return;
    }

    await _auth.signOut();

    try {
      await _googleSignIn.disconnect();
    } catch (_) {
      try {
        await _googleSignIn.signOut();
      } catch (_) {}
    }
  }

  @override
  Future<void> sendPasswordResetCode(String email) async {
    try {
      final callable = _functions.httpsCallable('enviarCodigoRecuperacion');
      await callable.call({'email': email.trim().toLowerCase()});
    } on FirebaseFunctionsException catch (e) {
      throw Exception(e.message ?? 'Error al enviar el código');
    }
  }

  @override
  Future<void> verifyResetCode(String email, String code) async {
    try {
      final callable = _functions.httpsCallable('verificarCodigo');
      await callable.call({
        'email': email.trim().toLowerCase(),
        'code': code.trim(),
      });
    } on FirebaseFunctionsException catch (e) {
      throw Exception(e.message ?? 'Código incorrecto');
    }
  }

  @override
  Future<void> resetPasswordWithCode(String email, String code, String newPassword) async {
    try {
      final callable = _functions.httpsCallable('verificarYResetear');
      await callable.call({
        'email': email.trim().toLowerCase(),
        'code': code.trim(),
        'newPassword': newPassword,
      });
      await _auth.signInWithEmailAndPassword(
        email: email.trim(),
        password: newPassword,
      );
    } on FirebaseFunctionsException catch (e) {
      throw Exception(e.message ?? 'Error al cambiar la contraseña');
    } on FirebaseAuthException catch (e) {
      throw Exception(_firebaseError(e));
    }
  }

  String _firebaseError(FirebaseAuthException e) {
    switch (e.code) {
      case 'user-not-found':
        return 'No existe una cuenta con este correo.';
      case 'wrong-password':
        return 'Contraseña incorrecta.';
      case 'email-already-in-use':
        return 'Este correo ya está registrado.';
      case 'invalid-email':
        return 'El correo no es válido.';
      case 'weak-password':
        return 'La contraseña es muy débil.';
      case 'user-disabled':
        return mensajeCuentaSuspendida;
      default:
        return e.message ?? 'Error desconocido.';
    }
  }
}