
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:quimisol_movil/core/constants/pedido_estado.dart';
import 'package:quimisol_movil/core/theme/palette.dart';

import '../controllers/detalle_controller.dart';
import '../data/detalle_data.dart';
import '../data/pedido_item.dart';

import 'widgets/detalle_widgets/edit_row.dart';
import 'widgets/detalle_widgets/empty_box.dart';
import 'widgets/detalle_widgets/footer_detalle.dart';
import 'widgets/detalle_widgets/header_detalle.dart';
import 'widgets/detalle_widgets/repartidor_picker.dart';
import 'widgets/detalle_widgets/section_card.dart';
import 'widgets/detalle_widgets/entrega_info.dart';

Future<void> showPedidoDetalleDialog(
  BuildContext context,
  String pedidoId, {
  PedidoDetalleController? controller,
}) {
  final ctrl = controller ?? PedidoDetalleController();
  return showDialog(
    context: context,
    barrierDismissible: true,
    builder: (_) => _PedidoDetalleDialog(pedidoId: pedidoId, controller: ctrl),
  );
}

class _PedidoDetalleDialog extends StatelessWidget {
  const _PedidoDetalleDialog({
    required this.pedidoId,
    required this.controller,
  });

  final String pedidoId;
  final PedidoDetalleController controller;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
      backgroundColor: Colors.transparent,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 920),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: Material(
              color: Palette.white,
              child: FutureBuilder<PedidoDetalleData>(
                future: controller.fetchPedido(pedidoId),
                builder: (context, snap) {
                  if (snap.connectionState == ConnectionState.waiting) {
                    return const SizedBox(
                      height: 240,
                      child: Center(child: CircularProgressIndicator()),
                    );
                  }
                  if (snap.hasError) {
                    return SizedBox(
                      height: 240,
                      child: Center(
                        child: Text('Error cargando pedido: ${snap.error}'),
                      ),
                    );
                  }

                  final pedido = snap.data!;
                  return _PedidoDetalleForm(
                    pedido: pedido,
                    controller: controller,
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PedidoDetalleForm extends StatefulWidget {
  const _PedidoDetalleForm({required this.pedido, required this.controller});

  final PedidoDetalleData pedido;
  final PedidoDetalleController controller;

  @override
  State<_PedidoDetalleForm> createState() => _PedidoDetalleFormState();
}

class _PedidoDetalleFormState extends State<_PedidoDetalleForm> {
  bool _saving = false;

  late String _estadoEdit;
  late String _estadoPagoEdit;
  DateTime? _fechaEnvioEdit;
  double? _costoEnvioEdit;
  String? _repartidorUidEdit;
  String? _repartidorNombreEdit;

  late TextEditingController _costoCtrl;
  late TextEditingController _motivoRechazoCtrl;

  bool get _esEfectivo =>
      widget.pedido.tipoPago.trim().toLowerCase().contains('efect');

  // Se basa en el estado guardado, no en el editado: un pedido entregado
  // queda bloqueado aunque se cambie el dropdown.
  bool get _yaEntregado =>
      normalizeEstado(widget.pedido.estado) == kEstadoEntregado;

  // Un pedido cancelado (por el cliente o por pago vencido) también queda
  // cerrado: no se puede reabrir ni cambiar su pago desde el admin.
  bool get _yaCancelado =>
      normalizeEstado(widget.pedido.estado) == kEstadoCancelado;

  bool get _soloLectura => _yaEntregado || _yaCancelado;

  bool get _locked => _saving || _soloLectura;

  @override
  void initState() {
    super.initState();
    _estadoEdit = normalizeEstado(widget.pedido.estado);
    _estadoPagoEdit = _normalizeEstadoPago(widget.pedido.estadoPago);
    _fechaEnvioEdit = widget.pedido.fechaEnvio;
    _costoEnvioEdit = widget.pedido.costoEnvio;
    _repartidorUidEdit = widget.pedido.repartidorUid;
    _repartidorNombreEdit = widget.pedido.repartidorNombre;

    _costoCtrl = TextEditingController(
      text: _moneyNoSuffix(_costoEnvioEdit ?? 0),
    );
    _motivoRechazoCtrl = TextEditingController(
      text: widget.pedido.motivoRechazoPago,
    );
    // El botón Guardar depende de si hay motivo de rechazo escrito.
    _motivoRechazoCtrl.addListener(() {
      if (mounted) setState(() {});
    });

    if (!_esEfectivo && _estadoPagoEdit == 'rechazado' && !_soloLectura) {
      _estadoEdit = kEstadoPendiente;
    }
  }

  @override
  void dispose() {
    _costoCtrl.dispose();
    _motivoRechazoCtrl.dispose();
    super.dispose();
  }

  String _normalizeEstadoPago(String? v) {
    final s = (v ?? '').trim().toLowerCase();
    if (s.contains('pag')) return 'pagado';
    if (s.contains('rech')) return 'rechazado';
    return 'pendiente';
  }

  void _applyCostoFromText() {
    final raw = _costoCtrl.text.trim();
    final v = _parseMoney(raw);
    setState(() => _costoEnvioEdit = v < 0 ? 0 : v);
  }

  static const _minAnticipacionEnvio = Duration(minutes: 20);

  DateTime _minFechaEnvio() => DateTime.now().add(_minAnticipacionEnvio);

  String _hhmm(DateTime d) =>
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  void _avisoFechaMinima(DateTime min) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'La fecha de envío debe ser al menos 20 minutos después de la hora '
          'actual (desde las ${_hhmm(min)}).',
        ),
      ),
    );
  }

  Future<void> _pickFechaEnvio() async {
    final min = _minFechaEnvio();
    final current = _fechaEnvioEdit;
    final initial = (current == null || current.isBefore(min)) ? min : current;

    final firstDay = DateTime(min.year, min.month, min.day);
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: firstDay,
      lastDate: DateTime(min.year + 3),
    );
    if (date == null || !mounted) return;

    DateTime conHora(TimeOfDay t) =>
        DateTime(date.year, date.month, date.day, t.hour, t.minute);

    // showTimePicker no permite deshabilitar "Aceptar", así que el mínimo se
    // muestra en el encabezado y, si eligen una hora inválida, se reabre.
    var initialTime = TimeOfDay.fromDateTime(initial);
    var error = false;
    while (true) {
      final minNow = _minFechaEnvio();
      final esMismoDia = DateUtils.isSameDay(date, minNow);

      final time = await showTimePicker(
        context: context,
        initialTime: initialTime,
        helpText: !esMismoDia
            ? 'Hora de envío'
            : error
                ? 'Hora inválida · elige desde las ${_hhmm(minNow)}'
                : 'Hora de envío · desde las ${_hhmm(minNow)}',
        builder: (ctx, child) {
          if (!error || !esMismoDia) return child!;
          final theme = Theme.of(ctx);
          return Theme(
            data: theme.copyWith(
              timePickerTheme: theme.timePickerTheme.copyWith(
                helpTextStyle: theme.textTheme.labelLarge?.copyWith(
                  color: Palette.statsDanger,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            child: child!,
          );
        },
      );
      if (time == null || !mounted) return;

      final picked = conHora(time);
      final minCheck = _minFechaEnvio();
      if (!picked.isBefore(minCheck)) {
        setState(() => _fechaEnvioEdit = picked);
        return;
      }
      error = true;
      initialTime = TimeOfDay.fromDateTime(minCheck);
    }
  }

  /* ── Reglas de coherencia entre estado, fecha, repartidor y pago ──
     · Pendiente: nada obligatorio (se puede revisar/confirmar el pago antes).
     · Aceptado / En camino: fecha de envío + repartidor y, si es QR, pago Pagado.
     · Cancelado: nada obligatorio.
     · Pago QR rechazado: requiere motivo (y fuerza el estado a Pendiente). */

  bool get _esQr => widget.pedido.tipoPago.trim().toLowerCase().contains('qr');

  bool get _requiereAsignacion =>
      _estadoEdit == kEstadoAceptado || _estadoEdit == kEstadoEnCamino;

  bool get _faltaFecha => _requiereAsignacion && _fechaEnvioEdit == null;

  bool get _faltaRepartidor =>
      _requiereAsignacion &&
      (_repartidorUidEdit == null || _repartidorUidEdit!.isEmpty);

  bool get _faltaPagoQr =>
      _esQr && _requiereAsignacion && _estadoPagoEdit != 'pagado';

  bool get _faltaMotivoRechazo =>
      !_esEfectivo &&
      _estadoPagoEdit == 'rechazado' &&
      _motivoRechazoCtrl.text.trim().isEmpty;

  /// Qué falta, en el orden en que conviene resolverlo.
  List<String> get _faltantes => [
        if (_faltaPagoQr) 'pago QR en Pagado',
        if (_faltaFecha) 'fecha de envío',
        if (_faltaRepartidor) 'repartidor',
      ];

  bool get _bloqueadoGuardar =>
      _faltantes.isNotEmpty || _faltaMotivoRechazo;

  String _unir(List<String> xs) => xs.length <= 1
      ? xs.join()
      : '${xs.sublist(0, xs.length - 1).join(', ')} y ${xs.last}';

  /// Mensaje en rojo cuando no se puede guardar.
  String? get _avisoGuardar {
    if (_faltaMotivoRechazo) {
      return 'Escribe el motivo del rechazo del pago para poder guardar.';
    }
    final f = _faltantes;
    if (f.isEmpty) return null;
    final accion = _estadoEdit == kEstadoAceptado ? 'aceptar' : 'guardar';
    return 'Para $accion el pedido falta: ${_unir(f)}.';
  }

  /// Texto de ayuda cuando sí se puede guardar.
  String get _ayudaGuardar {
    if (_estadoEdit == kEstadoCancelado) return 'El pedido se guardará como cancelado.';
    if (_estadoEdit == kEstadoPendiente) {
      final pasos = [
        if (_esQr && _estadoPagoEdit != 'pagado') 'confirmar el pago QR',
        if (_fechaEnvioEdit == null) 'asignar fecha de envío',
        if (_repartidorUidEdit == null || _repartidorUidEdit!.isEmpty)
          'asignar repartidor',
      ];
      return pasos.isEmpty
          ? 'Listo: ya puedes cambiar el estado a Aceptado.'
          : 'Para aceptarlo: ${_unir(pasos)}.';
    }
    return 'Todo en orden para guardar.';
  }

  Future<void> _saveChanges() async {
    if (_soloLectura || _bloqueadoGuardar) return;
    _applyCostoFromText();

    // Solo se valida si la fecha fue cambiada; una fecha ya guardada que
    // quedó en el pasado no debe bloquear otros cambios (p. ej. cancelar).
    final fecha = _fechaEnvioEdit;
    final min = _minFechaEnvio();
    if (fecha != null &&
        fecha != widget.pedido.fechaEnvio &&
        fecha.isBefore(min)) {
      _avisoFechaMinima(min);
      return;
    }

    setState(() => _saving = true);

    // Revalida al guardar: otro pedido pudo asignarse mientras tanto, o la
    // fecha cambió después de elegir al repartidor.
    final uid = _repartidorUidEdit;
    if (fecha != null &&
        uid != null &&
        uid.isNotEmpty &&
        _estadoEdit != kEstadoCancelado) {
      try {
        final ocupados = await widget.controller.fetchRepartidoresOcupados(
          fechaEnvio: fecha,
          excludePedidoId: widget.pedido.id,
        );
        final ocupadoEn = ocupados[uid];
        if (ocupadoEn != null) {
          if (!mounted) return;
          setState(() => _saving = false);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: Palette.statsDanger,
              content: Text(
                'El repartidor ya tiene otro pedido a las ${_hhmm(ocupadoEn)}. '
                'Elige otro repartidor o cambia la fecha.',
              ),
            ),
          );
          return;
        }
      } catch (e) {
        if (!mounted) return;
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudo verificar al repartidor: $e')),
        );
        return;
      }
    }

    try {
      await widget.controller.guardarCambios(
        pedidoId: widget.pedido.id,
        nuevoEstado: _estadoEdit,
        nuevoEstadoPago: _esEfectivo ? 'pendiente' : _estadoPagoEdit,
        motivoRechazoPago: (!_esEfectivo && _estadoPagoEdit == 'rechazado')
            ? _motivoRechazoCtrl.text.trim()
            : null,
        fechaEnvio: _fechaEnvioEdit,
        costoEnvio: _costoEnvioEdit ?? 0,
        repartidorUid: _repartidorUidEdit,
        repartidorNombre: _repartidorNombreEdit,
      );

      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Pedido actualizado ✅')));
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Error al guardar: $e')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pedido = widget.pedido;
    final costoEnvio = _costoEnvioEdit ?? pedido.costoEnvio;
    final totalFinal = pedido.totalProductos + costoEnvio;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Header(
          codigo: pedido.codigo,
          estado: normalizeEstado(
            (!_esEfectivo && _estadoPagoEdit == 'rechazado' && !_soloLectura)
                ? kEstadoPendiente
                : pedido.estado,
          ),
          createdAt: pedido.createdAt,
          onClose: _saving ? null : () => Navigator.pop(context),
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LayoutBuilder(
                  builder: (context, c) {
                    final isWide = c.maxWidth >= 780;
                    final left = SectionCard(
                      title: 'Entrega',
                      icon: Icons.location_on_rounded,
                      child: EntregaInfo(
                        ubNombre: pedido.ubicacionNombre,
                        direccion: pedido.direccion,
                        departamento: pedido.departamento,
                      ),
                    );
                    final right = SectionCard(
                      title: 'Cliente',
                      icon: Icons.person_rounded,
                      child: _ClienteInfoWidget(
                        uidCliente: pedido.uidCliente,
                        codigoPedido: pedido.codigo,
                        conteoItems: pedido.items.length,
                        controller: widget.controller,
                      ),
                    );

                    if (isWide) {
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 6, child: left),
                          const SizedBox(width: 14),
                          Expanded(flex: 4, child: right),
                        ],
                      );
                    }
                    return Column(
                      children: [left, const SizedBox(height: 14), right],
                    );
                  },
                ),
                const SizedBox(height: 14),
                SectionCard(
                  title: 'Gestión',
                  icon: Icons.tune_rounded,
                  child: _GestionSection(
                    readOnly: _soloLectura,
                    pedido: pedido,
                    estadoEdit: _estadoEdit,
                    onEstadoChanged:
                        (_locked ||
                            (!_esEfectivo && _estadoPagoEdit == 'rechazado'))
                        ? null
                        : (v) => setState(() => _estadoEdit = v),
                    fechaEnvioEdit: _fechaEnvioEdit,
                    onPickFecha: _locked ? null : _pickFechaEnvio,
                    costoCtrl: _costoCtrl,
                    costoEnvioEdit: _costoEnvioEdit,
                    onCostoChanged: _locked ? null : (_) => _applyCostoFromText(),
                    repartidorUidEdit: _repartidorUidEdit,
                    repartidorNombreEdit: _repartidorNombreEdit,
                    onRepartidorChanged: _locked
                        ? null
                        : (uid, nombre) {
                            setState(() {
                              _repartidorUidEdit = uid;
                              _repartidorNombreEdit = nombre;
                            });
                          },
                    controller: widget.controller,
                  ),
                ),
                const SizedBox(height: 14),
                SectionCard(
                  title: 'Pago',
                  icon: Icons.payments_rounded,
                  child: _PagoInfoWidget(
                    readOnly: _soloLectura,
                    pedido: pedido,
                    estadoPagoEdit: _estadoPagoEdit,
                    motivoRechazoCtrl: _motivoRechazoCtrl,
                    onEstadoPagoChanged: _locked || _esEfectivo
                        ? null
                        : (v) {
                            setState(() {
                              _estadoPagoEdit = v;
                              if (v == 'rechazado') {
                                _estadoEdit = kEstadoPendiente;
                              } else if (_motivoRechazoCtrl.text
                                  .trim()
                                  .isNotEmpty) {
                                _motivoRechazoCtrl.clear();
                              }
                            });
                          },
                  ),
                ),
                const SizedBox(height: 14),
                SectionCard(
                  title: 'Productos',
                  icon: Icons.shopping_bag_rounded,
                  trailing: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: Palette.button.withValues(alpha: 0.28),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: Palette.primary.withValues(alpha: 0.16),
                      ),
                    ),
                    child: Text(
                      '${pedido.items.length}',
                      style: const TextStyle(
                        color: Palette.ink,
                        fontWeight: FontWeight.w900,
                        fontSize: 14,
                      ),
                    ),
                  ),
                  child: pedido.items.isEmpty
                      ? const EmptyBox(text: 'No hay items en este pedido.')
                      : Column(
                          children: [
                            for (int i = 0; i < pedido.items.length; i++)
                              Padding(
                                padding: EdgeInsets.only(
                                  bottom: i == pedido.items.length - 1 ? 0 : 10,
                                ),
                                child: _ItemTile(item: pedido.items[i]),
                              ),
                          ],
                        ),
                ),
                const SizedBox(height: 14),
                SectionCard(
                  title: 'Totales',
                  icon: Icons.calculate_rounded,
                  child: _TotalesWidget(
                    totalProductos: pedido.totalProductos,
                    costoEnvio: costoEnvio,
                    totalFinal: totalFinal,
                  ),
                ),
              ],
            ),
          ),
        ),
        Footer(
          isSaving: _saving,
          readOnly: _soloLectura,
          readOnlyText: _yaCancelado
              ? 'Este pedido fue cancelado y no puede modificarse.'
              : null,
          aviso: _avisoGuardar,
          ayuda: _ayudaGuardar,
          onClose: _saving ? null : () => Navigator.pop(context),
          onSave: (_locked || _bloqueadoGuardar) ? null : _saveChanges,
        ),
      ],
    );
  }
}

