abstract interface class DeviceIdentityService {
  String get platform;

  Future<String> publicKey();

  Future<String> signChallenge(String challenge);
}
