/// Compile-time application configuration.
///
/// Supabase's public client key is embedded by the build pipeline. Never put
/// the service-role key in this application.
class AppConfig {
  const AppConfig._();

  static const String environment =
      String.fromEnvironment('APP_ENV', defaultValue: 'development');

  /// Compile-time canonical web host including any subpath. Existing GitHub
  /// Pages and native policy links retain their prior URL by default. A new
  /// host must be explicitly allowed in Supabase Auth before OAuth/reset tests.
  static const String webBaseUrl = String.fromEnvironment(
    'WEB_BASE_URL',
    defaultValue: 'https://mobp255-hue.github.io/SLIDER03/',
  );

  static Uri webUrl(String path) {
    final base = webBaseUrl.endsWith('/') ? webBaseUrl : '$webBaseUrl/';
    return Uri.parse(base)
        .resolve(path.startsWith('/') ? path.substring(1) : path);
  }

  static const String supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const String supabaseAnonKey =
      String.fromEnvironment('SUPABASE_ANON_KEY');

  /// Web OAuth client ID used as the server client ID for native Android Google Sign-In.
  static const String googleWebClientId =
      String.fromEnvironment('GOOGLE_WEB_CLIENT_ID');

  /// Optional. When set with MAP_PROVIDER=google the map layer uses the Google
  /// Maps raster endpoint; otherwise OpenStreetMap tiles are used.
  static const String googleMapsApiKey =
      String.fromEnvironment('GOOGLE_MAPS_API_KEY');

  static const String mapProvider =
      String.fromEnvironment('MAP_PROVIDER', defaultValue: 'osm');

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

  static String get url => supabaseUrl.trim();
  static String get anonKey => supabaseAnonKey.trim();

  /// A missing/invalid build configuration is a release/build error, never a
  /// reason to ask a rider or driver to configure backend credentials.
  static bool get isConfigured =>
      url.startsWith('https://') &&
      url.contains('.supabase.') &&
      anonKey.isNotEmpty;

  static bool get isProduction => environment == 'production';

  static String get mapTileUrl {
    if (mapProvider == 'google' && googleMapsApiKey.isNotEmpty) {
      return 'https://tile.googleapis.com/v1/2dtiles/{z}/{x}/{y}'
          '?session=session&key=$googleMapsApiKey';
    }
    return osmTileUrl;
  }
}
