import 'dart:convert';

import 'package:abonman/core.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

class MatchWeather {
  const MatchWeather({
    required this.temperatureC,
    required this.precipitationProbability,
    required this.weatherCode,
    required this.windSpeedKmh,
    required this.conditionLabel,
    required this.icon,
    required this.isAlert,
    required this.fetchedAt,
  });

  final double temperatureC;
  final int precipitationProbability;
  final int weatherCode;
  final double windSpeedKmh;
  final String conditionLabel;
  final IconData icon;
  final bool isAlert;
  final DateTime fetchedAt;

  String get tempLabel => '${temperatureC.round()}°C';

  String get compactLabel {
    if (precipitationProbability >= 20 || _isRainOrStormCode(weatherCode)) {
      return '$tempLabel · %$precipitationProbability yağmur';
    }
    return '$tempLabel · $conditionLabel';
  }
}

class _WeatherCacheEntry {
  const _WeatherCacheEntry(this.weather, this.cachedAt);
  final MatchWeather? weather;
  final DateTime cachedAt;
}

const _weatherCacheTtl = Duration(minutes: 30);
final Map<String, _WeatherCacheEntry> _weatherCache = {};

bool _isRainOrStormCode(int code) =>
    (code >= 51 && code <= 67) || (code >= 80 && code <= 82) || code >= 95;

({String label, IconData icon, bool alert}) _mapWmoCode(
  int code,
  int precipProb,
  double windKmh,
) {
  if (code == 95 || code == 96 || code == 99) {
    return (
      label: 'Gök gürültülü sağanak',
      icon: LucideIcons.cloudLightning,
      alert: true,
    );
  }
  if ((code >= 71 && code <= 77) || code == 85 || code == 86) {
    return (label: 'Karlı', icon: LucideIcons.snowflake, alert: true);
  }
  if (code >= 80 && code <= 82) {
    return (label: 'Sağanak', icon: LucideIcons.cloudRain, alert: true);
  }
  if (code == 65) {
    return (label: 'Kuvvetli yağmur', icon: LucideIcons.cloudRain, alert: true);
  }
  if (code == 56 || code == 57 || code == 66 || code == 67) {
    return (
      label: 'Dondurucu yağmur',
      icon: LucideIcons.cloudRain,
      alert: true,
    );
  }
  if (code == 61 || code == 63) {
    return (label: 'Hafif yağmur', icon: LucideIcons.cloudRain, alert: true);
  }
  if (code >= 51 && code <= 55) {
    return (label: 'Çiseleme', icon: LucideIcons.cloudRain, alert: true);
  }
  if (windKmh >= 32) {
    return (label: 'Rüzgarlı', icon: LucideIcons.wind, alert: windKmh >= 38);
  }
  if (code == 45 || code == 48) {
    return (label: 'Sisli', icon: LucideIcons.cloud, alert: precipProb >= 50);
  }
  if (code == 3) {
    return (label: 'Bulutlu', icon: LucideIcons.cloud, alert: precipProb >= 50);
  }
  if (code == 1 || code == 2) {
    return (
      label: 'Parçalı bulutlu',
      icon: LucideIcons.cloud,
      alert: precipProb >= 50,
    );
  }
  return (label: 'Açık', icon: LucideIcons.sun, alert: precipProb >= 50);
}

String _hourBucketKey(DateTime trTime) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${trTime.year}-${two(trTime.month)}-${two(trTime.day)}T${two(trTime.hour)}:00';
}

