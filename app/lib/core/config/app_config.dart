import 'package:shared_preferences/shared_preferences.dart';

/// Compile-time configuration.
///
/// Every value is supplied with `--dart-define` so that no secret is ever
/// committed. The anon key is safe to ship in a client; the service-role key is
/// never used by this app.
class AppConfig {
  const AppConfig._();

  static const _urlKey = 'slide.supabase.url';
  static const _anonKey = 'slide.supabase.anon_key';
  static String _runtimeUrl = '';
  static String _runtimeKey = '';

  static const String environment = String.fromEnvironment(
    'APP_ENV',
    defaultValue: 'development',
  );

  static const String supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const String supabaseAnonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
  );

  /// Google OAuth Web client ID. Android's native Google Sign-In uses this
  /// server client ID; the Android OAuth client itself is registered in Google
  /// Cloud with the app's package name and signing-certificate SHA-1.
  static const String googleWebClientId = String.fromEnvironment(
    'GOOGLE_WEB_CLIENT_ID',
  );

  /// Optional. When set with MAP_PROVIDER=google the map layer uses the Google
  /// Maps raster endpoint; otherwise OpenStreetMap tiles are used. Fare,
  /// dispatch and tracking logic is provider-independent.
  static const String googleMapsApiKey = String.fromEnvironment(
    'GOOGLE_MAPS_API_KEY',
  );

  static const String mapProvider = String.fromEnvironment(
    'MAP_PROVIDER',
    defaultValue: 'osm',
  );

  static const String osmTileUrl = String.fromEnvironment(
    'MAP_TILE_URL',
    defaultValue: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
  );

  static const String mapAttribution = String.fromEnvironment(
    'MAP_TILE_ATTRIBUTION',
    defaultValue: '© OpenStreetMap contributors',
  );

  /// Default map centre: Beitbridge, Zimbabwe.
  static const double defaultLat = -22.2167;
  static const double defaultLng = 30.0000;

  /// Compile-time values win; a runtime override saved from the setup screen is
  /// used for local development and demo builds.
  static String get url =>
      supabaseUrl.trim().isNotEmpty ? supabaseUrl.trim() : _runtimeUrl;

  static String get anonKey =>
      supabaseAnonKey.trim().isNotEmpty ? supabaseAnonKey.trim() : _runtimeKey;

  static bool get isConfigured => url.isNotEmpty && anonKey.isNotEmpty;

  static Future<void> loadOverrides() async {
    final prefs = await SharedPreferences.getInstance();
    _runtimeUrl = prefs.getString(_urlKey) ?? '';
    _runtimeKey = prefs.getString(_anonKey) ?? '';
  }

  static Future<void> saveOverrides({
    required String url,
    required String anonKey,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_urlKey, url.trim());
    await prefs.setString(_anonKey, anonKey.trim());
    _runtimeUrl = url.trim();
    _runtimeKey = anonKey.trim();
  }

  static Future<void> clearOverrides() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_urlKey);
    await prefs.remove(_anonKey);
    _runtimeUrl = '';
    _runtimeKey = '';
  }

  static bool get isProduction => environment == 'production';

  static String get mapTileUrl {
    if (mapProvider == 'google' && googleMapsApiKey.isNotEmpty) {
      return 'https://tile.googleapis.com/v1/2dtiles/{z}/{x}/{y}'
          '?session=session&key=$googleMapsApiKey';
    }
    return osmTileUrl;
  }
}
