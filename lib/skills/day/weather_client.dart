import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/jarvis_channel.dart';
import '../../core/skill.dart';

/// Today's weather, with temperatures in °C.
class Weather {
  const Weather({required this.high, required this.low, this.rainChance});

  final double high;
  final double low;

  /// In percent. Missing for some places.
  final int? rainChance;
}

/// Asks Open-Meteo, which needs no key.
class WeatherClient {
  WeatherClient({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  /// The places with a name like [name], best match first.
  Future<List<City>> search(String name) async {
    final json = await _get(
      Uri.https('geocoding-api.open-meteo.com', '/v1/search', {
        'name': name,
        'count': '10',
        'language': 'en',
      }),
    );
    // Without a match, there are no results at all.
    return [
      for (final place in json['results'] as List? ?? [])
        if (place case {
          'name': final String name,
          'latitude': final num latitude,
          'longitude': final num longitude,
        })
          City(
            name: name,
            region: [?place['admin1'], ?place['country']].join(', '),
            latitude: '$latitude',
            longitude: '$longitude',
          ),
    ];
  }

  Future<Weather> today(City city) async {
    final json = await _get(
      Uri.https('api.open-meteo.com', '/v1/forecast', {
        'latitude': city.latitude,
        'longitude': city.longitude,
        'daily':
            'temperature_2m_max,temperature_2m_min,'
            'precipitation_probability_max',
        'timezone': 'auto',
        'forecast_days': '1',
      }),
    );
    if (json['daily'] case {
      'temperature_2m_max': [final num high, ...],
      'temperature_2m_min': [final num low, ...],
      'precipitation_probability_max': [final num? rainChance, ...],
    }) {
      return Weather(
        high: high.toDouble(),
        low: low.toDouble(),
        rainChance: rainChance?.round(),
      );
    }
    throw const FormatException('Not a forecast');
  }

  Future<Map<String, Object?>> _get(Uri url) async {
    final response = await _client.get(url);
    if (response.statusCode != 200) {
      throw SkillException('The weather service said ${response.statusCode}.');
    }
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, Object?>;
  }
}
