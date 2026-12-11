import SwiftUI
import UIKit

/// Identifiable wrapper for a lazily exported temporary CSV file URL.
struct ExportedCSVFile: Identifiable {
    let id = UUID()
    let url: URL
}

/// Native iOS share sheet presented lazily on button tap so CSV generation never runs inside SwiftUI `body`.
struct ActivityShareSheet: UIViewControllerRepresentable {
    let activityItems: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
