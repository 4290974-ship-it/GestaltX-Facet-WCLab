# GestaltX 1.2.4 合并版说明（Facet 0.2.6 + WCLab 2.0.5）

本仓库是 **GestaltX 1.2.4 锁屏修复版** 的源码级合并构建：

- 底座：GestaltX 1.2.4（含锁屏 `ConfigurationProfiles` 直接书签修复）
- 功能来源：Facet 0.2.6（不是 0.4.4）、WCLab 2.0.5
- 分支：`main`
- 合并源码仓库：<https://github.com/4290974-ship-it/GestaltX-Facet-WCLab>

## 界面与功能

原 GestaltX 的“工具 / MG 控制 / 备份 / 关于”保留。新增两个标签：

### Facet 标签（`GestaltX/Modules/Facet`）

钱包卡面（含 53 个内置卡面、皮肤包、批量应用与卡面备份）、AirDrop 永久“所有人”、Apple Watch 跨版本配对、液态玻璃细节开关与透明度预览、CarPlay 壁纸、锁屏密码键盘主题、自定义应用图标与批量导入、AI 桌面整理（可配置 OpenAI 兼容接口）、应用角标、状态栏（双卡 / 电池 / 信号 / 时钟）、原生相机隐藏开关、系统隐藏开关、通话录音提示音静音、配置导入导出，以及 Facet 各工具的就地备份中心。

### 微信（WCLab）标签（`GestaltX/Modules/WCLab`）

33 个精选微信实验开关（界面与视觉 / 聊天体验 / 朋友圈 / 实用功能 / 实验性）、实验键浏览器、远程与本地配置、灰度配置导入导出、热更新管理、动态配置 `+ 菜单`、实验缓存备份与锁定、聊天彩蛋，以及多开微信容器与账号目录选择。

## 去重与取舍

- **通知音**：WCLab 的通知音界面不移植；使用 GestaltX 原有的“应用音频库”（扫描范围更广，带采集、转码与备份）。
- **启动图**：WCLab 的启动图界面不移植；使用 GestaltX 原有的“应用启动图”。
- **外壳与基础设施**：Facet 的关于页、首次欢迎、日志页、Token 页面、NeoSpring 不移植；WCLab 的关于、引导、StarPrompt、沙盒设置页不移植。统一使用 GestaltX 的关于页、日志、NeoSpring、Token 管理、App Group 与访问路线。
- **访问层**：WCLab 2.0.5 自带的 hotd0g 载体在 iOS 27.3 失效，其 `hotd0g` 实现不再编译；`WCHotd0g.h` API 由新的 `WCHotd0g.m` 适配到 `GXCustomizationAccess`。WCLab 的 `worse_query.m` 不编译，复用 GestaltX 的 `worse_query.m`。
- **Facet 访问层**：Facet 自带的 `Hotd0g`/`Hotd0gShim` 仍保留并用于 Facet 工具（其原实现已经包含直接书签回退）。本次没有把 Facet 的访问层改写为 GestaltX 访问层，这是有意降低移植风险，不是功能缺失。
- **未包含**：Facet 的 App Intents / 快捷指令 / 控制中心小组件扩展（`FacetWidgets`）未包含，因为没有新增扩展 target；WCLab 的 TrollStore 无沙盒 `.tipa` 版本未包含。Facet 的 `BadgeIntents.swift` 也未编译。
- **未重命名**：Facet 的卡面/图标/桌面等数据目录、备份目录保持原路径，便于已有就地备份继续使用。Facet 的 Bundle ID 仍是 `com.huami.gestultx`（GestaltX 的 ID），因此旧 Facet 容器内的应用本地数据不会自动迁移；系统的就地备份（如 `SpringBoard/.facet-*`）仍可读取。

## 本次修复

1. **锁屏文字直接书签路线写入源码**  
   `GXCustomizationAccess acquirePath:` 和 `GXHotd0gAccess acquirePath:route:detail:` 对 `/private/var/containers/...` 使用普通书签路线；直接书签校验接受同设备/同 inode 的别名（如 `/var` 与 `/private/var`），仍拒绝解析到无关路径的 token。此前这两处仅存在于二进制补丁中。详见 `HOTD0G_ROUTE.md`。
2. **WCLab iOS 27.3 访问修复**  
   WCLab 的路径授权全部经由 GestaltX 访问层；直接使用 `WCHotd0gGrant` 的旧调用无需改写。`WCPreferredContainer` / 容器树授权保留；容器树授权由原来的一次性 `dispatch_once` 改为失败可重试。精确的 `/private/var/mobile/Containers` 根授权也加入了 PhotosFileProvider 路线。
3. **避免重复的直接书签超时**  
   在 Auto 模式下，直接书签失败后不再通过 `GXHotd0gAccess` 重复同一路线；手动 `hotd0g` 返回错误，手动 `worse_query` 不再被静默切到 hotd0g。
4. **Facet SpringBoard 还原保护**  
   `SpringBoardModel.restoreOriginal` 在 iOS 27+（沙盒环境）跳过不可写的 `.springboard` 域，避免旧备份导致整批还原失败。
