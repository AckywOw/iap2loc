//
//  VirtualAccessoryShim.m
//  iap2loc
//
//  Dynamic bridge to CoreAccessories. See VirtualAccessoryShim.h for the contract.
//
//  Layout, after ios-iap2-virtual-endpoint.md:
//    control plane  XPC  (sharedClient → createConnection → createEndpoint → publish)
//    byte plane     two socketpairs (data-out handler writes in, pump thread reads out)
//    protocol plane iAP2 frames, handled above this file by Iap2Link
//
//  iOS only ever uses this virtual endpoint: there is no USB or Bluetooth link here.
//

#import "VirtualAccessoryShim.h"

#import <dlfcn.h>
#import <errno.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <pthread.h>
#import <string.h>
#import <sys/socket.h>
#import <sys/time.h>
#import <unistd.h>

#pragma mark - Framework loading

static const char *kFrameworkPath =
    "/System/Library/PrivateFrameworks/CoreAccessories.framework/CoreAccessories";

static dispatch_once_t gLoadOnce;
static void *gFramework = NULL;
static Class gClientClass = Nil;
static NSString *gLoadError = nil;

static dispatch_once_t gClientOnce;
static id gClient = nil;

static id ACCSharedClient(void);

static dispatch_once_t gLogOnce;
static NSLock *gLogLock = nil;
static void (^gLogHandler)(NSString *) = nil;

static void ACCLogEnsure(void) {
    dispatch_once(&gLogOnce, ^{ gLogLock = [NSLock new]; });
}

void ACCEndpointSetLogHandler(void (^handler)(NSString *)) {
    ACCLogEnsure();
    [gLogLock lock];
    gLogHandler = [handler copy];
    [gLogLock unlock];
}

static void ACCLog(NSString *format, ...) {
    ACCLogEnsure();
    va_list arguments;
    va_start(arguments, format);
    NSString *line = [[NSString alloc] initWithFormat:format arguments:arguments];
    va_end(arguments);

    [gLogLock lock];
    void (^handler)(NSString *) = gLogHandler;
    [gLogLock unlock];

    if (handler != nil) { handler(line); }
}

static void ACCLoadOnce(void) {
    gFramework = dlopen(kFrameworkPath, RTLD_NOW | RTLD_LOCAL);
    if (gFramework == NULL) {
        gFramework = dlopen(kFrameworkPath, RTLD_LAZY | RTLD_LOCAL);
    }
    if (gFramework == NULL) {
        const char *reason = dlerror();
        gLoadError = [NSString stringWithFormat:@"无法加载 CoreAccessories：%s", reason ?: "unknown"];
        return;
    }

    gClientClass = NSClassFromString(@"ACCTransportClient");
    if (gClientClass == Nil) {
        gLoadError = @"CoreAccessories 中找不到 ACCTransportClient";
    }
}

BOOL ACCEndpointAvailable(void) {
    dispatch_once(&gLoadOnce, ^{ ACCLoadOnce(); });
    return gClientClass != Nil;
}

NSString *ACCEndpointLoadError(void) {
    dispatch_once(&gLoadOnce, ^{ ACCLoadOnce(); });
    return gLoadError;
}

#pragma mark - Selector contract

/// The runtime encodings this shim calls with. `i` is int (the enums), `B` is BOOL, `@?` a block.
static NSArray<NSDictionary *> *ACCSpecs(void) {
    static NSArray<NSDictionary *> *specs;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        specs = @[
            @{@"name": @"createConnectionWithType:andIdentifier:",
              @"ret": @"@", @"args": @[@"i", @"@"]},
            @{@"name": @"createEndpointWithTransportType:andProtocol:andIdentifier:andDataOutHandler:forConnectionWithUUID:publishConnection:",
              @"ret": @"@", @"args": @[@"i", @"i", @"@", @"@?", @"@", @"B"]},
            @{@"name": @"publishConnectionWithUUID:",
              @"ret": @"B", @"args": @[@"@"]},
            @{@"name": @"processIncomingData:forEndpointWithUUID:",
              @"ret": @"B", @"args": @[@"@", @"@"]},
            @{@"name": @"destroyEndpointWithUUID:",
              @"ret": @"B", @"args": @[@"@"]},
            @{@"name": @"destroyConnectionWithUUID:",
              @"ret": @"B", @"args": @[@"@"]},
        ];
    });
    return specs;
}

