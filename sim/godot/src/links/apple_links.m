#import <CoreBluetooth/CoreBluetooth.h>
#import <Foundation/Foundation.h>
#import <Network/Network.h>
#import <dns_sd.h>
#import <os/lock.h>
#import <pthread.h>
#import <unistd.h>

typedef void (*racer_link_open)(void *ctx, uint64_t conn, uint8_t link_id);
typedef void (*racer_link_bytes)(void *ctx, uint64_t conn, const uint8_t *data, size_t len);
typedef void (*racer_link_close)(void *ctx, uint64_t conn);
typedef void (*racer_link_status)(void *ctx, uint8_t link_id, const char *text);

enum { LinkP2P = 3, LinkBLE = 4, LinkCount = 5, HostIdSize = 8, MaxP2PConns = 8 };
static const size_t MaxQueuedBytes = 32768;
static const uint32_t MaxUnackedBytes = 8192;
#ifdef RACER_LINKS_LOOPBACK
static const double ScanSeconds = 0.16, RestSeconds = 0.44, ConnectSeconds = 0.2, SteadySeconds = 0.1;
#else
static const double ScanSeconds = 8, RestSeconds = 22, ConnectSeconds = 10, SteadySeconds = 5;
#endif
static const double RelistenSeconds = 5;
static const double StopSeconds = 2, RetrySeconds = 0.01;
#ifndef RACER_LINKS_LOOPBACK
static const char ServiceType[] = "_roadster-link._tcp";
#endif
static const uint8_t UUIDPrefix[] = {0x52, 0x52, 0x43, 0x4C, 0x4B, 0x31};
static _Thread_local bool insideCallback;

static void after(double seconds, dispatch_queue_t queue, dispatch_block_t work) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)), queue, work);
}

@class RacerLinks;

@interface RacerConn : NSObject {
@public
    uint64_t number;
    uint8_t linkId;
    bool opened;
    uint64_t openedAt;
    uint64_t attempt;
    __weak RacerLinks *links;
}
- (void)enqueue:(NSData *)message;
- (NSData *)front;
- (void)popFront;
- (void)perform:(dispatch_block_t)work;
- (void)flush;
- (void)shutDown;
@end

@implementation RacerConn {
    os_unfair_lock lock;
    NSMutableArray<NSData *> *messages;
    size_t queuedBytes;
    bool frontPinned;
}

- (instancetype)init {
    if ((self = [super init])) {
        lock = OS_UNFAIR_LOCK_INIT;
        messages = [NSMutableArray new];
        frontPinned = true;
    }
    return self;
}

- (void)enqueue:(NSData *)message {
    os_unfair_lock_lock(&lock);
    NSUInteger oldest = frontPinned ? 1 : 0;
    while (queuedBytes + message.length > MaxQueuedBytes && messages.count > oldest) {
        queuedBytes -= messages[oldest].length;
        [messages removeObjectAtIndex:oldest];
    }
    [messages addObject:message];
    queuedBytes += message.length;
    os_unfair_lock_unlock(&lock);
}

- (NSData *)front {
    os_unfair_lock_lock(&lock);
    NSData *message = messages.firstObject;
    if (message) frontPinned = true;
    os_unfair_lock_unlock(&lock);
    return message;
}

- (void)popFront {
    os_unfair_lock_lock(&lock);
    queuedBytes -= messages.firstObject.length;
    [messages removeObjectAtIndex:0];
    frontPinned = false;
    os_unfair_lock_unlock(&lock);
}

- (void)perform:(dispatch_block_t)work { (void)work; }
- (void)flush {}
- (void)shutDown {}
@end

@interface RacerNetworkConn : RacerConn {
@public
    nw_connection_t connection;
    dispatch_queue_t queue;
}
@end

@interface RacerStreamConn : RacerConn <NSStreamDelegate> {
@public
    id channel;
    NSInputStream *input;
    NSOutputStream *output;
}
- (void)start;
@end

