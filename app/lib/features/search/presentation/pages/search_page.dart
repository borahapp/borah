import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../design_system/components/buttons/app_outlined_button.dart';
import '../../../../design_system/components/buttons/app_text_button.dart';
import '../../../../design_system/components/cards/restaurant_card.dart';
import '../../../../design_system/components/feedback/app_animated_switcher.dart';
import '../../../../design_system/components/feedback/error_state.dart';
import '../../../../design_system/components/feedback/loading_indicator.dart';
import '../../../../design_system/components/feedback/score_bubble.dart';
import '../../../../design_system/components/inputs/app_search_field.dart';
import '../../../../design_system/components/navigation/app_top_bar.dart';
import '../../../../design_system/components/navigation/section_header.dart';
import '../../../../design_system/tokens/app_spacing.dart';
import '../../../authentication/application/auth_controller.dart';
import '../../../groups/data/group_repository_impl.dart';
import '../../../groups/domain/group.dart';
import '../../../groups/presentation/widgets/group_result_tile.dart';
import '../../../restaurants/domain/restaurant.dart';
import '../../../social/data/follower_repository_impl.dart';
import '../../../social/presentation/widgets/person_list_tile.dart';
import '../../../users/domain/user_profile.dart';
import '../../application/discovery_controller.dart';
import '../../application/featured_groups_controller.dart';
import '../../application/followed_suggestions_controller.dart';
import '../../application/nearby_restaurants_controller.dart';
import '../../application/search_controller.dart';
import '../states/discovery_status.dart';
import '../states/featured_groups_status.dart';
import '../states/followed_suggestions_status.dart';
import '../states/nearby_restaurants_status.dart';
import '../states/search_status.dart';

