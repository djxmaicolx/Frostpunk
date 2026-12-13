 











#include <sys/types.h>
#include <sys/socket.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <poll.h>
#include <fcntl.h>
#include <unistd.h>
#include <errno.h>
#include <stdlib.h>
#include <stdio.h>
#include <stdint.h>
#include <stdbool.h>
#include <string.h>
#include <strings.h>
#include <time.h>
#include <limits.h>

#define FF_HTTP_BODY_MAX (8u * 1024u * 1024u)
#define FF_HTTP_HEADER_MAX 16384u
#define FF_HTTP_REQUEST_MAX (512u * 1024u)

typedef struct {
    unsigned char *body;
    size_t body_length;
    int status;
    bool request_sent;
    char error[128];
} FFHTTPResult;

static double FFMonotonic(void) {
    struct timespec value;
    if (clock_gettime(CLOCK_MONOTONIC, &value) != 0) return -1.0;
    return (double)value.tv_sec + (double)value.tv_nsec / 1000000000.0;
}

static void FFHTTPError(FFHTTPResult *result, const char *reason) {
    snprintf(result->error, sizeof(result->error), "%s", reason);
}

static int FFWaitSocket(int fd, short events, double deadline) {
    for (;;) {
        double now = FFMonotonic();
        if (now < 0.0 || now >= deadline) { errno = ETIMEDOUT; return -1; }
        double remaining = (deadline - now) * 1000.0;
        int milliseconds = remaining > INT_MAX ? INT_MAX : (int)remaining + 1;
        struct pollfd item = { .fd = fd, .events = events, .revents = 0 };
        int result = poll(&item, 1, milliseconds);
        if (result > 0) {
            if (item.revents & POLLNVAL) { errno = EBADF; return -1; }
             
            return 0;
        }
        if (result == 0) { errno = ETIMEDOUT; return -1; }
        if (errno != EINTR) return -1;
    }
}

static size_t FFHeaderEnd(const unsigned char *bytes, size_t count) {
    if (count < 4) return 0;
    for (size_t i = 3; i < count; ++i) {
        if (bytes[i - 3] == '\r' && bytes[i - 2] == '\n' &&
            bytes[i - 1] == '\r' && bytes[i] == '\n') return i + 1;
    }
    return 0;
}

static int FFParseHeader(const unsigned char *bytes, size_t length,
                         FFHTTPResult *result, size_t *bodyLength) {
    if (length < 16 || length > FF_HTTP_HEADER_MAX || memchr(bytes, 0, length)) {
        FFHTTPError(result, "Invalid local HTTP header."); return -1;
    }
    char *header = malloc(length + 1);
    if (!header) { FFHTTPError(result, "Insufficient memory for local HTTP."); return -1; }
    memcpy(header, bytes, length);
    header[length] = 0;
    char *firstEnd = strstr(header, "\r\n");
    if (!firstEnd) { free(header); FFHTTPError(result, "Incomplete HTTP response."); return -1; }
    *firstEnd = 0;
    size_t firstLength = strlen(header);
    if (firstLength < 12 ||
        (strncmp(header, "HTTP/1.1 ", 9) && strncmp(header, "HTTP/1.0 ", 9)) ||
        header[9] < '1' || header[9] > '5' || header[10] < '0' || header[10] > '9' ||
        header[11] < '0' || header[11] > '9' || (firstLength > 12 && header[12] != ' ')) {
        free(header); FFHTTPError(result, "Invalid local HTTP status."); return -1;
    }
    result->status = (header[9] - '0') * 100 + (header[10] - '0') * 10 + header[11] - '0';
    bool haveLength = false;
    bool haveType = false;
    char *line = firstEnd + 2;
    while (*line) {
        char *end = strstr(line, "\r\n");
        if (!end) { free(header); FFHTTPError(result, "Incomplete local HTTP header."); return -1; }
        *end = 0;
        if (!*line) break;
        char *colon = strchr(line, ':');
        if (!colon || colon == line || line[0] == ' ' || line[0] == '\t') {
            free(header); FFHTTPError(result, "Invalid local HTTP field."); return -1;
        }
        *colon = 0;
        char *value = colon + 1;
        while (*value == ' ' || *value == '\t') ++value;
        if (!strcasecmp(line, "Transfer-Encoding")) {
            free(header); FFHTTPError(result, "Unsupported Transfer-Encoding."); return -1;
        }
        if (!strcasecmp(line, "Content-Encoding") && strcasecmp(value, "identity")) {
            free(header); FFHTTPError(result, "Unsupported HTTP compression."); return -1;
        }
        if (!strcasecmp(line, "Content-Length")) {
            if (haveLength || !*value) {
                free(header); FFHTTPError(result, "Duplicate or missing Content-Length."); return -1;
            }
            size_t number = 0;
            char *digit = value;
            while (*digit >= '0' && *digit <= '9') {
                unsigned int item = (unsigned int)(*digit - '0');
                if (number > (FF_HTTP_BODY_MAX - item) / 10u) {
                    free(header); FFHTTPError(result, "Local response exceeds the size limit."); return -1;
                }
                number = number * 10u + item;
                ++digit;
            }
            if (digit == value) {
                free(header); FFHTTPError(result, "Nonnumeric Content-Length."); return -1;
            }
            while (*digit == ' ' || *digit == '\t') ++digit;
            if (*digit) {
                free(header); FFHTTPError(result, "Invalid Content-Length."); return -1;
            }
            *bodyLength = number;
            haveLength = true;
        }
        if (!strcasecmp(line, "Content-Type")) {
            if (haveType || (strcasecmp(value, "application/json") &&
                            strcasecmp(value, "application/json; charset=utf-8"))) {
                free(header); FFHTTPError(result, "Local response must contain UTF-8 JSON."); return -1;
            }
            haveType = true;
        }
        line = end + 2;
    }
    free(header);
    if (!haveLength || !haveType) {
        FFHTTPError(result, "Missing Content-Length or JSON Content-Type."); return -1;
    }
    if (result->status >= 300 && result->status < 400) {
        FFHTTPError(result, "Local redirect rejected."); return -1;
    }
    return 0;
}

 
static FFHTTPResult FFLocalHTTP(uint16_t port, const unsigned char *request, size_t length) {
    FFHTTPResult result = {0};
    int fd = -1;
    unsigned char *response = NULL;
    size_t used = 0, capacity = 0, headerLength = 0, bodyLength = 0;
    bool headerParsed = false;
    double start = FFMonotonic();
    if (!port || !request || length == 0 || length > FF_HTTP_REQUEST_MAX || start < 0) {
        FFHTTPError(&result, "Invalid local request."); return result;
    }
    fd = socket(PF_INET, SOCK_STREAM, IPPROTO_TCP);
    if (fd < 0) { FFHTTPError(&result, "Could not open local IPC."); goto finished; }
    int descriptorFlags = fcntl(fd, F_GETFD, 0);
    int statusFlags = fcntl(fd, F_GETFL, 0);
    if (descriptorFlags < 0 || statusFlags < 0 ||
        fcntl(fd, F_SETFD, descriptorFlags | FD_CLOEXEC) < 0 ||
        fcntl(fd, F_SETFL, statusFlags | O_NONBLOCK) < 0) {
        FFHTTPError(&result, "Could not prepare local IPC."); goto finished;
    }
#ifdef SO_NOSIGPIPE
    int noSignal = 1;
    if (setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSignal, sizeof(noSignal)) < 0) {
        FFHTTPError(&result, "Could not isolate SIGPIPE."); goto finished;
    }
#endif
    struct sockaddr_in address = {0};
#ifdef __APPLE__
    address.sin_len = sizeof(address);
