---
name: setup-fcm-push
description: 把 FCM 推送完整接入一个 OC iOS 项目（Podfile + entitlements + pbxproj + 2 个 Manager 类 + AppDelegate/HomeVC/SCAlertFactory 片段）。对齐 PHI259-DC 模板派生的马甲包工程约定，含产品文档的首页弹窗优先级守卫。
---

# setup-fcm-push Skill

本 Skill 将 **Firebase FCM 推送** 完整接入一个 Objective-C iOS 项目。

**触发词**：`/setup-fcm-push` 或自然语言 "接入推送"、"加 FCM"、"配置 APP push"。

## 工作流（6 阶段）

> 每个阶段完成后先和用户对齐，再进下一阶段。遇到宿主工程约定与模板冲突时，以宿主为准。

### 阶段 0：前置检查 ✅

确认以下前提满足，**任一不满足则先找用户确认**：

- [ ] 宿主工程是 OC iOS 项目，使用 CocoaPods
- [ ] 宿主工程已有：`SCLoginManager` / `SCEncryptManager` / `SCNetworkManager` / `SCBuriedPointService` / `SCAlertFactory` / `DHCommonMacros.h`（`SCLog` 宏 + `SCLoginStateDidChangeNotification`）
- [ ] 用户已从 Firebase 控制台下载 `GoogleService-Info.plist` 并放入宿主工程（或用户明确说不管 Firebase 后端配置）
- [ ] 用户已用 `gem install xcodeproj` 装好 Ruby 的 xcodeproj gem

### 阶段 1：收集宿主参数

向用户问清楚以下信息（如果已有答案就跳过）：

| 参数 | 含义 | 默认值（PHI259-DC 派生工程） |
|---|---|---|
| `APP_NAME` | 宿主 target 名 | 从 pbxproj 读 |
| `USER_INFO_ENDPOINT` | 上传 googleToken 的接口路径 | `/app/v3/user/info` |
| 首页 VC 路径 | 弹窗守卫要接入的 ViewController | `MainHomeViewController.m` |
| 好评 flag UserDefaults key | 好评"待弹"标记 | `ShouldShowRatingAlertOnHome` |
| 弹窗队列属性名 | HomeVC 里的 `pendingAlertQueue` | `pendingAlertQueue` |
| 版本检查完成标志 | HomeVC 里的 BOOL | `isVersionCheckDone` |

### 阶段 2：Podfile + pod install

```bash
ruby scripts/patch_podfile.rb <宿主 Podfile 路径> <APP_NAME>
cd <宿主根目录> && pod install
```

脚本幂等：如果已有 FirebaseMessaging 会跳过。

### 阶段 3：entitlements + pbxproj

```bash
# 1. 拷 entitlements 文件到宿主（名字建议改成 <APP_NAME>.entitlements）
cp static/App.entitlements <宿主工程>/<APP_NAME>/<APP_NAME>.entitlements

# 2. pbxproj 两个 config 注入 CODE_SIGN_ENTITLEMENTS
ruby scripts/patch_pbxproj.rb <宿主>.xcodeproj <APP_NAME> <APP_NAME>/<APP_NAME>.entitlements
```

### 阶段 4：拷 2 个 Manager 类

```bash
# 目的地按宿主工程惯例（PHI259-DC 派生工程通常是 Class/Common/Tools/）
cp templates/oc/SCFCMTokenManager.h <宿主>/Class/Common/Tools/
cp templates/oc/SCFCMTokenManager.m <宿主>/Class/Common/Tools/
cp templates/oc/SCNotificationPermissionCoordinator.h <宿主>/Class/Common/Tools/
cp templates/oc/SCNotificationPermissionCoordinator.m <宿主>/Class/Common/Tools/
```

拷完后打开 `.m` 文件，替换以下占位符：

- `{{APP_NAME}}` → 宿主 target 名
- `{{USER_INFO_ENDPOINT}}` → 阶段 1 收集到的接口路径

### 阶段 5：合并 3 个代码片段

按 `templates/snippets/` 下的注释引导，把片段分别合进：

- `AppDelegate.m.snippet` → 宿主 `AppDelegate.m`
- `HomeViewController.m.snippet` → 宿主 `MainHomeViewController.m`（或等价首页 VC）
- `SCAlertFactory.snippet` → 宿主 `SCAlertFactory.h` + `.m`

合并要点：
1. **HomeVC 守卫条件**（第 5 步最关键）必须按宿主实际变量名调整，文档硬要求顺序是 **好评 > 更新 > 提现 > 复借 > 通知**
2. **SCAlertFactory 图标名** `xndj_tk_tc` 要替换成宿主 Assets 里真实存在的提示图标
3. **埋点码 600/601/602** 如宿主后端约定不同则替换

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
2. **SCFCMTokenManager** — token 生命周期（指数退避 1/2/4/8/16s 最多 5 次、未登录暂存、登录补发、`FIRMessagingDelegate` 刷新）
3. **SCNotificationPermissionCoordinator** — 权限调度（一天一次、三分支 `notDetermined/denied/authorized`、二次引导、`didBecomeActive` 回前台补拉）

## 上报协议

- **接口**：`POST {{USER_INFO_ENDPOINT}}`
- **Body**：`{ "googleToken": "<token>" }`（不参与签名）
- **埋点**：600 授权成功 / 601 拒绝 / 602 点击推送进 App

## 首页弹窗优先级（产品文档硬要求）

**好评 > 更新 > 提现 > 复借 > 通知**

通知权限是最后一级，一天一次检查。如果本次进入首页时任何一个高优先级弹窗存在（包括 `ShouldShowRatingAlertOnHome` pending flag），本次跳过通知权限，推到明天。

## 反模式（不要做）

- ❌ 不要把 FCM token 上报时加入签名参数（文档定义 `googleToken` 不参与签名）
- ❌ 不要把通知权限检查放在高优先级位置（文档要求最低）
- ❌ 不要在首次 `requestAuthorization` 被拒后立即弹二次引导（要等下次进入首页且当日未 check）
- ❌ 不要在未登录时就上报 token（必须等 `SCLoginStateDidChangeNotification` 触发后再发）
- ❌ 不要跳过 `[FIRApp defaultApp] == nil` 守卫（缺 plist 时保证不崩）

## 依赖矩阵

| 本 Skill 代码 | 宿主必须提供 |
|---|---|
| `SCFCMTokenManager.m` | `SCLoginManager.sharedManager.isLoggedIn` / `SCEncryptManager.generateRequestBodyWithSignData:requestData:` / `SCNetworkManager.post:params:success:failure:` / `SCLog` / `SCLoginStateDidChangeNotification` |
| `SCNotificationPermissionCoordinator.m` | `SCBuriedPointService.recordEventWithCode:` / `SCAlertFactory.showNotificationPermissionGuideAlertWithConfirmBlock:cancelBlock:`（本 skill snippet 提供） |
| AppDelegate snippet | `SCBuriedPointService` / `SCLog` |
| HomeVC snippet | 宿主弹窗队列机制（`pendingAlertQueue` / `isShowingForceUpdateAlert` / `isShowingWithdrawalAlert` / `currentTipsAlertView`） |

## 参考

- 源项目：[SeacityA01](https://github.com/haicheng0516) FCM 推送完整实现
- 模板项目：PHI259-DC（Swift 原版：`FCMTokenManager.swift` / `NotificationPermissionCoordinator.swift`）
- 产品文档：首页弹窗优先级、埋点码、二次弹窗文案
