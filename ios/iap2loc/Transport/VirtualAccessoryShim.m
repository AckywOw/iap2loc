//
//  VirtualAccessoryShim.m
//  iap2loc
//
//  Dynamic bridge to CoreAccessories. See VirtualAccessoryShim.h for the contract.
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

/// Scalar encodings the client's methods may use for the enum and BOOL arguments.
static BOOL ACCIsScalarEncoding(const char *type) {
    if (type == NULL || type[0] == '\0') { return NO; }
    return strchr("qQiIBcCsSlL", type[0]) != NULL;
}

static BOOL ACCIsObjectEncoding(const char *type) {
    return type != NULL && type[0] == '@';
}

/// Validates an instance method before calling it: existence, argument count and rough types.
/// A method whose shape is not understood is reported as missing instead of invoked blindly.
static BOOL ACCValidate(Class cls, NSString *name, NSUInteger argumentCount, BOOL returnsObject) {
    if (cls == Nil) { return NO; }
    SEL selector = NSSelectorFromString(name);
    if (selector == NULL || ![cls instancesRespondToSelector:selector]) { return NO; }

    NSMethodSignature *signature = [cls instanceMethodSignatureForSelector:selector];
    if (signature == nil) { return NO; }
    if (signature.numberOfArguments != argumentCount + 2) { return NO; }

    const char *returnType = signature.methodReturnType;
    if (returnsObject && !ACCIsObjectEncoding(returnType)) { return NO; }
    if (!returnsObject && !ACCIsScalarEncoding(returnType)) { return NO; }
    return YES;
}

static NSString *ACCEncodingSummary(Class cls, NSString *name) {
    SEL selector = NSSelectorFromString(name);
    if (cls == Nil || selector == NULL || ![cls instancesRespondToSelector:selector]) {
        return @"missing";
    }
    NSMethodSignature *signature = [cls instanceMethodSignatureForSelector:selector];
    if (signature == nil) { return @"no signature"; }

    NSMutableArray<NSString *> *types = [NSMutableArray array];
    for (NSUInteger index = 2; index < signature.numberOfArguments; index++) {
        const char *type = [signature getArgumentTypeAtIndex:index];
        [types addObject:[NSString stringWithUTF8String:type ?: "?"]];
    }
    return [NSString stringWithFormat:@"%s (%@)", signature.methodReturnType,
                                      [types componentsJoinedByString:@","]];
}

NSString *ACCEndpointDiagnostics(void) {
    dispatch_once(&gLoadOnce, ^{ ACCLoadOnce(); });

    NSMutableString *text = [NSMutableString string];
    [text appendFormat:@"framework: %@\n", gFramework != NULL ? @"loaded" : (gLoadError ?: @"missing")];
    [text appendFormat:@"class: %@\n", gClientClass != Nil ? NSStringFromClass(gClientClass) : @"missing"];

    NSArray<NSString *> *selectors = @[
        @"sharedClient",
        @"connectToServer",
        @"createConnectionWithType:andIdentifier:",
        @"createEndpointWithTransportType:andProtocol:andIdentifier:andDataOutHandler:forConnectionWithUUID:publishConnection:",
        @"publishConnectionWithUUID:",
        @"processIncomingData:forEndpointWithUUID:",
        @"destroyEndpointWithUUID:",
        @"destroyConnectionWithUUID:",
        @"setProperty:forKey:forEndpointWithUUID:",
    ];
    for (NSString *name in selectors) {
        [text appendFormat:@"- %@: %@\n", name, ACCEncodingSummary(gClientClass, name)];
    }
    return text;
}

#pragma mark - Dynamic calls

static id ACCSharedClient(void) {
    SEL selector = NSSelectorFromString(@"sharedClient");
    if (gClientClass == Nil || ![gClientClass respondsToSelector:selector]) { return nil; }
    return ((id (*)(id, SEL))objc_msgSend)((id)gClientClass, selector);
}