#endif
    address.sin_family = AF_INET;
    address.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    address.sin_port = htons(port);
    int connected = connect(fd, (struct sockaddr *)&address, sizeof(address));
    if (connected < 0) {
        if (errno != EINPROGRESS || FFWaitSocket(fd, POLLOUT, start + 2.0) < 0) {
            FFHTTPError(&result, "Local server unavailable."); goto finished;
        }
        int error = 0;
        socklen_t errorLength = sizeof(error);
        if (getsockopt(fd, SOL_SOCKET, SO_ERROR, &error, &errorLength) < 0 || error) {
            FFHTTPError(&result, "Could not connect to the local server."); goto finished;
        }
    }
    double afterConnect = FFMonotonic();
    if (afterConnect < 0) { FFHTTPError(&result, "Monotonic clock unavailable."); goto finished; }
    double deadline = afterConnect + 5.0;
    if (deadline > start + 8.0) deadline = start + 8.0;
    size_t offset = 0;
    while (offset < length) {
        if (FFWaitSocket(fd, POLLOUT, deadline) < 0) {
            FFHTTPError(&result, "Local send timed out."); goto finished;
        }
        int flags = 0;
#ifdef MSG_NOSIGNAL
        flags = MSG_NOSIGNAL;
#endif
        ssize_t sent = send(fd, request + offset, length - offset, flags);
        if (sent > 0) { offset += (size_t)sent; result.request_sent = true; continue; }
        if (sent < 0 && (errno == EINTR || errno == EAGAIN || errno == EWOULDBLOCK)) continue;
        FFHTTPError(&result, "Local send interrupted."); goto finished;
    }
    for (;;) {
        if (FFWaitSocket(fd, POLLIN, deadline) < 0) {
            FFHTTPError(&result, "Local response timed out."); goto finished;
        }
        unsigned char fragment[8192];
        ssize_t received = recv(fd, fragment, sizeof(fragment), 0);
        if (received < 0 && (errno == EINTR || errno == EAGAIN || errno == EWOULDBLOCK)) continue;
        if (received <= 0) { FFHTTPError(&result, "Truncated local response."); goto finished; }
        size_t incoming = (size_t)received;
        if (used > FF_HTTP_BODY_MAX + FF_HTTP_HEADER_MAX - incoming) {
            FFHTTPError(&result, "Local response exceeds the size limit."); goto finished;
        }
        if (used + incoming > capacity) {
            size_t desired = capacity ? capacity * 2u : 16384u;
            if (desired < used + incoming) desired = used + incoming;
            if (desired > FF_HTTP_BODY_MAX + FF_HTTP_HEADER_MAX) desired = FF_HTTP_BODY_MAX + FF_HTTP_HEADER_MAX;
            unsigned char *next = realloc(response, desired);
            if (!next) { FFHTTPError(&result, "Insufficient memory for the local response."); goto finished; }
            response = next; capacity = desired;
        }
        memcpy(response + used, fragment, incoming);
        used += incoming;
        if (!headerParsed) {
            headerLength = FFHeaderEnd(response, used);
            if (!headerLength) {
                if (used >= FF_HTTP_HEADER_MAX) {
                    FFHTTPError(&result, "Local header exceeds the size limit."); goto finished;
                }
                continue;
            }
            if (FFParseHeader(response, headerLength, &result, &bodyLength) < 0) goto finished;
            headerParsed = true;
        }
        if (used > headerLength + bodyLength) {
            FFHTTPError(&result, "Unexpected trailing HTTP bytes."); goto finished;
        }
        if (used == headerLength + bodyLength) {
            result.body = malloc(bodyLength + 1u);
            if (!result.body) { FFHTTPError(&result, "Insufficient memory for local JSON."); goto finished; }
            memcpy(result.body, response + headerLength, bodyLength);
            result.body[bodyLength] = 0;
            result.body_length = bodyLength;
            goto finished;
        }
    }
finished:
    if (fd >= 0) close(fd);
    free(response);
    return result;
}

#ifndef FF_CONSOLE_HTTP_TEST

#import <Cocoa/Cocoa.h>
#import <Carbon/Carbon.h>
#import <CoreGraphics/CoreGraphics.h>
#import <dispatch/dispatch.h>
#include <math.h>

 


static const NSUInteger FFCodeLimit = 64u * 1024u;
static const NSUInteger FFVisibleTextLimit = 256u * 1024u;

@class FFConsoleController;

@interface FFConsolePanel : NSPanel
@end
@implementation FFConsolePanel
- (BOOL)canBecomeKeyWindow { return YES; }
- (BOOL)canBecomeMainWindow { return NO; }
@end

@interface FFConsoleRootView : NSView
@property(nonatomic, weak) FFConsoleController *controller;
@end

@interface FFConsoleController : NSObject <NSWindowDelegate, NSApplicationDelegate>
@property(nonatomic, copy) NSString *token;
@property(nonatomic) uint16_t port;
@property(nonatomic, strong) NSRunningApplication *gameApplication;
@property(nonatomic, strong) NSDate *gameLaunchDate;
@property(nonatomic) pid_t gamePID;
@property(nonatomic, copy) NSString *pinnedRun;
@property(nonatomic, copy) NSString *pinnedSession;
@property(nonatomic, copy) NSString *expectedConsoleID;
@property(nonatomic, copy) NSString *pendingJob;
@property(nonatomic, strong) FFConsolePanel *panel;
@property(nonatomic, strong) FFConsoleRootView *rootView;
@property(nonatomic, strong) NSTextField *heading;
@property(nonatomic, strong) NSTextField *statusLabel;
@property(nonatomic, strong) NSTextField *editorLabel;
@property(nonatomic, strong) NSScrollView *outputScroll;
@property(nonatomic, strong) NSScrollView *editorScroll;
@property(nonatomic, strong) NSTextView *output;
@property(nonatomic, strong) NSTextView *editor;
@property(nonatomic, strong) NSButton *executeButton;
@property(nonatomic, strong) NSButton *stopButton;
@property(nonatomic, strong) NSButton *hideButton;
@property(nonatomic, strong) NSButton *clearButton;
@property(nonatomic, strong) NSButton *quitButton;
@property(nonatomic, strong) id monitor;
@property(nonatomic, strong) NSTimer *timer;
@property(nonatomic) EventHotKeyRef hotKey;
@property(nonatomic) EventHandlerRef hotKeyHandler;
@property(nonatomic, strong) dispatch_queue_t networkQueue;
@property(nonatomic) BOOL startHidden;
@property(nonatomic) BOOL launchComplete;
@property(nonatomic) BOOL stopped;
@property(nonatomic) BOOL requestActive;
@property(nonatomic) BOOL mutationActive;
@property(nonatomic) BOOL ambiguousPost;
@property(nonatomic) BOOL backendBusy;
@property(nonatomic) BOOL freshState;
@property(nonatomic) BOOL hotKeyRegistered;
@property(nonatomic) BOOL hotKeyDown;
@property(nonatomic) BOOL presentationRequested;
@property(nonatomic) BOOL uiObservationQueued;
@property(nonatomic) NSUInteger timerTicks;
@property(nonatomic) NSUInteger failures;
@property(nonatomic) NSUInteger presentationAttempt;
@property(nonatomic) NSUInteger uiSequence;
@property(nonatomic) unsigned long long cursor;
@property(nonatomic, copy) NSString *backendState;
@property(nonatomic, copy) NSString *presentationOrigin;
@property(nonatomic, copy) NSString *screenSource;
@property(nonatomic, copy) NSString *queuedUIReason;
@property(nonatomic, strong) NSNumber *gameWindowLayer;
@property(nonatomic, copy) NSDictionary *lastUIState;
- (instancetype)initWithEndpoint:(NSString *)endpoint token:(NSString *)token gamePID:(pid_t)gamePID consoleID:(NSString *)consoleID;
- (void)completeConsoleLaunch;
- (void)installPanel;
- (void)installHotKey;
- (void)updateHotKey;
- (void)togglePanel;
- (void)hotKeyPressed;
- (void)layoutPanel;
- (BOOL)positionPanelForGame;
- (void)showPanel;
- (void)showPanelWithReason:(NSString *)reason;
- (void)showPanelAction:(id)sender;
- (void)hidePanel:(id)sender;
- (void)hidePanelWithReason:(NSString *)reason;
- (NSDictionary *)uiState;
- (void)emitUIEvent:(NSString *)event reason:(NSString *)reason extra:(NSDictionary *)extra;
- (void)recordUIStateIfChanged:(NSString *)reason;
- (void)queueUIObservation:(NSString *)reason;
- (void)shutdown;
- (void)pollState;
- (void)execute:(id)sender;
- (void)stopBridge:(id)sender;
- (void)clearOutput:(id)sender;
- (void)quitApplication:(id)sender;
@end