static NSString *ACCEncodingSummary(id object, NSString *name) {
    SEL selector = NSSelectorFromString(name);
    if (object == nil || selector == NULL || ![object respondsToSelector:selector]) {
        return @"missing";
    }
    NSMethodSignature *signature = [object methodSignatureForSelector:selector];
    if (signature == nil) { return @"no signature"; }

    NSMutableArray<NSString *> *arguments = [NSMutableArray array];
    for (NSUInteger index = 2; index < signature.numberOfArguments; index++) {
        const char *type = [signature getArgumentTypeAtIndex:index];
        [arguments addObject:[NSString stringWithUTF8String:type ?: "?"]];
    }
    return [NSString stringWithFormat:@"%s(%@)",
                                      signature.methodReturnType, [arguments componentsJoinedByString:@","]];
}

static NSString *ACCExpectedSummary(NSDictionary *spec) {
    return [NSString stringWithFormat:@"%@(%@)",
                                      spec[@"ret"], [spec[@"args"] componentsJoinedByString:@","]];
}

/// Compares the runtime method with the encoding table. Fills `detail` for the diagnostics screen.
static BOOL ACCSignatureMatches(id object, NSDictionary *spec, NSString **detail) {
    NSString *name = spec[@"name"];
    SEL selector = NSSelectorFromString(name);
    if (object == nil || selector == NULL || ![object respondsToSelector:selector]) {
        if (detail) { *detail = @"missing"; }
        return NO;
    }

    NSMethodSignature *signature = [object methodSignatureForSelector:selector];
    if (signature == nil) {
        if (detail) { *detail = @"no signature"; }
        return NO;
    }

    const char *expectedReturn = [spec[@"ret"] UTF8String];
    if (strcmp(signature.methodReturnType, expectedReturn) != 0) {
        if (detail) {
            *detail = [NSString stringWithFormat:@"return %s, expected %s",
                                                 signature.methodReturnType, expectedReturn];
        }
        return NO;
    }

    NSArray<NSString *> *expectedArguments = spec[@"args"];
    if (signature.numberOfArguments != expectedArguments.count + 2) {
        if (detail) {
            *detail = [NSString stringWithFormat:@"%lu arguments, expected %lu",
                                                 (unsigned long)(signature.numberOfArguments - 2),
                                                 (unsigned long)expectedArguments.count];
        }
        return NO;
    }

    for (NSUInteger index = 0; index < expectedArguments.count; index++) {
        const char *actual = [signature getArgumentTypeAtIndex:index + 2];
        const char *expected = expectedArguments[index].UTF8String;
        if (actual == NULL || strcmp(actual, expected) != 0) {
            if (detail) {
                *detail = [NSString stringWithFormat:@"argument %lu is %s, expected %s",
                                                     (unsigned long)(index + 1), actual ?: "?", expected];
            }
            return NO;
        }
    }

    if (detail) { *detail = @"ok"; }
    return YES;
}

NSString *ACCEndpointDiagnostics(void) {
    dispatch_once(&gLoadOnce, ^{ ACCLoadOnce(); });

    NSMutableString *text = [NSMutableString string];
    [text appendFormat:@"framework: %@\n", gFramework != NULL ? @"loaded" : (gLoadError ?: @"missing")];
    [text appendFormat:@"class: %@\n\n", gClientClass != Nil ? NSStringFromClass(gClientClass) : @"missing"];

    id client = ACCSharedClient();
    [text appendFormat:@"client: %@\n\n", client != nil ? @"available" : @"unavailable"];

    for (NSDictionary *spec in ACCSpecs()) {
        NSString *detail = nil;
        BOOL ok = ACCSignatureMatches(client, spec, &detail);
        [text appendFormat:@"%@ %@\n    expect %@\n    actual %@\n    %@\n",
                           ok ? @"OK  " : @"FAIL",
                           spec[@"name"],
                           ACCExpectedSummary(spec),
                           ACCEncodingSummary(client, spec[@"name"]),
                           detail ?: @""];
    }
    return text;
}

