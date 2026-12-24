//! A saved server's address as a person reads it.

public import PapoFFI

extension FfiSavedServer {
    /// The address without its scheme. It stands in for the name of a server that has not told it.
    public var shortAddress: String {
        address.firstRange(of: "://").map { String(address[$0.upperBound...]) } ?? address
    }
}
