import Foundation

public enum Tool: String, CaseIterable, Sendable {
    case select
    case step
    case highlighter
    case arrow
    case text
    case blur
    case redact
    case crop
    case rectangle
    case ellipse
}