@implementation FFConsoleRootView
- (BOOL)isFlipped { return YES; }
- (void)drawRect:(NSRect)dirtyRect {
    [[NSColor colorWithCalibratedRed:0.065 green:0.085 blue:0.11 alpha:1.0] setFill];
    NSRectFill(dirtyRect);
}
- (void)resizeSubviewsWithOldSize:(NSSize)oldSize {
    [super resizeSubviewsWithOldSize:oldSize];
    [self.controller layoutPanel];
}
@end

static void FFDiagnostic(const char *event) {
    fprintf(stderr, "[FrostConsole] %s\n", event);
    fflush(stderr);
}

static void FFDiagnosticStatus(const char *event, OSStatus status) {
    fprintf(stderr, "[FrostConsole] %s osstatus=%d\n", event, (int)status);
    fflush(stderr);
}

 

static void FFUIDiagnostic(NSDictionary *record) {
    NSError *error = nil;
    NSData *encoded = [NSJSONSerialization dataWithJSONObject:record options:0 error:&error];
    if (!encoded || error || encoded.length > 4096) {
        FFDiagnostic("FAILED ui_record_encoding"); return;
    }
    flockfile(stderr);
    fputs("FFUI/1 ", stderr);
    fwrite(encoded.bytes, 1, encoded.length, stderr);
    fputc('\n', stderr);
    fflush(stderr);
    funlockfile(stderr);
}

static NSTextField *FFLabel(NSString *text, CGFloat size, NSColor *color) {
    NSTextField *label = [[NSTextField alloc] initWithFrame:NSZeroRect];
    label.editable = NO; label.selectable = NO; label.bezeled = NO;
    label.drawsBackground = NO; label.textColor = color;
    label.font = [NSFont systemFontOfSize:size]; label.stringValue = text;
    label.lineBreakMode = NSLineBreakByTruncatingTail;
    return label;
}

static NSButton *FFButton(NSString *title, id target, SEL action) {
    NSButton *button = [[NSButton alloc] initWithFrame:NSZeroRect];
    button.bezelStyle = NSBezelStyleRounded;
    button.title = title; button.target = target; button.action = action;
    return button;
}

static NSScrollView *FFTextArea(NSTextView **view, BOOL editable) {
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 600, 150)];
    scroll.hasVerticalScroller = YES; scroll.hasHorizontalScroller = NO;
    scroll.borderType = NSBezelBorder;
    NSTextView *text = [[NSTextView alloc] initWithFrame:scroll.contentView.bounds];
    text.editable = editable; text.selectable = YES; text.richText = NO;
    text.importsGraphics = NO; text.usesFontPanel = NO;
    text.automaticQuoteSubstitutionEnabled = NO;
    text.automaticDashSubstitutionEnabled = NO;
    text.automaticTextReplacementEnabled = NO;
    text.automaticSpellingCorrectionEnabled = NO;
    text.continuousSpellCheckingEnabled = NO;
    text.grammarCheckingEnabled = NO;
    text.font = [NSFont userFixedPitchFontOfSize:12.5];
    text.textColor = [NSColor colorWithCalibratedWhite:0.92 alpha:1.0];
    text.backgroundColor = [NSColor colorWithCalibratedRed:0.04 green:0.055 blue:0.075 alpha:1.0];
    text.insertionPointColor = NSColor.whiteColor;
    text.textContainerInset = NSMakeSize(10, 8);
    text.verticallyResizable = YES; text.horizontallyResizable = NO;
    text.minSize = NSMakeSize(0, 0); text.maxSize = NSMakeSize(CGFLOAT_MAX, CGFLOAT_MAX);
    text.autoresizingMask = NSViewWidthSizable;
    text.textContainer.widthTracksTextView = YES;
    text.textContainer.containerSize = NSMakeSize(scroll.contentSize.width, CGFLOAT_MAX);
    scroll.documentView = text;
    *view = text;
    return scroll;
}

static BOOL FFIsNumber(id value) {
    return [value isKindOfClass:NSNumber.class] && CFGetTypeID((__bridge CFTypeRef)value) != CFBooleanGetTypeID();
}

static NSString *FFString(id value) {
    return [value isKindOfClass:NSString.class] ? value : @"";
}

static BOOL FFUsableRect(CGRect rect) {
    return isfinite(rect.origin.x) && isfinite(rect.origin.y) &&
        isfinite(rect.size.width) && isfinite(rect.size.height) &&
        rect.size.width > 0 && rect.size.height > 0 &&
        isfinite(rect.size.width * rect.size.height);
}

static OSStatus FFHotKeyHandler(EventHandlerCallRef handler, EventRef event, void *context) {
    (void)handler;
    EventHotKeyID identifier = {0};
    OSStatus status = GetEventParameter(event, kEventParamDirectObject, typeEventHotKeyID,
        NULL, sizeof(identifier), NULL, &identifier);
    if (status != noErr || identifier.signature != 0x46464353u || identifier.id != 1) return eventNotHandledErr;
    FFConsoleController *controller = (__bridge FFConsoleController *)context;
    UInt32 kind = GetEventKind(event);
    dispatch_async(dispatch_get_main_queue(), ^{
        if (kind == kEventHotKeyReleased) { controller.hotKeyDown = NO; return; }
        if (kind == kEventHotKeyPressed && !controller.hotKeyDown && controller.hotKeyRegistered) {
            controller.hotKeyDown = YES; [controller hotKeyPressed];
        }
    });
    return noErr;
}

@implementation FFConsoleController
- (NSDictionary *)uiState {
    NSAssert(NSThread.isMainThread, @"AppKit requires the main thread");
    NSRect frame = self.panel ? self.panel.frame : NSZeroRect;
    return @{
        @"schema": @1, @"pid": @(getpid()), @"game_pid": @(self.gamePID),
        @"console_id": self.expectedConsoleID ?: (id)NSNull.null,
        @"attempt": @(self.presentationAttempt),
        @"origin": self.presentationOrigin ?: @"none",
        @"active": @(NSApp.isActive), @"key": @(self.panel.isKeyWindow),
        @"visible": @(self.panel.isVisible), @"on_active_space": @(self.panel.isOnActiveSpace),
        @"occlusion_visible": @((BOOL)((self.panel.occlusionState & NSWindowOcclusionStateVisible) != 0)),
        @"editor_focused": @((BOOL)(self.editor && self.panel.firstResponder == self.editor)),
        @"level": @(self.panel.level),
        @"frame": @{@"x": @(frame.origin.x), @"y": @(frame.origin.y),
                     @"width": @(frame.size.width), @"height": @(frame.size.height)},
        @"hotkey_registered": @(self.hotKeyRegistered),
        @"presentation_requested": @(self.presentationRequested),
        @"screen_source": self.screenSource ?: @"not_selected",
        @"game_layer": self.gameWindowLayer ?: (id)NSNull.null
    };
}

- (void)emitUIEvent:(NSString *)event reason:(NSString *)reason extra:(NSDictionary *)extra {
    NSDictionary *state = [self uiState];
    NSMutableDictionary *record = [state mutableCopy];
    record[@"event"] = event; record[@"reason"] = reason;
    record[@"seq"] = @(++self.uiSequence);
    record[@"monotonic"] = @(NSProcessInfo.processInfo.systemUptime);
    record[@"unix_time"] = @(NSDate.date.timeIntervalSince1970);
    if (extra) [record addEntriesFromDictionary:extra];
    FFUIDiagnostic(record);
    self.lastUIState = state;
}

- (void)recordUIStateIfChanged:(NSString *)reason {
    if (![self.lastUIState isEqualToDictionary:[self uiState]])
        [self emitUIEvent:@"STATE_CHANGED" reason:reason extra:nil];
}

