#import "DisplayLinkUSBTransportBridge.h"

#import <CommonCrypto/CommonCrypto.h>
#import <CoreFoundation/CoreFoundation.h>
#import <IOKit/IOCFPlugIn.h>
#import <IOKit/IOKitLib.h>
#import <IOKit/usb/IOUSBLib.h>
#import <IOKit/usb/USB.h>
#import <Security/Security.h>
#import <stdlib.h>

NSString * const DisplayLinkUSBTransportErrorDomain = @"za.co.codecraftsolutions.montr.displaylink.usb";

static const UInt16 DLUSBVendorDisplayLink = 0x17e9;
static const UInt16 DLUSBProductDL6950 = 0x6000;
static const UInt8 DLUSBInterfaceVideo = 0;
static const UInt8 DLUSBEndpointControlOut = 0x02;
static const UInt8 DLUSBEndpointControlIn = 0x84;

static NSError *DLUSBError(NSInteger code, NSString *message) {
    return [NSError errorWithDomain:DisplayLinkUSBTransportErrorDomain
                               code:code
                           userInfo:@{NSLocalizedDescriptionKey: message}];
}

static NSString *DLUSBReturnString(IOReturn result) {
    NSString *name = nil;
    switch (result) {
        case kIOReturnSuccess:
            name = @"success";
            break;
        case kIOReturnExclusiveAccess:
            name = @"exclusive access";
            break;
        case kIOReturnNotOpen:
            name = @"not open";
            break;
        case kIOReturnNoDevice:
            name = @"no device";
            break;
        case kIOReturnNotPermitted:
            name = @"not permitted";
            break;
        default:
            break;
    }

    if (name) {
        return [NSString stringWithFormat:@"%@ (0x%08x)", name, result];
    }
    return [NSString stringWithFormat:@"0x%08x", result];
}

static NSString *DLUSBDirectionName(UInt8 direction) {
    switch (direction) {
        case kUSBOut:
            return @"OUT";
        case kUSBIn:
            return @"IN";
        case kUSBNone:
            return @"NONE";
        default:
            return @"UNKNOWN";
    }
}

static NSString *DLUSBTransferTypeName(UInt8 transferType) {
    switch (transferType) {
        case kUSBControl:
            return @"Control";
        case kUSBIsoc:
            return @"Isochronous";
        case kUSBBulk:
            return @"Bulk";
        case kUSBInterrupt:
            return @"Interrupt";
        default:
            return @"Unknown";
    }
}

static void DLUSBAddNumber(CFMutableDictionaryRef dictionary, const char *key, int value) {
    CFStringRef keyRef = CFStringCreateWithCString(kCFAllocatorDefault, key, kCFStringEncodingUTF8);
    CFNumberRef number = CFNumberCreate(kCFAllocatorDefault, kCFNumberIntType, &value);
    CFDictionarySetValue(dictionary, keyRef, number);
    CFRelease(number);
    CFRelease(keyRef);
}

static void DLUSBWriteLE16(uint8_t *bytes, NSUInteger offset, uint16_t value) {
    uint16_t little = CFSwapInt16HostToLittle(value);
    memcpy(bytes + offset, &little, sizeof(little));
}

static void DLUSBWriteLE32(uint8_t *bytes, NSUInteger offset, uint32_t value) {
    uint32_t little = CFSwapInt32HostToLittle(value);
    memcpy(bytes + offset, &little, sizeof(little));
}

static void DLUSBWriteBE64(uint8_t *bytes, NSUInteger offset, uint64_t value) {
    uint64_t big = CFSwapInt64HostToBig(value);
    memcpy(bytes + offset, &big, sizeof(big));
}

static uint16_t DLUSBReadLE16(const uint8_t *bytes, NSUInteger offset) {
    uint16_t little = 0;
    memcpy(&little, bytes + offset, sizeof(little));
    return CFSwapInt16LittleToHost(little);
}

static uint32_t DLUSBReadLE32(const uint8_t *bytes, NSUInteger offset) {
    uint32_t little = 0;
    memcpy(&little, bytes + offset, sizeof(little));
    return CFSwapInt32LittleToHost(little);
}

static NSData *DLUSBStreamManagePayload(void) {
    const uint8_t defaultPayload[] = {
        0x00, 0x00, 0x00, 0x00,
        0x02, 0x00, 0x00, 0x00,
        0x04, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x05
    };

    NSString *mode = [NSProcessInfo processInfo].environment[@"MONTR_DL_STREAM_PAYLOAD_MODE"];
    if ([mode isEqualToString:@"zero-last"]) {
        uint8_t payload[sizeof(defaultPayload)] = {0};
        memcpy(payload, defaultPayload, sizeof(defaultPayload));
        payload[sizeof(payload) - 1] = 0x00;
        return [NSData dataWithBytes:payload length:sizeof(payload)];
    }

    if ([mode isEqualToString:@"single-type0"]) {
        const uint8_t payload[] = {
            0x00, 0x00, 0x00, 0x00,
            0x01, 0x00, 0x00, 0x00,
            0x00, 0x00, 0x00, 0x00,
            0x00, 0x00, 0x00, 0x00
        };
        return [NSData dataWithBytes:payload length:sizeof(payload)];
    }

    if ([mode isEqualToString:@"single-type1"]) {
        const uint8_t payload[] = {
            0x00, 0x00, 0x00, 0x00,
            0x01, 0x00, 0x00, 0x01,
            0x00, 0x00, 0x00, 0x00,
            0x00, 0x00, 0x00, 0x00
        };
        return [NSData dataWithBytes:payload length:sizeof(payload)];
    }

    return [NSData dataWithBytes:defaultPayload length:sizeof(defaultPayload)];
}

static NSData *DLUSBDERLength(NSUInteger length) {
    if (length < 0x80) {
        uint8_t byte = (uint8_t)length;
        return [NSData dataWithBytes:&byte length:1];
    }

    uint8_t bytes[sizeof(NSUInteger)] = {0};
    NSUInteger count = 0;
    NSUInteger value = length;
    while (value > 0) {
        bytes[sizeof(bytes) - 1 - count] = (uint8_t)(value & 0xff);
        value >>= 8;
        count++;
    }

    NSMutableData *data = [NSMutableData data];
    uint8_t first = 0x80 | (uint8_t)count;
    [data appendBytes:&first length:1];
    [data appendBytes:bytes + sizeof(bytes) - count length:count];
    return data;
}

static NSData *DLUSBDERInteger(NSData *integer) {
    const uint8_t *bytes = integer.bytes;
    NSUInteger offset = 0;
    while (offset + 1 < integer.length && bytes[offset] == 0x00 && (bytes[offset + 1] & 0x80) == 0) {
        offset++;
    }

    NSMutableData *body = [NSMutableData data];
    if (integer.length > offset && (bytes[offset] & 0x80) != 0) {
        uint8_t zero = 0;
        [body appendBytes:&zero length:1];
    }
    [body appendBytes:bytes + offset length:integer.length - offset];

    NSMutableData *data = [NSMutableData data];
    uint8_t tag = 0x02;
    [data appendBytes:&tag length:1];
    [data appendData:DLUSBDERLength(body.length)];
    [data appendData:body];
    return data;
}

static NSData *DLUSBDERRSAPublicKey(NSData *modulus, NSData *exponent) {
    NSMutableData *body = [NSMutableData data];
    [body appendData:DLUSBDERInteger(modulus)];
    [body appendData:DLUSBDERInteger(exponent)];

    NSMutableData *data = [NSMutableData data];
    uint8_t tag = 0x30;
    [data appendBytes:&tag length:1];
    [data appendData:DLUSBDERLength(body.length)];
    [data appendData:body];
    return data;
}

static BOOL DLUSBAESECBEncryptBlock(const uint8_t key[16], const uint8_t block[16], uint8_t out[16], NSError **error) {
    size_t moved = 0;
    CCCryptorStatus status = CCCrypt(
        kCCEncrypt,
        kCCAlgorithmAES,
        kCCOptionECBMode,
        key,
        kCCKeySizeAES128,
        NULL,
        block,
        16,
        out,
        16,
        &moved
    );

    if (status != kCCSuccess || moved != 16) {
        if (error) {
            *error = DLUSBError(22, [NSString stringWithFormat:@"AES-128-ECB block encrypt failed (%d).", status]);
        }
        return NO;
    }
    return YES;
}

static void DLUSBCMACDoubleSubkey(const uint8_t input[16], uint8_t output[16]) {
    uint8_t carry = 0;
    for (NSInteger index = 15; index >= 0; index--) {
        uint8_t nextCarry = (input[index] & 0x80) ? 1 : 0;
        output[index] = (uint8_t)((input[index] << 1) | carry);
        carry = nextCarry;
    }

    if (carry) {
        output[15] ^= 0x87;
    }
}

static NSData *DLUSBAESCMAC(const uint8_t key[16], NSData *message, NSError **error) {
    uint8_t zero[16] = {0};
    uint8_t l[16] = {0};
    if (!DLUSBAESECBEncryptBlock(key, zero, l, error)) {
        return nil;
    }

    uint8_t k1[16] = {0};
    uint8_t k2[16] = {0};
    DLUSBCMACDoubleSubkey(l, k1);
    DLUSBCMACDoubleSubkey(k1, k2);

    const uint8_t *messageBytes = message.bytes;
    BOOL completeLastBlock = message.length > 0 && message.length % 16 == 0;
    NSUInteger blockCount = completeLastBlock ? message.length / 16 : (message.length / 16) + 1;
    if (blockCount == 0) {
        blockCount = 1;
    }

    uint8_t last[16] = {0};
    NSUInteger lastOffset = (blockCount - 1) * 16;
    if (completeLastBlock) {
        memcpy(last, messageBytes + lastOffset, 16);
        for (NSUInteger index = 0; index < 16; index++) {
            last[index] ^= k1[index];
        }
    } else {
        NSUInteger remaining = message.length - lastOffset;
        if (remaining > 0) {
            memcpy(last, messageBytes + lastOffset, remaining);
        }
        last[remaining] = 0x80;
        for (NSUInteger index = 0; index < 16; index++) {
            last[index] ^= k2[index];
        }
    }

    uint8_t x[16] = {0};
    for (NSUInteger block = 0; block + 1 < blockCount; block++) {
        uint8_t y[16] = {0};
        for (NSUInteger index = 0; index < 16; index++) {
            y[index] = x[index] ^ messageBytes[(block * 16) + index];
        }
        if (!DLUSBAESECBEncryptBlock(key, y, x, error)) {
            return nil;
        }
    }

    uint8_t y[16] = {0};
    uint8_t tag[16] = {0};
    for (NSUInteger index = 0; index < 16; index++) {
        y[index] = x[index] ^ last[index];
    }
    if (!DLUSBAESECBEncryptBlock(key, y, tag, error)) {
        return nil;
    }

    return [NSData dataWithBytes:tag length:sizeof(tag)];
}

static uint16_t DLUSBControlPlaneAuxForID(uint16_t messageID, NSUInteger bodyLength) {
    switch (messageID) {
        case 0x14:
            return 0x000a;
        case 0x15:
            return 0x0009;
        case 0x16:
            return 0x0008;
        case 0x19:
            return 0x0005;
        case 0x1f:
            return 0x000f;
        case 0x22:
            return 0x000c;
        case 0x26:
            return 0x0008;
        case 0x2a:
            return 0x0004;
        case 0x32:
            return 0x000c;
        case 0x48:
            return 0x0006;
        case 0x9a:
            return 0x0004;
        default:
            return (uint16_t)(bodyLength / 4);
    }
}