class _ClienteInfoWidget extends StatelessWidget {
  const _ClienteInfoWidget({
    required this.uidCliente,
    required this.codigoPedido,
    required this.conteoItems,
    required this.controller,
  });

  final PedidoDetalleController controller;
  final String uidCliente;
  final String codigoPedido;
  final int conteoItems;

  @override
  Widget build(BuildContext context) {
    if (uidCliente.isEmpty) {
      return const EmptyBox(text: 'No hay cliente asociado.');
    }

    return FutureBuilder<Map<String, String>>(
      future: controller.fetchClienteInfo(uidCliente),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return _loadingField('Cargando cliente…');
        }

        final data = snap.data ?? {'nombre': '—', 'email': '—'};
        return _KeyValueList(
          rows: [
            _KV('Nombre', data['nombre'] ?? '—'),
            _KV('Email', data['email'] ?? '—'),
            _KV('Código', '#$codigoPedido', isStrong: true),
            _KV('Items', conteoItems.toString()),
          ],
        );
      },
    );
  }

  Widget _loadingField(String text) {
    return Container(
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Palette.fieldBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Palette.ink.withValues(alpha: 0.06)),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: Palette.ink.withValues(alpha: 0.7),
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _GestionSection extends StatelessWidget {
  const _GestionSection({
    required this.pedido,
    required this.estadoEdit,
    required this.onEstadoChanged,
    required this.fechaEnvioEdit,
    required this.onPickFecha,
    required this.costoCtrl,
    required this.costoEnvioEdit,
    required this.onCostoChanged,
    required this.repartidorUidEdit,
    required this.repartidorNombreEdit,
    required this.onRepartidorChanged,
    required this.controller,
    this.readOnly = false,
  });

  final bool readOnly;
  final PedidoDetalleData pedido;
  final String estadoEdit;
  final ValueChanged<String>? onEstadoChanged;
  final DateTime? fechaEnvioEdit;
  final VoidCallback? onPickFecha;
  final TextEditingController costoCtrl;
  final double? costoEnvioEdit;
  final ValueChanged<String>? onCostoChanged;
  final String? repartidorUidEdit;
  final String? repartidorNombreEdit;
  final Function(String? uid, String? nombre)? onRepartidorChanged;
  final PedidoDetalleController controller;

  @override
  Widget build(BuildContext context) {
    if (readOnly) {
      final repartidor = (repartidorNombreEdit ?? '').trim();
      return _KeyValueList(
        rows: [
          _KV('Estado', normalizeEstado(pedido.estado), isStrong: true),
          _KV(
            'Fecha envío',
            fechaEnvioEdit == null
                ? '—'
                : DateFormat('dd/MM/yyyy HH:mm', 'es_BO')
                    .format(fechaEnvioEdit!),
          ),
          _KV('Costo envío', _money(costoEnvioEdit ?? pedido.costoEnvio)),
          _KV('Repartidor', repartidor.isEmpty ? '—' : repartidor),
        ],
      );
    }

    return LayoutBuilder(
      builder: (context, c) {
        final isMobile = c.maxWidth < 640;

        if (isMobile) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _GestionFieldBlock(
                label: 'Estado',
                child: _EstadoDropdown(
                  value: estadoEdit,
                  onChanged: onEstadoChanged,
                ),
              ),
              const SizedBox(height: 14),
              _GestionFieldBlock(
                label: 'Fecha envío',
                child: _FechaEnvioField(
                  value: fechaEnvioEdit,
                  onTap: onPickFecha,
                  compact: true,
                ),
              ),
              const SizedBox(height: 14),
              _GestionFieldBlock(
                label: 'Costo envío',
                child: _CostoEnvioField(
                  controller: costoCtrl,
                  onChanged: onCostoChanged,
                ),
              ),
              const SizedBox(height: 14),
              _GestionFieldBlock(
                label: 'Repartidor',
                child: RepartidorPickerWidget(
                  pedidoId: pedido.id,
                  departamento: pedido.departamento,
                  almacenId: pedido.almacenId,
                  fechaEnvio: fechaEnvioEdit,
                  valueUid: repartidorUidEdit,
                  valueNombre: repartidorNombreEdit,
                  onChanged: onRepartidorChanged,
                  controller: controller,
                ),
              ),
            ],
          );
        }

        return Column(
          children: [
            EditRow(
              label: 'Estado',
              child: _EstadoDropdown(
                value: estadoEdit,
                onChanged: onEstadoChanged,
              ),
            ),
            const SizedBox(height: 10),
            EditRow(
              label: 'Fecha envío',
              child: _FechaEnvioField(
                value: fechaEnvioEdit,
                onTap: onPickFecha,
              ),
            ),
            const SizedBox(height: 10),
            EditRow(
              label: 'Costo envío',
              child: _CostoEnvioField(
                controller: costoCtrl,
                onChanged: onCostoChanged,
              ),
            ),
            const SizedBox(height: 10),
            EditRow(
              label: 'Repartidor',
              child: RepartidorPickerWidget(
                pedidoId: pedido.id,
                departamento: pedido.departamento,
                almacenId: pedido.almacenId,
                fechaEnvio: fechaEnvioEdit,
                valueUid: repartidorUidEdit,
                valueNombre: repartidorNombreEdit,
                onChanged: onRepartidorChanged,
                controller: controller,
              ),
            ),
          ],
        );
      },
    );
  }
}

