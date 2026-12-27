// 账号层走 AskBible 的 askbible-sync Worker（查到 D-46，JOSHUA 2026-12-01 选方案 A；不再直连 Supabase）。
// 接口与 01AskBible/apps/askbible-ios/AskBible/Model/MemberAuth.swift 同一套；同步文档走查到独立的 /v1/sync/chadao。
// 邮箱登录按 JoshLabs 标准：邮件「确认登录」+ 确认页三选一配对数字，原窗口 2 秒轮询；发信带 link:true，邮件里不再有验证码（JOSHUA 2026-12-02），6 位码只给审核演示账号。

import Foundation

/// 会员登录（RN src/auth：memberSession / supabaseMemberAuth / memberAuthSessionCommit）。
/// 本机会话 JSON 与 RN 同形（sessionToken / expiresAt / user），键也一样，装回 RN 版也能认。
struct AccountUser: Codable, Equatable {
    var id: String
    var email: String
    var name: String
    var locale: String?
    var createdAt: String?
}

struct AccountSession: Codable, Equatable {
    var sessionToken: String
    var expiresAt: String
    var user: AccountUser
    /// GoTrue refresh_token：access token 一小时过期，RN 没存所以一小时就被登出；原生存下来到期自动续（RN 读这份 JSON 会忽略这个键）
    var refreshToken: String?
}

/// 纯规则（check:member-auth 对拍）：错误文案映射、显示名回退、会话解析、称呼校验
enum AccountRules {
    static let sessionKey = "chadao.member-session.v1"
    static let displayNameMaxLen = 24
    static var networkText: String { tr("网络连接失败，请稍后再试。") }

    /// RN mapAuthErrorMessage：GoTrue 的英文错误 → 中文提示 + code
    static func mapAuthError(_ message: String) -> (error: String, code: String) {
        let msg = message.trimmingCharacters(in: .whitespacesAndNewlines)
        let m = msg.isEmpty ? "auth_failed" : msg
        func has(_ pattern: String) -> Bool { m.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }
        if has("invalid login credentials|invalid_credentials") { return (tr("邮箱或密码不正确。"), "invalid_credentials") }
        if has("email not confirmed") { return (tr("请先完成邮箱验证后再登录。"), "email_not_confirmed") }
        if has("user already registered|already been registered") { return (tr("该邮箱已注册。"), "email_taken") }
        if has("network request failed|failed to fetch|network error|timed out|failed to connect") { return ("network", "network") }
        return (m, "auth_failed")
    }

    /// RN displayNameFromUser：优先传入的名字，再看 user_metadata 的 full_name / name / display_name，最后邮箱、id
    static func displayName(email: String, id: String, metadata: [String: Any], fallback: String?) -> String {
        if let f = fallback?.trimmingCharacters(in: .whitespaces), !f.isEmpty { return f }
        for key in ["full_name", "name", "display_name"] {
            if let v = metadata[key] as? String {
                let t = v.trimmingCharacters(in: .whitespaces)
                if !t.isEmpty { return t }
            }
        }
        return email.isEmpty ? id : email
    }

    /// RN readAccountSession：字段齐全且未过期才算有会话
    static func parseSession(_ data: Data, now: Date = Date()) -> AccountSession? {
        guard let s = parseSession(data, now: now, allowExpired: false) else { return nil }
        return s
    }

