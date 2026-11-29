import AppKit

enum AboutPanel {
    static func show() {
        let para = NSMutableParagraphStyle()
        para.alignment = .center
        para.lineSpacing = 3

        let base: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11),
            .foregroundColor: NSColor.secondaryLabelColor,
            .paragraphStyle: para
        ]

        func link(_ text: String, _ url: URL) -> NSAttributedString {
            var attrs = base
            attrs[.link] = url
            return NSAttributedString(string: text, attributes: attrs)
        }

        let credits = NSMutableAttributedString()
        credits.append(NSAttributedString(
            string: "Convert comic archives (CBZ, CBR) into PDFs.\n\nCreated by ",
            attributes: base))
        credits.append(link(AppInfo.author, AppInfo.authorURL))
        credits.append(NSAttributedString(string: "\n", attributes: base))
        credits.append(link("github.com/philipszdavido/ComicConverter", AppInfo.repoURL))

        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: AppInfo.name,
            .applicationVersion: "1.0",
            .version: "1",
            .credits: credits
        ])
        NSApp.activate(ignoringOtherApps: true)
    }
}