static NSData *DLUSBEncryptControlPlaneContent(const uint8_t key[16],
                                               const uint8_t riv[8],
                                               uint32_t wireSequence,
                                               NSData *content,
                                               NSError **error) {
    NSMutableData *ciphertext = [NSMutableData dataWithLength:content.length];
    const uint8_t *plainBytes = content.bytes;
    uint8_t *cipherBytes = ciphertext.mutableBytes;

    for (NSUInteger offset = 0; offset < content.length; offset += 16) {
        uint8_t iv[16] = {0};
        uint8_t stream[16] = {0};
        memcpy(iv, riv, 8);
        uint32_t blockSequence = wireSequence + (uint32_t)(offset / 16);
        uint32_t bigBlockSequence = CFSwapInt32HostToBig(blockSequence);
        memcpy(iv + 12, &bigBlockSequence, sizeof(bigBlockSequence));
        if (!DLUSBAESECBEncryptBlock(key, iv, stream, error)) {
            return nil;
        }

        NSUInteger chunkLength = MIN((NSUInteger)16, content.length - offset);
        for (NSUInteger index = 0; index < chunkLength; index++) {
            cipherBytes[offset + index] = plainBytes[offset + index] ^ stream[index];
        }
    }

    return ciphertext;
}

static NSData *DLUSBDL3CMAC(const uint8_t key[16],
                            const uint8_t riv[8],
                            uint32_t wireSequence,
                            NSData *ciphertext,
                            NSError **error) {
    NSMutableData *message = [NSMutableData dataWithLength:16 + ciphertext.length];
    uint8_t *messageBytes = message.mutableBytes;
    memcpy(messageBytes, riv, 8);
    messageBytes[0] ^= 0x80;
    DLUSBWriteBE64(messageBytes, 8, wireSequence);
    memcpy(messageBytes + 16, ciphertext.bytes, ciphertext.length);
    return DLUSBAESCMAC(key, message, error);
}

static NSData *DLUSBMakeInteractiveControlPlaneFrame(const uint8_t key[16],
                                                    const uint8_t riv[8],
                                                    uint32_t wireSequence,
                                                    NSData *content,
                                                    NSError **error) {
    if (content.length < 2 || content.length % 16 != 0) {
        if (error) {
            *error = DLUSBError(29, @"Control-plane content must be DWORD-aligned and include an inner message id.");
        }
        return nil;
    }

    NSData *ciphertext = DLUSBEncryptControlPlaneContent(key, riv, wireSequence, content, error);
    if (!ciphertext) {
        return nil;
    }

    NSData *tag = DLUSBDL3CMAC(key, riv, wireSequence, ciphertext, error);
    if (!tag) {
        return nil;
    }

    NSMutableData *body = [NSMutableData dataWithData:ciphertext];
    [body appendData:tag];

    const uint8_t *contentBytes = content.bytes;
    uint16_t messageID = DLUSBReadLE16(contentBytes, 0);
    return [DisplayLinkUSBTransportBridge makeDL3FrameWithType:0x04
                                                         subID:0x24
                                              subLengthDWORDs:DLUSBControlPlaneAuxForID(messageID, body.length)
                                                      sequence:wireSequence
                                                          body:body
                                                         error:error];
}

@class DLUSBAsyncBulkInReader;

@interface DLUSBAsyncBulkInSlot : NSObject

@property (nonatomic, weak) DLUSBAsyncBulkInReader *reader;
@property (nonatomic, strong) NSMutableData *buffer;

@end

@implementation DLUSBAsyncBulkInSlot
@end

@interface DLUSBAsyncBulkInReader : NSObject

- (nullable instancetype)initWithInterface:(IOUSBInterfaceInterface190 **)interface
                                   pipeRef:(UInt8)pipeRef
                                     depth:(NSUInteger)depth
                              bufferLength:(UInt32)bufferLength
                                     error:(NSError **)error;
- (BOOL)startWithTimeoutMS:(UInt32)timeoutMS error:(NSError **)error;
- (NSArray<NSData *> *)drainCollectedFramesForMilliseconds:(NSUInteger)milliseconds;
- (void)stop;
- (void)asyncReadCompletedForSlot:(DLUSBAsyncBulkInSlot *)slot
                            result:(IOReturn)result
                         bytesRead:(UInt32)bytesRead;

@end

static void DLUSBAsyncBulkInCallback(void *refcon, IOReturn result, void *arg0) {
    DLUSBAsyncBulkInSlot *slot = (__bridge DLUSBAsyncBulkInSlot *)refcon;
    UInt32 bytesRead = (UInt32)(uintptr_t)arg0;
    [slot.reader asyncReadCompletedForSlot:slot result:result bytesRead:bytesRead];
}

@implementation DLUSBAsyncBulkInReader {
    IOUSBInterfaceInterface190 **_interface;
    UInt8 _pipeRef;
    UInt32 _bufferLength;
    UInt32 _timeoutMS;
    CFRunLoopRef _runLoop;
    CFRunLoopSourceRef _eventSource;
    NSMutableArray<DLUSBAsyncBulkInSlot *> *_slots;
    NSMutableArray<NSData *> *_frames;
    BOOL _stopped;
}

- (nullable instancetype)initWithInterface:(IOUSBInterfaceInterface190 **)interface
                                   pipeRef:(UInt8)pipeRef
                                     depth:(NSUInteger)depth
                              bufferLength:(UInt32)bufferLength
                                     error:(NSError **)error {
    self = [super init];
    if (!self) {
        return nil;
    }

    _interface = interface;
    _pipeRef = pipeRef;
    _bufferLength = bufferLength;
    _slots = [NSMutableArray arrayWithCapacity:depth];
    _frames = [NSMutableArray array];

    IOReturn result = (*_interface)->CreateInterfaceAsyncEventSource(_interface, &_eventSource);
    if (result != kIOReturnSuccess || !_eventSource) {
        if (error) {
            *error = DLUSBError(35, [NSString stringWithFormat:@"Could not create DL-6950 async EP84 event source (%@).", DLUSBReturnString(result)]);
        }
        return nil;
    }

    _runLoop = CFRunLoopGetCurrent();
    CFRetain(_runLoop);
    CFRunLoopAddSource(_runLoop, _eventSource, kCFRunLoopDefaultMode);

    for (NSUInteger index = 0; index < depth; index++) {
        DLUSBAsyncBulkInSlot *slot = [[DLUSBAsyncBulkInSlot alloc] init];
        slot.reader = self;
        slot.buffer = [NSMutableData dataWithLength:bufferLength];
        [_slots addObject:slot];
    }

    return self;
}

- (void)dealloc {
    [self stop];
}

- (BOOL)startWithTimeoutMS:(UInt32)timeoutMS error:(NSError **)error {
    _timeoutMS = timeoutMS;
    _stopped = NO;

    for (DLUSBAsyncBulkInSlot *slot in _slots) {
        if (![self submitSlot:slot error:error]) {
            [self stop];
            return NO;
        }
    }
    return YES;
}

- (BOOL)submitSlot:(DLUSBAsyncBulkInSlot *)slot error:(NSError **)error {
    if (_stopped) {
        return NO;
    }

    slot.buffer.length = _bufferLength;
    IOReturn result = (*_interface)->ReadPipeAsyncTO(
        _interface,
        _pipeRef,
        slot.buffer.mutableBytes,
        _bufferLength,
        _timeoutMS,
        _timeoutMS,
        DLUSBAsyncBulkInCallback,
        (__bridge void *)slot
    );

    if (result != kIOReturnSuccess) {
        if (error) {
            *error = DLUSBError(36, [NSString stringWithFormat:@"Could not queue async EP84 read (%@).", DLUSBReturnString(result)]);
        }
        return NO;
    }
    return YES;
}

- (NSArray<NSData *> *)drainCollectedFramesForMilliseconds:(NSUInteger)milliseconds {
    CFAbsoluteTime deadline = CFAbsoluteTimeGetCurrent() + ((CFAbsoluteTime)milliseconds / 1000.0);
    while (CFAbsoluteTimeGetCurrent() < deadline) {
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.005, true);
    }

    NSArray<NSData *> *frames = [_frames copy];
    [_frames removeAllObjects];
    return frames;
}

- (void)stop {
    if (_stopped) {
        return;
    }

    _stopped = YES;

    if (_interface) {
        (*_interface)->AbortPipe(_interface, _pipeRef);
    }

    if (_runLoop) {
        for (NSUInteger index = 0; index < 8; index++) {
            CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.002, true);
        }
    }

    if (_eventSource && _runLoop) {
        CFRunLoopRemoveSource(_runLoop, _eventSource, kCFRunLoopDefaultMode);
    }
    if (_eventSource) {
        CFRelease(_eventSource);
        _eventSource = NULL;
    }
    if (_runLoop) {
        CFRelease(_runLoop);
        _runLoop = NULL;
    }
}

- (void)asyncReadCompletedForSlot:(DLUSBAsyncBulkInSlot *)slot
                            result:(IOReturn)result
                         bytesRead:(UInt32)bytesRead {
    if (!_stopped && result == kIOReturnSuccess && bytesRead > 0) {
        NSUInteger length = MIN((NSUInteger)bytesRead, slot.buffer.length);
        [_frames addObject:[NSData dataWithBytes:slot.buffer.bytes length:length]];
    }

    if (_stopped || result == kIOReturnNoDevice || result == kIOReturnAborted) {
        return;
    }

    NSError *ignoredError = nil;
    [self submitSlot:slot error:&ignoredError];
}

@end

@class DLUSBAsyncBulkOutWriter;

@interface DLUSBAsyncBulkOutSlot : NSObject

@property (nonatomic, weak) DLUSBAsyncBulkOutWriter *writer;
@property (nonatomic, strong) NSMutableData *buffer;
@property (nonatomic, assign) BOOL inFlight;
@property (nonatomic, assign) IOReturn result;
@property (nonatomic, assign) UInt32 bytesWritten;

@end

@implementation DLUSBAsyncBulkOutSlot
@end

@interface DLUSBAsyncBulkOutWriter : NSObject

- (instancetype)initWithInterface:(IOUSBInterfaceInterface190 **)interface
                          pipeRef:(UInt8)pipeRef
                            depth:(NSUInteger)depth;
- (BOOL)sendData:(NSData *)data timeoutMS:(UInt32)timeoutMS error:(NSError **)error;
- (BOOL)flushForMilliseconds:(NSUInteger)milliseconds error:(NSError **)error;
- (void)stop;
- (void)asyncWriteCompletedForSlot:(DLUSBAsyncBulkOutSlot *)slot
                             result:(IOReturn)result
                       bytesWritten:(UInt32)bytesWritten;

@end

static void DLUSBAsyncBulkOutCallback(void *refcon, IOReturn result, void *arg0) {
    DLUSBAsyncBulkOutSlot *slot = (__bridge DLUSBAsyncBulkOutSlot *)refcon;
    UInt32 bytesWritten = (UInt32)(uintptr_t)arg0;
    [slot.writer asyncWriteCompletedForSlot:slot result:result bytesWritten:bytesWritten];
}

@implementation DLUSBAsyncBulkOutWriter {
    IOUSBInterfaceInterface190 **_interface;
    UInt8 _pipeRef;
    NSMutableArray<DLUSBAsyncBulkOutSlot *> *_slots;
    NSUInteger _cursor;
    BOOL _stopped;
}

- (instancetype)initWithInterface:(IOUSBInterfaceInterface190 **)interface
                          pipeRef:(UInt8)pipeRef
                            depth:(NSUInteger)depth {
    self = [super init];
    if (self) {
        _interface = interface;
        _pipeRef = pipeRef;
        _slots = [NSMutableArray arrayWithCapacity:depth];
        for (NSUInteger index = 0; index < depth; index++) {
            DLUSBAsyncBulkOutSlot *slot = [[DLUSBAsyncBulkOutSlot alloc] init];
            slot.writer = self;
            slot.buffer = [NSMutableData data];
            [_slots addObject:slot];
        }
    }
    return self;
}

- (void)dealloc {
    [self stop];
}

