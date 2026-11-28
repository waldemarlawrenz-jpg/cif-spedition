import Foundation
import SwiftUI

let deLocale = Locale(identifier: "de_DE")

extension Double {
    var euro: String { formatted(.currency(code: "EUR").locale(deLocale)) }
    func zahl(_ stellen: Int = 2) -> String {
        formatted(.number.precision(.fractionLength(0...stellen)).locale(deLocale))
    }
}

extension Date {
    /// 15.01.26
    var kurz: String {
        formatted(.dateTime.day(.twoDigits).month(.twoDigits).year(.twoDigits).locale(deLocale))
    }
    var deutsch: String {
        formatted(.dateTime.day(.twoDigits).month(.twoDigits).year().locale(deLocale))
    }
}

extension AuftragStatus {
    var farbe: Color {
        switch self {
        case .angelegt: .gray
        case .gebuchtReeder: .blue
        case .gebuchtTrucker: .indigo
        case .geladen: .cyan
        case .zolldocs: .purple
        case .blVersendet: .teal
        // Grün = erledigt; Rot und Orange bleiben für „blockiert“ und „nachfassen“
        case .abgerechnet: .green
        case .storniert: .gray
        case .archiviert: .brown
        }
    }
}

struct StatusBadge: View {
    let text: String
    let farbe: Color
    var body: some View {
        Text(text)
            .font(.caption.weight(.medium))
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(farbe.opacity(0.18), in: Capsule())
            .foregroundStyle(farbe)
    }
}
