import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SavedPlace {
  const SavedPlace({
    required this.label,
    required this.lat,
    required this.lng,
    this.isHome = false,
    this.isWork = false,
  });

  final String label;
  final double lat;
  final double lng;
  final bool isHome;
  final bool isWork;

  LatLng get point => LatLng(lat, lng);

  Map<String, dynamic> toJson() => {
        'label': label,
        'lat': lat,
        'lng': lng,
        'home': isHome,
        'work': isWork,
      };

  factory SavedPlace.fromJson(Map<String, dynamic> json) => SavedPlace(
        label: (json['label'] as String?) ?? 'Saved place',
        lat: (json['lat'] as num).toDouble(),
        lng: (json['lng'] as num).toDouble(),
        isHome: (json['home'] as bool?) ?? false,
        isWork: (json['work'] as bool?) ?? false,
      );
}

/// Saved places live on the device: they are personal shortcuts, not shared
/// operational data, and this keeps them available when offline.
class SavedPlacesStore {
  static const _key = 'slide.saved_places.v1';

  Future<List<SavedPlace>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map((e) => SavedPlace.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> save(List<SavedPlace> places) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key,
      jsonEncode(places.map((p) => p.toJson()).toList()),
    );
  }
}

final savedPlacesStoreProvider = Provider<SavedPlacesStore>((ref) {
  return SavedPlacesStore();
});

final savedPlacesProvider =
    AsyncNotifierProvider<SavedPlacesController, List<SavedPlace>>(
  SavedPlacesController.new,
);

class SavedPlacesController extends AsyncNotifier<List<SavedPlace>> {
  @override
  Future<List<SavedPlace>> build() {
    return ref.watch(savedPlacesStoreProvider).load();
  }

  Future<void> add(SavedPlace place) async {
    final current = state.valueOrNull ?? const <SavedPlace>[];
    final next = [
      ...current
          .where((p) => p.label.toLowerCase() != place.label.toLowerCase()),
      place,
    ];
    state = AsyncData(next);
    await ref.read(savedPlacesStoreProvider).save(next);
  }

  Future<void> remove(String label) async {
    final current = state.valueOrNull ?? const <SavedPlace>[];
    final next = current.where((p) => p.label != label).toList();
    state = AsyncData(next);
    await ref.read(savedPlacesStoreProvider).save(next);
  }
}
