import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

/// Encapsula toda a construção de consultas PostgREST (busca, filtros,
/// paginação) e o Storage do bucket `restaurants` (público) - DV-03 §7/§13.
/// Nenhuma camada acima desta conhece esses detalhes (decisão do DV-03).
class RestaurantRemoteDatasource {
  RestaurantRemoteDatasource(this._client);

  final SupabaseClient _client;

  static const _table = 'restaurants';
  static const _bucket = 'restaurants';

  /// Busca `limit + 1` registros para permitir detectar se há próxima
  /// página sem depender de uma contagem exata (ver core/models/paged_result.dart).
  Future<List<Map<String, dynamic>>> search({
    String? query,
    String? city,
    String? category,
    required int page,
    required int limit,
  }) async {
    final from = (page - 1) * limit;
    final to = from + limit;

    var builder = _client
        .from(_table)
        .select()
        .eq('status', 'active')
        .isFilter('deleted_at', null);

    if (query != null && query.isNotEmpty) {
      builder = builder.ilike('name', '%$query%');
    }
    if (city != null && city.isNotEmpty) {
      builder = builder.eq('city', city);
    }
    if (category != null && category.isNotEmpty) {
      builder = builder.eq('category', category);
    }

    final rows = await builder.range(from, to);
    return List<Map<String, dynamic>>.from(rows);
  }

  /// Ranking (DV-05 §6): média desc, total de avaliações desc, mais
  /// recente desc, nome asc como desempate final. Sem `ranking_position`
  /// armazenado - a posição é derivada de `page`/`limit`/índice pela
  /// camada de aplicação (DV-05 não tem tabela própria).
  Future<List<Map<String, dynamic>>> listRanked({
    String? city,
    String? state,
    String? country,
    String? category,
    required int page,
    required int limit,
  }) async {
    final from = (page - 1) * limit;
    final to = from + limit;

    var builder = _client
        .from(_table)
        .select()
        .eq('status', 'active')
        .isFilter('deleted_at', null)
        .not('average_rating', 'is', null);

    if (city != null && city.isNotEmpty) {
      builder = builder.eq('city', city);
    }
    if (state != null && state.isNotEmpty) {
      builder = builder.eq('state', state);
    }
    if (country != null && country.isNotEmpty) {
      builder = builder.eq('country', country);
    }
    if (category != null && category.isNotEmpty) {
      builder = builder.eq('category', category);
    }

    final rows = await builder
        .order('average_rating', ascending: false)
        .order('total_reviews', ascending: false)
        .order('updated_at', ascending: false)
        .order('name', ascending: true)
        .range(from, to);

    return List<Map<String, dynamic>>.from(rows);
  }

  Future<Map<String, dynamic>> fetchById(String id) {
    return _client.from(_table).select().eq('id', id).single();
  }

  /// F12 - checagem de duplicidade antes de criar um restaurante a partir
  /// da Google Places API (New). `.maybeSingle()` (não `.single()`) porque
  /// "nenhum restaurante com este Place ID ainda" é o caminho esperado na
  /// primeira vez que alguém seleciona um lugar novo, não um erro.
  Future<Map<String, dynamic>?> fetchByGooglePlaceId(String placeId) {
    return _client
        .from(_table)
        .select()
        .eq('google_place_id', placeId)
        .maybeSingle();
  }

  Future<List<Map<String, dynamic>>> listAllForAdmin({
    String? query,
    required int page,
    required int limit,
  }) async {
    final from = (page - 1) * limit;
    final to = from + limit;

    var builder = _client.from(_table).select();
    if (query != null && query.isNotEmpty) {
      builder = builder.ilike('name', '%$query%');
    }

    final rows = await builder
        .order('created_at', ascending: false)
        .range(from, to);
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<Map<String, dynamic>> insert(Map<String, dynamic> data) {
    return _client.from(_table).insert(data).select().single();
  }

  Future<Map<String, dynamic>> updatePatch(
    String id,
    Map<String, dynamic> patch,
  ) {
    return _client.from(_table).update(patch).eq('id', id).select().single();
  }

  Future<String> uploadCoverImage(
    String restaurantId,
    Uint8List bytes,
    String fileExtension,
  ) async {
    final path = '$restaurantId/cover.$fileExtension';
    await _client.storage
        .from(_bucket)
        .uploadBinary(
          path,
          bytes,
          fileOptions: const FileOptions(upsert: true),
        );
    return path;
  }

  /// Bucket público - URL direta, sem necessidade de assinatura (diferente
  /// do bucket `avatars`, privado, no DV-02).
  String getPublicCoverImageUrl(String path) {
    return _client.storage.from(_bucket).getPublicUrl(path);
  }

  /// RC-03 F13 - RPC porque `favorites` só é legível pelo próprio dono
  /// (mesmo motivo de `join_group_by_invite_code`/`transfer_group_ownership`
  /// serem RPCs em vez de consulta direta - agregação entre usuários
  /// exige `security definer` do lado do banco).
  Future<List<Map<String, dynamic>>> suggestForGroup(String groupId) async {
    final rows = await _client.rpc(
      'suggest_group_restaurants',
      params: {'p_group_id': groupId},
    );
    return List<Map<String, dynamic>>.from(rows as List);
  }

  Future<List<Map<String, dynamic>>> listNearby({
    required double latitude,
    required double longitude,
    required double radiusKm,
    required int limit,
  }) async {
    final rows = await _client.rpc(
      'get_nearby_restaurants',
      params: {
        'p_lat': latitude,
        'p_lng': longitude,
        'p_radius_km': radiusKm,
        'p_limit': limit,
        'p_offset': 0,
      },
    );
    return List<Map<String, dynamic>>.from(rows as List);
  }

  Future<void> checkIn({
    required String restaurantId,
    required double latitude,
    required double longitude,
  }) {
    return _client.rpc(
      'create_check_in',
      params: {
        'p_restaurant_id': restaurantId,
        'p_lat': latitude,
        'p_lng': longitude,
      },
    );
  }

  Future<bool> hasCheckedIn({
    required String userId,
    required String restaurantId,
  }) async {
    final rows = await _client
        .from('check_ins')
        .select('id')
        .eq('user_id', userId)
        .eq('restaurant_id', restaurantId);
    return List<Map<String, dynamic>>.from(rows).isNotEmpty;
  }

  Future<List<Map<String, dynamic>>> suggestFollowed({
    required int limit,
  }) async {
    final rows = await _client.rpc(
      'suggest_followed_restaurants',
      params: {'p_limit': limit},
    );
    return List<Map<String, dynamic>>.from(rows as List);
  }
}
