import MessageUI
import SwiftUI

/// "PDF ready" sheet: Share, WhatsApp and Mail one tap away, plus Scan more.
/// After a successful share the parent dismisses this sheet and deletes the
/// temporary PDF, so no file is kept on the device.
struct PDFReadyView: View {
    let pdf: BuiltPDF
    let onClose: () -> Void
    let onScanMore: () -> Void
    let onShared: () -> Void

    @State private var showingShareSheet = false
    @State private var showingMailComposer = false

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(Theme.cardLight)
                        .clipShape(Circle())
                }
                .accessibilityLabel("Close")
            }

            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 52))
                .foregroundStyle(Theme.lime)

            Text("PDF ready")
                .font(.title2.weight(.bold))
                .foregroundStyle(.white)

            // Stacked-page thumbnail.
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.white.opacity(0.55))
                    .frame(width: 92, height: 120)
                    .rotationEffect(.degrees(5))
                    .offset(x: 10)
                VStack(alignment: .leading, spacing: 7) {
                    Text("Invoice")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.black)
                    ForEach(0..<6, id: \.self) { row in
                        Capsule()
                            .fill(Color.black.opacity(row % 2 == 0 ? 0.5 : 0.3))
                            .frame(width: row % 2 == 0 ? 58 : 42, height: 4)
                    }
                    Spacer()
                }
                .padding(12)
                .frame(width: 92, height: 120, alignment: .topLeading)
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            .padding(.vertical, 4)

            VStack(spacing: 3) {
                Text(pdf.fileName)
                    .font(.headline)
                    .foregroundStyle(.white)
                Text("\(pdf.pageCount) page\(pdf.pageCount == 1 ? "" : "s"), \(pdf.sizeDescription)")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
            }

            LimePillButton(title: "Share", systemImage: "square.and.arrow.up") {
                showingShareSheet = true
            }
            .padding(.top, 6)

            HStack(spacing: 12) {
                darkButton(title: "WhatsApp", systemImage: "message.fill") {
                    if !WhatsAppSharer.shared.share(pdf, onSent: onShared) {
                        showingShareSheet = true
                    }
                }
                darkButton(title: "Mail", systemImage: "envelope.fill") {
                    if MFMailComposeViewController.canSendMail() {
                        showingMailComposer = true
                    } else {
                        showingShareSheet = true
                    }
                }
            }

            Button(action: onScanMore) {
                Text("Scan more")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.lime)
            }
            .padding(.top, 2)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24)
        .padding(.top, 16)
        .background(Theme.background)
        .sheet(isPresented: $showingShareSheet) {
            ShareSheet(items: [pdf.url]) { completed in
                if completed {
                    onShared()
                }
            }
        }
        .sheet(isPresented: $showingMailComposer) {
            MailComposer(pdf: pdf) { sent in
                if sent {
                    onShared()
                }
            }
            .ignoresSafeArea()
        }
    }

    private func darkButton(title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.title3)
                Text(title)
                    .font(.subheadline.weight(.medium))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 68)
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: 18))
        }
        .accessibilityLabel("Send with \(title)")
    }
}