@interface RacerLinks : NSObject <CBCentralManagerDelegate, CBPeripheralDelegate> {
@public
    void *ctx;
    racer_link_open onOpen;
    racer_link_bytes onBytes;
    racer_link_close onClose;
    racer_link_status onStatus;
    uint8_t hostId[HostIdSize];
}
- (void)start;
- (void)stop;
- (RacerConn *)connNumbered:(uint64_t)number;
- (void)opened:(RacerConn *)conn;
- (void)conn:(RacerConn *)conn received:(const uint8_t *)data length:(size_t)length;
- (void)finish:(RacerConn *)conn;
- (void)onStreamThread:(dispatch_block_t)work;
- (void)adoptChannel:(id)channel input:(NSInputStream *)input output:(NSOutputStream *)output;
@end

@implementation RacerNetworkConn {
    bool sending;
    bool waiting;
}

- (void)perform:(dispatch_block_t)work {
    dispatch_async(queue, work);
}

- (bool)congested {
    nw_protocol_metadata_t tcp = nw_connection_copy_protocol_metadata(connection, nw_protocol_copy_tcp_definition());
    return tcp && nw_tcp_get_available_send_buffer(tcp) > MaxUnackedBytes;
}

- (void)flush {
    if (sending || waiting || !opened) return;
    if ([self congested]) {
        waiting = true;
        __weak RacerNetworkConn *weakSelf = self;
        after(RetrySeconds, queue, ^{
            RacerNetworkConn *me = weakSelf;
            if (!me) return;
            me->waiting = false;
            [me flush];
        });
        return;
    }
    NSData *message = [self front];
    if (!message) return;
    sending = true;
    dispatch_data_t data = dispatch_data_create(message.bytes, message.length, queue, ^{ (void)message; });
    nw_connection_send(connection, data, NW_CONNECTION_DEFAULT_MESSAGE_CONTEXT, true, ^(nw_error_t error) {
        self->sending = false;
        if (error) {
            [self->links finish:self];
            return;
        }
        [self popFront];
        [self flush];
    });
}

- (void)receive {
    nw_connection_receive(connection, 1, 65536, ^(dispatch_data_t content, nw_content_context_t context,
                                                  bool complete, nw_error_t error) {
        (void)context;
        RacerLinks *owner = self->links;
        if (!owner) return;
        if (content) {
            dispatch_data_apply(content, ^bool(dispatch_data_t region, size_t offset, const void *bytes, size_t size) {
                (void)region;
                (void)offset;
                [owner conn:self received:bytes length:size];
                return true;
            });
        }
        if (complete || error) [owner finish:self];
        else [self receive];
    });
}

- (void)shutDown {
    nw_connection_cancel(connection);
}
@end

@implementation RacerStreamConn {
    int openStreams;
    size_t written;
}

- (void)perform:(dispatch_block_t)work {
    [links onStreamThread:work];
}

- (void)start {
    for (NSStream *stream in @[input, output]) {
        stream.delegate = self;
        [stream scheduleInRunLoop:NSRunLoop.currentRunLoop forMode:NSDefaultRunLoopMode];
        [stream open];
    }
}

- (void)flush {
    if (!opened) return;
    NSData *message;
    while (output.hasSpaceAvailable && (message = [self front])) {
        NSInteger count = [output write:(const uint8_t *)message.bytes + written maxLength:message.length - written];
        if (count <= 0) {
            [links finish:self];
            return;
        }
        written += (size_t)count;
        if (written < message.length) continue;
        written = 0;
        [self popFront];
    }
}

- (void)receive {
    uint8_t buffer[4096];
    while (input.hasBytesAvailable) {
        NSInteger count = [input read:buffer maxLength:sizeof buffer];
        if (count <= 0) {
            [links finish:self];
            return;
        }
        [links conn:self received:buffer length:(size_t)count];
    }
}

- (void)stream:(NSStream *)stream handleEvent:(NSStreamEvent)event {
    (void)stream;
    __attribute__((objc_precise_lifetime)) RacerStreamConn *alive = self;
    switch (event) {
        case NSStreamEventOpenCompleted:
            if (++openStreams < 2) break;
            [alive->links opened:self];
            [self receive];
            [self flush];
            break;
        case NSStreamEventHasBytesAvailable:
            if (opened) [self receive];
            break;
        case NSStreamEventHasSpaceAvailable:
            [self flush];
            break;
        case NSStreamEventErrorOccurred:
        case NSStreamEventEndEncountered:
            [links finish:self];
            break;
        default:
            break;
    }
}

