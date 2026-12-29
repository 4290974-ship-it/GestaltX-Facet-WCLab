// SPDX-License-Identifier: GPL-3.0-only
//
//  WCHotd0g.m
//  GestaltX — WeChat Lab merge
//
//  Compatibility adapter for WCLab's WCHotd0g.h API, backed by GestaltX's access
//  layer instead of WCLab 2.0.5's hotd0g transport.
//
//  Why: WCLab 2.0.5's shipped hotd0g carrier bootstrap is broken on iOS 27.3 final.
//  It hardcodes the iCloud Drive CloudDocs bookmark and splits the carrier
//  identifier on "/", so it can fail with "no provider carrier"; worse_query is
//  fixed from 27.3 beta 2 on, so the fallback is gone. GestaltX 1.2.4 already ships
//  a maintained hotd0g backend (GXHotd0gAccess) with several carrier anchors,
//  routing/token support and GestaltX's own worse_query. We only translate the old
//  API onto GXCustomizationAccess acquirePath: / GXHotd0gAccess; there is no second
//  XPC transport and no WCLab carrier/bookmark code in this file.
//
//  Handle semantics:
//    * WCHotd0gGrant returns GestaltX's handle unchanged (a sandbox extension handle,
//      or GXSandboxTokenLeaseHandle == INT64_MAX when an imported token already
//      covers the path), or a negative error code.
//    * WCHotd0gRelease forwards to GestaltX's worse_query_release, skipping negatives
//      and both sentinels (INT64_MAX: GX token lease and WCSandbox's WC_DIRECT_HANDLE).
//
//  WCSandbox.m still contains its legacy App Group / worse_query fallback
//  (WCGrantViaGroups). It is left untouched and runs only after this adapter fails.
//

#import "WCHotd0g.h"
#import "worse_query.h"

#import "../../../GXCustomizationAccess.h"
#import "../../../GXHotd0gAccess.h"
#import "../../../GXSandboxToken.h"

#include <stdint.h>

/// Last grant result, shown in WCHotd0gDiagnostics().
static NSString *WCHLastGrantLog;

static void WCHLabLog(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);
static void WCHLabLog(NSString *format, ...) {
    va_list arguments;
    va_start(arguments, format);
    NSString *message = [[NSString alloc] initWithFormat:format arguments:arguments];
    va_end(arguments);
    NSLog(@"[WCLab][hotd0g→GX] %@", message);
    // WCLabStore still listens for this notification and shows it in the Lab log.
    [[NSNotificationCenter defaultCenter] postNotificationName:@"WCLab.sandbox.log"
                                                        object:nil
                                                      userInfo:@{@"message": message}];
}

static NSString *WCHSelectedRouteName(void) {
    NSInteger route = [GXCustomizationAccess selectedAccessRoute];
    return [GXCustomizationAccess accessRouteNameForValue:route];
}

#pragma mark - public API

BOOL WCHotd0gCanReach(NSString *path) {
    if (![path isKindOfClass:NSString.class] || path.length == 0) return NO;
    NSString *normalized = path;
    if ([normalized hasPrefix:@"/var/"]) {
        normalized = [@"/private" stringByAppendingString:normalized];
    }
    // Static reachability only. GestaltX performs the real authorization and
    // reports its own errors; its hotd0g backend can reach the whole
    // /private/var/mobile tree (Containers/Media through PhotosFileProvider, the
    // rest through LocalStorage fid=<inode>). /private/var/containers is included
    // so the bundle-container scan can at least attempt the LocalStorage route.
    return [normalized hasPrefix:@"/private/var/mobile/"] ||
           [normalized hasPrefix:@"/private/var/containers/"];
}

