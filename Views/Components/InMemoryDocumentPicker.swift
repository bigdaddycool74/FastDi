import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Wraps `UIDocumentPickerViewController(forOpeningContentTypes:asCopy: true)` so iOS copies the selected
/// file directly into the app's sandbox `tmp/` inbox and reads its bytes into memory immediately.
/// This avoids security-scope entitlement failures under third-party iOS distribution certificates
/// and allows selecting any file (`.commaSeparatedText`, `.plainText`, `.json`, `.data`, `.item`).
struct InMemoryDocumentPicker: UIViewControllerRepresentable {
    let allowedContentTypes: [UTType]
    let onCompletion: (Result<(fileName: String, data: Data), Error>) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onCompletion: onCompletion)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(
            forOpeningContentTypes: allowedContentTypes,
            asCopy: true
        )
        picker.allowsMultipleSelection = false
        picker.shouldShowFileExtensions = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        private let onCompletion: (Result<(fileName: String, data: Data), Error>) -> Void

        init(onCompletion: @escaping (Result<(fileName: String, data: Data), Error>) -> Void) {
            self.onCompletion = onCompletion
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard let url = urls.first else { return }
            let fileName = url.lastPathComponent
            do {
                let data = try CSVImporter.readFileBytesInMemory(from: url)
                onCompletion(.success((fileName: fileName, data: data)))
            } catch {
                onCompletion(.failure(error))
            }
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {}
    }
}
