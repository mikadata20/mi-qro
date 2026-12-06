import 'dart:math' as math;

/// Offline astronomical and spherical trigonometry utilities for exact Qibla
/// direction, distance to Masjidil Haram, live solar azimuth (Rasydul Qiblat
/// reference), and wrap-around-safe compass heading smoothing.
class QiblaMath {
  QiblaMath._();

  static const double kaabaLat = 21.422487;
  static const double kaabaLng = 39.826206;
  static const double _earthRadiusKm = 6371.0088;

  static double _degToRad(double deg) => deg * (math.pi / 180.0);
  static double _radToDeg(double rad) => rad * (180.0 / math.pi);

  /// Normalizes any angle in degrees to `[0, 360)`.
  static double normalizeDeg(double deg) {
    final res = deg % 360.0;
    return res < 0 ? res + 360.0 : res;
  }

  /// Spherical great-circle initial bearing from `(lat, lng)` to the Ka'bah
  /// in `[0, 360)` degrees clockwise from True North.
  static double bearingDeg(double lat, double lng) {
    final double phi1 = _degToRad(lat);
    final double phi2 = _degToRad(kaabaLat);
    final double dLambda = _degToRad(kaabaLng - lng);

    final double y = math.sin(dLambda) * math.cos(phi2);
    final double x = math.cos(phi1) * math.sin(phi2) -
        math.sin(phi1) * math.cos(phi2) * math.cos(dLambda);
    if (y == 0.0 && x == 0.0) return 0.0;
    return normalizeDeg(_radToDeg(math.atan2(y, x)));
  }

  /// Haversine great-circle distance from `(lat, lng)` to the Ka'bah in km.
  static double distanceKm(double lat, double lng) {
    final double phi1 = _degToRad(lat);
    final double phi2 = _degToRad(kaabaLat);
    final double dPhi = _degToRad(kaabaLat - lat);
    final double dLambda = _degToRad(kaabaLng - lng);

    final double sinHalfPhi = math.sin(dPhi / 2.0);
    final double sinHalfLambda = math.sin(dLambda / 2.0);
    final double a = (sinHalfPhi * sinHalfPhi) +
        math.cos(phi1) * math.cos(phi2) * (sinHalfLambda * sinHalfLambda);
    final double c = 2.0 * math.atan2(math.sqrt(a), math.sqrt(1.0 - a));
    return _earthRadiusKm * c;
  }

  /// Signed shortest angular turn from [fromDeg] to [toDeg] in `(-180, +180]`.
  /// Positive means turn clockwise (right); negative means turn counter-clockwise (left).
  static double shortestAngleDelta(double fromDeg, double toDeg) {
    double diff = (normalizeDeg(toDeg) - normalizeDeg(fromDeg)) % 360.0;
    if (diff > 180.0) diff -= 360.0;
    if (diff <= -180.0) diff += 360.0;
    return diff;
  }

  /// True when [headingDeg] aligns with [qiblaDeg] within [toleranceDeg].
  static bool isAlignedToQibla(
    double headingDeg,
    double qiblaDeg, {
    double toleranceDeg = 3.5,
  }) {
    return shortestAngleDelta(headingDeg, qiblaDeg).abs() <= toleranceDeg;
  }

  /// Localized 8-point cardinal compass label (`Utara..Barat Laut` or `N..NW`).
  static String cardinalDirection(double deg, {required bool isId}) {
    final int idx = ((normalizeDeg(deg) + 22.5) ~/ 45) % 8;
    const idLabels = [
      'Utara',
      'Timur Laut',
      'Timur',
      'Tenggara',
      'Selatan',
      'Barat Daya',
      'Barat',
      'Barat Laut',
    ];
    const enLabels = ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW'];
    return isId ? idLabels[idx] : enLabels[idx];
  }

  /// Compact 1-2 letter cardinal abbreviation (`U, TL, T, TG, S, BD, B, BL`).
  static String cardinalShort(double deg, {required bool isId}) {
    final int idx = ((normalizeDeg(deg) + 22.5) ~/ 45) % 8;
    const idShort = ['U', 'TL', 'T', 'TG', 'S', 'BD', 'B', 'BL'];
    const enShort = ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW'];
    return isId ? idShort[idx] : enShort[idx];
  }

