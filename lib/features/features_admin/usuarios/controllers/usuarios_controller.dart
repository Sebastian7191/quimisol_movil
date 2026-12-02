import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:quimisol_movil/core/utils/user_name_resolver.dart';
import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';

import 'package:quimisol_movil/shared/services/auth_service.dart';

import '../data/user_row.dart';

class UsuariosController {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  // Search & filter
  final TextEditingController searchCtrl = TextEditingController();
  String roleFilter = 'Todos';

  // ================= PERMISOS =================

  Future<String?> getCurrentUserRole() {
    return Modular.get<AuthService>().getUserRole();
  }

  Future<bool> isCurrentUserSuperAdmin() async {
    return (await getCurrentUserRole()) == 'superadmin';
  }

  // ================= STREAM =================

  Stream<QuerySnapshot<Map<String, dynamic>>> usersStream() {
    return _db.collection('usuarios').snapshots();
  }

  // ================= FILTER =================

  bool matches({
    required Map<String, dynamic> data,
    required String query,
    required String roleFilter,
  }) {
    final name = UserNameResolver.display(data, fallback: '').toLowerCase();
    final email = (data['email'] ?? '').toString().toLowerCase();
    final role = (data['role'] ?? '').toString().toLowerCase();

    // ocultar siempre superadmin
    if (role == 'superadmin') return false;

    if (roleFilter == 'baneados') {
      if (data['baneado'] != true) return false;
    } else if (roleFilter != 'Todos' && role != roleFilter) {
      return false;
    }
    if (query.isEmpty) return true;

    final q = query.toLowerCase();
    return name.contains(q) || email.contains(q) || role.contains(q);
  }

  // ================= MAP =================

  List<UserRow> buildUsers(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
    String query,
    String roleFilter,
  ) {
    final list = docs
        .where(
          (d) => matches(data: d.data(), query: query, roleFilter: roleFilter),
        )
        .map((d) => UserRow.fromFirestore(d.id, d.data()))
        .toList();

    list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return list;
  }

  // ================= ROLE =================

  Future<void> setRole({required String uid, required String role}) async {
    final userRef = _db.collection('usuarios').doc(uid);

    final superAdminRef = _db.collection('superadmins').doc(uid);
    final adminRef = _db.collection('admins').doc(uid);
    final clienteRef = _db.collection('clientes').doc(uid);
    final clienteMayoristaRef = _db.collection('clientes_mayoristas').doc(uid);
    final repartidorRef = _db.collection('repartidores').doc(uid);

    final snap = await userRef.get();
    final userData = snap.data() ?? {};

    final currentTargetRole =
        (userData['role'] ?? '').toString().trim().toLowerCase();
    final touchesAdmin = role == 'admin' || currentTargetRole == 'admin';

    if (touchesAdmin && !(await isCurrentUserSuperAdmin())) {
      throw Exception(
        'Solo un superadmin puede asignar o modificar el rol de administrador',
      );
    }

    final payload = <String, dynamic>{
      'uid': uid,
      'role': role,
      'name': userData['name'],
      'email': userData['email'],
      'photo': userData['photo'],
      'updated_at': FieldValue.serverTimestamp(),
      'from': 'usuarios',
    };

    final batch = _db.batch();

    final update = <String, dynamic>{
      'role': role,
      'updated_at': FieldValue.serverTimestamp(),
    };

    if (role != 'repartidor') {
      update['almacenId'] = FieldValue.delete();
    }

    if (role != 'cliente_mayorista') {
      update['nit'] = FieldValue.delete();
    } else {
      final nit = (userData['nit'] ?? '').toString().trim();
      if (nit.isNotEmpty) {
        update['nit'] = nit;
        payload['nit'] = nit;
      }
    }

    batch.set(userRef, update, SetOptions(merge: true));

    // limpiar roles anteriores
    batch.delete(superAdminRef);
    batch.delete(adminRef);
    batch.delete(clienteRef);
    batch.delete(clienteMayoristaRef);
    batch.delete(repartidorRef);

    // asignar nuevo rol
    if (role == 'superadmin') {
      batch.set(superAdminRef, payload, SetOptions(merge: true));
    } else if (role == 'admin') {
      batch.set(adminRef, payload, SetOptions(merge: true));
    } else if (role == 'cliente') {
      batch.set(clienteRef, payload, SetOptions(merge: true));
    } else if (role == 'cliente_mayorista') {
      batch.set(clienteMayoristaRef, payload, SetOptions(merge: true));
    } else if (role == 'repartidor') {
      final almacenId = (userData['almacenId'] ?? '').toString();
      if (almacenId.isNotEmpty) payload['almacenId'] = almacenId;
      batch.set(repartidorRef, payload, SetOptions(merge: true));
    }

    await batch.commit();
  }

  Future<void> setNit({required String uid, required String nit}) async {
    final userRef = _db.collection('usuarios').doc(uid);
    final mayoristaRef = _db.collection('clientes_mayoristas').doc(uid);

    final cleanNit = nit.trim();
    final snap = await userRef.get();
    final userData = snap.data() ?? {};
    final role = (userData['role'] ?? '').toString().trim().toLowerCase();

    final batch = _db.batch();

    batch.set(userRef, {
      'nit': cleanNit,
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    if (role == 'cliente_mayorista') {
      batch.set(mayoristaRef, {
        'uid': uid,
        'role': role,
        'name': userData['name'],
        'email': userData['email'],
        'photo': userData['photo'],
        'nit': cleanNit,
        'updated_at': FieldValue.serverTimestamp(),
        'from': 'usuarios',
      }, SetOptions(merge: true));
    }

    await batch.commit();
  }

  // ================= BANEO =================

  /// Solo se puede banear a clientes (no a staff ni repartidores).
  static bool esBaneable(String role) =>
      role == 'cliente' || role == 'cliente_mayorista';

  /// Deshabilita la cuenta en Firebase Auth, cierra sus sesiones y bloquea
  /// el correo para nuevos registros (Cloud Function `banearUsuario`).
  Future<void> banear({required String uid, String motivo = ''}) async {
    await _callBan('banearUsuario', {'uid': uid, 'motivo': motivo.trim()});
  }

  Future<void> desbanear({required String uid}) async {
    await _callBan('desbanearUsuario', {'uid': uid});
  }

  Future<void> _callBan(String name, Map<String, dynamic> data) async {
    try {
      await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable(name)
          .call(data);
    } on FirebaseFunctionsException catch (e) {
      throw Exception(e.message ?? e.code);
    }
  }

  // ================= ALMACÉN =================

  Stream<QuerySnapshot<Map<String, dynamic>>> almacenesStream() {
    return _db
        .collection('almacenes')
        .where('activo', isEqualTo: true)
        .snapshots();
  }

  Future<void> setAlmacen({
    required String uid,
    required String almacenId,
  }) async {
    final batch = _db.batch();

    final userRef = _db.collection('usuarios').doc(uid);
    final repRef = _db.collection('repartidores').doc(uid);

    batch.set(repRef, {
      'almacenId': almacenId,
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    batch.set(userRef, {
      'almacenId': almacenId,
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    await batch.commit();
  }

  // ================= DISPOSE =================

  void dispose() {
    searchCtrl.dispose();
  }
}