- (void)queueUIObservation:(NSString *)reason {
    if (self.stopped) return;
    self.queuedUIReason = reason;
    if (self.uiObservationQueued) return;
    self.uiObservationQueued = YES;
    __weak FFConsoleController *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 100 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        FFConsoleController *owner = weakSelf;
        if (!owner || owner.stopped) return;
        owner.uiObservationQueued = NO;
        [owner recordUIStateIfChanged:owner.queuedUIReason ?: @"notification"];
    });
}

- (instancetype)initWithEndpoint:(NSString *)endpoint token:(NSString *)token gamePID:(pid_t)gamePID consoleID:(NSString *)consoleID {
    self = [super init];
    if (!self) return nil;
    NSURLComponents *parts = [NSURLComponents componentsWithString:endpoint];
    NSCharacterSet *nonHex = [[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdef"] invertedSet];
    NSInteger port = parts.port.integerValue;
    if (![parts.scheme isEqualToString:@"http"] || ![parts.host isEqualToString:@"127.0.0.1"] ||
        parts.user || parts.password || parts.query || parts.fragment || parts.path.length ||
        port < 1 || port > 65535 || gamePID <= 0 || token.length != 64 || [token rangeOfCharacterFromSet:nonHex].location != NSNotFound ||
        ![endpoint isEqualToString:[NSString stringWithFormat:@"http://127.0.0.1:%ld", (long)port]]) {
        FFDiagnostic("FAILED invalid_configuration"); return nil;
    }
    if (consoleID) {
        NSUUID *identifier = [[NSUUID alloc] initWithUUIDString:consoleID];
        if (!identifier || ![identifier.UUIDString isEqualToString:consoleID]) {
            FFDiagnostic("FAILED invalid_console_identity"); return nil;
        }
        self.expectedConsoleID = consoleID;
    }
    self.port = (uint16_t)port; self.token = token;
    self.gamePID = gamePID;
    self.gameApplication = [NSRunningApplication runningApplicationWithProcessIdentifier:gamePID];
    if (!self.gameApplication || self.gameApplication.isTerminated ||
        self.gameApplication.processIdentifier != gamePID) {
        FFDiagnostic("FAILED game_not_running"); return nil;
    }
    self.gameLaunchDate = self.gameApplication.launchDate;
    self.networkQueue = dispatch_queue_create("org.frostframework.console.overlay.ipc", DISPATCH_QUEUE_SERIAL);
    self.backendState = @"CONNECTING";
     
    return self;
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    (void)notification;
    NSAssert(NSThread.isMainThread, @"AppKit requires the main thread");
    if (self.startHidden) {
         

        __weak FFConsoleController *weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf completeConsoleLaunch]; });
    } else {
        [self completeConsoleLaunch];
    }
}

- (void)completeConsoleLaunch {
    NSAssert(NSThread.isMainThread, @"AppKit requires the main thread");
    if (self.stopped || self.launchComplete) return;
    if (NSApp.activationPolicy != NSApplicationActivationPolicyRegular &&
        ![NSApp setActivationPolicy:NSApplicationActivationPolicyRegular]) {
        FFDiagnostic("FAILED regular_activation_policy"); [NSApp terminate:nil]; return;
    }
    [self installPanel];
    if (self.stopped) { [NSApp terminate:nil]; return; }
    [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self
        selector:@selector(workspaceActivated:) name:NSWorkspaceDidActivateApplicationNotification object:nil];
    [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self
        selector:@selector(activeSpaceChanged:) name:NSWorkspaceActiveSpaceDidChangeNotification object:nil];
    [self updateHotKey];
    __weak FFConsoleController *weakSelf = self;
    self.timer = [NSTimer timerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *timer) {
        (void)timer;
        FFConsoleController *owner = weakSelf;
        if (!owner || owner.stopped) return;
        owner.timerTicks += 1;
        [owner recordUIStateIfChanged:@"timer"];
        if (owner.panel.isVisible || owner.timerTicks % 2 == 0) [owner pollState];
    }];
    [[NSRunLoop mainRunLoop] addTimer:self.timer forMode:NSRunLoopCommonModes];
    self.launchComplete = YES;
    if (self.startHidden) {
        FFDiagnostic("STARTED_HIDDEN");
        [self emitUIEvent:@"STARTED_HIDDEN" reason:@"automatic_start" extra:nil];
    }
    else [self showPanel];
}

