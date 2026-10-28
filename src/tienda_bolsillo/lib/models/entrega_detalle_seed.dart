class EntregaDetalleSeed {
  final int transaccionId;
  final String titulo;
  // algunas notificaciones traen título pero no el nombre de la contraparte.
  final String? counterpartName;

  const EntregaDetalleSeed({
    required this.transaccionId,
    required this.titulo,
    this.counterpartName,
  });
}
