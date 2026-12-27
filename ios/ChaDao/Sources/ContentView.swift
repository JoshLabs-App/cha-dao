import SwiftUI

// MARK: - 内容库页
//
// App 本身只是工具，内容在这里取（Josh 2026-09-23）。
// 默认指向我们自己的清单，也可以填别的地址 —— 谁整理的内容谁给地址。

struct ContentLibraryView: View {
    @Environment(Store.self) private var store
    var content = Content.shared
    @AppStorage("packIndexURL") private var indexURL = Content.defaultIndex
    @State private var editing = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Gap.card) {
                Text(tr("「查到」本身不带内容。在这里下载内容包，装好之后离线可用；不想要了随时删掉。"))
                    .font(.song(.subheadline)).foregroundStyle(Palette.ink2).lineSpacing(4)

                if let e = content.error {
                    Text(e).font(.song(.subheadline)).foregroundStyle(Palette.clayD)
                }

                ForEach(content.available) { pack in
                    row(pack)
                }

                if content.available.isEmpty {
                    Button {
                        Task { await content.refresh(from: indexURL) }
                    } label: {
                        Text(tr("查看可下载的内容"))
                            .font(.song(.body, bold: true)).foregroundStyle(Palette.onClay)
                            .frame(maxWidth: .infinity).frame(height: 48)
                            .background(Palette.clay, in: RoundedRectangle(cornerRadius: Radius.small))
                    }
                    .buttonStyle(.plain)
                }

                VStack(alignment: .leading, spacing: Gap.tight) {
                    Text(tr("内容来源")).font(.song(.caption, bold: true)).foregroundStyle(Palette.ink2)
                    if editing {
                        TextField(tr("内容清单地址"), text: $indexURL)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .font(.song(.subheadline))
                            .padding(Gap.row)
                            .background(Parch.surface, in: RoundedRectangle(cornerRadius: Radius.small))
                        Button(tr("用这个地址刷新")) {
                            editing = false
                            Task { await content.refresh(from: indexURL) }
                        }
                        .font(.song(.subheadline)).foregroundStyle(Palette.clayD)
                    } else {
                        HStack {
                            Text(indexURL).font(.song(.caption)).foregroundStyle(Palette.ink2).lineLimit(1)
                            Spacer()
                            Button(tr("改")) { editing = true }
                                .font(.song(.caption)).foregroundStyle(Palette.amberD)
                        }
                    }
                }
                .padding(.top, Gap.tight)
            }
            .readableWidth()
            .padding(16)
        }
        .background(ParchmentBackground().ignoresSafeArea())
        .navigationTitle(tr("内容库"))
        .navigationBarTitleDisplayMode(.inline)
        .task { if content.available.isEmpty { await content.refresh(from: indexURL) } }
    }

    @ViewBuilder private func row(_ pack: PackInfo) -> some View {
        let isOn = content.isInstalled(pack)
        let stale = content.needsUpdate(pack)
        HStack(alignment: .top, spacing: Gap.row) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(pack.name).font(.song(.body, bold: true)).foregroundStyle(Palette.ink)
                    // 内容改过了：同一个包，重装一次就是最新的（装过的会被覆盖）
                    if stale {
                        Text(tr("有更新")).font(.song(.caption2, bold: true))
                            .foregroundStyle(Palette.onClay)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Palette.amberD, in: Capsule())
                    }
                }
                Text(pack.detail).font(.song(.subheadline)).foregroundStyle(Palette.ink2)
                Text(tr("{0} 个文件 · {1} MB", pack.files, pack.bytes / 1024 / 1024))
                    .font(.song(.caption)).foregroundStyle(Palette.ink2)
            }
            Spacer(minLength: 0)
            if content.busy == pack.id {
                ProgressView().tint(Palette.clayD)
            } else if stale {
                Button {
                    Task { await content.install(pack); store.reload() }
                } label: {
                    Text(tr("更新")).font(.song(.subheadline, bold: true)).foregroundStyle(Palette.onClay)
                        .padding(.horizontal, Gap.row).padding(.vertical, Gap.tight)
                        .background(Palette.clay, in: Capsule())
                }
                .buttonStyle(.plain)
            } else if isOn {
                Button {
                    Task { await content.remove(pack) }
                } label: {
                    Text(tr("删掉")).font(.song(.subheadline)).foregroundStyle(Palette.ink2)
                        .padding(.horizontal, Gap.row).padding(.vertical, Gap.tight)
                        .background(Palette.edge.opacity(0.3), in: Capsule())
                }
                .buttonStyle(.plain)
            } else {
                Button {
                    Task {
                        await content.install(pack)
                        store.reload()
                    }
                } label: {
                    Text(tr("下载")).font(.song(.subheadline, bold: true)).foregroundStyle(Palette.onClay)
                        .padding(.horizontal, Gap.card).padding(.vertical, Gap.tight)
                        .background(Palette.clay, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(Gap.card)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Parch.surface, in: RoundedRectangle(cornerRadius: Radius.card))
        .overlay(RoundedRectangle(cornerRadius: Radius.card).stroke(Parch.border, lineWidth: 1))
    }
}