/// Tela de Pesquisa/Explorar social (FASE SOCIAL 1-3) - Pessoas, Grupos
/// e Restaurantes numa única tela com seções, mesmo padrão de
/// busca-no-submit já usado em `restaurants_search_page.dart`. Antes de
/// qualquer busca, mostra "Você pode conhecer" + "Grupos em destaque"
/// (FASE SOCIAL 2/3) em vez de uma tela vazia - a decisão de UX
/// aprovada foi manter Explorar como o estado inicial desta tela, não
/// como abas novas.
class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key});

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  final _queryController = TextEditingController();

  // FASE SOCIAL 2 - status de Seguir/Seguindo por pessoa, buscado em
  // lote (`listFollowingAmong`) conforme novos ids aparecem em qualquer
  // uma das 2 fontes desta tela (busca de pessoas, Você pode conhecer) -
  // nunca 1 consulta por linha.
  Set<String> _followingIds = {};
  final Set<String> _followingStatusKnownIds = {};

  // FASE SOCIAL 3 - grupos dos quais o usuário já é membro, para marcar
  // "Você participa" em vez de "Entrar" (decisão de produto: nunca
  // esconder um grupo relevante da busca/destaque só porque o usuário
  // já participa dele). Buscado 1 vez - diferente de seguidores, a
  // lista de grupos de uma pessoa é naturalmente pequena, sem motivo
  // para o mesmo mecanismo incremental de `_followingIds`.
  Set<String> _myGroupIds = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final userId = ref.read(currentUserIdProvider);
      if (userId != null) {
        ref.read(discoveryControllerProvider.notifier).load(userId);
        _loadMyGroupIds(userId);
      }
      ref.read(featuredGroupsControllerProvider.notifier).load();
      ref.read(nearbyRestaurantsControllerProvider.notifier).load();
      ref.read(followedSuggestionsControllerProvider.notifier).load();
    });
  }

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  void _search(String? value) {
    ref.read(searchControllerProvider.notifier).search(value ?? '');
  }

  Future<void> _loadMyGroupIds(String userId) async {
    try {
      final ids = await ref
          .read(groupRepositoryProvider)
          .listMyGroupIds(userId);
      if (!mounted) return;
      setState(() => _myGroupIds = ids);
    } catch (_) {
      // Falha silenciosa: sem essa marcação, um grupo do qual o usuário
      // já participa só mostraria "Entrar" em vez de "Você participa" -
      // degradação aceitável, não impede o uso da busca.
    }
  }

  void _openGroup(Group group) {
    final destination = _myGroupIds.contains(group.id)
        ? '/groups/${group.id}'
        : '/groups/${group.id}/preview';
    context.push(destination);
  }

  Future<void> _syncFollowingStatus(List<UserProfile> people) async {
    final currentUserId = ref.read(currentUserIdProvider);
    if (currentUserId == null || people.isEmpty) return;

    final newIds = people
        .map((p) => p.id)
        .where((id) => !_followingStatusKnownIds.contains(id))
        .toList();
    if (newIds.isEmpty) return;

    try {
      final result = await ref
          .read(followerRepositoryProvider)
          .listFollowingAmong(currentUserId, newIds);
      if (!mounted) return;
      setState(() {
        _followingIds = {..._followingIds, ...result};
        _followingStatusKnownIds.addAll(newIds);
      });
    } catch (_) {
      // Falha silenciosa: os botões ficam como "Seguir" até a próxima
      // tentativa - não é grave o suficiente para bloquear a tela.
    }
  }

  Future<void> _loadMoreSuggestions() async {
    final userId = ref.read(currentUserIdProvider);
    if (userId == null) return;
    final success = await ref
        .read(discoveryControllerProvider.notifier)
        .loadMore(userId);
    if (!success && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Não foi possível carregar mais sugestões.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = ref.watch(searchControllerProvider);
    final discoveryStatus = ref.watch(discoveryControllerProvider);
    final featuredGroupsStatus = ref.watch(featuredGroupsControllerProvider);
    final nearbyStatus = ref.watch(nearbyRestaurantsControllerProvider);
    final followedSuggestionsStatus = ref.watch(
      followedSuggestionsControllerProvider,
    );
    final currentUserId = ref.watch(currentUserIdProvider);

    ref.listen<SearchStatus>(searchControllerProvider, (previous, next) {
      if (next is SearchLoaded) _syncFollowingStatus(next.people.items);
    });
    ref.listen<DiscoveryStatus>(discoveryControllerProvider, (previous, next) {
      if (next is DiscoveryLoaded) _syncFollowingStatus(next.people);
    });

    return Scaffold(
      appBar: const AppTopBar(title: 'Pesquisar'),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: AppSearchField(
              controller: _queryController,
              label: 'Pesquisar no BORAH',
              onSubmit: _search,
            ),
          ),
          Expanded(
            child: AppAnimatedSwitcher(
              child: switch (status) {
                SearchInitial() => _ExploreView(
                  key: const ValueKey('explore'),
                  discoveryStatus: discoveryStatus,
                  featuredGroupsStatus: featuredGroupsStatus,
                  nearbyStatus: nearbyStatus,
                  followedSuggestionsStatus: followedSuggestionsStatus,
                  currentUserId: currentUserId,
                  followingIds: _followingIds,
                  myGroupIds: _myGroupIds,
                  onLoadMoreSuggestions: _loadMoreSuggestions,
                  onLoadMoreGroups: () => ref
                      .read(featuredGroupsControllerProvider.notifier)
                      .loadMore(),
                  onRetryNearby: () => ref
                      .read(nearbyRestaurantsControllerProvider.notifier)
                      .load(),
                  onOpenGroup: _openGroup,
                ),
                SearchLoading() => const LoadingScreen(
                  key: ValueKey('loading'),
                ),
                SearchError(:final message) => ErrorState(
                  key: const ValueKey('error'),
                  message: message,
                  onRetry: () => _search(_queryController.text),
                ),
                SearchLoaded(
                  :final people,
                  :final groups,
                  :final restaurants,
                ) =>
                  _SearchResults(
                    key: const ValueKey('loaded'),
                    people: people.items,
                    groups: groups.items,
                    restaurants: restaurants.items,
                    currentUserId: currentUserId,
                    followingIds: _followingIds,
                    myGroupIds: _myGroupIds,
                    onOpenGroup: _openGroup,
                  ),
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Estado inicial da tela (antes de qualquer busca) - "Você pode
/// conhecer" (FASE SOCIAL 2) + "Grupos em destaque" (FASE SOCIAL 3).
class _ExploreView extends StatelessWidget {
  const _ExploreView({
    super.key,
    required this.discoveryStatus,
    required this.featuredGroupsStatus,
    required this.nearbyStatus,
    required this.followedSuggestionsStatus,
    required this.currentUserId,
    required this.followingIds,
    required this.myGroupIds,
    required this.onLoadMoreSuggestions,
    required this.onLoadMoreGroups,
    required this.onRetryNearby,
    required this.onOpenGroup,
  });

  final DiscoveryStatus discoveryStatus;
  final FeaturedGroupsStatus featuredGroupsStatus;
  final NearbyRestaurantsStatus nearbyStatus;
  final FollowedSuggestionsStatus followedSuggestionsStatus;
  final String? currentUserId;
  final Set<String> followingIds;
  final Set<String> myGroupIds;
  final Future<void> Function() onLoadMoreSuggestions;
  final Future<void> Function() onLoadMoreGroups;
  final VoidCallback onRetryNearby;
  final void Function(Group) onOpenGroup;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      children: [
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          child: Text('Busque por pessoas, grupos ou restaurantes.'),
        ),
        const SizedBox(height: AppSpacing.lg),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          child: SectionHeader(title: 'Perto de você'),
        ),
        _NearbyRestaurantsSection(status: nearbyStatus, onRetry: onRetryNearby),
        const SizedBox(height: AppSpacing.lg),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          child: SectionHeader(title: 'Sugestões da galera'),
        ),
        _FollowedSuggestionsSection(status: followedSuggestionsStatus),
        const SizedBox(height: AppSpacing.lg),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          child: SectionHeader(title: 'Você pode conhecer'),
        ),
        switch (discoveryStatus) {
          DiscoveryInitial() || DiscoveryLoading() => const Padding(
            padding: EdgeInsets.symmetric(vertical: AppSpacing.lg),
            child: Center(
              key: ValueKey('discovery-loading'),
              child: LoadingIndicator(size: 28),
            ),
          ),
          DiscoveryError(:final message) => Padding(
            key: const ValueKey('discovery-error'),
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.lg,
              vertical: AppSpacing.sm,
            ),
            child: Text(message),
          ),
          DiscoveryEmpty() => const Padding(
            key: ValueKey('discovery-empty'),
            padding: EdgeInsets.symmetric(
              horizontal: AppSpacing.lg,
              vertical: AppSpacing.sm,
            ),
            child: Text('Nenhuma sugestão disponível no momento.'),
          ),
          DiscoveryLoaded(:final people, :final hasMore) => Column(
            key: const ValueKey('discovery-loaded'),
            children: [
              for (final person in people)
                PersonListTile(
                  person: person,
                  currentUserId: currentUserId,
                  initialIsFollowing: followingIds.contains(person.id),
                  onTap: () => context.push('/users/${person.id}'),
                ),
              if (hasMore)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.lg,
                    vertical: AppSpacing.sm,
                  ),
                  child: AppTextButton(
                    label: 'Ver mais',
                    onPressed: onLoadMoreSuggestions,
                  ),
                ),
            ],
          ),
        },
        const SizedBox(height: AppSpacing.lg),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          child: SectionHeader(title: 'Grupos em destaque'),
        ),
        switch (featuredGroupsStatus) {
          FeaturedGroupsInitial() || FeaturedGroupsLoading() => const Padding(
            padding: EdgeInsets.symmetric(vertical: AppSpacing.lg),
            child: Center(
              key: ValueKey('featured-groups-loading'),
              child: LoadingIndicator(size: 28),
            ),
          ),
          FeaturedGroupsError(:final message) => Padding(
            key: const ValueKey('featured-groups-error'),
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.lg,
              vertical: AppSpacing.sm,
            ),
            child: Text(message),
          ),
          FeaturedGroupsEmpty() => const Padding(
            key: ValueKey('featured-groups-empty'),
            padding: EdgeInsets.symmetric(
              horizontal: AppSpacing.lg,
              vertical: AppSpacing.sm,
            ),
            child: Text('Nenhum grupo público em destaque no momento.'),
          ),
          FeaturedGroupsLoaded(:final groups, :final hasMore) => Column(
            key: const ValueKey('featured-groups-loaded'),
            children: [
              for (final group in groups)
                GroupResultTile(
                  group: group,
                  isMember: myGroupIds.contains(group.id),
                  onTap: () => onOpenGroup(group),
                ),
              if (hasMore)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.lg,
                    vertical: AppSpacing.sm,
                  ),
                  child: AppTextButton(
                    label: 'Ver mais',
                    onPressed: onLoadMoreGroups,
                  ),
                ),
            ],
          ),
        },
      ],
    );
  }
}