- (BOOL)applicationShouldHandleReopen:(NSApplication *)application hasVisibleWindows:(BOOL)flag {
    (void)application; (void)flag;
     
    if (self.launchComplete) [self showPanelWithReason:@"reopen"];
    else [self emitUIEvent:@"REOPEN_DEFERRED" reason:@"initializing" extra:nil];
    return NO;
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender {
    (void)sender; return YES;
}

- (void)installHotKey {
    if (self.hotKeyRegistered || self.stopped) return;
    EventTypeSpec types[] = { {kEventClassKeyboard, kEventHotKeyPressed}, {kEventClassKeyboard, kEventHotKeyReleased} };
    EventHandlerRef handler = NULL;
    OSStatus handlerStatus = self.hotKeyHandler ? noErr : InstallApplicationEventHandler(FFHotKeyHandler, 2, types,
        (__bridge void *)self, &handler);
    if (handlerStatus != noErr) {
        [self appendText:[NSString stringWithFormat:@"[Shortcut] Could not install F8 handler (OSStatus %d). Open FrostConsole from the Dock.\n", (int)handlerStatus]];
        FFDiagnosticStatus("FAILED hotkey_handler", handlerStatus);
        [self emitUIEvent:@"HOTKEY_REGISTER" reason:@"handler_failed" extra:@{@"osstatus": @(handlerStatus)}];
        return;
    }
    if (handler) self.hotKeyHandler = handler;
    EventHotKeyID identifier = { 0x46464353u, 1 };
    EventHotKeyRef hotKey = NULL;
    OSStatus keyStatus = RegisterEventHotKey(kVK_F8, 0, identifier, GetApplicationEventTarget(), 0, &hotKey);
    if (keyStatus != noErr) {
        RemoveEventHandler(self.hotKeyHandler); self.hotKeyHandler = NULL;
        [self appendText:[NSString stringWithFormat:@"[Shortcut] F8 unavailable (OSStatus %d). Open FrostConsole from the Dock.\n", (int)keyStatus]];
        FFDiagnosticStatus("FAILED hotkey_registration", keyStatus);
        [self emitUIEvent:@"HOTKEY_REGISTER" reason:@"registration_failed" extra:@{@"osstatus": @(keyStatus)}];
        return;
    }
    self.hotKey = hotKey; self.hotKeyRegistered = YES;
    FFDiagnosticStatus("HOTKEY_REGISTERED", keyStatus);
    [self emitUIEvent:@"HOTKEY_REGISTER" reason:@"accepted" extra:@{@"osstatus": @(keyStatus)}];
    self.editorLabel.stringValue = @"Lua · ⌘Enter to run · F8 to toggle";
    self.hideButton.title = @"Hide · F8";
}

- (void)updateHotKey {
    NSRunningApplication *front = NSWorkspace.sharedWorkspace.frontmostApplication;
    BOOL gameIsOriginal = !self.gameApplication.isTerminated && self.gameApplication.processIdentifier == self.gamePID &&
        (!self.gameLaunchDate || [self.gameApplication.launchDate isEqualToDate:self.gameLaunchDate]);
    BOOL allowed = front && (front.processIdentifier == getpid() ||
        (gameIsOriginal && front.processIdentifier == self.gamePID));
    if (!allowed) {
        BOOL wasRegistered = self.hotKeyRegistered;
        OSStatus status = noErr;
        if (self.hotKey) { status = UnregisterEventHotKey(self.hotKey); self.hotKey = NULL; }
        self.hotKeyRegistered = NO; self.hotKeyDown = NO;
        if (wasRegistered) [self emitUIEvent:@"HOTKEY_REGISTER" reason:@"unregistered_foreground" extra:@{@"osstatus": @(status)}];
        self.editorLabel.stringValue = @"Lua · ⌘Enter to run · Dock to reopen";
        self.hideButton.title = @"Hide";
        return;
    }
    [self installHotKey];
}

- (void)workspaceActivated:(NSNotification *)notification {
    (void)notification;
    void (^update)(void) = ^{ [self updateHotKey]; [self queueUIObservation:@"workspace_activation"]; };
    if (NSThread.isMainThread) update();
    else dispatch_async(dispatch_get_main_queue(), update);
}

- (void)activeSpaceChanged:(NSNotification *)notification {
    (void)notification;
    if (NSThread.isMainThread) [self queueUIObservation:@"active_space_changed"];
    else dispatch_async(dispatch_get_main_queue(), ^{ [self queueUIObservation:@"active_space_changed"]; });
}

- (void)hotKeyPressed {
    [self emitUIEvent:@"HOTKEY_PRESS" reason:@"f8" extra:nil];
    [self togglePanel];
}

- (void)togglePanel {
    if (self.stopped) return;
    [self updateHotKey];
    if (!self.hotKeyRegistered) return;
    BOOL observed = self.panel.isVisible && self.panel.isOnActiveSpace &&
        (self.panel.occlusionState & NSWindowOcclusionStateVisible) != 0;
    if (observed) [self hidePanelWithReason:@"hotkey"];
    else [self showPanelWithReason:@"hotkey"];
}

- (void)installPanel {
    NSAssert(NSThread.isMainThread, @"AppKit requires the main thread");
    self.panel = [[FFConsolePanel alloc] initWithContentRect:NSMakeRect(0, 0, 780, 590)
        styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable
        backing:NSBackingStoreBuffered defer:NO];
    self.panel.title = @"FrostConsole — Experimental";
    self.panel.releasedWhenClosed = NO; self.panel.delegate = self;
    self.panel.hidesOnDeactivate = NO; self.panel.floatingPanel = NO;
    self.panel.level = NSFloatingWindowLevel;
    NSWindowCollectionBehavior collection = NSWindowCollectionBehaviorCanJoinAllSpaces;
    if (@available(macOS 13.0, *)) {
         
        collection |= NSWindowCollectionBehaviorCanJoinAllApplications;
    } else {
        collection |= NSWindowCollectionBehaviorFullScreenAuxiliary;
    }
    self.panel.collectionBehavior = collection;
    self.panel.tabbingMode = NSWindowTabbingModeDisallowed;
    self.panel.minSize = NSMakeSize(620, 430);
    self.panel.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    self.rootView = [[FFConsoleRootView alloc] initWithFrame:self.panel.contentView.bounds];
    self.rootView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    self.rootView.controller = self;
    self.panel.contentView = self.rootView;
    self.heading = FFLabel(@"FROSTCONSOLE", 18, [NSColor colorWithCalibratedRed:0.55 green:0.88 blue:0.96 alpha:1]);
    self.statusLabel = FFLabel(@"Waiting for native connection…", 11.5, NSColor.secondaryLabelColor);
    self.editorLabel = FFLabel(@"Lua · ⌘Enter to run · Dock to reopen", 11.5, NSColor.secondaryLabelColor);
    NSTextView *output = nil, *editor = nil;
    self.outputScroll = FFTextArea(&output, NO); self.output = output;
    self.editorScroll = FFTextArea(&editor, YES); self.editor = editor;
    self.editor.string = @"print(\"FrostConsole connected\")";
    self.executeButton = FFButton(@"Run", self, @selector(execute:));
    self.stopButton = FFButton(@"Stop Bridge", self, @selector(stopBridge:));
    self.hideButton = FFButton(@"Hide", self, @selector(hidePanel:));
    self.clearButton = FFButton(@"Clear view", self, @selector(clearOutput:));
    self.quitButton = FFButton(@"Quit", self, @selector(quitApplication:));
    for (NSView *view in @[self.heading, self.statusLabel, self.outputScroll, self.editorLabel,
                           self.editorScroll, self.executeButton, self.stopButton, self.hideButton, self.clearButton, self.quitButton]) {
        [self.rootView addSubview:view];
    }
    [self layoutPanel]; [self refreshButtons];
    [self appendText:@"FrostFramework console running in a helper app.\n"
        "Terminal shares this session. Opening the console leaves the editor idle.\n"];
    __weak FFConsoleController *weakSelf = self;
    self.monitor = [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown
        handler:^NSEvent *(NSEvent *event) {
            FFConsoleController *owner = weakSelf;
            if (!owner || owner.stopped) return event;
            if (event.window != owner.panel) return event;
            NSString *chars = event.charactersIgnoringModifiers ?: @"";
            NSEventModifierFlags modifiers = event.modifierFlags &
                (NSEventModifierFlagCommand | NSEventModifierFlagControl | NSEventModifierFlagOption | NSEventModifierFlagShift);
            if (event.type == NSEventTypeKeyDown && event.window == owner.panel &&
                !event.isARepeat && modifiers == NSEventModifierFlagCommand &&
                ([chars isEqualToString:@"\r"] || [chars isEqualToString:@"\n"])) {
                [owner execute:nil]; return nil;
            }
            return event;
        }];
    if (!self.monitor) { FFDiagnostic("FAILED local_monitor_unavailable"); [self shutdown]; return; }
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(applicationDeactivated:) name:NSApplicationDidResignActiveNotification object:NSApp];
    [center addObserver:self selector:@selector(applicationActivated:) name:NSApplicationDidBecomeActiveNotification object:NSApp];
    FFDiagnostic("INSTALLED");
    [self emitUIEvent:@"INSTALLED" reason:@"panel_created" extra:nil];
}

- (void)layoutPanel {
    if (!self.rootView) return;
    CGFloat width = MAX(580, NSWidth(self.rootView.bounds));
    CGFloat height = MAX(380, NSHeight(self.rootView.bounds));
    CGFloat padding = 16, inside = width - padding * 2;
    CGFloat editorHeight = MIN(170, MAX(100, height * 0.25));
    CGFloat outputHeight = MAX(90, height - editorHeight - 154);
    self.heading.frame = NSMakeRect(padding, 13, inside, 26);
    self.statusLabel.frame = NSMakeRect(padding, 43, inside, 20);
    self.outputScroll.frame = NSMakeRect(padding, 70, inside, outputHeight);
    self.editorLabel.frame = NSMakeRect(padding, 78 + outputHeight, inside, 20);
    self.editorScroll.frame = NSMakeRect(padding, 103 + outputHeight, inside, editorHeight);
    CGFloat y = height - 42;
    self.executeButton.frame = NSMakeRect(padding, y, 100, 30);
    self.stopButton.frame = NSMakeRect(padding + 108, y, 132, 30);
    self.clearButton.frame = NSMakeRect(width - padding - 318, y, 112, 30);
    self.hideButton.frame = NSMakeRect(width - padding - 200, y, 114, 30);
    self.quitButton.frame = NSMakeRect(width - padding - 80, y, 80, 30);
}