- (BOOL)sendData:(NSData *)data timeoutMS:(UInt32)timeoutMS error:(NSError **)error {
    if (_stopped || _slots.count == 0) {
        if (error) {
            *error = DLUSBError(37, @"Async EP02 writer is stopped.");
        }
        return NO;
    }

    DLUSBAsyncBulkOutSlot *slot = _slots[_cursor];
    if (slot.inFlight) {
        if (![self flushSlot:slot forMilliseconds:timeoutMS error:error]) {
            return NO;
        }
    }

    slot.buffer.length = data.length;
    memcpy(slot.buffer.mutableBytes, data.bytes, data.length);
    slot.result = kIOReturnSuccess;
    slot.bytesWritten = 0;
    slot.inFlight = YES;

    IOReturn result = (*_interface)->WritePipeAsyncTO(
        _interface,
        _pipeRef,
        slot.buffer.mutableBytes,
        (UInt32)data.length,
        timeoutMS,
        timeoutMS,
        DLUSBAsyncBulkOutCallback,
        (__bridge void *)slot
    );

    if (result != kIOReturnSuccess) {
        slot.inFlight = NO;
        if (error) {
            *error = DLUSBError(38, [NSString stringWithFormat:@"Could not queue async EP02 write (%@).", DLUSBReturnString(result)]);
        }
        return NO;
    }

    _cursor = (_cursor + 1) % _slots.count;
    return YES;
}

- (BOOL)flushSlot:(DLUSBAsyncBulkOutSlot *)slot forMilliseconds:(NSUInteger)milliseconds error:(NSError **)error {
    CFAbsoluteTime deadline = CFAbsoluteTimeGetCurrent() + ((CFAbsoluteTime)milliseconds / 1000.0);
    while (slot.inFlight && CFAbsoluteTimeGetCurrent() < deadline) {
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.005, true);
    }

    if (slot.inFlight) {
        if (error) {
            *error = DLUSBError(39, @"Timed out waiting for async EP02 write completion.");
        }
        return NO;
    }

    if (slot.result != kIOReturnSuccess) {
        if (error) {
            *error = DLUSBError(40, [NSString stringWithFormat:@"Async EP02 write failed (%@).", DLUSBReturnString(slot.result)]);
        }
        return NO;
    }

    return YES;
}

- (BOOL)flushForMilliseconds:(NSUInteger)milliseconds error:(NSError **)error {
    BOOL ok = YES;
    for (DLUSBAsyncBulkOutSlot *slot in _slots) {
        NSError *slotError = nil;
        if (![self flushSlot:slot forMilliseconds:milliseconds error:&slotError]) {
            ok = NO;
            if (error && !*error) {
                *error = slotError;
            }
        }
    }
    return ok;
}

- (void)stop {
    if (_stopped) {
        return;
    }

    _stopped = YES;
    BOOL hasInFlightTransfer = NO;
    for (DLUSBAsyncBulkOutSlot *slot in _slots) {
        if (slot.inFlight) {
            hasInFlightTransfer = YES;
            break;
        }
    }

    if (_interface && hasInFlightTransfer) {
        (*_interface)->AbortPipe(_interface, _pipeRef);
    }
}

- (void)asyncWriteCompletedForSlot:(DLUSBAsyncBulkOutSlot *)slot
                             result:(IOReturn)result
                       bytesWritten:(UInt32)bytesWritten {
    slot.result = result;
    slot.bytesWritten = bytesWritten;
    slot.inFlight = NO;
}

@end

static BOOL DLUSBDeriveDKey(const uint8_t km[16],
                            const uint8_t rn[8],
                            const uint8_t rtx[8],
                            const uint8_t rrx[8],
                            uint8_t counter,
                            uint8_t out[16],
                            NSError **error) {
    uint8_t iv[16] = {0};
    memcpy(iv, rtx, 8);
    memcpy(iv + 8, rrx, 8);
    iv[15] ^= counter;

    uint8_t key[16] = {0};
    memcpy(key, km, 16);
    for (NSUInteger index = 0; index < 8; index++) {
        key[8 + index] ^= rn[index];
    }

    return DLUSBAESECBEncryptBlock(key, iv, out, error);
}

static NSData *DLUSBHMACSHA256(const uint8_t *key, size_t keyLength, const uint8_t *data, size_t dataLength) {
    NSMutableData *digest = [NSMutableData dataWithLength:CC_SHA256_DIGEST_LENGTH];
    CCHmac(kCCHmacAlgSHA256, key, keyLength, data, dataLength, digest.mutableBytes);
    return digest;
}

static BOOL DLUSBHDCPDeriveKD(const uint8_t km[16],
                              const uint8_t rtx[8],
                              const uint8_t rrx[8],
                              uint8_t kd[32],
                              NSError **error) {
    uint8_t zeroRN[8] = {0};
    if (!DLUSBDeriveDKey(km, zeroRN, rtx, rrx, 0, kd, error)) {
        return NO;
    }
    if (!DLUSBDeriveDKey(km, zeroRN, rtx, rrx, 1, kd + 16, error)) {
        return NO;
    }
    return YES;
}

static NSData *DLUSBHDCPComputeH(const uint8_t kd[32], const uint8_t rtx[8], BOOL repeater) {
    uint8_t message[8] = {0};
    memcpy(message, rtx, 8);
    message[7] ^= repeater ? 1 : 0;
    return DLUSBHMACSHA256(kd, 32, message, sizeof(message));
}

static NSData *DLUSBHDCPComputeL(const uint8_t kd[32], const uint8_t rrx[8], const uint8_t rn[8]) {
    uint8_t key[32] = {0};
    memcpy(key, kd, 32);
    for (NSUInteger index = 0; index < 8; index++) {
        key[24 + index] ^= rrx[index];
    }
    return DLUSBHMACSHA256(key, 32, rn, 8);
}

static BOOL DLUSBHDCPComputeEks(const uint8_t km[16],
                                const uint8_t rtx[8],
                                const uint8_t rrx[8],
                                const uint8_t rn[8],
                                const uint8_t ks[16],
                                uint8_t edkey[16],
                                NSError **error) {
    uint8_t mask[16] = {0};
    if (!DLUSBDeriveDKey(km, rn, rtx, rrx, 2, mask, error)) {
        return NO;
    }

    for (NSUInteger index = 0; index < 8; index++) {
        mask[8 + index] ^= rrx[index];
    }

    for (NSUInteger index = 0; index < 16; index++) {
        edkey[index] = ks[index] ^ mask[index];
    }
    return YES;
}

static io_service_t DLUSBCopyDeviceService(NSError **error) {
    CFMutableDictionaryRef matching = IOServiceMatching("IOUSBHostDevice");
    if (!matching) {
        if (error) {
            *error = DLUSBError(1, @"Could not create a USB matching dictionary.");
        }
        return IO_OBJECT_NULL;
    }

    DLUSBAddNumber(matching, "idVendor", DLUSBVendorDisplayLink);
    DLUSBAddNumber(matching, "idProduct", DLUSBProductDL6950);

    io_iterator_t iterator = IO_OBJECT_NULL;
    IOReturn result = IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator);
    if (result != kIOReturnSuccess) {
        if (error) {
            *error = DLUSBError(2, [NSString stringWithFormat:@"Could not enumerate USB devices (%@).", DLUSBReturnString(result)]);
        }
        return IO_OBJECT_NULL;
    }

    io_service_t service = IOIteratorNext(iterator);
    IOObjectRelease(iterator);

    if (!service && error) {
        *error = DLUSBError(3, @"Cudy DL-6950 USB device is not connected.");
    }

    return service;
}

static IOUSBDeviceInterface197 **DLUSBCreateDeviceInterface(io_service_t service, NSError **error) {
    IOCFPlugInInterface **plugin = NULL;
    SInt32 score = 0;
    IOReturn result = IOCreatePlugInInterfaceForService(
        service,
        kIOUSBDeviceUserClientTypeID,
        kIOCFPlugInInterfaceID,
        &plugin,
        &score
    );
    if (result != kIOReturnSuccess || !plugin) {
        if (error) {
            *error = DLUSBError(4, [NSString stringWithFormat:@"Could not create the USB device plugin (%@).", DLUSBReturnString(result)]);
        }
        return NULL;
    }

    IOUSBDeviceInterface197 **device = NULL;
    HRESULT queryResult = (*plugin)->QueryInterface(
        plugin,
        CFUUIDGetUUIDBytes(kIOUSBDeviceInterfaceID197),
        (LPVOID *)&device
    );
    (*plugin)->Release(plugin);

    if (queryResult || !device) {
        if (error) {
            *error = DLUSBError(5, [NSString stringWithFormat:@"Could not open the USB device interface (0x%08x).", (unsigned int)queryResult]);
        }
        return NULL;
    }

    return device;
}

static IOUSBInterfaceInterface190 **DLUSBCreateVideoInterface(IOUSBDeviceInterface197 **device, NSError **error) {
    IOUSBFindInterfaceRequest request;
    request.bInterfaceClass = kIOUSBFindInterfaceDontCare;
    request.bInterfaceSubClass = kIOUSBFindInterfaceDontCare;
    request.bInterfaceProtocol = kIOUSBFindInterfaceDontCare;
    request.bAlternateSetting = kIOUSBFindInterfaceDontCare;

    io_iterator_t iterator = IO_OBJECT_NULL;
    IOReturn result = (*device)->CreateInterfaceIterator(device, &request, &iterator);
    if (result != kIOReturnSuccess) {
        if (error) {
            *error = DLUSBError(6, [NSString stringWithFormat:@"Could not enumerate USB interfaces (%@).", DLUSBReturnString(result)]);
        }
        return NULL;
    }

    IOUSBInterfaceInterface190 **videoInterface = NULL;
    io_service_t interfaceService = IOIteratorNext(iterator);
    while (interfaceService != IO_OBJECT_NULL) {
        IOCFPlugInInterface **plugin = NULL;
        SInt32 score = 0;
        result = IOCreatePlugInInterfaceForService(
            interfaceService,
            kIOUSBInterfaceUserClientTypeID,
            kIOCFPlugInInterfaceID,
            &plugin,
            &score
        );

        if (result == kIOReturnSuccess && plugin) {
            IOUSBInterfaceInterface190 **candidate = NULL;
            HRESULT queryResult = (*plugin)->QueryInterface(
                plugin,
                CFUUIDGetUUIDBytes(kIOUSBInterfaceInterfaceID190),
                (LPVOID *)&candidate
            );
            (*plugin)->Release(plugin);

            if (!queryResult && candidate) {
                UInt8 interfaceNumber = 0;
                UInt8 interfaceClass = 0;
                (*candidate)->GetInterfaceNumber(candidate, &interfaceNumber);
                (*candidate)->GetInterfaceClass(candidate, &interfaceClass);

                if (interfaceNumber == DLUSBInterfaceVideo && interfaceClass == 0xff) {
                    videoInterface = candidate;
                    IOObjectRelease(interfaceService);
                    break;
                }

                (*candidate)->Release(candidate);
            }
        }

        IOObjectRelease(interfaceService);
        interfaceService = IOIteratorNext(iterator);
    }

    IOObjectRelease(iterator);

    if (!videoInterface && error) {
        *error = DLUSBError(7, @"Could not find the DL-6950 vendor video interface.");
    }

    return videoInterface;
}

@implementation DisplayLinkUSBPipeDescriptor

- (instancetype)initWithPipeRef:(NSInteger)pipeRef
                endpointAddress:(NSInteger)endpointAddress
                      direction:(NSString *)direction
                   transferType:(NSString *)transferType
                  maxPacketSize:(NSInteger)maxPacketSize
                       interval:(NSInteger)interval {
    self = [super init];
    if (self) {
        _pipeRef = pipeRef;
        _endpointAddress = endpointAddress;
        _direction = [direction copy];
        _transferType = [transferType copy];
        _maxPacketSize = maxPacketSize;
        _interval = interval;
    }
    return self;
}