/// "Perto de você" (Item G - sugestão por localização). Diferente das
/// outras 2 seções desta tela (que degradam silenciosamente em falha),
/// localização negada/desligada é uma situação acionável pelo usuário -
/// mostra uma mensagem explicando o porquê e um botão para tentar de
/// novo (ex.: depois de ativar o GPS/permitir no navegador).
class _NearbyRestaurantsSection extends StatelessWidget {
  const _NearbyRestaurantsSection({
    required this.status,
    required this.onRetry,
  });

  final NearbyRestaurantsStatus status;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return switch (status) {
      NearbyRestaurantsInitial() || NearbyRestaurantsLoading() => const Padding(
        padding: EdgeInsets.symmetric(vertical: AppSpacing.lg),
        child: Center(
          key: ValueKey('nearby-loading'),
          child: LoadingIndicator(size: 28),
        ),
      ),
      NearbyRestaurantsEmpty() => const Padding(
        key: ValueKey('nearby-empty'),
        padding: EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.sm,
        ),
        child: Text('Nenhum restaurante cadastrado perto de você ainda.'),
      ),
      NearbyRestaurantsServiceDisabled() => _NearbyRetry(
        key: const ValueKey('nearby-service-disabled'),
        message:
            'Ative a localização do seu dispositivo para ver '
            'restaurantes perto de você.',
        onRetry: onRetry,
      ),
      NearbyRestaurantsPermissionDenied() => _NearbyRetry(
        key: const ValueKey('nearby-permission-denied'),
        message:
            'Permita o acesso à localização para ver restaurantes '
            'perto de você.',
        onRetry: onRetry,
      ),
      NearbyRestaurantsError() => _NearbyRetry(
        key: const ValueKey('nearby-error'),
        message: 'Não foi possível buscar restaurantes perto de você.',
        onRetry: onRetry,
      ),
      NearbyRestaurantsLoaded(:final restaurants) => Column(
        key: const ValueKey('nearby-loaded'),
        children: [
          for (final restaurant in restaurants)
            RestaurantCard(
              name: restaurant.name,
              category: restaurant.category,
              city: restaurant.city,
              rating: restaurant.averageRating,
              reviewCount: restaurant.totalReviews,
              trailing: Text('${restaurant.distanceKm.toStringAsFixed(1)} km'),
              onTap: () =>
                  context.push('/restaurants/${restaurant.restaurantId}'),
            ),
        ],
      ),
    };
  }
}

