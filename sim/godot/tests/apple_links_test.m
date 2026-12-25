#import <CoreBluetooth/CoreBluetooth.h>
#import <Foundation/Foundation.h>
#import <Network/Network.h>
#import <arpa/inet.h>
#import <mach/mach.h>
#import <netinet/tcp.h>
#import <poll.h>
#import <stdatomic.h>
#import <sys/socket.h>
#import <unistd.h>

typedef void (*racer_link_open)(void *ctx, uint64_t conn, uint8_t link_id);
typedef void (*racer_link_bytes)(void *ctx, uint64_t conn, const uint8_t *data, size_t len);
typedef void (*racer_link_close)(void *ctx, uint64_t conn);
typedef void (*racer_link_status)(void *ctx, uint8_t link_id, const char *text);
void *racer_links_start(const uint8_t id[8], void *ctx, racer_link_open, racer_link_bytes, racer_link_close,
                        racer_link_status);
void racer_links_send(void *handle, uint64_t conn, const uint8_t *data, size_t len);
void racer_links_disconnect(void *handle, uint64_t conn);
void racer_links_stop(void *handle);

#define CHECK(ok, ...) \
    do { \
        if (!(ok)) { \
            printf("FAIL line %d: %s ", __LINE__, #ok); \
            printf(__VA_ARGS__); \
            printf("\n"); \
            exit(1); \
        } \
    } while (0)

typedef struct {
    void *_Atomic handle;
    atomic_int port, opens, closes, late, statuses;
    _Atomic uint64_t conn;
    atomic_bool stopped, echo, stopInside;
    char status[5][128];
} State;

static const uint8_t HostId[8] = {1, 2, 3, 4, 5, 6, 7, 0xAB};

static void opened(void *ctx, uint64_t conn, uint8_t link) {
    State *s = ctx;
    CHECK(link == 3 || link == 4, "link %d", link);
    if (s->stopped) s->late++;
    s->conn = conn;
    s->opens++;
    uint8_t hello[] = {5, 0, 'h', 'e', 'l', 'l', 'o'};
    if (s->handle) racer_links_send(s->handle, conn, hello, sizeof hello);
}

static void received(void *ctx, uint64_t conn, const uint8_t *data, size_t len) {
    State *s = ctx;
    if (s->stopped) s->late++;
    if (s->stopInside) {
        s->stopInside = false;
        void *handle = s->handle;
        s->handle = NULL;
        racer_links_stop(handle);
        s->stopped = true;
        return;
    }
    if (s->echo) racer_links_send(s->handle, conn, data, len);
}

static void closed(void *ctx, uint64_t conn) {
    (void)conn;
    State *s = ctx;
    if (s->stopped) s->late++;
    s->closes++;
}

static void status(void *ctx, uint8_t link, const char *text) {
    State *s = ctx;
    if (s->stopped) s->late++;
    strlcpy(s->status[link], text, sizeof s->status[link]);
    int port;
    if (sscanf(text, "port %d", &port) == 1) s->port = port;
    s->statuses++;
}

static bool eventually(bool (^ready)(void)) {
    for (int i = 0; i < 5000; i++) {
        if (ready()) return true;
        usleep(1000);
    }
    return false;
}

static void begin(State *s) {
    memset(s, 0, sizeof *s);
    s->echo = true;
    s->handle = racer_links_start(HostId, s, opened, received, closed, status);
}

static void end(State *s) {
    racer_links_stop(s->handle);
    s->stopped = true;
}

#ifdef RACER_LINKS_LOOPBACK
void racer_links_adopt_socket(void *handle, int fd);

static uint64_t now(void) { return clock_gettime_nsec_np(CLOCK_UPTIME_RAW); }

static int dial(State *s, int link) {
    int fd;
    if (link == 3) {
        CHECK(eventually(^{ return (bool)(s->port != 0); }), "no port: %s", s->status[3]);
        fd = socket(AF_INET, SOCK_STREAM, 0);
        struct sockaddr_in to = {.sin_family = AF_INET, .sin_port = htons(s->port)};
        to.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
        CHECK(connect(fd, (struct sockaddr *)&to, sizeof to) == 0, "%s", strerror(errno));
        int on = 1;
        setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &on, sizeof on);
    } else {
        int pair[2];
        CHECK(socketpair(AF_UNIX, SOCK_STREAM, 0, pair) == 0, "%s", strerror(errno));
        racer_links_adopt_socket(s->handle, pair[1]);
        fd = pair[0];
    }
    int on = 1;
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, sizeof on);
    return fd;
}