static void ACCConnectToServerIfNeeded(id client) {
    SEL selector = NSSelectorFromString(@"connectToServer");
    if (client == nil || ![client respondsToSelector:selector]) { return; }
    ((void (*)(id, SEL))objc_msgSend)(client, selector);
}

static id ACCCreateConnection(id client, NSInteger type, NSString *identifier) {
    SEL selector = NSSelectorFromString(@"createConnectionWithType:andIdentifier:");
    return ((id (*)(id, SEL, NSInteger, id))objc_msgSend)(client, selector, type, identifier);
}

static id ACCCreateEndpoint(id client, NSInteger transportType, NSInteger protocolType,
                            NSString *identifier, id handler, NSString *connectionUUID, BOOL publish) {
    SEL selector = NSSelectorFromString(
        @"createEndpointWithTransportType:andProtocol:andIdentifier:andDataOutHandler:forConnectionWithUUID:publishConnection:");
    return ((id (*)(id, SEL, NSInteger, NSInteger, id, id, id, BOOL))objc_msgSend)(
        client, selector, transportType, protocolType, identifier, handler, connectionUUID, publish);
}

static BOOL ACCPublishConnection(id client, NSString *uuid) {
    SEL selector = NSSelectorFromString(@"publishConnectionWithUUID:");
    if (client == nil || ![client respondsToSelector:selector]) { return NO; }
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

#pragma mark - Endpoint

struct ACCEndpoint {
    int linkWrite;      // the link writes here, the pump reads it and hands it to the system
    int toSystemRead;
    int fromSystemRead; // the link reads here, the data-out handler writes it
    int fromSystemWrite;

    void *pumpThread;
    volatile int closed;
    void *connectionObject; // CFBridgingRetain: the client must keep the connection alive
    void *endpointObject;

    char connectionUUID[64];
    char endpointUUID[64];
};

static void ACCMakeNonBlockingSignals(int fd) {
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
    ACCMakeNonBlockingSignals(pair[0]);
    ACCMakeNonBlockingSignals(pair[1]);
    return YES;
}

static void *ACCPumpMain(void *context) {
    ACCEndpointRef endpoint = (ACCEndpointRef)context;
    uint8_t buffer[16384];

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
            ACCProcessIncoming(client, data, [NSString stringWithUTF8String:endpoint->endpointUUID]);
        }
    }
    return NULL;
}

/// Waits for the detect sequence to come back. Reading consumes the echo, so each attempt sends a
/// fresh marker; three attempts cover a slow XPC round trip.
static BOOL ACCProbe(ACCEndpointRef endpoint, NSTimeInterval timeout) {
    static const uint8_t marker[6] = {0xFF, 0x55, 0x02, 0x00, 0xEE, 0x10};

    for (int attempt = 0; attempt < 3; attempt++) {
        if (endpoint->closed) { return NO; }
        ssize_t sent = send(endpoint->linkWrite, marker, sizeof(marker), 0);
        if (sent != (ssize_t)sizeof(marker)) { return NO; }

        NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:timeout];
        while ([deadline timeIntervalSinceNow] > 0) {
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

            uint8_t buffer[256];
            ssize_t count = recv(endpoint->fromSystemRead, buffer, sizeof(buffer), 0);
            if (count <= 0) { return NO; }

            for (ssize_t index = 0; index + (ssize_t)sizeof(marker) <= count; index++) {
                if (memcmp(buffer + index, marker, sizeof(marker)) == 0) { return YES; }
            }
        }
    }
    return NO;
}

