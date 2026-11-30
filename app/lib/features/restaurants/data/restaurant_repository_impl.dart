import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show PostgrestException, StorageException;

import '../../../core/models/paged_result.dart';
import '../../../core/network/supabase_client_provider.dart';
import '../domain/nearby_restaurant.dart';
import '../domain/restaurant.dart';
import '../domain/restaurant_repository.dart';
import '../domain/restaurant_search_filters.dart';
import 'restaurant_remote_datasource.dart';

class RestaurantRepositoryImpl implements RestaurantRepository {
  RestaurantRepositoryImpl(this._datasource);

  final RestaurantRemoteDatasource _datasource;

  @override
  Future<PagedResult<Restaurant>> search(RestaurantSearchFilters filters) {
    return _guard(() async {
      final rows = await _datasource.search(
        query: filters.query,
        city: filters.city,
        category: filters.category,
        page: filters.page,
        limit: filters.limit,
      );

      final hasNextPage = rows.length > filters.limit;
      final pageRows = hasNextPage ? rows.sublist(0, filters.limit) : rows;

      return PagedResult<Restaurant>(
        items: pageRows.map(_mapRow).toList(),
        page: filters.page,
        limit: filters.limit,
        hasNextPage: hasNextPage,
      );
    });
  }

  @override
  Future<PagedResult<Restaurant>> listRanked({
    String? city,
    String? state,
    String? country,
    String? category,
    required int page,
    required int limit,
  }) {
    return _guard(() async {
      final rows = await _datasource.listRanked(
        city: city,
        state: state,
        country: country,
        category: category,
        page: page,
        limit: limit,
      );

      final hasNextPage = rows.length > limit;
      final pageRows = hasNextPage ? rows.sublist(0, limit) : rows;

      return PagedResult<Restaurant>(
        items: pageRows.map(_mapRow).toList(),
        page: page,
        limit: limit,
        hasNextPage: hasNextPage,
      );
    });
  }

  @override
  Future<PagedResult<Restaurant>> listAllForAdmin({
    String? query,
    required int page,
    required int limit,
  }) {
    return _guard(() async {
      final rows = await _datasource.listAllForAdmin(
        query: query,
        page: page,
        limit: limit,
      );

      final hasNextPage = rows.length > limit;
      final pageRows = hasNextPage ? rows.sublist(0, limit) : rows;

      return PagedResult<Restaurant>(
        items: pageRows.map(_mapRow).toList(),
        page: page,
        limit: limit,
        hasNextPage: hasNextPage,
      );
    });
  }

  @override
  Future<Restaurant> updateAsAdmin(
    String id, {
    String? name,
    String? category,
    String? description,
    String? address,
    String? city,
    String? stateProvince,
    String? status,
  }) {
    return _guard(() async {
      final row = await _datasource.updatePatch(id, {
        'name': ?name,
        'category': ?category,
        'description': ?description,
        'address': ?address,
        'city': ?city,
        'state': ?stateProvince,
        'status': ?status,
      });
      return _mapRow(row);
    });
  }

  @override
  Future<Restaurant> getById(String id) {
    return _guard(() async {
      final row = await _datasource.fetchById(id);
      return _mapRow(row);
    });
  }

