// SPDX-License-Identifier: GPL-3.0-only
//
//  LiquidGlassContainers.m
//  See LiquidGlassContainers.h. This file intentionally implements only the two
//  container helpers the third-party adapters call; it does not port the helper
//  hotd0g stack.
//

#import "LiquidGlassContainers.h"
#import "../../../../GXCustomizationAccess.h"
#import "../../../WCLab/Core/WCSandbox.h"

static NSMutableDictionary<NSString *, NSString *> *gGXLGContainers;
static NSMutableDictionary<NSString *, NSNumber *> *gGXLGLeases;

static NSObject *GXLGLock(void) {
    static NSObject *lock;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ lock = [NSObject new]; });
    return lock;
}

static NSArray<NSString *> *GXLGSupportedBundleIDs(void) {
    static NSArray<NSString *> *ids;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        ids = @[
            @"com.tencent.mqq",
            @"com.atebits.Tweetie2",
            @"com.sina.weibo",
            @"com.taobao.taobao4iphone",
            @"com.xingin.discover",
            @"tv.danmaku.bilianime",
            @"com.bilibili.inter",
            @"com.dianping.dpscope",
            @"com.zhiliaoapp.musically",
            @"com.ss.iphone.ugc.Ame",
        ];
    });
    return ids;
}

static NSDictionary<NSString *, NSArray<NSString *> *> *GXLGCacheKeyMap(void) {
    static NSDictionary<NSString *, NSArray<NSString *> *> *map;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        map = @{
            @"liquidglasshelper.qq.container": @[@"com.tencent.mqq"],
            @"liquidglasshelper.container.taobao": @[@"com.taobao.taobao4iphone"],
            @"liquidglasshelper.container.weibo": @[@"com.sina.weibo"],
            @"liquidglasshelper.container.xhs.v4": @[@"com.xingin.discover"],
            @"liquidglasshelper.container.bili": @[@"tv.danmaku.bilianime"],
            @"liquidglasshelper.container.biliintl": @[@"com.bilibili.inter"],
            @"liquidglasshelper.container.dp": @[@"com.dianping.dpscope"],
            @"liquidglasshelper.container.tiktok": @[@"com.zhiliaoapp.musically", @"com.ss.iphone.ugc.Ame"],
        };
    });
    return map;
}

static NSDictionary<NSString *, NSString *> *GXLGInventoryContainers(void) {
    NSDictionary *raw = [GXCustomizationAccess launchApplicationInventory:NO];
    NSArray *items = raw[@"applications"];
    if (![items isKindOfClass:NSArray.class] || items.count == 0) {
        raw = [GXCustomizationAccess launchApplicationInventory:YES];
        items = raw[@"applications"];
    }
    NSMutableDictionary<NSString *, NSString *> *out = [NSMutableDictionary dictionary];
    for (NSDictionary *item in items) {
        if (![item isKindOfClass:NSDictionary.class]) continue;
        NSString *identifier = item[@"identifier"];
        NSString *container = item[@"container"];
        if (![identifier isKindOfClass:NSString.class] || ![container isKindOfClass:NSString.class]) continue;
        if (![GXLGSupportedBundleIDs() containsObject:identifier]) continue;
        id installed = item[@"installed"];
        if ([installed isKindOfClass:NSNumber.class] && ![installed boolValue]) continue;
        out[identifier] = container;
    }
    return out;
}

void GXLGRegisterContainers(NSDictionary<NSString *, NSString *> *containers) {
    @synchronized (GXLGLock()) {
        gGXLGContainers = [containers mutableCopy] ?: [NSMutableDictionary dictionary];
    }
}

NSDictionary<NSString *, NSString *> *GXLGRegisteredContainers(void) {
    @synchronized (GXLGLock()) {
        if (gGXLGContainers.count) return [gGXLGContainers copy];
    }
    return GXLGInventoryContainers();
}

NSString *_Nullable GXLGContainerForBundleID(NSString *bundleID) {
    if (!bundleID.length) return nil;
    return GXLGRegisteredContainers()[bundleID];
}

static BOOL GXLGContainerHasMarkers(NSString *container, NSArray<NSArray<NSString *> *> *groups) {
    if (!groups.count) return YES;
    NSFileManager *fm = NSFileManager.defaultManager;
    for (NSArray<NSString *> *group in groups) {
        if (![group isKindOfClass:NSArray.class]) continue;
        BOOL all = YES;
        for (NSString *relative in group) {
            if (![relative isKindOfClass:NSString.class]) { all = NO; break; }
            NSString *path = [container stringByAppendingPathComponent:relative];
            if (![fm fileExistsAtPath:path]) { all = NO; break; }
        }
        if (all) return YES;
    }
    return NO;
}

static BOOL GXLGHoldAccess(NSString *container) {
    if (!container.length) return NO;
    @synchronized (GXLGLock()) {
        if (gGXLGLeases[container]) return YES;
    }
    // WCLab's grant uses the same GXHotd0g adapter; try GX directly first so
    // this feature keeps working if WCLab's fallback changes independently.
    int64_t lease = [GXCustomizationAccess acquirePath:container];
    if (lease < 0) {
        lease = WCGrantAccess(container, NULL);
    }
    if (lease < 0) return NO;
    @synchronized (GXLGLock()) {
        if (!gGXLGLeases) gGXLGLeases = [NSMutableDictionary dictionary];
        if (!gGXLGLeases[container]) gGXLGLeases[container] = @(lease);
    }
    return YES;
}

NSArray<NSString *> *WCAllAppDataContainers(NSMutableString *_Nullable log) {
    return GXLGContainersForBundleIDs(GXLGSupportedBundleIDs());
}

NSArray<NSString *> *GXLGContainersForBundleIDs(NSArray<NSString *> *bundleIDs) {
    if (!bundleIDs.count) return @[];
    NSDictionary<NSString *, NSString *> *map = GXLGRegisteredContainers();
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    // Stable order makes the adapters' "first matching container" deterministic.
    for (NSString *bundleID in bundleIDs) {
        NSString *container = map[bundleID];
        if (!container.length || [seen containsObject:container]) continue;
        if (!GXLGHoldAccess(container)) continue;
        [seen addObject:container];
        [out addObject:container];
    }
    return out;
}

NSString *_Nullable WCAppContainerFind(NSString *cacheKey,
                                       NSArray<NSArray<NSString *> *> *markerGroups,
                                       NSMutableString *_Nullable log) {
    NSDictionary<NSString *, NSString *> *map = GXLGRegisteredContainers();
    NSArray<NSString *> *preferred = cacheKey.length ? GXLGCacheKeyMap()[cacheKey] : nil;
    NSMutableArray<NSString *> *orderedIDs = [NSMutableArray array];
    if (preferred.count) {
        [orderedIDs addObjectsFromArray:preferred];
    } else {
        [orderedIDs addObjectsFromArray:GXLGSupportedBundleIDs()];
    }
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    for (NSString *bundleID in orderedIDs) {
        NSString *container = map[bundleID];
        if (!container.length || [seen containsObject:container]) continue;
        [seen addObject:container];
        if (!GXLGContainerHasMarkers(container, markerGroups)) continue;
        if (!GXLGHoldAccess(container)) {
            if (log) [log appendFormat:@"Access denied for %@\n", container];
            continue;
        }
        if (log) [log appendFormat:@"%@ → %@ (%@)\n", cacheKey ?: @"container", bundleID, container];
        return container;
    }
    if (log) [log appendFormat:@"No container matched '%@'\n", cacheKey ?: @""];
    return nil;
}
