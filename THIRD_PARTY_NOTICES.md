# Third-Party Notices

本仓库及构建产物包含以下第三方开源项目的源码快照，并完整保留原作者的许可证、版权行与免责条款。

## 1. PureMac (`momenbasel/PureMac`)

- **来源**：<https://github.com/momenbasel/PureMac>
- **版本 / 提交**：3.4.0（`0e64c5ef45861bb7f9f8abb5d5623bb231d30d6d`）
- **许可证**：MIT License
- **版权**：`Copyright (c) 2026 PureMac Contributors`
- **本仓库文件范围**：
  - `upstream/PureMac/DuplicateFinder.swift`（源自上游 `PureMac/Services/DuplicateFinder.swift`，构建时应用 `patches/duplicate-enumerator.patch`）
  - `upstream/PureMac/StorageExplorer.swift`（源自上游 `PureMac/Services/StorageExplorer.swift`）
  - `upstream/PureMac/FileSize.swift`（源自上游 `PureMac/Logic/Utilities/FileSize.swift`）
  - `upstream/PureMac/LanguageFilesScanner.swift`（源自上游 `PureMac/Logic/Scanning/LanguageFilesScanner.swift`，构建时应用 `patches/standalone-language.patch`）
  - `upstream/PureMac/ProviderPaths.swift`（源自上游 `PureMac/Logic/Utilities/ProviderPaths.swift`）
  - `upstream/PureMac/LICENSE`（原样保留，构建时同步复制到 `磁盘管家.app/Contents/Resources/PureMac-LICENSE`）

### 原始许可证与免责条款原文（`upstream/PureMac/LICENSE`）

```text
MIT License

Copyright (c) 2026 PureMac Contributors

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```
