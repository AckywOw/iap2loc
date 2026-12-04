//
//  VirtualAccessoryShim.h
//  iap2loc
//
//  The only place that touches CoreAccessories' private transport client. Everything is resolved
//  dynamically and validated before use: the framework is not public, its selectors and enum values
//  change between releases, and a wrong call must fail loudly instead of crashing the app.
//
//  iOS keeps exactly one link: this virtual endpoint. USB and Bluetooth are not implemented; the
//  identification still declares a USB transport component because iOS rejects the whole
//  identification (0x1D03) when neither component 16 nor 17 is present.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Opaque endpoint handle: one socketpair, a pump thread and the UUIDs of the published objects.
typedef struct ACCEndpoint *ACCEndpointRef;

/// True when the private framework loaded and the transport client class exists.
BOOL ACCEndpointAvailable(void);

/// Why the framework could not be used, or nil.
NSString *_Nullable ACCEndpointLoadError(void);

/// Which selectors were found, how they are typed and what the shim expects, for the diagnostics
/// screen. One line per selector, marking OK / MISMATCH / MISSING.
NSString *ACCEndpointDiagnostics(void);

/// Receives one line per step of the next endpoint creation, so the app log shows exactly where a
/// device run stopped. The block may be called from any thread.
void ACCEndpointSetLogHandler(void (^_Nullable handler)(NSString *line));

/// Resolves the client and opens the XPC connection ahead of time: the first `sharedClient` call is
/// lazy and can take tens of milliseconds. Safe to call from any thread, does nothing on failure.
void ACCEndpointWarmUp(void);

/// Creates, publishes and probes a virtual accessory endpoint.
///
/// `strictSignature` compares the runtime type encodings with the ones the shim calls with and
/// refuses to continue on a mismatch; without it only "selector exists" is checked, which keeps a
/// slightly re-typed ABI usable at the risk of a bad call.
/// `probe` sends the detect sequence and waits for the echo; `probeRequired` turns a missing echo
/// into a hard failure. Without it the endpoint is handed over anyway — the iAP2 link's own detect
/// phase repeats the same check with a much longer window.
/// Returns NULL and fills `error` with a user-facing reason.
ACCEndpointRef _Nullable ACCEndpointOpen(NSInteger connectionType,
                                         NSInteger transportType,
                                         NSInteger protocolType,
                                         BOOL strictSignature,
                                         BOOL probe,
                                         BOOL probeRequired,
                                         NSTimeInterval probeTimeout,
                                         NSError *_Nullable *_Nullable error);

/// True when `probe` was enabled and the marker came back byte for byte. The link must then skip
/// its own Detect: the echo is already consumed (ios-iap2-virtual-endpoint.md §13.2).
BOOL ACCEndpointProbeEchoed(ACCEndpointRef endpoint);

/// Blocking read with a short internal timeout. >0 bytes read, 0 on timeout, -1 once closed.
ssize_t ACCEndpointRead(ACCEndpointRef endpoint, void *buffer, size_t length);

/// Writes everything, retrying while the socket reports EAGAIN for up to 1.5 s.
BOOL ACCEndpointWrite(ACCEndpointRef endpoint, const void *buffer, size_t length);

void ACCEndpointClose(ACCEndpointRef _Nullable endpoint);

/// The endpoint UUID the system assigned, for logging.
NSString *ACCEndpointUUID(ACCEndpointRef endpoint);

NS_ASSUME_NONNULL_END
