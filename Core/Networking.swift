import Foundation

// MARK: - Networking

func parseUsagePayload(_ data: Data) -> Usage? {
    guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
    func toInt64(_ v: Any?) -> Int64? {
        if let n = v as? NSNumber {
            if CFGetTypeID(n) == CFBooleanGetTypeID() { return nil }
            return n.int64Value
        }
        if let s = v as? String { return Int64(s) }
        return nil
    }
    guard let limit = toInt64(obj["monthly_bw_limit_b"]),
          let used = toInt64(obj["bw_counter_b"]),
          let day = toInt64(obj["bw_reset_day_of_month"]),
          limit > 0, used >= 0, (1...31).contains(Int(day)) else {
        return nil
    }
    return Usage(limitBytes: limit, usedBytes: used, resetDay: Int(day), fetchedAt: Date())
}

/// 依次尝试：系统代理 + 主域名 → 本地 7897 代理 + 主域名 → 备用域名。JMS 的流量计数在服务端，统计范围为整个账号。
func fetchUsage(config: JMSConfig, completion: @escaping (Result<Usage, Error>) -> Void) {
    var hosts = ["justmysocks6.net", "justmysocks5.net", "justmysocks.net"]
    if let preferred = config.host, !preferred.isEmpty {
        hosts.removeAll { $0 == preferred }
        hosts.insert(preferred, at: 0)
    }
    let proxies: [String?] = [nil, "127.0.0.1:7897"]

    func makeURL(host: String) -> URL? {
        var c = URLComponents()
        c.scheme = "https"
        c.host = host
        c.path = "/members/getbwcounter.php"
        c.queryItems = [
            URLQueryItem(name: "service", value: config.service),
            URLQueryItem(name: "id", value: config.id),
        ]
        return c.url
    }

    func attempt(hostIndex: Int, proxyIndex: Int, lastError: Error?) {
        if hostIndex >= hosts.count {
            completion(.failure(lastError ?? FetchError.badPayload))
            return
        }
        guard proxyIndex < proxies.count else {
            attempt(hostIndex: hostIndex + 1, proxyIndex: 0, lastError: lastError)
            return
        }
        guard let url = makeURL(host: hosts[hostIndex]) else {
            attempt(hostIndex: hostIndex + 1, proxyIndex: 0, lastError: FetchError.badPayload)
            return
        }
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 9
        cfg.timeoutIntervalForResource = 12
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.urlCache = nil

        if let proxy = proxies[proxyIndex],
           let colon = proxy.lastIndex(of: ":") {
            let host = String(proxy[..<colon])
            let portStr = String(proxy[proxy.index(after: colon)...])
            if let port = Int(portStr) {
                cfg.connectionProxyDictionary = [
                    "HTTPEnable": 1, "HTTPProxy": host, "HTTPPort": port,
                    "HTTPSEnable": 1, "HTTPSProxy": host, "HTTPSPort": port,
                ]
            }
        }

        let session = URLSession(configuration: cfg)
        var req = URLRequest(url: url)
        req.setValue("JMSUsageWidget/1.0", forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        func next(_ error: Error) {
            if proxyIndex + 1 < proxies.count {
                attempt(hostIndex: hostIndex, proxyIndex: proxyIndex + 1, lastError: error)
            } else {
                attempt(hostIndex: hostIndex + 1, proxyIndex: 0, lastError: error)
            }
        }

        let via = proxies[proxyIndex] ?? "system"
        session.dataTask(with: req) { data, resp, err in
            defer { session.finishTasksAndInvalidate() }
            if let err = err {
                log("fetch failed host=\(hosts[hostIndex]) via=\(via): \(err.localizedDescription)")
                if (err as? URLError)?.code == .cancelled {
                    completion(.failure(err))
                    return
                }
                next(err)
                return
            }
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard code == 200, let data = data else {
                log("bad response host=\(hosts[hostIndex]) via=\(via) code=\(code)")
                next(FetchError.badStatus(code))
                return
            }
            guard let usage = parseUsagePayload(data) else {
                log("payload missing or invalid fields host=\(hosts[hostIndex]) via=\(via)")
                next(FetchError.badPayload)
                return
            }
            log("fetch ok host=\(hosts[hostIndex]) via=\(via) used=\(usage.usedBytes) limit=\(usage.limitBytes) resetDay=\(usage.resetDay)")
            completion(.success(usage))
        }.resume()
    }

    attempt(hostIndex: 0, proxyIndex: 0, lastError: nil)
}
