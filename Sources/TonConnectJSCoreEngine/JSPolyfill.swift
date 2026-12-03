import JavaScriptCore

/// The shared polyfill contract: applies a JS shim to the context before the
/// bundle is evaluated. JSCoreBridge applies them in a fixed order: environment
/// → console → timers → atob/btoa → crypto → AbortController → fetch → EventSource.
public protocol JSPolyfill {
    func apply(to context: JSContext)
}
