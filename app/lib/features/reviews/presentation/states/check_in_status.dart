/// Estado do check-in por localização (Item H), sealed class - mesmo
/// padrão do resto do app. Controla o que o botão de avaliar em
/// `ReviewsListPage` mostra: ícone de avaliar direto, ícone de check-in,
/// ou um indicador de carregamento enquanto resolve.
sealed class CheckInStatus {
  const CheckInStatus();
}

/// Ainda resolvendo se o restaurante exige check-in e, se exigir, se o
/// usuário já fez.
final class CheckInLoading extends CheckInStatus {
  const CheckInLoading();
}

/// Restaurante sem `google_place_id` - nunca exigiu (nem exige) check-in,
/// mesmo comportamento de sempre.
final class CheckInNotNeeded extends CheckInStatus {
  const CheckInNotNeeded();
}

/// Restaurante exige check-in e o usuário ainda não fez.
final class CheckInNeeded extends CheckInStatus {
  const CheckInNeeded();
}

/// Pedindo a localização atual e chamando `create_check_in`.
final class CheckInSubmitting extends CheckInStatus {
  const CheckInSubmitting();
}

/// Check-in feito (agora ou antes) - libera avaliar.
final class CheckInGranted extends CheckInStatus {
  const CheckInGranted();
}

/// Falhou (permissão negada, longe demais, etc.) - equivalente a
/// [CheckInNeeded] para fins de UI (mesmo botão continua visível), só
/// carrega a mensagem a mostrar num SnackBar.
final class CheckInDenied extends CheckInStatus {
  const CheckInDenied(this.message);

  final String message;
}
