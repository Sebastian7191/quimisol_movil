import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:quimisol_movil/core/constants/pedido_estado.dart';
import 'package:quimisol_movil/core/theme/palette.dart';
import 'package:quimisol_movil/shared/widgets/admin_pagination_bar.dart';

import '../controllers/pedidos_controller.dart';
import 'detalle_pedido.dart';
import 'pedidos_entregados.dart';
import 'widgets/micro_widgets.dart';
import 'widgets/stagger_in.dart';

class PedidosPage extends StatefulWidget {
  const PedidosPage({
    super.key,
    this.initialPedidoId,
  });

  final String? initialPedidoId;

  @override
  State<PedidosPage> createState() => _PedidosPageState();
}

class _PedidosPageState extends State<PedidosPage> with TickerProviderStateMixin {
  final _searchCtrl = TextEditingController();
  String _q = '';
  String _estado = 'Todos';
  String _depto = 'Todos';
  // Departamentos presentes en los pedidos activos (se recalcula con el stream)
  final _deptos = ValueNotifier<List<String>>(const []);
  int _currentPage = 0;
  static const int _pageSize = 10;

  final controller = PedidosController();
  late final AnimationController _bgCtrl;

  // ✅ para abrir el pedido de la notificación solo una vez
  bool _openedInitialPedido = false;