  /// Astronomical solar azimuth & elevation at `(lat, lng)` for [utcNow].
  /// Used to plot the real-time Sun Reference marker on the Qibla dial so users
  /// can verify Qibla even near magnetic interference or without a magnetometer.
  static ({double azimuthDeg, double elevationDeg}) solarAzimuthAndElevation(
    double lat,
    double lng,
    DateTime utcNow,
  ) {
    final DateTime utc = utcNow.isUtc ? utcNow : utcNow.toUtc();
    final double utHours = utc.hour + (utc.minute / 60.0) + (utc.second / 3600.0);

    int y = utc.year;
    int m = utc.month;
    if (m <= 2) {
      y -= 1;
      m += 12;
    }
    final int a = y ~/ 100;
    final int b = 2 - a + (a ~/ 4);
    final double jd = (365.25 * (y + 4716)).floorToDouble() +
        (30.6001 * (m + 1)).floorToDouble() +
        utc.day +
        (utHours / 24.0) +
        b -
        1524.5;

    final double d = jd - 2451545.0;
    final double g = _degToRad(normalizeDeg(357.529 + 0.98560028 * d));
    final double q = normalizeDeg(280.459 + 0.98564736 * d);
    final double l = _degToRad(
      normalizeDeg(q + 1.915 * math.sin(g) + 0.020 * math.sin(2.0 * g)),
    );
    final double e = _degToRad(23.439 - 0.00000036 * d);

    final double sinDecl = math.sin(e) * math.sin(l);
    final double decl = math.asin(sinDecl.clamp(-1.0, 1.0));

    final double raDeg = normalizeDeg(
      _radToDeg(math.atan2(math.cos(e) * math.sin(l), math.cos(l))),
    );
    final double gmstDeg = normalizeDeg(280.46061837 + 360.98564736629 * d);
    final double lmstDeg = normalizeDeg(gmstDeg + lng);
    final double hourAngleRad = _degToRad(shortestAngleDelta(raDeg, lmstDeg));

    final double latRad = _degToRad(lat);
    final double sinAlt = math.sin(latRad) * math.sin(decl) +
        math.cos(latRad) * math.cos(decl) * math.cos(hourAngleRad);
    final double altRad = math.asin(sinAlt.clamp(-1.0, 1.0));
    final double cosAlt = math.cos(altRad).abs() < 1e-6 ? 1e-6 : math.cos(altRad);

    final double sinAz = -math.cos(decl) * math.sin(hourAngleRad) / cosAlt;
    final double cosAz =
        (math.sin(decl) - math.sin(latRad) * sinAlt) /
            ((math.cos(latRad).abs() < 1e-6 ? 1e-6 : math.cos(latRad)) * cosAlt);

    final double azDeg = normalizeDeg(_radToDeg(math.atan2(sinAz, cosAz)));
    final double elDeg = _radToDeg(altRad);
    return (azimuthDeg: azDeg, elevationDeg: elDeg);
  }
}

/// Circular EMA vector smoother (`sin`/`cos` blending) so compass readings never
/// jump across the `359° ↔ 0°` wrap-around boundary.
class QiblaHeadingSmoother {
  QiblaHeadingSmoother({this.alpha = 0.22});

  final double alpha;
  double? _sinAvg;
  double? _cosAvg;

  double push(double rawHeadingDeg) {
    final double rad = QiblaMath.normalizeDeg(rawHeadingDeg) * (math.pi / 180.0);
    final double s = math.sin(rad);
    final double c = math.cos(rad);
    if (_sinAvg == null || _cosAvg == null) {
      _sinAvg = s;
      _cosAvg = c;
    } else {
      _sinAvg = (1.0 - alpha) * _sinAvg! + alpha * s;
      _cosAvg = (1.0 - alpha) * _cosAvg! + alpha * c;
    }
    return QiblaMath.normalizeDeg(
      math.atan2(_sinAvg!, _cosAvg!) * (180.0 / math.pi),
    );
  }

  void reset() {
    _sinAvg = null;
    _cosAvg = null;
  }
}
