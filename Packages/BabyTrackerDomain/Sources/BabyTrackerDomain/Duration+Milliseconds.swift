extension Duration {
    public var wholeMilliseconds: Int {
        Int((self / .milliseconds(1)).rounded())
    }
}