    /// allowExpired：过期但带 refresh_token 的会话也读出来（启动后先续期再校验）
    static func parseSession(_ data: Data, now: Date = Date(), allowExpired: Bool) -> AccountSession? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let token = (obj["sessionToken"] as? String)?.trimmingCharacters(in: .whitespaces), !token.isEmpty,
              let expiresAt = obj["expiresAt"] as? String,
              let u = obj["user"] as? [String: Any],
              let id = u["id"] as? String, let email = u["email"] as? String else { return nil }
        let refresh = (obj["refreshToken"] as? String)?.trimmingCharacters(in: .whitespaces)
        guard let exp = ISO8601DateFormatter.flexible(expiresAt) else { return nil }
        if exp <= now, !(allowExpired && !(refresh?.isEmpty ?? true)) { return nil }
        let name = (u["name"] as? String) ?? email
        let created = (u["createdAt"] as? String)?.trimmingCharacters(in: .whitespaces)
        return AccountSession(sessionToken: token, expiresAt: expiresAt,
                             user: AccountUser(id: id, email: email, name: name, locale: u["locale"] as? String,
                                              createdAt: (created?.isEmpty ?? true) ? nil : created),
                             refreshToken: (refresh?.isEmpty ?? true) ? nil : refresh)
    }

    /// 还有多久过期（秒；已过期为负）
    static func secondsUntilExpiry(_ s: AccountSession, now: Date = Date()) -> Double {
        (ISO8601DateFormatter.flexible(s.expiresAt) ?? now).timeIntervalSince(now)
    }

    /// RN normalizeExploreDisplayName / isValidExploreDisplayName
    static func normalizeDisplayName(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
    }
    static func isValidDisplayName(_ raw: String) -> Bool {
        let n = normalizeDisplayName(raw)
        return !n.isEmpty && n.count <= displayNameMaxLen
    }

    /// 探索页抬头：登录了「你好，名字」，没登录「请登录，解锁更多」
    /// 抬头 / 菜单里显示的账号名：没设昵称时 name 就是邮箱，整串太长（Josh 2026-09-10「超长，不好看」），
    /// 取 @ 前面那段，再长就截断。只用于显示，不进对拍规则。
    static func shortAccountName(_ raw: String) -> String {
        let n = normalizeDisplayName(raw)
        let base = n.contains("@") ? String(n.prefix(while: { $0 != "@" })) : n
        return base.count > 14 ? String(base.prefix(13)) + "\u{2026}" : base
    }

    static func greeting(_ user: AccountUser?) -> String {
        guard let user else { return tr("请登录，解锁更多") }
        let n = normalizeDisplayName(user.name)
        return tr("你好，{0}", n.isEmpty ? "用户" : n)
    }

    /// GoTrue 的 expires_at（unix 秒）→ ISO；缺了按一小时
    static func expiresAtISO(expiresAtSeconds: Double?, now: Date = Date()) -> String {
        let d = expiresAtSeconds.map { Date(timeIntervalSince1970: $0) } ?? now.addingTimeInterval(3600)
        return ISO8601DateFormatter.millis.string(from: d)
    }
}

extension ISO8601DateFormatter {
    static let millis: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
    }()
    static let plain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime]; return f
    }()
    /// JS Date.toISOString() 带毫秒；有的接口不带
    static func flexible(_ s: String) -> Date? { millis.date(from: s) ?? plain.date(from: s) }
}

/// askbible-sync（同一个 Worker，AskBible 与查到共用账号；邮件 / 确认页按 app=chadao 显示「查到」）
enum AccountAPIConfig {
    static let url = "https://sync.askbible.me"
    static let app = "chadao"
}

enum AccountResult {
    case ok(AccountSession)
    case failed(error: String, code: String)
}

enum OtpSendResult {
    case ok(pendingId: String?, pick: Int?)
    case failed(String)
}

/// 邮件确认登录轮询：等确认 / 已失效 / 登进 / 暂时连不上
enum EmailLinkPoll {
    case pending
    case expired
    case ok(AccountSession)
    case network
}

/// askbible-sync 的 /v1/auth/* 与 /v1/sync/chadao
enum AccountAPI {
    private static var deviceId: String {
        let key = "chadao.device-id"
        if let v = UserDefaults.standard.string(forKey: key), !v.isEmpty { return v }
        let v = UUID().uuidString.lowercased()
        UserDefaults.standard.set(v, forKey: key)
        return v
    }

