import SwiftUI

/// Asks, after Ikago quit unexpectedly, whether to report it (`CrashReports`): at the top right of the window,
/// like the other cards there. Yes saves the report to Downloads and shows it in Finder; nothing is sent.
struct CrashReportCard: View {
    let reports: CrashReports
    let colors: Palette

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: "Ikago quit unexpectedly", subtitle: "Nothing is sent by itself", colors: colors,
                       close: { reports.dismiss() }, closeLabel: "Not Now") {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 26, height: 26)
            }
            Text("Save a crash report to Downloads, without your name or home folder? You can then attach it to a new issue on Ikago’s GitHub page, or share it another way.")
                .font(.system(size: 12)).foregroundStyle(colors.secondary).fixedSize(horizontal: false, vertical: true)
            CardActions {
                if reports.saving { ProgressView().controlSize(.small) }
            } trailing: {
                Button("Not Now") { reports.dismiss() }.buttonStyle(InkButtonStyle(colors: colors)).disabled(reports.saving)
                Button(reports.saving ? "Saving…" : "Save Report") { reports.report() }
                    .buttonStyle(InkButtonStyle(colors: colors, prominent: true)).disabled(reports.saving)
            }
        }
        .padding(ModalMetrics.padding)
        .frame(width: ModalMetrics.promptWidth)
        .foregroundStyle(colors.text)
        .modalSurface(colors)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Ikago quit unexpectedly")
    }
}