- (BOOL)positionPanelForGame {
     

    NSArray<NSScreen *> *screens = NSScreen.screens;
    NSScreen *screen = nil;
    self.screenSource = @"unavailable"; self.gameWindowLayer = nil;
    BOOL gameIsOriginal = !self.gameApplication.isTerminated && self.gameApplication.processIdentifier == self.gamePID &&
        (!self.gameLaunchDate || [self.gameApplication.launchDate isEqualToDate:self.gameLaunchDate]);
    if (gameIsOriginal) {
        NSArray *windows = CFBridgingRelease(CGWindowListCopyWindowInfo(
            kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements, kCGNullWindowID));
        CGRect gameBounds = CGRectNull;
        CGFloat largestArea = 0;
        for (id item in windows) {
            if (![item isKindOfClass:NSDictionary.class]) continue;
            NSDictionary *window = item;
            id owner = window[(__bridge NSString *)kCGWindowOwnerPID];
            if (!FFIsNumber(owner) || [owner longLongValue] != self.gamePID) continue;
            id bounds = window[(__bridge NSString *)kCGWindowBounds];
            CGRect candidate = CGRectNull;
            if (![bounds isKindOfClass:NSDictionary.class] ||
                !CGRectMakeWithDictionaryRepresentation((__bridge CFDictionaryRef)bounds, &candidate) ||
                !FFUsableRect(candidate)) continue;
            CGFloat area = candidate.size.width * candidate.size.height;
            if (area <= largestArea) continue;
            largestArea = area; gameBounds = candidate;
            id layer = window[(__bridge NSString *)kCGWindowLayer];
            self.gameWindowLayer = FFIsNumber(layer) ? @([layer integerValue]) : nil;
        }
        CGFloat largestOverlap = 0;
        if (FFUsableRect(gameBounds)) {
            for (NSScreen *candidateScreen in screens) {
                id number = candidateScreen.deviceDescription[@"NSScreenNumber"];
                if (!FFIsNumber(number)) continue;
                CGRect displayBounds = CGDisplayBounds((CGDirectDisplayID)[number unsignedIntValue]);
                CGRect overlap = CGRectIntersection(gameBounds, displayBounds);
                if (!FFUsableRect(overlap)) continue;
                CGFloat area = overlap.size.width * overlap.size.height;
                if (area > largestOverlap) { largestOverlap = area; screen = candidateScreen; }
            }
            if (screen) self.screenSource = @"game_window";
        }
    }
    if (!screen) {
        NSPoint pointer = NSEvent.mouseLocation;
        for (NSScreen *candidate in screens) {
            if (NSPointInRect(pointer, candidate.frame)) { screen = candidate; self.screenSource = @"pointer"; break; }
        }
    }
    if (!screen) { screen = NSScreen.mainScreen; if (screen) self.screenSource = @"main_screen"; }
    if (!screen) { screen = screens.firstObject; if (screen) self.screenSource = @"first_screen"; }
    if (!screen) return NO;
    NSRect panelFrame = self.panel.frame;
    NSRect visible = screen.visibleFrame;
    if (!FFUsableRect(NSRectToCGRect(visible)) || NSWidth(visible) <= 24 || NSHeight(visible) <= 24) return NO;
    CGFloat width = MIN(NSWidth(panelFrame), NSWidth(visible) - 24);
    CGFloat height = MIN(NSHeight(panelFrame), NSHeight(visible) - 24);
    NSRect frame = NSMakeRect(NSMidX(visible) - width / 2, NSMidY(visible) - height / 2, width, height);
    frame.origin.x = MAX(NSMinX(visible) + 12, MIN(frame.origin.x, NSMaxX(visible) - width - 12));
    frame.origin.y = MAX(NSMinY(visible) + 12, MIN(frame.origin.y, NSMaxY(visible) - height - 12));
    [self.panel setFrame:frame display:YES];
    return YES;
}

- (void)showPanel { [self showPanelWithReason:@"manual_start"]; }

- (void)showPanelWithReason:(NSString *)reason {
    if (self.stopped || !self.launchComplete) return;
    self.presentationAttempt += 1;
    self.presentationOrigin = reason;
    self.presentationRequested = YES;
    BOOL positioned = [self positionPanelForGame];
    [self emitUIEvent:@"PRESENT_REQUEST" reason:reason extra:nil];
    if (!positioned) {
        self.presentationRequested = NO;
        [self emitUIEvent:@"PRESENT_OBSERVED" reason:@"screen_unavailable" extra:nil];
        return;
    }
     

    [self.panel orderFrontRegardless];
    [NSApp activateIgnoringOtherApps:YES];
    [self.panel makeKeyAndOrderFront:nil];
    [self.panel makeFirstResponder:self.editor];
    self.freshState = NO; [self refreshButtons];
    [self pollState]; FFDiagnostic("PRESENT_REQUESTED");
    NSUInteger attempt = self.presentationAttempt;
    __weak FFConsoleController *weakSelf = self;
    for (NSNumber *delay in @[@250, @1000]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, delay.longLongValue * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            FFConsoleController *owner = weakSelf;
            if (!owner || owner.stopped || owner.presentationAttempt != attempt) return;
            [owner emitUIEvent:@"PRESENT_OBSERVED"
                reason:delay.integerValue == 250 ? @"after_250ms" : @"after_1000ms" extra:nil];
        });
    }
}
- (void)showPanelAction:(id)sender { (void)sender; [self showPanelWithReason:@"menu"]; }

- (void)hidePanel:(id)sender { (void)sender; [self hidePanelWithReason:@"hide_button"]; }

- (void)hidePanelWithReason:(NSString *)reason {
    self.presentationRequested = NO;
    [self emitUIEvent:@"HIDE_REQUEST" reason:reason extra:nil];
    BOOL wasVisible = self.panel.isVisible;
    [self.panel orderOut:nil];
     
    if (!self.stopped && !self.gameApplication.isTerminated &&
        self.gameApplication.processIdentifier == self.gamePID &&
        (!self.gameLaunchDate || [self.gameApplication.launchDate isEqualToDate:self.gameLaunchDate])) {
        if ([NSApp respondsToSelector:@selector(yieldActivationToApplication:)]) {
            [NSApp yieldActivationToApplication:self.gameApplication];
        }
        if (![self.gameApplication activateWithOptions:0]) FFDiagnostic("FAILED game_activation_refused");
    }
    if (wasVisible) FFDiagnostic("HIDDEN");
    [self emitUIEvent:@"HIDDEN" reason:reason extra:nil];
}

- (BOOL)windowShouldClose:(NSWindow *)sender {
    if (sender == self.panel) { [self hidePanelWithReason:@"window_close"]; return NO; }
    return YES;
}

- (void)applicationWillTerminate:(NSNotification *)notification { (void)notification; [self shutdown]; }
- (void)applicationDeactivated:(NSNotification *)notification {
    (void)notification;
     

    [self refreshButtons];
    [self queueUIObservation:@"application_deactivated"];
}

- (void)applicationActivated:(NSNotification *)notification {
    (void)notification;
    [self refreshButtons];
    [self queueUIObservation:@"application_activated"];
}

- (void)shutdown {
    if (self.stopped) return;
    self.stopped = YES;
    [self.timer invalidate]; self.timer = nil;
    if (self.hotKey) { UnregisterEventHotKey(self.hotKey); self.hotKey = NULL; }
    if (self.hotKeyHandler) { RemoveEventHandler(self.hotKeyHandler); self.hotKeyHandler = NULL; }
    if (self.monitor) { [NSEvent removeMonitor:self.monitor]; self.monitor = nil; }
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [NSWorkspace.sharedWorkspace.notificationCenter removeObserver:self];
    [self hidePanelWithReason:@"shutdown"];
    [self emitUIEvent:@"SHUTDOWN" reason:@"application_terminate" extra:nil];
    self.panel.delegate = nil; [self.panel close]; self.panel = nil;
    self.token = @"";
}

- (void)refreshButtons {
    BOOL focused = NSApp.isActive && self.panel.isKeyWindow && self.panel.firstResponder == self.editor;
    BOOL ready = self.freshState && [self.backendState isEqualToString:@"READY"] && !self.backendBusy &&
        !self.requestActive && !self.pendingJob && !self.mutationActive && !self.ambiguousPost && !self.stopped && focused;
    self.executeButton.enabled = ready; self.stopButton.enabled = ready;
    if (self.freshState && [self.backendState isEqualToString:@"READY"] && !focused && !self.ambiguousPost)
        self.statusLabel.stringValue = @"READY · Activate this console and click the editor";
}
- (void)windowDidBecomeKey:(NSNotification *)notification {
    (void)notification; [self refreshButtons]; [self queueUIObservation:@"window_became_key"];
}
- (void)windowDidResignKey:(NSNotification *)notification {
    (void)notification; [self refreshButtons]; [self queueUIObservation:@"window_resigned_key"];
}
- (void)windowDidChangeOcclusionState:(NSNotification *)notification {
    (void)notification; [self queueUIObservation:@"occlusion_changed"];
}
- (void)windowDidMove:(NSNotification *)notification {
    (void)notification; [self queueUIObservation:@"window_moved"];
}
- (void)windowDidResize:(NSNotification *)notification {
    (void)notification; [self queueUIObservation:@"window_resized"];
}