- (void)shutDown {
    for (NSStream *stream in @[input, output]) {
        stream.delegate = nil;
        [stream close];
        [stream removeFromRunLoop:NSRunLoop.currentRunLoop forMode:NSDefaultRunLoopMode];
    }
    channel = nil;
}
@end

@implementation RacerLinks {
    pthread_mutex_t gate;
    bool stopped;
    NSString *statusTexts[LinkCount];

    os_unfair_lock tableLock;
    NSMutableDictionary<NSNumber *, RacerConn *> *conns;
    uint64_t lastNumber;

    dispatch_group_t running;

    dispatch_queue_t p2pQueue;
    nw_listener_t listener;
    bool p2pStopped;

    dispatch_queue_t radioQueue;
    CBCentralManager *central;
    CBPeripheral *phone;
    CBL2CAPPSM phonePSM;
    uint64_t scanRound;
    uint64_t attempt;

    NSThread *streamThread;
    CFRunLoopRef streamLoop;
    bool streamsStopped;
}

- (instancetype)init {
    if ((self = [super init])) {
        pthread_mutexattr_t recursive;
        pthread_mutexattr_init(&recursive);
        pthread_mutexattr_settype(&recursive, PTHREAD_MUTEX_RECURSIVE);
        pthread_mutex_init(&gate, &recursive);
        pthread_mutexattr_destroy(&recursive);
        tableLock = OS_UNFAIR_LOCK_INIT;
        conns = [NSMutableDictionary new];
        running = dispatch_group_create();
        dispatch_queue_attr_t interactive =
            dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INTERACTIVE, 0);
        p2pQueue = dispatch_queue_create("racer.links.p2p", interactive);
        radioQueue = dispatch_queue_create("racer.links.ble", interactive);
    }
    return self;
}

- (void)dealloc {
    pthread_mutex_destroy(&gate);
    if (streamLoop) CFRelease(streamLoop);
}

- (void)deliver:(void (^NS_NOESCAPE)(void))call {
    pthread_mutex_lock(&gate);
    if (!stopped) {
        bool outer = insideCallback;
        insideCallback = true;
        call();
        insideCallback = outer;
    }
    pthread_mutex_unlock(&gate);
}

- (void)link:(uint8_t)linkId status:(NSString *)text {
    [self deliver:^{
        if ([self->statusTexts[linkId] isEqualToString:text]) return;
        self->statusTexts[linkId] = text;
        self->onStatus(self->ctx, linkId, text.UTF8String);
    }];
}

- (void)addConn:(RacerConn *)conn link:(uint8_t)linkId {
    conn->linkId = linkId;
    conn->links = self;
    os_unfair_lock_lock(&tableLock);
    conn->number = ++lastNumber;
    conns[@(conn->number)] = conn;
    os_unfair_lock_unlock(&tableLock);
}

- (RacerConn *)connNumbered:(uint64_t)number {
    os_unfair_lock_lock(&tableLock);
    RacerConn *conn = conns[@(number)];
    os_unfair_lock_unlock(&tableLock);
    return conn;
}

- (NSArray<RacerConn *> *)connsOnLink:(uint8_t)linkId {
    NSMutableArray *found = [NSMutableArray new];
    os_unfair_lock_lock(&tableLock);
    for (RacerConn *conn in conns.objectEnumerator) {
        if (conn->linkId == linkId) [found addObject:conn];
    }
    os_unfair_lock_unlock(&tableLock);
    return found;
}

- (void)opened:(RacerConn *)conn {
    conn->opened = true;
    conn->openedAt = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
    [self deliver:^{ self->onOpen(self->ctx, conn->number, conn->linkId); }];
    [self link:conn->linkId status:@"connected"];
}

- (void)conn:(RacerConn *)conn received:(const uint8_t *)data length:(size_t)length {
    [self deliver:^{ self->onBytes(self->ctx, conn->number, data, length); }];
}

- (void)finish:(RacerConn *)conn {
    os_unfair_lock_lock(&tableLock);
    bool present = conns[@(conn->number)] != nil;
    [conns removeObjectForKey:@(conn->number)];
    os_unfair_lock_unlock(&tableLock);
    if (!present) return;
    [conn shutDown];
    if (conn->opened) [self deliver:^{ self->onClose(self->ctx, conn->number); }];
    if (conn->linkId == LinkP2P) {
        if ([self connsOnLink:LinkP2P].count == 0) [self link:LinkP2P status:@"ready"];
    } else {
        double lasted = (clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - conn->openedAt) / 1e9;
        double rest = conn->opened && lasted > SteadySeconds ? 0 : RestSeconds;
        dispatch_async(radioQueue, ^{ [self endAttempt:conn->attempt rest:rest]; });
    }
}

