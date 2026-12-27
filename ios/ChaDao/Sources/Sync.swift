import Foundation
import SwiftUI

// MARK: - 云端同步
//
// Josh 2026-09-22：「可同步，这些都实现了吗」「个人信息这些，包括日程，收藏，所有的用户信息」。
//
// **本地优先**：不登录全功能照用，数据一直以本机那份为准；登录之后才多一层云端备份。
// 一个用户一行（`chadao_sync_documents`，和 01AskBible 的 member_reading_sync_documents 同一套写法），
// 整份 `UserData` 放 `blobs.userdata`。
//
// 合并规则：**同一条记录取 `updated` 晚的那份**（UserData.merge），所以两台设备各改各的不会互相抹掉。
// 顺序永远是「先拉下来合并，再把合并后的整份推上去」—— 推上去的那份已经含有对方的改动。

@MainActor
final class SyncEngine: ObservableObject {
    enum State: Equatable {
        case idle
        case syncing
        case done(Date)
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    /// 上次同步成功的时间，显示用
    @AppStorage("lastSyncAt") private var lastSyncAt: Double = 0

    var lastSync: Date? { lastSyncAt > 0 ? Date(timeIntervalSince1970: lastSyncAt) : nil }

    private var running = false

    /// 拉 → 合并 → 推。没登录直接返回。
    func sync(account: AccountStore, user: UserData) async {
        guard !running, account.user != nil else { return }
        running = true
        state = .syncing
        defer { running = false }

        guard let token = await account.ensureFreshToken() else {
            state = .failed(tr("登录已过期，请重新登录"))
            return
        }

        // 1) 拉
        switch await AccountAPI.fetchSyncDocument(token: token) {
        case .unauthorized:
            state = .failed(tr("登录已过期，请重新登录"))
            return
        case .network:
            state = .failed(tr("网络连接失败，请稍后再试。"))
            return
        case .failed(let m):
            state = .failed(m)
            return
        case .ok(let doc):
            if let blob = doc?.blobs["userdata"], let remote = Self.decode(blob) {
                user.merge(remote)
            }
        }

        // 2) 推（合并之后的整份）
        guard let payload = Self.encode(user.snapshot()) else {
            state = .failed(tr("本机数据编码失败"))
            return
        }
        let now = Date()
        switch await AccountAPI.upsertSyncDocument(
            token: token,
            revision: UUID().uuidString,
            blobs: ["userdata": payload]
        ) {
        case .ok:
            lastSyncAt = now.timeIntervalSince1970
            state = .done(now)
        case .unauthorized:
            state = .failed(tr("登录已过期，请重新登录"))
        case .network:
            state = .failed(tr("网络连接失败，请稍后再试。"))
        case .failed(let m):
            state = .failed(m)
        }
    }

    /// 退出登录时忘掉「上次同步」——换个人登进来不该看到上一个人的时间
    func forget() {
        lastSyncAt = 0
        state = .idle
    }

    // MARK: JSON 转接
    //
    // `UserData.File` 里的字典键是 VerseKey / QKey 这类结构体，JSONEncoder 会编成数组；
    // 两端都是同一套 Swift 类型，原样round-trip 没问题（本机 userdata.json 一直就是这么存的）。

    private static func encode(_ f: UserData.File) -> Any? {
        guard let data = try? JSONEncoder().encode(f) else { return nil }
        return try? JSONSerialization.jsonObject(with: data)
    }

    private static func decode(_ any: Any) -> UserData.File? {
        guard let data = try? JSONSerialization.data(withJSONObject: any) else { return nil }
        return try? JSONDecoder().decode(UserData.File.self, from: data)
    }
}