static bool readExactly(int fd, uint8_t *out, size_t size) {
    while (size) {
        struct pollfd wait = {fd, POLLIN, 0};
        if (poll(&wait, 1, 3000) != 1) return false;
        ssize_t count = read(fd, out, size);
        if (count <= 0) return false;
        out += count;
        size -= (size_t)count;
    }
    return true;
}

static void expectHello(int fd) {
    uint8_t hello[7];
    CHECK(readExactly(fd, hello, 7) && memcmp(hello + 2, "hello", 5) == 0, "no hello");
}

static int byTime(const void *a, const void *b) {
    uint64_t x = *(const uint64_t *)a, y = *(const uint64_t *)b;
    return (x > y) - (x < y);
}

static void exchange(int link) {
    static State store;
    State *s = &store;
    begin(s);
    int fd = dial(s, link);
    expectHello(fd);
    enum { Rounds = 2000 };
    static uint64_t times[Rounds];
    uint8_t out[88], in[88];
    for (int i = 0; i < Rounds; i++) {
        memset(out, i, sizeof out);
        uint64_t start = now();
        CHECK(write(fd, out, sizeof out) == sizeof out, "write");
        CHECK(readExactly(fd, in, sizeof in) && memcmp(in, out, sizeof in) == 0, "echo %d", i);
        times[i] = now() - start;
        usleep(200);
    }
    qsort(times, Rounds, sizeof *times, byTime);
    printf("link %d echo: %d round trips, median %.0f us, 99%% %.0f us\n", link, Rounds, times[Rounds / 2] / 1e3,
           times[Rounds * 99 / 100] / 1e3);
    racer_links_disconnect(s->handle, s->conn);
    uint8_t byte;
    CHECK(!readExactly(fd, &byte, 1), "still open");
    CHECK(eventually(^{ return (bool)(s->closes == 1); }), "closes %d", s->closes);
    racer_links_disconnect(s->handle, s->conn);
    racer_links_send(s->handle, s->conn, out, sizeof out);
    close(fd);

    fd = dial(s, link);
    expectHello(fd);
    close(fd);
    CHECK(eventually(^{ return (bool)(s->closes == 2); }), "closes %d", s->closes);
    end(s);
    usleep(20000);
    CHECK(s->opens == 2 && s->closes == 2 && !s->late, "opens %d closes %d late %d", s->opens, s->closes, s->late);
}

static void congestion(int link) {
    static State store;
    State *s = &store;
    begin(s);
    int fd = dial(s, link);
    expectHello(fd);
    enum { Count = 60000, Body = 300 };
    uint64_t slowest = 0;
    for (uint32_t i = 1; i <= Count; i++) {
        uint8_t message[2 + Body];
        message[0] = Body & 0xFF;
        message[1] = Body >> 8;
        memset(message + 2, (int)(i % 251), Body);
        memcpy(message + 2, &i, 4);
        uint64_t start = now();
        racer_links_send(s->handle, s->conn, message, sizeof message);
        slowest = MAX(slowest, now() - start);
    }
    uint32_t last = 0, got = 0;
    while (last != Count) {
        uint8_t message[2 + Body];
        CHECK(readExactly(fd, message, sizeof message), "stopped after %u, last %u", got, last);
        uint32_t number;
        memcpy(&number, message + 2, 4);
        CHECK((message[0] | message[1] << 8) == Body, "bad length");
        CHECK(number > last, "%u after %u", number, last);
        for (int i = 4; i < Body; i++) CHECK(message[2 + i] == number % 251, "torn message %u", number);
        last = number;
        got++;
    }
    CHECK(got < Count, "nothing was dropped");
    printf("link %d reader stuck: %u of %d messages arrived whole and in order, slowest send %.0f us\n", link, got,
           Count, slowest / 1e3);
    close(fd);
    end(s);
    CHECK(!s->late, "late %d", s->late);
}

static size_t footprint(void) {
    task_vm_info_data_t info;
    mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
    task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&info, &count);
    return info.phys_footprint;
}

static int threads(void) {
    thread_act_array_t list;
    mach_msg_type_number_t count = 0;
    task_threads(mach_task_self(), &list, &count);
    for (mach_msg_type_number_t i = 0; i < count; i++) mach_port_deallocate(mach_task_self(), list[i]);
    vm_deallocate(mach_task_self(), (vm_address_t)list, count * sizeof *list);
    return (int)count;
}

static int openFiles(void) {
    int count = 0;
    for (int fd = 0; fd < 4096; fd++) count += fcntl(fd, F_GETFD) != -1;
    return count;
}

