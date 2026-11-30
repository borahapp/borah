import 'package:app/features/restaurants/data/restaurant_repository_impl.dart';
import 'package:app/features/restaurants/domain/restaurant.dart';
import 'package:app/features/restaurants/domain/restaurant_repository.dart';
import 'package:app/features/search/application/followed_suggestions_controller.dart';
import 'package:app/features/search/presentation/states/followed_suggestions_status.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class MockRestaurantRepository extends Mock implements RestaurantRepository {}

Restaurant _restaurant({String id = 'r-1'}) {
  return Restaurant(
    id: id,
    name: 'Bar do Zé',
    category: 'Bar',
    totalReviews: 5,
    status: 'active',
    createdBy: 'user-1',
    createdAt: DateTime(2026, 1, 1),
    updatedAt: DateTime(2026, 1, 1),
  );
}

void main() {
  late MockRestaurantRepository restaurantRepository;
  late ProviderContainer container;

  setUp(() {
    restaurantRepository = MockRestaurantRepository();
    container = ProviderContainer(
      overrides: [
        restaurantRepositoryProvider.overrideWithValue(restaurantRepository),
      ],
    );
    addTearDown(container.dispose);
  });

  test('estado inicial é FollowedSuggestionsInitial', () {
    expect(
      container.read(followedSuggestionsControllerProvider),
      isA<FollowedSuggestionsInitial>(),
    );
  });

  test('load com sucesso -> FollowedSuggestionsLoaded', () async {
    when(
      () => restaurantRepository.suggestFollowed(limit: 10),
    ).thenAnswer((_) async => [_restaurant()]);

    await container.read(followedSuggestionsControllerProvider.notifier).load();

    final status = container.read(followedSuggestionsControllerProvider);
    expect(status, isA<FollowedSuggestionsLoaded>());
    expect((status as FollowedSuggestionsLoaded).restaurants.single.id, 'r-1');
  });

  test('load sem sugestões -> FollowedSuggestionsEmpty', () async {
    when(
      () => restaurantRepository.suggestFollowed(limit: 10),
    ).thenAnswer((_) async => []);

    await container.read(followedSuggestionsControllerProvider.notifier).load();

    expect(
      container.read(followedSuggestionsControllerProvider),
      isA<FollowedSuggestionsEmpty>(),
    );
  });

  test('falha -> FollowedSuggestionsError', () async {
    when(
      () => restaurantRepository.suggestFollowed(limit: 10),
    ).thenThrow(const RestaurantRepositoryException('Falha ao carregar.'));

    await container.read(followedSuggestionsControllerProvider.notifier).load();

    expect(
      container.read(followedSuggestionsControllerProvider),
      isA<FollowedSuggestionsError>(),
    );
  });
}
