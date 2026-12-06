import CryptoKit
import ImageIO
import UIKit

/// Chargement fiable des photos de recettes.
///
/// Les photos viennent de sites de cuisine qui ne se laissent pas toujours faire : certains refusent
/// les applications, d'autres répondent lentement, et un téléchargement interrompu pendant le
/// défilement n'était jamais retenté. Ici :
/// - les en-têtes ressemblent à ceux de Safari, avec la page de la recette comme provenance ;
/// - chaque photo est retentée trois fois et continue même si la tuile sort de l'écran ;
/// - elle est réduite à une taille raisonnable puis gardée en mémoire et sur le téléphone.
actor PhotoLoader {
    static let shared = PhotoLoader()

    private let memory = PhotoMemory()
    private var running: [String: Task<UIImage?, Never>] = [:]
    private let folder: URL
    private let session: URLSession

    private init() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        folder = caches.appendingPathComponent("photos", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 60
        config.httpMaximumConnectionsPerHost = 4
        session = URLSession(configuration: config)
    }

    /// Photo déjà connue de ce téléphone, sans passer par le réseau.
    func cached(key: String) -> UIImage? {
        if let image = memory.get(key) { return image }
        guard let data = try? Data(contentsOf: file(for: key)), let image = UIImage(data: data) else { return nil }
        memory.set(image, for: key)
        return image
    }

    /// Photo téléchargée si besoin. Deux tuiles qui demandent la même photo partagent le même téléchargement.
    func image(key: String, url: URL, referer: String = "") async -> UIImage? {
        if let image = cached(key: key) { return image }
        if let task = running[key] { return await task.value }
        let task = Task.detached(priority: .userInitiated) { [session] in
            await Self.download(url, referer: referer, session: session)
        }
        running[key] = task
        let image = await task.value
        running[key] = nil
        if let image { remember(image, key: key) }
        return image
    }

    /// Range une photo (par exemple celle qu'on vient d'envoyer à la famille) pour ne plus la télécharger.
    func remember(_ image: UIImage, key: String) {
        memory.set(image, for: key)
        if let data = image.jpegData(compressionQuality: 0.85) {
            try? data.write(to: file(for: key), options: .atomic)
        }
    }

    private func file(for key: String) -> URL {
        let digest = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return folder.appendingPathComponent(digest + ".jpg")
    }

    // MARK: Téléchargement

    private static func download(_ url: URL, referer: String, session: URLSession) async -> UIImage? {
        var request = URLRequest(url: secure(url))
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
                         forHTTPHeaderField: "User-Agent")
        request.setValue("image/webp,image/avif,image/png,image/jpeg,image/*;q=0.8,*/*;q=0.5", forHTTPHeaderField: "Accept")
        request.setValue("fr-BE,fr;q=0.9", forHTTPHeaderField: "Accept-Language")
        if let page = URL(string: referer), page.scheme?.hasPrefix("http") == true {
            request.setValue(secure(page).absoluteString, forHTTPHeaderField: "Referer")
        }

        for attempt in 0..<3 {
            if attempt > 0 {
                try? await Task.sleep(for: .milliseconds(attempt == 1 ? 600 : 2000))
            }
            do {
                let (data, response) = try await session.data(for: request)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 200
                if (200..<300).contains(status) {
                    // Une réponse qui n'est pas une image (page d'erreur, etc.) ne sert à rien de retenter.
                    return downsample(data, maxPixels: 1400)
                }
                // Retenter seulement les refus passagers (trop de demandes, serveur occupé).
                if status != 429 && status < 500 { return nil }
            } catch {
                continue
            }
        }
        return nil
    }

    /// Les liens en http sont bloqués par iOS : on demande la version sécurisée, que presque tous les sites proposent.
    private static func secure(_ url: URL) -> URL {
        guard url.scheme == "http", var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        parts.scheme = "https"
        return parts.url ?? url
    }

    /// Réduit les très grandes photos : moins de mémoire, défilement plus fluide. Lit aussi le WebP et l'AVIF.
    static func downsample(_ data: Data, maxPixels: Int) -> UIImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions) else { return nil }
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
        return UIImage(cgImage: image)
    }
}

/// Cache mémoire partagé entre les tuiles (NSCache se vide tout seul si iOS manque de mémoire).
final class PhotoMemory: @unchecked Sendable {
    private let cache = NSCache<NSString, UIImage>()

    init() { cache.totalCostLimit = 80_000_000 }

    func get(_ key: String) -> UIImage? { cache.object(forKey: key as NSString) }

    func set(_ image: UIImage, for key: String) {
        let cost = Int(image.size.width * image.size.height * image.scale * image.scale * 4)
        cache.setObject(image, forKey: key as NSString, cost: cost)
    }
}
