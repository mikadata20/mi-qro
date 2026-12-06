/// Non-web stub for Qibla compass and browser geolocation interop.
bool isWebCompassSupported() => false;

bool needsWebCompassPermission() => false;

Future<bool> requestWebCompassPermission() async => false;

Stream<({double heading, double pitch, double roll, int accuracy})>
    watchWebCompass() => const Stream.empty();

Future<({double lat, double lng})?> requestWebGpsCoordinates() async => null;
