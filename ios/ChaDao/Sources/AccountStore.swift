// 账号状态。后端是 AskBible 的 askbible-sync（查到 D-46，2026-12-01 起不再直连 Supabase）。
// 会话 365 天、服务端每次校验顺延，没有 refresh_token；旧版存下的 Supabase 会话在启动校验时 401 → 清掉重登。

import Foundation
import Security
import UIKit

/// 与 AskBible / 看到 / 听到 / 诗歌同团队（AJ2998VZH6）共享钥匙串通行证
private enum SharedPassportKeychain {
    static let accessGroup = "AJ2998VZH6.me.askbible.shared"
    static let service = "me.askbible.passport.v1"
    static let account = "active_session"

    enum State {
        case active(AccountSession, updatedAtMs: Int64)
        case signedOut(updatedAtMs: Int64)
        case empty
    }

    static func baseQuery() -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccessGroup as String: accessGroup,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    static func read() -> State {
        var q = baseQuery()
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .empty
        }
        let updatedAtMs = (obj["updatedAtMs"] as? NSNumber)?.int64Value ?? 0
        if (obj["signedOut"] as? Bool) == true {
            return .signedOut(updatedAtMs: updatedAtMs)
        }
        if let parsed = AccountRules.parseSession(data, allowExpired: false) {
            return .active(parsed, updatedAtMs: updatedAtMs)
        }
        return .empty
    }

    static func writeActive(_ s: AccountSession) {
        let dict: [String: Any] = [
            "sessionToken": s.sessionToken,
            "expiresAt": s.expiresAt,
            "user": [
                "id": s.user.id,
                "email": s.user.email,
                "name": s.user.name,
                "locale": s.user.locale as Any,
            ],
            "updatedAtMs": Int64(Date().timeIntervalSince1970 * 1000),
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: dict) else { return }
        SecItemDelete(baseQuery() as CFDictionary)
        var add = baseQuery()
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }

    static func writeSignedOut() {
        let dict: [String: Any] = [
            "signedOut": true,
            "updatedAtMs": Int64(Date().timeIntervalSince1970 * 1000),
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: dict) else { return }
        SecItemDelete(baseQuery() as CFDictionary)
        var add = baseQuery()
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }
}

/// 会员登录状态（RN useMemberAuthProvider + useMemberAuthBootstrap）：本机会话 + 启动时后台校验。
/// 登录 / 注册成功即写会话；退出清会话（服务端 logout 尽力而为）。
@MainActor
final class AccountStore: ObservableObject {
    @Published private(set) var user: AccountUser?
    @Published private(set) var bootstrapped = false
    private var session: AccountSession?
    private let defaults = UserDefaults.standard
    private var fgObserver: NSObjectProtocol?
    private static let savedAtKey = "chadao.member-session.savedAtMs"
    /// 当前会话 token（读经同步用；没登录为 nil）
    var sessionToken: String? { session?.sessionToken }

