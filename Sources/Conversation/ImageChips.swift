import SwiftUI

nonisolated func chipFace(_ data: Data?) -> CGImage? {
    guard let data, let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    return CGImageSourceCreateThumbnailAtIndex(source, 0, [
        kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: 96
    ] as CFDictionary)
}

nonisolated func chipSquare(_ image: CGImage) -> CGImage {
    let side = 48.0, scale = side / Double(min(image.width, image.height))
    let size = CGSize(width: Double(image.width) * scale, height: Double(image.height) * scale)
    guard let context = CGContext(data: nil, width: Int(side), height: Int(side), bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return image }
    context.addPath(CGPath(roundedRect: CGRect(x: 0, y: 0, width: side, height: side), cornerWidth: 11, cornerHeight: 11, transform: nil))
    context.clip()
    context.interpolationQuality = .high
    context.draw(image, in: CGRect(x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width, height: size.height))
    return context.makeImage() ?? image
}

struct ChipText: View {
    enum Picture: Equatable {
        case local(Data?)
        case sent(SharedFile)
    }
    let text: String
    let pictures: [Picture]
    var chat: ServerChat?
    @State private var faces: [Int: CGImage] = [:]
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 14

    var body: some View {
        let markers = ImageMarker.ranges(in: text, count: pictures.count)
        if markers.isEmpty {
            Text(text)
        } else {
            composed(markers)
                .textRenderer(ChipRenderer())
                .environment(\.openURL, OpenURLAction { url in
                    guard url.scheme == "waddleby-image", let number = Int(url.host() ?? ""), pictures.indices.contains(number - 1),
                          case .sent(let file) = pictures[number - 1] else { return .systemAction }
                    chat?.imageToOpen = file.id
                    return .handled
                })
                .task(id: pictures) {
                    for (index, picture) in pictures.enumerated() where faces[index + 1] == nil {
                        let data: Data? = switch picture {
                        case .local(let data): data
                        case .sent(let file): try? await chat?.thumbnail(file)
                        }
                        faces[index + 1] = chipFace(data).map(chipSquare)
                    }
                }
        }
    }

    private func composed(_ markers: [(range: NSRange, number: Int)]) -> Text {
        let source = text as NSString
        var out = Text(verbatim: ""), start = 0
        for (range, number) in markers {
            let words = Text(verbatim: source.substring(with: NSRange(location: start, length: range.location - start)))
            out = Text("\(out)\(words)\(chip(number))")
            start = NSMaxRange(range)
        }
        return Text("\(out)\(Text(verbatim: source.substring(from: start)))")
    }

    private func chip(_ number: Int) -> Text {
        let face: Text = if let image = faces[number] {
            Text(Image(decorative: image, scale: CGFloat(image.width) / side)).baselineOffset(-side * 0.17)
        } else {
            Text(Image(systemName: "photo"))
        }
        var name = AttributedString("\u{a0}Image\u{a0}\(number)")
        name.link = URL(string: "waddleby-image://\(number)")
        name.foregroundColor = .white
        return Text("\u{2005}\(face)\(Text(name).font(.callout.weight(.semibold)))\u{2009}").customAttribute(ChipAttribute())
    }
}

private struct ChipAttribute: TextAttribute {}
private struct ChipRenderer: TextRenderer {
    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout {
            var pill: CGRect?
            func close() {
                if let area = pill { context.fill(Path(roundedRect: area.insetBy(dx: -1, dy: 0), cornerRadius: 6), with: .color(.white.opacity(0.22))) }
                pill = nil
            }
            for run in line {
                if run[ChipAttribute.self] != nil {
                    let area = run.typographicBounds.rect
                    pill = pill.map { $0.union(area) } ?? area
                } else { close() }
            }
            close()
            for run in line { context.draw(run) }
        }
    }
}

extension ServerMessage {
    /// What the markers in the text count.
    var pictures: [SharedFile] {
        guard let file, file.kind == "image" else { return [] }
        return [file] + (moreImages ?? [])
    }
}
extension ChatCommand {
    var pictures: [ChipText.Picture] {
        guard let upload, upload.kind == "image" else { return [] }
        return [.local(upload.preview)] + (moreImages ?? []).map { .local($0.upload.preview) }
    }
}
