import 'package:app/core/models/paged_result.dart';
import 'package:app/core/services/location_service.dart';
import 'package:app/features/authentication/application/auth_controller.dart';
import 'package:app/features/restaurants/data/restaurant_repository_impl.dart';
import 'package:app/features/restaurants/domain/restaurant.dart';
import 'package:app/features/restaurants/domain/restaurant_repository.dart';
import 'package:app/features/reviews/data/review_repository_impl.dart';
import 'package:app/features/reviews/domain/review.dart';
import 'package:app/features/reviews/domain/review_repository.dart';
import 'package:app/features/reviews/presentation/pages/reviews_list_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';

class MockReviewRepository extends Mock implements ReviewRepository {}

class MockRestaurantRepository extends Mock implements RestaurantRepository {}

class MockLocationService extends Mock implements LocationService {}

Review _review({
  String id = 'rv-1',
  String userId = 'user-1',
  double rating = 4.5,
}) {
  return Review(
    id: id,
    restaurantId: 'r-1',
    userId: userId,
    rating: rating,
    likesCount: 0,
    photosCount: 0,
    createdAt: DateTime(2026, 1, 1),
    updatedAt: DateTime(2026, 1, 1),
  );
}

/// Item H - `googlePlaceId` nulo (padrão) preserva o comportamento de
/// sempre (sem check-in); os testes do check-in passam um Place ID real.
Restaurant _restaurant({String? googlePlaceId}) {
  return Restaurant(
    id: 'r-1',
    name: 'Bar do Zé',
    category: 'Bar',
    totalReviews: 0,
    status: 'active',
    createdBy: 'user-1',
    createdAt: DateTime(2026, 1, 1),
    updatedAt: DateTime(2026, 1, 1),
    googlePlaceId: googlePlaceId,
  );
}

void _stubList(MockReviewRepository repository, List<Review> items) {
  when(() => repository.listByRestaurant('r-1', page: 1, limit: 20)).thenAnswer(
    (_) async =>
        PagedResult(items: items, page: 1, limit: 20, hasNextPage: false),
  );
}

Widget _wrap(
  MockReviewRepository reviewRepository,
  MockRestaurantRepository restaurantRepository,
  MockLocationService locationService, {
  String currentUserId = 'user-1',
}) {
  final router = GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => const ReviewsListPage(restaurantId: 'r-1'),
      ),
      GoRoute(
        path: '/restaurants/:id/reviews/new',
        builder: (_, _) => const Scaffold(body: Text('Create Review Page')),
      ),
      GoRoute(
        path: '/reviews/:id/edit',
        builder: (_, state) => Scaffold(
          body: Text('Edit Review Page ${state.pathParameters['id']}'),
        ),
      ),
    ],
  );

  return ProviderScope(
    overrides: [
      reviewRepositoryProvider.overrideWithValue(reviewRepository),
      restaurantRepositoryProvider.overrideWithValue(restaurantRepository),
      locationServiceProvider.overrideWithValue(locationService),
      currentUserIdProvider.overrideWithValue(currentUserId),
    ],
    child: MaterialApp.router(routerConfig: router),
  );
}