static void restarts(int rounds) {
    size_t before = 0;
    int files = 0;
    double slowest = 0;
    static State states[2000];
    for (int i = 0; i < rounds; i++) {
        if (i == rounds / 4) {
            before = footprint();
            files = openFiles();
        }
        State *s = &states[i];
        begin(s);
        int fds[2] = {-1, -1};
        if (i % 4) {
            fds[0] = dial(s, 3);
            fds[1] = dial(s, 4);
        }
        uint8_t bytes[88] = {0};
        if (i % 4 >= 2) {
            CHECK(eventually(^{ return (bool)(s->opens == 2); }), "opens %d", s->opens);
            for (int fd = 0; fd < 2; fd++) {
                for (int n = 0; n < 20; n++) write(fds[fd], bytes, sizeof bytes);
            }
        }
        if (i % 4 == 3) {
            CHECK(eventually(^{ return (bool)(s->conn != 0); }), "no conn");
            s->stopInside = true;
            write(fds[1], bytes, sizeof bytes);
            CHECK(eventually(^{ return (bool)s->stopped; }), "not stopped from a callback");
        } else {
            uint64_t start = now();
            end(s);
            slowest = MAX(slowest, (now() - start) / 1e6);
        }
        for (int fd = 0; fd < 2; fd++) {
            if (fds[fd] < 0) continue;
            write(fds[fd], bytes, sizeof bytes);
            close(fds[fd]);
        }
    }
    usleep(500000);
    int late = 0;
    for (int i = 0; i < rounds; i++) late += states[i].late;
    CHECK(late == 0, "%d callbacks after stop", late);
    printf("%d restarts: slowest stop %.1f ms, memory %+.1f MB, files %+d, threads left %d\n", rounds, slowest,
           ((double)footprint() - before) / 1e6, openFiles() - files, threads());
    CHECK(slowest < 500, "stop took %.0f ms", slowest);
    CHECK(openFiles() <= files + 2, "files %d, was %d", openFiles(), files);
}

void racer_links_use_central(void *handle, void *manager);
void racer_links_on_radio(void *handle, void (^NS_NOESCAPE work)(void));

@interface FakePhone : NSObject {
@public
    atomic_int psm;
}
@property(weak) id<CBPeripheralDelegate> delegate;
@end
@implementation FakePhone
- (void)openL2CAPChannel:(CBL2CAPPSM)number {
    psm = number;
}
@end

@interface FakeChannel : NSObject
@property NSInputStream *inputStream;
@property NSOutputStream *outputStream;
@end
@implementation FakeChannel
@end

@interface FakeRadio : NSObject {
@public
    atomic_int scans, pauses, connects, cancels;
}
@property(weak) id<CBCentralManagerDelegate> delegate;
@property CBManagerState state;
@end
@implementation FakeRadio
- (void)scanForPeripheralsWithServices:(NSArray *)services options:(NSDictionary *)options {
    CHECK(!services && !options, "filtered scan");
    scans++;
}
- (void)stopScan {
    pauses++;
}
- (void)connectPeripheral:(id)phone options:(NSDictionary *)options {
    (void)phone;
    (void)options;
    connects++;
}
- (void)cancelPeripheralConnection:(id)phone {
    (void)phone;
    cancels++;
}
@end

static void advertise(State *s, FakeRadio *radio, FakePhone *phone, const uint8_t *uuid, size_t size) {
    CBUUID *service = [CBUUID UUIDWithData:[NSData dataWithBytes:uuid length:size]];
    NSDictionary *advertisement =
        @{CBAdvertisementDataServiceUUIDsKey: @[[CBUUID UUIDWithString:@"180F"], service]};
    racer_links_on_radio(s->handle, ^{
        [radio.delegate centralManager:(id)radio
                 didDiscoverPeripheral:(id)phone
                     advertisementData:advertisement
                                  RSSI:@-50];
    });
}