@end

@implementation DisplayLinkUSBTransportProbe

- (instancetype)initWithVendorID:(NSInteger)vendorID
                       productID:(NSInteger)productID
                   releaseNumber:(NSInteger)releaseNumber
                 interfaceNumber:(NSInteger)interfaceNumber
                  interfaceClass:(NSInteger)interfaceClass
               interfaceSubClass:(NSInteger)interfaceSubClass
               interfaceProtocol:(NSInteger)interfaceProtocol
          videoInterfaceOpenable:(BOOL)videoInterfaceOpenable
                           pipes:(NSArray<DisplayLinkUSBPipeDescriptor *> *)pipes
                         summary:(NSString *)summary {
    self = [super init];
    if (self) {
        _vendorID = vendorID;
        _productID = productID;
        _releaseNumber = releaseNumber;
        _interfaceNumber = interfaceNumber;
        _interfaceClass = interfaceClass;
        _interfaceSubClass = interfaceSubClass;
        _interfaceProtocol = interfaceProtocol;
        _videoInterfaceOpenable = videoInterfaceOpenable;
        _pipes = [pipes copy];
        _summary = [summary copy];
    }
    return self;
}

@end

@interface DisplayLinkUSBVideoInterfaceSession ()

@property (nonatomic, copy, readwrite) NSArray<DisplayLinkUSBPipeDescriptor *> *pipes;
@property (nonatomic, copy, readwrite) NSString *endpointSummary;

- (DisplayLinkUSBTransportProbe *)makeProbeResult;
- (void)closeVideoInterface;
- (BOOL)openVideoInterfaceWithError:(NSError **)error;
- (BOOL)runControlPreambleWithError:(NSError **)error;
- (BOOL)runStringDescriptorPairWithError:(NSError **)error;
- (nullable NSData *)makeHDCPAkeFrameWithMessageID:(UInt8)messageID
                                           subSize:(UInt16)subSize
                                  subLengthDWORDs:(UInt16)subLengthDWORDs
                                     hdcpSequence:(UInt32)hdcpSequence
                                           payload:(NSData *)payload
                                             error:(NSError **)error;
- (nullable NSData *)readHDCPResponseWithExpectedMessageID:(UInt8)expectedMessageID
                                                 timeoutMS:(NSInteger)timeoutMS
                                                     error:(NSError **)error;
- (nullable NSData *)readHDCPResponseWithExpectedMessageID:(UInt8)expectedMessageID
                                                 timeoutMS:(NSInteger)timeoutMS
                                           collectedFrames:(nullable NSMutableArray<NSData *> *)frames
                                                     error:(NSError **)error;
- (void)waitForControlAckIntoFrames:(NSMutableArray<NSData *> *)frames timeoutMS:(NSInteger)timeoutMS;
- (BOOL)isControlAckFrame:(NSData *)frame;
- (BOOL)shouldPaceHDCPAcks;
- (nullable NSData *)encryptHDCPMasterKey:(NSData *)masterKey
                           withCertFrame:(NSData *)certFrame
                                    error:(NSError **)error;
- (nullable NSData *)deviceRequestWithType:(UInt8)requestType
                                  request:(UInt8)request
                                     value:(UInt16)value
                                     index:(UInt16)index
                                    length:(UInt16)length
                                 timeoutMS:(UInt32)timeoutMS
                                     error:(NSError **)error;
- (BOOL)clearStallForEndpoint:(NSInteger)endpointAddress error:(NSError **)error;

@end

@implementation DisplayLinkUSBVideoInterfaceSession {
    IOUSBDeviceInterface197 **_device;
    IOUSBInterfaceInterface190 **_interface;
    NSMutableDictionary<NSNumber *, NSNumber *> *_endpointToPipe;
    NSMutableArray<NSData *> *_pendingControlFrames;
    BOOL _deviceOpen;
    BOOL _isClosed;
}

+ (nullable instancetype)openDL6950WithError:(NSError **)error {
    io_service_t service = DLUSBCopyDeviceService(error);
    if (!service) {
        return nil;
    }

    IOUSBDeviceInterface197 **device = DLUSBCreateDeviceInterface(service, error);
    IOObjectRelease(service);
    if (!device) {
        return nil;
    }

    BOOL deviceOpen = NO;

    IOUSBInterfaceInterface190 **videoInterface = DLUSBCreateVideoInterface(device, error);
    if (!videoInterface) {
        if (deviceOpen) {
            (*device)->USBDeviceClose(device);
        }
        (*device)->Release(device);
        return nil;
    }

    IOReturn result = (*videoInterface)->USBInterfaceOpen(videoInterface);
    if (result != kIOReturnSuccess) {
        result = (*videoInterface)->USBInterfaceOpenSeize(videoInterface);
    }

    if (result != kIOReturnSuccess) {
        if (error) {
            *error = DLUSBError(
                8,
                [NSString stringWithFormat:@"Could not claim the DL-6950 video interface without opening the whole USB device first (%@).", DLUSBReturnString(result)]
            );
        }
        (*videoInterface)->Release(videoInterface);
        if (deviceOpen) {
            (*device)->USBDeviceClose(device);
        }
        (*device)->Release(device);
        return nil;
    }

    DisplayLinkUSBVideoInterfaceSession *session = [[self alloc] initWithDevice:device
                                                                      interface:videoInterface
                                                                     deviceOpen:deviceOpen];
    return session;
}

- (instancetype)initWithDevice:(IOUSBDeviceInterface197 **)device
                     interface:(IOUSBInterfaceInterface190 **)videoInterface
                    deviceOpen:(BOOL)deviceOpen {
    self = [super init];
    if (self) {
        _device = device;
        _interface = videoInterface;
        _deviceOpen = deviceOpen;
        _endpointToPipe = [NSMutableDictionary dictionary];
        _pendingControlFrames = [NSMutableArray array];
        _isClosed = NO;
        [self refreshPipeMap];
    }
    return self;
}

- (void)dealloc {
    [self close];
}

- (void)close {
    if (_isClosed) {
        return;
    }

    [self closeVideoInterface];

    if (_device) {
        if (_deviceOpen) {
            (*_device)->USBDeviceClose(_device);
            _deviceOpen = NO;
        }
        (*_device)->Release(_device);
        _device = NULL;
    }

    _isClosed = YES;
}

- (BOOL)writeData:(NSData *)data
       toEndpoint:(NSInteger)endpointAddress
        timeoutMS:(NSInteger)timeoutMS
            error:(NSError **)error {
    NSNumber *pipeNumber = _endpointToPipe[@(endpointAddress)];
    if (!pipeNumber) {
        if (error) {
            *error = DLUSBError(9, [NSString stringWithFormat:@"Endpoint 0x%02lx is not open for writing.", (long)endpointAddress]);
        }
        return NO;
    }

    IOReturn result = (*_interface)->WritePipeTO(
        _interface,
        (UInt8)pipeNumber.integerValue,
        (void *)data.bytes,
        (UInt32)data.length,
        (UInt32)timeoutMS,
        (UInt32)timeoutMS
    );

    if (result != kIOReturnSuccess) {
        if (error) {
            *error = DLUSBError(10, [NSString stringWithFormat:@"USB write to endpoint 0x%02lx failed (%@).", (long)endpointAddress, DLUSBReturnString(result)]);
        }
        return NO;
    }

    return YES;
}

- (nullable NSData *)readFromEndpoint:(NSInteger)endpointAddress
                            maxLength:(NSInteger)maxLength
                            timeoutMS:(NSInteger)timeoutMS
                                error:(NSError **)error {
    NSNumber *pipeNumber = _endpointToPipe[@(endpointAddress)];
    if (!pipeNumber) {
        if (error) {
            *error = DLUSBError(11, [NSString stringWithFormat:@"Endpoint 0x%02lx is not open for reading.", (long)endpointAddress]);
        }
        return nil;
    }

    NSMutableData *buffer = [NSMutableData dataWithLength:maxLength];
    UInt32 size = (UInt32)maxLength;
    IOReturn result = (*_interface)->ReadPipeTO(
        _interface,
        (UInt8)pipeNumber.integerValue,
        buffer.mutableBytes,
        &size,
        (UInt32)timeoutMS,
        (UInt32)timeoutMS
    );

    if (result != kIOReturnSuccess) {
        if (error) {
            *error = DLUSBError(12, [NSString stringWithFormat:@"USB read from endpoint 0x%02lx failed (%@).", (long)endpointAddress, DLUSBReturnString(result)]);
        }
        return nil;
    }

    buffer.length = size;
    return buffer;
}

- (nullable NSData *)runPlaintextInitProbeWithError:(NSError **)error {
    if (![self runControlPreambleWithError:error]) {
        return nil;
    }

    [self closeVideoInterface];
    if (![self openVideoInterfaceWithError:error]) {
        return nil;
    }

    NSData *empty = [NSData data];
    NSData *init0 = [DisplayLinkUSBTransportBridge makeDL3FrameWithType:0x01 subID:0x00 subLengthDWORDs:0 sequence:0 body:empty error:error];
    if (!init0) {
        return nil;
    }

    const uint8_t init25BodyBytes[] = {
        0x05, 0x00, 0x08, 0x00,
        0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00
    };
    NSData *init25Body = [NSData dataWithBytes:init25BodyBytes length:sizeof(init25BodyBytes)];
    NSData *init25 = [DisplayLinkUSBTransportBridge makeDL3FrameWithType:0x02 subID:0x25 subLengthDWORDs:0 sequence:0 body:init25Body error:error];
    if (!init25) {
        return nil;
    }

    const uint8_t init4BodyBytes[] = {
        0x04, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00
    };
    NSData *init4Body = [NSData dataWithBytes:init4BodyBytes length:sizeof(init4BodyBytes)];
    NSData *init4 = [DisplayLinkUSBTransportBridge makeDL3FrameWithType:0x02 subID:0x04 subLengthDWORDs:0 sequence:0 body:init4Body error:error];
    if (!init4) {
        return nil;
    }

    NSMutableData *init4AndProbe = [init4 mutableCopy];
    uint8_t probe[32] = {0};
    probe[0] = 0x14;
    probe[2] = 0x76;
    NSData *probeBody = [NSData dataWithBytes:probe length:sizeof(probe)];
    NSData *probeFrame = [DisplayLinkUSBTransportBridge makeDL3FrameWithType:0x04 subID:0x04 subLengthDWORDs:0x0a sequence:0 body:probeBody error:error];
    if (!probeFrame) {
        return nil;
    }
    [init4AndProbe appendData:probeFrame];

    if (![self writeData:init0 toEndpoint:DLUSBEndpointControlOut timeoutMS:200 error:error]) {
        return nil;
    }
    if (![self writeData:init25 toEndpoint:DLUSBEndpointControlOut timeoutMS:200 error:error]) {
        return nil;
    }
    if (![self runStringDescriptorPairWithError:error]) {
        return nil;
    }
    if (![self writeData:init4AndProbe toEndpoint:DLUSBEndpointControlOut timeoutMS:200 error:error]) {
        return nil;
    }

    return [self readFromEndpoint:DLUSBEndpointControlIn maxLength:8192 timeoutMS:1500 error:error];
}

- (nullable NSArray<NSData *> *)runHDCPAkeStartProbeWithError:(NSError **)error {
    return [self runHDCPAkeStartProbeWithCPRivXorMask:0x00
                                  useAsyncControlPipe:YES
                                pipelineControlWrites:YES
                                                error:error];
}

- (nullable NSArray<NSData *> *)runHDCPAkeStartProbeWithCPRivXorMask:(uint8_t)cpRivXorMask
                                                               error:(NSError **)error {
    return [self runHDCPAkeStartProbeWithCPRivXorMask:cpRivXorMask useAsyncControlPipe:NO error:error];
}

