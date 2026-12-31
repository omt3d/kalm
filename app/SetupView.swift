import SwiftUI

struct SetupView: View {
    static let contentWidth: CGFloat = 440

    @ObservedObject var model: KalmModel
    var onOpenSettings: () -> Void = {}
    var onFinish: () -> Void = {}

    @Environment(\.colorScheme) private var scheme

    private var repair: Bool { model.status?.setup == .partial }
    private var theme: Theme { Theme(scheme) }

    var body: some View {
        VStack(spacing: 16) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 64, height: 64)
                .accessibilityHidden(true)
            switch model.setupRun {
            case .done: doneBody
            default: startBody
            }
        }
        .padding([.horizontal, .bottom], 24) // the title bar's safe area is the top margin
        .frame(width: Self.contentWidth)
        .foregroundColor(theme.text)
        .fixedSize(horizontal: false, vertical: true)
        .background(theme.bg.ignoresSafeArea())
    }

    private var startBody: some View {
        let running = model.setupRun == .running
        return VStack(spacing: 14) {
            Text(repair ? L10n.repairTitle : L10n.setupTitle)
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(theme.text)
            Text(repair ? L10n.repairSentence : L10n.setupSentence)
                .font(.system(size: 13))
                .foregroundColor(theme.sub)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if repair, let p = model.status?.setupProblems, !p.isEmpty {
                Text("\(L10n.problemsPrefix): " + p.map(L10n.problem).joined(separator: ", "))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(theme.ad)
            }
            VStack(alignment: .leading, spacing: 8) {
                if repair {
                    fact(L10n.factRepair)
                } else {
                    fact(L10n.fact1)
                    fact(L10n.fact2)
                    fact(L10n.fact3)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12).fill(theme.card))

            if case .failed(let text) = model.setupRun {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(theme.ad)
                        .accessibilityHidden(true)
                    Text(text)
                        .foregroundColor(theme.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.system(size: 12))
            }
            if running {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(repair ? L10n.repairing : L10n.installing)
                        .font(.system(size: 12))
                        .foregroundColor(theme.sub)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Button(isFailed ? L10n.retry : repair ? L10n.repair : L10n.install) { Task { await model.runSetup() } }
                    .buttonStyle(PrimaryButtonStyle(size: .wide))
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.connection == .cliMissing)
            }
            if model.connection == .cliMissing {
                Text(L10n.cliMissing)
                    .font(.system(size: 12))
                    .foregroundColor(theme.sub)
            }
        }
    }

    private var isFailed: Bool {
        if case .failed = model.setupRun { return true }
        return false
    }

    private func fact(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("•")
                .foregroundColor(theme.sub)
                .accessibilityHidden(true)
            Text(text)
                .font(.system(size: 13))
                .foregroundColor(theme.text)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var doneBody: some View {
        let apps = model.status?.apps ?? []
        return VStack(spacing: 14) {
            Text(L10n.setupDone)
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(theme.text)
            VStack(alignment: .leading, spacing: 8) {
                if apps.isEmpty {
                    Text(L10n.noAppsFound)
                        .font(.system(size: 13))
                        .foregroundColor(theme.text)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(L10n.detectedApps)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(theme.sub)
                    ForEach(apps) { app in
                        HStack(spacing: 8) {
                            Image(nsImage: appIcon(app.path))
                                .resizable()
                                .frame(width: 24, height: 24)
                                .accessibilityHidden(true)
                            Text(app.name)
                                .font(.system(size: 13))
                                .foregroundColor(theme.text)
                            if !app.version.isEmpty {
                                Text(app.version)
                                    .font(.system(size: 12))
                                    .foregroundColor(theme.sub)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12).fill(theme.card))

            if apps.contains(where: { $0.state == .needsRelaunch }) {
                Text(L10n.reopenToApply)
                    .font(.system(size: 12))
                    .foregroundColor(theme.sub)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 6) {
                Button(L10n.openSettings) { onOpenSettings() }
                    .buttonStyle(PrimaryButtonStyle(size: .wide))
                    .keyboardShortcut(.defaultAction)
                Button(L10n.finish) { onFinish() }
                    .buttonStyle(QuietButtonStyle())
            }
        }
    }
}