- (void)appendText:(NSString *)text {
    if (!self.output || text.length == 0) return;
    if (text.length > FFVisibleTextLimit) text = [text substringFromIndex:text.length - FFVisibleTextLimit];
    NSTextStorage *storage = self.output.textStorage;
    [storage beginEditing];
    [storage appendAttributedString:[[NSAttributedString alloc] initWithString:text attributes:@{
        NSFontAttributeName: [NSFont userFixedPitchFontOfSize:12.5],
        NSForegroundColorAttributeName: [NSColor colorWithCalibratedWhite:0.92 alpha:1.0]
    }]];
    if (storage.length > FFVisibleTextLimit) {
        [storage deleteCharactersInRange:NSMakeRange(0, storage.length - FFVisibleTextLimit)];
    }
    [storage endEditing];
    [self.output scrollRangeToVisible:NSMakeRange(storage.length, 0)];
}

- (void)clearOutput:(id)sender { (void)sender; self.output.string = @""; }
- (void)quitApplication:(id)sender { (void)sender; [NSApp terminate:nil]; }

- (void)requestPath:(NSString *)path method:(NSString *)method body:(NSDictionary *)body
    completion:(void (^)(NSDictionary *, NSInteger, BOOL, NSString *))completion {
    NSError *jsonError = nil;
    NSData *payload = body ? [NSJSONSerialization dataWithJSONObject:body options:0 error:&jsonError] : [NSData data];
    if (!payload || jsonError) { completion(nil, 0, NO, @"Could not encode the request."); return; }
    NSString *header = [NSString stringWithFormat:
        @"%@ %@ HTTP/1.1\r\nHost: 127.0.0.1:%u\r\nAuthorization: Bearer %@\r\n"
         "Accept: application/json\r\nContent-Type: application/json\r\n"
         "Content-Length: %lu\r\nConnection: close\r\n\r\n",
         method, path, self.port, self.token, (unsigned long)payload.length];
    NSMutableData *request = [[header dataUsingEncoding:NSUTF8StringEncoding] mutableCopy];
    [request appendData:payload];
    if (request.length > FF_HTTP_REQUEST_MAX) { completion(nil, 0, NO, @"Request too large."); return; }
    uint16_t port = self.port;
    dispatch_async(self.networkQueue, ^{
        @autoreleasepool {
            FFHTTPResult result = FFLocalHTTP(port, request.bytes, request.length);
            NSString *error = result.error[0] ? [NSString stringWithUTF8String:result.error] : nil;
            NSDictionary *value = nil;
            if (result.body) {
                NSData *data = [NSData dataWithBytes:result.body length:result.body_length];
                NSError *parseError = nil;
                id parsed = [NSJSONSerialization JSONObjectWithData:data options:0 error:&parseError];
                if (!parseError && [parsed isKindOfClass:NSDictionary.class]) value = parsed;
                else error = @"Invalid local JSON.";
            }
            free(result.body);
            NSInteger status = result.status;
            BOOL sent = result.request_sent;
            dispatch_async(dispatch_get_main_queue(), ^{ completion(value, status, sent, error); });
        }
    });
}

- (void)pollState {
    if (self.stopped || self.requestActive) return;
    if (self.gameApplication.isTerminated || self.gameApplication.processIdentifier != self.gamePID ||
        (self.gameLaunchDate && ![self.gameApplication.launchDate isEqualToDate:self.gameLaunchDate])) {
        FFDiagnostic("HOST_CLOSED"); [self quitApplication:nil]; return;
    }
    self.requestActive = YES;
    [self refreshButtons];
    NSString *path = [NSString stringWithFormat:@"/v1/state?after=%llu", self.cursor];
    __weak FFConsoleController *weakSelf = self;
    [self requestPath:path method:@"GET" body:nil completion:^(NSDictionary *value, NSInteger status, BOOL sent, NSString *error) {
        (void)sent;
        FFConsoleController *owner = weakSelf;
        if (!owner || owner.stopped) return;
        owner.requestActive = NO;
        if (error || status != 200 || !value) {
            owner.freshState = NO; [owner refreshButtons];
            owner.statusLabel.stringValue = @"Local server unavailable · Commands paused";
            if (owner.failures++ == 0) [owner appendText:[NSString stringWithFormat:@"[Connection] %@\n", error ?: @"The server rejected the query."]];
            if (owner.failures >= 3) { FFDiagnostic("FAILED service_unavailable"); [owner quitApplication:nil]; }
            return;
        }
        owner.failures = 0;
        [owner applyState:value];
    }];
}

- (void)applyState:(NSDictionary *)value {
    NSString *consoleID = FFString(value[@"console_id"]);
    NSUUID *identifier = [[NSUUID alloc] initWithUUIDString:consoleID];
    if (!identifier || ![identifier.UUIDString isEqualToString:consoleID] ||
        (self.expectedConsoleID && ![self.expectedConsoleID isEqualToString:consoleID])) {
        self.freshState = NO; [self refreshButtons];
        self.statusLabel.stringValue = @"Service identity changed. Close this console.";
        FFDiagnostic("FAILED service_identity_changed"); [self quitApplication:nil]; return;
    }
    if (!self.expectedConsoleID) self.expectedConsoleID = consoleID;
    NSString *state = FFString(value[@"state"]);
    if ([state isEqualToString:@"CLOSED"]) { [self quitApplication:nil]; return; }
    NSArray *events = [value[@"events"] isKindOfClass:NSArray.class] ? value[@"events"] : nil;
    NSNumber *last = value[@"last_event"];
    if (!state.length || !events || events.count > 128 || !FFIsNumber(last) || last.longLongValue < 0 ||
        last.unsignedLongLongValue < self.cursor) {
        self.freshState = NO; [self refreshButtons];
        self.statusLabel.stringValue = @"Invalid status response"; return;
    }
    unsigned long long accepted = self.cursor;
    if ([value[@"gap"] respondsToSelector:@selector(boolValue)] && [value[@"gap"] boolValue])
        [self appendText:@"[Log] Some previous entries are no longer in the shared history.\n"];
    for (id item in events) {
        if (![item isKindOfClass:NSDictionary.class] || !FFIsNumber(item[@"id"])) {
            self.freshState = NO; [self refreshButtons]; self.statusLabel.stringValue = @"Invalid local event"; return;
        }
        unsigned long long eventId = [item[@"id"] unsignedLongLongValue];
        if (eventId <= accepted || eventId > last.unsignedLongLongValue) {
            self.freshState = NO; [self refreshButtons]; self.statusLabel.stringValue = @"Invalid event order"; return;
        }
        NSString *text = FFString(item[@"text"]);
        NSString *kind = FFString(item[@"kind"]);
        NSString *event = FFString(item[@"event"]);
        NSString *tag = event.length ? event : kind;
        if (tag.length > 40) tag = [tag substringToIndex:40];
        if (text.length) [self appendText:[NSString stringWithFormat:@"[%@] %@%@", tag.length ? tag : @"Console", text, [text hasSuffix:@"\n"] ? @"" : @"\n"]];
        accepted = eventId;
    }
    self.cursor = last.unsignedLongLongValue;
    self.backendState = state;
    self.backendBusy = [value[@"busy"] respondsToSelector:@selector(boolValue)] ? [value[@"busy"] boolValue] : YES;
    self.freshState = YES;
    NSDictionary *results = [value[@"results"] isKindOfClass:NSDictionary.class] ? value[@"results"] : @{};
    NSDictionary *ownResult = self.pendingJob && [results[self.pendingJob] isKindOfClass:NSDictionary.class]
        ? results[self.pendingJob] : nil;
    if (ownResult && FFIsNumber(ownResult[@"status"])) {
        NSInteger code = [ownResult[@"status"] integerValue];
        NSString *summary = code == 0 ? @"Completed" : code == 1 ? @"Lua error confirmed" :
            code == 3 ? @"Unknown result. Do not retry" : @"Rejected";
        [self appendText:[NSString stringWithFormat:@"[My request] %@\n", summary]];
        self.pendingJob = nil;
    }
    NSDictionary *identity = [value[@"identity"] isKindOfClass:NSDictionary.class] ? value[@"identity"] : @{};
    if ([state isEqualToString:@"READY"] && (!identity.count || !FFString(identity[@"run"]).length ||
                                            !FFString(identity[@"session"]).length)) {
        self.freshState = NO; [self refreshButtons];
        self.statusLabel.stringValue = @"READY with incomplete identity. Submission blocked"; return;
    }
    if (identity.count) {
        NSString *run = FFString(identity[@"run"]);
        NSString *session = FFString(identity[@"session"]);
        if (!FFIsNumber(identity[@"pid"]) || [identity[@"pid"] intValue] != self.gamePID ||
            (self.pinnedRun && ![self.pinnedRun isEqualToString:run]) ||
            (self.pinnedSession && ![self.pinnedSession isEqualToString:session])) {
            self.freshState = NO; [self refreshButtons];
            self.statusLabel.stringValue = @"Session identity changed. Close this console.";
            FFDiagnostic("FAILED session_identity_changed"); [self quitApplication:nil]; return;
        }
        if (run.length && session.length) { self.pinnedRun = run; self.pinnedSession = session; }
    }
    NSString *session = FFString(identity[@"session"]);
    NSString *shortSession = session.length > 8 ? [session substringToIndex:8] : session;
    self.statusLabel.stringValue = self.ambiguousPost
        ? @"Unknown result · Check the session in FrostShell before retrying"
        : [NSString stringWithFormat:@"%@%@%@", state, shortSession.length ? @" · session " : @"", shortSession];
    [self refreshButtons];
}

