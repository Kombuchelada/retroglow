import CoreGraphics
import RetroglowKit
import Testing

/// The color panel, at the size it opens.
private let panel = CGSize(width: 266, height: 425)

@Test func aPanelOpensToTheRightOfTheWindowWithTheirTopsLevel() {
    let screen = CGRect(x: 0, y: 0, width: 2048, height: 1122)
    let window = CGRect(x: 774, y: 405, width: 500, height: 572)
    #expect(Beside.origin(for: panel, beside: window, on: screen) == CGPoint(x: 1286, y: 552))
}

@Test func aPanelWithNoRoomOnTheRightOpensOnTheLeft() {
    let screen = CGRect(x: 0, y: 0, width: 2048, height: 1122)
    let window = CGRect(x: 1500, y: 405, width: 500, height: 572)
    #expect(Beside.origin(for: panel, beside: window, on: screen) == CGPoint(x: 1222, y: 552))

    // A second screen to the left of the main one, where every x is below zero.
    let second = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
    let near = CGRect(x: -600, y: 200, width: 500, height: 572)
    #expect(Beside.origin(for: panel, beside: near, on: second) == CGPoint(x: -878, y: 347))
}

@Test func aPanelStaysOnTheScreenWhole() {
    // No room on either side: over the window, at the edge of the screen.
    let small = CGRect(x: 0, y: 0, width: 800, height: 600)
    let wide = CGRect(x: 150, y: 100, width: 500, height: 572)
    #expect(Beside.origin(for: panel, beside: wide, on: small) == CGPoint(x: 534, y: 175))

    // A window shorter than the panel, low on a screen with the Dock under it.
    let docked = CGRect(x: 0, y: 40, width: 2048, height: 1082)
    let low = CGRect(x: 774, y: 40, width: 500, height: 300)
    #expect(Beside.origin(for: panel, beside: low, on: docked) == CGPoint(x: 1286, y: 40))
}
