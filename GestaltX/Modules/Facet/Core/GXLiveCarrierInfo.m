// SPDX-License-Identifier: GPL-3.0-only
//
//  GXLiveCarrierInfo.m
//  Runtime-only use of CoreTelephonyClient / STTelephonyStatusDomain. No
//  private headers are imported and no private framework is linked, so the
//  app still builds and launches on systems where these APIs moved or vanished.
//

#import "GXLiveCarrierInfo.h"

#import <dlfcn.h>
#import <objc/runtime.h>

@interface GXCTClient : NSObject
- (id)getSubscriptionInfoWithError:(NSError **)error;
- (id)getCurrentDataSubscriptionContextSync:(id *)error;
- (id)getPreferredDataSubscriptionContextSync:(NSError **)error;
- (NSString *)getLocalizedOperatorName:(id)context error:(NSError **)error;
- (NSString *)getOperatorName:(id)context error:(NSError **)error;
- (NSString *)copyLabel:(id)context error:(NSError **)error;
- (id)getSubscriptionUserFacingName:(id)context error:(NSError **)error;
- (id)getSimLabel:(id)context error:(NSError **)error;
@end

// STTelephonyStatusDomain inherits these from STStatusDomain. Declaring the
// shape here lets ARC type-check the observation block without linking or
// importing SystemStatus headers.
@interface GXSTDomain : NSObject
- (id)data;
- (void)observeData:(void (^)(id data))block;
- (void)invalidate;
@end

@interface GXLiveCarrierInfo ()
+ (NSDictionary<NSString *, id> *)snapshot;
+ (NSDictionary<NSString *, id> *)systemStatusSnapshot:(NSMutableString *)notes;
+ (NSDictionary<NSString *, id> *)coreTelephonySnapshot:(NSMutableString *)notes;
+ (void)merge:(NSDictionary<NSString *, id> *)incoming
          into:(NSMutableDictionary<NSString *, id> *)best
       sources:(NSMutableArray<NSString *> *)sources
      simCount:(NSInteger *)simCount;
@end