- (void)start {
    dispatch_async(p2pQueue, ^{ [self startP2P]; });
    dispatch_async(radioQueue, ^{ [self startBluetooth]; });
}

- (void)stop {
    pthread_mutex_lock(&gate);
    stopped = true;
    pthread_mutex_unlock(&gate);
    dispatch_group_async(running, p2pQueue, ^{
        self->p2pStopped = true;
        for (RacerConn *conn in [self connsOnLink:LinkP2P]) [self finish:conn];
        if (self->listener) nw_listener_cancel(self->listener);
        self->listener = nil;
    });
    dispatch_group_async(running, radioQueue, ^{
        self->scanRound++;
        self->attempt++;
        if (self->central.state == CBManagerStatePoweredOn) {
            [self->central stopScan];
            if (self->phone) [self->central cancelPeripheralConnection:self->phone];
        }
        self->phone.delegate = nil;
        self->phone = nil;
        self->central.delegate = nil;
        self->central = nil;
        if (!self->streamThread) return;
        [self onStreamThread:^{
            for (RacerConn *conn in [self connsOnLink:LinkBLE]) [self finish:conn];
            self->streamsStopped = true;
            CFRunLoopStop(self->streamLoop);
        }];
    });
    if (!insideCallback) {
        dispatch_group_wait(running, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(StopSeconds * NSEC_PER_SEC)));
    }
}

#pragma mark - Peer-to-peer Wi-Fi

- (void)startP2P {
    if (p2pStopped) return;
#ifndef RACER_LINKS_LOOPBACK
    NSArray *services = [NSBundle.mainBundle objectForInfoDictionaryKey:@"NSBonjourServices"];
    if (![services isKindOfClass:NSArray.class] || ![services containsObject:@(ServiceType)]) {
        [self link:LinkP2P status:@"not available when run from the editor"];
        return;
    }
#endif
    nw_parameters_t parameters = nw_parameters_create_secure_tcp(
        NW_PARAMETERS_DISABLE_PROTOCOL, ^(nw_protocol_options_t options) {
            nw_tcp_options_set_no_delay(options, true);
            nw_tcp_options_set_enable_keepalive(options, true);
            nw_tcp_options_set_keepalive_idle_time(options, 2);
            nw_tcp_options_set_keepalive_interval(options, 1);
            nw_tcp_options_set_keepalive_count(options, 3);
            nw_tcp_options_set_retransmit_connection_drop_time(options, 5);
        });
    nw_parameters_set_service_class(parameters, nw_service_class_interactive_voice);
#ifdef RACER_LINKS_LOOPBACK
    nw_parameters_set_required_interface_type(parameters, nw_interface_type_loopback);
#else
    nw_parameters_set_include_peer_to_peer(parameters, true);
#endif
    nw_listener_t current = nw_listener_create(parameters);
    if (!current) {
        [self link:LinkP2P status:@"couldn't open a port"];
        [self listenAgain];
        return;
    }
    listener = current;
#ifndef RACER_LINKS_LOOPBACK
    char name[HostIdSize * 2 + 1];
    for (int i = 0; i < HostIdSize; i++) snprintf(name + i * 2, 3, "%02x", hostId[i]);
    nw_advertise_descriptor_t service = nw_advertise_descriptor_create_bonjour_service(name, ServiceType, NULL);
    nw_advertise_descriptor_set_no_auto_rename(service, true);
    nw_listener_set_advertise_descriptor(current, service);
#endif
    nw_listener_set_queue(current, p2pQueue);
    nw_listener_set_new_connection_handler(current, ^(nw_connection_t connection) {
        [self accept:connection];
    });
    dispatch_group_enter(running);
    dispatch_group_t group = running;
    __weak nw_listener_t weakListener = current;
    nw_listener_set_state_changed_handler(current, ^(nw_listener_state_t state, nw_error_t error) {
        switch (state) {
            case nw_listener_state_waiting:
                [self link:LinkP2P status:[self textForError:error]];
                break;
            case nw_listener_state_ready:
#ifdef RACER_LINKS_LOOPBACK
                [self link:LinkP2P status:[NSString stringWithFormat:@"port %u", nw_listener_get_port(weakListener)]];
#else
                [self link:LinkP2P status:@"ready"];
#endif
                break;
            case nw_listener_state_failed:
                [self link:LinkP2P status:[self textForError:error]];
                if (weakListener) nw_listener_cancel(weakListener);
                self->listener = nil;
                [self listenAgain];
                break;
            case nw_listener_state_cancelled:
                dispatch_group_leave(group);
                break;
            default:
                break;
        }
    });
    nw_listener_start(current);
}