- (void)submitPath:(NSString *)path body:(NSDictionary *)body {
    if (!self.executeButton.enabled || self.requestActive) return;
    self.requestActive = YES; self.mutationActive = YES; self.freshState = NO;
    [self refreshButtons]; self.statusLabel.stringValue = @"Sending request…";
    __weak FFConsoleController *weakSelf = self;
    [self requestPath:path method:@"POST" body:body completion:^(NSDictionary *value, NSInteger status, BOOL sent, NSString *error) {
        FFConsoleController *owner = weakSelf;
        if (!owner || owner.stopped) return;
        owner.requestActive = NO; owner.mutationActive = NO;
        if (!error && status == 202 && FFString(value[@"job"]).length) {
            owner.pendingJob = FFString(value[@"job"]);
            [owner appendText:@"[Console] Request accepted. Waiting for the result…\n"];
        } else if (!error && status >= 400 && status < 500 && value) {
            NSString *message = FFString(value[@"error"]);
            [owner appendText:[NSString stringWithFormat:@"[Rechazada] %@\n", message.length ? message : @"Request rejected."]];
        } else {
            if (sent) owner.ambiguousPost = YES;
            [owner appendText:[NSString stringWithFormat:@"[%@] %@\n",
                sent ? @"Unknown result" : @"Unsent", error ?: @"Invalid acknowledgment."]];
            if (sent) [owner appendText:@"The console will not retry this request. Check the shared status and logs.\n"];
        }
        [owner refreshButtons]; [owner pollState];
    }];
}

- (void)execute:(id)sender {
    (void)sender;
    if (self.panel.isKeyWindow && NSApp.isActive) [self.panel makeFirstResponder:self.editor];
    [self refreshButtons];
    NSString *code = self.editor.string;
    NSData *encoded = [code dataUsingEncoding:NSUTF8StringEncoding];
    if (code.length == 0 || [[code stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] length] == 0) return;
    if (!encoded || encoded.length > FFCodeLimit) {
        [self appendText:@"[Editor] Code exceeds 64 KiB in UTF-8.\n"]; return;
    }
    [self submitPath:@"/v1/execute" body:@{@"code": code}];
}

- (void)stopBridge:(id)sender {
    (void)sender;
    if (self.panel.isKeyWindow && NSApp.isActive) [self.panel makeFirstResponder:self.editor];
    [self refreshButtons];
    [self submitPath:@"/v1/stop" body:@{}];
}
@end

static FFConsoleController *FFController;

int main(int argc, const char *argv[]) {
    (void)argc; (void)argv;
    @autoreleasepool {
        const char *endpointValue = getenv("FF_CONSOLE_ENDPOINT");
        const char *tokenValue = getenv("FF_CONSOLE_TOKEN");
        const char *pidValue = getenv("FF_CONSOLE_GAME_PID");
        const char *consoleIDValue = getenv("FF_CONSOLE_ID");
        const char *startHiddenValue = getenv("FF_CONSOLE_START_HIDDEN");
        if (!endpointValue || !tokenValue || !pidValue || strnlen(endpointValue, 128) >= 128 ||
            strnlen(tokenValue, 65) != 64 || strnlen(pidValue, 12) >= 12 ||
            (consoleIDValue && strnlen(consoleIDValue, 37) != 36)) {
            FFDiagnostic("FAILED invalid_environment"); return 2;
        }
        if (startHiddenValue && strcmp(startHiddenValue, "0") != 0 && strcmp(startHiddenValue, "1") != 0) {
            FFDiagnostic("FAILED invalid_start_hidden"); return 2;
        }
        BOOL startHidden = startHiddenValue && strcmp(startHiddenValue, "1") == 0;
        char *end = NULL;
        long parsedPID = strtol(pidValue, &end, 10);
        if (!end || *end || parsedPID <= 0 || parsedPID > INT_MAX) {
            FFDiagnostic("FAILED invalid_game_pid"); return 2;
        }
        NSString *endpoint = [NSString stringWithUTF8String:endpointValue];
        NSString *token = [NSString stringWithUTF8String:tokenValue];
        NSString *consoleID = consoleIDValue ? [NSString stringWithUTF8String:consoleIDValue] : nil;
        if (!endpoint || !token || (consoleIDValue && !consoleID)) { FFDiagnostic("FAILED invalid_utf8"); return 2; }
        [NSApplication sharedApplication];
        NSApplicationActivationPolicy launchPolicy = startHidden ? NSApplicationActivationPolicyProhibited : NSApplicationActivationPolicyRegular;
        if (![NSApp setActivationPolicy:launchPolicy]) { FFDiagnostic("FAILED launch_activation_policy"); return 2; }
        FFController = [[FFConsoleController alloc] initWithEndpoint:endpoint token:token gamePID:(pid_t)parsedPID consoleID:consoleID];
        if (!FFController) return 2;
        FFController.startHidden = startHidden;
        NSApp.delegate = FFController;
        NSMenu *mainMenu = [[NSMenu alloc] initWithTitle:@"FrostConsole"];
        NSMenuItem *appItem = [[NSMenuItem alloc] initWithTitle:@"FrostConsole" action:NULL keyEquivalent:@""];
        NSMenu *appMenu = [[NSMenu alloc] initWithTitle:@"FrostConsole"];
        NSMenuItem *show = [[NSMenuItem alloc] initWithTitle:@"Show console" action:@selector(showPanelAction:) keyEquivalent:@""];
        show.target = FFController;
        [appMenu addItem:show]; [appMenu addItem:NSMenuItem.separatorItem];
        NSMenuItem *quit = [[NSMenuItem alloc] initWithTitle:@"Quit FrostConsole" action:@selector(terminate:) keyEquivalent:@"q"];
        quit.target = NSApp; [appMenu addItem:quit];
        appItem.submenu = appMenu; [mainMenu addItem:appItem];
        NSMenuItem *editItem = [[NSMenuItem alloc] initWithTitle:@"Edit" action:NULL keyEquivalent:@""];
        NSMenu *editMenu = [[NSMenu alloc] initWithTitle:@"Edit"];
        [editMenu addItemWithTitle:@"Undo" action:@selector(undo:) keyEquivalent:@"z"];
        [editMenu addItem:NSMenuItem.separatorItem];
        [editMenu addItemWithTitle:@"Cut" action:@selector(cut:) keyEquivalent:@"x"];
        [editMenu addItemWithTitle:@"Copy" action:@selector(copy:) keyEquivalent:@"c"];
        [editMenu addItemWithTitle:@"Paste" action:@selector(paste:) keyEquivalent:@"v"];
        [editMenu addItemWithTitle:@"Select All" action:@selector(selectAll:) keyEquivalent:@"a"];
        editItem.submenu = editMenu; [mainMenu addItem:editItem]; NSApp.mainMenu = mainMenu;
        [NSApp run];
        [FFController shutdown]; FFController = nil;
    }
    return 0;
}

#endif  
