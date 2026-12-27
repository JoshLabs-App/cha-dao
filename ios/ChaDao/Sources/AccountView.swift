import SwiftUI

// MARK: - 账号
//
// JOSHUA 2026-12-01：全系列「只留邮箱登录」，苹果 / 谷歌登录已删（D-48）。
// 逻辑整套照搬 01AskBible 的 iOS 原生版（Account*.swift），这里只画界面。
//
// 账号和 AskBible 是**同一套**（同一个 askbible-sync 后台，D-46）：在那边注册过的邮箱，这里直接能登。
// 邮箱登录按 JoshLabs 标准：发登录邮件 → 屏幕显示配对数 → 邮件里点「确认登录」再点对数字 → 这里 2 秒轮询自动登进；6 位码兜底。
// 所以「删除账号」删掉的是这个共用账号 —— 界面上必须说清楚。

struct AccountView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var account: AccountStore
    @EnvironmentObject private var sync: SyncEngine
    @Environment(UserData.self) private var user
    @State private var mode: Mode = .code  // 只留邮箱登录（JOSHUA 2026-12-01），直接展开表单
    @State private var email = ""
    @State private var code = ""
    @State private var sent = false
    @State private var busy = false
    @State private var error: String?
    @State private var confirmingDelete = false
    @State private var renaming = false
    @State private var newName = ""
    @State private var pendingId: String?
    @State private var pick: Int?
    /// 有配对数字 = 只走「确认登录」，邮件里没有验证码（JOSHUA 2026-12-02）；只有审核演示账号才露验证码框
    @State private var linkOnly = false
    @State private var pollTask: Task<Void, Never>?

    private enum Mode { case idle, code }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let u = account.user {
                    signedIn(u)
                } else {
                    signedOut
                }
            }
            .readableWidth(420)
            .padding(.horizontal, 20).padding(.vertical, 16)
        }
        .background(ParchmentBackground().ignoresSafeArea())
        .navigationTitle(tr("账号"))
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: 已登录

    @ViewBuilder private func signedIn(_ u: AccountUser) -> some View {
        card {
            VStack(alignment: .leading, spacing: 6) {
                Text(u.name).font(.song(.title3, bold: true)).foregroundStyle(Palette.ink)
                Text(u.email).font(.song(.subheadline)).foregroundStyle(Palette.ink2)
            }
        }

        // 同步：笔记、重点、收藏、查经日程、小组名单 —— 全部用户数据
        card {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(tr("云端同步")).font(.song(.body, bold: true)).foregroundStyle(Palette.ink)
                    Spacer()
                    Button {
                        Task { await sync.sync(account: account, user: user) }
                    } label: {
                        Text(sync.state == .syncing ? tr("同步中…") : tr("立即同步"))
                            .font(.song(.subheadline, bold: true)).foregroundStyle(Palette.onClay)
                            .padding(.horizontal, 14).padding(.vertical, 7)
                            .background(Palette.clay, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(sync.state == .syncing)
                }
                Text(syncLine).font(.song(.subheadline)).foregroundStyle(syncFailed ? Palette.clayD : Palette.ink2)
                Text(tr("收藏、笔记、重点、查经日程、小组名单都在同步范围内。同一条记录以**改得晚**的那份为准，两台设备各改各的不会互相抹掉。"))
                    .font(.song(.caption)).foregroundStyle(Palette.ink2).lineSpacing(4)
            }
        }

        actionRow(tr("改称呼"), icon: "pencil") { newName = u.name; renaming = true }
        actionRow(tr("退出登录"), icon: "rectangle.portrait.and.arrow.right") {
            account.signOut()
            sync.forget()
        }

        if let error { errorText(error) }

        // 删除账号：App Store 要求有，但不该摆在眼前吓人（Josh 2026-09-22：「删除帐户要弱化」）
        Button { confirmingDelete = true } label: {
            Text(tr("删除账号")).font(.song(.caption)).foregroundStyle(Palette.ink2)
                .underline()
        }
        .buttonStyle(.plain)
        .padding(.top, 18).padding(.leading, 2)
        .alert(tr("改称呼"), isPresented: $renaming) {
            TextField(tr("称呼"), text: $newName)
            Button(tr("取消"), role: .cancel) {}
            Button(tr("保存")) { Task { _ = await account.updateDisplayName(newName) } }
        }
        .alert(tr("删除账号？"), isPresented: $confirmingDelete) {
            Button(tr("取消"), role: .cancel) {}
            Button(tr("删除"), role: .destructive) { Task { await delete() } }
        } message: {
            // 不点名是哪个 App，但必须说清后果：这个账号在我们其它 App 上也在用（Josh 2026-09-23）
            Text(tr("删掉之后这个账号就没了，云端数据不能恢复，用同一个账号的其它 App 也会一起登出。这台设备上已有的笔记、收藏不受影响。"))
        }
    }

    private var syncFailed: Bool { if case .failed = sync.state { return true } else { return false } }

    private var syncLine: String {
        switch sync.state {
        case .syncing: return tr("正在同步…")
        case .failed(let m): return m
        case .done(let d): return tr("上次同步：") + d.formatted(date: .abbreviated, time: .shortened)
        case .idle:
            guard let d = sync.lastSync else { return tr("还没同步过") }
            return tr("上次同步：") + d.formatted(date: .abbreviated, time: .shortened)
        }
    }

    // MARK: 未登录

    @ViewBuilder private var signedOut: some View {
        card {
            VStack(alignment: .leading, spacing: 6) {
                Text(tr("登录")).font(.song(.title3, bold: true)).foregroundStyle(Palette.ink)
                Text(tr("不登录也能用全部功能。登录之后，收藏、笔记、重点、查经日程、小组名单会同步到云端，换设备接着用。"))
                    .font(.song(.subheadline)).foregroundStyle(Palette.ink2).lineSpacing(4)
            }
        }

        if mode == .idle {
            Button { mode = .code } label: {
                HStack(spacing: 8) {
                    Image(systemName: "envelope").foregroundStyle(Palette.ink2)
                    Text(tr("用邮箱登录")).font(.song(.body, bold: true)).foregroundStyle(Palette.ink)
                }
                .frame(maxWidth: .infinity).frame(height: 52)
                .background(Parch.surface, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Parch.border, lineWidth: 1))
            }
            .buttonStyle(.plain)
        } else {
            emailForm
        }

        if let error { errorText(error) }

        // 登录不是门槛：随时可以退回去接着用（Josh 2026-09-23：「登录的地方，也可以跳过登录」）
        Button { dismiss() } label: {
            Text(tr("先不登录，直接用")).font(.song(.subheadline))
                .foregroundStyle(Palette.ink2)
                .frame(maxWidth: .infinity)
                .padding(.vertical, Gap.row)
        }
        .buttonStyle(.plain)
        .padding(.top, Gap.tight)
    }

    /// 邮箱验证码：不设密码（Josh 2026-09-23：「登录，用邮箱验证码就好了吧，简单方便」）。
    /// 没注册过的邮箱第一次输码就直接建号，不用再分「注册 / 登录」。
    @ViewBuilder private var emailForm: some View {
        card {
            VStack(alignment: .leading, spacing: 12) {
                Text(sent ? tr("登录邮件已发到 {0}", email) : tr("不用设密码，在邮件里点确认就能登录。"))
                    .font(.song(.subheadline)).foregroundStyle(Palette.ink2)

                TextField(tr("邮箱"), text: $email)
                    .textContentType(.emailAddress).keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .disabled(sent)
                    .foregroundStyle(sent ? Palette.ink2 : Palette.ink)

                if sent, let pick {
                    VStack(spacing: 6) {
                        Text(String(format: "%02d", pick))
                            .font(.system(size: 44, weight: .bold, design: .rounded))
                            .foregroundStyle(Palette.ink)
                            .accessibilityIdentifier("email-link-pick")
                        Text(tr("在邮件里点「确认登录」，再点这个数字"))
                            .font(.song(.subheadline)).foregroundStyle(Palette.ink2)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }

                if sent && !linkOnly {
                    Text(tr("或者输入验证码")).font(.song(.footnote)).foregroundStyle(Palette.ink2)
                    TextField(tr("6 位验证码"), text: $code)
                        .textContentType(.oneTimeCode).keyboardType(.numberPad)
                        .font(.system(.title3, design: .rounded).weight(.semibold))
                }

                if !(sent && linkOnly) {
                Button {
                    Task { sent ? await submitCode() : await requestCode() }
                } label: {
                    Text(busy ? tr("稍等…") : (sent ? tr("登录") : tr("发送登录邮件")))
                        .font(.song(.body, bold: true)).foregroundStyle(Palette.onClay)
                        .frame(maxWidth: .infinity).frame(height: 48)
                        .background(Palette.clay, in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .disabled(busy || (sent ? code.count < 6 : !email.contains("@")))
                .opacity(busy || (sent ? code.count < 6 : !email.contains("@")) ? 0.5 : 1)
                }

                if sent {
                    HStack(spacing: 16) {
                        Button(tr("换个邮箱")) { stopPolling(); sent = false; code = "" }
                            .font(.song(.subheadline)).foregroundStyle(Palette.amberD)
                        Button(tr("重新发一个")) { Task { await requestCode() } }
                            .font(.song(.subheadline)).foregroundStyle(Palette.amberD)
                            .disabled(busy)
                        Spacer(minLength: 0)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .onDisappear { stopPolling() }
    }

    // MARK: 零件

    @ViewBuilder private func card<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(Parch.surface, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Parch.border, lineWidth: 1))
    }

    private func actionRow(_ title: String, icon: String, danger: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: icon).font(.system(size: 15))
                Text(title).font(.song(.body))
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption2.weight(.bold)).foregroundStyle(Palette.edge)
            }
            .foregroundStyle(danger ? Palette.clayD : Palette.ink)
            .padding(.horizontal, 14).padding(.vertical, 13)
            .background(Parch.surface, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Parch.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func errorText(_ t: String) -> some View {
        Text(t).font(.song(.subheadline)).foregroundStyle(Palette.clayD)
            .padding(.horizontal, 2)
    }

    // MARK: 动作

    private func requestCode() async {
        busy = true
        error = nil
        stopPolling()
        let r = await account.sendCode(email: email)
        busy = false
        switch r {
        case .failed(let m): error = m
        case .sent(let pid, let p):
            sent = true
            pendingId = pid
            pick = p
            linkOnly = p != nil
            if let pid { startPolling(pid) }
        }
    }

    /// 原窗口每 2 秒问一次：确认了就登进；链接失效就停，提示填码或重发
    private func startPolling(_ pid: String) {
        pollTask = Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                if Task.isCancelled || pendingId != pid { return }
                switch await account.pollEmailLink(pendingId: pid, locale: Lang.code) {
                case .pending: continue
                case .expired:
                    pick = nil
                    pendingId = nil
                    error = linkOnly ? tr("确认链接已失效，请重新发一个") : tr("确认链接已失效，请输入验证码或重发")
                    return
                case .done:
                    finishSignedIn()
                    await sync.sync(account: account, user: user)
                    return
                }
            }
        }
    }

    private func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
        pendingId = nil
        pick = nil
    }

    private func finishSignedIn() {
        stopPolling()
        code = ""
        sent = false
        error = nil
    }

    private func submitCode() async {
        busy = true
        error = nil
        let msg = await account.signInWithCode(email: email, code: code, locale: Lang.code)
        busy = false
        error = msg
        if msg == nil {
            finishSignedIn()
            await sync.sync(account: account, user: user)
        }
    }

    private func delete() async {
        busy = true
        error = nil
        sync.forget()
        if let code = await account.deleteAccount() {
            error = code == "network" ? tr("网络连接失败，请稍后再试。") : tr("删除失败：{0}", code)
        }
        busy = false
    }
}