- (void)listenAgain {
    __weak RacerLinks *weakSelf = self;
    after(RelistenSeconds, p2pQueue, ^{ [weakSelf startP2P]; });
}

- (NSString *)textForError:(nw_error_t)error {
    if (!error) return @"waiting for the network";
    if (nw_error_get_error_domain(error) == nw_error_domain_dns) {
        int code = nw_error_get_error_code(error);
        if (code == kDNSServiceErr_PolicyDenied || code == kDNSServiceErr_NoAuth) {
            return @"turn on Local Network for this app in System Settings, Privacy & Security";
        }
        if (code == kDNSServiceErr_NameConflict) return @"another copy of the game is using it";
    }
    NSError *cocoa = CFBridgingRelease(nw_error_copy_cf_error(error));
    return cocoa.localizedDescription;
}

- (void)accept:(nw_connection_t)connection {
    if (p2pStopped || [self connsOnLink:LinkP2P].count >= MaxP2PConns) {
        nw_connection_cancel(connection);
        return;
    }
    RacerNetworkConn *conn = [RacerNetworkConn new];
    conn->connection = connection;
    conn->queue = p2pQueue;
    [self addConn:conn link:LinkP2P];
    nw_connection_set_queue(connection, p2pQueue);
    nw_connection_set_state_changed_handler(connection, ^(nw_connection_state_t state, nw_error_t error) {
        (void)error;
        if (state == nw_connection_state_ready) {
            if (![self connNumbered:conn->number]) return;
            [self opened:conn];
            [conn receive];
            [conn flush];
        } else if (state == nw_connection_state_failed || state == nw_connection_state_cancelled) {
            [self finish:conn];
        }
    });
    nw_connection_start(connection);
}

#pragma mark - Bluetooth

- (void)startBluetooth {
#ifndef RACER_LINKS_LOOPBACK
    if (![NSBundle.mainBundle objectForInfoDictionaryKey:@"NSBluetoothAlwaysUsageDescription"]) {
        [self link:LinkBLE status:@"not available when run from the editor"];
        return;
    }
    if (getppid() != 1) {
        [self link:LinkBLE status:@"only available when the app is opened from Finder"];
        return;
    }
    central = [[CBCentralManager alloc] initWithDelegate:self
                                                   queue:radioQueue
                                                 options:@{CBCentralManagerOptionShowPowerAlertKey: @NO}];
#endif
}

- (void)centralManagerDidUpdateState:(CBCentralManager *)manager {
    if (manager != central) return;
    if (manager.state == CBManagerStatePoweredOn) {
        [self scan];
        return;
    }
    scanRound++;
    [self endAttempt:attempt rest:RestSeconds];
    switch (manager.state) {
        case CBManagerStatePoweredOff:
            [self link:LinkBLE status:@"Bluetooth is off"];
            break;
        case CBManagerStateUnauthorized:
            [self link:LinkBLE status:@"turn on Bluetooth for this app in System Settings, Privacy & Security"];
            break;
        case CBManagerStateUnsupported:
            [self link:LinkBLE status:@"this computer has no Bluetooth LE"];
            break;
        default:
            [self link:LinkBLE status:@"starting"];
            break;
    }
}

- (void)scan {
    if (phone || central.state != CBManagerStatePoweredOn) return;
    uint64_t round = ++scanRound;
    [self link:LinkBLE status:@"looking for the phone"];
    [central scanForPeripheralsWithServices:nil options:nil];
    __weak RacerLinks *weakSelf = self;
    after(ScanSeconds, radioQueue, ^{ [weakSelf endScan:round]; });
}