- (nullable NSArray<NSData *> *)runHDCPAkeStartProbeWithCPRivXorMask:(uint8_t)cpRivXorMask
                                                 useAsyncControlPipe:(BOOL)useAsyncControlPipe
                                                               error:(NSError **)error {
    return [self runHDCPAkeStartProbeWithCPRivXorMask:cpRivXorMask
                                  useAsyncControlPipe:useAsyncControlPipe
                                pipelineControlWrites:NO
                                                error:error];
}

- (nullable NSArray<NSData *> *)runHDCPAkeStartProbeWithCPRivXorMask:(uint8_t)cpRivXorMask
                                                 useAsyncControlPipe:(BOOL)useAsyncControlPipe
                                               pipelineControlWrites:(BOOL)pipelineControlWrites
                                                               error:(NSError **)error {
    NSData *initAck = [self runPlaintextInitProbeWithError:error];
    if (!initAck) {
        return nil;
    }
    NSMutableArray<NSData *> *frames = [NSMutableArray arrayWithObject:initAck];
    BOOL paceHDCPAcks = [self shouldPaceHDCPAcks];

    uint8_t rtx[8];
    arc4random_buf(rtx, sizeof(rtx));
    const uint8_t txCaps[] = { 0x00, 0x00, 0x00 };
    NSMutableData *akeInitPayload = [NSMutableData dataWithBytes:rtx length:sizeof(rtx)];
    [akeInitPayload appendBytes:txCaps length:sizeof(txCaps)];
    NSData *akeInit = [self makeHDCPAkeFrameWithMessageID:0x02
                                                 subSize:0x0022
                                        subLengthDWORDs:0x000c
                                             hdcpSequence:1
                                                  payload:akeInitPayload
                                                    error:error];
    if (!akeInit) {
        return nil;
    }

    if (![self writeData:akeInit toEndpoint:DLUSBEndpointControlOut timeoutMS:500 error:error]) {
        return nil;
    }
    if (paceHDCPAcks) {
        [self waitForControlAckIntoFrames:frames timeoutMS:200];
    }

    NSData *sendCert = [self readHDCPResponseWithExpectedMessageID:0x03 timeoutMS:1500 collectedFrames:frames error:error];
    if (!sendCert) {
        return nil;
    }
    [frames addObject:sendCert];

    const uint8_t txInfoPayload[] = { 0x00, 0x06, 0x02, 0x00, 0x02 };
    NSData *transmitterInfo = [self makeHDCPAkeFrameWithMessageID:0x13
                                                         subSize:0x001f
                                                subLengthDWORDs:0x000f
                                                     hdcpSequence:2
                                                          payload:[NSData dataWithBytes:txInfoPayload length:sizeof(txInfoPayload)]
                                                            error:error];
    if (!transmitterInfo) {
        return nil;
    }

    if (![self writeData:transmitterInfo toEndpoint:DLUSBEndpointControlOut timeoutMS:500 error:error]) {
        return nil;
    }
    if (paceHDCPAcks) {
        [self waitForControlAckIntoFrames:frames timeoutMS:200];
    }

    NSData *receiverInfo = [self readHDCPResponseWithExpectedMessageID:0x14 timeoutMS:1500 collectedFrames:frames error:error];
    if (!receiverInfo) {
        return nil;
    }
    [frames addObject:receiverInfo];

    uint8_t km[16];
    arc4random_buf(km, sizeof(km));
    NSData *encryptedKM = [self encryptHDCPMasterKey:[NSData dataWithBytes:km length:sizeof(km)]
                                      withCertFrame:sendCert
                                               error:error];
    if (!encryptedKM) {
        return nil;
    }

    NSData *noStoredKM = [self makeHDCPAkeFrameWithMessageID:0x04
                                                    subSize:0x009a
                                           subLengthDWORDs:0x0004
                                                hdcpSequence:3
                                                     payload:encryptedKM
                                                       error:error];
    if (!noStoredKM) {
        return nil;
    }

    if (![self writeData:noStoredKM toEndpoint:DLUSBEndpointControlOut timeoutMS:500 error:error]) {
        return nil;
    }
    if (paceHDCPAcks) {
        [self waitForControlAckIntoFrames:frames timeoutMS:200];
    }

    NSData *rrx = [self readHDCPResponseWithExpectedMessageID:0x06 timeoutMS:1500 collectedFrames:frames error:error];
    if (!rrx) {
        return nil;
    }
    [frames addObject:rrx];

    NSData *hPrime = [self readHDCPResponseWithExpectedMessageID:0x07 timeoutMS:1500 collectedFrames:frames error:error];
    if (!hPrime) {
        return nil;
    }
    [frames addObject:hPrime];

    NSData *pairingInfo = [self readHDCPResponseWithExpectedMessageID:0x08 timeoutMS:1500 collectedFrames:frames error:error];
    if (!pairingInfo) {
        return nil;
    }
    [frames addObject:pairingInfo];

    if (sendCert.length < 27 || rrx.length < 34 || hPrime.length < 58) {
        if (error) {
            *error = DLUSBError(23, @"HDCP AKE response was too short to verify H'.");
        }
        return nil;
    }

    const uint8_t *certBytes = sendCert.bytes;
    const uint8_t *rrxBytes = rrx.bytes;
    const uint8_t *hPrimeBytes = hPrime.bytes;
    BOOL repeater = certBytes[26] != 0;

    uint8_t kd[32] = {0};
    if (!DLUSBHDCPDeriveKD(km, rtx, rrxBytes + 26, kd, error)) {
        return nil;
    }

    NSData *expectedH = DLUSBHDCPComputeH(kd, rtx, repeater);
    if (memcmp(expectedH.bytes, hPrimeBytes + 26, 32) != 0) {
        if (error) {
            *error = DLUSBError(24, @"HDCP H' verification failed.");
        }
        return nil;
    }

    uint8_t rn[8];
    arc4random_buf(rn, sizeof(rn));
    NSData *lcInit = [self makeHDCPAkeFrameWithMessageID:0x09
                                                subSize:0x0022
                                       subLengthDWORDs:0x000c
                                            hdcpSequence:4
                                                 payload:[NSData dataWithBytes:rn length:sizeof(rn)]
                                                   error:error];
    if (!lcInit) {
        return nil;
    }

    if (![self writeData:lcInit toEndpoint:DLUSBEndpointControlOut timeoutMS:500 error:error]) {
        return nil;
    }
    if (paceHDCPAcks) {
        [self waitForControlAckIntoFrames:frames timeoutMS:200];
    }

    NSData *lPrime = [self readHDCPResponseWithExpectedMessageID:0x0a timeoutMS:1500 collectedFrames:frames error:error];
    if (!lPrime) {
        return nil;
    }
    [frames addObject:lPrime];
    if (lPrime.length < 58) {
        if (error) {
            *error = DLUSBError(25, @"HDCP LC response was too short to verify L'.");
        }
        return nil;
    }

    NSData *expectedL = DLUSBHDCPComputeL(kd, rrxBytes + 26, rn);
    const uint8_t *lPrimeBytes = lPrime.bytes;
    if (memcmp(expectedL.bytes, lPrimeBytes + 26, 32) != 0) {
        if (error) {
            *error = DLUSBError(26, @"HDCP L' verification failed.");
        }
        return nil;
    }

    uint8_t ks[16];
    uint8_t riv[8];
    uint8_t edkey[16] = {0};
    arc4random_buf(ks, sizeof(ks));
    arc4random_buf(riv, sizeof(riv));
    if (!DLUSBHDCPComputeEks(km, rtx, rrxBytes + 26, rn, ks, edkey, error)) {
        return nil;
    }

    NSMutableData *skePayload = [NSMutableData dataWithBytes:edkey length:sizeof(edkey)];
    [skePayload appendBytes:riv length:sizeof(riv)];
    NSData *ske = [self makeHDCPAkeFrameWithMessageID:0x0b
                                             subSize:0x0032
                                    subLengthDWORDs:0x000c
                                         hdcpSequence:5
                                              payload:skePayload
                                                error:error];
    if (!ske) {
        return nil;
    }

    if (![self writeData:ske toEndpoint:DLUSBEndpointControlOut timeoutMS:500 error:error]) {
        return nil;
    }
    if (paceHDCPAcks) {
        [self waitForControlAckIntoFrames:frames timeoutMS:200];
    }

    NSData *receiverIDList = [self readHDCPResponseWithExpectedMessageID:0x0c timeoutMS:2500 collectedFrames:frames error:error];
    if (!receiverIDList) {
        return nil;
    }
    [frames addObject:receiverIDList];

    if (receiverIDList.length < 42) {
        if (error) {
            *error = DLUSBError(27, @"HDCP ReceiverID_List was too short to verify V'.");
        }
        return nil;
    }

    const uint8_t *receiverListBytes = receiverIDList.bytes;
    NSUInteger receiverPayloadOffset = 26;
    NSUInteger receiverPayloadLength = receiverIDList.length - receiverPayloadOffset;
    NSUInteger receiverHeaderLength = receiverPayloadLength - 16;
    NSData *vFull = DLUSBHMACSHA256(kd, 32, receiverListBytes + receiverPayloadOffset, receiverHeaderLength);
    if (memcmp(vFull.bytes, receiverListBytes + receiverPayloadOffset + receiverHeaderLength, 16) != 0) {
        if (error) {
            *error = DLUSBError(28, @"HDCP V' verification failed.");
        }
        return nil;
    }

    NSData *vAck = [vFull subdataWithRange:NSMakeRange(16, 16)];
    NSData *sendAck = [self makeHDCPAkeFrameWithMessageID:0x0f
                                                 subSize:0x002a
                                        subLengthDWORDs:0x0004
                                             hdcpSequence:6
                                                  payload:vAck
                                                    error:error];
    if (!sendAck) {
        return nil;
    }

    if (![self writeData:sendAck toEndpoint:DLUSBEndpointControlOut timeoutMS:500 error:error]) {
        return nil;
    }
    if (paceHDCPAcks) {
        [self waitForControlAckIntoFrames:frames timeoutMS:200];
    }

    NSError *ignoredAckError = nil;
    NSData *ackFrame = [self readHDCPResponseWithExpectedMessageID:0x14 timeoutMS:400 collectedFrames:frames error:&ignoredAckError];
    if (ackFrame) {
        [frames addObject:ackFrame];
    }

    NSData *streamManagePayload = DLUSBStreamManagePayload();
    NSData *streamManage = [self makeHDCPAkeFrameWithMessageID:0x10
                                                      subSize:0x002d
                                             subLengthDWORDs:0x0001
                                                  hdcpSequence:7
                                                       payload:streamManagePayload
                                                         error:error];
    if (!streamManage) {
        return nil;
    }

    if (![self writeData:streamManage toEndpoint:DLUSBEndpointControlOut timeoutMS:500 error:error]) {
        return nil;
    }
    if (paceHDCPAcks) {
        [self waitForControlAckIntoFrames:frames timeoutMS:200];
    }

    // Drain EP84 until the dock emits its TERMINAL capability block (inner id=0x0b) and then
    // goes quiet, mirroring DisplayLink Manager / vino's `wait_cap_complete`. Arming the
    // stream-open marker BEFORE the dock finishes its post-Stream_Manage cap burst (id=0x0b,
    // then id=0x28 / RepeaterAuth_Stream_Ready) makes the dock NAK msg0 for ~100 ms and dump a
    // 16 KB error block instead of engaging CP — the gate found on cold plug vino-cold-20260612.
    // A short per-read timeout keeps the arm landing tight once the dock settles. Bounded so a
    // dock that never sends id=0x0b can't wedge the bring-up.
    {
        const NSUInteger kQuietGap = 3;   // consecutive silent reads => dock done pushing
        const NSUInteger kMaxReads = 48;
        NSUInteger quiet = 0;
        BOOL sawCapComplete = NO;
        for (NSUInteger index = 0; index < kMaxReads; index++) {
            NSError *readError = nil;
            NSData *frame = [self readFromEndpoint:DLUSBEndpointControlIn
                                         maxLength:16384
                                         timeoutMS:60
                                             error:&readError];
            if (frame.length >= 26) {
                [frames addObject:frame];
                quiet = 0;
                uint16_t innerID = DLUSBReadLE16(frame.bytes, 16);
                if (innerID == 0x000b) {
                    sawCapComplete = YES; // terminal cap block seen; keep draining to quiet
                }
            } else {
                quiet += 1;
                if (sawCapComplete && quiet >= kQuietGap) {
                    break;                // cap burst complete and dock idle -> arm now
                }
                if (quiet >= kQuietGap * 3) {
                    break;                // dock never sent id=0x0b; don't block forever
                }
            }
        }
    }

    const uint8_t streamOpenBytes[] = {
        0x00, 0x00, 0x1c, 0x00, 0x02, 0x00, 0x00, 0x00,
        0x24, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x04, 0x00, 0x06, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x1c, 0x00, 0x02, 0x00, 0x00, 0x00,
        0x45, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x05, 0x00, 0x0e, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
    };
    NSData *streamOpen = [NSData dataWithBytes:streamOpenBytes length:sizeof(streamOpenBytes)];
    if ([[NSProcessInfo processInfo].environment[@"MONTR_DL_CLEAR_EP02_BEFORE_ARM"] isEqualToString:@"1"]) {
        if (![self clearStallForEndpoint:DLUSBEndpointControlOut error:error]) {
            return nil;
        }
    }

    DLUSBAsyncBulkInReader *asyncReader = nil;
    DLUSBAsyncBulkOutWriter *asyncWriter = nil;
    if (useAsyncControlPipe) {
        NSNumber *readPipeNumber = _endpointToPipe[@(DLUSBEndpointControlIn)];
        if (!readPipeNumber) {
            if (error) {
                *error = DLUSBError(11, @"Endpoint 0x84 is not open for async reading.");
            }
            return nil;
        }

        asyncReader = [[DLUSBAsyncBulkInReader alloc] initWithInterface:_interface
                                                                pipeRef:(UInt8)readPipeNumber.integerValue
                                                                  depth:8
                                                           bufferLength:16384
                                                                  error:error];
        if (!asyncReader) {
            return nil;
        }
        if (![asyncReader startWithTimeoutMS:1000 error:error]) {
            return nil;
        }
    }
    if (pipelineControlWrites) {
        if (!asyncReader) {
            if (error) {
                *error = DLUSBError(37, @"Async EP02 writer requires the async EP84 event source to be running.");
            }
            return nil;
        }

        NSNumber *writePipeNumber = _endpointToPipe[@(DLUSBEndpointControlOut)];
        if (!writePipeNumber) {
            [asyncReader stop];
            if (error) {
                *error = DLUSBError(9, @"Endpoint 0x02 is not open for async writing.");
            }
            return nil;
        }
        asyncWriter = [[DLUSBAsyncBulkOutWriter alloc] initWithInterface:_interface
                                                                 pipeRef:(UInt8)writePipeNumber.integerValue
                                                                   depth:4];
    }

    NSError *streamOpenError = nil;
    BOOL streamOpenSent = asyncWriter
        ? [asyncWriter sendData:streamOpen timeoutMS:500 error:&streamOpenError]
        : [self writeData:streamOpen toEndpoint:DLUSBEndpointControlOut timeoutMS:500 error:&streamOpenError];
    if (!streamOpenSent) {
        [asyncWriter stop];
        [asyncReader stop];
        if (error) {
            *error = DLUSBError(34, [NSString stringWithFormat:@"DisplayLink stream-open arm marker failed (%@).",
                                                               streamOpenError.localizedDescription]);
        }
        return nil;
    }

    uint8_t cpRiv[8] = {0};
    memcpy(cpRiv, riv, sizeof(cpRiv));
    cpRiv[7] ^= cpRivXorMask;

    uint8_t msg0ContentBytes[32] = {0};
    DLUSBWriteLE16(msg0ContentBytes, 0, 0x0014);
    DLUSBWriteLE32(msg0ContentBytes, 4, 0x00000008);
    arc4random_buf(msg0ContentBytes + 22, 10);
    NSData *msg0Content = [NSData dataWithBytes:msg0ContentBytes length:sizeof(msg0ContentBytes)];
    NSData *msg0 = DLUSBMakeInteractiveControlPlaneFrame(ks, cpRiv, 0, msg0Content, error);
    if (!msg0) {
        [asyncWriter stop];
        [asyncReader stop];
        return nil;
    }

    BOOL sentMsg0 = NO;
    NSUInteger msg0Attempts = asyncWriter ? 1 : 40;
    for (NSUInteger attempt = 0; attempt < msg0Attempts; attempt++) {
        NSError *writeError = nil;
        BOOL msg0Sent = asyncWriter
            ? [asyncWriter sendData:msg0 timeoutMS:500 error:&writeError]
            : [self writeData:msg0 toEndpoint:DLUSBEndpointControlOut timeoutMS:5 error:&writeError];
        if (msg0Sent) {
            sentMsg0 = YES;
            break;
        }

        if (asyncReader) {
            [frames addObjectsFromArray:[asyncReader drainCollectedFramesForMilliseconds:5]];
        } else {
            NSError *readError = nil;
            NSData *frame = [self readFromEndpoint:DLUSBEndpointControlIn
                                         maxLength:16384
                                         timeoutMS:5
                                             error:&readError];
            if (frame.length >= 16) {
                [frames addObject:frame];
            }
        }
    }

    if (asyncWriter) {
        for (NSUInteger index = 0; index < 8; index++) {
            [frames addObjectsFromArray:[asyncReader drainCollectedFramesForMilliseconds:25]];
        }
        NSError *flushError = nil;
        [asyncWriter flushForMilliseconds:200 error:&flushError];
    }

    if (!sentMsg0) {
        [asyncWriter stop];
        [asyncReader stop];
        if (error) {
            *error = DLUSBError(32, @"DisplayLink CP msg0 was NAKed after the stream-open arm marker.");
        }
        return nil;
    }

    NSError *ignoredControlError = nil;
    [self deviceRequestWithType:0x40 request:0x24 value:0 index:0 length:0 timeoutMS:200 error:&ignoredControlError];
    [self deviceRequestWithType:0xc1 request:0x22 value:1 index:0 length:28 timeoutMS:200 error:&ignoredControlError];

    if ([[NSProcessInfo processInfo].environment[@"MONTR_DL_FORCE_HEARTBEAT_AFTER_MSG0"] isEqualToString:@"1"]) {
        uint8_t heartbeatBytes[32] = {0};
        DLUSBWriteLE16(heartbeatBytes, 0, 0x0016);
        DLUSBWriteLE16(heartbeatBytes, 2, 0x0075);
        DLUSBWriteLE16(heartbeatBytes, 4, 0x0009);
        heartbeatBytes[22] = 0x10;
        heartbeatBytes[23] = 0x27;
        NSData *heartbeatContent = [NSData dataWithBytes:heartbeatBytes length:sizeof(heartbeatBytes)];
        NSData *heartbeat = DLUSBMakeInteractiveControlPlaneFrame(ks, cpRiv, 1, heartbeatContent, error);
        if (!heartbeat) {
            [asyncWriter stop];
            [asyncReader stop];
            return nil;
        }

        NSError *heartbeatError = nil;
        BOOL heartbeatSent = asyncWriter
            ? [asyncWriter sendData:heartbeat timeoutMS:500 error:&heartbeatError]
            : [self writeData:heartbeat toEndpoint:DLUSBEndpointControlOut timeoutMS:100 error:&heartbeatError];
        if (!heartbeatSent) {
            [asyncWriter stop];
            [asyncReader stop];
            if (error) {
                *error = DLUSBError(42, [NSString stringWithFormat:@"Forced CP heartbeat after msg0 was not accepted (%@).",
                                                                   heartbeatError.localizedDescription]);
            }
            return nil;
        }
        if (asyncWriter) {
            NSError *flushError = nil;
            if (![asyncWriter flushForMilliseconds:200 error:&flushError]) {
                [asyncWriter stop];
                [asyncReader stop];
                if (error) {
                    *error = DLUSBError(43, [NSString stringWithFormat:@"Forced CP heartbeat flush failed (%@).",
                                                                       flushError.localizedDescription]);
                }
                return nil;
            }
        }
    }

    if (asyncReader) {
        for (NSUInteger index = 0; index < 24; index++) {
            NSArray<NSData *> *drainedFrames = [asyncReader drainCollectedFramesForMilliseconds:25];
            if (drainedFrames.count == 0 && index > 3) {
                break;
            }
            [frames addObjectsFromArray:drainedFrames];
        }
        [asyncReader stop];
        [asyncWriter stop];
    } else {
        for (NSUInteger index = 0; index < 24; index++) {
            NSError *readError = nil;
            NSData *frame = [self readFromEndpoint:DLUSBEndpointControlIn
                                         maxLength:16384
                                         timeoutMS:100
                                             error:&readError];
            if (!frame) {
                break;
            }
            if (frame.length >= 16) {
                [frames addObject:frame];
            }
        }
    }

    return frames;
}

