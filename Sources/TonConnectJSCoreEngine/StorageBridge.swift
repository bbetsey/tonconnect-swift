import Foundation
import JavaScriptCore
import TonConnectCore

/// The IStorage (JS) ↔ TonConnectStorage (Swift) bridge. PromiseAdapter's reverse
/// direction: JS calls __nativeStorage*, receives a JS Promise whose body runs
/// async Swift and resolves. Keys pass verbatim — the SDK owns the names
/// (ton-connect-storage_*) and session assembly; SessionKey.make is not applied.
/// With KeychainStorage the session is kept in the Keychain.
public final class StorageBridge {
    private let storage: any TonConnectStorage
    private unowned let bridge: JSCoreBridge // the bridge outlives this object — unowned, no cycle

    public init(storage: any TonConnectStorage, bridge: JSCoreBridge) {
        self.storage = storage
        self.bridge = bridge
    }

    /// Installs __nativeStorageGet/Set/Remove. Called by the engine before
    /// __tcCreateEngine (the glue expects them to exist), on the JS queue
    /// (perform). The blocks capture only storage and a weak bridge, so
    /// StorageBridge may die after install and the functions keep working.
    ///
    /// Weak, because the blocks live in the JSContext and the bridge owns the
    /// context: a strong capture would form the cycle bridge → context → block
    /// → bridge. A call that finds the bridge gone answers `undefined`.
    public func install(into context: JSContext) {
        let storage = self.storage
        weak var bridge = self.bridge

        let get: @convention(block) (String) -> JSValue = { key in
            guard let ctx = JSContext.current() else { fatalError("__nativeStorageGet outside JSContext") }
            guard let bridge else { return JSValue(undefinedIn: ctx) }
            return Self.makePromise(in: ctx, bridge: bridge) { resolve, reject in
                Task {
                    do { resolve(try await storage.get(key)) } // the key verbatim
                    catch { reject(String(describing: error)) }
                }
            }
        }
        let set: @convention(block) (String, String) -> JSValue = { key, value in
            guard let ctx = JSContext.current() else { fatalError("__nativeStorageSet outside JSContext") }
            guard let bridge else { return JSValue(undefinedIn: ctx) }
            return Self.makePromise(in: ctx, bridge: bridge) { resolve, reject in
                Task {
                    do { try await storage.set(value, forKey: key); resolve(nil) }
                    catch { reject(String(describing: error)) }
                }
            }
        }
        let remove: @convention(block) (String) -> JSValue = { key in
            guard let ctx = JSContext.current() else { fatalError("__nativeStorageRemove outside JSContext") }
            guard let bridge else { return JSValue(undefinedIn: ctx) }
            return Self.makePromise(in: ctx, bridge: bridge) { resolve, reject in
                Task {
                    do { try await storage.remove(key); resolve(nil) }
                    catch { reject(String(describing: error)) }
                }
            }
        }
        context.setObject(get, forKeyedSubscript: "__nativeStorageGet" as NSString)
        context.setObject(set, forKeyedSubscript: "__nativeStorageSet" as NSString)
        context.setObject(remove, forKeyedSubscript: "__nativeStorageRemove" as NSString)
    }

    /// Builds a JS Promise; the body receives Swift resolvers that hop onto the JS
    /// queue (bridge.enqueue) and touch JSValue only there. The do/catch
    /// branches are mutually exclusive → resolve exactly once. nil → JS null (inside the queue).
    private static func makePromise(
        in context: JSContext,
        bridge: JSCoreBridge,
        _ body: (_ resolve: @escaping @Sendable (String?) -> Void,
                 _ reject: @escaping @Sendable (String) -> Void) -> Void
    ) -> JSValue {
        var resolveFn: JSValue?
        var rejectFn: JSValue?
        let promise = JSValue(newPromiseIn: context) { res, rej in
            resolveFn = res
            rejectFn = rej
        }!
        // The resolvers are held as strong JSValues: nothing in JS references a
        // promise's own resolve/reject functions, so a JSManagedValue (only
        // conditionally retained) could be collected and the promise would never
        // settle. These closures live in a Swift Task and are never handed to JS,
        // so a strong JSValue forms no cycle.
        let resolvers = Resolvers(bridge: bridge, resolve: resolveFn, reject: rejectFn)
        body(
            { value in resolvers.resolve(value) },
            { message in resolvers.reject(message) }
        )
        return promise
    }

    /// The two resolvers and the bridge that hops them onto the JS queue, in one
    /// box. The Swift side calls resolve/reject from inside a Task, so the closures
    /// handed to `body` must be @Sendable — and neither JSValue nor JSCoreBridge
    /// is. `@unchecked` because every touch of the JSValues happens inside
    /// bridge.enqueue, on the JS queue.
    private final class Resolvers: @unchecked Sendable {
        private let bridge: JSCoreBridge
        private let resolveFn: JSValue?
        private let rejectFn: JSValue?

        init(bridge: JSCoreBridge, resolve: JSValue?, reject: JSValue?) {
            self.bridge = bridge
            self.resolveFn = resolve
            self.rejectFn = reject
        }

        func resolve(_ value: String?) {
            bridge.enqueue { [resolveFn] in
                if let value {
                    resolveFn?.call(withArguments: [value])
                } else {
                    resolveFn?.call(withArguments: [NSNull()]) // nil → JS null
                }
            }
        }

        func reject(_ message: String) {
            bridge.enqueue { [rejectFn] in
                guard let ctx = rejectFn?.context,
                      let error = JSValue(newErrorFromMessage: message, in: ctx) else { return }
                rejectFn?.call(withArguments: [error])
            }
        }
    }
}
