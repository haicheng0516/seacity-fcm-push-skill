//
//  FCMTokenManager.swift
//  {{APP_NAME}}
//
//  负责拉取 Firebase FCM token（带重试），并通过用户信息接口上报 googleToken。
//  未登录时先暂存，登录后由 .CurrentUserDidChange 触发补发。
//
//  依赖（宿主工程需提供）：
//    - CurrentUserStore (shared.isLoggedIn) ——（或替换为你工程的登录状态入口）
//    - .CurrentUserDidChange NSNotification.Name ——（登录态变化通知）
//    - SecurityCoreHandler.shared.constructSignedPayload(signParams:bodyParams:)
//    - AppNetworkCoordinator.shared.sendPost(endpoint:parameters:onSuccess:onFail:)
//    - UserInfoUpdateResponse (YYModel)
//
//  ⚠️ 必改点：
//    1. 下方 sendPost 的 endpoint 替换成宿主"用户信息"接口路径
//    2. 如宿主工程类名/方法签名不一致，按宿主替换
//

import Foundation
import FirebaseCore
import FirebaseMessaging
import YYModel

final class FCMTokenManager: NSObject {

    static let shared = FCMTokenManager()

    /// 拿到但尚未上报成功的 token（未登录 or 上报失败）
    private var pendingToken: String?
    /// 是否已经成功上报过（防止重复上报）
    private var hasReported: Bool = false
    /// 上报请求防重入
    private var isReporting: Bool = false

    private override init() {
        super.init()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleLoginStateChanged),
            name: .CurrentUserDidChange,
            object: nil
        )
    }

    // MARK: - Public

    /// 拉取 token 并尝试上报（带简单重试）。
    /// AppDelegate 拿到 APNs token 后 / 权限授权成功后调用。
    func fetchAndReport() {
        // 若 Firebase 未初始化（通常是 GoogleService-Info.plist 未放入 bundle），直接跳过，避免 crash
        guard FirebaseApp.app() != nil else {
            print("⚠️ [FCM] Firebase 未初始化，跳过 token 获取")
            return
        }
        fetchToken(retryCount: 0)
    }

    /// 重置上报状态（如需要重新上报）
    func resetReportFlag() {
        hasReported = false
    }

    // MARK: - Token Fetch

    private func fetchToken(retryCount: Int) {
        Messaging.messaging().token { [weak self] token, error in
            guard let self = self else { return }

            if let error = error {
                print("❌ [FCM] 获取 token 失败: \(error.localizedDescription)")
                // 简单指数退避重试，最多 5 次
                if retryCount < 5 {
                    let delay = pow(2.0, Double(retryCount)) // 1, 2, 4, 8, 16 秒
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                        self?.fetchToken(retryCount: retryCount + 1)
                    }
                }
                return
            }

            guard let token = token, !token.isEmpty else {
                print("⚠️ [FCM] token 为空，稍后重试")
                if retryCount < 5 {
                    let delay = pow(2.0, Double(retryCount))
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                        self?.fetchToken(retryCount: retryCount + 1)
                    }
                }
                return
            }

            print("✅ [FCM] 获取 token 成功: \(token)")
            self.pendingToken = token
            self.report(token: token)
        }
    }

    // MARK: - Report

    private func report(token: String) {
        guard !hasReported else {
            print("⚠️ [FCM] token 已上报过，跳过")
            return
        }
        guard !isReporting else {
            print("⚠️ [FCM] 正在上报中，跳过重复触发")
            return
        }
        guard CurrentUserStore.shared.isLoggedIn else {
            print("⚠️ [FCM] 未登录，暂存 token 等登录后补发")
            return
        }

        isReporting = true

        // googleToken 不参与签名，signParams 为空
        let signParams: [String: Any] = [:]
        let bodyParams: [String: Any] = ["googleToken": token]
        let requestBody = SecurityCoreHandler.shared.constructSignedPayload(signParams: signParams, bodyParams: bodyParams)

        AppNetworkCoordinator.shared.sendPost(endpoint: "/app/v3/user/info", parameters: requestBody) { [weak self] response in
            guard let self = self else { return }
            self.isReporting = false
            if let resp = response,
               let updateResp = UserInfoUpdateResponse.yy_model(withJSON: resp),
               updateResp.isSuccess {
                print("✅ [FCM] googleToken 上报成功")
                self.hasReported = true
                self.pendingToken = nil
            } else {
                let msg = (response as? [String: Any])?["resultMsg"] as? String ?? "unknown"
                print("❌ [FCM] googleToken 上报失败: \(msg)，暂存等待下次补发")
            }
        } onFail: { [weak self] error in
            self?.isReporting = false
            print("❌ [FCM] googleToken 上报网络错误: \(error.localizedDescription)")
        }
    }

    // MARK: - Login State Change

    @objc private func handleLoginStateChanged() {
        if !CurrentUserStore.shared.isLoggedIn {
            // 登出：清理状态，保证下个账号登录后会重新上报
            print("🔁 [FCM] 用户已登出，重置 token 上报状态")
            hasReported = false
            pendingToken = nil
            return
        }

        // 登录成功后如果有暂存 token 且尚未上报，立即补发
        guard !hasReported else { return }

        if let token = pendingToken, !token.isEmpty {
            print("🔁 [FCM] 用户已登录，补发暂存 token")
            report(token: token)
        } else {
            // 没暂存时主动拉一次
            fetchToken(retryCount: 0)
        }
    }
}

// MARK: - MessagingDelegate

extension FCMTokenManager: MessagingDelegate {

    func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
        guard let token = fcmToken, !token.isEmpty else {
            print("⚠️ [FCM] MessagingDelegate 回调 token 为空")
            return
        }
        print("✅ [FCM] MessagingDelegate 回调收到 token: \(token)")

        if token != pendingToken {
            // 服务端刷新了 token，重置上报标记并再次上报
            pendingToken = token
            hasReported = false
            report(token: token)
        } else if !hasReported {
            report(token: token)
        }
    }
}
