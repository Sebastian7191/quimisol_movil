
import 'package:flutter/material.dart';
import 'package:quimisol_movil/core/theme/palette.dart';

class Footer extends StatelessWidget {
  const Footer({
    super.key,
    required this.isSaving,
    required this.onClose,
    required this.onSave,
    this.readOnly = false,
    this.readOnlyText,
    this.faltaRepartidor = false,
    this.aviso,
    this.ayuda,
  });

  /// Texto en modo solo lectura (por defecto, el de pedido entregado).
  final String? readOnlyText;

  /// Motivo (en rojo) por el que no se puede guardar; tiene prioridad.
  final String? aviso;

  /// Texto de ayuda neutro cuando sí se puede guardar.
  final String? ayuda;

  final bool isSaving;
  final VoidCallback? onClose;
  final VoidCallback? onSave;
  final bool readOnly;
  final bool faltaRepartidor;

  @override
  Widget build(BuildContext context) {
    final bloqueado = aviso != null || faltaRepartidor;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
      decoration: BoxDecoration(
        color: Palette.fieldBg,
        border: Border(
          top: BorderSide(color: Palette.ink.withValues(alpha: 0.06)),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              readOnly
                  ? (readOnlyText ??
                        'Este pedido ya fue entregado y no puede modificarse.')
                  : aviso ??
                      (faltaRepartidor
                          ? 'Asigna un repartidor para poder guardar.'
                          : ayuda ??
                              'Asigna repartidor y fecha antes de guardar.'),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: readOnly
                    ? Palette.statsWarning
                    : bloqueado
                        ? Palette.statsDanger
                        : Palette.ink.withValues(alpha: 0.62),
                fontWeight: FontWeight.w700,
                fontSize: 14,
              ),
            ),
          ),
          const SizedBox(width: 10),
          OutlinedButton(onPressed: onClose, child: const Text('Cerrar')),
          if (!readOnly) ...[
            const SizedBox(width: 10),
            FilledButton.icon(
              onPressed: onSave,
              icon: isSaving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.save_rounded),
              label: Text(isSaving ? 'Guardando…' : 'Guardar'),
            ),
          ],
        ],
      ),
    );
  }
}