  @override
  void initState() {
    super.initState();

    _bgCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2600),
    )..repeat(reverse: true);

    _searchCtrl.addListener(() {
      final v = _searchCtrl.text.trim();
      if (v == _q) return;
      setState(() { _q = v; _currentPage = 0; });
    });
  }

  @override
  void dispose() {
    _bgCtrl.dispose();
    _searchCtrl.dispose();
    _deptos.dispose();
    super.dispose();
  }

  Future<void> _openEstadoSheet() async {
    const items = <String>[
      'Todos',
      kEstadoPendiente,
      kEstadoAceptado,
      kEstadoEnCamino,
      kEstadoCancelado,
    ];

    final res = await _openOptionsSheet(
      title: 'Filtrar por estado',
      items: items,
      selected: _estado,
      labelFor: _estadoLabel,
    );

    if (res == null) return;
    setState(() { _estado = res; _currentPage = 0; });
  }

  Future<void> _openDeptoSheet() async {
    final res = await _openOptionsSheet(
      title: 'Filtrar por departamento',
      items: _deptoOptions(_deptos.value),
      selected: _depto,
      labelFor: (v) => v,
    );

    if (res == null) return;
    setState(() { _depto = res; _currentPage = 0; });
  }

  // 'Todos' + departamentos; conserva el seleccionado aunque ya no tenga pedidos
  List<String> _deptoOptions(List<String> deptos) => [
        'Todos',
        ...deptos,
        if (_depto != 'Todos' && !deptos.contains(_depto)) _depto,
      ];

  Future<String?> _openOptionsSheet({
    required String title,
    required List<String> items,
    required String selected,
    required String Function(String) labelFor,
  }) {
    final ink = Palette.ink;

    return showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) {
        return SafeArea(
          child: Container(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.7,
            ),
            margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
            decoration: BoxDecoration(
              color: Palette.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: Palette.button.withValues(alpha: 0.35)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.14),
                  blurRadius: 24,
                  offset: const Offset(0, 14),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: Palette.button.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Palette.button.withValues(alpha: 0.28)),
                      ),
                      child: Icon(Icons.filter_list_rounded, color: ink),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        title,
                        style: TextStyle(
                          color: ink,
                          fontWeight: FontWeight.w900,
                          fontSize: 16.5,
                        ),
                      ),
                    ),
                    InkWell(
                      onTap: () => Navigator.pop(context),
                      borderRadius: BorderRadius.circular(12),
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Icon(Icons.close_rounded, color: ink.withValues(alpha: 0.7)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: items.map((e) {
                  final isSelected = e == selected;
                  return InkWell(
                    onTap: () => Navigator.pop(context, e),
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                      margin: const EdgeInsets.only(bottom: 8),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? Palette.button.withValues(alpha: 0.14)
                            : Palette.fieldBg,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: isSelected
                              ? Palette.button.withValues(alpha: 0.45)
                              : Palette.ink.withValues(alpha: 0.06),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            isSelected ? Icons.check_circle_rounded : Icons.circle_outlined,
                            color: isSelected
                                ? Palette.primary
                                : ink.withValues(alpha: 0.35),
                            size: 20,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              labelFor(e),
                              style: TextStyle(
                                color: ink,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                      }).toList(),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  String _estadoLabel(String v) {
    switch (v) {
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
        return 'Todos';
    }
  }

  @override
  Widget build(BuildContext context) {
    final ink = Palette.ink;
    final w = MediaQuery.sizeOf(context).width;
    final compact = w < 520; // móvil real

    return Scaffold(
      backgroundColor: Palette.card,
      floatingActionButton: compact
          ? _FilterPillFab(
              label: _estadoLabel(_estado),
              onTap: _openEstadoSheet,
            )
          : null,
      floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
      body: SafeArea(
        child: Column(
          children: [
            _PedidosHeader(
              compact: compact,
              bgCtrl: _bgCtrl,
              searchCtrl: _searchCtrl,
              estado: _estado,
              onEstado: (v) => setState(() { _estado = v; _currentPage = 0; }),
              onOpenEstadoSheet: _openEstadoSheet,
              depto: _depto,
              deptoOptions: _deptos,
              deptoOptionsOf: _deptoOptions,
              onDepto: (v) => setState(() { _depto = v; _currentPage = 0; }),
              onOpenDeptoSheet: _openDeptoSheet,
              onEntregados:() => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const PedidosEntregadosPage(),
                ),
              ),
            ),
            Expanded(
              child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                stream: controller.pedidosStream(),
                builder: (context, snap) {
                  if (snap.hasError) {
                    return Center(
                      child: Text(
                        'Error: ${snap.error}',
                        style: TextStyle(color: ink),
                      ),
                    );
                  }
                  if (snap.connectionState == ConnectionState.waiting) {
                    return const LoadingFancy(text: 'Cargando pedidos…');
                  }

                  final docs = snap.data?.docs ?? [];
                  final idToDoc = {for (final d in docs) d.id: d};

                  // ✅ si entró desde la push, abrir ese pedido una sola vez
                  if (!_openedInitialPedido &&
                      widget.initialPedidoId != null &&
                      widget.initialPedidoId!.trim().isNotEmpty &&
                      idToDoc.containsKey(widget.initialPedidoId)) {
                    _openedInitialPedido = true;

                    WidgetsBinding.instance.addPostFrameCallback((_) async {
                      if (!mounted) return;
                      await showPedidoDetalleDialog(
                        context,
                        widget.initialPedidoId!,
                      );
                      if (mounted) setState(() {});
                    });
                  }

                  final pedidos = docs
                      .map((d) => controller.parsePedidoRow(d))
                      .where((p) => p.estado.toLowerCase() != 'entregado')
                      .toList();

                  final deptos = controller.departamentosDe(pedidos);
                  if (!listEquals(deptos, _deptos.value)) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) _deptos.value = deptos;
                    });
                  }

                  final filtered = controller.filterPedidos(
                    pedidos: pedidos,
                    query: _q,
                    estado: _estado,
                    departamento: _depto,
                  );

                  if (filtered.isEmpty) {
                    return EmptyState(query: _q, estado: _estado);
                  }

                  final totalPages = (filtered.length / _pageSize).ceil().clamp(1, 99999);
                  final page = _currentPage.clamp(0, totalPages - 1);
                  final pageFiltered = filtered.skip(page * _pageSize).take(_pageSize).toList();
                  final sections = controller.groupByDepartamento(pageFiltered);

                  return Column(
                    children: [
                      Expanded(
                        child: ListView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                          itemCount: sections.length + 1,
                          itemBuilder: (_, i) {
                            if (i == 0) {
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: Row(
                                  children: [
                                    Text(
                                      'Resultados',
                                      style: TextStyle(
                                        color: ink.withValues(alpha: 0.55),
                                        fontWeight: FontWeight.w800,
                                        fontSize: 14.5,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    CountPill(count: filtered.length),
                                    const Spacer(),
                                    if (!compact)
                                      const HintPill(text: 'Toca un pedido para ver detalle'),
                                  ],
                                ),
                              );
                            }

                            final s = sections[i - 1];
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 14),
                              child: _DeptoBlock(
                                title: s.departamento,
                                count: s.pedidos.length,
                                children: List.generate(s.pedidos.length, (idx) {
                                  final p = s.pedidos[idx];
                                  final delay = math.min(420, (idx + i) * 18);

                                  return StaggerIn(
                                    delayMs: delay,
                                    child: Padding(
                                      padding: EdgeInsets.only(
                                        bottom: idx == s.pedidos.length - 1 ? 0 : 10,
                                      ),
                                      child: PedidoCard(
                                        pedido: p,
                                        onTap: () async {
                                          final doc = idToDoc[p.id];
                                          if (doc == null) return;
                                          await showPedidoDetalleDialog(context, doc.id);
                                          if (mounted) setState(() {});
                                        },
                                      ),
                                    ),
                                  );
                                }),
                              ),
                            );
                          },
                        ),
                      ),
                      AdminPaginationBar(
                        currentPage: page,
                        totalItems: filtered.length,
                        pageSize: _pageSize,
                        onPrev: page > 0 ? () => setState(() => _currentPage = page - 1) : null,
                        onNext: (page + 1) * _pageSize < filtered.length ? () => setState(() => _currentPage = page + 1) : null,
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/* ================= FAB FILTRO (UN SOLO FONDO + BORDE) ================= */

class _FilterPillFab extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const _FilterPillFab({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final ink = Palette.ink;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: Palette.white.withValues(alpha: 0.95),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: Palette.button.withValues(alpha: 0.95), width: 2),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.10),
                blurRadius: 18,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.filter_list_rounded, color: Palette.primary, size: 20),
              const SizedBox(width: 10),
              Text(
                label,
                style: TextStyle(
                  color: ink,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.keyboard_arrow_up_rounded, color: ink.withValues(alpha: 0.65)),
            ],
          ),
        ),
      ),
    );
  }
}

