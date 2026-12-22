/// A file holds more than [limitBytes], packed or unpacked.
class FileTooLarge implements Exception {
  const FileTooLarge();

  /// Anything bigger is no file of places or backup this app wrote, and
  /// reading it could run a phone out of memory.
  static const int limitBytes = 20 * 1024 * 1024;
}