class _NearbyRetry extends StatelessWidget {
  const _NearbyRetry({super.key, required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(message),
          const SizedBox(height: AppSpacing.xs),
          AppTextButton(label: 'Tentar novamente', onPressed: onRetry),
        ],
      ),
    );
  }
}

/// "Sugestões da galera" (Item I) - diferente de "Perto de você", falha
/// aqui degrada silenciosamente (mesmo espírito de "Você pode conhecer"/
/// "Grupos em destaque") - não é uma situação acionável pelo usuário como
/// localização negada, então sem botão de retry.
class _FollowedSuggestionsSection extends StatelessWidget {
  const _FollowedSuggestionsSection({required this.status});

  final FollowedSuggestionsStatus status;

  @override
  Widget build(BuildContext context) {
    return switch (status) {
      FollowedSuggestionsInitial() ||
      FollowedSuggestionsLoading() => const Padding(
        padding: EdgeInsets.symmetric(vertical: AppSpacing.lg),
        child: Center(
          key: ValueKey('followed-loading'),
          child: LoadingIndicator(size: 28),
        ),
      ),
      FollowedSuggestionsEmpty() => const Padding(
        key: ValueKey('followed-empty'),
        padding: EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.sm,
        ),
        child: Text(
          'Nenhuma sugestão por enquanto - siga mais pessoas ou volte '
          'depois que elas avaliarem alguns restaurantes.',
        ),
      ),
      FollowedSuggestionsError(:final message) => Padding(
        key: const ValueKey('followed-error'),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.sm,
        ),
        child: Text(message),
      ),
      FollowedSuggestionsLoaded(:final restaurants) => Column(
        key: const ValueKey('followed-loaded'),
        children: [
          for (final restaurant in restaurants)
            RestaurantCard(
              name: restaurant.name,
              category: restaurant.category,
              city: restaurant.city,
              rating: restaurant.averageRating,
              reviewCount: restaurant.totalReviews,
              onTap: () => context.push('/restaurants/${restaurant.id}'),
            ),
        ],
      ),
    };
  }
}