static NSString *GXTrim(id value)
{
    if (![value isKindOfClass:NSString.class]) return @"";
    return [(NSString *)value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

static BOOL GXLooksLikeCarrierName(NSString *name)
{
    if (name.length == 0) return NO;
    NSString *lower = name.lowercaseString;
    NSSet<NSString *> *bad = [NSSet setWithArray:@[
        @"--", @"-", @"unknown", @"no service", @"searching", @"not available",
        @"无服务", @"正在搜索", @"未知",
    ]];
    return ![bad containsObject:lower] && ![bad containsObject:name];
}

static long long GXSlot(id context)
{
    @try {
        id value = [context valueForKey:@"slotID"];
        if ([value respondsToSelector:@selector(longLongValue)]) return [value longLongValue];
    } @catch (__unused NSException *exception) {
        return 0;
    }
    return 0;
}

static BOOL GXPresent(id context)
{
    @try {
        id value = [context valueForKey:@"isSimPresent"];
        if ([value isKindOfClass:NSNumber.class]) return [value boolValue];
    } @catch (__unused NSException *exception) {
        return YES;
    }
    return YES;
}

static NSString *GXContextIdentity(id context)
{
    @try {
        id value = [context valueForKey:@"labelID"];
        if ([value isKindOfClass:NSString.class]) return (NSString *)value;
    } @catch (__unused NSException *exception) {
        return @"";
    }
    return @"";
}

static void GXAppendNote(NSMutableString *notes, NSString *note)
{
    if (note.length == 0) return;
    if (notes.length) [notes appendString:@"; "];
    [notes appendString:note];
}

/// Reads one subscription context. The label is tried through the context's
/// own property first, then through the private label getters.
static NSDictionary<NSString *, NSString *> *GXReadContext(GXCTClient *client, id context, NSMutableString *notes)
{
    NSString *name = @"";
    NSString *label = @"";
    NSError *error = nil;

    if ([client respondsToSelector:@selector(getLocalizedOperatorName:error:)]) {
        @try {
            name = GXTrim([client getLocalizedOperatorName:context error:&error]);
        } @catch (NSException *exception) {
            GXAppendNote(notes, @"localized name call threw");
        }
    }
    if (!GXLooksLikeCarrierName(name) && [client respondsToSelector:@selector(getOperatorName:error:)]) {
        @try {
            error = nil;
            NSString *raw = GXTrim([client getOperatorName:context error:&error]);
            if (GXLooksLikeCarrierName(raw)) name = raw;
        } @catch (NSException *exception) {
            GXAppendNote(notes, @"operator name call threw");
        }
    }
    if (!GXLooksLikeCarrierName(name)) name = @"";

    @try {
        label = GXTrim([context valueForKey:@"label"]);
    } @catch (__unused NSException *exception) {
        label = @"";
    }
    if (label.length == 0 && [client respondsToSelector:@selector(copyLabel:error:)]) {
        @try {
            error = nil;
            label = GXTrim([client copyLabel:context error:&error]);
        } @catch (NSException *exception) {
            GXAppendNote(notes, @"SIM label call threw");
        }
    }
    if (label.length == 0 && [client respondsToSelector:@selector(getSubscriptionUserFacingName:error:)]) {
        @try {
            error = nil;
            label = GXTrim([client getSubscriptionUserFacingName:context error:&error]);
        } @catch (__unused NSException *exception) {
            label = @"";
        }
    }
    if (label.length == 0 && [client respondsToSelector:@selector(getSimLabel:error:)]) {
        @try {
            error = nil;
            id simLabel = [client getSimLabel:context error:&error];
            if ([simLabel isKindOfClass:NSObject.class]) {
                label = GXTrim([simLabel valueForKey:@"text"]);
            }
        } @catch (__unused NSException *exception) {
            label = @"";
        }
    }
    if ([label isEqualToString:@"--"]) label = @"";

    return @{ @"name": name ?: @"", @"label": label ?: @"" };
}

static NSArray *GXContextsFromSubscriptionInfo(id info)
{
    if (!info) return @[];
    for (NSString *key in @[@"subscriptionsInUse", @"subscriptions", @"subscriptionsValid"]) {
        id value = nil;
        @try {
            value = [info valueForKey:key];
        } @catch (__unused NSException *exception) {
            continue;
        }
        if ([value isKindOfClass:NSArray.class]) {
            if ([(NSArray *)value count]) return (NSArray *)value;
        } else if ([value isKindOfClass:NSSet.class]) {
            NSArray *all = [(NSSet *)value allObjects];
            if (all.count) return all;
        } else if ([value isKindOfClass:NSDictionary.class]) {
            NSArray *all = [(NSDictionary *)value allValues];
            if (all.count) return all;
        }
    }
    return @[];
}

@implementation GXLiveCarrierInfo

+ (NSInteger)publicSIMCount
{
    Class infoClass = NSClassFromString(@"CTTelephonyNetworkInfo");
    if (!infoClass) return 0;
    id info = nil;
    @try {
        info = [[infoClass alloc] init];
    } @catch (NSException *exception) {
        return 0;
    }
    if (!info) return 0;

    NSInteger count = 0;
    @try {
        id providers = [info valueForKey:@"serviceSubscriberCellularProviders"];
        if ([providers isKindOfClass:NSDictionary.class]) count = MAX(count, (NSInteger)[(NSDictionary *)providers count]);
    } @catch (__unused NSException *exception) {}
    @try {
        id rats = [info valueForKey:@"serviceCurrentRadioAccessTechnology"];
        if ([rats isKindOfClass:NSDictionary.class]) count = MAX(count, (NSInteger)[(NSDictionary *)rats count]);
    } @catch (__unused NSException *exception) {}
    if (count >= 2) return 2;
    return count == 1 ? 1 : 0;
}

+ (NSDictionary<NSString *, id> *)systemStatusSnapshot:(NSMutableString *)notes
{
    Class domainClass = NSClassFromString(@"STTelephonyStatusDomain");
    if (!domainClass) {
        void *handle = dlopen("/System/Library/PrivateFrameworks/SystemStatus.framework/SystemStatus", RTLD_LAZY);
        if (!handle) {
            GXAppendNote(notes, @"SystemStatus unavailable");
            return nil;
        }
        domainClass = NSClassFromString(@"STTelephonyStatusDomain");
    }
    if (!domainClass) {
        GXAppendNote(notes, @"telephony status domain unavailable");
        return nil;
    }

    GXSTDomain *domain = nil;
    @try {
        domain = (GXSTDomain *)[[domainClass alloc] init];
    } @catch (NSException *exception) {
        GXAppendNote(notes, @"status domain init threw");
        return nil;
    }
    if (!domain) return nil;

    __block id snapshot = nil;
    dispatch_semaphore_t semaphore = dispatch_semaphore_create(0);
    @try {
        if ([domain respondsToSelector:@selector(observeData:)]) {
            [domain observeData:^(id data) {
                if (!snapshot && data) {
                    snapshot = data;
                    dispatch_semaphore_signal(semaphore);
                }
            }];
        }
    } @catch (NSException *exception) {
        GXAppendNote(notes, @"status domain observe threw");
    }
    if (!snapshot) {
        @try {
            snapshot = [domain valueForKey:@"data"];
        } @catch (__unused NSException *exception) {}
    }
    if (!snapshot) {
        dispatch_semaphore_wait(semaphore, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.9 * NSEC_PER_SEC)));
    }
    if (!snapshot) {
        @try {
            snapshot = [domain valueForKey:@"data"];
        } @catch (__unused NSException *exception) {}
    }
    @try {
        if ([domain respondsToSelector:@selector(invalidate)]) [domain invalidate];
    } @catch (__unused NSException *exception) {}

    if (!snapshot) {
        GXAppendNote(notes, @"telephony status data unavailable");
        return nil;
    }

    id primary = nil;
    id secondary = nil;
    @try { primary = [snapshot valueForKey:@"primarySIMInfo"]; } @catch (__unused NSException *exception) {}
    @try { secondary = [snapshot valueForKey:@"secondarySIMInfo"]; } @catch (__unused NSException *exception) {}

    NSMutableDictionary<NSString *, id> *result = [NSMutableDictionary dictionary];
    NSInteger simCount = 0;
    if ([primary isKindOfClass:NSObject.class]) {
        @try {
            NSString *name = GXTrim([primary valueForKey:@"serviceDescription"]);
            if (GXLooksLikeCarrierName(name)) result[@"primaryName"] = name;
        } @catch (__unused NSException *exception) {}
        @try {
            NSString *label = GXTrim([primary valueForKey:@"label"]);
            if (label.length == 0) label = GXTrim([primary valueForKey:@"shortLabel"]);
            if (label.length && ![label isEqualToString:@"--"]) result[@"primaryLabel"] = label;
        } @catch (__unused NSException *exception) {}
        @try {
            id present = [primary valueForKey:@"SIMPresent"];
            if (![present isKindOfClass:NSNumber.class] || [present boolValue]) simCount++;
        } @catch (__unused NSException *exception) {
            simCount++;
        }
    }
    if ([secondary isKindOfClass:NSObject.class]) {
        @try {
            NSString *name = GXTrim([secondary valueForKey:@"serviceDescription"]);
            if (GXLooksLikeCarrierName(name)) result[@"secondaryName"] = name;
        } @catch (__unused NSException *exception) {}
        @try {
            NSString *label = GXTrim([secondary valueForKey:@"label"]);
            if (label.length == 0) label = GXTrim([secondary valueForKey:@"shortLabel"]);
            if (label.length && ![label isEqualToString:@"--"]) result[@"secondaryLabel"] = label;
        } @catch (__unused NSException *exception) {}
        @try {
            id present = [secondary valueForKey:@"SIMPresent"];
            if (![present isKindOfClass:NSNumber.class] || [present boolValue]) simCount++;
        } @catch (__unused NSException *exception) {
            simCount++;
        }
    }
    if (result.count == 0) {
        GXAppendNote(notes, @"status domain had no SIM info");
        return nil;
    }
    result[@"simCount"] = @(MIN(simCount, 2));
    result[@"source"] = @"systemstatus";
    result[@"mappingCertain"] = @YES;
    return result;
}

