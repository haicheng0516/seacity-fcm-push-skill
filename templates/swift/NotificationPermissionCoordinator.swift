//
//  NotificationPermissionCoordinator.swift
//  {{APP_NAME}}
//
//  通知权限请求调度：
//  - 一天检查一次
//  - 首次 notDetermined：直接拉系统弹窗；用户同意 → 埋 600 并拉取 FCM token；拒绝 → 埋 601
//  - 已拒绝（.denied）或系统弹窗拉不起来：显示二次引导弹窗，引导去设置开启
//  - 已授权（.authorized/.provisional/.ephemeral）：直接尝试拉 token 上报
//
//  依赖（宿主工程需提供）：
//    - FCMTokenManager（本 skill 另一个文件）
//    - EventTrackingService.recordEvent(withCode:)
//    - CommonAlertView（或自行替换为宿主工程的弹窗组件）
//
//  ⚠️ 必改点：
//    1. CommonAlertView 相关调用如宿主工程没有同名组件，替换为 UIAlertController 或宿主弹窗
//    2. secondaryDialogMessage 文案按宿主语言调整（当前中文原文）
//    3. 埋点码 600/601 如宿主约定不同则替换
//

import Foundation
import UIKit
import UserNotifications

final class NotificationPermissionCoordinator {

    static let shared = NotificationPermissionCoordinator()

    private init() {
        // App 从后台/设置页回到前台时，若权限已授权但尚未注册远程通知，自动补注册并拉 token
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAppDidBecomeActive),
            name: UIApplication.didBecomeActiveNotification,
            object: nil
        )
    }

    @objc private func handleAppDidBecomeActive() {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            guard settings.authorizationStatus == .authorized
                    || settings.authorizationStatus == .provisional
                    || settings.authorizationStatus == .ephemeral else {
                return
            }
            DispatchQueue.main.async {
                UIApplication.shared.registerForRemoteNotifications()
                FCMTokenManager.shared.fetchAndReport()
            }
        }
    }

    /// 最后一次检查时间的 UserDefaults key
    private let lastCheckDateKey = "NotificationPermission.LastCheckDate"

    /// 二次弹窗文案
    private let secondaryDialogMessage = "建议开启通知，避免遗漏贷款审核通过、放款成功的信息！"

    // MARK: - Public

    /// 今天是否已检查过
    var hasCheckedToday: Bool {
        guard let last = UserDefaults.standard.object(forKey: lastCheckDateKey) as? Date else {
            return false
        }
        return Calendar.current.isDateInToday(last)
    }

    /// 执行权限检查。外部调用此方法后：
    /// - 若今天已检查过：completion 立刻回调 false
    /// - 否则根据当前权限状态：需要弹窗则展示弹窗，用户交互后 completion 回调 true
    ///
    /// completion 返回是否真的弹了窗（用于上层弹窗队列排队判断）。
    func checkAndRequestIfNeeded(from presenter: UIViewController, completion: @escaping (Bool) -> Void) {
        if hasCheckedToday {
            completion(false)
            return
        }

        UNUserNotificationCenter.current().getNotificationSettings { [weak self] settings in
            guard let self = self else {
                DispatchQueue.main.async { completion(false) }
                return
            }

            DispatchQueue.main.async {
                self.markCheckedToday()

                switch settings.authorizationStatus {
                case .notDetermined:
                    // 系统首次弹窗
                    self.requestSystemAuthorization()
                    completion(true)
                case .denied:
                    // 系统不会再弹，显示二次引导弹窗
                    self.showSecondaryDialog(from: presenter)
                    completion(true)
                case .authorized, .provisional, .ephemeral:
                    // 已授权：直接拉 token 并上报
                    self.registerForRemoteNotificationsAndFetch()
                    completion(false)
                @unknown default:
                    completion(false)
                }
            }
        }
    }

    // MARK: - System Authorization

    private func requestSystemAuthorization() {
        let options: UNAuthorizationOptions = [.alert, .sound, .badge]
        UNUserNotificationCenter.current().requestAuthorization(options: options) { [weak self] granted, error in
            if let error = error {
                print("❌ [Push] 请求通知权限错误: \(error.localizedDescription)")
            }
            DispatchQueue.main.async {
                if granted {
                    print("✅ [Push] 通知权限已授权，埋点 600")
                    EventTrackingService.recordEvent(withCode: "600")
                    self?.registerForRemoteNotificationsAndFetch()
                } else {
                    print("❌ [Push] 通知权限被拒绝，埋点 601")
                    EventTrackingService.recordEvent(withCode: "601")
                }
            }
        }
    }

    private func registerForRemoteNotificationsAndFetch() {
        UIApplication.shared.registerForRemoteNotifications()
        // 同时主动拉一次 FCM token（APNs token 在 AppDelegate 回调里也会触发一次）
        FCMTokenManager.shared.fetchAndReport()
    }

    // MARK: - Secondary Dialog (denied 状态时引导用户去设置)

    private func showSecondaryDialog(from presenter: UIViewController) {
        let alert = CommonAlertView()
        alert.style = .twoButtons
        alert.title = "Tips"
        alert.message = secondaryDialogMessage
        alert.setCancelTitle("Cancel")
        alert.setConfirmTitle("Go to Settings")

        alert.onConfirm = { [weak self] in
            self?.openAppSettings()
        }
        alert.onCancel = {
            // 拒绝二次引导，按"用户拒绝"再埋一次 601
            print("❌ [Push] 二次弹窗被取消，埋点 601")
            EventTrackingService.recordEvent(withCode: "601")
        }
        alert.show()
    }

    private func openAppSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        if UIApplication.shared.canOpenURL(url) {
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
        }
    }

    // MARK: - Check Date

    private func markCheckedToday() {
        UserDefaults.standard.set(Date(), forKey: lastCheckDateKey)
    }
}
