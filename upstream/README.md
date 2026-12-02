# PureMac 源码快照

上游为 [momenbasel/PureMac](https://github.com/momenbasel/PureMac/tree/0e64c5ef45861bb7f9f8abb5d5623bb231d30d6d)，固定于提交 `0e64c5ef45861bb7f9f8abb5d5623bb231d30d6d`（版本 3.4.0）。原始文件放在 [PureMac/](PureMac/)，完整保留 [MIT 许可证与免责条款](PureMac/LICENSE)（`Copyright (c) 2026 PureMac Contributors`）。构建只读取本地快照，不下载网络依赖。下列路径相对于上游仓库的 `PureMac/` 目录：

| 本地文件 | 上游路径 | 作用 |
| --- | --- | --- |
| `DuplicateFinder.swift` | `Services/DuplicateFinder.swift` | 按长度、物理文件身份和 SHA-256 分组，清理前复核保留原件与选中副本 |
| `StorageExplorer.swift` | `Services/StorageExplorer.swift` | 可取消的只读目录遍历、分层汇总与跳过项计数 |
| `FileSize.swift` | `Logic/Utilities/FileSize.swift` | 计算已分配磁盘块、硬链接去重与可识别的 APFS 克隆共享块 |
| `LanguageFilesScanner.swift` | `Logic/Scanning/LanguageFilesScanner.swift` | 识别非首选语言资源，保留 Base、开发语言及系统/应用首选项 |
| `ProviderPaths.swift` | `Logic/Utilities/ProviderPaths.swift` | 保护 iCloud、File Provider 等云同步目录与状态路径 |

## 本地补丁

- [`patches/standalone-language.patch`](../patches/standalone-language.patch)：移除读取失败时对上游全局日志对象的依赖，使其可独立编译。
- [`patches/duplicate-enumerator.patch`](../patches/duplicate-enumerator.patch)：仅在真正的云占位目录上跳过子树，避免在普通符号链接上误调用 `skipDescendants()` 而跳过同层紧邻的真实目录。

本仓库仅编译上述五份源码快照以及自有界面、恢复记录与登录项代码，不分发 PureMac 安装包，也未接入其其他维护任务或后台调度。
