import AppKit

public enum ScreenCorner: String, Choice {
    case bottomRight, bottomLeft, topRight, topLeft

    var isLeft: Bool { self == .bottomLeft || self == .topLeft }
    var isBottom: Bool { self == .bottomLeft || self == .bottomRight }

    public var name: String {
        switch self {
        case .bottomRight: return "Bottom right"
        case .bottomLeft: return "Bottom left"
        case .topRight: return "Top right"
        case .topLeft: return "Top left"
        }
    }
}

/// Where the mini timer sits: a corner, and how far in it is from the two edges there.
/// Measuring from a corner keeps it in place when the display changes size.
public struct MiniPlace: Codable, Equatable, Sendable {
    public static let margin = 14.0

    public var corner = ScreenCorner.bottomRight
    public var fromSide = MiniPlace.margin
    public var fromTopOrBottom = MiniPlace.margin
    /// The display you dragged it to. Nil, or unplugged, means the main one.
    public var display: String?

    public init() {}

    /// Puts it in a corner of the same display, `margin` from both edges.
    mutating func move(to corner: ScreenCorner, margin: Double = MiniPlace.margin) {
        self.corner = corner
        fromSide = margin
        fromTopOrBottom = margin
    }

    func isTidily(in corner: ScreenCorner) -> Bool {
        self.corner == corner && fromSide == Self.margin && fromTopOrBottom == Self.margin
    }

    /// The timer's frame within `area`, which has its origin at the bottom left.
    func frame(size: CGSize, in area: CGRect) -> CGRect {
        let x = corner.isLeft ? area.minX + fromSide : area.maxX - fromSide - size.width
        let y = corner.isBottom ? area.minY + fromTopOrBottom : area.maxY - fromTopOrBottom - size.height
        // A smaller display than last time mustn't leave it stranded off the edge.
        return CGRect(
            origin: CGPoint(x: max(area.minX, min(x, area.maxX - size.width)), y: max(area.minY, min(y, area.maxY - size.height))),
            size: size
        )
    }

    /// Where it comes to rest when you let go of it at `frame`. Close to an edge it lines up
    /// with the usual margin, so dropping it roughly in a corner puts it neatly in the corner.
    static func dropped(at frame: CGRect, in area: CGRect, display: String?, snaps: Bool = true) -> MiniPlace {
        func tidy(_ distance: Double) -> Double { snaps && distance < margin * 2.5 ? margin : max(0, distance.rounded()) }
        let isLeft = frame.midX < area.midX
        let isBottom = frame.midY < area.midY
        var place = MiniPlace()
        place.corner = isBottom ? (isLeft ? .bottomLeft : .bottomRight) : (isLeft ? .topLeft : .topRight)
        place.fromSide = tidy(isLeft ? frame.minX - area.minX : area.maxX - frame.maxX)
        place.fromTopOrBottom = tidy(isBottom ? frame.minY - area.minY : area.maxY - frame.maxY)
        place.display = display
        return place
    }
}

enum MiniSize {
    /// The sizes in the timer's own menu. Settings has a slider for anything in between.
    static let named: [(name: String, points: Double)] = [
        ("Tiny", 32), ("Small", 56), ("Fingertip", 88), ("Large", 132),
    ]

    /// How big that is in real life, such as "15 mm, about a fingertip".
    @MainActor static func describe(_ points: Double, on screen: NSScreen?) -> String {
        guard let scale = screen?.pointsPerMillimetre else { return "\(Int(points)) points" }
        let size = Int((points / scale).rounded())
        return (13...17).contains(size) ? "\(size) mm, about a fingertip" : "\(size) mm"
    }
}

extension NSScreen {
    private var displayID: CGDirectDisplayID {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? CGMainDisplayID()
    }

    /// Stays the same when the display is unplugged and plugged back in.
    var lastingID: String? {
        CGDisplayCreateUUIDFromDisplayID(displayID).map { CFUUIDCreateString(nil, $0.takeRetainedValue()) as String }
    }

    /// Nil when the display doesn't know its own size, as with some projectors.
    var pointsPerMillimetre: Double? {
        let width = CGDisplayScreenSize(displayID).width
        return width > 0 ? frame.width / width : nil
    }

    /// Everything below the menu bar. The Dock is left in, because its corners are free.
    var miniArea: CGRect {
        CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: visibleFrame.maxY - frame.minY)
    }

    static func holding(_ place: MiniPlace) -> NSScreen? {
        screens.first { place.display != nil && $0.lastingID == place.display } ?? screens.first
    }
}
