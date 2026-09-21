import SwiftUI
import AppKit

enum ServerColor: String, CaseIterable, Identifiable, Codable {
    case red = "red"
    case orange = "orange"
    case amber = "amber"
    case emerald = "emerald"
    case cyan = "cyan"
    case blue = "blue"
    case indigo = "indigo"
    case purple = "purple"
    case rose = "rose"
    case slate = "slate"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .red: return "Red (Prod)"
        case .orange: return "Orange (Staging)"
        case .amber: return "Amber (QA / UAT)"
        case .emerald: return "Emerald (Dev)"
        case .cyan: return "Cyan (RnD)"
        case .blue: return "Blue (Internal)"
        case .indigo: return "Indigo (Database)"
        case .purple: return "Purple (Compute)"
        case .rose: return "Rose (Ops)"
        case .slate: return "Slate (Default)"
        }
    }

    var shortName: String {
        switch self {
        case .red: return "Prod"
        case .orange: return "Staging"
        case .amber: return "QA"
        case .emerald: return "Dev"
        case .cyan: return "RnD"
        case .blue: return "Internal"
        case .indigo: return "Database"
        case .purple: return "Compute"
        case .rose: return "Ops"
        case .slate: return "Default"
        }
    }

    var envTag: String {
        switch self {
        case .red: return "PROD"
        case .orange: return "STAGE"
        case .amber: return "QA"
        case .emerald: return "DEV"
        case .cyan: return "RND"
        case .blue: return "INT"
        case .indigo: return "DB"
        case .purple: return "AI"
        case .rose: return "OPS"
        case .slate: return ""
        }
    }

    var emoji: String {
        switch self {
        case .red: return "🔴"
        case .orange: return "🟠"
        case .amber: return "🟡"
        case .emerald: return "🟢"
        case .cyan: return "🔵"
        case .blue: return "🔷"
        case .indigo: return "🟣"
        case .purple: return "🟣"
        case .rose: return "🌸"
        case .slate: return ""
        }
    }

    var color: Color {
        switch self {
        case .red: return Color(red: 239 / 255, green: 68 / 255, blue: 68 / 255)
        case .orange: return Color(red: 249 / 255, green: 115 / 255, blue: 22 / 255)
        case .amber: return Color(red: 245 / 255, green: 158 / 255, blue: 11 / 255)
        case .emerald: return Color(red: 16 / 255, green: 185 / 255, blue: 129 / 255)
        case .cyan: return Color(red: 6 / 255, green: 182 / 255, blue: 212 / 255)
        case .blue: return Color(red: 59 / 255, green: 130 / 255, blue: 246 / 255)
        case .indigo: return Color(red: 99 / 255, green: 102 / 255, blue: 241 / 255)
        case .purple: return Color(red: 139 / 255, green: 92 / 255, blue: 246 / 255)
        case .rose: return Color(red: 244 / 255, green: 63 / 255, blue: 94 / 255)
        case .slate: return Color(red: 100 / 255, green: 116 / 255, blue: 139 / 255)
        }
    }

    var nsColor: NSColor {
        switch self {
        case .red: return NSColor(red: 239 / 255, green: 68 / 255, blue: 68 / 255, alpha: 1)
        case .orange: return NSColor(red: 249 / 255, green: 115 / 255, blue: 22 / 255, alpha: 1)
        case .amber: return NSColor(red: 245 / 255, green: 158 / 255, blue: 11 / 255, alpha: 1)
        case .emerald: return NSColor(red: 16 / 255, green: 185 / 255, blue: 129 / 255, alpha: 1)
        case .cyan: return NSColor(red: 6 / 255, green: 182 / 255, blue: 212 / 255, alpha: 1)
        case .blue: return NSColor(red: 59 / 255, green: 130 / 255, blue: 246 / 255, alpha: 1)
        case .indigo: return NSColor(red: 99 / 255, green: 102 / 255, blue: 241 / 255, alpha: 1)
        case .purple: return NSColor(red: 139 / 255, green: 92 / 255, blue: 246 / 255, alpha: 1)
        case .rose: return NSColor(red: 244 / 255, green: 63 / 255, blue: 94 / 255, alpha: 1)
        case .slate: return NSColor(red: 100 / 255, green: 116 / 255, blue: 139 / 255, alpha: 1)
        }
    }
}