#pragma mark - Dynamic calls

static id ACCSharedClient(void) {
    dispatch_once(&gClientOnce, ^{
        if (gClientClass == Nil) { return; }
        SEL selector = NSSelectorFromString(@"sharedClient");
        if (![gClientClass respondsToSelector:selector]) { return; }
        gClient = ((id (*)(id, SEL))objc_msgSend)((id)gClientClass, selector);
    });
    return gClient;
}

static void ACCConnectToServerIfNeeded(id client) {
    SEL selector = NSSelectorFromString(@"connectToServer");
    if (client == nil || ![client respondsToSelector:selector]) { return; }
    ((void (*)(id, SEL))objc_msgSend)(client, selector);
}

void ACCEndpointWarmUp(void) {
    dispatch_once(&gLoadOnce, ^{ ACCLoadOnce(); });
    id client = ACCSharedClient();
    if (client != nil) { ACCConnectToServerIfNeeded(client); }
}

static NSString *ACCCreateConnection(id client, int type, NSString *identifier) {
    SEL selector = NSSelectorFromString(@"createConnectionWithType:andIdentifier:");
    return ((id (*)(id, SEL, int, id))objc_msgSend)(client, selector, type, identifier);
}

static NSString *ACCCreateEndpoint(id client, int transportType, int protocolType, NSString *identifier,
                                   id handler, NSString *connectionUUID, BOOL publish) {
    SEL selector = NSSelectorFromString(
        @"createEndpointWithTransportType:andProtocol:andIdentifier:andDataOutHandler:forConnectionWithUUID:publishConnection:");
    return ((id (*)(id, SEL, int, int, id, id, id, BOOL))objc_msgSend)(
        client, selector, transportType, protocolType, identifier, handler, connectionUUID, publish);
}

static BOOL ACCPublishConnection(id client, NSString *uuid) {
    SEL selector = NSSelectorFromString(@"publishConnectionWithUUID:");
    if (client == nil || uuid == nil || ![client respondsToSelector:selector]) { return NO; }
    return ((BOOL (*)(id, SEL, id))objc_msgSend)(client, selector, uuid);
}

static BOOL ACCProcessIncoming(id client, NSData *data, NSString *uuid) {
    if (data.length == 0 || client == nil || uuid == nil) { return NO; }
    SEL selector = NSSelectorFromString(@"processIncomingData:forEndpointWithUUID:");
    if (![client respondsToSelector:selector]) { return NO; }
    return ((BOOL (*)(id, SEL, id, id))objc_msgSend)(client, selector, data, uuid);
}

static void ACCDestroyEndpoint(id client, NSString *uuid) {
    if (client == nil || uuid == nil) { return; }
    SEL selector = NSSelectorFromString(@"destroyEndpointWithUUID:");
    if (![client respondsToSelector:selector]) { return; }
    @try {
        ((BOOL (*)(id, SEL, id))objc_msgSend)(client, selector, uuid);
    } @catch (__unused NSException *exception) {
    }
}

static void ACCDestroyConnection(id client, NSString *uuid) {
    if (client == nil || uuid == nil) { return; }
    SEL selector = NSSelectorFromString(@"destroyConnectionWithUUID:");
    if (![client respondsToSelector:selector]) { return; }
    @try {
        ((BOOL (*)(id, SEL, id))objc_msgSend)(client, selector, uuid);
    } @catch (__unused NSException *exception) {
    }
}

static NSError *ACCError(NSInteger code, NSString *message) {
    return [NSError errorWithDomain:@"iap2loc.accessory"
                               code:code
                           userInfo:@{NSLocalizedDescriptionKey: message}];
}

#pragma mark - Endpoint

struct ACCEndpoint {
    int linkWrite;      // the link writes here, the pump reads it and hands it to the system
    int toSystemRead;
    int fromSystemRead; // the link reads here, the data-out handler writes it
    int fromSystemWrite;

