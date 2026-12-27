// 用途：一次性无损读取旧版原生 Documents/userdata.json，供轻壳内核导入合并。
import Foundation

enum LegacyDataMigrator {
    private static let migratedKey = "chadao.legacy.userdata.migrated.v1"

    static func importPayload() -> [String: Any] {
        let url = URL.documentsDirectory.appending(path: "userdata.json")
        guard FileManager.default.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url),
              !data.isEmpty else {
            return ["imported": false, "hasLegacyData": false]
        }

        let already = UserDefaults.standard.bool(forKey: migratedKey)
        if let jsonObj = try? JSONSerialization.jsonObject(with: data) {
            UserDefaults.standard.set(true, forKey: migratedKey)
            return [
                "imported": true,
                "hasLegacyData": true,
                "previouslyImported": already,
                "data": jsonObj,
            ]
        }
        if let raw = String(data: data, encoding: .utf8) {
            UserDefaults.standard.set(true, forKey: migratedKey)
            return [
                "imported": true,
                "hasLegacyData": true,
                "previouslyImported": already,
                "rawJson": raw,
            ]
        }
        return ["imported": false, "hasLegacyData": false]
    }
}
