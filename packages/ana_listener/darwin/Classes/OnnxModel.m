#import "OnnxModel.h"

#import "onnxruntime_c_api.h"

static const OrtApi *Api(void) {
  return OrtGetApiBase()->GetApi(ORT_API_VERSION);
}

/// Whether a call worked. If not, says why in `error`.
static BOOL Check(OrtStatus *_Nullable status, NSError **error) {
  if (!status) return YES;
  if (error) {
    NSString *message = @(Api()->GetErrorMessage(status));
    *error = [NSError errorWithDomain:@"OnnxRuntime"
                                 code:Api()->GetErrorCode(status)
                             userInfo:@{NSLocalizedDescriptionKey : message}];
  }
  Api()->ReleaseStatus(status);
  return NO;
}

@interface OnnxTensor ()
@property(readonly) NSData *data;
@property(readonly) NSArray<NSNumber *> *shape;
@property(readonly) ONNXTensorElementDataType type;
@end

@implementation OnnxTensor
- (instancetype)initWithData:(NSData *)data
                       shape:(NSArray<NSNumber *> *)shape
                        type:(ONNXTensorElementDataType)type {
  if ((self = [super init])) {
    _data = data;
    _shape = shape;
    _type = type;
  }
  return self;
}

- (instancetype)initWithFloats:(NSData *)data shape:(NSArray<NSNumber *> *)shape {
  return [self initWithData:data shape:shape type:ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT];
}

- (instancetype)initWithIntegers:(NSData *)data shape:(NSArray<NSNumber *> *)shape {
  return [self initWithData:data shape:shape type:ONNX_TENSOR_ELEMENT_DATA_TYPE_INT64];
}
@end

@implementation OnnxModel {
  OrtEnv *_env;
  OrtSession *_session;
  OrtMemoryInfo *_memory;
  NSArray<NSString *> *_outputs;
}

- (nullable instancetype)initWithPath:(NSString *)path
                              threads:(int)threads
                                error:(NSError **)error {
  if (!(self = [super init])) return nil;
  const OrtApi *api = Api();
  OrtSessionOptions *options = NULL;
  BOOL ok =
      Check(api->CreateEnv(ORT_LOGGING_LEVEL_WARNING, "ana", &_env), error) &&
      Check(api->CreateCpuMemoryInfo(OrtArenaAllocator, OrtMemTypeDefault, &_memory), error) &&
      Check(api->CreateSessionOptions(&options), error) &&
      Check(api->SetIntraOpNumThreads(options, threads), error) &&
      // Spinning worker threads would drain the battery between words.
      Check(api->AddSessionConfigEntry(options, "session.intra_op.allow_spinning", "0"), error) &&
      Check(api->CreateSession(_env, path.fileSystemRepresentation, options, &_session), error) &&
      [self readOutputs:error];
  if (options) api->ReleaseSessionOptions(options);
  return ok ? self : nil;
}

- (BOOL)readOutputs:(NSError **)error {
  const OrtApi *api = Api();
  OrtAllocator *allocator = NULL;
  size_t count = 0;
  if (!Check(api->GetAllocatorWithDefaultOptions(&allocator), error) ||
      !Check(api->SessionGetOutputCount(_session, &count), error)) return NO;
  NSMutableArray *names = [NSMutableArray array];
  for (size_t i = 0; i < count; i++) {
    char *name = NULL;
    if (!Check(api->SessionGetOutputName(_session, i, allocator, &name), error)) return NO;
    [names addObject:@(name)];
    allocator->Free(allocator, name);
  }
  _outputs = names;
  return YES;
}

- (void)dealloc {
  const OrtApi *api = Api();
  if (_session) api->ReleaseSession(_session);
  if (_memory) api->ReleaseMemoryInfo(_memory);
  if (_env) api->ReleaseEnv(_env);
}

- (nullable NSArray<NSData *> *)run:(NSDictionary<NSString *, OnnxTensor *> *)inputs
                              error:(NSError **)error {
  const OrtApi *api = Api();
  NSArray<NSString *> *names = inputs.allKeys;
  const size_t in = names.count, out = _outputs.count;
  const char *inNames[in], *outNames[out];
  OrtValue *inValues[in], *outValues[out];
  for (size_t i = 0; i < in; i++) inValues[i] = NULL;
  for (size_t i = 0; i < out; i++) {
    outValues[i] = NULL;
    outNames[i] = _outputs[i].UTF8String;
  }

  BOOL ok = YES;
  for (size_t i = 0; ok && i < in; i++) {
    inNames[i] = names[i].UTF8String;
    OnnxTensor *tensor = inputs[names[i]];
    const size_t rank = tensor.shape.count;
    int64_t shape[rank];
    for (size_t d = 0; d < rank; d++) shape[d] = tensor.shape[d].longLongValue;
    // The runtime reads from the data in place, and doesn't write to it.
    ok = Check(api->CreateTensorWithDataAsOrtValue(_memory, (void *)tensor.data.bytes,
                                                   tensor.data.length, shape, rank, tensor.type,
                                                   &inValues[i]),
               error);
  }
  ok = ok && Check(api->Run(_session, NULL, inNames, (const OrtValue *const *)inValues, in,
                            outNames, out, outValues),
                   error);

  NSMutableArray<NSData *> *results = [NSMutableArray array];
  for (size_t i = 0; ok && i < out; i++) {
    OrtTensorTypeAndShapeInfo *info = NULL;
    size_t count = 0;
    float *values = NULL;
    ok = Check(api->GetTensorTypeAndShape(outValues[i], &info), error) &&
         Check(api->GetTensorShapeElementCount(info, &count), error) &&
         Check(api->GetTensorMutableData(outValues[i], (void **)&values), error);
    if (info) api->ReleaseTensorTypeAndShapeInfo(info);
    if (ok) [results addObject:[NSData dataWithBytes:values length:count * sizeof(float)]];
  }
  for (size_t i = 0; i < in; i++) if (inValues[i]) api->ReleaseValue(inValues[i]);
  for (size_t i = 0; i < out; i++) if (outValues[i]) api->ReleaseValue(outValues[i]);
  return ok ? results : nil;
}

@end
