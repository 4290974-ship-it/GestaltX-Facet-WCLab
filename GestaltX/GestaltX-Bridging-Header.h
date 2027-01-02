//
//  GestaltX-Bridging-Header.h
//  GestaltX
//
//  Use this file to import your target's public headers that you would like to expose to Swift.
//

#include "worse_query.h"

#import "GXEntitlementsReader.h"

#import "GXMobileGestaltImage.h"

#import "GXDeviceIdentity.h"
#import "GXCustomizationAccess.h"
#import "GXHotd0gAccess.h"
#import "GXMGTokenAccess.h"
#import "GXSandboxToken.h"
#import "GXProbeShim.h"

// Native device console (gx_device_console). Declarations only; the symbols are
// linked when the app is built with the GXDEVICECONSOLE compilation condition and
// the GXDeviceConsole xcframework. See Native/DeviceConsole/INTEGRATION.md.
#import "GXDeviceConsole.h"

// Facet 0.2.6 module (merged toolbox). Facet keeps its own self-contained
// siriactionsd transport and plain-bookmark fallback; these headers expose its
// status-bar encoder and CPBitmap writer to the ported Swift stores.
#import "Modules/Facet/Access/Hotd0gShim.h"
#import "Modules/Facet/Access/StatusBar.h"
#import "Modules/Facet/Access/CCBitmapWriter.h"
#import "Modules/Facet/Core/GXLiveCarrierInfo.h"

// WCLab 2.0.5 module (merged WeChat experiments). Path grants from WCSandbox /
// WCHotd0g now route through GestaltX's GXCustomizationAccess via the adapter
// in Modules/WCLab/Core/WCHotd0g.m.
#import "Modules/WCLab/Core/WCSandbox.h"
#import "Modules/WCLab/Core/ExptStore.h"
#import "Modules/WCLab/Core/WCLabCrypto.h"
#import "Modules/WCLab/Core/WCLabExptEngine.h"
#import "Modules/WCLab/Core/WCLabHotUpdate.h"
#import "Modules/WCLab/Core/WCLabDynaCfg.h"
#import "Modules/WCLab/Core/WCHotd0g.h"

// Third-party Liquid Glass adapters (ported from GPL-3.0 LiquidGlassHelper,
// with GestaltX container/access shims). See
// Modules/Facet/Core/LiquidGlassBackend/LICENSE-LiquidGlassHelper-GPL-3.0.txt.
#import "Modules/Facet/Core/LiquidGlassBackend/LiquidGlassContainers.h"
#import "Modules/Facet/Core/LiquidGlassBackend/LiquidGlassZstd.h"
#import "Modules/Facet/Core/LiquidGlassBackend/QQGlass.h"
#import "Modules/Facet/Core/LiquidGlassBackend/XHSConfig.h"
