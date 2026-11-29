//
//  VirtualAccessoryShim.h
//  iap2loc
//
//  The only place that touches CoreAccessories' private transport client. Everything is resolved
//  dynamically and validated before use: the framework is not public, its selectors and enum values
//  change between releases, and a wrong call must fail loudly instead of crashing the app.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Opaque endpoint handle: two socketpairs, a pump thread and the UUIDs of the published objects.
typedef struct ACCEndpoint *ACCEndpointRef;

/// True when the private framework loaded and the transport client class exists.
BOOL ACCEndpointAvailable(void);

/// Why the framework could not be used, or nil.
NSString *_Nullable ACCEndpointLoadError(void);

/// Which selectors were found and how they are typed, for the diagnostics screen.
NSString *ACCEndpointDiagnostics(void);

/// Creates, publishes and probes a virtual accessory endpoint.
/// Returns NULL and fills `error` when the framework is unavailable or the endpoint does not echo
/// the iAP2 detect sequence.
ACCEndpointRef _Nullable ACCEndpointOpen(NSInteger connectionType,
                                         NSInteger transportType,
                                         NSInteger protocolType,
                                         BOOL probe,
                                         NSTimeInterval probeTimeout,
                                         NSError *_Nullable *_Nullable error);

/// Blocking read with a short internal timeout. >0 bytes read, 0 on timeout, -1 once closed.
ssize_t ACCEndpointRead(ACCEndpointRef endpoint, void *buffer, size_t length);

/// Writes everything, retrying while the socket reports EAGAIN for up to 1.5 s.
BOOL ACCEndpointWrite(ACCEndpointRef endpoint, const void *buffer, size_t length);

void ACCEndpointClose(ACCEndpointRef _Nullable endpoint);

/// The endpoint UUID the system assigned, for logging.
NSString *ACCEndpointUUID(ACCEndpointRef endpoint);

NS_ASSUME_NONNULL_END
