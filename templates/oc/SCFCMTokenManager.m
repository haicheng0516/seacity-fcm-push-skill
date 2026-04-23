//
//  SCFCMTokenManager.m
//  {{APP_NAME}}
//
//  ⚠️ 必改点：
//    1. 上报接口路径：下方 `[SCNetworkManager ... post:@"{{USER_INFO_ENDPOINT}}" ...]`
//       替换成宿主工程"用户信息"接口路径（例：/app/v3/user/info）
//    2. 如果宿主工程的登录通知名不叫 SCLoginStateDidChangeNotification，
//       把 handleLoginStateChanged: 里的观察名替换成宿主约定
//    3. `resultCode == 200` 判定与宿主后端协议对齐
//

#import "SCFCMTokenManager.h"
#import "SCLoginManager.h"
#import "SCEncryptManager.h"
#import "SCNetworkManager.h"
#import "DHCommonMacros.h"
#import <FirebaseCore/FirebaseCore.h>
#import <FirebaseMessaging/FirebaseMessaging.h>

@interface SCFCMTokenManager () <FIRMessagingDelegate>
/// 拿到但尚未上报成功的 token（未登录 or 上报失败）
@property (nonatomic, copy, nullable) NSString *pendingToken;
/// 是否已经成功上报过（防止重复上报）
@property (nonatomic, assign) BOOL hasReported;
/// 上报请求防重入
@property (nonatomic, assign) BOOL isReporting;
@end

@implementation SCFCMTokenManager

+ (instancetype)sharedManager {
    static SCFCMTokenManager *s_instance;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        s_instance = [[SCFCMTokenManager alloc] init];
    });
    return s_instance;
}

- (instancetype)init {
    if (self = [super init]) {
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(handleLoginStateChanged:)
                                                     name:SCLoginStateDidChangeNotification
                                                   object:nil];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

#pragma mark - Public

- (void)fetchAndReport {
    // 若 Firebase 未初始化（GoogleService-Info.plist 未放入 bundle），直接跳过避免 crash
    if ([FIRApp defaultApp] == nil) {
        SCLog(@"⚠️ [FCM] Firebase 未初始化，跳过 token 获取");
        return;
    }
    [self fetchTokenWithRetryCount:0];
}

- (void)resetReportFlag {
    self.hasReported = NO;
}

#pragma mark - Token Fetch

- (void)fetchTokenWithRetryCount:(NSInteger)retryCount {
    __weak typeof(self) weakSelf = self;
    [[FIRMessaging messaging] tokenWithCompletion:^(NSString * _Nullable token, NSError * _Nullable error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;

        if (error) {
            SCLog(@"❌ [FCM] 获取 token 失败: %@", error.localizedDescription);
            if (retryCount < 5) {
                NSTimeInterval delay = pow(2.0, (double)retryCount); // 1, 2, 4, 8, 16
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)),
                               dispatch_get_main_queue(), ^{
                    [self fetchTokenWithRetryCount:retryCount + 1];
                });
            }
            return;
        }

        if (token.length == 0) {
            SCLog(@"⚠️ [FCM] token 为空，稍后重试");
            if (retryCount < 5) {
                NSTimeInterval delay = pow(2.0, (double)retryCount);
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)),
                               dispatch_get_main_queue(), ^{
                    [self fetchTokenWithRetryCount:retryCount + 1];
                });
            }
            return;
        }

        SCLog(@"✅ [FCM] 获取 token 成功: %@", token);
        self.pendingToken = token;
        [self reportToken:token];
    }];
}

#pragma mark - Report

- (void)reportToken:(NSString *)token {
    if (self.hasReported) {
        SCLog(@"⚠️ [FCM] token 已上报过，跳过");
        return;
    }
    if (self.isReporting) {
        SCLog(@"⚠️ [FCM] 正在上报中，跳过重复触发");
        return;
    }
    if (![[SCLoginManager sharedManager] isLoggedIn]) {
        SCLog(@"⚠️ [FCM] 未登录，暂存 token 等登录后补发");
        return;
    }

    self.isReporting = YES;

    // googleToken 不参与签名，signParams 为空 dict；dataForRequest 只含 googleToken
    NSDictionary *dataForSign = @{};
    NSDictionary *dataForRequest = @{ @"googleToken": token };
    NSDictionary *body = [[SCEncryptManager sharedManager] generateRequestBodyWithSignData:dataForSign
                                                                               requestData:dataForRequest];

    __weak typeof(self) weakSelf = self;
    [[SCNetworkManager sharedManager] post:@"{{USER_INFO_ENDPOINT}}" // 必改：宿主工程用户信息接口路径
                                    params:body
                                   success:^(id  _Nullable responseObject) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        self.isReporting = NO;

        BOOL ok = NO;
        if ([responseObject isKindOfClass:[NSDictionary class]]) {
            NSNumber *resultCode = responseObject[@"resultCode"];
            ok = (resultCode != nil && resultCode.integerValue == 200);
        }
        if (ok) {
            SCLog(@"✅ [FCM] googleToken 上报成功");
            self.hasReported = YES;
            self.pendingToken = nil;
        } else {
            NSString *msg = @"unknown";
            if ([responseObject isKindOfClass:[NSDictionary class]]) {
                msg = responseObject[@"resultMsg"] ?: @"unknown";
            }
            SCLog(@"❌ [FCM] googleToken 上报失败: %@，暂存等待下次补发", msg);
        }
    } failure:^(NSError * _Nonnull error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        self.isReporting = NO;
        SCLog(@"❌ [FCM] googleToken 上报网络错误: %@", error.localizedDescription);
    }];
}

#pragma mark - Login State Change

- (void)handleLoginStateChanged:(NSNotification *)note {
    BOOL isLoggedIn = [note.userInfo[@"isLoggedIn"] boolValue];
    if (!isLoggedIn) {
        // 登出：清理状态，保证下个账号登录后会重新上报
        SCLog(@"🔁 [FCM] 用户已登出，重置 token 上报状态");
        self.hasReported = NO;
        self.pendingToken = nil;
        return;
    }

    if (self.hasReported) return;

    if (self.pendingToken.length > 0) {
        SCLog(@"🔁 [FCM] 用户已登录，补发暂存 token");
        [self reportToken:self.pendingToken];
    } else {
        [self fetchTokenWithRetryCount:0];
    }
}

#pragma mark - FIRMessagingDelegate

- (void)messaging:(FIRMessaging *)messaging didReceiveRegistrationToken:(NSString *)fcmToken {
    if (fcmToken.length == 0) {
        SCLog(@"⚠️ [FCM] MessagingDelegate 回调 token 为空");
        return;
    }
    SCLog(@"✅ [FCM] MessagingDelegate 回调收到 token: %@", fcmToken);

    if (![fcmToken isEqualToString:self.pendingToken]) {
        // 服务端刷新 token，重置标记重新上报
        self.pendingToken = fcmToken;
        self.hasReported = NO;
        [self reportToken:fcmToken];
    } else if (!self.hasReported) {
        [self reportToken:fcmToken];
    }
}

@end
