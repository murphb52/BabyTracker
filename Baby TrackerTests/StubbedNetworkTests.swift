import Testing

/// `StubbedURLProtocol` keeps its queue in shared state, and `.serialized`
/// only reaches the suites nested inside, so every suite using it goes here.
@Suite(.serialized)
enum StubbedNetworkTests {}
