import CoreGraphics

/// Where a panel that belongs to the window goes: beside it, and on the screen whole.
public enum Beside {
    /// The origin (the bottom-left corner, as AppKit counts) of a panel of `size` that
    /// belongs to `window`, on a screen whose usable area is `screen`. To the right of the
    /// window with their tops level; to the left when the right has no room for it; and
    /// moved by as little as it takes to be on the screen whole when neither side has.
    public static func origin(for size: CGSize, beside window: CGRect, on screen: CGRect, gap: CGFloat = 12) -> CGPoint {
        let right = window.maxX + gap
        let left = window.minX - gap - size.width
        let x: CGFloat
        if right + size.width <= screen.maxX {
            x = right
        } else if left >= screen.minX {
            x = left
        } else {
            // Over the window, on the side with more room.
            x = screen.maxX - window.maxX >= window.minX - screen.minX ? screen.maxX - size.width : screen.minX
        }
        let y = min(max(window.maxY - size.height, screen.minY), screen.maxY - size.height)
        return CGPoint(x: x, y: y)
    }
}
