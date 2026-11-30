import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/location_service.dart';
import '../../restaurants/data/restaurant_repository_impl.dart';
import '../../restaurants/domain/restaurant_repository.dart';
import '../presentation/states/check_in_status.dart';

/// Check-in por localização (Item H) - gate novo para avaliar restaurantes
/// vindos do Google Maps (`google_place_id` não nulo). `load()` resolve se
/// o restaurante exige check-in e, se exigir, se o usuário já fez;
/// `checkIn()` pede a localização atual e chama a RPC que valida a
/// distância no servidor.
class CheckInController extends Notifier<CheckInStatus> {
  @override
  CheckInStatus build() => const CheckInLoading();

  Future<void> load({
    required String restaurantId,
    required String userId,
  }) async {
    state = const CheckInLoading();
    try {
      final repository = ref.read(restaurantRepositoryProvider);
      final restaurant = await repository.getById(restaurantId);
      if (restaurant.googlePlaceId == null) {
        state = const CheckInNotNeeded();
        return;
      }
      final checkedIn = await repository.hasCheckedIn(
        userId: userId,
        restaurantId: restaurantId,
      );
      state = checkedIn ? const CheckInGranted() : const CheckInNeeded();
    } catch (_) {
      // Falha ao resolver (ex.: rede) - trata como "precisa checar" em vez
      // de travar a tela; "Avaliar restaurante" só aparece quando o
      // check-in é confirmadamente desnecessário ou já feito.
      state = const CheckInNeeded();
    }
  }

  Future<void> checkIn(String restaurantId) async {
    state = const CheckInSubmitting();
    try {
      final location = await ref
          .read(locationServiceProvider)
          .getCurrentLocation();
      await ref
          .read(restaurantRepositoryProvider)
          .checkIn(
            restaurantId: restaurantId,
            latitude: location.latitude,
            longitude: location.longitude,
          );
      state = const CheckInGranted();
    } on LocationServiceDisabledException {
      state = const CheckInDenied(
        'Ative a localização do seu dispositivo para fazer check-in.',
      );
    } on LocationPermissionDeniedException {
      state = const CheckInDenied(
        'Permita o acesso à localização para fazer check-in.',
      );
    } on RestaurantRepositoryException catch (e) {
      state = CheckInDenied(e.message);
    } catch (_) {
      state = const CheckInDenied('Não foi possível fazer check-in.');
    }
  }
}

final checkInControllerProvider =
    NotifierProvider<CheckInController, CheckInStatus>(CheckInController.new);