- (nullable NSData *)makeHDCPAkeFrameWithMessageID:(UInt8)messageID
                                           subSize:(UInt16)subSize
                                  subLengthDWORDs:(UInt16)subLengthDWORDs
                                     hdcpSequence:(UInt32)hdcpSequence
                                           payload:(NSData *)payload
                                             error:(NSError **)error {
    NSMutableData *body = [NSMutableData dataWithLength:48];
    if (messageID == 0x04) {
        body.length = 160;
    } else if (messageID == 0x0b) {
        body.length = 64;
    }

    if (28 + payload.length > body.length) {
        if (error) {
            *error = DLUSBError(17, @"HDCP AKE payload is larger than its fixed DisplayLink body.");
        }
        return nil;
    }

    uint8_t *bytes = body.mutableBytes;
    DLUSBWriteLE16(bytes, 0, subSize);
    DLUSBWriteLE16(bytes, 2, 0x0010);
    DLUSBWriteLE32(bytes, 4, hdcpSequence);
    DLUSBWriteLE32(bytes, 22, 0x00000030);
    bytes[27] = messageID;
    memcpy(bytes + 28, payload.bytes, payload.length);

    return [DisplayLinkUSBTransportBridge makeDL3FrameWithType:0x04
                                                         subID:0x04
                                              subLengthDWORDs:subLengthDWORDs
                                                      sequence:0
                                                          body:body
                                                         error:error];
}

- (nullable NSData *)readHDCPResponseWithExpectedMessageID:(UInt8)expectedMessageID
                                                 timeoutMS:(NSInteger)timeoutMS
                                                     error:(NSError **)error {
    return [self readHDCPResponseWithExpectedMessageID:expectedMessageID
                                            timeoutMS:timeoutMS
                                      collectedFrames:nil
                                                error:error];
}