- (void)endScan:(uint64_t)round {
    if (round != scanRound) return;
    if (central.state == CBManagerStatePoweredOn) [central stopScan];
    [self scanAfter:RestSeconds];
}

- (void)scanAfter:(double)seconds {
    uint64_t round = ++scanRound;
    __weak RacerLinks *weakSelf = self;
    after(seconds, radioQueue, ^{
        RacerLinks *me = weakSelf;
        if (me && me->scanRound == round) [me scan];
    });
}

static CBL2CAPPSM psmForHost(NSArray<CBUUID *> *services, const uint8_t *hostId) {
    for (CBUUID *service in services) {
        const uint8_t *bytes = service.data.bytes;
        if (service.data.length != 16 || memcmp(bytes, UUIDPrefix, sizeof UUIDPrefix) != 0) continue;
        if (memcmp(bytes + sizeof UUIDPrefix, hostId, HostIdSize) != 0) continue;
        return (CBL2CAPPSM)(bytes[14] << 8 | bytes[15]);
    }
    return 0;
}

- (void)centralManager:(CBCentralManager *)manager
 didDiscoverPeripheral:(CBPeripheral *)peripheral
     advertisementData:(NSDictionary<NSString *, id> *)advertisement
                  RSSI:(NSNumber *)rssi {
    (void)rssi;
    if (manager != central || phone) return;
    CBL2CAPPSM psm = psmForHost(advertisement[CBAdvertisementDataServiceUUIDsKey], hostId);
    if (!psm) return;
    scanRound++;
    [central stopScan];
    phone = peripheral;
    phonePSM = psm;
    phone.delegate = self;
    [self link:LinkBLE status:@"connecting"];
    [central connectPeripheral:phone options:nil];
    uint64_t current = ++attempt;
    __weak RacerLinks *weakSelf = self;
    after(ConnectSeconds, radioQueue, ^{
        RacerLinks *me = weakSelf;
        if ([me connsOnLink:LinkBLE].count == 0) [me endAttempt:current rest:RestSeconds];
    });
}

- (void)centralManager:(CBCentralManager *)manager didConnectPeripheral:(CBPeripheral *)peripheral {
    (void)manager;
    if (peripheral == phone) [phone openL2CAPChannel:phonePSM];
}

- (void)centralManager:(CBCentralManager *)manager
didFailToConnectPeripheral:(CBPeripheral *)peripheral
                 error:(NSError *)error {
    (void)manager;
    (void)error;
    if (peripheral == phone) [self endAttempt:attempt rest:RestSeconds];
}

- (void)centralManager:(CBCentralManager *)manager
didDisconnectPeripheral:(CBPeripheral *)peripheral
                 error:(NSError *)error {
    (void)manager;
    (void)error;
    if (peripheral != phone) return;
    NSArray<RacerConn *> *open = [self connsOnLink:LinkBLE];
    if (open.count == 0) [self endAttempt:attempt rest:RestSeconds];
    for (RacerConn *conn in open) [conn perform:^{ [self finish:conn]; }];
}

- (void)peripheral:(CBPeripheral *)peripheral
didOpenL2CAPChannel:(CBL2CAPChannel *)channel
             error:(NSError *)error {
    if (peripheral != phone) return;
    if (error || !channel) {
        [self endAttempt:attempt rest:RestSeconds];
        return;
    }
    [self adoptChannel:channel input:channel.inputStream output:channel.outputStream];
}

- (void)endAttempt:(uint64_t)ended rest:(double)rest {
    if (ended != attempt) return;
    attempt++;
    for (RacerConn *conn in [self connsOnLink:LinkBLE]) {
        [conn perform:^{ [self finish:conn]; }];
    }
    if (!phone) return;
    CBPeripheral *lost = phone;
    phone = nil;
    lost.delegate = nil;
    if (central.state != CBManagerStatePoweredOn) return;
    [central cancelPeripheralConnection:lost];
    [self link:LinkBLE status:@"looking for the phone"];
    [self scanAfter:rest];
}

