import SwiftUI

/// "Save password?" after a sign-in: the site, an editable username, and Save, Not Now or Never for this site.
struct PasswordSaveCard: View {
    let offer: PasswordSaveOffer
    let colors: Palette
    @State private var error: String?
    private var presenter: PasswordSavePresenter { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(offer.update ? "Update saved password?" : offer.strong ? "Save strong password?" : "Save password?",
                       subtitle: offer.site, symbol: "key", colors: colors) { presenter.dismiss() }
            VStack(spacing: 0) {
                field("Username") {
                    TextField("Email or username", text: Binding(get: { offer.username }, set: { presenter.setUsername($0) }))
                        .textFieldStyle(.plain).font(.system(size: 12))
                }
                Rectangle().fill(colors.separator).frame(height: 0.5).padding(.leading, 10)
                field("Password") {
                    Text(String(repeating: "•", count: 10)).font(.system(size: 12)).foregroundStyle(colors.secondary)
                }
            }
            .modalInset(colors)
            if missingUsername {
                Text("The page didn’t say which account this is. Add the email or username you use here, so you can find it later.")
                    .font(.system(size: 11.5)).foregroundStyle(colors.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if let error { Text(error).font(.system(size: 11.5)).foregroundStyle(colors.attention).fixedSize(horizontal: false, vertical: true) }
            CardActions {
                if !offer.update { Button("Never for This Site") { presenter.never() }.buttonStyle(CardLinkButtonStyle(colors: colors)) }
            } trailing: {
                Button("Not Now") { presenter.dismiss() }.buttonStyle(InkButtonStyle(colors: colors))
                // The hint above says what's missing, so the save button stays short.
                Button(offer.update ? "Update" : missingUsername ? "Save Anyway" : "Save") { error = presenter.save() }
                    .buttonStyle(InkButtonStyle(colors: colors, prominent: true))
            }
        }
        .padding(ModalMetrics.padding)
        .frame(width: ModalMetrics.promptWidth)
        .foregroundStyle(colors.text)
        .modalSurface(colors)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(offer.update ? "Update saved password for \(offer.site)" : "Save password for \(offer.site)")
    }

    private var missingUsername: Bool { offer.username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private func field<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 10) {
            Text(label).font(.system(size: 11)).foregroundStyle(colors.secondary).frame(width: 64, alignment: .leading)
            content()
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10).frame(height: 30)
    }
}