    void *pumpThread;
    volatile int closed;
    volatile int sawDataOut;

    char connectionUUID[64];
    char endpointUUID[64];
};

static void ACCConfigureSocket(int fd) {
    int one = 1;
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof(one));
    int size = 64 * 1024;
    setsockopt(fd, SOL_SOCKET, SO_SNDBUF, &size, sizeof(size));
    setsockopt(fd, SOL_SOCKET, SO_RCVBUF, &size, sizeof(size));
    struct timeval timeout = {1, 500000};
    setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, sizeof(timeout));
}

static BOOL ACCMakeSocketPair(int pair[2]) {
    if (socketpair(AF_UNIX, SOCK_STREAM, 0, pair) != 0) { return NO; }
    ACCConfigureSocket(pair[0]);
    ACCConfigureSocket(pair[1]);
    return YES;
}

/// Reads the byte stream the data-out handler wrote and hands it to the system. The endpoint is the
/// only producer of that stream, so a failed processIncomingData means the endpoint is gone.
static void *ACCPumpMain(void *context) {
    ACCEndpointRef endpoint = (ACCEndpointRef)context;
    uint8_t buffer[8192];

    while (!endpoint->closed) {
        ssize_t count = recv(endpoint->toSystemRead, buffer, sizeof(buffer), 0);
        if (count < 0) {
            if (errno == EINTR) { continue; }
            break;
        }
        if (count == 0) { break; }

        @autoreleasepool {
            NSData *data = [NSData dataWithBytes:buffer length:(NSUInteger)count];
            id client = ACCSharedClient();
            if (!ACCProcessIncoming(client, data, [NSString stringWithUTF8String:endpoint->endpointUUID])) {
                ACCLog(@"processIncomingData → NO, the system dropped this endpoint");
                endpoint->closed = 1;
                shutdown(endpoint->linkWrite, SHUT_RDWR);
                break;
            }
        }
    }
    return NULL;
}

/// Writes the detect sequence and waits for the system to echo it byte for byte. Three attempts,
/// because the XPC round trip can be slow right after publish.
static BOOL ACCProbe(ACCEndpointRef endpoint, NSTimeInterval timeout) {
    static const uint8_t probe[6] = {0xFF, 0x55, 0x02, 0x00, 0xEE, 0x10};

    // accessoryd attaches the iAP2 stack just after publish; probing in the same microsecond only
    // wastes the first attempt.
    usleep(120000);

    for (int attempt = 0; attempt < 3; attempt++) {
        if (endpoint->closed) { return NO; }
        if (!ACCEndpointWrite(endpoint, probe, sizeof(probe))) { return NO; }

        uint8_t echo[sizeof(probe)];
        size_t got = 0;
        NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:timeout];

        while (got < sizeof(echo) && [deadline timeIntervalSinceNow] > 0) {
            fd_set readable;
            FD_ZERO(&readable);
            FD_SET(endpoint->fromSystemRead, &readable);
            struct timeval slice = {0, 100000};
            int ready = select(endpoint->fromSystemRead + 1, &readable, NULL, NULL, &slice);
            if (ready < 0) {
                if (errno == EINTR) { continue; }
                return NO;
            }
            if (ready == 0) { continue; }

            ssize_t count = recv(endpoint->fromSystemRead, echo + got, sizeof(echo) - got, 0);
            if (count > 0) {
                got += (size_t)count;
                continue;
            }
            if (count == 0) { return NO; }
            if (errno == EINTR || errno == EAGAIN || errno == EWOULDBLOCK) { continue; }
            return NO;
        }

        if (got == sizeof(echo)) {
            if (memcmp(echo, probe, sizeof(probe)) == 0) { return YES; }
            ACCLog(@"probe attempt %d: unexpected echo %02X %02X %02X %02X %02X %02X",
                   attempt + 1, echo[0], echo[1], echo[2], echo[3], echo[4], echo[5]);
        } else {
            ACCLog(@"probe attempt %d: %lu/%lu bytes", attempt + 1, (unsigned long)got, (unsigned long)sizeof(echo));
        }
    }
    return NO;
}

