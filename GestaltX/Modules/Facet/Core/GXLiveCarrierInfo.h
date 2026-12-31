// SPDX-License-Identifier: GPL-3.0-only
//
//  GXLiveCarrierInfo.h
//  Best-effort read of the carrier names and SIM labels that iOS currently
//  shows in Control Center.
//
//  iOS 27's status bar override archive replaces the whole cellular entry.
//  Apps like Facet therefore have to write the current name/label back when
//  they only want to change signal bars or the network type. Public
//  CoreTelephony returns placeholders on modern iOS, so this helper probes the
//  private telephony status domain first and the private CoreTelephony client
//  second. Both can be denied by the sandbox: an empty or ok=NO result means
//  "unknown", never "there is no carrier name".
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface GXLiveCarrierInfo : NSObject

/// Returns a dictionary with these keys:
///   ok             NSNumber (at least one carrier name was read)
///   primaryName    NSString, the data SIM's operator name (status bar row 1)
///   primaryLabel   NSString, the data SIM's label
///   secondaryName  NSString, the other SIM's operator name (row 2)
///   secondaryLabel NSString, the other SIM's label
///   simCount       NSNumber, 0 unknown / 1 / 2
///   source         NSString, e.g. "systemstatus+coretelephony"
///   notes          NSString, short diagnostics for the session log
/// Missing strings are omitted by the callee (never nil in the returned dict).
+ (NSDictionary<NSString *, id> *)snapshotWithTimeout:(NSTimeInterval)seconds;

/// Counts active cellular services using only public CoreTelephony. It works
/// even when operator names are placeholders, and is used to decide whether a
/// dual-SIM device should be asked for both SIM labels.
+ (NSInteger)publicSIMCount;

@end

NS_ASSUME_NONNULL_END
