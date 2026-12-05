import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../config/app_config.dart';
import '../theme/app_colors.dart';

class MapMarkerSpec {
  const MapMarkerSpec({
    required this.point,
    required this.child,
    this.width = 44,
    this.height = 44,
    this.alignment = Alignment.center,
  });

  final LatLng point;
  final Widget child;
  final double width;
  final double height;
  final Alignment alignment;
}

/// Provider-agnostic map surface. OpenStreetMap tiles are used by default;
/// setting MAP_PROVIDER=google plus GOOGLE_MAPS_API_KEY switches the raster
/// source without touching any screen code.
class SlideMap extends StatefulWidget {
  const SlideMap({
    super.key,
    required this.centre,
    this.zoom = 14.5,
    this.markers = const [],
    this.route = const [],
    this.onTap,
    this.interactive = true,
    this.padding = const EdgeInsets.all(3),
    this.rounded = 24,
    this.height,
  });

  final LatLng centre;
  final double zoom;
  final List<MapMarkerSpec> markers;
  final List<LatLng> route;
  final ValueChanged<LatLng>? onTap;
  final bool interactive;
  final EdgeInsets padding;
  final double rounded;
  final double? height;

  @override
  State<SlideMap> createState() => _SlideMapState();
}

class _SlideMapState extends State<SlideMap> {
  final MapController _controller = MapController();
  bool _ready = false;

  @override
  void didUpdateWidget(covariant SlideMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_ready &&
        (oldWidget.centre.latitude != widget.centre.latitude ||
            oldWidget.centre.longitude != widget.centre.longitude)) {
      _controller.move(widget.centre, _controller.camera.zoom);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: widget.height,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(widget.rounded),
        child: Stack(
          children: [
            Positioned.fill(
              child: FlutterMap(
                mapController: _controller,
                options: MapOptions(
                  initialCenter: widget.centre,
                  initialZoom: widget.zoom,
                  backgroundColor: AppColors.surface,
                  onMapReady: () => _ready = true,
                  onTap: widget.onTap == null
                      ? null
                      : (_, point) => widget.onTap!(point),
                  interactionOptions: InteractionOptions(
                    flags: widget.interactive
                        ? InteractiveFlag.all & ~InteractiveFlag.rotate
                        : InteractiveFlag.none,
                  ),
                ),
                children: [
                  TileLayer(
                    urlTemplate: AppConfig.mapTileUrl,
                    userAgentPackageName: 'com.slide.slide',
                    tileDisplay: const TileDisplay.fadeIn(),
                  ),
                  if (widget.route.length > 1)
                    PolylineLayer(
                      polylines: [
                        Polyline(
                          points: widget.route,
                          strokeWidth: 4,
                          color: AppColors.lime,
                          borderStrokeWidth: 2,
                          borderColor: AppColors.black.withValues(alpha: 0.6),
                        ),
                      ],
                    ),
                  MarkerLayer(
                    markers: [
                      for (final spec in widget.markers)
                        Marker(
                          point: spec.point,
                          width: spec.width,
                          height: spec.height,
                          alignment: spec.alignment,
                          child: spec.child,
                        ),
                    ],
                  ),
                  if (widget.interactive)
                    Align(
                      alignment: Alignment.bottomLeft,
                      child: Padding(
                        padding: const EdgeInsets.only(left: 6, bottom: 4),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.black.withValues(alpha: 0.6),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            AppConfig.mapAttribution,
                            style: const TextStyle(
                              fontSize: 9,
                              color: AppColors.textMuted,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            IgnorePointer(
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(widget.rounded),
                  border: Border.all(color: AppColors.border),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class PickupPin extends StatelessWidget {
  const PickupPin({super.key});

  @override
  Widget build(BuildContext context) {
    return const _Pin(
      color: AppColors.lime,
      icon: Icons.my_location,
      label: 'Pickup',
    );
  }
}

class DropoffPin extends StatelessWidget {
  const DropoffPin({super.key});

  @override
  Widget build(BuildContext context) {
    return const _Pin(
      color: AppColors.white,
      icon: Icons.place,
      label: 'Drop-off',
      dark: true,
    );
  }
}

class DriverPin extends StatelessWidget {
  const DriverPin({super.key, this.heading});

  final double? heading;

  @override
  Widget build(BuildContext context) {
    return Transform.rotate(
      angle: (heading ?? 0) * 3.1415926 / 180,
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.black,
          shape: BoxShape.circle,
          border: Border.all(color: AppColors.lime, width: 2),
          boxShadow: [
            BoxShadow(
              color: AppColors.lime.withValues(alpha: 0.35),
              blurRadius: 12,
            ),
          ],
        ),
        child: const Icon(Icons.navigation, color: AppColors.lime, size: 20),
      ),
    );
  }
}

class _Pin extends StatelessWidget {
  const _Pin({
    required this.color,
    required this.icon,
    required this.label,
    this.dark = false,
  });

  final Color color;
  final IconData icon;
  final String label;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: AppColors.black.withValues(alpha: 0.85),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: AppColors.border),
          ),
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 9,
              fontWeight: FontWeight.w700,
              color: AppColors.white,
            ),
          ),
        ),
        const SizedBox(height: 3),
        Container(
          width: 26,
          height: 26,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            border: Border.all(color: AppColors.black, width: 2),
          ),
          child: Icon(icon, size: 14, color: AppColors.black),
        ),
      ],
    );
  }
}
