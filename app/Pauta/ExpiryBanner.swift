import SwiftUI

/// Aviso de que a instalação (conta Apple gratuita, 7 dias) está para vencer.
/// Lê a data de validade do perfil de instalação embutido no app.
struct ExpiryBanner: View {
    @Environment(\.openURL) private var openURL
    private let expiry = ProvisioningInfo.expirationDate

    var body: some View {
        if let expiry, let days = daysLeft(expiry), days <= 2 {
            HStack(spacing: 12) {
                Image(systemName: "clock.badge.exclamationmark")
                Text(days <= 0 ? "A instalação vence hoje. Renove no SideStore para o app continuar abrindo."
                               : "Faltam \(days) dia\(days == 1 ? "" : "s") para a instalação vencer.")
                Spacer()
                Button("Renovar") {
                    if let url = URL(string: "sidestore://") { openURL(url) }
                }
                .buttonStyle(.borderedProminent)
            }
            .font(.callout)
            .padding(10)
            .background(Color.orange.opacity(0.18))
        }
    }

    private func daysLeft(_ date: Date) -> Int? {
        Calendar.current.dateComponents([.day], from: Date(), to: date).day
    }
}

enum ProvisioningInfo {
    static let expirationDate: Date? = {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let text = String(data: data, encoding: .isoLatin1),
              let start = text.range(of: "<?xml"),
              let end = text.range(of: "</plist>") else { return nil }
        let plistText = String(text[start.lowerBound..<end.upperBound])
        guard let plistData = plistText.data(using: .isoLatin1),
              let plist = try? PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any]
        else { return nil }
        return plist["ExpirationDate"] as? Date
    }()
}
