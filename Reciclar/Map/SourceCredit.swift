import SwiftUI

struct SourceCredit: View {
    let label: String
    @AppStorage("catalog.sources") private var data = Data()
    @AppStorage("catalog.sources.date") private var fetched = 0.0

    private struct Catalog: Decodable {
        let sources: [Source]
        struct Source: Decodable {
            let id: String
            let name: String?
            let license: String?
            let licenseUrl: URL?
            let datasetUrls: [URL]?
        }

        static func decode(_ data: Data) -> Self? {
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            return try? decoder.decode(Self.self, from: data)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
            if let source = Catalog.decode(data)?.sources.first(where: {
                guard let name = $0.name else { return false }
                return label.hasPrefix(name) || label.localizedCaseInsensitiveContains($0.id)
            }) {
                ForEach(source.datasetUrls ?? [], id: \.self) { url in
                    if url.scheme == "https" {
                        Link(url.lastPathComponent.replacingOccurrences(of: "-", with: " ").capitalized, destination: url)
                    }
                }
                if let url = source.licenseUrl, url.scheme == "https", let license = source.license {
                    Link(license, destination: url)
                }
            }
        }
        .task {
            guard Date.now.timeIntervalSince1970 - fetched > 86400 else { return }
            guard let (body, response) = try? await URLSession.shared.data(from: AppDependencies.resolvedBaseURL.appending(path: "v1/sync")),
                  (response as? HTTPURLResponse)?.statusCode == 200, Catalog.decode(body) != nil else { return }
            data = body
            fetched = Date.now.timeIntervalSince1970
        }
    }
}