    init() {
        // 过期但带 refresh_token 的也先算登着（启动后 verifyRemote 会先续期）；RN 是一过期就登出
        if let data = defaults.data(forKey: AccountRules.sessionKey), let s = AccountRules.parseSession(data, allowExpired: true) {
            session = s
            user = s.user
        } else {
            defaults.removeObject(forKey: AccountRules.sessionKey)
        }
        reconcileWithSharedKeychain()
        fgObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.reconcileWithSharedKeychain() }
        }
        bootstrapped = true
    }

    deinit {
        if let obs = fgObserver { NotificationCenter.default.removeObserver(obs) }
    }

    private func reconcileWithSharedKeychain() {
        let localSavedMs = Int64(defaults.double(forKey: Self.savedAtKey))
        switch SharedPassportKeychain.read() {
        case .active(let sharedSess, _):
            if session?.sessionToken != sharedSess.sessionToken || session?.user.id != sharedSess.user.id {
                persist(sharedSess, writeShared: false)
            }
        case .signedOut(let outMs):
            if session != nil && outMs > localSavedMs {
                persist(nil, writeShared: false)
            } else if let cur = session, localSavedMs >= outMs {
                SharedPassportKeychain.writeActive(cur)
            }
        case .empty:
            if let cur = session {
                SharedPassportKeychain.writeActive(cur)
            }
        }
    }

    /// 拿一个还能用的会话 token；本机记的到期时间已过 → 登出（服务端会话每次校验都会顺延）
    func ensureFreshToken() async -> String? {
        guard let s = session else { return nil }
        if AccountRules.secondsUntilExpiry(s) <= 0 { persist(nil); return nil }
        return s.sessionToken
    }

    private func persist(_ s: AccountSession?, writeShared: Bool = true) {
        session = s
        user = s?.user
        let nowMs = Double(Int64(Date().timeIntervalSince1970 * 1000))
        if let s, let data = try? JSONEncoder().encode(s) {
            defaults.set(data, forKey: AccountRules.sessionKey)
            defaults.set(nowMs, forKey: Self.savedAtKey)
            if writeShared { SharedPassportKeychain.writeActive(s) }
        } else {
            defaults.removeObject(forKey: AccountRules.sessionKey)
            defaults.removeObject(forKey: Self.savedAtKey)
            if writeShared { SharedPassportKeychain.writeSignedOut() }
        }
    }

    /// 启动后校验会话：token 作废（含旧版 Supabase 会话）就清掉；网络不通保留本机会话
    func verifyRemote() async {
        guard let s = session else { return }
        do {
            if let remote = try await AccountAPI.verify(token: s.sessionToken) {
                var merged = remote.user
                merged.createdAt = remote.user.createdAt ?? s.user.createdAt
                persist(AccountSession(sessionToken: s.sessionToken, expiresAt: remote.expiresAt ?? s.expiresAt, user: merged, refreshToken: nil))
            } else {
                persist(nil)
            }
        } catch {
            // 离线：保留本机会话
        }
    }

    /// 发登录邮件。成功返回等待号 + 配对数（旧接口没有就是 nil，只能填码）；失败返回文案。
    enum SendOutcome { case sent(pendingId: String?, pick: Int?), failed(String) }
    func sendCode(email: String, locale: String = Lang.code) async -> SendOutcome {
        switch await AccountAPI.sendCode(email: email, locale: locale) {
        case .ok(let pendingId, let pick): return .sent(pendingId: pendingId, pick: pick)
        case .failed(let e): return .failed(e == "network" ? AccountRules.networkText : e)
        }
    }

    /// 用验证码登录（兜底）
    func signInWithCode(email: String, code: String, locale: String) async -> String? {
        switch await AccountAPI.verifyCode(email: email, code: code, locale: locale) {
        case .ok(let s): persist(s); return nil
        case .failed(let error, _): return error == "network" ? AccountRules.networkText : error
        }
    }

    /// 轮询一次邮件确认：.done 已登进 / .pending 继续等 / .expired 停止轮询
    enum LinkOutcome { case done, pending, expired }
    func pollEmailLink(pendingId: String, locale: String) async -> LinkOutcome {
        switch await AccountAPI.pollEmailLink(pendingId: pendingId, locale: locale) {
        case .ok(let s): persist(s); return .done
        case .pending, .network: return .pending
        case .expired: return .expired
        }
    }

    func signOut() {
        let token = session?.sessionToken
        persist(nil)
        if let token { Task { await AccountAPI.signOut(token: token) } }
    }

    func applyExternalSession(
        token: String,
        expiresAt: String?,
        userId: String,
        email: String,
        name: String,
        locale: String?
    ) {
        let u = AccountUser(id: userId, email: email, name: name, locale: locale, createdAt: nil)
        let exp = (expiresAt?.isEmpty == false) ? expiresAt! : ISO8601DateFormatter().string(from: Date().addingTimeInterval(365 * 24 * 3600))
        let s = AccountSession(sessionToken: token, expiresAt: exp, user: u, refreshToken: nil)
        persist(s)
    }

    /// 删除账户：askbible-sync DELETE /v1/auth/account（账号、会话、查到同步文档一起删），本机再登出。
    /// 返回 nil 表示成功，否则是错误码。注意 AskBible 与查到共用这个账号，删了两边都没了。
    func deleteAccount() async -> String? {
        guard let token = await ensureFreshToken() else { return "unauthorized" }
        if let err = await AccountAPI.deleteAccount(token: token) { return err }
        persist(nil)
        return nil
    }

    /// 改称呼：先改本机（马上生效），再写服务端 profile
    func updateDisplayName(_ raw: String) async -> Bool {
        let name = AccountRules.normalizeDisplayName(raw)
        guard AccountRules.isValidDisplayName(name), let s = session else { return false }
        var u = s.user; u.name = name
        persist(AccountSession(sessionToken: s.sessionToken, expiresAt: s.expiresAt, user: u, refreshToken: nil))
        _ = await AccountAPI.updateDisplayName(token: s.sessionToken, name: name)
        return true
    }
}
