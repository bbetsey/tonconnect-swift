import Combine
import Foundation
import TonConnectCore

/// What the café sells. The raw value names the picture in the asset catalog.
enum Dish: String, CaseIterable, Identifiable {
    case burger, fries, soda, pizza, taco, donut, hotDog, iceCream

    var id: String { rawValue }

    var name: String {
        switch self {
        case .burger: return "Burger"
        case .fries: return "Fries"
        case .soda: return "Soda"
        case .pizza: return "Pizza"
        case .taco: return "Taco"
        case .donut: return "Donut"
        case .hotDog: return "Hot dog"
        case .iceCream: return "Ice cream"
        }
    }

    /// In nanotons: money is counted in whole units, never in a binary float.
    var price: Int64 {
        switch self {
        case .burger, .pizza: return 30_000_000
        case .taco, .hotDog: return 20_000_000
        case .fries, .soda, .donut, .iceCream: return 10_000_000
        }
    }
}

/// The café's own state, kept out of the views: the cart, the orders, and the
/// payment running now. This is the part of the demo that shows an app's model
/// consuming the package: it calls `sendTransaction`, reads the wallet's
/// answer, and follows the operation sheet's Retry on `operationResults`. In
/// memory only.
///
/// An order here means the wallet signed the payment and returned the message
/// (its BOC) — not that the payment happened: the message can still fail
/// on-chain. A real café sends the BOC to its backend, which finds the
/// transaction on-chain and only then starts cooking.
@MainActor
final class CafeModel: ObservableObject {
    struct Line: Identifiable, Equatable {
        let dish: Dish
        let quantity: Int
        var id: Dish.ID { dish.id }
        var total: Int64 { dish.price * Int64(quantity) }
    }

    struct Order: Identifiable {
        let number: Int
        let lines: [Line]
        /// The address that paid, user-friendly.
        let payer: String
        /// The BOC of the signed message, as the wallet returned it.
        let boc: String
        var id: Int { number }
        var total: Int64 { lines.reduce(0) { $0 + $1.total } }
    }

    /// What a payment is for, fixed when the request is sent.
    private struct Checkout {
        let lines: [Line]
        let payer: String
    }

    /// How long the wallet may sign and send a payment, in seconds.
    private nonisolated static let paymentLifetime = 300
    /// How long the café waits for the answer: a little longer than the payment
    /// lives, so a wallet closed without an answer does not lock the cart for good.
    private static let paymentTimeout: Duration = .seconds(paymentLifetime + 30)

    @Published private var quantities: [Dish: Int] = [:]
    /// Newest first; cleared when the wallet disconnects. The cart stays: it
    /// does not belong to a wallet.
    @Published private(set) var orders: [Order] = []
    /// A payment is waiting for the wallet, sent by `pay()` or by the sheet's
    /// Retry. The cart is locked and nothing else can be paid for until it ends.
    var isPaying: Bool { checkout != nil || isRetrying }

    /// The payment `pay()` is waiting for.
    @Published private var checkout: Checkout?
    /// The sheet's Retry is paying for `retryCheckout`.
    @Published private var isRetrying = false
    /// What the sheet's Retry would pay for: set while the last request sent
    /// through `tonConnect` is the café's, nil otherwise.
    private var retryCheckout: Checkout?
    private var nextNumber = 42

    private let tonConnect: TonConnect
    private var subscriptions: Set<AnyCancellable> = []

    init(tonConnect: TonConnect) {
        self.tonConnect = tonConnect
        // Results are sent on the main actor before the call that produced them
        // returns, so for the café's own first attempt `checkout` is still set
        // when it arrives here.
        tonConnect.operationResults
            .sink { [weak self] outcome in self?.receive(outcome) }
            .store(in: &subscriptions)
        // Retry starts in the sheet, not here. What shows it is an operation
        // going to pending while a failed payment can be retried and `pay()`
        // is not the one sending.
        tonConnect.$operation
            .sink { [weak self] operation in
                guard let self, case .pending = operation,
                      self.checkout == nil, self.retryCheckout != nil else { return }
                self.isRetrying = true
            }
            .store(in: &subscriptions)
        tonConnect.$state
            .map { $0.account == nil }
            .removeDuplicates()
            .sink { [weak self] disconnected in
                guard disconnected else { return }
                self?.orders = []
                self?.retryCheckout = nil
                self?.isRetrying = false
            }
            .store(in: &subscriptions)
    }

    // MARK: - The cart

    var cart: [Line] {
        Dish.allCases.compactMap { dish in
            quantities[dish].map { Line(dish: dish, quantity: $0) }
        }
    }

    var cartCount: Int { cart.reduce(0) { $0 + $1.quantity } }
    var cartTotal: Int64 { cart.reduce(0) { $0 + $1.total } }

    func quantity(of dish: Dish) -> Int { quantities[dish] ?? 0 }

    func add(_ dish: Dish) {
        guard !isPaying else { return }
        quantities[dish, default: 0] += 1
    }

    func remove(_ dish: Dish) {
        guard !isPaying, let quantity = quantities[dish] else { return }
        quantities[dish] = quantity > 1 ? quantity - 1 : nil
    }

    // MARK: - Paying

    /// Pays for the whole cart with one transfer and waits for the wallet. A
    /// decline or a failure leaves the cart as it was; the operation sheet
    /// tells the user why.
    func pay() async {
        let lines = cart
        guard !isPaying, !lines.isEmpty,
              let account = tonConnect.account,
              // sent to your own address, so a live run costs only the network fee
              let address = account.userFriendlyAddress() else { return }
        let network = account.network   // from the session, never hard-coded
        let amount = String(cartTotal)
        let checkout = Checkout(lines: lines, payer: address)
        self.checkout = checkout
        defer { self.checkout = nil }
        do {
            // The closure overload, because validUntil expires: a Retry can
            // land minutes later and must carry a fresh deadline.
            let response = try await tonConnect.sendTransaction(timeout: Self.paymentTimeout) {
                SendTransactionPayload(
                    validUntil: Int(Date().timeIntervalSince1970) + Self.paymentLifetime,
                    network: network,
                    from: nil,
                    messages: [SendTransactionPayload.Message(
                        address: address,
                        amount: amount,
                        payload: nil,
                        stateInit: nil)]
                )
            }
            record(response, for: checkout)
        } catch {
            // A lost connection or a timeout. The sheet offers Retry; its
            // outcome does not come back here but arrives in `receive`.
        }
    }

    /// Every finished attempt, the Playground's included. A first attempt
    /// decides what a later Retry repeats; a retry's outcome only reaches the
    /// app here, because the call it repeats has already thrown.
    private func receive(_ outcome: OperationResult) {
        isRetrying = false
        guard outcome.isRetry else {
            retryCheckout = checkout   // nil when the request was not the café's
            return
        }
        guard let checkout = retryCheckout, case .success(let response) = outcome.result else { return }
        record(response, for: checkout)
    }

    /// A wallet's refusal arrives as `WalletResponse.error`, not as a thrown
    /// error, and leaves the cart to be paid for again.
    private func record(_ response: WalletResponse, for checkout: Checkout) {
        guard case .success(let boc, _) = response else { return }
        orders.insert(Order(number: nextNumber, lines: checkout.lines, payer: checkout.payer, boc: boc), at: 0)
        nextNumber += 1
        quantities = [:]
        retryCheckout = nil
    }
}
