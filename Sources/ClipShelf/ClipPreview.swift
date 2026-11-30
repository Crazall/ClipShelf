import AppKit
import PDFKit
import SwiftUI

struct ClipPreviewAnchor: NSViewRepresentable {
    let clip: Clip
    let store: ClipboardStore
    let isPresented: Bool
    let onHover: (Bool) -> Void

    func makeNSView(context: Context) -> AnchorView { AnchorView() }

    func updateNSView(_ view: AnchorView, context: Context) {
        view.update(visible: isPresented) {
            ClipPreview(clip: clip, parts: store.payload(for: clip.id)?.previewParts ?? [])
                .environment(\.colorScheme, .dark)
                .onHover(perform: onHover)
        }
    }

    final class AnchorView: NSView {
        private var popover: NSPopover?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func update<Content: View>(visible: Bool, content: () -> Content) {
            if !visible {
                popover?.close()
                popover = nil
                return
            }
            guard popover == nil else { return }
            let popover = NSPopover()
            self.popover = popover
            popover.behavior = .applicationDefined
            popover.animates = false
            let controller = NSHostingController(rootView: content())
            popover.contentViewController = controller
            popover.contentSize = controller.view.fittingSize
            DispatchQueue.main.async { [weak self, weak popover] in
                guard let self, let popover, self.popover === popover, self.window?.isVisible == true else { return }
                popover.show(relativeTo: self.bounds, of: self, preferredEdge: .maxY)
            }
        }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            if newWindow == nil {
                popover?.close()
                popover = nil
            }
            super.viewWillMove(toWindow: newWindow)
        }
    }
}

private struct ClipPreview: View {
    let clip: Clip
    let parts: [ClipboardPayload.PreviewPart]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(clip.name ?? clip.kind.title, systemImage: clip.kind.icon)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(2)
            if !parts.isEmpty {
                ViewThatFits(in: .vertical) {
                    preview(parts)
                    ScrollView { preview(parts) }
                }
                .frame(maxHeight: 340)
            } else {
                Text(clip.preview)
                    .font(.system(size: 13))
                    .textSelection(.enabled)
            }
        }
        .padding(16)
        .frame(width: 410, alignment: .leading)
    }

    private func preview(_ parts: [ClipboardPayload.PreviewPart]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(parts.indices, id: \.self) { index in
                if index > 0 { Divider() }
                switch parts[index] {
                case .text(let text):
                    Text(text)
                        .font(.system(size: 13))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                case .image(let data):
                    if let image = NSImage(data: data) {
                        Image(nsImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: .infinity, maxHeight: 300)
                            .accessibilityLabel("原图预览")
                    }
                case .pdf(let data):
                    PDFPreview(data: data).frame(height: parts.count == 1 ? 340 : 250)
                }
            }
        }
    }
}

private struct PDFPreview: NSViewRepresentable {
    let data: Data

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.document = PDFDocument(data: data)
        view.autoScales = true
        return view
    }

    func updateNSView(_ view: PDFView, context: Context) {}
}