class _SearchResults extends StatelessWidget {
  const _SearchResults({
    super.key,
    required this.people,
    required this.groups,
    required this.restaurants,
    required this.currentUserId,
    required this.followingIds,
    required this.myGroupIds,
    required this.onOpenGroup,
  });

  final List<UserProfile> people;
  final List<Group> groups;
  final List<Restaurant> restaurants;
  final String? currentUserId;
  final Set<String> followingIds;
  final Set<String> myGroupIds;
  final void Function(Group) onOpenGroup;

  @override
  Widget build(BuildContext context) {
    // Rodada pós-FASE 09: removido o atalho que trocava a tela inteira
    // por um único "Nenhum resultado encontrado." quando as 3 categorias
    // vinham vazias - ele escondia a seção de Restaurantes (e o botão
    // "Buscar no Google Maps" dentro dela), que precisa continuar
    // visível mesmo nesse caso, para quem quer localizar um restaurante
    // que ainda não existe no BORAH. Cada seção já trata seu próprio
    // estado vazio individualmente (abaixo).
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      children: [
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          child: SectionHeader(title: 'Pessoas'),
        ),
        if (people.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(
              horizontal: AppSpacing.lg,
              vertical: AppSpacing.sm,
            ),
            child: Text('Nenhuma pessoa encontrada.'),
          )
        else
          for (final person in people)
            PersonListTile(
              person: person,
              currentUserId: currentUserId,
              initialIsFollowing: followingIds.contains(person.id),
              onTap: () => context.push('/users/${person.id}'),
            ),
        const Padding(
          padding: EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.lg,
            AppSpacing.lg,
            0,
          ),
          child: SectionHeader(title: 'Grupos'),
        ),
        if (groups.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(
              horizontal: AppSpacing.lg,
              vertical: AppSpacing.sm,
            ),
            child: Text('Nenhum grupo encontrado.'),
          )
        else
          for (final group in groups)
            GroupResultTile(
              group: group,
              isMember: myGroupIds.contains(group.id),
              onTap: () => onOpenGroup(group),
            ),
        const Padding(
          padding: EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.lg,
            AppSpacing.lg,
            0,
          ),
          child: SectionHeader(title: 'Restaurantes'),
        ),
        if (restaurants.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(
              horizontal: AppSpacing.lg,
              vertical: AppSpacing.sm,
            ),
            child: Text('Nenhum restaurante encontrado.'),
          )
        else
          for (final restaurant in restaurants)
            ListTile(
              title: Text(restaurant.name),
              subtitle: Text(
                [
                  restaurant.category,
                  if (restaurant.city != null) restaurant.city,
                ].join(' · '),
              ),
              trailing: restaurant.averageRating != null
                  ? ScoreBubble(rating: restaurant.averageRating)
                  : null,
              onTap: () => context.push('/restaurants/${restaurant.id}'),
            ),
        // Rodada de melhorias pós-FASE 09: localizar um restaurante que
        // ainda não está cadastrado no BORAH - reaproveita 100% a busca
        // real via Google Places (F12, já usada em `RestaurantsSearchPage`
        // e na criação de rolês), sem nenhuma tela/dependência nova.
        // Sempre visível (não só quando a busca local não encontra nada):
        // a pessoa pode já saber que o restaurante existe de verdade e
        // só ainda não foi cadastrado por ninguém.
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.sm,
            AppSpacing.lg,
            AppSpacing.lg,
          ),
          child: AppOutlinedButton(
            label: 'Buscar no Google Maps',
            onPressed: () => context.push('/restaurants/search-google'),
          ),
        ),
      ],
    );
  }
}
