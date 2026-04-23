# seacity-fcm-push-skill

一键给 iOS 项目接入 Firebase FCM 推送，**自动检测 OC / Swift** 后选对应模板。涵盖 Podfile 改动、entitlements、pbxproj 签名配置、2 个核心 Manager 类，以及 AppDelegate / HomeViewController / 二次弹窗的合并片段。

> 适用对象：
> - **OC 分支**：从 PHI259-DC 模板派生的马甲包工程（SC 前缀约定）
> - **Swift 分支**：从 SeacityDC318 模板派生的 Swift 工程

## 为什么用这个 Skill

- **代码侧 ~80% 机械工作**（搬文件、patch Podfile、patch pbxproj、入口 AppDelegate）由 Skill 批量完成
- **剩余 ~20% 宿主定制**（首页弹窗守卫变量名、图标名、API 路径）有明确清单，Claude 按清单改
- **产品文档硬要求**的首页弹窗优先级（好评 > 更新 > 提现 > 复借 > 通知）在 Skill 自带守卫里已落实
- **OC/Swift 自动分流**，无需手动指定

## 快速开始

> 前提：Claude Code 已安装，宿主工程满足 SKILL.md 阶段 0 列出的依赖。

```bash
# 在 Claude Code 会话中
/setup-fcm-push
```

Skill 会自动：
1. 跑 `scripts/detect_language.sh` 判断 OC / Swift
2. 显示检测依据让你确认（能覆盖）
3. 按检测结果分流走 OC 或 Swift 路径
4. 六阶段引导完成：**前置检查 → 自动检测+参数 → Podfile/pod install → entitlements/pbxproj → 拷 Manager 类 → 合片段 → 构建验证**

## 架构

```
┌──────────────────────────────────────────────────────┐
│  AppDelegate  (OC or Swift)                          │
│    FirebaseApp.configure (plist 存在才跑)            │
│    Messaging.delegate = FCMTokenManager              │
│    APNs didRegister → Messaging.apnsToken            │
│    UNUserNotificationCenter.delegate = self          │
│    点击推送 state inactive/background → 埋 602       │
└──────────────┬───────────────────────────────────────┘
               │
    ┌──────────▼──────────┐          ┌───────────────────────┐
    │ FCMTokenManager     │ ◄────────┤ NotificationPermission │
    │                     │          │ Coordinator            │
    │ - fetchAndReport    │          │                        │
    │ - 指数退避 1/2/4/8  │          │ - 一天一次            │
    │   /16s × 5         │          │ - notDetermined/denied│
    │ - 未登录 pending    │          │   /authorized 三分支   │
    │ - 登录通知补发      │          │ - 二次引导弹窗         │
    │ - Messaging Del     │          │ - didBecomeActive 补拉 │
    │ - 上报 googleToken  │          └──────────┬────────────┘
    └─────────────────────┘                     │
               ▲                                │
               └────────── 首页 tryShowNotificationPermissionIfIdle
                           (好评>更新>提现>复借>通知)
```

## 上报协议

| 项 | 值 |
|---|---|
| 接口 | `POST {{USER_INFO_ENDPOINT}}`（默认 `/app/v3/user/info`） |
| Body 字段 | `googleToken` |
| 是否参与签名 | **不参与** |

## 埋点

| 事件 | 事件码 |
|---|---|
| 获取通知权限成功 | `600` |
| 获取通知权限失败（拒绝 or 二次引导取消） | `601` |
| 通过点击推送通知进入 App（每次） | `602` |

## 仓库结构

```
seacity-fcm-push-skill/
├── SKILL.md                         # 主入口（6 阶段工作流 + 反模式 + 依赖矩阵）
├── README.md                        # 本文件
├── templates/
│   ├── oc/
│   │   ├── SCFCMTokenManager.h/.m
│   │   ├── SCNotificationPermissionCoordinator.h/.m
│   │   └── snippets/
│   │       ├── AppDelegate.m.snippet
│   │       ├── HomeViewController.m.snippet
│   │       └── SCAlertFactory.snippet
│   └── swift/
│       ├── FCMTokenManager.swift
│       ├── NotificationPermissionCoordinator.swift
│       └── snippets/
│           ├── AppDelegate.swift.snippet
│           └── HomeViewController.swift.snippet
├── scripts/
│   ├── detect_language.sh           # 自动检测 OC / Swift
│   ├── patch_podfile.rb             # 注入 FirebaseCore + FirebaseMessaging
│   └── patch_pbxproj.rb             # 两个 config 注入 CODE_SIGN_ENTITLEMENTS
└── static/
    ├── App.entitlements             # aps-environment = development
    └── GoogleService-Info.plist     # Firebase 配置（所有马甲包共用）
```

## 语言自动检测

`scripts/detect_language.sh` 按以下优先级判定：