- (nullable NSData *)readHDCPResponseWithExpectedMessageID:(UInt8)expectedMessageID
                                                 timeoutMS:(NSInteger)timeoutMS
                                           collectedFrames:(nullable NSMutableArray<NSData *> *)frames
                                                     error:(NSError **)error {
    for (NSData *pending in [_pendingControlFrames copy]) {
        if (pending.length >= 26) {
            const uint8_t *bytes = pending.bytes;
            UInt32 frameType = DLUSBReadLE32(bytes, 4);
            UInt16 subID = DLUSBReadLE16(bytes, 8);
            UInt8 messageID = bytes[25];
            if (frameType == 0x04 && subID == 0x25 && messageID == expectedMessageID) {
                [_pendingControlFrames removeObjectIdenticalTo:pending];
                return pending;
            }
        }
    }

    NSError *lastError = nil;
    for (NSUInteger attempt = 0; attempt < 12; attempt++) {
        NSData *frame = [self readFromEndpoint:DLUSBEndpointControlIn
                                     maxLength:16384
                                     timeoutMS:timeoutMS
                                         error:&lastError];
        if (!frame) {
            break;
        }

        if (frame.length < 26) {
            continue;
        }

        const uint8_t *bytes = frame.bytes;
        UInt32 frameType = DLUSBReadLE32(bytes, 4);
        UInt16 subID = DLUSBReadLE16(bytes, 8);
        UInt8 messageID = bytes[25];
        if (frameType != 0x04 || subID != 0x25) {
            continue;
        }

        if (messageID == expectedMessageID) {
            return frame;
        }

        if (frames) {
            [frames addObject:frame];
        }
        [_pendingControlFrames addObject:frame];
    }

    if (error) {
        *error = DLUSBError(18, [NSString stringWithFormat:@"Timed out waiting for HDCP message 0x%02x%@.",
                                                   expectedMessageID,
                                                   lastError ? [NSString stringWithFormat:@" (%@)", lastError.localizedDescription] : @""]);
    }
    return nil;
}

- (void)waitForControlAckIntoFrames:(NSMutableArray<NSData *> *)frames timeoutMS:(NSInteger)timeoutMS {
    for (NSData *pending in [_pendingControlFrames copy]) {
        if ([self isControlAckFrame:pending]) {
            [_pendingControlFrames removeObjectIdenticalTo:pending];
            [frames addObject:pending];
            return;
        }
    }

    for (NSUInteger attempt = 0; attempt < 6; attempt++) {
        NSError *readError = nil;
        NSData *frame = [self readFromEndpoint:DLUSBEndpointControlIn
                                     maxLength:16384
                                     timeoutMS:timeoutMS
                                         error:&readError];
        if (!frame || frame.length < 16) {
            continue;
        }

        [frames addObject:frame];
        if ([self isControlAckFrame:frame]) {
            return;
        }
        [_pendingControlFrames addObject:frame];
    }
}

- (BOOL)isControlAckFrame:(NSData *)frame {
    if (frame.length < 20) {
        return NO;
    }
    const uint8_t *bytes = frame.bytes;
    return DLUSBReadLE16(bytes, 8) == 0x0025
        && DLUSBReadLE16(bytes, 16) == 0x0014
        && DLUSBReadLE16(bytes, 18) == 0x0010;
}

- (BOOL)shouldPaceHDCPAcks {
    return [[[NSProcessInfo processInfo] environment][@"MONTR_DL_PACE_HDCP_ACKS"] isEqualToString:@"1"];
}

- (nullable NSData *)encryptHDCPMasterKey:(NSData *)masterKey
                           withCertFrame:(NSData *)certFrame
                                    error:(NSError **)error {
    if (masterKey.length != 16 || certFrame.length < 163) {
        if (error) {
            *error = DLUSBError(19, @"HDCP cert frame is too short to extract the RSA public key.");
        }
        return nil;
    }

    const uint8_t *bytes = certFrame.bytes;
    NSUInteger payloadOffset = 26;
    NSUInteger certOffset = payloadOffset + 1;
    if (certFrame.length < certOffset + 136) {
        if (error) {
            *error = DLUSBError(19, @"HDCP certificate is too short to extract modulus and exponent.");
        }
        return nil;
    }

    NSData *modulus = [NSData dataWithBytes:bytes + certOffset + 5 length:128];
    NSData *exponent = [NSData dataWithBytes:bytes + certOffset + 133 length:3];
    NSData *derPublicKey = DLUSBDERRSAPublicKey(modulus, exponent);
    NSDictionary *attributes = @{
        (__bridge NSString *)kSecAttrKeyType: (__bridge NSString *)kSecAttrKeyTypeRSA,
        (__bridge NSString *)kSecAttrKeyClass: (__bridge NSString *)kSecAttrKeyClassPublic,
        (__bridge NSString *)kSecAttrKeySizeInBits: @1024
    };

    CFErrorRef createError = NULL;
    SecKeyRef publicKey = SecKeyCreateWithData((__bridge CFDataRef)derPublicKey,
                                               (__bridge CFDictionaryRef)attributes,
                                               &createError);
    if (!publicKey) {
        if (error) {
            NSError *bridged = CFBridgingRelease(createError);
            *error = DLUSBError(20, [NSString stringWithFormat:@"Could not create HDCP RSA public key%@.",
                                                               bridged ? [NSString stringWithFormat:@" (%@)", bridged.localizedDescription] : @""]);
        } else if (createError) {
            CFRelease(createError);
        }
        return nil;
    }

    CFErrorRef encryptError = NULL;
    CFDataRef encrypted = SecKeyCreateEncryptedData(publicKey,
                                                    kSecKeyAlgorithmRSAEncryptionOAEPSHA256,
                                                    (__bridge CFDataRef)masterKey,
                                                    &encryptError);
    CFRelease(publicKey);

    if (!encrypted) {
        if (error) {
            NSError *bridged = CFBridgingRelease(encryptError);
            *error = DLUSBError(21, [NSString stringWithFormat:@"Could not RSA-OAEP encrypt HDCP km%@.",
                                                               bridged ? [NSString stringWithFormat:@" (%@)", bridged.localizedDescription] : @""]);
        } else if (encryptError) {
            CFRelease(encryptError);
        }
        return nil;
    }

    return CFBridgingRelease(encrypted);
}

- (void)closeVideoInterface {
    if (_interface) {
        (*_interface)->USBInterfaceClose(_interface);
        (*_interface)->Release(_interface);
        _interface = NULL;
    }

    [_endpointToPipe removeAllObjects];
    self.pipes = @[];
    self.endpointSummary = @"";
}

- (BOOL)openVideoInterfaceWithError:(NSError **)error {
    if (_interface) {
        [self refreshPipeMap];
        return YES;
    }

    if (!_device) {
        if (error) {
            *error = DLUSBError(16, @"USB device session is closed.");
        }
        return NO;
    }

    IOUSBInterfaceInterface190 **videoInterface = DLUSBCreateVideoInterface(_device, error);
    if (!videoInterface) {
        return NO;
    }

    IOReturn result = (*videoInterface)->USBInterfaceOpen(videoInterface);
    if (result != kIOReturnSuccess) {
        result = (*videoInterface)->USBInterfaceOpenSeize(videoInterface);
    }

    if (result != kIOReturnSuccess) {
        if (error) {
            *error = DLUSBError(8, [NSString stringWithFormat:@"Could not claim the DL-6950 video interface (%@).", DLUSBReturnString(result)]);
        }
        (*videoInterface)->Release(videoInterface);
        return NO;
    }

    _interface = videoInterface;
    [self refreshPipeMap];
    return YES;
}

- (nullable NSData *)deviceRequestWithType:(UInt8)requestType
                                   request:(UInt8)request
                                     value:(UInt16)value
                                     index:(UInt16)index
                                    length:(UInt16)length
                                 timeoutMS:(UInt32)timeoutMS
                                     error:(NSError **)error {
    NSMutableData *buffer = length > 0 ? [NSMutableData dataWithLength:length] : nil;
    IOUSBDevRequestTO devRequest;
    memset(&devRequest, 0, sizeof(devRequest));
    devRequest.bmRequestType = requestType;
    devRequest.bRequest = request;
    devRequest.wValue = value;
    devRequest.wIndex = index;
    devRequest.wLength = length;
    devRequest.pData = buffer.mutableBytes;
    devRequest.noDataTimeout = timeoutMS;
    devRequest.completionTimeout = timeoutMS;

    IOReturn result = kIOReturnNoDevice;
    if (_device) {
        result = (*_device)->DeviceRequestTO(_device, &devRequest);
    }
    if (result != kIOReturnSuccess && _interface) {
        devRequest.wLenDone = 0;
        result = (*_interface)->ControlRequestTO(_interface, 0, &devRequest);
    }
    if (result != kIOReturnSuccess) {
        if (error) {
            *error = DLUSBError(
                15,
                [NSString stringWithFormat:@"USB control request 0x%02x type 0x%02x value 0x%04x index 0x%04x failed on device/default control pipe (%@).",
                                           request,
                                           requestType,
                                           value,
                                           index,
                                           DLUSBReturnString(result)]
            );
        }
        return nil;
    }

    if (buffer) {
        buffer.length = devRequest.wLenDone;
        return buffer;
    }
    return [NSData data];
}

- (BOOL)clearStallForEndpoint:(NSInteger)endpointAddress error:(NSError **)error {
    NSNumber *pipeNumber = _endpointToPipe[@(endpointAddress)];
    if (!pipeNumber) {
        if (error) {
            *error = DLUSBError(9, [NSString stringWithFormat:@"Endpoint 0x%02lx is not open for clearing.", (long)endpointAddress]);
        }
        return NO;
    }

    IOReturn result = (*_interface)->ClearPipeStallBothEnds(_interface, (UInt8)pipeNumber.integerValue);
    if (result != kIOReturnSuccess) {
        result = (*_interface)->ClearPipeStall(_interface, (UInt8)pipeNumber.integerValue);
    }

    if (result != kIOReturnSuccess) {
        if (error) {
            *error = DLUSBError(41, [NSString stringWithFormat:@"Could not clear endpoint 0x%02lx before DL3 stream arm (%@).",
                                                               (long)endpointAddress,
                                                               DLUSBReturnString(result)]);
        }
        return NO;
    }

    return YES;
}

- (BOOL)runStringDescriptorPairWithError:(NSError **)error {
    UInt8 requestType = USBmakebmRequestType(kUSBIn, kUSBStandard, kUSBDevice);
    NSData *langIDs = [self deviceRequestWithType:requestType
                                         request:kUSBRqGetDescriptor
                                           value:(kUSBStringDesc << 8)
                                           index:0
                                          length:4
                                       timeoutMS:200
                                           error:error];
    if (!langIDs) {
        return NO;
    }

    NSData *product = [self deviceRequestWithType:requestType
                                         request:kUSBRqGetDescriptor
                                           value:(kUSBStringDesc << 8) | 3
                                           index:0x0409
                                          length:22
                                       timeoutMS:200
                                           error:error];
    return product != nil;
}

- (BOOL)runControlPreambleWithError:(NSError **)error {
    UInt8 vendorInterfaceIn = USBmakebmRequestType(kUSBIn, kUSBVendor, kUSBInterface);
    UInt8 vendorDeviceOut = USBmakebmRequestType(kUSBOut, kUSBVendor, kUSBDevice);
    UInt8 standardIn = USBmakebmRequestType(kUSBIn, kUSBStandard, kUSBDevice);
    UInt8 standardOutInterface = USBmakebmRequestType(kUSBOut, kUSBStandard, kUSBInterface);

    if (![self deviceRequestWithType:vendorInterfaceIn request:0xfe value:0 index:1 length:16 timeoutMS:200 error:error]) {
        return NO;
    }
    if (![self deviceRequestWithType:vendorInterfaceIn request:0xfc value:0 index:1 length:3 timeoutMS:200 error:error]) {
        return NO;
    }
    if (![self runStringDescriptorPairWithError:error]) {
        return NO;
    }
    if (![self runStringDescriptorPairWithError:error]) {
        return NO;
    }
    if (![self deviceRequestWithType:standardIn request:kUSBRqGetDescriptor value:(kUSBConfDesc << 8) index:0 length:40 timeoutMS:200 error:error]) {
        return NO;
    }
    if (![self deviceRequestWithType:standardIn request:kUSBRqGetDescriptor value:(kUSBConfDesc << 8) index:0 length:618 timeoutMS:200 error:error]) {
        return NO;
    }
    if (![self deviceRequestWithType:standardOutInterface request:kUSBRqSetInterface value:0 index:4 length:0 timeoutMS:200 error:error]) {
        return NO;
    }
    if (![self deviceRequestWithType:standardOutInterface request:kUSBRqSetInterface value:0 index:0 length:0 timeoutMS:200 error:error]) {
        return NO;
    }

    for (NSUInteger index = 0; index < 2; index++) {
        if (![self deviceRequestWithType:vendorDeviceOut request:0x24 value:3 index:0 length:0 timeoutMS:200 error:error]) {
            return NO;
        }
        if (![self deviceRequestWithType:vendorInterfaceIn request:0x22 value:1 index:0 length:28 timeoutMS:200 error:error]) {
            return NO;
        }
    }

    return YES;
}

