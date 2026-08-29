import AppKit

@MainActor
final class UploadCoordinator {
    static let shared = UploadCoordinator()

    private init() {}

    /// Called after a screenshot/recording finishes saving.
    func handleCaptureCompletion(fileURL: URL) {
        guard UploadSettings.uploadAutomatically else { return }
        guard let destination = UploadDestinationStore.shared.active else {
            DebugLog.log("upload requested but no active upload destination configured")
            return
        }
        let deleteAfterUpload = !CaptureOutputSettings.saveToDisk
        Task {
            let resultURL = await upload(fileURL: fileURL, to: destination, notify: true)
            guard deleteAfterUpload else { return }
            if resultURL != nil {
                try? FileManager.default.removeItem(at: fileURL)
            } else {
                offerToSaveToDisk(tempFileURL: fileURL)
            }
        }
    }

    /// Explicit "Upload Files..." menu action, uploads regardless of the on capture setting.
    func uploadFile(at fileURL: URL) {
        guard let destination = UploadDestinationStore.shared.active else {
            StatusOverlayController.shared.show(
                title: "No Uploader Selected", systemImage: "xmark.circle"
            )
            return
        }
        Task { await upload(fileURL: fileURL, to: destination, notify: true) }
    }

    func uploadFiles(at fileURLs: [URL]) {
        guard let destination = UploadDestinationStore.shared.active else {
            StatusOverlayController.shared.show(
                title: "No Uploader Selected", systemImage: "xmark.circle"
            )
            return
        }
        guard fileURLs.count > 1 else {
            guard let fileURL = fileURLs.first else { return }
            Task { await upload(fileURL: fileURL, to: destination, notify: true) }
            return
        }

        Task {
            var uploadedLinks: [URL] = []
            var failedNames: [String] = []
            for fileURL in fileURLs {
                if let link = await upload(fileURL: fileURL, to: destination, notify: false) {
                    uploadedLinks.append(link)
                } else {
                    failedNames.append(fileURL.lastPathComponent)
                }
            }

            guard !uploadedLinks.isEmpty else {
                StatusOverlayController.shared.show(
                    title: "Upload Failed",
                    subtitle: Self.failedFilesTeaser(failedNames),
                    systemImage: "xmark.circle",
                    autoDismissDelay: nil,
                    onTap: { Self.presentFailedFilesAlert(failedNames) }
                )
                return
            }

            if UploadSettings.autoCopyUploadedURL {
                let pasteboard = NSPasteboard.general
                pasteboard.clearContents()
                pasteboard.setString(
                    uploadedLinks.map(\.absoluteString).joined(separator: "\n"), forType: .string
                )
            }

            let title =
                uploadedLinks.count == 1 ? "Link Copied" : "\(uploadedLinks.count) Links Copied"
            if failedNames.isEmpty {
                StatusOverlayController.shared.show(title: title, systemImage: "link.circle.fill")
            } else {
                StatusOverlayController.shared.show(
                    title: title, subtitle: Self.failedFilesTeaser(failedNames),
                    systemImage: "link.circle.fill", autoDismissDelay: nil,
                    onTap: { Self.presentFailedFilesAlert(failedNames) }
                )
            }
        }
    }

    private static func failedFilesTeaser(_ names: [String]) -> String {
        let count = names.count == 1 ? "1 file" : "\(names.count) files"
        return "\(count) failed — click for more info"
    }

    private static func presentFailedFilesAlert(_ names: [String]) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText =
            names.count == 1 ? "1 File Failed to Upload" : "\(names.count) Files Failed to Upload"
        alert.addButton(withTitle: "OK")

        let listText = names.joined(separator: "\n")
        if names.count <= 12 {
            alert.informativeText = listText
        } else {
            let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 320, height: 200))
            textView.string = listText
            textView.isEditable = false
            textView.isSelectable = true
            textView.font = .systemFont(ofSize: 12)
            textView.drawsBackground = false

            let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 320, height: 200))
            scrollView.documentView = textView
            scrollView.hasVerticalScroller = true
            scrollView.borderType = .bezelBorder
            alert.accessoryView = scrollView
        }

        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    private func offerToSaveToDisk(tempFileURL: URL) {
        let alert = NSAlert()
        alert.messageText = "Upload Failed"
        alert.informativeText =
            "The upload didn't go through. Save this capture to disk instead of losing it?"
        alert.addButton(withTitle: "Save to Disk")
        alert.addButton(withTitle: "Discard")
        NSApp.activate(ignoringOtherApps: true)

        guard alert.runModal() == .alertFirstButtonReturn else {
            try? FileManager.default.removeItem(at: tempFileURL)
            return
        }

        let destinationURL = CaptureOutputSettings.saveDirectory.appendingPathComponent(
            tempFileURL.lastPathComponent
        )
        do {
            try FileManager.default.moveItem(at: tempFileURL, to: destinationURL)
            CaptureHistoryStore.shared.updateFileURL(from: tempFileURL, to: destinationURL)
            StatusOverlayController.shared.show(
                title: "Saved to Disk", systemImage: "externaldrive.badge.checkmark"
            )
        } catch {
            DebugLog.log("failed to save capture to disk after upload failure: \(error)")
            StatusOverlayController.shared.show(title: "Save Failed", systemImage: "xmark.circle")
        }
    }

    @discardableResult
    private func upload(fileURL: URL, to destination: UploadDestination, notify: Bool) async
        -> URL?
    {
        // Only surface the progress overlay if the upload is still running after 2 seconds
        let progressDelayTask = Task {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled else { return }
            UploadProgressOverlayController.shared.show()
        }

        defer {
            progressDelayTask.cancel()
            UploadProgressOverlayController.shared.hide()
        }

        do {
            let result = try await UploaderService.upload(fileURL: fileURL, to: destination) {
                fraction in
                Task { @MainActor in
                    UploadProgressOverlayController.shared.update(progress: fraction)
                }
            }

            guard let resultURL = result.fileURL else {
                DebugLog.log("upload succeeded but response URL template didn't resolve")
                if notify {
                    StatusOverlayController.shared.show(
                        title: "Upload Failed",
                        subtitle: "File uploaded, but couldn't find a link in the response.",
                        systemImage: "xmark.circle"
                    )
                }
                return nil
            }

            CaptureHistoryStore.shared.attachUploadedURL(resultURL, forFileAt: fileURL)

            guard notify else { return resultURL }

            if UploadSettings.autoCopyUploadedURL {
                let pasteboard = NSPasteboard.general
                pasteboard.clearContents()
                pasteboard.setString(resultURL.absoluteString, forType: .string)
            }

            StatusOverlayController.shared.show(
                title: "Link Copied", systemImage: "link.circle.fill"
            )
            return resultURL
        } catch {
            DebugLog.log("upload failed: \(error)")
            if notify {
                StatusOverlayController.shared.show(
                    title: "Upload Failed", systemImage: "xmark.circle"
                )
            }
            return nil
        }
    }
}
