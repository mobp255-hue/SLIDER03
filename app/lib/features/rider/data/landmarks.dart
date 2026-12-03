import 'package:latlong2/latlong.dart';

/// Well-known pickup and drop-off points in the launch market. These are
/// curated map pins, not a geocoding service: a Google Places / geocoding key is
/// required for free-text address search and is documented in DEPLOYMENT.md.
class Landmark {
  const Landmark(this.label, this.point, {this.kind = 'place'});

  final String label;
  final LatLng point;
  final String kind;
}

const beitbridgeLandmarks = <Landmark>[
  Landmark('Beitbridge Border Post', LatLng(-22.2183, 30.0110), kind: 'border'),
  Landmark('Town Centre', LatLng(-22.2167, 30.0000)),
  Landmark('Dulivhadzimu', LatLng(-22.2090, 29.9940)),
  Landmark('Lutumba', LatLng(-22.1970, 29.9730)),
  Landmark('Beitbridge Hospital', LatLng(-22.2128, 29.9915)),
  Landmark('Sithembeni', LatLng(-22.2035, 30.0055)),
  Landmark('Tshovani', LatLng(-22.2225, 29.9880)),
  Landmark('Beitbridge Bus Terminus', LatLng(-22.2150, 30.0025)),
];

Landmark? landmarkForLabel(String? label) {
  if (label == null) return null;
  for (final landmark in beitbridgeLandmarks) {
    if (landmark.label == label) return landmark;
  }
  return null;
}