- (DisplayLinkUSBTransportProbe *)makeProbeResult {
    UInt16 vendorID = 0;
    UInt16 productID = 0;
    UInt16 releaseNumber = 0;
    UInt8 interfaceNumber = 0;
    UInt8 interfaceClass = 0;
    UInt8 interfaceSubClass = 0;
    UInt8 interfaceProtocol = 0;

    if (_interface) {
        (*_interface)->GetDeviceVendor(_interface, &vendorID);
        (*_interface)->GetDeviceProduct(_interface, &productID);
        (*_interface)->GetDeviceReleaseNumber(_interface, &releaseNumber);
        (*_interface)->GetInterfaceNumber(_interface, &interfaceNumber);
        (*_interface)->GetInterfaceClass(_interface, &interfaceClass);
        (*_interface)->GetInterfaceSubClass(_interface, &interfaceSubClass);
        (*_interface)->GetInterfaceProtocol(_interface, &interfaceProtocol);
    }

    return [[DisplayLinkUSBTransportProbe alloc] initWithVendorID:vendorID
                                                        productID:productID
                                                    releaseNumber:releaseNumber
                                                  interfaceNumber:interfaceNumber
                                                   interfaceClass:interfaceClass
                                                interfaceSubClass:interfaceSubClass
                                                interfaceProtocol:interfaceProtocol
                                           videoInterfaceOpenable:YES
                                                            pipes:self.pipes
                                                          summary:self.endpointSummary];
}

- (void)refreshPipeMap {
    UInt8 endpointCount = 0;
    (*_interface)->GetNumEndpoints(_interface, &endpointCount);

    NSMutableArray<DisplayLinkUSBPipeDescriptor *> *pipes = [NSMutableArray array];
    NSMutableArray<NSString *> *summaryParts = [NSMutableArray array];
    [_endpointToPipe removeAllObjects];

    for (UInt8 pipe = 1; pipe <= endpointCount; pipe++) {
        UInt8 direction = 0;
        UInt8 endpointNumber = 0;
        UInt8 transferType = 0;
        UInt8 interval = 0;
        UInt16 maxPacketSize = 0;
        IOReturn result = (*_interface)->GetPipeProperties(
            _interface,
            pipe,
            &direction,
            &endpointNumber,
            &transferType,
            &maxPacketSize,
            &interval
        );
        if (result != kIOReturnSuccess) {
            continue;
        }

        NSInteger endpointAddress = endpointNumber | (direction == kUSBIn ? 0x80 : 0x00);
        DisplayLinkUSBPipeDescriptor *descriptor = [[DisplayLinkUSBPipeDescriptor alloc] initWithPipeRef:pipe
                                                                                         endpointAddress:endpointAddress
                                                                                               direction:DLUSBDirectionName(direction)
                                                                                            transferType:DLUSBTransferTypeName(transferType)
                                                                                           maxPacketSize:maxPacketSize
                                                                                                interval:interval];
        [pipes addObject:descriptor];
        _endpointToPipe[@(endpointAddress)] = @(pipe);
        [summaryParts addObject:[NSString stringWithFormat:@"0x%02lx %@ %@/%ld", (long)endpointAddress, descriptor.direction, descriptor.transferType, (long)descriptor.maxPacketSize]];
    }

    self.pipes = pipes;
    self.endpointSummary = [summaryParts componentsJoinedByString:@", "];
}

@end

@implementation DisplayLinkUSBTransportBridge

+ (nullable DisplayLinkUSBTransportProbe *)probeDL6950WithError:(NSError **)error {
    DisplayLinkUSBVideoInterfaceSession *session = [DisplayLinkUSBVideoInterfaceSession openDL6950WithError:error];
    if (!session) {
        return nil;
    }

    DisplayLinkUSBTransportProbe *probe = [session makeProbeResult];
    [session close];
    return probe;
}

+ (nullable NSData *)makeDL3FrameWithType:(uint32_t)type
                                    subID:(uint16_t)subID
                                 sequence:(uint32_t)sequence
                                     body:(NSData *)body
                                    error:(NSError **)error {
    return [self makeDL3FrameWithType:type
                                subID:subID
                     subLengthDWORDs:(uint16_t)(body.length / 4)
                             sequence:sequence
                                 body:body
                                error:error];
}

+ (nullable NSData *)makeDL3FrameWithType:(uint32_t)type
                                    subID:(uint16_t)subID
                         subLengthDWORDs:(uint16_t)subLengthDWORDs
                                 sequence:(uint32_t)sequence
                                     body:(NSData *)body
                                    error:(NSError **)error {
    if (body.length > UINT16_MAX - 12) {
        if (error) {
            *error = DLUSBError(13, @"DL3 frame body is too large for the 16-bit wire size field.");
        }
        return nil;
    }

    if (body.length % 4 != 0) {
        if (error) {
            *error = DLUSBError(14, @"DL3 control frame body length must be DWORD aligned.");
        }
        return nil;
    }

    NSMutableData *frame = [NSMutableData dataWithLength:16];
    uint8_t *bytes = frame.mutableBytes;
    DLUSBWriteLE16(bytes, 0, 0);
    DLUSBWriteLE16(bytes, 2, (uint16_t)(12 + body.length));
    DLUSBWriteLE32(bytes, 4, type);
    DLUSBWriteLE16(bytes, 8, subID);
    DLUSBWriteLE16(bytes, 10, subLengthDWORDs);
    DLUSBWriteLE32(bytes, 12, sequence);
    [frame appendData:body];
    return frame;
}

+ (NSString *)runControlPlaneCryptoSelfTest {
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    BOOL allPass = YES;

    // KAT 1: AES-128-ECB (FIPS-197 Appendix C.1 single-block vector). Exercises the AES core
    // every CTR keystream block and CMAC subkey depends on.
    {
        const uint8_t key[16] = {0x00,0x01,0x02,0x03,0x04,0x05,0x06,0x07,
                                 0x08,0x09,0x0a,0x0b,0x0c,0x0d,0x0e,0x0f};
        const uint8_t pt[16]  = {0x00,0x11,0x22,0x33,0x44,0x55,0x66,0x77,
                                 0x88,0x99,0xaa,0xbb,0xcc,0xdd,0xee,0xff};
        const uint8_t want[16]= {0x69,0xc4,0xe0,0xd8,0x6a,0x7b,0x04,0x30,
                                 0xd8,0xcd,0xb7,0x80,0x70,0xb4,0xc5,0x5a};
        uint8_t out[16] = {0};
        NSError *err = nil;
        BOOL ok = DLUSBAESECBEncryptBlock(key, pt, out, &err) && memcmp(out, want, 16) == 0;
        allPass = allPass && ok;
        [lines addObject:[NSString stringWithFormat:@"AES-128-ECB KAT: %@", ok ? @"PASS" : @"FAIL"]];
    }

    // KAT 2: AES-CMAC (RFC 4493 sec 4 example 2, a single 16-byte block).
    {
        const uint8_t key[16] = {0x2b,0x7e,0x15,0x16,0x28,0xae,0xd2,0xa6,
                                 0xab,0xf7,0x15,0x88,0x09,0xcf,0x4f,0x3c};
        const uint8_t msg[16] = {0x6b,0xc1,0xbe,0xe2,0x2e,0x40,0x9f,0x96,
                                 0xe9,0x3d,0x7e,0x11,0x73,0x93,0x17,0x2a};
        const uint8_t want[16]= {0x07,0x0a,0x16,0xb4,0x6b,0x4d,0x41,0x44,
                                 0xf7,0x9b,0xdd,0x9d,0xd0,0x4a,0x28,0x7c};
        NSError *err = nil;
        NSData *tag = DLUSBAESCMAC(key, [NSData dataWithBytes:msg length:sizeof(msg)], &err);
        BOOL ok = tag.length == 16 && memcmp(tag.bytes, want, 16) == 0;
        allPass = allPass && ok;
        [lines addObject:[NSString stringWithFormat:@"AES-CMAC KAT: %@", ok ? @"PASS" : @"FAIL"]];
    }

    // KAT 3: the full interactive CP `msg0` frame builder (header size + per-id aux + AES-CTR
    // ciphertext + appended Dl3Cmac) vs DisplayLink Manager's REAL captured cold-ref msg0
    // (vino captures/cold-ref-20260608-200850, capture t=36.813765). ks/riv/content are the
    // cold-ref session's; `expect` is the captured wire frame. A PASS proves our CP frame is
    // byte-exact to DLM — i.e. the CP-engagement wall is NOT our crypto/framing.
    {
        const uint8_t ks[16]  = {0xd8,0xb2,0x48,0x12,0x44,0x1d,0x50,0x82,
                                 0x0d,0xa3,0xc2,0x71,0xc7,0xa3,0x6e,0xc2};
        const uint8_t riv[8]  = {0xfb,0xa7,0xc3,0x5f,0xe6,0xce,0x40,0xec};
        const uint8_t content[32] = {
            0x14,0x00,0x00,0x00,0x08,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,
            0x00,0x00,0x00,0x00,0x00,0x00,0x56,0x48,0xec,0x9c,0xec,0xc3,0x89,0x23,0x5d,0x69};
        const uint8_t expect[64] = {
            0x00,0x00,0x3c,0x00,0x04,0x00,0x00,0x00,0x24,0x00,0x0a,0x00,0x00,0x00,0x00,0x00,
            0xcb,0x4c,0x80,0xde,0xf0,0xd0,0xfd,0x56,0x22,0x5f,0x43,0xbd,0x55,0x0d,0x8e,0xc5,
            0x7a,0x1c,0x35,0x12,0x81,0x35,0x31,0x1a,0x45,0x13,0x91,0x41,0x25,0x87,0xe9,0xf7,
            0xe5,0x5b,0xb5,0xbc,0x76,0x5b,0x2f,0x1e,0x79,0xf2,0x8b,0xd5,0x5b,0x2c,0x3c,0xe7};
        NSError *err = nil;
        NSData *frame = DLUSBMakeInteractiveControlPlaneFrame(ks, riv, 0,
                                                              [NSData dataWithBytes:content length:sizeof(content)],
                                                              &err);
        BOOL ok = frame.length == sizeof(expect) && memcmp(frame.bytes, expect, sizeof(expect)) == 0;
        allPass = allPass && ok;
        if (ok) {
            [lines addObject:@"msg0 vs DLM cold-ref wire: PASS — CP frame byte-exact"];
        } else if (frame.length != sizeof(expect)) {
            [lines addObject:[NSString stringWithFormat:@"msg0 vs DLM cold-ref wire: FAIL (len %lu vs %lu)",
                              (unsigned long)frame.length, (unsigned long)sizeof(expect)]];
        } else {
            const uint8_t *fb = frame.bytes;
            NSUInteger at = sizeof(expect);
            for (NSUInteger i = 0; i < sizeof(expect); i++) {
                if (fb[i] != expect[i]) { at = i; break; }
            }
            [lines addObject:[NSString stringWithFormat:@"msg0 vs DLM cold-ref wire: FAIL at byte %lu", (unsigned long)at]];
        }
    }

    [lines insertObject:(allPass ? @"DL3 CP crypto self-test: ALL PASS (byte-exact to DLM)"
                                 : @"DL3 CP crypto self-test: FAILURES — see below")
                atIndex:0];
    return [lines componentsJoinedByString:@"\n"];
}

@end