+ (NSDictionary<NSString *, id> *)coreTelephonySnapshot:(NSMutableString *)notes
{
    Class clientClass = NSClassFromString(@"CoreTelephonyClient");
    if (!clientClass) {
        GXAppendNote(notes, @"CoreTelephonyClient unavailable");
        return nil;
    }
    GXCTClient *client = nil;
    @try {
        client = (GXCTClient *)[[clientClass alloc] init];
    } @catch (NSException *exception) {
        GXAppendNote(notes, @"CoreTelephonyClient init threw");
        return nil;
    }
    if (!client) return nil;

    id subscriptionInfo = nil;
    NSError *error = nil;
    @try {
        subscriptionInfo = [client getSubscriptionInfoWithError:&error];
    } @catch (NSException *exception) {
        GXAppendNote(notes, @"subscription info call threw");
    }
    if (!subscriptionInfo) {
        GXAppendNote(notes, @"subscription info unavailable");
        return nil;
    }

    NSArray *contexts = GXContextsFromSubscriptionInfo(subscriptionInfo);
    NSMutableArray<NSDictionary *> *active = [NSMutableArray array];
    for (id context in contexts) {
        if (!GXPresent(context)) continue;
        NSDictionary<NSString *, NSString *> *info = GXReadContext(client, context, notes);
        if (info == nil) continue;
        [active addObject:@{
            @"context": context,
            @"name": info[@"name"] ?: @"",
            @"label": info[@"label"] ?: @"",
            @"slot": @(GXSlot(context)),
            @"identity": GXContextIdentity(context) ?: @"",
        }];
    }
    if (active.count == 0) {
        GXAppendNote(notes, @"no active subscriptions");
        return nil;
    }

    NSDictionary *dataEntry = nil;
    BOOL mappingCertain = YES;
    id dataContext = nil;
    id dataError = nil;
    @try {
        if ([client respondsToSelector:@selector(getCurrentDataSubscriptionContextSync:)]) {
            dataContext = [client getCurrentDataSubscriptionContextSync:&dataError];
        }
    } @catch (NSException *exception) {
        GXAppendNote(notes, @"data context call threw");
    }
    if (dataContext) {
        long long slot = GXSlot(dataContext);
        NSString *identity = GXContextIdentity(dataContext);
        for (NSDictionary *entry in active) {
            if (slot != 0 && [entry[@"slot"] longLongValue] == slot) {
                dataEntry = entry;
                break;
            }
        }
        if (!dataEntry && identity.length) {
            for (NSDictionary *entry in active) {
                if ([entry[@"identity"] isEqualToString:identity]) {
                    dataEntry = entry;
                    break;
                }
            }
        }
    }
    if (!dataEntry) {
        for (NSDictionary *entry in active) {
            id preferred = nil;
            @try { preferred = [entry[@"context"] valueForKey:@"userDataPreferred"]; } @catch (__unused NSException *exception) {}
            if ([preferred isKindOfClass:NSNumber.class] && [preferred boolValue]) {
                dataEntry = entry;
                break;
            }
        }
    }
    if (!dataEntry && [client respondsToSelector:@selector(getPreferredDataSubscriptionContextSync:)]) {
        id preferredContext = nil;
        @try { preferredContext = [client getPreferredDataSubscriptionContextSync:&error]; } @catch (__unused NSException *exception) {}
        if (preferredContext) {
            long long slot = GXSlot(preferredContext);
            for (NSDictionary *entry in active) {
                if (slot != 0 && [entry[@"slot"] longLongValue] == slot) {
                    dataEntry = entry;
                    break;
                }
            }
        }
    }
    if (!dataEntry && active.count == 1) dataEntry = active.firstObject;
    if (!dataEntry) {
        NSArray *sorted = [active sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
            long long left = [a[@"slot"] longLongValue];
            long long right = [b[@"slot"] longLongValue];
            if (left == right) return NSOrderedSame;
            return left < right ? NSOrderedAscending : NSOrderedDescending;
        }];
        dataEntry = sorted.firstObject;
        mappingCertain = NO;
        GXAppendNote(notes, @"data SIM mapping uncertain");
    }

    NSDictionary *otherEntry = nil;
    for (NSDictionary *entry in active) {
        if (entry != dataEntry) {
            otherEntry = entry;
            break;
        }
    }

    NSMutableDictionary<NSString *, id> *result = [NSMutableDictionary dictionary];
    if (!mappingCertain) {
        result[@"simCount"] = @(MIN(active.count, 2));
        result[@"source"] = @"coretelephony";
        result[@"mappingCertain"] = @NO;
        GXAppendNote(notes, @"names not used while the data SIM mapping is uncertain");
        return result;
    }
    NSString *primaryName = dataEntry[@"name"] ?: @"";
    NSString *primaryLabel = dataEntry[@"label"] ?: @"";
    NSString *secondaryName = otherEntry[@"name"] ?: @"";
    NSString *secondaryLabel = otherEntry[@"label"] ?: @"";
    if (primaryName.length) result[@"primaryName"] = primaryName;
    if (primaryLabel.length) result[@"primaryLabel"] = primaryLabel;
    if (secondaryName.length) result[@"secondaryName"] = secondaryName;
    if (secondaryLabel.length) result[@"secondaryLabel"] = secondaryLabel;
    result[@"simCount"] = @(MIN(active.count, 2));
    result[@"source"] = @"coretelephony";
    result[@"mappingCertain"] = @YES;
    BOOL hasNames = result[@"primaryName"] != nil || result[@"secondaryName"] != nil
        || result[@"primaryLabel"] != nil || result[@"secondaryLabel"] != nil;
    if (!hasNames) {
        GXAppendNote(notes, @"CoreTelephony returned no names or labels");
        return nil;
    }
    return result;
}