void main() {
  late MockReviewRepository reviewRepository;
  late MockRestaurantRepository restaurantRepository;
  late MockLocationService locationService;

  setUp(() {
    reviewRepository = MockReviewRepository();
    restaurantRepository = MockRestaurantRepository();
    locationService = MockLocationService();

    // Padrão: restaurante sem google_place_id - Item H nunca exige
    // check-in nesse caso, preservando o comportamento testado abaixo
    // para os testes que não são sobre check-in.
    when(
      () => restaurantRepository.getById('r-1'),
    ).thenAnswer((_) async => _restaurant());
  });

  testWidgets('1. usuário sem review -> ação "Avaliar restaurante"', (
    tester,
  ) async {
    _stubList(reviewRepository, [_review(id: 'rv-2', userId: 'user-2')]);

    await tester.pumpWidget(
      _wrap(reviewRepository, restaurantRepository, locationService),
    );
    await tester.pumpAndSettle();

    expect(find.byTooltip('Avaliar restaurante'), findsOneWidget);
    expect(find.byTooltip('Editar minha avaliação'), findsNothing);
    expect(find.byTooltip('Fazer check-in para avaliar'), findsNothing);
  });

  testWidgets('2. usuário com review -> ação "Editar minha avaliação"', (
    tester,
  ) async {
    _stubList(reviewRepository, [
      _review(id: 'rv-2', userId: 'user-2'),
      _review(id: 'rv-1', userId: 'user-1'),
    ]);

    await tester.pumpWidget(
      _wrap(reviewRepository, restaurantRepository, locationService),
    );
    await tester.pumpAndSettle();

    expect(find.byTooltip('Editar minha avaliação'), findsOneWidget);
    expect(find.byTooltip('Avaliar restaurante'), findsNothing);
  });

  testWidgets(
    '3. tocar "Editar minha avaliação" abre a edição da review correta',
    (tester) async {
      _stubList(reviewRepository, [_review(id: 'rv-1', userId: 'user-1')]);
      when(
        () => reviewRepository.getById('rv-1'),
      ).thenAnswer((_) async => _review(id: 'rv-1', userId: 'user-1'));
      when(
        () => reviewRepository.listPhotoUrls('rv-1'),
      ).thenAnswer((_) async => <String>[]);
      when(
        () => reviewRepository.isLikedByUser('rv-1', 'user-1'),
      ).thenAnswer((_) async => false);

      await tester.pumpWidget(
        _wrap(reviewRepository, restaurantRepository, locationService),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Editar minha avaliação'));
      await tester.pumpAndSettle();

      expect(find.text('Edit Review Page rv-1'), findsOneWidget);
    },
  );

  testWidgets(
    '4. review de outro usuário continua normal, sem virar "Editar minha avaliação"',
    (tester) async {
      _stubList(reviewRepository, [_review(id: 'rv-2', userId: 'user-2')]);

      await tester.pumpWidget(
        _wrap(reviewRepository, restaurantRepository, locationService),
      );
      await tester.pumpAndSettle();

      expect(find.byTooltip('Avaliar restaurante'), findsOneWidget);
      expect(find.byTooltip('Editar minha avaliação'), findsNothing);
    },
  );

  testWidgets('5. lista vazia -> "Avaliar restaurante"', (tester) async {
    _stubList(reviewRepository, []);

    await tester.pumpWidget(
      _wrap(reviewRepository, restaurantRepository, locationService),
    );
    await tester.pumpAndSettle();

    expect(find.text('Nenhuma avaliação ainda.'), findsOneWidget);
    expect(find.byTooltip('Avaliar restaurante'), findsOneWidget);
  });

  testWidgets(
    '6. múltiplas reviews -> localiza corretamente apenas a do usuário atual',
    (tester) async {
      _stubList(reviewRepository, [
        _review(id: 'rv-2', userId: 'user-2'),
        _review(id: 'rv-3', userId: 'user-3'),
        _review(id: 'rv-1', userId: 'user-1'),
        _review(id: 'rv-4', userId: 'user-4'),
      ]);
      when(
        () => reviewRepository.getById('rv-1'),
      ).thenAnswer((_) async => _review(id: 'rv-1', userId: 'user-1'));
      when(
        () => reviewRepository.listPhotoUrls('rv-1'),
      ).thenAnswer((_) async => <String>[]);
      when(
        () => reviewRepository.isLikedByUser('rv-1', 'user-1'),
      ).thenAnswer((_) async => false);

      await tester.pumpWidget(
        _wrap(reviewRepository, restaurantRepository, locationService),
      );
      await tester.pumpAndSettle();

      expect(find.byTooltip('Editar minha avaliação'), findsOneWidget);

      await tester.tap(find.byTooltip('Editar minha avaliação'));
      await tester.pumpAndSettle();

      expect(find.text('Edit Review Page rv-1'), findsOneWidget);
    },
  );

  group('Item H - check-in por localização', () {
    testWidgets(
      'restaurante do Google Maps sem check-in ainda mostra "Fazer check-in '
      'para avaliar" em vez de "Avaliar restaurante"',
      (tester) async {
        _stubList(reviewRepository, []);
        when(
          () => restaurantRepository.getById('r-1'),
        ).thenAnswer((_) async => _restaurant(googlePlaceId: 'place-1'));
        when(
          () => restaurantRepository.hasCheckedIn(
            userId: 'user-1',
            restaurantId: 'r-1',
          ),
        ).thenAnswer((_) async => false);

        await tester.pumpWidget(
          _wrap(reviewRepository, restaurantRepository, locationService),
        );
        await tester.pumpAndSettle();

        expect(find.byTooltip('Fazer check-in para avaliar'), findsOneWidget);
        expect(find.byTooltip('Avaliar restaurante'), findsNothing);
      },
    );

    testWidgets(
      'já tendo feito check-in antes, mostra "Avaliar restaurante" direto',
      (tester) async {
        _stubList(reviewRepository, []);
        when(
          () => restaurantRepository.getById('r-1'),
        ).thenAnswer((_) async => _restaurant(googlePlaceId: 'place-1'));
        when(
          () => restaurantRepository.hasCheckedIn(
            userId: 'user-1',
            restaurantId: 'r-1',
          ),
        ).thenAnswer((_) async => true);

        await tester.pumpWidget(
          _wrap(reviewRepository, restaurantRepository, locationService),
        );
        await tester.pumpAndSettle();

        expect(find.byTooltip('Avaliar restaurante'), findsOneWidget);
        expect(find.byTooltip('Fazer check-in para avaliar'), findsNothing);
      },
    );

    testWidgets('fazer check-in com sucesso libera "Avaliar restaurante"', (
      tester,
    ) async {
      _stubList(reviewRepository, []);
      when(
        () => restaurantRepository.getById('r-1'),
      ).thenAnswer((_) async => _restaurant(googlePlaceId: 'place-1'));
      when(
        () => restaurantRepository.hasCheckedIn(
          userId: 'user-1',
          restaurantId: 'r-1',
        ),
      ).thenAnswer((_) async => false);
      when(() => locationService.getCurrentLocation()).thenAnswer(
        (_) async =>
            const LocationCoordinates(latitude: -23.5, longitude: -46.6),
      );
      when(
        () => restaurantRepository.checkIn(
          restaurantId: 'r-1',
          latitude: -23.5,
          longitude: -46.6,
        ),
      ).thenAnswer((_) async {});

      await tester.pumpWidget(
        _wrap(reviewRepository, restaurantRepository, locationService),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Fazer check-in para avaliar'));
      await tester.pumpAndSettle();

      expect(find.byTooltip('Avaliar restaurante'), findsOneWidget);
    });

    testWidgets(
      'check-in negado (longe demais) mostra a mensagem e continua pedindo '
      'check-in',
      (tester) async {
        _stubList(reviewRepository, []);
        when(
          () => restaurantRepository.getById('r-1'),
        ).thenAnswer((_) async => _restaurant(googlePlaceId: 'place-1'));
        when(
          () => restaurantRepository.hasCheckedIn(
            userId: 'user-1',
            restaurantId: 'r-1',
          ),
        ).thenAnswer((_) async => false);
        when(() => locationService.getCurrentLocation()).thenAnswer(
          (_) async =>
              const LocationCoordinates(latitude: -23.5, longitude: -46.6),
        );
        when(
          () => restaurantRepository.checkIn(
            restaurantId: 'r-1',
            latitude: -23.5,
            longitude: -46.6,
          ),
        ).thenThrow(
          const RestaurantRepositoryException(
            'Você precisa estar no restaurante para fazer check-in.',
          ),
        );

        await tester.pumpWidget(
          _wrap(reviewRepository, restaurantRepository, locationService),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('Fazer check-in para avaliar'));
        await tester.pumpAndSettle();

        expect(
          find.text('Você precisa estar no restaurante para fazer check-in.'),
          findsOneWidget,
        );
        expect(find.byTooltip('Fazer check-in para avaliar'), findsOneWidget);
      },
    );
  });
}
