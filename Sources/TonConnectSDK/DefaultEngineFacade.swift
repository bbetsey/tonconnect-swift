import TonConnectCore
import TonConnectNativeEngine

#if canImport(UIKit)
extension TonConnect {
    /// Convenience constructor: builds the default (Native) engine internally so the
    /// consumer never imports TonConnectNativeEngine. Marked `throws` for API
    /// stability; it does not currently throw.
    public convenience init(
        manifestUrl: String,
        storage: any TonConnectStorage = KeychainStorage()
    ) throws {
        let engine = NativeEngine(
            manifestUrl: manifestUrl,
            storage: storage,
            opener: SystemWalletOpener(),
            returnStrategy: .back
        )
        self.init(engine: engine, returnStrategy: .back)
    }
}
#endif
