import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../restaurants/data/restaurant_repository_impl.dart';
import '../../restaurants/domain/restaurant_repository.dart';
import '../presentation/states/followed_suggestions_status.dart';

/// "Sugestões da galera" (Item I - Explorar): restaurantes favoritados ou
/// avaliados por quem o usuário segue. Toda a resolução do grafo social
/// acontece no banco (`suggest_followed_restaurants`) - este controller só
/// orquestra loading/erro, mesmo formato de `NearbyRestaurantsController`.
class FollowedSuggestionsController
    extends Notifier<FollowedSuggestionsStatus> {
  @override
  FollowedSuggestionsStatus build() => const FollowedSuggestionsInitial();

  static const _limit = 10;
  int _requestId = 0;

  Future<void> load() async {
    final requestId = ++_requestId;
    state = const FollowedSuggestionsLoading();
    try {
      final restaurants = await ref
          .read(restaurantRepositoryProvider)
          .suggestFollowed(limit: _limit);
      if (requestId != _requestId) return;
      state = restaurants.isEmpty
          ? const FollowedSuggestionsEmpty()
          : FollowedSuggestionsLoaded(restaurants);
    } on RestaurantRepositoryException catch (e) {
      if (requestId != _requestId) return;
      state = FollowedSuggestionsError(e.message);
    } catch (_) {
      if (requestId != _requestId) return;
      state = const FollowedSuggestionsError(
        'Não foi possível carregar sugestões.',
      );
    }
  }
}

final followedSuggestionsControllerProvider =
    NotifierProvider<FollowedSuggestionsController, FollowedSuggestionsStatus>(
      FollowedSuggestionsController.new,
    );