  @override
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
  }) {
    return _guard(() async {
      try {
        final row = await _datasource.insert({
          'created_by': createdBy,
          'name': name,
          'category': category,
          'description': description,
          'address': address,
          'city': city,
          'state': stateProvince,
          'country': country,
          'latitude': latitude,
          'longitude': longitude,
          'google_place_id': googlePlaceId,
        });
        return _mapRow(row);
      } on PostgrestException catch (e) {
        // F12 - corrida entre 2 clientes resolvendo o mesmo
        // `GooglePlaceResult` ao mesmo tempo: `GooglePlaceSelectionController.
        // selectPlace` já checou `findByGooglePlaceId` antes de chamar
        // `create`, mas a checagem e a inserção não são atômicas - o
        // índice único parcial (`restaurants_google_place_id_unique_idx`,
        // migration 20260810120000) é quem decide de fato, rejeitando a
        // segunda inserção com 23505. Em vez de propagar esse erro bruto,
        // busca quem já venceu a corrida e devolve ele - mesmo resultado
        // funcional de `findByGooglePlaceId` ter encontrado algo de
        // início, só que descoberto depois da tentativa de criação.
        // `googlePlaceId` é a única coluna com índice único desta tabela
        // (`id` é gerado pelo banco, nunca colide) - um 23505 sem
        // `googlePlaceId` seria inesperado e não deve ser mascarado como
        // sucesso, por isso o `rethrow` abaixo cobre esse caso.
        if (e.code == '23505' && googlePlaceId != null) {
          final existing = await _datasource.fetchByGooglePlaceId(
            googlePlaceId,
          );
          if (existing != null) return _mapRow(existing);
        }
        rethrow;
      }
    });
  }

  @override
  Future<Restaurant?> findByGooglePlaceId(String placeId) {
    return _guard(() async {
      final row = await _datasource.fetchByGooglePlaceId(placeId);
      return row == null ? null : _mapRow(row);
    });
  }

  @override
  Future<Restaurant> updateCoverImage(
    String restaurantId, {
    required Uint8List bytes,
    required String fileExtension,
  }) {
    return _guard(() async {
      final path = await _datasource.uploadCoverImage(
        restaurantId,
        bytes,
        fileExtension,
      );
      final row = await _datasource.updatePatch(restaurantId, {
        'cover_image': path,
      });
      return _mapRow(row);
    });
  }

  @override
  Future<List<Restaurant>> suggestForGroup(String groupId) {
    return _guard(() async {
      final rows = await _datasource.suggestForGroup(groupId);
      return rows.map(_mapRow).toList();
    });
  }

  @override
  Future<List<NearbyRestaurant>> listNearby({
    required double latitude,
    required double longitude,
    double radiusKm = 20,
    int limit = 10,
  }) {
    return _guard(() async {
      final rows = await _datasource.listNearby(
        latitude: latitude,
        longitude: longitude,
        radiusKm: radiusKm,
        limit: limit,
      );
      return rows.map(_mapNearbyRow).toList();
    });
  }

  Restaurant _mapRow(Map<String, dynamic> row) {
    return Restaurant(
      id: row['id'] as String,
      name: row['name'] as String,
      category: row['category'] as String,
      description: row['description'] as String?,
      address: row['address'] as String?,
      city: row['city'] as String?,
      state: row['state'] as String?,
      country: row['country'] as String?,
      latitude: (row['latitude'] as num?)?.toDouble(),
      longitude: (row['longitude'] as num?)?.toDouble(),
      averageRating: (row['average_rating'] as num?)?.toDouble(),
      totalReviews: row['total_reviews'] as int,
      coverImage: row['cover_image'] as String?,
      status: row['status'] as String,
      createdBy: row['created_by'] as String,
      createdAt: DateTime.parse(row['created_at'] as String),
      updatedAt: DateTime.parse(row['updated_at'] as String),
      googlePlaceId: row['google_place_id'] as String?,
    );
  }

  @override
  Future<void> checkIn({
    required String restaurantId,
    required double latitude,
    required double longitude,
  }) {
    return _guard(
      () => _datasource.checkIn(
        restaurantId: restaurantId,
        latitude: latitude,
        longitude: longitude,
      ),
    );
  }

  @override
  Future<bool> hasCheckedIn({
    required String userId,
    required String restaurantId,
  }) {
    return _guard(
      () =>
          _datasource.hasCheckedIn(userId: userId, restaurantId: restaurantId),
    );
  }

  @override
  Future<List<Restaurant>> suggestFollowed({int limit = 10}) {
    return _guard(() async {
      final rows = await _datasource.suggestFollowed(limit: limit);
      return rows.map(_mapRow).toList();
    });
  }

  NearbyRestaurant _mapNearbyRow(Map<String, dynamic> row) {
    return NearbyRestaurant(
      restaurantId: row['restaurant_id'] as String,
      name: row['name'] as String,
      category: row['category'] as String,
      city: row['city'] as String?,
      coverImage: row['cover_image'] as String?,
      averageRating: (row['average_rating'] as num?)?.toDouble(),
      totalReviews: row['total_reviews'] as int,
      distanceKm: (row['distance_km'] as num).toDouble(),
    );
  }

  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on PostgrestException catch (e) {
      throw RestaurantRepositoryException(e.message);
    } on StorageException catch (e) {
      throw RestaurantRepositoryException(e.message);
    }
  }
}

final restaurantRepositoryProvider = Provider<RestaurantRepository>((ref) {
  final client = ref.watch(supabaseClientProvider);
  return RestaurantRepositoryImpl(RestaurantRemoteDatasource(client));
});