5. **JSON 配置打开**  
   从“文件”或其他 App 以文件方式打开 `.json` 时，不再被 GestaltX 的 plist 导入器截获；会切换到微信标签并经 `WCLabIncomingConfigInbox` 交给 WCLab 的配置确认界面。通过 GestaltX 分享扩展发送 JSON 仍走 GestaltX 的分享收件箱；WCLab 页面内的“导入实验配置”始终可用。
6. **本地化**  
   - GestaltX 原有的 **73** 个缺失 key 已补齐：24 个拨号主题 key 来自诊断版中文资源，49 个为本次人工翻译；全部有简体中文。
   - 合并 Facet（832 个 key）与 WCLab（548 个 key）的完整目录；总 catalog 为 **1,899 个 key × 11 个 locale = 20,889 条值**。
   - 新增模块的非中文小语种缺译时回退英文；简体中文覆盖所有新增界面（少量品牌/技术词如 `Facet`、`WCLab`、`App Group` 保留原文）。
   - WCLab 繁体中文对 `zh-Hant-TW` / `zh-Hant-HK` 做归一映射，不再误回落到简体。
   - 修复 WCLab `Text("All")` 缺译。
7. **构建脚本**  
   两个 shell 脚本在 Git 索引中设为可执行；工作流在编译前运行本地化测试。设备控制台的 Rust/aws-lc 产物改为在构建成功后立即写缓存，避免 App 编译失败时每次重编 Rust 依赖。
8. **Xcode 27 成员导入可见性**  
   GestaltX 工程启用了 `SWIFT_UPCOMING_FEATURE_MEMBER_IMPORT_VISIBILITY`。Facet/WCLab 中声明 `ObservableObject` 或使用 `@Published` 的 30 个文件已显式补充 `import Combine`，否则 Xcode 27 会报“missing import of defining module 'Combine'”。这不是返回类型或架构改动。

## 测试与验证

- `python3 tests/LocalizationTests.py`：**7 tests, 0 failures**。
  - 11 个 locale 的完整性、占位符、脚本检查；
  - 直接使用的本地化 key 全部存在；
  - 546 个原始 key 的翻译未被覆盖；
  - 832 个 Facet key、548 个 WCLab key 全部进入主目录；
  - 英文回退只允许出现在显式允许清单中，简体中文不允许英文散文回退。
- GitHub Actions `Build IPA` 工作流运行在 `xcode-27` runner，产物为 ad-hoc 签名 IPA。
- 静态检查：合并后的 Swift 顶层类型/函数无冲突，ObjC/C 全局符号无冲突；2026-12-30 的静态审查未发现剩余编译阻断。
- 设备端功能测试需安装签名后的 IPA 后执行；本说明不把静态检查当作设备验证。

## 已知限制

- **iOS 26.0+**：底座的部署目标为 iOS 26.0；Facet/WCLab 原本支持 iOS 16+，合并后 iOS 16–25 不再支持。
- Facet 的 `.springboard` 域开关（部分灵动岛、锁屏、电量相关）在 iOS 27+ 沙盒签名下仍不可写，UI 会自动隐藏；这不是本次合并引入的回归。
- Facet 的状态栏“还原”与液态玻璃“重置”沿用上游语义：状态栏还原会删除覆盖文件并要求重启，液态玻璃重置会把目录中的键移除到默认值；它们不会恢复第三方之前写入的值。
- Facet 的 AI 桌面整理默认提示词与部分输出为中文；自定义 HTTP（非 HTTPS）接口受 ATS 限制。
- Facet 的应用本地数据（CarPlay 备份、密码键盘原始备份、状态栏预设、API 配置）不会从旧 Facet 容器迁移；就地 `.facet-*` 备份保持兼容。
- WCLab 的通知音/启动图被 GestaltX 替代；其“沙盒设置”UI 未移植，访问路线由 GestaltX 的“关于 → 漏洞利用路线”统一管理。
- WCLab 的远程清单/热更新仍沿用上游信任模型；热更新会修改微信缓存，操作前应完整关闭微信。
- 未包含 Facet 的控制中心小组件/快捷指令扩展，因此 Facet 的“清空角标并注销”等 App Intent 快捷动作在本构建中不可用；Facet 页面内的操作仍然可用。

## 安装

构建产物是 **ad-hoc 签名 IPA**，不能直接安装到未越狱设备；需要像以前一样用 LCSign（或自己的证书/描述文件）重签并安装。App Group 需要保留 `group.com.huami.gestultx`；LCSign 重签时如果自动改写 Bundle ID，请确认 App Group 和 MG 访问路线仍可用（或使用 GestaltX 的 Token 导入）。

安装后可在“关于”页底部看到 `GXMergeBuild` 标记：

`Facet 0.2.6 + WCLab 2.0.5 + direct-bookmark lock-screen route`

构建号已从 `12230121` 提升到 `12230122`，便于覆盖旧版。
