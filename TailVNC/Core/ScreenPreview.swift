import UIKit

/// A small picture of each computer's screen from the last visit. It stays in
/// this app's caches and is unreadable while the phone is locked.
enum ScreenPreview {
    private static let queue = DispatchQueue(label: "com.sancerio.tailvnc.previews", qos: .utility)

    private static func url(for id: UUID) -> URL {
        URL.cachesDirectory.appending(path: "preview-\(id.uuidString).jpg")
    }

    static func save(_ image: CGImage, for id: UUID) {
        queue.async {
            let width: CGFloat = 900
            let size = CGSize(width: width, height: (width * CGFloat(image.height) / CGFloat(image.width)).rounded())
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = true
            let data = UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.7) { _ in
                UIImage(cgImage: image).draw(in: CGRect(origin: .zero, size: size))
            }
            try? data.write(to: url(for: id), options: [.atomic, .completeFileProtection])
            DispatchQueue.main.async { NotificationCenter.default.post(name: didChange, object: nil) }
        }
    }

    static func load(for id: UUID) -> UIImage? {
        UIImage(contentsOfFile: url(for: id).path)
    }

    static func date(for id: UUID) -> Date? {
        try? url(for: id).resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }

    static func delete(for id: UUID) {
        queue.async { try? FileManager.default.removeItem(at: url(for: id)) }
    }

    static let didChange = Notification.Name("ScreenPreviewDidChange")
}

/// Pictures ready to draw, so swiping between computers never waits for a file.
@MainActor
final class PreviewStore: ObservableObject {
    struct Preview {
        let image: UIImage
        /// A few pixels wide: enough for the light the screen throws on the wall.
        let glow: UIImage
        let date: Date?
    }

    @Published private var previews: [UUID: Preview] = [:]

    init(_ computers: [SavedComputer]) { load(computers) }

    subscript(id: UUID) -> Preview? { previews[id] }

    func load(_ computers: [SavedComputer]) {
        var loaded: [UUID: Preview] = [:]
        for computer in computers {
            guard let file = ScreenPreview.load(for: computer.id) else { continue }
            let image = file.preparingForDisplay() ?? file
            loaded[computer.id] = Preview(
                image: image,
                glow: image.cgImage.flatMap(ScreenLight.soften) ?? image,
                date: ScreenPreview.date(for: computer.id)
            )
        }
        previews = loaded
    }
}
