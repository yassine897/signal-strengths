abstract interface class Transport {
  Stream<String> get messages;

  Future<void> sendLine(String line);

  Future<void> close();
}