class _GestionFieldBlock extends StatelessWidget {
  const _GestionFieldBlock({
    required this.label,
    required this.child,
  });

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: Palette.ink.withValues(alpha: 0.72),
            fontWeight: FontWeight.w900,
            fontSize: 14,
          ),
        ),
        const SizedBox(height: 8),
        child,
      ],
    );
  }
}

class _PagoInfoWidget extends StatelessWidget {
  const _PagoInfoWidget({
    required this.pedido,
    required this.estadoPagoEdit,
    required this.motivoRechazoCtrl,
    required this.onEstadoPagoChanged,
    this.readOnly = false,
  });

  final bool readOnly;
  final PedidoDetalleData pedido;
  final String estadoPagoEdit;
  final TextEditingController motivoRechazoCtrl;
  final ValueChanged<String>? onEstadoPagoChanged;

  String _tipoPagoLabel(String v) {
    final s = v.trim().toLowerCase();
    if (s.isEmpty) return '—';
    if (s.contains('qr')) return 'QR';
    if (s.contains('efect')) return 'Efectivo';
    return v;
  }

  String _estadoPagoLabel(String v) {
    final s = v.trim().toLowerCase();
    // Pedido cancelado sin pago confirmado: ya no se espera ningún pago.
    if (normalizeEstado(pedido.estado) == kEstadoCancelado &&
        !s.contains('pag')) {
      return s.contains('rech') ? 'Anulado (rechazado)' : 'Anulado';
    }
    if (s.isEmpty) return 'Pendiente';
    if (s.contains('rech')) return 'Rechazado';
    if (s.contains('pag')) return 'Pagado';
    if (s.contains('pend')) return 'Pendiente';
    return v;
  }

