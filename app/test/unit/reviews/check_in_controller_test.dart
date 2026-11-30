import 'package:app/core/services/location_service.dart';
import 'package:app/features/restaurants/data/restaurant_repository_impl.dart';
import 'package:app/features/restaurants/domain/restaurant.dart';
import 'package:app/features/restaurants/domain/restaurant_repository.dart';
import 'package:app/features/reviews/application/check_in_controller.dart';
import 'package:app/features/reviews/presentation/states/check_in_status.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class MockRestaurantRepository extends Mock implements RestaurantRepository {}

class MockLocationService extends Mock implements LocationService {}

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

void main() {
  late MockRestaurantRepository restaurantRepository;
  late MockLocationService locationService;
  late ProviderContainer container;

  setUp(() {
    restaurantRepository = MockRestaurantRepository();
    locationService = MockLocationService();
    container = ProviderContainer(
      overrides: [
        restaurantRepositoryProvider.overrideWithValue(restaurantRepository),
        locationServiceProvider.overrideWithValue(locationService),
      ],
    );
    addTearDown(container.dispose);
  });

  test('estado inicial é CheckInLoading', () {
    expect(container.read(checkInControllerProvider), isA<CheckInLoading>());
  });

  group('load', () {
    test('restaurante sem google_place_id -> CheckInNotNeeded', () async {
      when(
        () => restaurantRepository.getById('r-1'),
      ).thenAnswer((_) async => _restaurant());

      await container
          .read(checkInControllerProvider.notifier)
          .load(restaurantId: 'r-1', userId: 'user-1');

      expect(
        container.read(checkInControllerProvider),
        isA<CheckInNotNeeded>(),
      );
    });

    test(
      'restaurante do Google Maps sem check-in ainda -> CheckInNeeded',
      () async {
        when(
          () => restaurantRepository.getById('r-1'),
        ).thenAnswer((_) async => _restaurant(googlePlaceId: 'place-1'));
        when(
          () => restaurantRepository.hasCheckedIn(
            userId: 'user-1',
            restaurantId: 'r-1',
          ),
        ).thenAnswer((_) async => false);

        await container
            .read(checkInControllerProvider.notifier)
            .load(restaurantId: 'r-1', userId: 'user-1');

        expect(container.read(checkInControllerProvider), isA<CheckInNeeded>());
      },
    );

    test('já tendo feito check-in -> CheckInGranted', () async {
      when(
        () => restaurantRepository.getById('r-1'),
      ).thenAnswer((_) async => _restaurant(googlePlaceId: 'place-1'));
      when(
        () => restaurantRepository.hasCheckedIn(
          userId: 'user-1',
          restaurantId: 'r-1',
        ),
      ).thenAnswer((_) async => true);

      await container
          .read(checkInControllerProvider.notifier)
          .load(restaurantId: 'r-1', userId: 'user-1');

      expect(container.read(checkInControllerProvider), isA<CheckInGranted>());
    });

    test('falha ao resolver -> degrada para CheckInNeeded', () async {
      when(
        () => restaurantRepository.getById('r-1'),
      ).thenThrow(const RestaurantRepositoryException('Falha de rede.'));

      await container
          .read(checkInControllerProvider.notifier)
          .load(restaurantId: 'r-1', userId: 'user-1');

      expect(container.read(checkInControllerProvider), isA<CheckInNeeded>());
    });
  });

  group('checkIn', () {
    test('sucesso -> CheckInGranted', () async {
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

      await container.read(checkInControllerProvider.notifier).checkIn('r-1');

      expect(container.read(checkInControllerProvider), isA<CheckInGranted>());
    });

    test('serviço de localização desligado -> CheckInDenied', () async {
      when(
        () => locationService.getCurrentLocation(),
      ).thenThrow(LocationServiceDisabledException());

      await container.read(checkInControllerProvider.notifier).checkIn('r-1');

      final status = container.read(checkInControllerProvider);
      expect(status, isA<CheckInDenied>());
    });

    test('permissão negada -> CheckInDenied', () async {
      when(
        () => locationService.getCurrentLocation(),
      ).thenThrow(LocationPermissionDeniedException());

      await container.read(checkInControllerProvider.notifier).checkIn('r-1');

      expect(container.read(checkInControllerProvider), isA<CheckInDenied>());
    });

    test('longe demais (erro do repositório) -> CheckInDenied com a '
        'mensagem exata', () async {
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

      await container.read(checkInControllerProvider.notifier).checkIn('r-1');

      final status = container.read(checkInControllerProvider);
      expect(status, isA<CheckInDenied>());
      expect(
        (status as CheckInDenied).message,
        'Você precisa estar no restaurante para fazer check-in.',
      );
    });
  });
}