static int bringUp(State *s, FakeRadio *radio, FakePhone *phone, const uint8_t *uuid) {
    int scans = radio->scans, connects = radio->connects, opens = s->opens;
    CHECK(eventually(^{ return (bool)(radio->scans > scans || scans == 1); }), "no scan");
    phone->psm = 0;
    advertise(s, radio, phone, uuid, 16);
    CHECK(radio->connects == connects + 1, "connects %d", radio->connects);
    racer_links_on_radio(s->handle, ^{ [radio.delegate centralManager:(id)radio didConnectPeripheral:(id)phone]; });
    CHECK(phone->psm == 0x01C3, "psm %x", phone->psm);
    int pair[2];
    CHECK(socketpair(AF_UNIX, SOCK_STREAM, 0, pair) == 0, "%s", strerror(errno));
    CFReadStreamRef input;
    CFWriteStreamRef output;
    CFStreamCreatePairWithSocket(NULL, pair[1], &input, &output);
    CFReadStreamSetProperty(input, kCFStreamPropertyShouldCloseNativeSocket, kCFBooleanTrue);
    FakeChannel *channel = [FakeChannel new];
    channel.inputStream = CFBridgingRelease(input);
    channel.outputStream = CFBridgingRelease(output);
    racer_links_on_radio(s->handle, ^{ [phone.delegate peripheral:(id)phone didOpenL2CAPChannel:(id)channel error:nil]; });
    CHECK(eventually(^{ return (bool)(s->opens == opens + 1); }), "not opened");
    expectHello(pair[0]);
    return pair[0];
}

static void radio(void) {
    static State store;
    State *s = &store;
    begin(s);
    FakeRadio *radio = [FakeRadio new];
    FakePhone *phone = [FakePhone new];
    uint8_t ours[16] = {0x52, 0x52, 0x43, 0x4C, 0x4B, 0x31, 1, 2, 3, 4, 5, 6, 7, 0xAB, 0x01, 0xC3};
    uint8_t other[16], prefix[16];
    memcpy(other, ours, 16);
    other[13]++;
    memcpy(prefix, ours, 16);
    prefix[5]++;

    radio.state = CBManagerStatePoweredOff;
    racer_links_use_central(s->handle, (__bridge void *)radio);
    CHECK(radio->scans == 0 && strcmp(s->status[4], "Bluetooth is off") == 0, "%s", s->status[4]);
    radio.state = CBManagerStatePoweredOn;
    racer_links_use_central(s->handle, (__bridge void *)radio);
    CHECK(radio->scans == 1, "scans %d", radio->scans);
    CHECK(eventually(^{ return (bool)(radio->pauses == 1); }) && radio->scans == 1, "the window doesn't end");
    CHECK(eventually(^{ return (bool)(radio->scans == 2); }), "no second window");

    advertise(s, radio, phone, other, 16);
    advertise(s, radio, phone, prefix, 16);
    advertise(s, radio, phone, ours, 2);
    CHECK(radio->connects == 0, "connected to another computer's phone");

    int scans = radio->scans;
    int fd = bringUp(s, radio, phone, ours);
    CHECK(strcmp(s->status[4], "Connecting") == 0, "%s", s->status[4]);
    usleep(900000);
    CHECK(radio->scans <= scans + 1 && radio->cancels == 0, "scanned %d times while connected", radio->scans - scans);
    scans = radio->scans;
    close(fd);
    uint64_t start = now();
    CHECK(eventually(^{ return (bool)(radio->scans > scans); }), "no scan after losing the phone");
    CHECK(now() - start < 200e6 && radio->cancels == 1 && s->closes == 1, "slow rescan");

    fd = bringUp(s, radio, phone, ours);
    racer_links_disconnect(s->handle, s->conn);
    CHECK(eventually(^{ return (bool)(radio->cancels == 2); }), "phone kept");
    scans = radio->scans;
    usleep(200000);
    CHECK(radio->scans == scans, "retried a rejected phone at once");
    close(fd);

    CHECK(eventually(^{ return (bool)(radio->scans > scans); }), "gave up");
    advertise(s, radio, phone, ours, 16);
    CHECK(eventually(^{ return (bool)(radio->cancels == 3); }), "a dead connection attempt never ends");

    fd = bringUp(s, radio, phone, ours);
    int closes = s->closes;
    radio.state = CBManagerStatePoweredOff;
    racer_links_use_central(s->handle, (__bridge void *)radio);
    CHECK(eventually(^{ return (bool)(s->closes == closes + 1); }), "open with the radio off");
    close(fd);
    scans = radio->scans;
    radio.state = CBManagerStatePoweredOn;
    racer_links_use_central(s->handle, (__bridge void *)radio);
    CHECK(radio->scans == scans + 1, "no scan with the radio back on");

    fd = bringUp(s, radio, phone, ours);
    int cancels = radio->cancels;
    end(s);
    CHECK(radio->cancels == cancels + 1 && !radio.delegate && !phone.delegate, "phone kept after stop");
    scans = radio->scans;
    usleep(700000);
    CHECK(radio->scans == scans && !s->late, "scans or callbacks after stop");
    close(fd);
    printf("fake radio: scan windows, wrong ids, loss, rejection, timeout, radio off and stop behave\n");
}
#endif