1. `AppDelegate.swift` 存在 → `swift`
2. `AppDelegate.m` 存在 → `oc`
3. 两者都在或都不在 → 按 `.m/.h` 和 `.swift` 文件总数投票
4. 实在判不了 → 退出码 1，交给用户手动指定

实测：SeacityA01 → `oc`、SeacityDC318 → `swift`。

## 手动对接清单（不走 Skill 时的 checklist）

<details>
<summary>点开展开（6 步）</summary>

1. `Podfile` 追加 `pod 'FirebaseCore'` + `pod 'FirebaseMessaging'`，`pod install`
2. 拷 `static/App.entitlements` 到宿主 `<APP>.entitlements`，pbxproj Debug+Release 两个 config 都加 `CODE_SIGN_ENTITLEMENTS`
3. 拷 `static/GoogleService-Info.plist` 到宿主 target 目录（所有马甲包共用同一份 Firebase 配置）
4. 按宿主语言拷对应 Manager 文件（OC 两对 `.h/.m` 或 Swift 两个 `.swift`）到 `Class/Common/Tools/`，改 `{{USER_INFO_ENDPOINT}}` 占位
5. 合并对应语言的 `AppDelegate` / `HomeViewController` snippet；OC 还要合 `SCAlertFactory.snippet`
6. build → 模拟器 → 登录进首页触发通知权限弹窗 → 观察 `✅ [FCM] googleToken 上报成功` 日志

</details>

## 常见问题

<details>
<summary>Bundle ID mismatch 警告是什么意思？</summary>

`GoogleService-Info.plist` 里记录的 Bundle ID 和宿主工程的不一致。代码仍能跑，但 token 可能不会被路由到正确的 Firebase 项目。正式上线前请从对应 Firebase 项目重新下载 plist。

</details>

<details>
<summary>模拟器上为什么看不到 APNs token？</summary>

iOS 16+ 模拟器支持 APNs 模拟。但必须：1) 已签名运行；2) 登录进入首页；3) 通知权限弹窗弹出并授权。如果流程不完整，`didRegisterForRemoteNotificationsWithDeviceToken` 不会被调用。

</details>

<details>
<summary>为什么未登录时 FCM token 不上报？</summary>

上报接口需要登录态（userId + token 在签名里）。本 Skill 的 `FCMTokenManager` 未登录时暂存 token，等登录通知（OC: `SCLoginStateDidChangeNotification`、Swift: `.CurrentUserDidChange`）触发后自动补发。

</details>

<details>
<summary>为什么通知权限弹窗不弹？</summary>

产品文档硬要求首页弹窗优先级是 **好评 > 更新 > 提现 > 复借 > 通知**。只要以下任一条件成立，当次进入首页都会跳过通知权限：
- 当日已检查过（一天一次）
- 好评 pending flag 存在
- 强更 / 提现 / 复借弹窗正在显示
- 其它弹窗排队中
- 版本检查未完成

</details>

<details>
<summary>我的 Swift 项目没有 CommonAlertView，怎么办？</summary>

`templates/swift/NotificationPermissionCoordinator.swift` 里的 `showSecondaryDialog` 方法可以改写为 `UIAlertController` 或宿主工程的弹窗组件。方法内部只需要提供"取消 / 去设置"两个按钮和回调，签名不用变。

</details>

## License

MIT

## English

<details>
<summary>Click to expand English description</summary>

A Claude Code skill that wires Firebase Cloud Messaging push notifications into an iOS project in one pass. **Auto-detects Objective-C vs Swift** and picks matching templates.

**Scope**
- Podfile: append `FirebaseCore` + `FirebaseMessaging`
- Entitlements: `aps-environment = development`
- pbxproj: `CODE_SIGN_ENTITLEMENTS` for Debug + Release
- Source:
  - OC: `SCFCMTokenManager` + `SCNotificationPermissionCoordinator`
  - Swift: `FCMTokenManager` + `NotificationPermissionCoordinator`
- Snippets: AppDelegate push callbacks, HomeViewController idle-time trigger; OC also has an SCAlertFactory secondary guide dialog
- Bash detector + Ruby patchers automate language detection, Podfile, and pbxproj edits

**Runtime flow**
1. AppDelegate initialises Firebase (guarded by plist presence)
2. User logs in → home screen idle → `tryShowNotificationPermissionIfIdle`
3. Permission granted → register for remote notifications → APNs token → bind `Messaging.apnsToken` → fetch FCM token
4. Token upload via `POST <endpoint>` with `googleToken` (not signed)
5. Analytics events 600 (granted) / 601 (denied) / 602 (tapped notification)

**Alert priority guard**
Product doc mandates: Rating > Update > Withdrawal > Reloan > Notification. The skill's `tryShowNotificationPermissionIfIdle` bakes this into a guard chain.

See [SKILL.md](SKILL.md) for the full 6-phase workflow.

</details>
