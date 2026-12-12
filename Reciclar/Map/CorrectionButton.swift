import SwiftUI

struct CorrectionButton: View {
    @Environment(\.openURL) private var openURL
    @State private var showFallback = false
    let place: NearbyPlace?
    private let address = "geral@engino.pt"

    private var message: String {
        guard let place else { return "Falta um ponto no mapa.\nNome e morada ou coordenadas:\nMateriais aceites:" }
        return "\(place.name)\n\(place.id)\n\(place.coordinate.displayString)\n\nO que mudou ou está incorreto?"
    }

    var body: some View {
        Button {
            var url = URLComponents()
            url.scheme = "mailto"
            url.path = address
            url.queryItems = [URLQueryItem(name: "subject", value: "Reciclar - correção do mapa"),
                              URLQueryItem(name: "body", value: message)]
            guard let draft = url.url else { showFallback = true; return }
            openURL(draft) { opened in if !opened { showFallback = true } }
        } label: {
            Label(place == nil ? "Sugerir um ponto em falta" : "Sugerir uma correção", systemImage: "envelope")
        }
        .accessibilityHint("Abre um rascunho de email para reveres antes de enviar.")
        .alert("Não foi possível abrir o email", isPresented: $showFallback) {
            Button("Copiar dados") { UIPasteboard.general.string = address + "\n" + message }
            Button("Fechar", role: .cancel) {}
        } message: {
            Text("Envia a sugestão para \(address).")
        }
    }
}
