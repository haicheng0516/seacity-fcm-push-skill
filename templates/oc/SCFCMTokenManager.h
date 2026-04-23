//
//  SCFCMTokenManager.h
//  {{APP_NAME}}
//
//  负责拉取 Firebase FCM token（带重试），并通过后端"用户信息"接口上报 googleToken。
//  未登录时先暂存，登录后由 SCLoginStateDidChangeNotification 触发补发。
//
//  依赖（宿主工程需提供）：
//    - SCLoginManager (isLoggedIn)
//    - SCEncryptManager (generateRequestBodyWithSignData:requestData:)
//    - SCNetworkManager (post:params:success:failure:)
//    - DHCommonMacros (SCLog 宏, SCLoginStateDidChangeNotification)
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface SCFCMTokenManager : NSObject

+ (instancetype)sharedManager;

/// 拉取 token 并尝试上报（带简单指数退避重试）。
/// AppDelegate 拿到 APNs token 后 / 权限授权成功后调用。
- (void)fetchAndReport;

/// 重置上报状态（如需要重新上报）
- (void)resetReportFlag;

@end

NS_ASSUME_NONNULL_END
