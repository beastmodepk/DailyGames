import Foundation
import StoreKit

// MARK: - Pro store (StoreKit 2)

/// The one Pro product: an auto-renewable subscription,
/// created in App Store Connect under the subscription group
/// "Pro". The code lights up the moment that product exists —
/// until then every fetch simply finds nothing and the UI
/// falls back to the printed price ($2.99/year).
enum ProProduct {
    static let id = "com.parthey.dailygames.pro.yearly"
    /// The price copy used whenever the store product can't be
    /// loaded (before the product exists in App Store Connect,
    /// or with no network). Matches the $2.99/year price point
    /// the subscription is created at.
    static let fallbackPriceText = "$2.99/year"
}

/// What the store can say about the Pro product, in the shape
/// the UI needs (the localized price, e.g. "$2.99").
struct ProProductInfo: Equatable {
    let displayPrice: String
}

/// The honest outcomes of a purchase attempt. There is no
/// "success" that isn't backed by a verified transaction and
/// a live entitlement — the UI never fakes one.
enum ProPurchaseOutcome: Equatable {
    case purchased
    case cancelled
    case pending
    case failed(String)
}

/// The store seam. The app runs on `StoreKitProStoreService`;
/// unit tests inject a scripted fake, so the purchase rules
/// (grant on purchase, nothing on cancel, restore finds the
/// entitlement) are pinned without a store connection.
protocol ProStoreServicing: AnyObject {
    /// Fired when the entitlement may have changed outside a
    /// purchase on this device (a transaction arriving via
    /// Transaction.updates — approval of a pending purchase,
    /// a renewal, a revocation).
    var onEntitlementChange: ((Bool) -> Void)? { get set }
    func fetchProduct() async -> ProProductInfo?
    func purchase() async -> ProPurchaseOutcome
    /// AppStore.sync, then a fresh entitlement read — the
    /// Restore Purchases path. Returns the entitlement state.
    func syncAndRefreshEntitlement() async -> Bool
    func currentEntitlement() async -> Bool
    func startListening()
}

/// The real StoreKit 2 service.
final class StoreKitProStoreService: ProStoreServicing {
    var onEntitlementChange: ((Bool) -> Void)?

    private var product: Product?
    private var listenerTask: Task<Void, Never>?

    func fetchProduct() async -> ProProductInfo? {
        guard let loaded = try? await Product.products(for: [ProProduct.id]).first
        else { return nil }
        product = loaded
        return ProProductInfo(displayPrice: loaded.displayPrice)
    }

    func purchase() async -> ProPurchaseOutcome {
        if product == nil { _ = await fetchProduct() }
        guard let product else {
            return .failed("Pro isn't available in the store yet.")
        }
        do {
            switch try await product.purchase() {
            case .success(let verification):
                switch verification {
                case .verified(let transaction):
                    await transaction.finish()
                    return await currentEntitlement() ? .purchased
                        : .failed("The purchase went through but Pro didn't unlock. Try Restore Purchases.")
                case .unverified(_, let error):
                    return .failed("The purchase couldn't be verified. \(error.localizedDescription)")
                }
            case .userCancelled:
                return .cancelled
            case .pending:
                return .pending
            @unknown default:
                return .failed("The purchase didn't complete.")
            }
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    func syncAndRefreshEntitlement() async -> Bool {
        try? await AppStore.sync()
        return await currentEntitlement()
    }

    /// A live entitlement = a verified, unrevoked transaction
    /// for the Pro product in Transaction.currentEntitlements.
    func currentEntitlement() async -> Bool {
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result,
                  transaction.productID == ProProduct.id,
                  transaction.revocationDate == nil
            else { continue }
            return true
        }
        return false
    }

    /// Watches Transaction.updates for the life of the app:
    /// purchases approved after the fact (Ask to Buy), renewals
    /// and revocations all re-derive the entitlement and hand
    /// it to the controller.
    func startListening() {
        guard listenerTask == nil else { return }
        listenerTask = Task.detached { [weak self] in
            for await result in Transaction.updates {
                guard let self else { return }
                if case .verified(let transaction) = result,
                   transaction.productID == ProProduct.id {
                    await transaction.finish()
                }
                let entitled = await self.currentEntitlement()
                self.onEntitlementChange?(entitled)
            }
        }
    }
}

/// The app-facing controller the purchase surfaces observe.
/// One shared instance; the entitlement it derives is cached
/// for `PremiumAccess` (the single source of truth every game
/// reads), so a grant lands everywhere at once.
@MainActor
final class ProStore: ObservableObject {
    static let shared = ProStore()

    @Published private(set) var isPro: Bool
    /// The localized price from the loaded product ("$2.99"),
    /// nil until (and unless) the product loads.
    @Published private(set) var productDisplayPrice: String?
    /// Player-facing note after an attempt: a pending-approval
    /// or error line. Nil after success and after a cancel —
    /// a cancel is silent by design.
    @Published private(set) var note: String?
    @Published private(set) var isBusy = false

    private let service: ProStoreServicing
    private var started = false

    init(service: ProStoreServicing = StoreKitProStoreService()) {
        self.service = service
        self.isPro = PremiumAccess.isProOwned
        service.onEntitlementChange = { [weak self] entitled in
            Task { @MainActor [weak self] in
                self?.applyEntitlement(entitled)
            }
        }
    }

    /// The price every purchase surface prints: the store's
    /// own localized price when the product loaded, the
    /// printed fallback when it can't.
    var priceText: String {
        productDisplayPrice.map { "\($0)/year" } ?? ProProduct.fallbackPriceText
    }

    /// Launch / foreground entry: start the transaction
    /// listener once, load the product, re-derive the
    /// entitlement (renewals and revocations land here).
    func start() {
        if !started {
            started = true
            service.startListening()
        }
        Task {
            await loadProduct()
            await refreshEntitlement()
        }
    }

    func loadProduct() async {
        if let info = await service.fetchProduct() {
            productDisplayPrice = info.displayPrice
        }
    }

    func refreshEntitlement() async {
        applyEntitlement(await service.currentEntitlement())
    }

    /// The Buy buttons' one path. Success is only claimed
    /// after the service confirms a live entitlement.
    func buy() async {
        guard !isBusy else { return }
        isBusy = true
        note = nil
        defer { isBusy = false }
        switch await service.purchase() {
        case .purchased:
            applyEntitlement(true)
        case .cancelled:
            break // Silent: the player changed their mind.
        case .pending:
            note = "Purchase pending approval — Pro unlocks as soon as it's approved."
        case .failed(let message):
            note = "Purchase didn't go through — \(message)"
        }
    }

    /// Restore Purchases (Account): syncs with the store and
    /// re-derives the entitlement; says plainly when there is
    /// nothing to restore.
    func restore() async {
        guard !isBusy else { return }
        isBusy = true
        note = nil
        defer { isBusy = false }
        let entitled = await service.syncAndRefreshEntitlement()
        applyEntitlement(entitled)
        if !entitled {
            note = "No Pro purchase was found to restore."
        }
    }

    /// Writes the entitlement into the cache PremiumAccess
    /// reads and republishes the unified Pro state (legacy
    /// grants included — a store revocation never strips a
    /// legacy grant).
    private func applyEntitlement(_ entitled: Bool) {
        PremiumAccess.setStoreEntitlement(entitled)
        isPro = PremiumAccess.isProOwned
    }
}
