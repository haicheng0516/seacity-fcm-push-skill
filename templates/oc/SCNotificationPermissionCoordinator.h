//
//  SCNotificationPermissionCoordinator.h
//  {{APP_NAME}}
//
//  通知权限请求调度：
//  - 一天检查一次
//  - 首次 notDetermined：直接拉系统弹窗；同意 → 埋 600 并拉 FCM token；拒绝 → 埋 601
//  - 已拒绝（.denied）：二次引导弹窗去设置
//  - 已授权：直接尝试 registerForRemoteNotifications + 拉 token
//
//  依赖（宿主工程需提供）：
//    - SCFCMTokenManager（本 skill 另一文件）
//    - SCBuriedPointService (+ recordEventWithCode:)
//    - SCAlertFactory (+ showNotificationPermissionGuideAlertWithConfirmBlock:cancelBlock:)
//    - DHCommonMacros (SCLog 宏)
//

#import <Foundation/Foundation.h>

@class UIViewController;

NS_ASSUME_NONNULL_BEGIN

@interface SCNotificationPermissionCoordinator : NSObject

+ (instancetype)sharedManager;

/// 今天是否已检查过
@property (nonatomic, readonly) BOOL hasCheckedToday;

/// 执行权限检查；completion 返回是否真的弹了窗（供上层弹窗队列排队判断）。
- (void)checkAndRequestIfNeededFromPresenter:(UIViewController *)presenter
                                   completion:(void(^ _Nullable)(BOOL didPresent))completion;

@end

NS_ASSUME_NONNULL_END
