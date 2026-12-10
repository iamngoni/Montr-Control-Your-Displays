#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT NSString * const DisplayLinkUSBTransportErrorDomain;

@interface DisplayLinkUSBPipeDescriptor : NSObject

@property (nonatomic, readonly) NSInteger pipeRef;
@property (nonatomic, readonly) NSInteger endpointAddress;
@property (nonatomic, copy, readonly) NSString *direction;
@property (nonatomic, copy, readonly) NSString *transferType;
@property (nonatomic, readonly) NSInteger maxPacketSize;
@property (nonatomic, readonly) NSInteger interval;

- (instancetype)init NS_UNAVAILABLE;
- (instancetype)initWithPipeRef:(NSInteger)pipeRef
                endpointAddress:(NSInteger)endpointAddress
                      direction:(NSString *)direction
                   transferType:(NSString *)transferType
                  maxPacketSize:(NSInteger)maxPacketSize
                       interval:(NSInteger)interval NS_DESIGNATED_INITIALIZER;

@end

@interface DisplayLinkUSBTransportProbe : NSObject

@property (nonatomic, readonly) NSInteger vendorID;
@property (nonatomic, readonly) NSInteger productID;
@property (nonatomic, readonly) NSInteger releaseNumber;
@property (nonatomic, readonly) NSInteger interfaceNumber;
@property (nonatomic, readonly) NSInteger interfaceClass;
@property (nonatomic, readonly) NSInteger interfaceSubClass;
@property (nonatomic, readonly) NSInteger interfaceProtocol;
@property (nonatomic, readonly) BOOL videoInterfaceOpenable;
@property (nonatomic, copy, readonly) NSArray<DisplayLinkUSBPipeDescriptor *> *pipes;
@property (nonatomic, copy, readonly) NSString *summary;

- (instancetype)init NS_UNAVAILABLE;
- (instancetype)initWithVendorID:(NSInteger)vendorID
                       productID:(NSInteger)productID
                   releaseNumber:(NSInteger)releaseNumber
                 interfaceNumber:(NSInteger)interfaceNumber
                  interfaceClass:(NSInteger)interfaceClass
               interfaceSubClass:(NSInteger)interfaceSubClass
               interfaceProtocol:(NSInteger)interfaceProtocol
          videoInterfaceOpenable:(BOOL)videoInterfaceOpenable
                           pipes:(NSArray<DisplayLinkUSBPipeDescriptor *> *)pipes
                         summary:(NSString *)summary NS_DESIGNATED_INITIALIZER;

@end

@interface DisplayLinkUSBVideoInterfaceSession : NSObject

@property (nonatomic, copy, readonly) NSArray<DisplayLinkUSBPipeDescriptor *> *pipes;
@property (nonatomic, copy, readonly) NSString *endpointSummary;

+ (nullable instancetype)openDL6950WithError:(NSError **)error;
- (void)close;
- (BOOL)writeData:(NSData *)data
       toEndpoint:(NSInteger)endpointAddress
        timeoutMS:(NSInteger)timeoutMS
            error:(NSError **)error;
- (nullable NSData *)readFromEndpoint:(NSInteger)endpointAddress
                            maxLength:(NSInteger)maxLength
                            timeoutMS:(NSInteger)timeoutMS
                                error:(NSError **)error;
- (nullable NSData *)runPlaintextInitProbeWithError:(NSError **)error;
- (nullable NSArray<NSData *> *)runHDCPAkeStartProbeWithError:(NSError **)error;
- (nullable NSArray<NSData *> *)runHDCPAkeStartProbeWithCPRivXorMask:(uint8_t)cpRivXorMask
                                                               error:(NSError **)error;
- (nullable NSArray<NSData *> *)runHDCPAkeStartProbeWithCPRivXorMask:(uint8_t)cpRivXorMask
                                                 useAsyncControlPipe:(BOOL)useAsyncControlPipe
                                                               error:(NSError **)error;
- (nullable NSArray<NSData *> *)runHDCPAkeStartProbeWithCPRivXorMask:(uint8_t)cpRivXorMask
                                                 useAsyncControlPipe:(BOOL)useAsyncControlPipe
                                               pipelineControlWrites:(BOOL)pipelineControlWrites
                                                               error:(NSError **)error;

@end

@interface DisplayLinkUSBTransportBridge : NSObject

/// Runs known-answer tests over the DL3 control-plane crypto path (AES-128-ECB, AES-CMAC, and
/// the full `msg0` frame builder) against DisplayLink Manager's real captured cold-ref wire.
/// Device-independent — proves our CP seal/framing is byte-exact to DLM without hardware.
/// Returns a multi-line PASS/FAIL summary.
+ (NSString *)runControlPlaneCryptoSelfTest;

+ (nullable DisplayLinkUSBTransportProbe *)probeDL6950WithError:(NSError **)error;
+ (nullable NSData *)makeDL3FrameWithType:(uint32_t)type
                                    subID:(uint16_t)subID
                                 sequence:(uint32_t)sequence
                                     body:(NSData *)body
                                    error:(NSError **)error;
+ (nullable NSData *)makeDL3FrameWithType:(uint32_t)type
                                    subID:(uint16_t)subID
                         subLengthDWORDs:(uint16_t)subLengthDWORDs
                                 sequence:(uint32_t)sequence
                                     body:(NSData *)body
                                    error:(NSError **)error;

@end

NS_ASSUME_NONNULL_END