  bool get _esEfectivo => pedido.tipoPago.trim().toLowerCase().contains('efect');

  @override
  Widget build(BuildContext context) {
    if (_esEfectivo) {
      return Column(
        children: [
          _KeyValueList(
            rows: [
              _KV('Tipo de pago', 'Efectivo', isStrong: true),
              _KV('Estado pago', _estadoPagoLabel(pedido.estadoPago)),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Palette.fieldBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Palette.ink.withValues(alpha: 0.06)),
            ),
            child: const Text(
              'Este pedido será pagado en efectivo al momento de la entrega. No requiere comprobante ni validación de imagen.',
              style: TextStyle(
                color: Palette.ink,
                fontWeight: FontWeight.w700,
                height: 1.35,
              ),
            ),
          ),
        ],
      );
    }

    return Column(
      children: [
        _KeyValueList(
          rows: [
            _KV('Tipo de pago', _tipoPagoLabel(pedido.tipoPago), isStrong: true),
            if (readOnly)
              _KV('Estado pago', _estadoPagoLabel(pedido.estadoPago)),
          ],
        ),
        if (!readOnly) ...[
          const SizedBox(height: 10),
          EditRow(
            label: 'Estado pago',
            child: _EstadoPagoDropdown(
              value: estadoPagoEdit,
              onChanged: onEstadoPagoChanged,
            ),
          ),
        ],
        if (!readOnly && estadoPagoEdit == 'rechazado') ...[
          const SizedBox(height: 12),
          EditRow(
            label: 'Motivo rechazo',
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: Palette.fieldBg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Palette.ink.withValues(alpha: 0.06)),
              ),
              child: TextField(
                controller: motivoRechazoCtrl,
                minLines: 3,
                maxLines: 5,
                decoration: const InputDecoration(
                  hintText: 'Describe por qué se está rechazando el pago...',
                  border: InputBorder.none,
                  isDense: true,
                ),
                style: const TextStyle(
                  color: Palette.ink,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
        const SizedBox(height: 12),
        _ComprobanteWidget(
          comprobanteUrl: pedido.comprobanteUrl,
          comprobanteNombre: pedido.comprobanteNombre,
        ),
      ],
    );
  }
}

class _ComprobanteWidget extends StatelessWidget {
  const _ComprobanteWidget({
    required this.comprobanteUrl,
    required this.comprobanteNombre,
  });

