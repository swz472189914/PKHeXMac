# PKHeX for Mac · SwiftUI Preview

非官方 macOS 客户端：SwiftUI 原生界面 + 本机 C# 辅助进程 + PKHeX.Core。无需服务器，存档内容不会上传。

## 第一版功能

- 打开 PKHeX.Core 可识别的已解密游戏存档，浏览队伍和盒子。
- 搜索当前盒子的名称、昵称和图鉴编号。
- 查看属性、招式、努力值和真实 PKHeX 合法性报告。
- 修改已有宝可梦的昵称、等级、亲密度；第三世代及以后可编辑个体值。
- 应用修改到内存，再另存为**新文件**；不覆盖原存档或任何已有文件。
- 演示模式无需自备存档；生成的数据不保证合法、不可导出，也不是可游玩的存档。
- 编辑校验失败或游戏锁定的位置会被拒绝；切换、打开其他存档、关闭窗口前会提示未保存编辑。

## 运行

要求 macOS 14+、Xcode Command Line Tools（Swift 6+）。构建脚本在没有 .NET 时会下载项目本地的 .NET 10 SDK；应用会内置运行时，运行时不需另装 .NET。

```bash
git clone --recurse-submodules https://github.com/swz472189914/PKHeXMac.git
cd PKHeXMac
bash scripts/build.sh
bash scripts/test.sh
open "dist/PKHeX for Mac.app"
```

`Upstream` 是固定在 `393742353e7f679f5be8838b30acfd362e05bf98` 的 Git 子模块。已有工作副本可执行 `git submodule update --init --recursive` 补齐上游源码。Git 仓库不包含 .NET SDK、编译产物或个人游戏存档。

只为当前机器架构构建：Apple Silicon 为 arm64，Intel 为 x64。可在 Xcode 中打开 `Package.swift` 阅读/开发；运行预览请使用打包好的 `.app`。

## 使用

1. 点击“先看看演示”，或按 ⌘O 打开自己的存档。
2. 在左侧切换盒子，点击宝可梦查看详情。
3. 修改右侧基础字段，点击“应用修改”（⇧⌘S）。
4. 按 ⌘S 另存为一个不存在的新文件名。

修改昵称会设置自定义昵称标记；等级修改会更新经验值，队伍能力数据会相应重算，当前 HP 不会被自动治愈。仅改昵称不会把经验值取整到当前等级起点。不会自动修改训练家、图鉴或获得记录。

## 结构与验证

- `Sources/PKHeXMac`：SwiftUI 界面、数据模型和串行 JSONL 桥接。
- `Bridge`：存档会话及校验，直接引用上游核心库，未修改上游代码。
- `Tests/PKHeXMacTests`：真实 Swift → 打包 C# 进程的通信测试及编辑校验。
- `Bridge/SelfTest.cs`：生成第六世代测试文件，验证解析、修改、导出、校验和、源文件不变、失败事务、队伍能力和已有文件保护。
- `scripts/build.sh`：构建 `.app` 并做本地 ad-hoc 签名。

## 限制与安全

这是预览，不是完整 PKHeX：未实现创建/删除/移动宝可梦、修改物种/招式/努力值、背包、训练家或神秘礼物编辑。尚未对所有游戏格式进行真实存档回归测试；第一、二世代个体值只读。上游支持不代表每种格式都已在这个客户端验证。

原存档校验失败时会警告，但仍可浏览；另存可能重新计算校验和，不能据此判断原文件已被修复。合法性检查通过不代表官方认可，也不保证联网安全。请始终独立备份存档。

应用未启用 App Sandbox，未做 Developer ID 签名或公证；ad-hoc 签名只用于本机试用，外部分发需要另行处理签名、公证和 GPL 对应源码义务。运行时由本机子进程承载，意外退出后需要重启应用，未导出的修改会丢失。

## 许可

GPL-3.0-or-later。参见 `LICENSE` 和 `THIRD_PARTY_NOTICES.md`。原项目：https://github.com/kwsch/PKHeX。
