import AppKit
import SwiftUI

extension Palette {
    /// Ikago Home's ink over a photo: light, whatever the window's mode, because the photo sits under a dark wash.
    var overPhoto: Palette { Palette(self, over: NSColor(white: 0.1, alpha: 1), onPhoto: true) }
}

extension Animation {
    /// The photo arriving: quick, and never the reason Home looks unfinished.
    static let homePhoto = Animation.easeOut(duration: 0.25)
}

/// The photo of the day behind Ikago Home: it fills the page, centered and never stretched, under a dark wash that keeps
/// the search field, tiles and names readable over any photo, in light and dark mode alike.
struct HomePhotoLayer: View {
    let image: NSImage
    let blur: Bool

    var body: some View {
        // Clear takes the page's size; the photo overflows it and is clipped, so the page's layout never follows the photo's.
        Color.clear
            .overlay {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                    .blur(radius: blur ? 28 : 0, opaque: true)
            }
            .overlay {
                LinearGradient(stops: [.init(color: .black.opacity(0.55), location: 0),
                                       .init(color: .black.opacity(0.46), location: 0.4),
                                       .init(color: .black.opacity(0.46), location: 0.7),
                                       .init(color: .black.opacity(0.62), location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            .clipped()
            .accessibilityHidden(true)
    }
}

/// "Photo: <photographer> · <licence>" in the page's corner. The photographer's part opens the photo's page on Commons in
/// a new tab; the licence opens its text when it has an address.
struct HomePhotoCredit: View {
    let credit: HomePhoto.Credit
    let open: (URL) -> Void

    var body: some View {
        HStack(spacing: 0) {
            if let license = credit.license, let licenseURL = credit.licenseURL {
                CreditLink(text: "Photo: \(credit.artist)", url: credit.pageURL, open: open)
                Text(" · ").foregroundStyle(.white.opacity(0.55)).fixedSize()
                CreditLink(text: license, url: licenseURL, open: open).fixedSize()
            } else {
                CreditLink(text: credit.license.map { "Photo: \(credit.artist) · \($0)" } ?? "Photo: \(credit.artist)", url: credit.pageURL, open: open)
            }
        }
        .font(.system(size: 11))
        .shadow(color: .black.opacity(0.55), radius: 2, y: 0.5)
    }
}

private struct CreditLink: View {
    let text: String
    let url: URL
    let open: (URL) -> Void
    @State private var hovering = false

    var body: some View {
        Button { open(url) } label: {
            Text(text).lineLimit(1).truncationMode(.tail)
                .underline(hovering)
                .foregroundStyle(.white.opacity(hovering ? 0.95 : 0.78))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(url.host ?? text)
    }
}
