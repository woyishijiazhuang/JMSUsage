import Foundation

// MARK: - Models

struct Usage: Codable {
    var limitBytes: Int64
    var usedBytes: Int64
    var resetDay: Int
    var fetchedAt: Date
}

struct JMSConfig {
    let service: String
    let id: String
    /// 首选 API / 后台域名（如 justmysocks5.net），nil 表示用默认顺序
    let host: String?
    /// 用户显式填写的前缀域名（用于设置弹窗回填，避免把订阅链接自动推断的域名误填进去）
    let explicitPrefix: String?
    /// 原始订阅链接（用于设置弹窗回填）
    let urlString: String?
}

enum FetchError: LocalizedError {
    case badStatus(Int)
    case badPayload

    var errorDescription: String? {
        switch self {
        case .badStatus(let code): return "服务器返回 HTTP \(code)"
        case .badPayload: return "返回数据格式异常"
        }
    }
}
