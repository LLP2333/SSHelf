import Foundation

public struct SSHKeyword: Sendable, Identifiable {
    public var id: String { name }
    public let name: String
    public let summary: String
    /// Suggested values, if the option takes a fixed set.
    public let choices: [String]

    init(_ name: String, _ summary: String, _ choices: [String] = []) {
        self.name = name
        self.summary = summary
        self.choices = choices
    }
}

public enum SSHKeywords {
    static let yesNo = ["yes", "no"]

    public static let all: [SSHKeyword] = [
        SSHKeyword("HostName", "实际连接的主机名或 IP"),
        SSHKeyword("User", "登录用户名"),
        SSHKeyword("Port", "端口，默认 22"),
        SSHKeyword("IdentityFile", "私钥文件路径，可写多行"),
        SSHKeyword("IdentitiesOnly", "只使用 IdentityFile 指定的密钥，不尝试 agent 里的其他密钥", yesNo),
        SSHKeyword("ProxyJump", "通过跳板机连接，例如 bastion 或 user@host:port"),
        SSHKeyword("ProxyCommand", "用命令建立连接，例如 nc -X 5 -x 127.0.0.1:1080 %h %p"),
        SSHKeyword("ForwardAgent", "把本地 ssh-agent 转发到远端", yesNo),
        SSHKeyword("ForwardX11", "转发 X11", yesNo),
        SSHKeyword("LocalForward", "本地端口转发：本地端口 目标主机:端口"),
        SSHKeyword("RemoteForward", "远程端口转发：远端端口 本地主机:端口"),
        SSHKeyword("DynamicForward", "在本地端口开 SOCKS 代理"),
        SSHKeyword("ServerAliveInterval", "每隔多少秒发送心跳，防止空闲断线"),
        SSHKeyword("ServerAliveCountMax", "心跳无响应多少次后断开"),
        SSHKeyword("ConnectTimeout", "连接超时秒数"),
        SSHKeyword("ConnectionAttempts", "连接重试次数"),
        SSHKeyword("Compression", "启用压缩", yesNo),
        SSHKeyword("ControlMaster", "复用连接", ["auto", "autoask", "yes", "no", "ask"]),
        SSHKeyword("ControlPath", "复用连接的 socket 路径，例如 ~/.ssh/cm-%r@%h:%p"),
        SSHKeyword("ControlPersist", "主连接关闭后保持多久，例如 10m"),
        SSHKeyword("StrictHostKeyChecking", "主机密钥校验策略", ["ask", "accept-new", "yes", "no"]),
        SSHKeyword("UserKnownHostsFile", "known_hosts 文件路径"),
        SSHKeyword("HashKnownHosts", "写入 known_hosts 时对主机名做哈希", yesNo),
        SSHKeyword("UseKeychain", "macOS：把私钥口令存进钥匙串", yesNo),
        SSHKeyword("AddKeysToAgent", "首次使用时自动把密钥加入 agent", ["yes", "no", "ask", "confirm"]),
        SSHKeyword("IdentityAgent", "指定 agent socket，例如 1Password 的 agent"),
        SSHKeyword("CertificateFile", "证书文件路径"),
        SSHKeyword("PreferredAuthentications", "认证方式优先级，例如 publickey,password"),
        SSHKeyword("PubkeyAuthentication", "允许公钥认证", yesNo),
        SSHKeyword("PasswordAuthentication", "允许密码认证", yesNo),
        SSHKeyword("KbdInteractiveAuthentication", "允许键盘交互认证", yesNo),
        SSHKeyword("RequestTTY", "是否请求 TTY", ["yes", "no", "force", "auto"]),
        SSHKeyword("RemoteCommand", "登录后在远端执行的命令"),
        SSHKeyword("SendEnv", "发送本地环境变量到远端"),
        SSHKeyword("SetEnv", "在远端设置环境变量，例如 FOO=bar"),
        SSHKeyword("LogLevel", "日志级别", ["QUIET", "FATAL", "ERROR", "INFO", "VERBOSE", "DEBUG", "DEBUG1", "DEBUG2", "DEBUG3"]),
        SSHKeyword("AddressFamily", "地址族", ["any", "inet", "inet6"]),
        SSHKeyword("BindAddress", "本地绑定地址"),
        SSHKeyword("TCPKeepAlive", "TCP 层保活", yesNo),
        SSHKeyword("ExitOnForwardFailure", "端口转发失败时退出", yesNo),
        SSHKeyword("GatewayPorts", "允许其他主机连接本地转发端口", yesNo),
        SSHKeyword("Ciphers", "加密算法列表"),
        SSHKeyword("KexAlgorithms", "密钥交换算法列表"),
        SSHKeyword("HostKeyAlgorithms", "主机密钥算法列表"),
        SSHKeyword("PubkeyAcceptedAlgorithms", "可接受的公钥算法列表"),
        SSHKeyword("MACs", "MAC 算法列表"),
        SSHKeyword("HostKeyAlias", "在 known_hosts 中使用的别名"),
        SSHKeyword("CanonicalizeHostname", "规范化主机名", ["yes", "no", "always"]),
        SSHKeyword("CanonicalDomains", "规范化时尝试的域名后缀"),
        SSHKeyword("Include", "引入其他配置文件，支持通配符"),
        SSHKeyword("VisualHostKey", "连接时显示主机密钥的 ASCII 图案", yesNo),
        SSHKeyword("UpdateHostKeys", "自动更新 known_hosts 里的主机密钥", ["yes", "no", "ask"]),
        SSHKeyword("ClearAllForwardings", "清除所有端口转发设置", yesNo),
        SSHKeyword("EscapeChar", "转义字符，默认 ~"),
        SSHKeyword("SessionType", "会话类型", ["none", "subsystem", "default"]),
        SSHKeyword("StdinNull", "把标准输入重定向到 /dev/null", yesNo),
        SSHKeyword("ForkAfterAuthentication", "认证后转入后台", yesNo),
    ]

    private static let byName: [String: SSHKeyword] = Dictionary(
        all.map { ($0.name.lowercased(), $0) }, uniquingKeysWith: { a, _ in a }
    )

    public static func lookup(_ name: String) -> SSHKeyword? { byName[name.lowercased()] }

    /// Correct capitalization for a known keyword, or the input unchanged.
    public static func canonical(_ name: String) -> String { lookup(name)?.name ?? name }

    public static func suggestions(for prefix: String) -> [SSHKeyword] {
        let p = prefix.lowercased()
        if p.isEmpty { return all }
        return all.filter { $0.name.lowercased().hasPrefix(p) }
            + all.filter { !$0.name.lowercased().hasPrefix(p) && $0.name.lowercased().contains(p) }
    }
}
