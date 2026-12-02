import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Sesión única SOLO para web (mismo flujo que la rama dev_web).
/// En móvil se sigue usando [SessionService].
///
/// - [registerNewSession]: tras un login exitoso. Genera un token nuevo,
///   lo guarda en Firestore (invalida las otras sesiones) y escucha cambios.
/// - [resumeListening]: al reabrir con sesión activa. Solo escucha con el
///   token guardado, sin invalidar a nadie.
/// - Si el token en Firestore cambia, emite en [sessionInvalidated].
class WebSessionService {
  static final WebSessionService _instance = WebSessionService._();
  factory WebSessionService() => _instance;
  WebSessionService._();

  static const _prefKey = 'quimisol_session_token';

  final _db = FirebaseFirestore.instance;

  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _sub;
  String? _currentUid;
  bool _registering = false;

  // Descarta listeners/escrituras de llamadas anteriores que se crucen.
  int _generation = 0;

  final _kickController = StreamController<void>.broadcast();

  /// Emite un evento cuando la sesión fue tomada por otro dispositivo.
  Stream<void> get sessionInvalidated => _kickController.stream;

  /// Llamar tras un login exitoso.
  Future<void> registerNewSession(String uid) async {
    final gen = await _reset();
    _currentUid = uid;
    _registering = true;

    final token = _generateToken();

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefKey, token);
    } catch (e) {
      debugPrint('WebSessionService: error guardando token local: $e');
    }

    try {
      await _db.collection('usuarios').doc(uid).set(
        {'sessionToken': token},
        SetOptions(merge: true),
      );
    } catch (e) {
      debugPrint('WebSessionService: error al escribir token: $e');
    }

    if (gen != _generation) return;
    _registering = false;
    _startListening(uid, token, gen);
  }

  /// Llamar al reabrir con un usuario ya autenticado.
  Future<void> resumeListening(String uid) async {
    // Ya escuchando (o registrando tras el login) para este usuario.
    if (_currentUid == uid && (_sub != null || _registering)) return;

    final gen = await _reset();
    _currentUid = uid;

    String? token;
    try {
      final prefs = await SharedPreferences.getInstance();
      token = prefs.getString(_prefKey);
    } catch (_) {}

    // Sin token local no hay con qué comparar: no se escucha.
    if (gen != _generation || token == null) return;
    _startListening(uid, token, gen);
  }

  /// Logout explícito: detiene la escucha y borra el token local.
  Future<void> stopSession() async {
    await _reset();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_prefKey);
    } catch (_) {}
  }

  /// Solo detiene la escucha, sin borrar el token local.
  Future<void> stopListening() async {
    await _reset();
  }

  void _startListening(String uid, String token, int gen) {
    _sub = _db.collection('usuarios').doc(uid).snapshots().listen((snap) {
      if (gen != _generation || !snap.exists) return;
      // Reflejo local de una escritura aún no confirmada: se ignora.
      if (snap.metadata.hasPendingWrites) return;

      final remoteToken = snap.data()?['sessionToken'] as String?;
      if (remoteToken != null && remoteToken != token) {
        debugPrint('WebSessionService: sesión invalidada (token cambió)');
        _kickController.add(null);
      }
    });
  }

  Future<int> _reset() async {
    final gen = ++_generation;
    _registering = false;
    _currentUid = null;
    await _sub?.cancel();
    _sub = null;
    return gen;
  }

  String _generateToken() {
    final rng = Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${DateTime.now().millisecondsSinceEpoch}_$hex';
  }
}
