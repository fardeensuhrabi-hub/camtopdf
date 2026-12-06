import SwiftUI
import UIKit

/// Grid of scanned pages: tap to select, trash to delete, drag to reorder.
struct PagesView: View {
    @Binding var pages: [ScannedPage]
    let onBack: () -> Void
    let onCreatePDF: () -> Void

    @State private var selectedID: UUID?

    private let columns = [
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14)
    ]

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button(action: onBack) {
                    Image(systemName: "chevron.left")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(width: 38, height: 38)
                        .background(Theme.card)
                        .clipShape(Circle())
                }
                .accessibilityLabel("Back to camera")

                Text("Pages")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(.white)
                Spacer()
                Text(pages.count == 1 ? "1 page" : "\(pages.count) pages")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
            }
            .padding(.horizontal, 20)
            .padding(.top, 10)
            .padding(.bottom, 14)

            if pages.isEmpty {
                Spacer()
                Image(systemName: "doc.viewfinder")
                    .font(.system(size: 52))
                    .foregroundStyle(Theme.secondaryText)
                Text("No pages yet.\nGo back and scan a document.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.secondaryText)
                    .padding(.top, 10)
                Spacer()
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(Array(pages.enumerated()), id: \.element.id) { index, page in
                            pageCard(page: page, index: index)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 8)
                }

                Text("Drag a page to reorder it.")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
                    .padding(.vertical, 8)
            }

            LimePillButton(title: "Create PDF", isEnabled: !pages.isEmpty, action: onCreatePDF)
                .padding(.horizontal, 20)
                .padding(.bottom, 22)
        }
        .background(Theme.background.ignoresSafeArea())
    }

    private func pageCard(page: ScannedPage, index: Int) -> some View {
        let isSelected = selectedID == page.id
        return ZStack(alignment: .topLeading) {
            Image(uiImage: page.image)
                .resizable()
                .scaledToFill()
                .frame(height: 230)
                .frame(maxWidth: .infinity)
                .clipped()
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(isSelected ? Theme.lime : Color.white.opacity(0.08),
                                lineWidth: isSelected ? 3 : 1)
                )

            // Numbered lime badge, top-left.
            Text("\(index + 1)")
                .font(.caption.weight(.bold))
                .foregroundStyle(Theme.limeText)
                .frame(width: 24, height: 24)
                .background(Theme.lime)
                .clipShape(Circle())
                .padding(10)

            // Delete button, top-right.
            Button {
                delete(page)
            } label: {
                Image(systemName: "trash")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(.black.opacity(0.55))
                    .clipShape(Circle())
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .topTrailing)
            .accessibilityLabel("Delete page \(index + 1)")
        }
        .contentShape(RoundedRectangle(cornerRadius: 14))
        .onTapGesture {
            selectedID = isSelected ? nil : page.id
        }
        .draggable(page.id.uuidString)
        .dropDestination(for: String.self) { items, _ in
            guard let draggedID = items.first,
                  let from = pages.firstIndex(where: { $0.id.uuidString == draggedID }),
                  let to = pages.firstIndex(where: { $0.id == page.id }),
                  from != to else {
                return false
            }
            withAnimation {
                let moved = pages.remove(at: from)
                pages.insert(moved, at: to)
            }
            return true
        }
        .accessibilityLabel("Page \(index + 1)")
    }

    private func delete(_ page: ScannedPage) {
        withAnimation {
            pages.removeAll { $0.id == page.id }
        }
        if selectedID == page.id {
            selectedID = nil
        }
    }
}
