---
name: setup-fcm-push
description: 给 iOS 项目一键接入 Firebase FCM 推送。自动检测 OC/Swift 语言，搬 2 个 Manager 类 + 3 个合并片段 + Podfile/pbxproj/entitlements patch，覆盖产品文档定义的首页弹窗优先级守卫。
---

# setup-fcm-push Skill

把 **Firebase FCM 推送** 完整接入一个 iOS 项目。**自动检测 OC / Swift**，按检测结果选对应模板。

**触发词**：`/setup-fcm-push` 或自然语言 "接入推送"、"加 FCM"、"配置 APP push"。

## 工作流（6 阶段）

> 每个阶段完成后先和用户对齐，再进下一阶段。遇到宿主工程约定与模板冲突时，以宿主为准。

### 阶段 0：前置检查 ✅

确认以下前提满足，**任一不满足则先找用户确认**：

- [ ] 宿主工程是 iOS 项目，使用 CocoaPods
- [ ] 用户已用 `gem install xcodeproj` 装好 Ruby 的 xcodeproj gem

> 注：`GoogleService-Info.plist` 已内置在 `static/` 下（所有马甲包共用同一 Firebase 项目），阶段 3 会直接 cp，无需用户额外提供。若当前项目用独立 Firebase 项目，用户可以自己覆盖这份 plist。

不同语言对应不同的宿主依赖：

**OC 项目（PHI259-DC 模板派生）**：
- `SCLoginManager` / `SCEncryptManager` / `SCNetworkManager` / `SCBuriedPointService` / `SCAlertFactory` / `DHCommonMacros.h`（`SCLog` 宏 + `SCLoginStateDidChangeNotification`）

**Swift 项目（SeacityDC318 模板派生）**：
- `CurrentUserStore` / `.CurrentUserDidChange` 通知名 / `SecurityCoreHandler.constructSignedPayload` / `AppNetworkCoordinator.sendPost` / `EventTrackingService.recordEvent` / `CommonAlertView`（或等价弹窗组件）

### 阶段 1：自动检测语言 + 收集参数

```bash
bash scripts/detect_language.sh <宿主工程根目录>
```

输出 `oc` 或 `swift`，同时打印检测依据。**显示给用户并等一次确认**，用户可以覆盖。

然后收集以下参数：

| 参数 | 含义 | 默认值 |
|---|---|---|
| `APP_NAME` | 宿主 target 名 | 从 pbxproj 读 |
| `USER_INFO_ENDPOINT` | 上传 googleToken 的接口路径 | `/app/v3/user/info` |
| 首页 VC 路径 | 弹窗守卫要接入的 ViewController | 从宿主工程查 |
| 好评 flag 判断方式 | 好评"待弹"标记 | UserDefaults `ShouldShowRatingAlertOnHome`（OC）/ 宿主实现（Swift） |
| 弹窗状态变量 | `pendingAlertQueue` / `isShowingForceUpdateAlert` 等 | 按宿主实际命名 |

### 阶段 2：Podfile + pod install

```bash
ruby scripts/patch_podfile.rb <宿主 Podfile 路径> <APP_NAME>
cd <宿主根目录> && pod install
```

脚本幂等：如果已有 FirebaseMessaging 会跳过。

### 阶段 3：entitlements + GoogleService-Info.plist + pbxproj

```bash
# 1. entitlements
cp static/App.entitlements <宿主工程>/<APP_NAME>/<APP_NAME>.entitlements

# 2. Firebase 配置文件（所有马甲包共用）
cp static/GoogleService-Info.plist <宿主工程>/<APP_NAME>/GoogleService-Info.plist

# 3. pbxproj 两个 config 注入 CODE_SIGN_ENTITLEMENTS
ruby scripts/patch_pbxproj.rb <宿主>.xcodeproj <APP_NAME> <APP_NAME>/<APP_NAME>.entitlements
```

> ℹ️ Synchronized Group 项目（Xcode 26 默认）下，plist 丢到目标目录即自动打包进 bundle；老式 group 需要 Xcode 里手动拖进来加入 target。

### 阶段 4：拷 Manager 源文件

**OC 项目**：
```bash
cp templates/oc/SCFCMTokenManager.h <宿主>/Class/Common/Tools/
cp templates/oc/SCFCMTokenManager.m <宿主>/Class/Common/Tools/
cp templates/oc/SCNotificationPermissionCoordinator.h <宿主>/Class/Common/Tools/
cp templates/oc/SCNotificationPermissionCoordinator.m <宿主>/Class/Common/Tools/
```

**Swift 项目**：
```bash
cp templates/swift/FCMTokenManager.swift <宿主>/Class/Common/Tools/
cp templates/swift/NotificationPermissionCoordinator.swift <宿主>/Class/Common/Tools/
```

拷完后打开源文件，替换所有 `{{APP_NAME}}` / `{{USER_INFO_ENDPOINT}}` 占位符。

### 阶段 5：合并代码片段