+ (void)merge:(NSDictionary<NSString *, id> *)incoming
          into:(NSMutableDictionary<NSString *, id> *)best
       sources:(NSMutableArray<NSString *> *)sources
      simCount:(NSInteger *)simCount
{
    if (!incoming) return;
    NSString *source = GXTrim(incoming[@"source"]);
    BOOL contributed = NO;
    for (NSString *key in @[@"primaryName", @"primaryLabel", @"secondaryName", @"secondaryLabel"]) {
        NSString *value = GXTrim(incoming[key]);
        if (value.length && !best[key]) {
            best[key] = value;
            contributed = YES;
        }
    }
    if (source.length && contributed && ![sources containsObject:source]) [sources addObject:source];
    id count = incoming[@"simCount"];
    if ([count isKindOfClass:NSNumber.class] && [count integerValue] > *simCount) {
        *simCount = [count integerValue];
    }
}

+ (NSDictionary<NSString *, id> *)snapshot
{
    NSMutableString *notes = [NSMutableString string];
    NSMutableDictionary<NSString *, id> *best = [NSMutableDictionary dictionary];
    NSMutableArray<NSString *> *sources = [NSMutableArray array];
    NSInteger simCount = 0;

    NSDictionary *status = [self systemStatusSnapshot:notes];
    [self merge:status into:best sources:sources simCount:&simCount];

    BOOL complete = best[@"primaryName"] != nil && best[@"secondaryName"] != nil
        && best[@"primaryLabel"] != nil && best[@"secondaryLabel"] != nil;
    if (!complete) {
        NSDictionary *telephony = [self coreTelephonySnapshot:notes];
        [self merge:telephony into:best sources:sources simCount:&simCount];
    }

    NSInteger publicCount = [self publicSIMCount];
    if (publicCount > simCount) simCount = publicCount;

    best[@"ok"] = @(best[@"primaryName"] != nil || best[@"secondaryName"] != nil);
    best[@"simCount"] = @(MIN(simCount, 2));
    best[@"source"] = sources.count ? [sources componentsJoinedByString:@"+"] : @"none";
    best[@"notes"] = notes.length ? [notes copy] : @"";
    return [best copy];
}

+ (NSDictionary<NSString *, id> *)snapshotWithTimeout:(NSTimeInterval)seconds
{
    if (!(seconds > 0)) seconds = 2.8;
    __block NSDictionary<NSString *, id> *result = nil;
    dispatch_semaphore_t semaphore = dispatch_semaphore_create(0);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        @autoreleasepool {
            result = [self snapshot];
        }
        dispatch_semaphore_signal(semaphore);
    });
    dispatch_time_t deadline = dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC));
    if (dispatch_semaphore_wait(semaphore, deadline) != 0) {
        return @{ @"ok": @NO, @"simCount": @0, @"source": @"timeout",
                  @"notes": @"live carrier lookup timed out" };
    }
    return result ?: @{ @"ok": @NO, @"simCount": @0, @"source": @"none",
                        @"notes": @"live carrier lookup returned nothing" };
}

@end
