import 'format.dart';

/// The change in volume between two sessions. [percent] is null when the older
/// one moved nothing, so there is nothing to take a share of.
({double kg, int? percent}) volumeChange(double older, double newer) {
  final kg = roundKg(newer - older);
  return (kg: kg, percent: older == 0 ? null : (kg / older * 100).round());
}

/// How long each volume bar is, the larger one being 1.
({double older, double newer}) volumeBars(double older, double newer) {
  final most = older > newer ? older : newer;
  if (most <= 0) return (older: 0, newer: 0);
  return (older: older / most, newer: newer / most);
}
