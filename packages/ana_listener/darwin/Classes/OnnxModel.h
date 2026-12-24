#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Values going into a model: floats, or 64-bit integers.
@interface OnnxTensor : NSObject
- (instancetype)initWithFloats:(NSData *)data shape:(NSArray<NSNumber *> *)shape;
- (instancetype)initWithIntegers:(NSData *)data shape:(NSArray<NSNumber *> *)shape;
@end

/// Just enough of ONNX Runtime for Ana's two models.
@interface OnnxModel : NSObject
- (nullable instancetype)initWithPath:(NSString *)path
                              threads:(int)threads
                                error:(NSError **)error;

/// Returns the model's outputs, in its own order, as floats.
- (nullable NSArray<NSData *> *)run:(NSDictionary<NSString *, OnnxTensor *> *)inputs
                              error:(NSError **)error;

- (instancetype)init NS_UNAVAILABLE;
@end

NS_ASSUME_NONNULL_END