static void ACCFreeEndpoint(ACCEndpointRef endpoint) {
    if (endpoint == NULL) { return; }

    endpoint->closed = 1;
    if (endpoint->toSystemRead >= 0) { shutdown(endpoint->toSystemRead, SHUT_RDWR); }
    if (endpoint->fromSystemWrite >= 0) { shutdown(endpoint->fromSystemWrite, SHUT_RDWR); }

    if (endpoint->pumpThread != NULL) {
        pthread_join((pthread_t)endpoint->pumpThread, NULL);
        endpoint->pumpThread = NULL;
    }

    int descriptors[4] = {endpoint->linkWrite, endpoint->toSystemRead,
                          endpoint->fromSystemRead, endpoint->fromSystemWrite};
    for (int index = 0; index < 4; index++) {
        if (descriptors[index] >= 0) { close(descriptors[index]); }
    }

    id client = ACCSharedClient();
    if (endpoint->endpointUUID[0] != '\0') {
        ACCDestroyEndpoint(client, [NSString stringWithUTF8String:endpoint->endpointUUID]);
    }
    if (endpoint->connectionUUID[0] != '\0') {
        ACCDestroyConnection(client, [NSString stringWithUTF8String:endpoint->connectionUUID]);
    }

    if (endpoint->endpointObject != NULL) {
        CFBridgingRelease(endpoint->endpointObject);
        endpoint->endpointObject = NULL;
    }
    if (endpoint->connectionObject != NULL) {
        CFBridgingRelease(endpoint->connectionObject);
        endpoint->connectionObject = NULL;
    }

    free(endpoint);
}

