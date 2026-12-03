import SwiftUI
import UIKit

/// Gallery card: thumbnail, title, size or state, mode badge, quality mark.
/// Fills the width of its grid column; the height is fixed so rows align.
struct ScanCardView: View {
    static let height: CGFloat = 214
    private static let thumbHeight: CGFloat = 132

    let scan: Scan
    var isSelecting = false
    var isSelected = false

    var body: some View {
        if Theme.palette.cardStyle == .flat { flatCard } else { elevatedCard }
    }

    /// Surface card: image and text inside one rounded, edged, shadowed shape.
    private var elevatedCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            GalleryCardThumbnail(scan: scan)
                .frame(maxWidth: .infinity)
                .frame(height: Self.thumbHeight)
                .clipped()
                .overlay(alignment: .topTrailing) {
                    if isSelecting { SelectionMark(isSelected: isSelected).padding(8) }
                }
            VStack(alignment: .leading, spacing: 2) {
                Text(scan.title)
                    .font(Theme.Fonts.cardTitle)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .lineLimit(1)
                subtitleView
                Spacer(minLength: 0)
                HStack {
                    footer
                }
                .padding(.bottom, 8)
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)
        }
        .frame(maxWidth: .infinity)
        .frame(height: Self.height, alignment: .topLeading)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .themeCard()
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .strokeBorder(isSelecting && isSelected ? Theme.Colors.accent : .clear, lineWidth: 2.5)
        )
        .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelecting && isSelected ? .isSelected : [])
    }

    /// No surface: square image edge to edge, text on the page, hairline below.
    private var flatCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            GalleryCardThumbnail(scan: scan)
                .frame(maxWidth: .infinity)
                .frame(height: Self.thumbHeight)
                .clipped()
                .overlay(alignment: .topTrailing) {
                    if isSelecting { SelectionMark(isSelected: isSelected).padding(8) }
                }
                .overlay {
                    Rectangle().strokeBorder(isSelecting && isSelected ? Theme.Colors.accent : .clear, lineWidth: 2.5)
                }
            VStack(alignment: .leading, spacing: 2) {
                Text(scan.title)
                    .font(Theme.Fonts.cardTitle)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .lineLimit(1)
                subtitleView
                Spacer(minLength: 0)
                HStack { footer }
                    .padding(.bottom, 8)
            }
            .padding(.top, 8)
        }
        .frame(maxWidth: .infinity)
        .frame(height: Self.height, alignment: .topLeading)
        .overlay(alignment: .bottom) { Theme.Colors.separator.frame(height: 0.5) }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelecting && isSelected ? .isSelected : [])
    }

    /// Mode badge and quality mark.
    @ViewBuilder
    private var footer: some View {
        let style = Theme.palette.controlStyle
        Text(ScanRowInfo.modeText(scan.mode))
            .font(style == .filled ? .system(size: 11, weight: .semibold, design: .rounded) : Theme.Fonts.caption)
            .foregroundStyle(style == .filled ? Theme.Colors.textSecondary : Theme.Colors.controlLabel)
            .textCase(.uppercase)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background { ThemeControlBackground(shape: Theme.palette.chipRadius == 0 ? AnyShape(Rectangle()) : AnyShape(Capsule())) }
        Spacer()
        if let quality = scan.metadata.quality {
            QualityMark(verdict: quality.verdict)
                .accessibilityLabel(GalleryLogic.qualityText(quality.verdict))
        }
    }

    @ViewBuilder
    private var subtitleView: some View {
        let subtitle = GalleryLogic.subtitle(for: scan)
        if let text = subtitle.text {
            Text(text)
                .font(Theme.Fonts.numeralSmall)
                .foregroundStyle(subtitle == .notReconstructed ? Theme.Colors.textPrimary : Theme.Colors.textSecondary)
                .lineLimit(1)
        } else {
            // Keeps the footer aligned across cards.
            Text(" ").font(Theme.Fonts.numeralSmall)
        }
    }
}

private struct SelectionMark: View {
    let isSelected: Bool

    var body: some View {
        ZStack {
            Circle().fill(isSelected ? Theme.Colors.accent : Theme.Colors.surface.opacity(0.85))
            Circle().strokeBorder(isSelected ? Theme.Colors.accent : Theme.Colors.separator, lineWidth: 2)
            if isSelected {
                Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.Colors.onAccent)
            }
        }
        .frame(width: 24, height: 24)
    }
}

/// thumbnail.png when present, otherwise a neutral placeholder. The file is read
/// again whenever the scan value or the file's modification date changes.
private struct GalleryCardThumbnail: View {
    let scan: Scan
    @State private var image: UIImage?

    private struct Key: Hashable {
        let scan: Scan
        let modified: Date?
    }

    private var key: Key {
        let modified = scan.hasThumbnail
            ? (try? FileManager.default.attributesOfItem(atPath: scan.thumbnailURL.path)[.modificationDate]) as? Date
            : nil
        return Key(scan: scan, modified: modified)
    }

    var body: some View {
        ZStack {
            Theme.Colors.fill
            if let image, scan.hasThumbnail {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "cube")
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(Theme.Colors.icon)
            }
        }
        .task(id: key) {
            guard scan.hasThumbnail else { image = nil; return }
            let url = scan.thumbnailURL
            let data = await Task.detached { try? Data(contentsOf: url) }.value
            image = data.flatMap(UIImage.init(data:))
        }
    }
}
