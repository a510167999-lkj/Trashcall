# Trashcall 上架与签名归档指南

## 当前工程就绪状态 (v1.1.4)
- ✅ Bundle ID: `com.trashcall.app`（扩展：`com.trashcall.app.CallDirectoryExtension` / `com.trashcall.app.BlockDirectoryExtension`）
- ✅ 版本: `1.1.4 (16)`
- ✅ 双扩展物理隔离架构: `TrashcallCallDirectory`（纯来电识别）+ `TrashcallBlockDirectory`（纯自动挂断），严格互斥不混发
- ✅ 无付费 CloudKit 启动防崩溃: 运行时校验 Mach-O 代码签名与 `embedded.mobileprovision` 权标，未配置付费 CloudKit 容器时自动降级为本地 SQLite 规则库，绝不初始化 `CKContainer` 触发 `SIGTRAP`
- ✅ 隐私清单与图标: `PrivacyInfo.xcprivacy` 与 `AppIcon` (1024x1024) 已就绪
- ✅ 离线回归套件: `swift run TrashcallTestRunner` 全量通过

---

## 人工前置条件（仅限人工决策与操作，严禁自动化购买/绑卡）

> **边界红线**：以下涉及付费开发者计划、绑卡支付与后台主体信息配置，仅作为未来正式上架 App Store 时的人工前置条件归档，任何自动化脚本或代理严禁代为执行购买与绑卡操作。

1. **[人工前置] Apple Developer Program 付费会员 ($99/年)**
   - 由开发者本人在 https://developer.apple.com/account 完成会员开通与资质审核。
   - 未开通期间：Xcode 个人免费签名与本机旁加载 IPA 均可正常启动与运行本地拦截/识别，iCloud 规则同步自动显示「当前签名未配置 CloudKit」并安全跳过。
2. **[人工前置] Developer Portal 标识与权标配置**
   - 注册 App Group `group.com.trashcall.shared` 并同时绑定至主包与两个 Call Directory Extension。
   - 若需启用 iCloud 跨设备同步：为主包 `com.trashcall.app` 勾选 iCloud (`CloudKit`) 并关联容器 `iCloud.com.trashcall.app`，同时在分发用 `.entitlements` 中补入 `com.apple.developer.icloud-container-identifiers` 与 `com.apple.developer.icloud-services`。
3. **[人工前置] App Store Connect 应用建档与素材**
   - 在 https://appstoreconnect.apple.com 手动新建 `com.trashcall.app`（分类：工具 / 效率）。
   - 准备 iPhone 6.7" (`1290 x 2796`) 与 6.1" (`1170 x 2532`) 真实界面截图、隐私政策静态页（GitHub Pages 即可）及审核备注。

---

## 本机自签与旁加载约束（双 App Extension 特别说明）

1. **为什么不可使用 `-E` 剥离扩展的共存重签模式**
   - Trashcall 的核心来电识别与静默挂断完全依赖 `PlugIns/TrashcallCallDirectory.appex` 与 `PlugIns/TrashcallBlockDirectory.appex` 两个系统扩展。
   - 常规单包多开指令（如 `zsign -b online.agentslee.trashcall -E -W`）会移除 `PlugIns/*.appex`，导致系统「设置 → 电话 → 来电阻止与身份识别」无法注册开关（App 首页亦会红字告警）。
2. **保留双扩展与 App Group 的显式证书限制**
   - 使用个人显式 Ad-Hoc 证书重签含 `PlugIns/*.appex` 的 IPA 时，主包必须对齐描述文件绑定的显式 App ID，两个扩展的 Bundle ID 必须保持 `<主包显式ID>.<ExtensionSuffix>` 前缀结构，且主包与双扩展须共享该描述文件授权的同一个 App Group（`DatabaseBootstrap.appGroupId` 会自动探测匹配的已签名 App Group）。
   - **防覆盖铁律**：若目标显式槽位在真机上已被其他应用占用，**未获人工明确确认前严禁构建推送覆盖真机旧槽位**。
3. **本地未签名/Ad-Hoc 产物构建脚本**
   - 运行 `./scripts/build_ipa.sh` 可通过 `xcodegen` + `xcodebuild` 生成主包与双扩展均写入 App Group 权标的待重签 `Trashcall.ipa`。

---

## App Store 正式归档与提交流程（完成人工前置条件后）

### Step 1: 构建 Release Archive 并导出
**方法 A: Xcode GUI**
1. 选择 `Any iOS Device (arm64)` → `Product → Archive`。
2. 在 Organizer 中选择 `Distribute App → App Store Connect → Upload`。

**方法 B: CLI**
```bash
DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer \
/usr/bin/xcodebuild -project Trashcall.xcodeproj \
  -scheme Trashcall -configuration Release \
  -destination "generic/platform=iOS" \
  -archivePath /tmp/Trashcall.xcarchive archive

/usr/bin/xcodebuild -exportArchive \
  -archivePath /tmp/Trashcall.xcarchive \
  -exportPath /tmp/Trashcall_export \
  -exportOptionsPlist exportOptions.plist
```

`exportOptions.plist` 示例：
```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN"
  "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key>
    <string>app-store-connect</string>
    <key>uploadSymbols</key>
    <true/>
    <key>provisioningProfiles</key>
    <dict>
        <key>com.trashcall.app</key>
        <string>Trashcall Distribution</string>
        <key>com.trashcall.app.CallDirectoryExtension</key>
        <string>TrashcallCallDirectory Distribution</string>
        <key>com.trashcall.app.BlockDirectoryExtension</key>
        <string>TrashcallBlockDirectory Distribution</string>
    </dict>
</dict>
</plist>
```

### Step 2: 审核合规核对要点
- **双扩展用途说明**：在审核备注中说明 `Trashcall 识别` 负责黄页身份展示、`Trashcall 挂断` 负责骚扰号码本地静音拦截（因 iOS 26+ 混提请求会丢弃挂断条目而拆分）。
- **权限与隐私表述**：明确声明通过 CallKit 本地 SQLite 游标匹配，App 不读取用户通讯录、不获取实时通话记录；文案不得声称“运营商级拦截/给对方忙音”。

---

## 人工前置条件 Checklist
- [ ] [人工前置] 开通付费 Apple Developer 账号 ($99/年)
- [ ] [人工前置] 在 Developer Portal 配置主包与双扩展的 App ID / App Group（及可选 CloudKit 容器）
- [ ] [人工前置] 在 App Store Connect 创建应用并补充截图、隐私政策 URL 与描述
- [ ] 构建 Release Archive 上传 TestFlight / 提交审核