ACCEndpointRef ACCEndpointOpen(NSInteger connectionType,
                               NSInteger transportType,
                               NSInteger protocolType,
                               BOOL probe,
                               NSTimeInterval probeTimeout,
                               NSError **error) {
    if (!ACCEndpointAvailable()) {
        if (error) {
            *error = [NSError errorWithDomain:@"iap2loc.accessory"
                                         code:1
                                     userInfo:@{NSLocalizedDescriptionKey: ACCEndpointLoadError() ?: @"CoreAccessories 不可用"}];
        }
        return NULL;
    }

    id client = ACCSharedClient();
    if (client == nil) {
        if (error) {
            *error = [NSError errorWithDomain:@"iap2loc.accessory"
                                         code:2
                                     userInfo:@{NSLocalizedDescriptionKey: @"ACCTransportClient.sharedClient 不可用"}];
        }
        return NULL;
    }

    // Validate every selector this path needs before any of them is called: a missing or reshaped
    // method must surface as "not supported by this system", never as an unrecognized selector.
    NSArray<NSArray *> *requirements = @[
        @[@"createConnectionWithType:andIdentifier:", @2, @YES],
        @[@"createEndpointWithTransportType:andProtocol:andIdentifier:andDataOutHandler:forConnectionWithUUID:publishConnection:", @6, @YES],
        @[@"processIncomingData:forEndpointWithUUID:", @2, @NO],
        @[@"destroyEndpointWithUUID:", @1, @NO],
        @[@"destroyConnectionWithUUID:", @1, @NO],
    ];
    for (NSArray *requirement in requirements) {
        NSString *name = requirement[0];
        NSUInteger count = [requirement[1] unsignedIntegerValue];
        BOOL returnsObject = [requirement[2] boolValue];
        if (!ACCValidate(gClientClass, name, count, returnsObject)) {
            if (error) {
                *error = [NSError errorWithDomain:@"iap2loc.accessory"
                                             code:8
                                         userInfo:@{NSLocalizedDescriptionKey:
                                                        [NSString stringWithFormat:@"当前系统不支持 %@（方法签名不匹配）", name]}];
            }
            return NULL;
        }
    }

    ACCConnectToServerIfNeeded(client);

    ACCEndpointRef endpoint = calloc(1, sizeof(struct ACCEndpoint));
    endpoint->linkWrite = -1;
    endpoint->toSystemRead = -1;
    endpoint->fromSystemRead = -1;
    endpoint->fromSystemWrite = -1;

    int outbound[2] = {-1, -1};
    int inbound[2] = {-1, -1};
    if (!ACCMakeSocketPair(outbound) || !ACCMakeSocketPair(inbound)) {
        if (outbound[0] >= 0) { close(outbound[0]); }
        if (outbound[1] >= 0) { close(outbound[1]); }
        if (error) {
            *error = [NSError errorWithDomain:@"iap2loc.accessory"
                                         code:3
                                     userInfo:@{NSLocalizedDescriptionKey: @"socketpair 创建失败"}];
        }
        free(endpoint);
        return NULL;
    }
    endpoint->linkWrite = outbound[1];
    endpoint->toSystemRead = outbound[0];
    endpoint->fromSystemRead = inbound[0];
    endpoint->fromSystemWrite = inbound[1];

    NSString *connectionUUID = [[NSUUID UUID] UUIDString];
    NSString *endpointUUID = [[NSUUID UUID] UUIDString];
    strlcpy(endpoint->connectionUUID, connectionUUID.UTF8String, sizeof(endpoint->connectionUUID));
    strlcpy(endpoint->endpointUUID, endpointUUID.UTF8String, sizeof(endpoint->endpointUUID));

    id connection = ACCCreateConnection(client, connectionType, connectionUUID);
    if (connection != nil) {
        endpoint->connectionObject = (void *)CFBridgingRetain(connection);
    }
    if (connection == nil) {
        if (error) {
            *error = [NSError errorWithDomain:@"iap2loc.accessory"
                                         code:4
                                     userInfo:@{NSLocalizedDescriptionKey: @"createConnection 返回空"}];
        }
        ACCFreeEndpoint(endpoint);
        return NULL;
    }

    __block ACCEndpointRef handlerEndpoint = endpoint;
    void (^dataOut)(NSData *, NSString *) = ^(NSData *data, NSString *uuid) {
        ACCEndpointRef target = handlerEndpoint;
        if (target == NULL || target->closed || data.length == 0) { return; }
        const uint8_t *bytes = (const uint8_t *)data.bytes;
        size_t remaining = (size_t)data.length;
        while (remaining > 0) {
            ssize_t written = send(target->fromSystemWrite, bytes, remaining, 0);
            if (written <= 0) {
                if (errno == EINTR) { continue; }
                break;
            }
            bytes += written;
            remaining -= (size_t)written;
        }
    };

    id created = ACCCreateEndpoint(client, transportType, protocolType, endpointUUID,
                                   dataOut, connectionUUID, YES);
    if (created != nil) {
        endpoint->endpointObject = (void *)CFBridgingRetain(created);
    }
    if (created == nil) {
        if (error) {
            *error = [NSError errorWithDomain:@"iap2loc.accessory"
                                         code:5
                                     userInfo:@{NSLocalizedDescriptionKey: @"createEndpoint 返回空"}];
        }
        handlerEndpoint = NULL;
        ACCFreeEndpoint(endpoint);
        return NULL;
    }

    // publishConnection is redundant when the create call already published, but older systems
    // expect the explicit call; both are harmless.
    ACCPublishConnection(client, connectionUUID);

    pthread_t thread;
    if (pthread_create(&thread, NULL, ACCPumpMain, endpoint) != 0) {
        if (error) {
            *error = [NSError errorWithDomain:@"iap2loc.accessory"
                                         code:6
                                     userInfo:@{NSLocalizedDescriptionKey: @"无法启动端点泵线程"}];
        }
        handlerEndpoint = NULL;
        ACCFreeEndpoint(endpoint);
        return NULL;
    }
    endpoint->pumpThread = (void *)thread;
    handlerEndpoint = NULL;

    if (probe && !ACCProbe(endpoint, probeTimeout)) {
        if (error) {
            *error = [NSError errorWithDomain:@"iap2loc.accessory"
                                         code:7
                                     userInfo:@{NSLocalizedDescriptionKey: @"端点未就绪：没有收到 iAP2 探测序列的回显"}];
        }
        ACCFreeEndpoint(endpoint);
        return NULL;
    }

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
    if (ready == 0) { return 0; }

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
