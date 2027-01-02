// SPDX-License-Identifier: GPL-3.0-only
//
//  LiquidGlassContainers.h
//  Container lookup shim for the third-party Liquid Glass adapters.
//
//  The adapters were written against LiquidGlassHelper's AppContainer.m, which
//  enumerated /private/var/mobile/Containers/Data/Application through its own
//  hotd0g copy. GestaltX already has a verified LaunchServices inventory, so
//  this shim resolves the same cache keys and marker files from that inventory
//  and grants access through GestaltX/WCLab's existing sandbox layer.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Replace the bundle-ID -> data-container map used by the lookup functions.
/// The scanner calls this once per run with the containers it already verified.
void GXLGRegisterContainers(NSDictionary<NSString *, NSString *> *containers);

/// Registered containers, keyed by bundle ID.
NSDictionary<NSString *, NSString *> *GXLGRegisteredContainers(void);

/// Resolve one registered container for a supported bundle ID.
NSString *_Nullable GXLGContainerForBundleID(NSString *bundleID);

/// Original LiquidGlassHelper signatures. Equivalent behaviour, GestaltX access.
NSArray<NSString *> *WCAllAppDataContainers(NSMutableString *_Nullable log);
NSString *_Nullable WCAppContainerFind(NSString *cacheKey,
                                       NSArray<NSArray<NSString *> *> *markerGroups,
                                       NSMutableString *_Nullable log);

/// Grant and return only the registered containers for these bundle IDs. The
/// adapters that need to scan a container (X, TikTok fallback) use this instead
/// of touching every supported app's container.
NSArray<NSString *> *GXLGContainersForBundleIDs(NSArray<NSString *> *bundleIDs);

NS_ASSUME_NONNULL_END
