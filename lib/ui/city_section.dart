import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/jarvis_channel.dart';
import '../skills/day/weather_client.dart';

/// Shows the city for the weather, and opens the search.
class CitySection extends StatelessWidget {
  const CitySection({
    super.key,
    required this.jarvis,
    required this.status,
    required this.open,
  });

  final JarvisChannel jarvis;
  final JarvisStatus status;

  /// Opens another screen, and reloads the status afterwards.
  final Future<void> Function(Widget screen) open;

  @override
  Widget build(BuildContext context) => ListTile(
    title: const Text('City'),
    subtitle: Text(status.city ?? 'Choose one to hear the weather'),
    trailing: const Icon(Icons.chevron_right),
    onTap: () => open(CityScreen(jarvis: jarvis, hasCity: status.city != null)),
  );
}

class CityScreen extends StatefulWidget {
  const CityScreen({
    super.key,
    required this.jarvis,
    required this.hasCity,
    this.weather,
  });

  final JarvisChannel jarvis;
  final bool hasCity;

  /// Only given in tests.
  final WeatherClient? weather;

  @override
  State<CityScreen> createState() => _CityScreenState();
}

class _CityScreenState extends State<CityScreen> {
  late final _weather = widget.weather ?? WeatherClient();
  List<City> _cities = const [];

  /// What is going on, or what went wrong.
  String? _message;

  Future<void> _search(String name) async {
    if (name.trim().isEmpty) return;
    setState(() {
      _cities = const [];
      _message = 'Searching…';
    });
    List<City> cities = const [];
    String? message;
    try {
      cities = await _weather
          .search(name.trim())
          .timeout(const Duration(seconds: 15));
      if (cities.isEmpty) message = 'No city with that name';
    } catch (_) {
      message = "Couldn't search. Check your internet connection.";
    }
    if (!mounted) return;
    setState(() {
      _cities = cities;
      _message = message;
    });
  }

  Future<void> _choose(City? city) async {
    try {
      await widget.jarvis.saveCity(city);
      if (mounted) Navigator.of(context).pop();
    } on PlatformException catch (e) {
      if (mounted) setState(() => _message = e.message ?? e.code);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('City')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        TextField(
          autofocus: true,
          textInputAction: TextInputAction.search,
          decoration: const InputDecoration(
            labelText: 'Search for your city',
            prefixIcon: Icon(Icons.search),
          ),
          onSubmitted: _search,
        ),
        if (_message case final message?) ListTile(title: Text(message)),
        for (final city in _cities)
          ListTile(
            title: Text(city.name),
            subtitle: Text(city.region),
            onTap: () => _choose(city),
          ),
        if (widget.hasCity)
          TextButton(
            onPressed: () => _choose(null),
            child: const Text('Leave out the weather'),
          ),
        const ListTile(
          subtitle: Text(
            'Weather data by Open-Meteo.com (CC BY 4.0). '
            'It gets the position of the city, never yours.',
          ),
        ),
      ],
    ),
  );
}
