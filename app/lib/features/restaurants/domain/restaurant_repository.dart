import 'dart:typed_data';

import '../../../core/models/paged_result.dart';
import 'nearby_restaurant.dart';
import 'restaurant.dart';
import 'restaurant_search_filters.dart';

/// Erro traduzido pela camada de dados (mesmo padrão do DV-01/DV-02) —
/// nenhuma camada acima de `data/` conhece exceções do Supabase.
class RestaurantRepositoryException implements Exception {
  const RestaurantRepositoryException(this.message);

  final String message;
}

/// Contrato do domínio. Toda a lógica de construção de consulta (busca,
/// filtros, paginação) fica encapsulada na implementação em `data/` —
/// o controller só manda um `RestaurantSearchFilters` e recebe um
/// `PagedResult<Restaurant>`, sem conhecer PostgREST.
abstract interface class RestaurantRepository {
  Future<PagedResult<Restaurant>> search(RestaurantSearchFilters filters);

  /// Consulta ordenada por relevância (média desc, total de avaliações
  /// desc, mais recente desc, nome asc - DV-05 §6) - usada pelo
  /// `RankingRepository`, que delega para este método em vez de duplicar
  /// a construção de consulta em um datasource próprio.
  Future<PagedResult<Restaurant>> listRanked({
    String? city,
    String? state,
    String? country,
    String? category,
    required int page,
    required int limit,
  });

  Future<Restaurant> getById(String id);

  /// Lista TODOS os restaurantes, incluindo arquivados/inativos (DV-08 -
  /// Gestão de Restaurantes) - diferente de `search`, que só mostra
  /// restaurantes ativos ao público.
  Future<PagedResult<Restaurant>> listAllForAdmin({
    String? query,
    required int page,
    required int limit,
  });

  /// Edita/arquiva/reativa qualquer restaurante, independente do
  /// `created_by` (DV-08 - exceção documentada ao AR-13, autorizada por
  /// RLS baseada em papel, não pelo dono da linha).
  Future<Restaurant> updateAsAdmin(
    String id, {
    String? name,
    String? category,
    String? description,
    String? address,
    String? city,
    String? stateProvince,
    String? status,
  });

  Future<Restaurant> create({
    required String createdBy,
    required String name,
    required String category,
    String? description,
    String? address,
    String? city,
    String? stateProvince,
    String? country,
    double? latitude,
    double? longitude,
    String? googlePlaceId,
  });

  /// F12 - resolve um restaurante já cadastrado a partir do
  /// `google_place_id` (chave de deduplicação, ver migration
  /// `20260810120000`). `null` quando nenhum restaurante existente tem
  /// esse Place ID - sinal para `GooglePlaceSelectionController` criar um
  /// novo em vez de reaproveitar.
  Future<Restaurant?> findByGooglePlaceId(String placeId);

  /// Bucket `restaurants` é público (AR-08) — o path é armazenado em
  /// `cover_image`; a resolução para URL pública fica em `data/`.
  Future<Restaurant> updateCoverImage(
    String restaurantId, {
    required Uint8List bytes,
    required String fileExtension,
  });

  /// RC-03 F13 - restaurantes favoritados por pelo menos 1 membro do
  /// grupo, ainda não visitados pelo grupo (nenhum rolê para eles ainda).
  /// Via RPC (`suggest_group_restaurants`) porque `favorites` só é
  /// legível pelo próprio dono - o cliente não pode agregar favoritos de
  /// outros membros diretamente.
  Future<List<Restaurant>> suggestForGroup(String groupId);

  /// Item G - restaurantes mais próximos de [latitude]/[longitude],
  /// dentro de [radiusKm] (default 20km). Via RPC `get_nearby_restaurants`
  /// - só considera restaurantes com coordenadas preenchidas (hoje, só os
  /// cadastrados via busca do Google Places, F12).
  Future<List<NearbyRestaurant>> listNearby({
    required double latitude,
    required double longitude,
    double radiusKm = 20,
    int limit = 10,
  });

  /// Item H (check-in por localização) - registra o check-in via RPC
  /// `create_check_in`, que valida no servidor que [latitude]/[longitude]
  /// estão a no máximo 150m do restaurante antes de aceitar. Lança
  /// [RestaurantRepositoryException] com a mensagem exata levantada pela
  /// função (restaurante não exige check-in / sem localização cadastrada /
  /// longe demais).
  Future<void> checkIn({
    required String restaurantId,
    required double latitude,
    required double longitude,
  });

  /// Item H - só restaurantes com `google_place_id` exigem check-in para
  /// avaliar (ver RLS de `reviews_insert_own`); para os demais, a UI nunca
  /// precisa chamar este método.
  Future<bool> hasCheckedIn({
    required String userId,
    required String restaurantId,
  });

  /// Item I - "Sugestões da galera" (Explorar): restaurantes favoritados
  /// ou avaliados por quem o usuário atual segue, excluindo o que ele
  /// mesmo já favoritou/avaliou. Via RPC `suggest_followed_restaurants` -
  /// mesmo padrão de `suggestForGroup`, resolve o grafo social inteiro no
  /// banco (nunca recebe a lista de quem o usuário segue como parâmetro).
  Future<List<Restaurant>> suggestFollowed({int limit = 10});
}