- (void)adoptChannel:(id)channel input:(NSInputStream *)input output:(NSOutputStream *)output {
    RacerStreamConn *conn = [RacerStreamConn new];
    conn->channel = channel;
    conn->attempt = attempt;
    conn->input = input;
    conn->output = output;
    [self startStreamThread];
    [self addConn:conn link:LinkBLE];
    [self onStreamThread:^{
        if ([self connNumbered:conn->number]) [conn start];
    }];
}

- (void)startStreamThread {
    if (streamThread) return;
    dispatch_semaphore_t ready = dispatch_semaphore_create(0);
    dispatch_group_enter(running);
    dispatch_group_t group = running;
    streamThread = [[NSThread alloc] initWithBlock:^{
        [NSRunLoop.currentRunLoop addPort:[NSMachPort port] forMode:NSDefaultRunLoopMode];
        self->streamLoop = (CFRunLoopRef)CFRetain(CFRunLoopGetCurrent());
        dispatch_semaphore_signal(ready);
        while (!self->streamsStopped) {
            @autoreleasepool {
                CFRunLoopRunInMode(kCFRunLoopDefaultMode, 1e9, true);
            }
        }
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0, false);
        dispatch_group_leave(group);
    }];
    streamThread.name = @"racer.links.streams";
    streamThread.qualityOfService = NSQualityOfServiceUserInteractive;
    [streamThread start];
    dispatch_semaphore_wait(ready, DISPATCH_TIME_FOREVER);
}

- (void)onStreamThread:(dispatch_block_t)work {
    CFRunLoopPerformBlock(streamLoop, kCFRunLoopDefaultMode, work);
    CFRunLoopWakeUp(streamLoop);
}

#ifdef RACER_LINKS_LOOPBACK
- (void)useCentral:(CBCentralManager *)manager {
    dispatch_sync(radioQueue, ^{
        self->central = manager;
        manager.delegate = self;
        [self centralManagerDidUpdateState:manager];
    });
}

- (void)onRadio:(void (^NS_NOESCAPE)(void))work {
    dispatch_sync(radioQueue, work);
}

- (void)adoptSocket:(int)fd {
    dispatch_async(radioQueue, ^{
        CFReadStreamRef input;
        CFWriteStreamRef output;
        CFStreamCreatePairWithSocket(NULL, fd, &input, &output);
        CFReadStreamSetProperty(input, kCFStreamPropertyShouldCloseNativeSocket, kCFBooleanTrue);
        [self adoptChannel:nil input:CFBridgingRelease(input) output:CFBridgingRelease(output)];
    });
}
#endif
@end

void *racer_links_start(const uint8_t id[HostIdSize], void *ctx, racer_link_open onOpen, racer_link_bytes onBytes,
                        racer_link_close onClose, racer_link_status onStatus) {
    @autoreleasepool {
        RacerLinks *links = [RacerLinks new];
        memcpy(links->hostId, id, HostIdSize);
        links->ctx = ctx;
        links->onOpen = onOpen;
        links->onBytes = onBytes;
        links->onClose = onClose;
        links->onStatus = onStatus;
        [links start];
        return (void *)CFBridgingRetain(links);
    }
}

void racer_links_send(void *handle, uint64_t number, const uint8_t *data, size_t len) {
    @autoreleasepool {
        RacerConn *conn = [(__bridge RacerLinks *)handle connNumbered:number];
        if (!conn || !len) return;
        [conn enqueue:[NSData dataWithBytes:data length:len]];
        [conn perform:^{ [conn flush]; }];
    }
}

void racer_links_disconnect(void *handle, uint64_t number) {
    @autoreleasepool {
        RacerLinks *links = (__bridge RacerLinks *)handle;
        RacerConn *conn = [links connNumbered:number];
        [conn perform:^{ [links finish:conn]; }];
    }
}

void racer_links_stop(void *handle) {
    @autoreleasepool {
        RacerLinks *links = CFBridgingRelease(handle);
        [links stop];
    }
}

#ifdef RACER_LINKS_LOOPBACK
void racer_links_adopt_socket(void *handle, int fd) {
    [(__bridge RacerLinks *)handle adoptSocket:fd];
}

void racer_links_use_central(void *handle, void *manager) {
    [(__bridge RacerLinks *)handle useCentral:(__bridge CBCentralManager *)manager];
}

void racer_links_on_radio(void *handle, void (^NS_NOESCAPE work)(void)) {
    [(__bridge RacerLinks *)handle onRadio:work];
}
#endif