  final String comprobanteUrl;
  final String comprobanteNombre;

  @override
  Widget build(BuildContext context) {
    if (comprobanteUrl.trim().isEmpty) {
      return const EmptyBox(text: 'No hay comprobante registrado.');
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (comprobanteNombre.trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              comprobanteNombre,
              style: const TextStyle(
                color: Palette.ink,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        GestureDetector(
          onTap: () {
            showDialog(
              context: context,
              barrierColor: Colors.black.withOpacity(0.9),
              builder: (_) => _ComprobanteZoomDialog(
                imageUrl: comprobanteUrl,
                title: comprobanteNombre,
              ),
            );
          },
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Palette.fieldBg,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Palette.ink.withValues(alpha: 0.06)),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: AspectRatio(
                aspectRatio: 1.15,
                child: Image.network(
                  comprobanteUrl,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) {
                    return const Center(
                      child: Text('No se pudo cargar el comprobante.'),
                    );
                  },
                  loadingBuilder: (context, child, progress) {
                    if (progress == null) return child;
                    return const Center(
                      child: CircularProgressIndicator(),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Toca la imagen para verla completa.',
          style: TextStyle(
            color: Palette.ink.withValues(alpha: 0.62),
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _ComprobanteZoomDialog extends StatelessWidget {
  const _ComprobanteZoomDialog({
    required this.imageUrl,
    required this.title,
  });

  final String imageUrl;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.all(12),
      backgroundColor: Colors.transparent,
      child: Stack(
        children: [
          Container(
            width: double.infinity,
            height: double.infinity,
            color: Colors.black.withOpacity(0.92),
            child: Column(
              children: [
                const SizedBox(height: 16),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          title.trim().isEmpty ? 'Comprobante' : title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: 17.5,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(
                          Icons.close_rounded,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: InteractiveViewer(
                    minScale: 0.8,
                    maxScale: 5,
                    panEnabled: true,
                    child: Center(
                      child: Image.network(
                        imageUrl,
                        fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) {
                          return const Text(
                            'No se pudo cargar la imagen.',
                            style: TextStyle(color: Colors.white),
                          );
                        },
                        loadingBuilder: (context, child, progress) {
                          if (progress == null) return child;
                          return const CircularProgressIndicator(
                            color: Colors.white,
                          );
                        },
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    'Usa dos dedos para hacer zoom y arrastra para mover la imagen.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white70,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _EstadoPagoDropdown extends StatelessWidget {
  const _EstadoPagoDropdown({
    required this.value,
    required this.onChanged,
  });

  final String value;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    const options = ['pendiente', 'rechazado', 'pagado'];
    final current = options.contains(value) ? value : 'pendiente';

    String labelFor(String e) {
      switch (e) {
        case 'pendiente':
          return 'Pendiente';
        case 'rechazado':
          return 'Rechazado';
        case 'pagado':
          return 'Pagado';
        default:
          return e;
      }
    }

    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: Palette.fieldBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Palette.ink.withValues(alpha: 0.06)),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: current,
          isExpanded: true,
          items: options
              .map(
                (e) => DropdownMenuItem<String>(
                  value: e,
                  child: Text(labelFor(e)),
                ),
              )
              .toList(),
          onChanged: onChanged == null
              ? null
              : (v) => onChanged!(v ?? 'pendiente'),
        ),
      ),
    );
  }
}

class _EstadoDropdown extends StatelessWidget {
  const _EstadoDropdown({required this.value, required this.onChanged});
  final String value;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    // "En camino" y "Entregado" los asigna el repartidor; solo se muestran
    // si el pedido ya está en ese estado, para no sobrescribirlo al guardar.
    final options = [
      kEstadoPendiente,
      kEstadoAceptado,
      if (value == kEstadoEnCamino || value == kEstadoEntregado) value,
      kEstadoCancelado,
    ];

    String labelFor(String e) {
      switch (e) {
        case kEstadoPendiente:
          return 'Pendiente';
        case kEstadoAceptado:
          return 'Aceptado';
        case kEstadoEnCamino:
          return 'En camino';
        case kEstadoEntregado:
          return 'Entregado';
        case kEstadoCancelado:
          return 'Cancelado';
        default:
          return e;
      }
    }

    final current = options.contains(value) ? value : options.first;

    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: Palette.fieldBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Palette.ink.withValues(alpha: 0.06)),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: current,
          isExpanded: true,
          items: options
              .map(
                (e) => DropdownMenuItem<String>(
                  value: e,
                  child: Text(labelFor(e)),
                ),
              )
              .toList(),
          onChanged: onChanged == null
              ? null
              : (v) => onChanged!(v ?? options.first),
        ),
      ),
    );
  }
}

class _FechaEnvioField extends StatelessWidget {
  const _FechaEnvioField({
    required this.value,
    required this.onTap,
    this.compact = false,
  });

  final DateTime? value;
  final VoidCallback? onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final field = Container(
      alignment: Alignment.centerLeft,
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: Palette.fieldBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Palette.ink.withValues(alpha: 0.06)),
      ),
      child: Text(
        value == null
            ? '—'
            : DateFormat('dd/MM/yyyy HH:mm', 'es_BO').format(value!),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: Palette.ink,
          fontWeight: FontWeight.w900,
        ),
      ),
    );

    final button = OutlinedButton.icon(
      onPressed: onTap,
      icon: const Icon(Icons.calendar_month_rounded),
      label: const Text('Editar'),
      style: OutlinedButton.styleFrom(
        minimumSize: Size(compact ? double.infinity : 0, 44),
      ),
    );

    if (compact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          field,
          const SizedBox(height: 10),
          button,
        ],
      );
    }

    return Row(
      children: [
        Expanded(child: field),
        const SizedBox(width: 10),
        button,
      ],
    );
  }
}

class _CostoEnvioField extends StatelessWidget {
  const _CostoEnvioField({required this.controller, required this.onChanged});
  final TextEditingController controller;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: Palette.fieldBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Palette.ink.withValues(alpha: 0.06)),
      ),
      child: Row(
        children: [
          Icon(
            Icons.local_shipping_rounded,
            size: 18,
            color: Palette.primary.withValues(alpha: 0.8),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: controller,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              onChanged: onChanged,
              decoration: const InputDecoration(
                border: InputBorder.none,
                isDense: true,
              ),
              style: const TextStyle(
                color: Palette.ink,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: Palette.button.withValues(alpha: 0.28),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: Palette.primary.withValues(alpha: 0.10),
              ),
            ),
            child: Text(
              'Bs',
              style: TextStyle(
                color: Palette.ink.withValues(alpha: 0.85),
                fontWeight: FontWeight.w900,
                fontSize: 14,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ItemTile extends StatelessWidget {
  const _ItemTile({required this.item});
  final PedidoItemData item;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final isMobile = c.maxWidth < 560;

        if (isMobile) {
          return Container(
            decoration: BoxDecoration(
              color: Palette.fieldBg,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Palette.ink.withValues(alpha: 0.06)),
            ),
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _Thumb(url: item.imageUrl, productId: item.productId),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.nombre,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Palette.ink,
                              fontWeight: FontWeight.w900,
                              fontSize: 14.9,
                              height: 1.2,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _Pill(text: 'Cant: ${item.cantidad}'),
                    _Pill(
                      text: 'Precio: ${_money(item.precio)}',
                      icon: Icons.price_check,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerRight,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: Palette.button.withValues(alpha: 0.28),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: Palette.primary.withValues(alpha: 0.10),
                      ),
                    ),
                    child: Text(
                      'Subtotal: ${_money(item.subtotal)}',
                      style: const TextStyle(
                        color: Palette.ink,
                        fontWeight: FontWeight.w900,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        }

        return Container(
          decoration: BoxDecoration(
            color: Palette.fieldBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Palette.ink.withValues(alpha: 0.06)),
          ),
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              _Thumb(url: item.imageUrl, productId: item.productId),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.nombre,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Palette.ink,
                        fontWeight: FontWeight.w900,
                        fontSize: 14.7,
                        height: 1.15,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        _Pill(text: 'Cant: ${item.cantidad}'),
                        _Pill(
                          text: 'Precio: ${_money(item.precio)}',
                          icon: Icons.price_check,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: Palette.button.withValues(alpha: 0.28),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: Palette.primary.withValues(alpha: 0.10),
                  ),
                ),
                child: Text(
                  _money(item.subtotal),
                  style: const TextStyle(
                    color: Palette.ink,
                    fontWeight: FontWeight.w900,
                    fontSize: 14,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Thumb extends StatefulWidget {
  const _Thumb({required this.url, required this.productId});
  final String url;
  final String productId;

  @override
  State<_Thumb> createState() => _ThumbState();
}

class _ThumbState extends State<_Thumb> {
  // Cache compartido: productId -> imagen actual del producto
  static final Map<String, Future<String>> _cache = {};

  // La URL guardada en el pedido puede quedar vieja si se cambió la imagen
  // del producto; en ese caso se usa la imagen actual de `productos`.
  bool _useFallback = false;

  @override
  void initState() {
    super.initState();
    _useFallback = widget.url.trim().isEmpty;
  }

  Future<String> _currentProductImage() {
    final id = widget.productId.trim();
    if (id.isEmpty) return Future.value('');
    return _cache.putIfAbsent(id, () async {
      try {
        final doc = await FirebaseFirestore.instance
            .collection('productos')
            .doc(id)
            .get();
        final data = doc.data() ?? {};
        return (data['imagenUrl'] ?? data['imageUrl'] ?? data['imagen'] ?? '')
            .toString()
            .trim();
      } catch (_) {
        _cache.remove(id);
        return '';
      }
    });
  }

  Widget _icon(IconData icon) =>
      Icon(icon, color: Palette.primary.withValues(alpha: 0.6));

  Widget _network(String url, {required VoidCallback? onError}) {
    return Image.network(
      url,
      fit: BoxFit.contain,
      errorBuilder: (_, __, ___) {
        if (onError != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) => onError());
        }
        return _icon(Icons.broken_image_rounded);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final Widget content;
    if (!_useFallback) {
      content = _network(
        widget.url.trim(),
        onError: () {
          if (mounted && !_useFallback) setState(() => _useFallback = true);
        },
      );
    } else {
      content = FutureBuilder<String>(
        future: _currentProductImage(),
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            );
          }
          final url = snap.data ?? '';
          if (url.isEmpty) return _icon(Icons.image_not_supported_rounded);
          return _network(url, onError: null);
        },
      );
    }

    return Container(
      width: 56,
      height: 56,
      decoration: BoxDecoration(
        color: Palette.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Palette.ink.withValues(alpha: 0.08)),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: content,
      ),
    );
  }
}

class _TotalesWidget extends StatelessWidget {
  const _TotalesWidget({
    required this.totalProductos,
    required this.costoEnvio,
    required this.totalFinal,
  });

  final double totalProductos;
  final double costoEnvio;
  final double totalFinal;

  @override
  Widget build(BuildContext context) {
    return _KeyValueList(
      rows: [
        _KV('Total productos', _money(totalProductos)),
        _KV('Costo envío', _money(costoEnvio)),
        _KV('Total final', _money(totalFinal), isStrong: true),
      ],
    );
  }
}

class _KeyValueList extends StatelessWidget {
  const _KeyValueList({required this.rows});
  final List<_KV> rows;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (int i = 0; i < rows.length; i++) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: Palette.fieldBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Palette.ink.withValues(alpha: 0.06)),
            ),
            child: Row(
              children: [
                Expanded(
                  flex: 4,
                  child: Text(
                    rows[i].k,
                    style: TextStyle(
                      color: Palette.ink.withValues(alpha: 0.62),
                      fontWeight: FontWeight.w900,
                      fontSize: 14,
                    ),
                  ),
                ),
                Expanded(
                  flex: 6,
                  child: Text(
                    rows[i].v,
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      color: Palette.ink,
                      fontWeight: rows[i].isStrong
                          ? FontWeight.w900
                          : FontWeight.w800,
                      fontSize: rows[i].isStrong ? 15 : 14,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (i != rows.length - 1) const SizedBox(height: 10),
        ],
      ],
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.text, this.icon});
  final String text;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Palette.white,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Palette.ink.withValues(alpha: 0.06)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: Palette.primary),
            const SizedBox(width: 6),
          ],
          Text(
            text,
            style: TextStyle(
              color: Palette.ink.withValues(alpha: 0.72),
              fontWeight: FontWeight.w800,
              fontSize: 13.5,
            ),
          ),
        ],
      ),
    );
  }
}

String _money(double v) {
  final f = NumberFormat('#,##0.00', 'es_BO');
  return '${f.format(v)} Bs';
}

String _moneyNoSuffix(double v) {
  final f = NumberFormat('#,##0.00', 'es_BO');
  return f.format(v);
}

double _parseMoney(String raw) {
  final s = raw.replaceAll('Bs', '').replaceAll(' ', '').trim();
  if (s.isEmpty) return 0;
  if (s.contains(',') && s.contains('.')) {
    final normalized = s.replaceAll('.', '').replaceAll(',', '.');
    return double.tryParse(normalized) ?? 0;
  }
  if (s.contains(',') && !s.contains('.')) {
    return double.tryParse(s.replaceAll(',', '.')) ?? 0;
  }
  return double.tryParse(s) ?? 0;
}

class _KV {
  final String k;
  final String v;
  final bool isStrong;
  const _KV(this.k, this.v, {this.isStrong = false});
}
