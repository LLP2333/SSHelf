<p align="center"><img src="Assets/AppIcon-1024.png" width="128" alt="SSHelf icon"></p>

# SSHelf

一个用来管理 `~/.ssh/config` 的 macOS 原生应用（SwiftUI）。

## 功能

- **不破坏原文件**：注释、空行、缩进、`Key=Value` 写法都原样保留，只重写你改过的那几行
- 侧边栏列出所有 `Host` / `Match`，以及 `Include` 引入的文件；支持搜索、拖动排序、复制、删除
- 表单编辑常用字段（HostName、User、Port、IdentityFile、ProxyJump、ForwardAgent），其他选项用表格编辑，选项名可自动补全
- 原文模式：直接编辑整个文件，和表单实时同步
- 保存前先显示 diff；写入是原子操作，保持文件权限（新文件为 600），会跟随符号链接；每次保存前备份到 `~/Library/Application Support/SSHelf/Backups`
- 检测外部修改：没有未保存改动时自动重新载入，有冲突时提示
- 工具：`ssh -G` 查看最终生效的配置、测试连接、在终端中打开

## 构建

需要 Xcode 16 及以上（macOS 15+）。

```bash
./scripts/build-app.sh      # 生成 build/SSHelf.app
open build/SSHelf.app
```

开发时可以直接运行 `swift run SSHelf`，或用 Xcode 打开 `Package.swift`。

## 测试

```bash
swift test
```

## 结构

- `Sources/SSHConfigKit`：解析器与文档模型（保留原格式的解析、编辑、diff、文件读写），不依赖 UI
- `Sources/SSHelf`：SwiftUI 应用

## 许可证

[MIT](LICENSE)
