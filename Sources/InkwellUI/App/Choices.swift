import Foundation

/// A setting with a short list of answers.
public protocol Choice: RawRepresentable, Codable, CaseIterable, Hashable, Identifiable, Sendable
    where RawValue == String, AllCases: RandomAccessCollection {
    /// What it's called in Settings.
    var name: String { get }
}

public extension Choice {
    var id: String { rawValue }
}

/// How the timer sits on the screen.
public enum Presence: String, Choice {
    /// A small timer in a corner of the screen.
    case mini
    /// A light tint you can click straight through while you work.
    case seeThrough
    /// Fills the screen and hides what's behind it.
    case cover

    public var name: String {
        switch self {
        case .mini: return "Mini"
        case .seeThrough: return "See-through"
        case .cover: return "Full screen"
        }
    }
}

// MARK: - What you're working on

public enum AimAsk: String, Choice {
    case whenEmpty, everyBlock, never

    public var name: String {
        switch self {
        case .whenEmpty: return "When I haven't said"
        case .everyBlock: return "Before every block"
        case .never: return "Never"
        }
    }
}

/// When the phrase shows beside the mini timer.
public enum AimLabel: String, Choice {
    case pointing, always

    public var name: String {
        switch self {
        case .pointing: return "When I point at it"
        case .always: return "All the time"
        }
    }
}

// MARK: - Mini timer

/// What the mini timer says while it runs.
public enum MiniReading: String, Choice {
    case minutes, minutesAndSeconds, percent, inkOnly

    public var name: String {
        switch self {
        case .minutes: return "Minutes"
        case .minutesAndSeconds: return "Minutes and seconds"
        case .percent: return "Percent"
        case .inkOnly: return "No numbers"
        }
    }
}

/// How the mini timer shows time passing without numbers.
public enum MiniFill: String, Choice {
    case well, ring, plain

    public var name: String {
        switch self {
        case .well: return "Ink"
        case .ring: return "Ring"
        case .plain: return "Nothing"
        }
    }
}

public enum MiniPointing: String, Choice {
    case controls, stepAside, nothing

    public var name: String {
        switch self {
        case .controls: return "Open the controls"
        case .stepAside: return "Fade out of the way"
        case .nothing: return "Nothing"
        }
    }
}

public enum MiniAction: String, Choice {
    case startOrPause, controls, aim, window, diary, fullScreen, seeThrough, hide, nothing

    public var name: String {
        switch self {
        case .startOrPause: return "Start or pause"
        case .controls: return "Open the controls"
        case .aim: return "Say what I'm working on"
        case .window: return "Open the Inkwell window"
        case .diary: return "Open the diary"
        case .fullScreen: return "Go full screen"
        case .seeThrough: return "Go see-through"
        case .hide: return "Hide the timer"
        case .nothing: return "Nothing"
        }
    }
}

public enum MiniLayer: String, Choice {
    case front, back

    public var name: String {
        switch self {
        case .front: return "In front of everything"
        case .back: return "Behind my windows"
        }
    }
}

/// The buttons beside the mini timer. Starting, pausing and resuming are always there.
public enum PlateButton: String, Choice {
    case takeBreak, addTime, end, window, diary, seeThrough, fullScreen, settings

    public var name: String {
        switch self {
        case .takeBreak: return "Take or skip a break"
        case .addTime: return "Add time"
        case .end: return "End the session"
        case .window: return "Open the Inkwell window"
        case .diary: return "Open the diary"
        case .seeThrough: return "See-through"
        case .fullScreen: return "Full screen"
        case .settings: return "Settings"
        }
    }
}

// MARK: - Full screen and see-through

public enum NumeralStyle: String, Choice {
    case minutes, minutesAndSeconds

    public var name: String { self == .minutes ? "Minutes" : "Minutes and seconds" }
}

public enum ScreenEdge: String, Choice {
    case left, right

    public var name: String { self == .left ? "Left" : "Right" }
}

/// Where the small time label goes while the overlay is see-through.
public enum LabelPlace: String, Choice {
    case onTheInk, topLeft, topRight, bottomLeft, bottomRight, hidden

    public var name: String {
        switch self {
        case .onTheInk: return "Beside the ink"
        case .topLeft: return "Top left"
        case .topRight: return "Top right"
        case .bottomLeft: return "Bottom left"
        case .bottomRight: return "Bottom right"
        case .hidden: return "Hidden"
        }
    }
}

public enum DisplayChoice: String, Choice {
    case all, main

    public var name: String { self == .all ? "All displays" : "Main display" }
}

public enum EscapeAction: String, Choice {
    case mini, hide, nothing

    public var name: String {
        switch self {
        case .mini: return "Shrink to the corner"
        case .hide: return "Hide the timer"
        case .nothing: return "Nothing"
        }
    }
}

// MARK: - Look

public enum Pace: String, Choice {
    case off, slow, normal, fast

    public var name: String {
        switch self {
        case .off: return "Off"
        case .slow: return "Slow"
        case .normal: return "Normal"
        case .fast: return "Fast"
        }
    }

    /// What to multiply a duration by.
    var stretch: Double {
        switch self {
        case .off: return 0
        case .slow: return 1.7
        case .normal: return 1
        case .fast: return 0.55
        }
    }
}

// MARK: - Diary

public enum PagePattern: String, Choice {
    case ruled, grid, dots, plain

    public var name: String {
        switch self {
        case .ruled: return "Ruled"
        case .grid: return "Squared"
        case .dots: return "Dotted"
        case .plain: return "Plain"
        }
    }
}

public enum PageTurn: String, Choice {
    case paper, slide, jump

    public var name: String {
        switch self {
        case .paper: return "Like paper"
        case .slide: return "Slide"
        case .jump: return "Straight there"
        }
    }
}

// MARK: - Menu bar

public enum MenuBarStyle: String, Choice {
    case iconAndTime, icon, time, timeAndAim, nothing

    public var name: String {
        switch self {
        case .iconAndTime: return "Icon and time"
        case .icon: return "Icon"
        case .time: return "Time"
        case .timeAndAim: return "Time and what I'm working on"
        case .nothing: return "Nothing"
        }
    }
}