/// Fetches Open-Meteo kickoff forecast with 30-min in-memory cache and silent fallback.
Future<MatchWeather?> fetchKickoffWeather({
  required double? lat,
  required double? lng,
  required DateTime kickoffUtc,
}) async {
  if (lat == null || lng == null) return null;
  final nowUtc = DateTime.now().toUtc();
  final kickoff = kickoffUtc.toUtc();
  if (kickoff.isBefore(nowUtc.subtract(const Duration(hours: 2))) ||
      kickoff.isAfter(nowUtc.add(const Duration(days: 6)))) {
    return null;
  }

  final trKickoff = turkeyTime(kickoff);
  final roundedTr = trKickoff.minute >= 30
      ? DateTime(
          trKickoff.year,
          trKickoff.month,
          trKickoff.day,
          trKickoff.hour,
        ).add(const Duration(hours: 1))
      : DateTime(
          trKickoff.year,
          trKickoff.month,
          trKickoff.day,
          trKickoff.hour,
        );
  final targetKey = _hourBucketKey(roundedTr);
  final cacheKey =
      '${lat.toStringAsFixed(3)}:${lng.toStringAsFixed(3)}:$targetKey';

  final existing = _weatherCache[cacheKey];
  if (existing != null &&
      nowUtc.difference(existing.cachedAt) < _weatherCacheTtl) {
    return existing.weather;
  }

  try {
    final uri = Uri.https('api.open-meteo.com', '/v1/forecast', {
      'latitude': lat.toStringAsFixed(5),
      'longitude': lng.toStringAsFixed(5),
      'hourly': 'temperature_2m,precipitation_probability,weather_code,wind_speed_10m',
      'timezone': 'Europe/Istanbul',
    });
    final res = await http.get(uri).timeout(const Duration(seconds: 6));
    if (res.statusCode != 200) return null;
    final body = jsonDecode(res.body);
    if (body is! Map<String, dynamic>) return null;
    final hourly = body['hourly'];
    if (hourly is! Map<String, dynamic>) return null;
    final times = (hourly['time'] as List?)?.cast<String>();
    final temps = hourly['temperature_2m'] as List?;
    final precips = hourly['precipitation_probability'] as List?;
    final codes = hourly['weather_code'] as List?;
    final winds = hourly['wind_speed_10m'] as List?;
    if (times == null ||
        temps == null ||
        precips == null ||
        codes == null ||
        winds == null ||
        times.isEmpty) {
      return null;
    }

    var idx = times.indexOf(targetKey);
    if (idx < 0) {
      // Fallback to nearest timestamp on the same date if exact hour not present.
      final datePrefix = targetKey.substring(0, 10);
      idx = times.indexWhere((t) => t.startsWith(datePrefix));
      if (idx < 0) return null;
    }
    if (idx >= temps.length ||
        idx >= precips.length ||
        idx >= codes.length ||
        idx >= winds.length) {
      return null;
    }

    final temp = (temps[idx] as num?)?.toDouble();
    final precip = (precips[idx] as num?)?.round() ?? 0;
    final code = (codes[idx] as num?)?.toInt() ?? 0;
    final wind = (winds[idx] as num?)?.toDouble() ?? 0;
    if (temp == null) return null;

    final mapped = _mapWmoCode(code, precip, wind);
    final weather = MatchWeather(
      temperatureC: temp,
      precipitationProbability: precip.clamp(0, 100),
      weatherCode: code,
      windSpeedKmh: wind,
      conditionLabel: mapped.label,
      icon: mapped.icon,
      isAlert: mapped.alert || precip >= 45 || wind >= 35,
      fetchedAt: nowUtc,
    );
    _weatherCache[cacheKey] = _WeatherCacheEntry(weather, nowUtc);
    return weather;
  } catch (_) {
    // Silent graceful fallback when offline or forecast unavailable.
    return null;
  }
}

/// Compact tabular kickoff weather chip (`13°C · %60 yağmur`) with amber tint on rain/storm.
class MatchWeatherChip extends StatefulWidget {
  const MatchWeatherChip({
    super.key,
    required this.lat,
    required this.lng,
    required this.kickoffUtc,
    this.onTap,
  });

  final double? lat;
  final double? lng;
  final DateTime kickoffUtc;
  final VoidCallback? onTap;

  @override
  State<MatchWeatherChip> createState() => _MatchWeatherChipState();
}

