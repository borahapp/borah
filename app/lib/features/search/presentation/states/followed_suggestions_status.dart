import '../../../restaurants/domain/restaurant.dart';

/// Estado de "Sugestões da galera" (Item I - restaurantes favoritados/
/// avaliados por quem o usuário segue, em Explorar), sealed class - mesmo
/// padrão do resto do app.
sealed class FollowedSuggestionsStatus {
  const FollowedSuggestionsStatus();
}

final class FollowedSuggestionsInitial extends FollowedSuggestionsStatus {
  const FollowedSuggestionsInitial();
}

final class FollowedSuggestionsLoading extends FollowedSuggestionsStatus {
  const FollowedSuggestionsLoading();
}

final class FollowedSuggestionsLoaded extends FollowedSuggestionsStatus {
  const FollowedSuggestionsLoaded(this.restaurants);

  final List<Restaurant> restaurants;
}

/// Cobre tanto "não segue ninguém" quanto "segue, mas ninguém avaliou/
/// favoritou nada ainda" - uma mensagem só, que faz sentido nos dois
/// casos (ver decisão registrada na implementação).
final class FollowedSuggestionsEmpty extends FollowedSuggestionsStatus {
  const FollowedSuggestionsEmpty();
}

final class FollowedSuggestionsError extends FollowedSuggestionsStatus {
  const FollowedSuggestionsError(this.message);

  final String message;
}
