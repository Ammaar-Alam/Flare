import CoreGraphics
import Testing
@testable import Flare

struct AccessGuideTests {
    private let size = CGSize(width: 340, height: 100)
    private let screen = CGRect(x: 0, y: 0, width: 1512, height: 949)

    @Test func sitsUnderTheList() {
        let origin = AccessGuide.origin(for: size, below: CGRect(x: 400, y: 300, width: 715, height: 600), in: screen)
        #expect(origin == CGPoint(x: 695, y: 190))
    }

    @Test(arguments: [CGRect(x: 400, y: 20, width: 715, height: 900), CGRect(x: 1300, y: 300, width: 715, height: 600), CGRect(x: -600, y: 300, width: 715, height: 600)])
    func staysOnScreen(window: CGRect) {
        let origin = AccessGuide.origin(for: size, below: window, in: screen)
        #expect(screen.contains(CGRect(origin: origin, size: size)))
    }
}