#ifdef RACER_LINKS_BONJOUR
static nw_parameters_t peerToPeer(void) {
    nw_parameters_t parameters = nw_parameters_create_secure_tcp(
        NW_PARAMETERS_DISABLE_PROTOCOL, ^(nw_protocol_options_t options) { nw_tcp_options_set_no_delay(options, true); });
    nw_parameters_set_include_peer_to_peer(parameters, true);
    return parameters;
}

static void bonjour(void) {
    static State store;
    State *s = &store;
    dispatch_queue_t queue = dispatch_queue_create("client", DISPATCH_QUEUE_SERIAL);
    nw_browser_t browser = nw_browser_create(
        nw_browse_descriptor_create_bonjour_service("_roadster-link._tcp", NULL), peerToPeer());
    __block nw_endpoint_t found = nil;
    __block atomic_int seen = 0;
    nw_browser_set_queue(browser, queue);
    nw_browser_set_browse_results_changed_handler(
        browser, ^(nw_browse_result_t old, nw_browse_result_t new, bool complete) {
            (void)complete;
            bool added = nw_browse_result_get_changes(old, new) & nw_browse_result_change_result_added;
            nw_endpoint_t endpoint = nw_browse_result_copy_endpoint(added ? new : old);
            if (strcmp(nw_endpoint_get_bonjour_service_name(endpoint), "01020304050607ab") != 0) return;
            if (added) found = endpoint;
            seen = added;
        });
    nw_browser_start(browser);
    for (int round = 1; round <= 3; round++) {
        begin(s);
        CHECK(eventually(^{ return (bool)(seen == 1); }), "not found, status: %s", s->status[3]);
        nw_connection_t client = nw_connection_create(found, peerToPeer());
        __block atomic_int got = 0;
        __block atomic_bool ready = false;
        nw_connection_set_queue(client, queue);
        nw_connection_set_state_changed_handler(client, ^(nw_connection_state_t state, nw_error_t error) {
            (void)error;
            if (state == nw_connection_state_ready) ready = true;
        });
        nw_connection_start(client);
        CHECK(eventually(^{ return (bool)ready; }), "didn't connect");
        uint8_t bytes[88] = {7};
        nw_connection_send(client, dispatch_data_create(bytes, sizeof bytes, NULL, DISPATCH_DATA_DESTRUCTOR_DEFAULT),
                           NW_CONNECTION_DEFAULT_MESSAGE_CONTEXT, true, ^(nw_error_t error) { (void)error; });
        nw_connection_receive(client, 7 + 88, 7 + 88,
                              ^(dispatch_data_t content, nw_content_context_t context, bool complete, nw_error_t error) {
                                  (void)context;
                                  (void)complete;
                                  (void)error;
                                  got = content ? (int)dispatch_data_get_size(content) : -1;
                              });
        CHECK(eventually(^{ return (bool)(got != 0); }) && got == 7 + 88, "got %d", got);
        end(s);
        CHECK(eventually(^{ return (bool)(seen == 0); }), "still advertised after stop");
        nw_connection_cancel(client);
        CHECK(!s->late && s->opens == 1, "late %d opens %d", s->late, s->opens);
        printf("Bonjour round %d: found, connected, exchanged %d bytes, gone after stop\n", round, got);
    }
    nw_browser_cancel(browser);
    CHECK(strcmp(s->status[4], "Not available when run from the editor") == 0, "%s", s->status[4]);
}
#endif

int main(int argc, char **argv) {
    @autoreleasepool {
        setlinebuf(stdout);
#ifdef RACER_LINKS_LOOPBACK
        for (int link = 3; link <= 4; link++) {
            exchange(link);
            congestion(link);
        }
        radio();
        restarts(argc > 1 ? atoi(argv[1]) : 400);
#elif defined(RACER_LINKS_BONJOUR)
        (void)argc;
        (void)argv;
        bonjour();
#else
        (void)argc;
        (void)argv;
        static State store;
        State *s = &store;
        begin(s);
        CHECK(eventually(^{ return (bool)(s->statuses == 2); }), "%d statuses", s->statuses);
        end(s);
        for (int link = 3; link <= 4; link++) {
            CHECK(strcmp(s->status[link], "Not available when run from the editor") == 0, "%s", s->status[link]);
        }
        printf("without the app's Info.plist both links stay off\n");
#endif
        printf("ok\n");
    }
    return 0;
}
