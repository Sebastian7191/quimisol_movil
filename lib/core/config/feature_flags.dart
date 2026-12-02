// lib/core/config/feature_flags.dart
//
// Interruptores para ocultar funciones sin eliminar su código.
// Cambia a `true` para volver a mostrarlas.

class FeatureFlags {
  FeatureFlags._();

  /// Módulo de Laboratorios (sidebar admin + accesos en perfil del cliente).
  static const bool laboratorios = false;

  /// Soplado de botellas: si la categoría contiene "botella", el campo
  /// Contenido pasa a llamarse/guardarse como Gramaje.
  static const bool sopladoBotellas = false;
}
