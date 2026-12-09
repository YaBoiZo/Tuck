import Foundation
import ObjectiveC

/// Hides menu bar items through macOS 27's own menu bar allowlist
/// (MenuBarClientCore's assessment-mode assertion). While an assertion is
/// active, MenuBarAgent draws only the apps and Apple items it allows, so
/// anything new stays hidden by default. Releasing it (or Tuck quitting)
/// brings everything back, so a crash can never strand an item.
final class MenuBarHider {
    static let isAvailable: Bool = {
        dlopen("/System/Library/PrivateFrameworks/MenuBarClientCore.framework/MenuBarClientCore", RTLD_NOW)
        return NSClassFromString("MBAssessmentModeAssertion") != nil
            && NSClassFromString("MBAssessmentModeConfiguration") != nil
    }()

    private var assertion: NSObject?
    private(set) var isHiding = false
    var onResult: ((Error?) -> Void)?

    /// Shows only these apps and Apple items; everything else is hidden.
    func hideAllExcept(bundleIDs: [String], systemItems: [Int]) {
        guard Self.isAvailable else { return }
        let old = assertion
        let new = Self.makeAssertion()
        assertion = new
        isHiding = true
        let config = Self.makeConfig(systemItems: systemItems, bundleIDs: bundleIDs)
        Self.activate(new, config) { [weak self] error in
            DispatchQueue.main.async {
                // Drop the previous one only once the new one holds, so nothing flashes.
                Self.invalidate(old)
                self?.onResult?(error)
            }
        }
    }

    /// Shows every item.
    func showAll() {
        Self.invalidate(assertion)
        assertion = nil
        isHiding = false
    }

    // MARK: - Objective-C plumbing

    private static func makeAssertion() -> NSObject {
        let cls = NSClassFromString("MBAssessmentModeAssertion") as! NSObject.Type
        return cls.init()
    }

    private static func makeConfig(systemItems: [Int], bundleIDs: [String]) -> AnyObject {
        let cls = NSClassFromString("MBAssessmentModeConfiguration") as! NSObject.Type
        let raw = cls.perform(NSSelectorFromString("alloc")).takeUnretainedValue()
        typealias InitFn = @convention(c) (AnyObject, Selector, NSArray, NSArray) -> Unmanaged<AnyObject>
        let sel = NSSelectorFromString("initWithAllowedSystemItems:allowedBundleIdentifiers:")
        let fn = unsafeBitCast(class_getMethodImplementation(cls, sel)!, to: InitFn.self)
        let items = systemItems.map { NSNumber(value: $0) } as NSArray
        return fn(raw, sel, items, bundleIDs as NSArray).takeRetainedValue()
    }

    private static func activate(_ a: NSObject, _ config: AnyObject, _ done: @escaping (Error?) -> Void) {
        typealias ActFn = @convention(c) (AnyObject, Selector, AnyObject, @escaping @convention(block) (NSError?) -> Void) -> Void
        let sel = NSSelectorFromString("activateWithConfiguration:completionHandler:")
        let fn = unsafeBitCast(class_getMethodImplementation(type(of: a), sel)!, to: ActFn.self)
        fn(a, sel, config) { done($0) }
    }

    private static func invalidate(_ a: NSObject?) {
        guard let a else { return }
        a.perform(NSSelectorFromString("invalidate"))
    }
}