static void ACCFreeEndpoint(ACCEndpointRef endpoint) {
    if (endpoint == NULL) { return; }

    endpoint->closed = 1;

    // The data-out handler checks `closed` before touching anything; marking it here, before the
    // system objects go away, keeps a late callback from writing into a channel we are tearing down.
    // Order matters: wake the pump first, join it, then let the system drop its objects, and only
    // then close the descriptors it may still be writing to.
    if (endpoint->toSystemRead >= 0) { shutdown(endpoint->toSystemRead, SHUT_RDWR); }
    if (endpoint->fromSystemWrite >= 0) { shutdown(endpoint->fromSystemWrite, SHUT_RDWR); }

    if (endpoint->pumpThread != NULL) {
        pthread_join((pthread_t)endpoint->pumpThread, NULL);
        endpoint->pumpThread = NULL;
    }

    id client = ACCSharedClient();
    if (endpoint->endpointUUID[0] != '\0') {
        ACCDestroyEndpoint(client, [NSString stringWithUTF8String:endpoint->endpointUUID]);
    }
    if (endpoint->connectionUUID[0] != '\0') {
        ACCDestroyConnection(client, [NSString stringWithUTF8String:endpoint->connectionUUID]);
    }

    int descriptors[4] = {endpoint->linkWrite, endpoint->toSystemRead,
                          endpoint->fromSystemRead, endpoint->fromSystemWrite};
    for (int index = 0; index < 4; index++) {
        if (descriptors[index] >= 0) { close(descriptors[index]); }
    }

    free(endpoint);
}

static NSString *ACCStartConnection(id client, int type, NSString *identifier) {
    NSString *uuid = ACCCreateConnection(client, type, identifier);
    ACCLog(@"createConnection(type=%d) → %@", type, uuid ?: @"nil");
    return uuid;
}

static NSString *ACCStartEndpoint(id client, int transport, int protocol, NSString *identifier,
                                  id handler, NSString *connectionUUID, BOOL publish,
                                  ACCEndpointRef endpoint) {
    NSString *uuid = ACCCreateEndpoint(client, transport, protocol, identifier, handler, connectionUUID, publish);
    ACCLog(@"createEndpoint(transport=%d protocol=%d publish=%@) → %@",
           transport, protocol, publish ? @"YES" : @"NO", uuid ?: @"nil");
    if (uuid != nil) {
        strlcpy(endpoint->endpointUUID, uuid.UTF8String, sizeof(endpoint->endpointUUID));
    }
    return uuid;
}