按 `templates/<lang>/snippets/` 下的注释引导，把片段合进宿主源文件。

**OC 三个片段**：
- `templates/oc/snippets/AppDelegate.m.snippet` → 宿主 `AppDelegate.m`
- `templates/oc/snippets/HomeViewController.m.snippet` → 宿主首页 VC
- `templates/oc/snippets/SCAlertFactory.snippet` → 宿主 `SCAlertFactory.h/.m`

**Swift 两个片段**（secondary dialog 直接嵌在 NotificationPermissionCoordinator 里，无需额外合并）：
- `templates/swift/snippets/AppDelegate.swift.snippet` → 宿主 `AppDelegate.swift`
- `templates/swift/snippets/HomeViewController.swift.snippet` → 宿主首页 VC

合并要点：
1. **HomeVC 守卫条件**（第 5 步最关键）必须按宿主实际变量名调整，文档硬要求顺序是 **好评 > 更新 > 提现 > 复借 > 通知**
2. **OC** 的 `SCAlertFactory` 图标名 `xndj_tk_tc` 要替换成宿主 Assets 里真实存在的提示图标
3. **Swift** 的 `CommonAlertView` 如宿主无同名组件，换成 `UIAlertController` 或宿主弹窗
4. **埋点码 600/601/602** 如宿主后端约定不同则替换

### 阶段 6：构建验证 ✅

```bash
xcodebuild -workspace <APP_NAME>.xcworkspace -scheme <APP_NAME> \
  -configuration Debug -sdk iphonesimulator \
  -destination 'platform=iOS Simulator,id=<UDID>' build
```

期望日志（装到模拟器启动后）：

```
✅ [Push] FirebaseApp 初始化成功
```

完整流程需真机 + 登录后进入首页触发：

```
✅ [Push] APNs 设备令牌: <hex>
✅ [FCM] 获取 token 成功: <token>
✅ [FCM] googleToken 上报成功
```

## 架构总览

三层：

1. **AppDelegate** — Firebase init + APNs 回调 + `UNUserNotificationCenterDelegate`
2. **FCMTokenManager** — token 生命周期（指数退避 1/2/4/8/16s 最多 5 次、未登录暂存、登录补发、`MessagingDelegate` 刷新）
3. **NotificationPermissionCoordinator** — 权限调度（一天一次、三分支 `notDetermined/denied/authorized`、二次引导、`didBecomeActive` 回前台补拉）

## 上报协议

- **接口**：`POST {{USER_INFO_ENDPOINT}}`
- **Body**：`{ "googleToken": "<token>" }`（不参与签名）
- **埋点**：600 授权成功 / 601 拒绝 / 602 点击推送进 App

## 首页弹窗优先级（产品文档硬要求）

**好评 > 更新 > 提现 > 复借 > 通知**

通知权限最低，一天一次检查。任何一个高优先级弹窗存在（包括好评 pending flag），本次跳过通知权限，推到明天。

## 反模式（不要做）

- ❌ 不要把 FCM token 上报时加入签名参数（文档定义 `googleToken` 不参与签名）
- ❌ 不要把通知权限检查放在高优先级位置（文档要求最低）
- ❌ 不要在首次 `requestAuthorization` 被拒后立即弹二次引导（要等下次进入首页且当日未 check）
- ❌ 不要在未登录时就上报 token（必须等登录通知触发后再发）
- ❌ 不要跳过 `FirebaseApp.app() != nil` 守卫（缺 plist 时保证不崩）

## 语言分支速查

| 文件/脚本 | OC | Swift |
|---|---|---|
| Token Manager | `templates/oc/SCFCMTokenManager.h/.m` | `templates/swift/FCMTokenManager.swift` |
| Permission Coordinator | `templates/oc/SCNotificationPermissionCoordinator.h/.m` | `templates/swift/NotificationPermissionCoordinator.swift` |
| AppDelegate 片段 | `templates/oc/snippets/AppDelegate.m.snippet` | `templates/swift/snippets/AppDelegate.swift.snippet` |
| HomeVC 片段 | `templates/oc/snippets/HomeViewController.m.snippet` | `templates/swift/snippets/HomeViewController.swift.snippet` |
| 二次引导弹窗 | `templates/oc/snippets/SCAlertFactory.snippet` | 已嵌在 Coordinator 里（`CommonAlertView`） |
| 语言检测 | `scripts/detect_language.sh` | `scripts/detect_language.sh` |
| Podfile patch | `scripts/patch_podfile.rb` | `scripts/patch_podfile.rb` |
| pbxproj patch | `scripts/patch_pbxproj.rb` | `scripts/patch_pbxproj.rb` |

## 参考

- OC 源项目：SeacityA01 FCM 推送完整实现
- Swift 模板项目：SeacityDC318 原版（`FCMTokenManager.swift` / `NotificationPermissionCoordinator.swift`）
- 产品文档：首页弹窗优先级、埋点码、二次弹窗文案