    private static func request(_ path: String, method: String, token: String? = nil, body: [String: Any]? = nil,
                                timeout: TimeInterval = 15) async throws -> (status: Int, json: Any?) {
        var req = URLRequest(url: URL(string: AccountAPIConfig.url + path)!)
        req.httpMethod = method
        req.timeoutInterval = timeout
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, resp) = try await URLSession.shared.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let json = data.isEmpty ? nil : try? JSONSerialization.jsonObject(with: data)
        return (status, json)
    }

    private static func errorMessage(_ json: Any?, status: Int) -> String {
        guard let o = json as? [String: Any] else { return "HTTP \(status)" }
        for k in ["error", "message"] {
            if let s = o[k] as? String, !s.isEmpty { return s }
        }
        return "HTTP \(status)"
    }

    private static func errorCode(_ json: Any?) -> String { ((json as? [String: Any])?["code"] as? String) ?? "" }

    private static func parseUser(_ u: [String: Any]) -> AccountUser? {
        guard let id = u["id"] as? String, let email = u["email"] as? String else { return nil }
        let name = ((u["name"] as? String) ?? (u["displayName"] as? String))?.trimmingCharacters(in: .whitespaces)
        let created = (u["createdAt"] as? String)?.trimmingCharacters(in: .whitespaces)
        return AccountUser(id: id, email: email, name: (name?.isEmpty ?? true) ? email : name!,
                          locale: u["locale"] as? String, createdAt: (created?.isEmpty ?? true) ? nil : created)
    }

    /// 200 { ok, sessionToken, expiresAt, user }
    private static func parseSession(_ json: Any?) -> AccountSession? {
        guard let o = json as? [String: Any], let token = o["sessionToken"] as? String, !token.isEmpty,
              let u = o["user"] as? [String: Any], let user = parseUser(u) else { return nil }
        let exp: String
        if let s = o["expiresAt"] as? String { exp = s }
        else if let n = o["expiresAt"] as? NSNumber { exp = ISO8601DateFormatter.millis.string(from: Date(timeIntervalSince1970: n.doubleValue / 1000)) }
        else { exp = ISO8601DateFormatter.millis.string(from: Date().addingTimeInterval(365 * 86400)) }
        return AccountSession(sessionToken: token, expiresAt: exp, user: user, refreshToken: nil)
    }

    /// 发登录邮件（确认按钮 + 6 位码）；返回等待号和要在屏幕上显示的配对数
    static func sendCode(email: String, locale: String?) async -> OtpSendResult {
        var body: [String: Any] = ["email": email.trimmingCharacters(in: .whitespaces).lowercased(), "app": AccountAPIConfig.app, "link": true]
        if let locale { body["locale"] = locale }
        do {
            let (status, json) = try await request("/v1/auth/otp/send", method: "POST", body: body, timeout: 30)
            if status >= 200, status < 300, let o = json as? [String: Any] {
                return .ok(pendingId: o["pendingId"] as? String, pick: (o["pick"] as? NSNumber)?.intValue)
            }
            if status == 429 { return .failed(tr("发得太频繁了，等一分钟再试。")) }
            if status == 400 { return .failed(tr("邮箱格式不对")) }
            // 上游邮件服务的英文原文不给用户看（准则 T）
            return .failed(tr("发送失败"))
        } catch {
            return .failed("network")
        }
    }

    /// 6 位码兜底
    static func verifyCode(email: String, code: String, locale: String?) async -> AccountResult {
        var body: [String: Any] = ["email": email.trimmingCharacters(in: .whitespaces).lowercased(),
                                   "code": code.trimmingCharacters(in: .whitespaces),
                                   "deviceId": deviceId, "platform": "ios"]
        if let locale { body["locale"] = locale }
        do {
            let (status, json) = try await request("/v1/auth/otp/verify", method: "POST", body: body, timeout: 30)
            if status >= 200, status < 300, let s = parseSession(json) { return .ok(s) }
            let c = errorCode(json)
            if status == 401 || c.hasPrefix("otp_") || c == "invalid_otp" {
                return .failed(error: tr("验证码不对或已过期，重新发一个。"), code: "otp_invalid")
            }
            return .failed(error: errorMessage(json, status: status), code: c.isEmpty ? "otp_failed" : c)
        } catch {
            return .failed(error: "network", code: "network")
        }
    }

    /// 原窗口轮询：409 等确认，401 已失效，200 登进
    static func pollEmailLink(pendingId: String, locale: String?) async -> EmailLinkPoll {
        var body: [String: Any] = ["pendingId": pendingId, "deviceId": deviceId, "platform": "ios"]
        if let locale { body["locale"] = locale }
        do {
            let (status, json) = try await request("/v1/auth/otp/verify", method: "POST", body: body, timeout: 15)
            if status == 409 { return .pending }
            if status == 401 || status == 400 { return .expired }
            if status >= 200, status < 300, let s = parseSession(json) { return .ok(s) }
            return .network
        } catch {
            return .network
        }
    }

    /// 会话还有效就返回最新用户；401 返回 nil（会话作废）；网络问题抛错
    static func verify(token: String) async throws -> (user: AccountUser, expiresAt: String?)? {
        let (status, json) = try await request("/v1/auth/session", method: "GET", token: token)
        if status == 401 { return nil }
        guard status == 200, let o = json as? [String: Any], let u = o["user"] as? [String: Any], let user = parseUser(u) else {
            throw URLError(.badServerResponse)
        }
        var exp: String?
        if let s = o["expiresAt"] as? String { exp = s }
        else if let n = o["expiresAt"] as? NSNumber { exp = ISO8601DateFormatter.millis.string(from: Date(timeIntervalSince1970: n.doubleValue / 1000)) }
        return (user, exp)
    }

    static func updateDisplayName(token: String, name: String) async -> Bool {
        guard let (status, _) = try? await request("/v1/auth/profile", method: "PATCH", token: token, body: ["name": name]) else { return false }
        return status >= 200 && status < 300
    }

    static func signOut(token: String) async {
        _ = try? await request("/v1/auth/logout", method: "POST", token: token)
    }

    /// 注销：服务端删账号 + 会话 + 查到同步文档；返回 nil 成功，否则错误码
    static func deleteAccount(token: String) async -> String? {
        do {
            let (status, json) = try await request("/v1/auth/account", method: "DELETE", token: token, timeout: 30)
            if status == 200 { return nil }
            let c = errorCode(json)
            return c.isEmpty ? "HTTP \(status)" : c
        } catch {
            return "network"
        }
    }

    // MARK: 查到同步文档（/v1/sync/chadao：客户端合并后整份写回）

    struct SyncDocument {
        var revision: String
        var updatedAt: String
        var blobs: [String: Any]
    }
    enum SyncFetch {
        case ok(SyncDocument?)
        case unauthorized
        case failed(String)
        case network
    }

    private static func parseDoc(_ json: Any?) -> SyncDocument? {
        guard let o = json as? [String: Any], let d = o["doc"] as? [String: Any] else { return nil }
        return SyncDocument(revision: (d["revision"] as? String) ?? "0", updatedAt: (d["updatedAt"] as? String) ?? "",
                            blobs: (d["blobs"] as? [String: Any]) ?? [:])
    }

    static func fetchSyncDocument(token: String) async -> SyncFetch {
        do {
            let (status, json) = try await request("/v1/sync/chadao", method: "GET", token: token, timeout: 30)
            if status == 401 || status == 403 { return .unauthorized }
            guard status == 200 else { return .failed(errorMessage(json, status: status)) }
            return .ok(parseDoc(json))
        } catch {
            return .network
        }
    }

    static func upsertSyncDocument(token: String, revision: String, blobs: [String: Any]) async -> SyncFetch {
        do {
            let (status, json) = try await request("/v1/sync/chadao", method: "PUT", token: token,
                                                   body: ["revision": revision, "blobs": blobs], timeout: 30)
            if status == 401 || status == 403 { return .unauthorized }
            guard status >= 200, status < 300 else { return .failed(errorMessage(json, status: status)) }
            return .ok(parseDoc(json))
        } catch {
            return .network
        }
    }
}