ACCEndpointRef ACCEndpointOpen(NSInteger connectionType,
                               NSInteger transportType,
                               NSInteger protocolType,
                               BOOL strictSignature,
                               BOOL probe,
                               BOOL probeRequired,
                               NSTimeInterval probeTimeout,
                               NSError **error) {
    if (!ACCEndpointAvailable()) {
        if (error) { *error = ACCError(1, ACCEndpointLoadError() ?: @"CoreAccessories 不可用"); }
        return NULL;
    }

    id client = ACCSharedClient();
    if (client == nil) {
        if (error) { *error = ACCError(2, @"ACCTransportClient.sharedClient 不可用"); }
        return NULL;
    }

    // The ABI gate: never send a message whose shape is not understood.
    for (NSDictionary *spec in ACCSpecs()) {
        NSString *detail = nil;
        if (strictSignature) {
            if (!ACCSignatureMatches(client, spec, &detail)) {
                ACCLog(@"ABI mismatch: %@ (%@, actual %@)", spec[@"name"], detail,
                       ACCEncodingSummary(client, spec[@"name"]));
                if (error) {
                    *error = ACCError(3, [NSString stringWithFormat:@"当前系统不支持 %@（%@；实际 %@）",
                                                                    spec[@"name"], detail,
                                                                    ACCEncodingSummary(client, spec[@"name"])]);
                }
                return NULL;
            }
        } else {
            SEL selector = NSSelectorFromString(spec[@"name"]);
            if (![client respondsToSelector:selector]) {
                if (error) {
                    *error = ACCError(4, [NSString stringWithFormat:@"当前系统缺少 %@", spec[@"name"]]);
                }
                return NULL;
            }
        }
    }

    ACCConnectToServerIfNeeded(client);

    int outbound[2] = {-1, -1};
    int inbound[2] = {-1, -1};
    if (!ACCMakeSocketPair(outbound) || !ACCMakeSocketPair(inbound)) {
        if (outbound[0] >= 0) { close(outbound[0]); }
        if (outbound[1] >= 0) { close(outbound[1]); }
        if (error) { *error = ACCError(5, @"socketpair 创建失败"); }
        return NULL;
    }

    ACCEndpointRef endpoint = calloc(1, sizeof(struct ACCEndpoint));
    endpoint->linkWrite = outbound[1];
    endpoint->toSystemRead = outbound[0];
    endpoint->fromSystemRead = inbound[0];
    endpoint->fromSystemWrite = inbound[1];

    // A fresh identifier on every creation: the system book-keeps by UUID and a reused value can
    // resolve to an object that was already destroyed.
    NSString *identifier = [@"virtual." stringByAppendingString:[NSUUID UUID].UUIDString];

    NSString *connectionUUID = ACCStartConnection(client, (int)connectionType, identifier);
    if (connectionUUID == nil) {
        if (error) {
            *error = ACCError(6, @"createConnection 返回空：连接类型枚举值不对，或系统拒绝了本进程");
        }
        ACCFreeEndpoint(endpoint);
        return NULL;
    }
    strlcpy(endpoint->connectionUUID, connectionUUID.UTF8String, sizeof(endpoint->connectionUUID));

    ACCEndpointRef handlerEndpoint = endpoint;
    // The system calls this on its own queue with (connection, endpoint, data). Keep it to a single
    // non-blocking send: no parsing, no locks around IO, no UI.
    void (^dataOut)(NSString *, NSString *, NSData *) = ^(NSString *connection, NSString *endpointUUID, NSData *data) {
        ACCEndpointRef target = handlerEndpoint;
        if (target == NULL || target->closed) { return; }
        if (![data isKindOfClass:[NSData class]] || data.length == 0) { return; }
        if (target->sawDataOut == 0) {
            target->sawDataOut = 1;
            ACCLog(@"system → app: first chunk, %lu bytes", (unsigned long)data.length);
        }

        const uint8_t *bytes = (const uint8_t *)data.bytes;
        size_t remaining = (size_t)data.length;
        while (remaining > 0) {
            ssize_t written = send(target->fromSystemWrite, bytes, remaining, 0);
            if (written > 0) {
                bytes += written;
                remaining -= (size_t)written;
                continue;
            }
            if (written < 0 && errno == EINTR) { continue; }
            target->closed = 1;
            shutdown(target->linkWrite, SHUT_RDWR);
            break;
        }
    };

    // The documented order: create without publishing, then publish explicitly, so "created" and
    // "published" stay two observable states.
    NSString *endpointUUID = ACCStartEndpoint(client, (int)transportType, (int)protocolType,
                                              identifier, dataOut, connectionUUID, NO, endpoint);

    if (endpointUUID != nil) {
        BOOL published = ACCPublishConnection(client, connectionUUID);
        ACCLog(@"publishConnection → %@", published ? @"YES" : @"NO");
        if (!published) {
            ACCDestroyEndpoint(client, endpointUUID);
            endpoint->endpointUUID[0] = '\0';
            endpointUUID = nil;
        }
    }

    if (endpointUUID == nil) {
        // Some builds only accept an endpoint when it is published in the same call. Retry once on a
        // fresh connection: a connection that already refused an endpoint may be in a bad state.
        ACCLog(@"retrying with a fresh connection and publish:YES");
        ACCDestroyConnection(client, connectionUUID);
        endpoint->connectionUUID[0] = '\0';

        identifier = [@"virtual." stringByAppendingString:[NSUUID UUID].UUIDString];
        connectionUUID = ACCStartConnection(client, (int)connectionType, identifier);
        if (connectionUUID != nil) {
            strlcpy(endpoint->connectionUUID, connectionUUID.UTF8String, sizeof(endpoint->connectionUUID));
            endpointUUID = ACCStartEndpoint(client, (int)transportType, (int)protocolType,
                                            identifier, dataOut, connectionUUID, YES, endpoint);
        }
    }

    if (endpointUUID == nil) {
        if (error) {
            *error = ACCError(7, [NSString stringWithFormat:
                                  @"createEndpoint 返回空（transport=%ld protocol=%ld）：传输类型或协议号不对，或系统拒绝了这个端点",
                                  (long)transportType, (long)protocolType]);
        }
        ACCFreeEndpoint(endpoint);
        return NULL;
    }

    // The pump must be running *before* the probe: the probe writes into the outbound socketpair,
    // and only the pump hands those bytes to processIncomingData. Starting it afterwards leaves the
    // detect sequence sitting in the pipe, the system never sees it, and the echo never comes.
    pthread_t thread;
    if (pthread_create(&thread, NULL, ACCPumpMain, endpoint) != 0) {
        if (error) { *error = ACCError(10, @"无法启动端点泵线程"); }
        ACCFreeEndpoint(endpoint);
        return NULL;
    }
    endpoint->pumpThread = (void *)thread;

    // Only after the echo does the endpoint count as usable; the iAP2 handshake starts above.
    BOOL echoed = probe ? ACCProbe(endpoint, probeTimeout) : YES;
    ACCLog(@"probe → %@", echoed ? @"echoed" : @"no echo");
    if (!echoed && probeRequired) {
        if (error) {
            *error = ACCError(9, @"端点未就绪：没有收到 iAP2 探测序列（FF 55 02 00 EE 10）的回显");
        }
        ACCFreeEndpoint(endpoint);
        return NULL;
    }
    if (!echoed) {
        // The link's own detect phase repeats this check with a 15 s window and reports how many
        // bytes actually arrived, which is the detail needed to tell a dead endpoint from a slow one.
        ACCLog(@"probe had no echo; continuing, the iAP2 detect phase will decide");
    }

    ACCLog(@"endpoint ready (%s)", endpoint->endpointUUID);
    return endpoint;
}

