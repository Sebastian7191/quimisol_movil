import 'package:cloud_firestore/cloud_firestore.dart';

class EntregaItem {
  final String id;

  final String? pedidoCodigo;
  final String? clienteNombre;
  final String? direccion;

  final double? total;
  final String estado;

  final double? rating; // 1..5
  final String? ratingComment;

  /// Fecha de entrega (o del último movimiento si aún no se entregó).
  /// Null si el pedido no tiene ninguna fecha.
  final DateTime? deliveredAt;

  EntregaItem({
    required this.id,
    required this.estado,
    this.deliveredAt,
    this.pedidoCodigo,
    this.clienteNombre,
    this.direccion,
    this.total,
    this.rating,
    this.ratingComment,
  });

  factory EntregaItem.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? {};

    DateTime? fecha(dynamic v) => v is Timestamp ? v.toDate() : null;

    // fecha_entrega se guarda al marcar "Entregado". Pedidos anteriores no la
    // tienen: se usa el último movimiento del pedido.
    final deliveredAt =
        fecha(d['fecha_entrega']) ??
        fecha(d['updatedAt']) ??
        fecha(d['createdAt']);

    double? total;
    final t = d['total'];
    if (t is num) total = t.toDouble();

    // La calificación de la entrega la deja el cliente en reviewEntrega.
    final review = d['reviewEntrega'];
    final reviewMap = review is Map ? review : const {};

    double? rating;
    final r = reviewMap['rating'] ?? d['rating'];
    if (r is num) rating = r.toDouble();

    final comment =
        (reviewMap['comentario'] ?? d['rating_comment'])?.toString();

    return EntregaItem(
      id: doc.id,
      pedidoCodigo: d['codigo']?.toString(),
      clienteNombre: d['cliente_nombre']?.toString(),
      direccion: d['direccion']?.toString(),
      total: total,
      estado: (d['estado'] ?? 'desconocido').toString(),
      rating: rating,
      ratingComment: comment,
      deliveredAt: deliveredAt,
    );
  }
}
