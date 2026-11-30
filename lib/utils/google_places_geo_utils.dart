import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/api/api_client.dart';

// Google Places / Geocoding go through our backend (`/places/*`), which holds
// the Google key — the app ships none. These endpoints are public, so they
// work before login (registration).

/// City center + terms for filtering Places suggestions to selected state/city.
class AreaGeoBias {
  const AreaGeoBias({
    required this.lat,
    required this.lng,
    required this.matchTerms,
    this.radiusMeters = 12000,
  });

  final double lat;
  final double lng;
  final List<String> matchTerms;
  final int radiusMeters;
}

class PlaceSuggestion {
  const PlaceSuggestion({required this.description, this.placeId});

  final String description;
  final String? placeId;
}

/// Backend `data` of a `/places/*` response when the call succeeded and
/// Google's own `status` is `OK`; null otherwise.
Map<dynamic, dynamic>? _placesOkData(http.Response res) {
  if (res.statusCode < 200 || res.statusCode >= 300) return null;
  final map = jsonDecode(res.body);
  if (map is! Map) return null;
  final data = map['data'];
  if (data is! Map) return null;
  if ((data['status'] ?? '').toString() != 'OK') return null;
  return data;
}

/// Google Places Autocomplete (`GET /places/autocomplete`) — only when
/// [input] has at least [minChars] characters.
Future<List<PlaceSuggestion>> fetchPlacesAutocomplete({
  required String input,
  AreaGeoBias? bias,
  int minChars = 2,
}) async {
  final text = input.trim();
  if (text.length < minChars) return [];

  final qp = <String, String>{'input': text};
  if (bias != null) {
    qp['lat'] = '${bias.lat}';
    qp['lng'] = '${bias.lng}';
    qp['radius'] = '${bias.radiusMeters}';
  }

  try {
    final res = await ApiClient.get('/places/autocomplete', queryParams: qp);
    final data = _placesOkData(res);
    if (data == null) return [];
    final preds = data['predictions'];
    if (preds is! List) return [];
    final out = <PlaceSuggestion>[];
    for (final p in preds) {
      if (p is! Map) continue;
      final desc = (p['description'] ?? '').toString().trim();
      if (desc.isEmpty) continue;
      out.add(
        PlaceSuggestion(
          description: desc,
          placeId: (p['place_id'] ?? '').toString(),
        ),
      );
    }
    return out;
  } catch (_) {
    return [];
  }
}

/// Geocode city+state in India (`GET /places/geocode`); collect locality names
/// for suggestion filtering.
Future<AreaGeoBias?> geocodeAreaSearchBias({
  required String city,
  required String state,
}) async {
  final c = city.trim();
  final s = state.trim();
  if (s.isEmpty) return null;

  final address = c.isNotEmpty ? '$c, $s, India' : '$s, India';
  try {
    final res = await ApiClient.get(
      '/places/geocode',
      queryParams: {'address': address},
    );
    final data = _placesOkData(res);
    if (data == null) return null;
    final list = data['results'];
    if (list is! List || list.isEmpty) return null;
    final first = list.first;
    if (first is! Map) return null;
    final geo = first['geometry'];
    if (geo is! Map) return null;
    final loc = geo['location'];
    if (loc is! Map) return null;
    final lat = (loc['lat'] as num?)?.toDouble();
    final lng = (loc['lng'] as num?)?.toDouble();
    if (lat == null || lng == null) return null;

    final terms = <String>{s};
    if (c.isNotEmpty) terms.add(c);
    void addTerm(String raw) {
      final t = raw.trim();
      if (t.length >= 2) terms.add(t);
    }

    final components = first['address_components'];
    if (components is List) {
      for (final comp in components) {
        if (comp is! Map) continue;
        final types = comp['types'];
        if (types is! List) continue;
        final typeSet = types.map((e) => e.toString()).toSet();
        final isLocality = typeSet.contains('locality') ||
            typeSet.contains('administrative_area_level_2') ||
            typeSet.contains('sublocality') ||
            typeSet.contains('sublocality_level_1');
        final isState = typeSet.contains('administrative_area_level_1');
        if (isLocality || isState) {
          addTerm((comp['long_name'] ?? '').toString());
          addTerm((comp['short_name'] ?? '').toString());
        }
      }
    }

    final formatted = (first['formatted_address'] ?? '').toString();
    for (final part in formatted.split(',')) {
      addTerm(part);
    }

    return AreaGeoBias(
      lat: lat,
      lng: lng,
      matchTerms: terms.toList(growable: false),
    );
  } catch (_) {
    return null;
  }
}

/// Returns center lat/lng for a city+state using Google Geocoding (via backend).
Future<({double lat, double lng})?> geocodeCityStateCenter({
  required String city,
  required String state,
}) async {
  final bias = await geocodeAreaSearchBias(
    city: city,
    state: state,
  );
  if (bias == null) return null;
  return (lat: bias.lat, lng: bias.lng);
}

String _normPlaceToken(String s) =>
    s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

bool _descriptionContainsTerm(String description, String term) {
  final d = _normPlaceToken(description);
  final t = _normPlaceToken(term);
  if (t.isEmpty) return false;
  if (d.contains(t)) return true;
  if (t.length >= 4) {
    final parts = t.split(RegExp(r'[\s,]+')).where((p) => p.length >= 3);
    return parts.any((p) => d.contains(p));
  }
  return false;
}

/// True when Places [description] is inside selected [city] & [state].
bool placePredictionMatchesCityState({
  required String description,
  required String city,
  required String state,
  AreaGeoBias? bias,
}) {
  final c = city.trim();
  final s = state.trim();
  if (s.isEmpty) return false;

  var stateOk = _descriptionContainsTerm(description, s);
  if (!stateOk && bias != null) {
    stateOk = bias.matchTerms.any(
      (t) => _descriptionContainsTerm(description, t) &&
          (t.toLowerCase().contains(s.toLowerCase()) ||
              s.toLowerCase().contains(t.toLowerCase())),
    );
  }
  if (!stateOk) return false;

  if (c.isEmpty) return true;

  if (_descriptionContainsTerm(description, c)) return true;
  if (bias == null) return false;
  return bias.matchTerms.any((t) {
    final tl = t.trim().toLowerCase();
    if (tl.isEmpty || tl == s.toLowerCase()) return false;
    if (tl == c.toLowerCase()) return true;
    return _descriptionContainsTerm(description, t);
  });
}