class _MatchWeatherChipState extends State<MatchWeatherChip> {
  Future<MatchWeather?>? _future;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(MatchWeatherChip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.lat != widget.lat ||
        oldWidget.lng != widget.lng ||
        oldWidget.kickoffUtc != widget.kickoffUtc) {
      _load();
    }
  }

  void _load() {
    _future = fetchKickoffWeather(
      lat: widget.lat,
      lng: widget.lng,
      kickoffUtc: widget.kickoffUtc,
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<MatchWeather?>(
    future: _future,
    builder: (context, snapshot) {
      final w = snapshot.data;
      if (w == null) return const SizedBox.shrink();
      final c = context.c;
      final fg = w.isAlert ? c.warning : c.secondary;
      final bg = w.isAlert ? c.tint(c.warning) : c.field;
      final borderColor = w.isAlert
          ? c.warning.withValues(alpha: c.dark ? 0.42 : 0.35)
          : c.line;

      final chip = Semantics(
        label: 'Maç saati hava durumu: ${w.compactLabel}',
        button: widget.onTap != null,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: borderColor),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(w.icon, size: 14, color: fg),
              const SizedBox(width: 6),
              Text(
                w.compactLabel,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: w.isAlert ? c.warning : c.ink,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      );

      if (widget.onTap == null) return chip;
      return PressableScale(onTap: widget.onTap, child: chip);
    },
  );
}

/// Alias for [VenueInfoSheet] when opened specifically from a weather chip.
typedef MatchWeatherSheet = VenueInfoSheet;

/// Bottom sheet content displaying venue notes, directions (`maps_url`), and kickoff forecast.
class VenueInfoSheet extends StatefulWidget {
  const VenueInfoSheet({super.key, required this.venue, this.kickoffUtc});

  final Json venue;
  final DateTime? kickoffUtc;

  static Future<void> show(
    BuildContext context, {
    required Json venue,
    DateTime? kickoffUtc,
  }) => sheet<void>(
    context,
    VenueInfoSheet(venue: venue, kickoffUtc: kickoffUtc),
  );

  @override
  State<VenueInfoSheet> createState() => _VenueInfoSheetState();
}

class _VenueInfoSheetState extends State<VenueInfoSheet> {
  Future<MatchWeather?>? _weatherFuture;

  double? get _lat => (widget.venue['latitude'] as num?)?.toDouble();
  double? get _lng => (widget.venue['longitude'] as num?)?.toDouble();

  @override
  void initState() {
    super.initState();
    final kickoff = widget.kickoffUtc;
    if (kickoff != null && _lat != null && _lng != null) {
      _weatherFuture = fetchKickoffWeather(
        lat: _lat,
        lng: _lng,
        kickoffUtc: kickoff,
      );
    }
  }

  Uri? _directionsUri() {
    final raw = (widget.venue['maps_url'] as String?)?.trim();
    if (raw != null && raw.isNotEmpty) {
      final parsed = Uri.tryParse(raw);
      if (parsed != null &&
          (parsed.isScheme('https') || parsed.isScheme('http'))) {
        return parsed;
      }
    }
    if (_lat != null && _lng != null) {
      return Uri.https('www.google.com', '/maps/search/', {
        'api': '1',
        'query': '${_lat!},${_lng!}',
      });
    }
    final address = (widget.venue['address'] as String?)?.trim();
    final name = (widget.venue['name'] as String?)?.trim();
    final query = [
      if (name != null && name.isNotEmpty) name,
      if (address != null && address.isNotEmpty) address,
    ].join(', ');
    if (query.isNotEmpty) {
      return Uri.https('www.google.com', '/maps/search/', {
        'api': '1',
        'query': query,
      });
    }
    return null;
  }

  Future<void> _openMaps() async {
    final uri = _directionsUri();
    if (uri == null) return;
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched && mounted) {
      toast(context, 'Harita uygulaması açılamadı.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final name = (widget.venue['name'] as String?)?.trim();
    final address = (widget.venue['address'] as String?)?.trim();
    final notes = (widget.venue['notes'] as String?)?.trim();
    final directions = _directionsUri();

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: c.field,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: c.line),
              ),
              child: Icon(LucideIcons.mapPin, size: 20, color: c.accent),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name != null && name.isNotEmpty ? name : 'Saha bilgisi',
                    style: const TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (address != null && address.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      address,
                      style: TextStyle(fontSize: 14, color: c.secondary),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
        if (notes != null && notes.isNotEmpty) ...[
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: c.field,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: c.line),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(LucideIcons.info, size: 17, color: c.secondary),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Saha notları',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: c.secondary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(notes, style: const TextStyle(fontSize: 15)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
        if (_weatherFuture != null)
          FutureBuilder<MatchWeather?>(
            future: _weatherFuture,
            builder: (context, snap) {
              final w = snap.data;
              if (w == null) return const SizedBox.shrink();
              final kickoffTr = turkeyTime(widget.kickoffUtc!);
              final hourLabel = DateFormat('HH:mm', 'tr_TR').format(kickoffTr);
              final accent = w.isAlert ? c.warning : c.accent;
              return Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: w.isAlert ? c.tint(c.warning) : c.field,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: w.isAlert
                          ? c.warning.withValues(alpha: 0.4)
                          : c.line,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Icon(w.icon, size: 22, color: accent),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Maç saati tahmini · $hourLabel',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: c.secondary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  w.conditionLabel,
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            w.tempLabel,
                            style: board(
                              32,
                              color: w.isAlert ? c.warning : c.ink,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      const Divider(height: 1),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: _WeatherStat(
                              icon: LucideIcons.cloudRain,
                              label: 'Yağış olasılığı',
                              value: '%${w.precipitationProbability}',
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _WeatherStat(
                              icon: LucideIcons.wind,
                              label: 'Rüzgar',
                              value: '${w.windSpeedKmh.round()} km/sa',
                            ),
                          ),
                        ],
                      ),
                      if (w.isAlert) ...[
                        const SizedBox(height: 10),
                        Text(
                          'Yağış veya sert rüzgar bekleniyor — yağmurluk ve uygun krampon hazırlamayı unutma.',
                          style: TextStyle(
                            fontSize: 13,
                            color: c.warning,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
          ),
        if (directions != null) ...[
          const SizedBox(height: 16),
          ActionButton(
            'Yol tarifi',
            icon: LucideIcons.navigation,
            onPressed: _openMaps,
          ),
        ],
      ],
    );
  }
}

class _WeatherStat extends StatelessWidget {
  const _WeatherStat({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Row(
      children: [
        Icon(icon, size: 15, color: c.secondary),
        const SizedBox(width: 6),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: TextStyle(fontSize: 12, color: c.secondary)),
              Text(
                value,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: c.ink,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