int64_t WCHotd0gGrant(NSString *path, NSString *_Nullable *_Nullable method) {
    if (![path isKindOfClass:NSString.class] || path.length == 0) {
        if (method) *method = @"empty path";
        WCHLastGrantLog = @"empty path";
        WCHLabLog(@"grant failed: empty path");
        return -1;
    }

    int64_t handle = [GXCustomizationAccess acquirePath:path];
    NSString *route = WCHSelectedRouteName();
    if (handle >= 0) {
        NSString *how = (handle == GXSandboxTokenLeaseHandle)
            ? @"imported sandbox token"
            : [NSString stringWithFormat:@"%@ route", route];
        NSString *text = [NSString stringWithFormat:@"granted by GestaltX access (%@)", how];
        if (method) *method = text;
        WCHLastGrantLog = [NSString stringWithFormat:@"%@ → %@", path, text];
        WCHLabLog(@"grant ok: %@", WCHLastGrantLog);
        return handle;
    }

    NSString *text = [NSString stringWithFormat:@"GestaltX access failed (handle=%lld, route=%@)",
                      (long long)handle, route];
    if (method) *method = text;
    WCHLastGrantLog = [NSString stringWithFormat:@"%@ → %@", path, text];
    // GXHotd0gError and worse_query error codes overlap; only decode the code when
    // the route was forced to hotd0g, otherwise point at GestaltX's own log.
    NSString *detail = [route isEqualToString:@"splork"]
        ? [GXHotd0gAccess descriptionForError:handle]
        : @"see GestaltX access log for the underlying failure";
    WCHLabLog(@"grant failed: %@ — %@", WCHLastGrantLog, detail);
    return handle;
}

int64_t WCHotd0gGrantFID(int64_t inode, NSString *_Nullable *_Nullable method) {
    // Only WCLab's own hotd0g had a direct LocalStorage fid= entry point; nothing
    // outside WCHotd0g.m calls it. GestaltX picks the fid route itself from a path.
    (void)inode;
    if (method) *method = @"fid grant is not exposed by the GestaltX adapter";
    WCHLastGrantLog = @"WCHotd0gGrantFID is not supported by the GestaltX adapter";
    WCHLabLog(@"%@", WCHLastGrantLog);
    return -1;
}

void WCHotd0gRelease(int64_t handle) {
    // Negative: error code, not a lease. INT64_MAX: GXSandboxTokenLeaseHandle (an
    // imported token already covers the path; nothing to release) and WCSandbox's
    // WC_DIRECT_HANDLE ("outside the sandbox", also nothing to release).
    if (handle < 0 || handle == INT64_MAX || handle == GXSandboxTokenLeaseHandle) return;
    worse_query_release(handle);
}

void WCHotd0gReset(void) {
    // Drops GestaltX's connection/carrier/inode caches. Route selection stays with
    // GestaltX (GXCustomizationAccess), not with WCLab.
    [GXHotd0gAccess reset];
    WCHLastGrantLog = nil;
}

NSString *WCHotd0gDiagnostics(void) {
    NSInteger routeValue = [GXCustomizationAccess selectedAccessRoute];
    NSArray<NSString *> *tokenPaths = [GXSandboxToken activeTokenPaths];
    NSMutableString *out = [NSMutableString string];
    [out appendString:@"Backend: GestaltX access layer (WCLab 2.0.5 hotd0g transport not compiled)\n"];
    [out appendFormat:@"Selected GestaltX route: %@ (%ld)\n",
     [GXCustomizationAccess accessRouteNameForValue:routeValue], (long)routeValue];
    [out appendFormat:@"hotd0g supported: %@, available: %@\n",
     [GXHotd0gAccess supported] ? @"yes" : @"no",
     [GXHotd0gAccess available] ? @"yes" : @"no"];
    [out appendFormat:@"Imported sandbox token paths: %@ (count %lu)\n",
     tokenPaths.count ? [tokenPaths componentsJoinedByString:@", "] : @"(none)",
     (unsigned long)tokenPaths.count];
    [out appendFormat:@"hotd0g diagnostics: %@\n", [GXHotd0gAccess diagnostics]];
    [out appendFormat:@"Last adapter grant: %@", WCHLastGrantLog ?: @"(none)"];
    return out;
}
