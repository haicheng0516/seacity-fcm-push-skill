//
//  SCNotificationPermissionCoordinator.m
//  {{APP_NAME}}
//
//  ⚠️ 必改点：
//    1. 埋点码 600/601 如与宿主约定不符请替换
//    2. `showNotificationPermissionGuideAlertWithConfirmBlock:cancelBlock:` 是本 skill
//       附带的 SCAlertFactory 扩展，需先把 snippet 合并到宿主 SCAlertFactory 中
//

#import "SCNotificationPermissionCoordinator.h"
#import "SCFCMTokenManager.h"
#import "SCBuriedPointService.h"
#import "SCAlertFactory.h"
#import "DHCommonMacros.h"
#import <UIKit/UIKit.h>
#import <UserNotifications/UserNotifications.h>

static NSString * const kLastCheckDateKey = @"SCNotificationPermission.LastCheckDate";

@implementation SCNotificationPermissionCoordinator

+ (instancetype)sharedManager {
    static SCNotificationPermissionCoordinator *s_instance;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        s_instance = [[SCNotificationPermissionCoordinator alloc] init];
    });
    return s_instance;
}

- (instancetype)init {
    if (self = [super init]) {
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(handleAppDidBecomeActive)
                                                     name:UIApplicationDidBecomeActiveNotification
                                                   object:nil];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

#pragma mark - Did Become Active

- (void)handleAppDidBecomeActive {
    [[UNUserNotificationCenter currentNotificationCenter] getNotificationSettingsWithCompletionHandler:^(UNNotificationSettings * _Nonnull settings) {
        UNAuthorizationStatus s = settings.authorizationStatus;
        if (s != UNAuthorizationStatusAuthorized
            && s != UNAuthorizationStatusProvisional
            && s != UNAuthorizationStatusEphemeral) {
            return;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            [[UIApplication sharedApplication] registerForRemoteNotifications];
            [[SCFCMTokenManager sharedManager] fetchAndReport];
        });
    }];
}

#pragma mark - Public

- (BOOL)hasCheckedToday {
    NSDate *last = [[NSUserDefaults standardUserDefaults] objectForKey:kLastCheckDateKey];
    if (![last isKindOfClass:[NSDate class]]) return NO;
    return [[NSCalendar currentCalendar] isDateInToday:last];
}

- (void)checkAndRequestIfNeededFromPresenter:(UIViewController *)presenter
                                   completion:(void (^)(BOOL))completion {
    if (self.hasCheckedToday) {
        if (completion) completion(NO);
        return;
    }

    __weak typeof(self) weakSelf = self;
    [[UNUserNotificationCenter currentNotificationCenter] getNotificationSettingsWithCompletionHandler:^(UNNotificationSettings * _Nonnull settings) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) {
            dispatch_async(dispatch_get_main_queue(), ^{ if (completion) completion(NO); });
            return;
        }

        dispatch_async(dispatch_get_main_queue(), ^{
            [self markCheckedToday];

            switch (settings.authorizationStatus) {
                case UNAuthorizationStatusNotDetermined: {
                    [self requestSystemAuthorization];
                    if (completion) completion(YES);
                    break;
                }
                case UNAuthorizationStatusDenied: {
                    [self showSecondaryDialogFromPresenter:presenter];
                    if (completion) completion(YES);
                    break;
                }
                case UNAuthorizationStatusAuthorized:
                case UNAuthorizationStatusProvisional:
                case UNAuthorizationStatusEphemeral: {
                    [self registerAndFetch];
                    if (completion) completion(NO);
                    break;
                }
                default:
                    if (completion) completion(NO);
                    break;
            }
        });
    }];
}

#pragma mark - System Authorization

- (void)requestSystemAuthorization {
    UNAuthorizationOptions options = UNAuthorizationOptionAlert | UNAuthorizationOptionSound | UNAuthorizationOptionBadge;
    __weak typeof(self) weakSelf = self;
    [[UNUserNotificationCenter currentNotificationCenter] requestAuthorizationWithOptions:options
                                                                        completionHandler:^(BOOL granted, NSError * _Nullable error) {
        if (error) {
            SCLog(@"❌ [Push] 请求通知权限错误: %@", error.localizedDescription);
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (granted) {
                SCLog(@"✅ [Push] 通知权限已授权，埋点 600");
                [SCBuriedPointService recordEventWithCode:@"600"];
                [weakSelf registerAndFetch];
            } else {
                SCLog(@"❌ [Push] 通知权限被拒绝，埋点 601");
                [SCBuriedPointService recordEventWithCode:@"601"];
            }
        });
    }];
}

- (void)registerAndFetch {
    [[UIApplication sharedApplication] registerForRemoteNotifications];
    [[SCFCMTokenManager sharedManager] fetchAndReport];
}

#pragma mark - Secondary Dialog

- (void)showSecondaryDialogFromPresenter:(UIViewController *)presenter {
    [SCAlertFactory showNotificationPermissionGuideAlertWithConfirmBlock:^{
        [self openAppSettings];
    } cancelBlock:^{
        SCLog(@"❌ [Push] 二次弹窗被取消，埋点 601");
        [SCBuriedPointService recordEventWithCode:@"601"];
    }];
}

- (void)openAppSettings {
    NSURL *url = [NSURL URLWithString:UIApplicationOpenSettingsURLString];
    if (url && [[UIApplication sharedApplication] canOpenURL:url]) {
        [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
    }
}

#pragma mark - Check Date

- (void)markCheckedToday {
    [[NSUserDefaults standardUserDefaults] setObject:[NSDate date] forKey:kLastCheckDateKey];
}

@end
