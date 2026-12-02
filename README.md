# 磁盘管家 · `desk-disk-care`

原生 macOS 磁盘空间分析与可恢复清理应用，用于替代 CleanMyMac 的日常空间排查、缓存与重复文件清理以及应用残留查看。本项目独立维护，与 CleanMyMac 及 MacPaw 无关，不使用其图标、截图或商标。

**安全优先设计**：默认不预选任何项目；所有清理动作都只**移入系统废纸篓**，绝不清空废纸篓、绝不静默永久删除；每次移动都记录原路径与文件身份（设备号 / inode），可在「恢复记录」中逐项放回。

## 界面预览

| 智能呵护 | 垃圾清理 | 应用程序 |
| --- | --- | --- |
| ![智能呵护](docs/screenshots/overview.png) | ![垃圾清理](docs/screenshots/junk.png) | ![应用程序](docs/screenshots/apps.png) |

| 整理杂乱 | 空间透镜 |
| --- | --- |
| ![整理杂乱](docs/screenshots/clutter.png) | ![空间透镜](docs/screenshots/lens.png) |

## 功能与边界

| 模块 | 能做什么 | 保护与边界 |
| --- | --- | --- |
| **智能呵护 / 垃圾清理** | 扫描当前用户缓存、用户日志与应用内非首选语言资源 | 运行中应用对应的缓存与日志自动锁定，执行移动前会二次复检；`com.apple.*` 系统组件缓存与已签名应用语言资源仅供查看 |
| **空间透镜** | 用圆环与逐级目录列表展示各子目录实际磁盘占用（处理硬链接去重） | 跳过符号链接，不为查重下载云文件；主目录第一层与含跳过项的目录自动锁定并给出原因 |
| **整理杂乱 / 重复文件** | 在选定目录找出 ≥100 MiB 的大文件、≥180 天未修改的旧文件，以及按 SHA-256 判定的重复文件 | 重复文件每组自动锁定一份原件，移动前重新校验内容；同名不同内容不会误判；选中文稿/桌面/图片/影片/音乐文件时弹出个人文件提醒 |
| **应用程序** | 列出全机与用户 `Applications` 中的应用、版本及同 Bundle ID 的专属缓存、日志、偏好与支持目录 | 逐项手动勾选，请先退出目标应用；共享或归属未明的支持数据仅查看 |
| **登录与后台** | 只读列出登录项、用户代理、系统代理/守护进程与系统配置 | 本应用不会修改真实启动项，如需调整请点击跳转「系统登录项设置」 |
| **恢复记录** | 逐项放回由本应用移入废纸篓的文件或目录 | 校验废纸篓内对象身份与原父目录；遇到同名占位文件时拒绝覆盖并保留两份；清空系统废纸篓后无法恢复 |
| **菜单栏入口** | 显示启动数据卷可用空间（每 30 秒刷新），快捷重开主窗口或进入恢复记录 | 仅读本地卷容量，不联网、不上传数据 |

> **提醒**：移入废纸篓后文件仍占用磁盘空间；清空废纸篓后，对应记录将无法通过本应用恢复。本应用不包含恶意软件查杀、系统级特权清理、邮件附件清理与云盘配额清理。

## 支持的系统与芯片

- **系统**：macOS 14.0（Sonoma）及更高版本
- **芯片**：Apple Silicon（arm64）与 Intel（x86_64）均可在对应本机直接编译运行

## 依赖与构建

### 环境依赖

- Xcode 或 Xcode Command Line Tools（提供 `swiftc`、`patch`、`codesign`、`PlistBuddy`）
- `python3`（用于生成隔离测试样本）
- 构建全程离线，仅编译仓内自有源码与固定 PureMac 源码快照。

### 一条命令构建

```sh
git clone https://github.com/VOLLERos/desk-disk-care.git
cd desk-disk-care
./build.sh
```

构建完成后会在仓库根目录生成 `磁盘管家.app`。默认使用 ad-hoc 签名（`SIGN_ID="-"`）和 Bundle ID `dev.desk.disk-care`。

如需固定自己的 Apple Development 证书或自定义 Bundle ID（避免重建后重设完全磁盘访问权限），可复制配置模板：

```sh
cp config.local.sh.example config.local.sh
# 编辑 config.local.sh 设置 SIGN_ID / DEVELOPMENT_TEAM / APP_ID_PREFIX
./build.sh
```

也支持直接通过环境变量覆盖：

```sh
SIGN_ID="Apple Development: ..." APP_ID_PREFIX="com.example" ./build.sh
```

## 快速上手（只扫自建测试目录）

建议首次体验**先使用内置脚本创建隔离的样本目录**，完全不触碰你的真实主目录，即可安全体验扫描、预览、移入废纸篓与一键放回：

```sh
# 1. 在 tests/runs/ 下创建一个临时样本主目录
SAMPLE_HOME=$(python3 tests/fixture.py)
echo "测试样本目录: $SAMPLE_HOME"

# 2. 用 --fixture 参数启动磁盘管家，将扫描与恢复记录完全限定在该样本目录内
./磁盘管家.app/Contents/MacOS/DiskCare --fixture "$SAMPLE_HOME"
```

在打开的窗口里你可以依次尝试：
1. 进入「空间透镜」或「垃圾清理」点击「扫描」，查看样本缓存、锁定项与空间占比；
2. 勾选样本缓存 `org.example.harborsample`，点击「移到废纸篓…」并确认；
3. 切到左下角「恢复记录」，点击「放回」，文件会按原路径完整恢复。

也可以在终端直接运行自动化验证（仅操作 `tests/runs/` 下新建的样本目录，对系统目录只做只读容量比对）：

```sh
./tests/check.sh
```

体验结束后退出应用并清理临时样本目录即可：

```sh
rm -rf tests/runs
```

确认熟悉流程后，日常使用可直接 `open './磁盘管家.app'`（或将其复制到 `/Applications`）。

## 所需权限与数据存储

- **默认权限**：无需管理员密码、无需安装特权助手、无需网络访问，可直接扫描当前用户可读的目录。
- **完全磁盘访问（按需可选）**：如果扫描时 macOS 提示部分受保护目录无法读取，可按需在「系统设置 → 隐私与安全性 → 完全磁盘访问权限」中为「磁盘管家」开启授权，然后重新扫描。
- **恢复记录位置**：日常模式下每条记录以独立 JSON 保存在 `~/Library/Application Support/磁盘管家/恢复记录/`；使用 `--fixture` 样本模式时保存在样本目录内部。

## 卸载

1. 在菜单栏或主窗口按 `⌘Q` 退出磁盘管家。
2. 删除 `磁盘管家.app`（及复制到 `/Applications` 的副本）。
3. 可选清理本地恢复记录与偏好设置：

```sh
rm -rf "$HOME/Library/Application Support/磁盘管家"
defaults delete dev.desk.disk-care 2>/dev/null || true
```

## 许可证与第三方说明

- 本仓库自有代码采用 **MIT License**（`Copyright (c) 2026 LD`），全文见 [LICENSE](LICENSE)。
- 内含来自 `momenbasel/PureMac` 3.4.0（`0e64c5ef45861bb7f9f8abb5d5623bb231d30d6d`）的五份 MIT 源码及两份本地补丁，完整保留 `Copyright (c) 2026 PureMac Contributors` 的许可证与免责条款，详见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) 和 [upstream/README.md](upstream/README.md)。构建产物 `磁盘管家.app/Contents/Resources/` 内会随包附带 `LICENSE.txt`、`THIRD_PARTY_NOTICES.md` 与 `PureMac-LICENSE`。