/* ================= HEADER ================= */

class _PedidosHeader extends StatelessWidget {
  const _PedidosHeader({
    required this.compact,
    required this.bgCtrl,
    required this.searchCtrl,
    required this.estado,
    required this.onEstado,
    required this.onOpenEstadoSheet,
    required this.depto,
    required this.deptoOptions,
    required this.deptoOptionsOf,
    required this.onDepto,
    required this.onOpenDeptoSheet,
    required this.onEntregados,
  });

  final bool compact;
  final AnimationController bgCtrl;
  final TextEditingController searchCtrl;
  final String estado;
  final ValueChanged<String> onEstado;
  final VoidCallback onOpenEstadoSheet;
  final String depto;
  final ValueListenable<List<String>> deptoOptions;
  final List<String> Function(List<String>) deptoOptionsOf;
  final ValueChanged<String> onDepto;
  final VoidCallback onOpenDeptoSheet;
  final VoidCallback onEntregados;

  @override
  Widget build(BuildContext context) {
    final ink = Palette.ink;

    return AnimatedBuilder(
      animation: bgCtrl,
      builder: (_, __) {
        final t = bgCtrl.value;

        final left = Color.lerp(
          Palette.primary.withValues(alpha: 0.95),
          Palette.secondary.withValues(alpha: 0.90),
          0.10 + 0.25 * t,
        )!;
        final mid = Color.lerp(
          Palette.primary.withValues(alpha: 0.95),
          Palette.secondary.withValues(alpha: 0.90),
          0.45 + 0.20 * t,
        )!;
        final right = Color.lerp(
          Palette.primary.withValues(alpha: 0.95),
          Palette.secondary.withValues(alpha: 0.90),
          0.80 - 0.20 * t,
        )!;

        return Container(
          width: double.infinity,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              colors: [left, mid, right],
            ),
            borderRadius: const BorderRadius.only(
              bottomLeft: Radius.circular(26),
              bottomRight: Radius.circular(26),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.08),
                blurRadius: 18,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
            child: Column(
              children: [
                Row(
                  children: [
                    Container(
                      height: 42,
                      width: 42,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.18),
                        ),
                      ),
                      child: const Icon(
                        Icons.receipt_long_rounded,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Pedidos',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                              letterSpacing: -0.2,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'Gestiona pedidos por departamento',
                            style: TextStyle(
                              color: Colors.white70,
                              fontWeight: FontWeight.w700,
                              fontSize: 16,
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Botón Entregados
                    InkWell(
                      onTap: onEntregados,
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        height: 42,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: Colors.white, width: 2),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.done_all_rounded, color: Colors.white, size: 18),
                            SizedBox(width: 6),
                            Text(
                              'Entregados',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w900,
                                fontSize: 14,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),

                    // ✅ En móvil: mejor botón (abre bottom sheet)
                    if (compact) ...[
                      InkWell(
                        onTap: onOpenDeptoSheet,
                        borderRadius: BorderRadius.circular(14),
                        child: Container(
                          height: 42,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          decoration: BoxDecoration(
                            color: depto == 'Todos'
                                ? Colors.white.withValues(alpha: 0.18)
                                : Colors.white.withValues(alpha: 0.34),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: Colors.white, width: 2),
                          ),
                          child: const Icon(Icons.map_rounded, color: Colors.white, size: 18),
                        ),
                      ),
                      const SizedBox(width: 8),
                      InkWell(
                        onTap: onOpenEstadoSheet,
                        borderRadius: BorderRadius.circular(14),
                        child: Container(
                          height: 42,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: Colors.white, width: 2),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.filter_list_rounded, color: Colors.white, size: 18),
                              SizedBox(width: 6),
                              Icon(Icons.keyboard_arrow_down_rounded, color: Colors.white),
                            ],
                          ),
                        ),
                      ),
                    ] else ...[
                      ValueListenableBuilder<List<String>>(
                        valueListenable: deptoOptions,
                        builder: (_, deptos, __) => _FilterMini(
                          value: depto,
                          items: deptoOptionsOf(deptos),
                          labelFor: (v) => v == 'Todos' ? 'Todos los deptos' : v,
                          onChanged: onDepto,
                        ),
                      ),
                      const SizedBox(width: 8),
                      _EstadoFilterMini(value: estado, onChanged: onEstado),
                    ],
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  height: 50,
                  decoration: BoxDecoration(
                    color: Palette.white,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: ink.withValues(alpha: 0.06)),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.08),
                        blurRadius: 20,
                        offset: const Offset(0, 12),
                      ),
                    ],
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: [
                      Icon(Icons.search_rounded, color: ink.withValues(alpha: 0.45)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: searchCtrl,
                          decoration: InputDecoration(
                            hintText: compact
                                ? 'Buscar por código, dirección…'
                                : 'Buscar por código, dirección o depto…',
                            border: InputBorder.none,
                            hintStyle: TextStyle(
                              color: ink.withValues(alpha: 0.35),
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          style: TextStyle(
                            color: ink,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      ValueListenableBuilder<TextEditingValue>(
                        valueListenable: searchCtrl,
                        builder: (_, v, __) {
                          final has = v.text.trim().isNotEmpty;
                          return AnimatedSwitcher(
                            duration: const Duration(milliseconds: 160),
                            transitionBuilder: (c, a) => FadeTransition(opacity: a, child: c),
                            child: !has
                                ? const SizedBox(width: 10, key: ValueKey('empty'))
                                : InkWell(
                                    key: const ValueKey('clear'),
                                    onTap: () => searchCtrl.clear(),
                                    borderRadius: BorderRadius.circular(12),
                                    child: Padding(
                                      padding: const EdgeInsets.all(6),
                                      child: Icon(
                                        Icons.close_rounded,
                                        color: ink.withValues(alpha: 0.55),
                                      ),
                                    ),
                                  ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _EstadoFilterMini extends StatelessWidget {
  const _EstadoFilterMini({required this.value, required this.onChanged});
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    const items = <String>[
      'Todos',
      kEstadoPendiente,
      kEstadoAceptado,
      kEstadoEnCamino,
      kEstadoCancelado,
    ];

    String labelFor(String v) {
      switch (v) {
        case kEstadoPendiente:
          return 'Pendiente';
        case kEstadoAceptado:
          return 'Aceptado';
        case kEstadoEnCamino:
          return 'En camino';
        case kEstadoCancelado:
          return 'Cancelado';
        default:
          return 'Todos';
      }
    }

    return _FilterMini(
      value: value,
      items: items,
      labelFor: labelFor,
      onChanged: onChanged,
    );
  }
}

class _FilterMini extends StatelessWidget {
  const _FilterMini({
    required this.value,
    required this.items,
    required this.labelFor,
    required this.onChanged,
  });
  final String value;
  final List<String> items;
  final String Function(String) labelFor;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final ink = Palette.ink;

    return Container(
      height: 42,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white, width: 2),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: value,
          dropdownColor: Palette.white,
          borderRadius: BorderRadius.circular(14),
          icon: const Icon(Icons.keyboard_arrow_down_rounded, color: Colors.white),
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w900,
            fontSize: 14,
          ),
          onChanged: (v) => onChanged(v ?? 'Todos'),
          selectedItemBuilder: (_) => items.map((e) => Center(child: Text(labelFor(e)))).toList(),
          items: items
              .map(
                (e) => DropdownMenuItem(
                  value: e,
                  child: Text(
                    labelFor(e),
                    style: TextStyle(color: ink, fontWeight: FontWeight.w900),
                  ),
                ),
              )
              .toList(growable: false),
        ),
      ),
    );
  }
}

/* ================= SECCIONES POR DEPTO ================= */

class _DeptoBlock extends StatelessWidget {
  const _DeptoBlock({
    required this.title,
    required this.count,
    required this.children,
  });

  final String title;
  final int count;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final ink = Palette.ink;

    return Container(
      decoration: BoxDecoration(
        color: Palette.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: ink.withValues(alpha: 0.06)),
      ),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                height: 34,
                width: 34,
                decoration: BoxDecoration(
                  color: Palette.button.withValues(alpha: 0.26),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Palette.primary.withValues(alpha: 0.10)),
                ),
                child: const Icon(Icons.map_rounded, color: Palette.primary, size: 18),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: ink,
                    fontWeight: FontWeight.w900,
                    fontSize: 14.5,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: Palette.fieldBg,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: ink.withValues(alpha: 0.06)),
                ),
                child: Text(
                  '$count',
                  style: TextStyle(
                    color: ink.withValues(alpha: 0.8),
                    fontWeight: FontWeight.w900,
                    fontSize: 14,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    );
  }
}