ssize_t ACCEndpointRead(ACCEndpointRef endpoint, void *buffer, size_t length) {
    if (endpoint == NULL || endpoint->closed) { return -1; }

    fd_set readable;
    FD_ZERO(&readable);
    FD_SET(endpoint->fromSystemRead, &readable);
    struct timeval slice = {0, 100000};
    int ready = select(endpoint->fromSystemRead + 1, &readable, NULL, NULL, &slice);
    if (ready < 0) { return errno == EINTR ? 0 : -1; }
    if (ready == 0) { return endpoint->closed ? -1 : 0; }

    ssize_t count = recv(endpoint->fromSystemRead, buffer, length, 0);
    if (count == 0) { return -1; }
    if (count < 0) { return (errno == EINTR || errno == EAGAIN) ? 0 : -1; }
    return count;
}

BOOL ACCEndpointWrite(ACCEndpointRef endpoint, const void *buffer, size_t length) {
    if (endpoint == NULL || endpoint->closed) { return NO; }

    const uint8_t *bytes = (const uint8_t *)buffer;
    size_t remaining = length;
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:1.5];

    while (remaining > 0) {
        ssize_t written = send(endpoint->linkWrite, bytes, remaining, 0);
        if (written > 0) {
            bytes += written;
            remaining -= (size_t)written;
            continue;
        }
        if (written < 0 && errno == EINTR) { continue; }
        if (written < 0 && (errno == EAGAIN || errno == EWOULDBLOCK)) {
            if ([deadline timeIntervalSinceNow] <= 0) { return NO; }
            usleep(5000);
            continue;
        }
        return NO;
    }
    return YES;
}

void ACCEndpointClose(ACCEndpointRef endpoint) {
    ACCFreeEndpoint(endpoint);
}

NSString *ACCEndpointUUID(ACCEndpointRef endpoint) {
    if (endpoint == NULL) { return @""; }
    return [NSString stringWithUTF8String:endpoint->endpointUUID];
}
